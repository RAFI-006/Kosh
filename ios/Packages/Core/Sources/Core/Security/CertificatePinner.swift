import Foundation
import CryptoKit
import Security

/// Public-key pinning for every HTTPS request made through `session`.
///
/// A normal TLS check trusts any CA on the phone, including one the user or
/// an attacker installed to read traffic (Charles, mitmproxy). This pinner
/// first runs that normal check, then also requires one certificate in the
/// verified chain to carry a public key from `pins`. If none does, the
/// request fails with `URLError.cancelled` and `onFailure` is told the host.
///
/// Pins are the base64 SHA-256 of a key's SubjectPublicKeyInfo (SPKI), the
/// same value this prints:
///
///     openssl x509 -in cert.pem -pubkey -noout \
///       | openssl pkey -pubin -outform der \
///       | openssl dgst -sha256 -binary | base64
///
/// We pin keys, not whole certificates, so a renewed certificate with the
/// same key still passes. Always ship at least two pins so one rotation
/// can't lock every user out.
public final class CertificatePinner: NSObject, URLSessionDelegate, Sendable {
    public typealias FailureHandler = @Sendable (_ host: String) -> Void

    private let pins: Set<String>
    private let onFailure: FailureHandler

    public init(pins: Set<String>, onFailure: @escaping FailureHandler = { _ in }) {
        precondition(!pins.isEmpty, "CertificatePinner needs at least one pin")
        self.pins = pins
        self.onFailure = onFailure
    }

    /// An ephemeral session (no disk cache or cookies) that checks pins on
    /// every connection. A session keeps its delegate alive, so holding the
    /// session is enough.
    public func makeSession() -> URLSession {
        URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
    }

    // MARK: URLSessionDelegate

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = space.serverTrust
        else {
            // Not a TLS server check (e.g. HTTP basic auth): not ours to decide.
            completionHandler(.performDefaultHandling, nil)
            return
        }

        if isTrusted(trust) {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            onFailure(space.host)
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    // MARK: Checks

    /// System validation first (dates, hostname, chain up to a trusted root),
    /// then the pin check on the chain the system just built.
    func isTrusted(_ trust: SecTrust) -> Bool {
        guard SecTrustEvaluateWithError(trust, nil) else { return false }
        let chain = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []
        return chain.contains { certificate in
            Self.spkiHash(of: certificate).map(pins.contains) ?? false
        }
    }

    /// Base64 SHA-256 of the certificate's SubjectPublicKeyInfo, or `nil`
    /// for a key type we don't know.
    ///
    /// iOS hands back only the raw key bytes, without the ASN.1 header that
    /// says which algorithm it is. We add that header back so the hash
    /// matches what `openssl` prints.
    static func spkiHash(of certificate: SecCertificate) -> String? {
        guard let key = SecCertificateCopyKey(certificate),
              let raw = SecKeyCopyExternalRepresentation(key, nil) as Data?,
              let attributes = SecKeyCopyAttributes(key) as? [CFString: Any],
              let type = attributes[kSecAttrKeyType] as? String,
              let bits = attributes[kSecAttrKeySizeInBits] as? Int,
              let header = SPKIHeader.for(type: type, bits: bits)
        else { return nil }

        let digest = SHA256.hash(data: header + raw)
        return Data(digest).base64EncodedString()
    }
}

/// The fixed ASN.1 prefix (algorithm identifier + bit-string header) that
/// turns raw key bytes into a SubjectPublicKeyInfo.
private enum SPKIHeader {
    static func `for`(type: String, bits: Int) -> Data? {
        let rsa = kSecAttrKeyTypeRSA as String
        let ec = kSecAttrKeyTypeECSECPrimeRandom as String
        switch (type, bits) {
        case (rsa, 2048): return rsa2048
        case (rsa, 4096): return rsa4096
        case (ec, 256): return ecP256
        case (ec, 384): return ecP384
        default: return nil
        }
    }

    static let rsa2048 = Data([
        0x30, 0x82, 0x01, 0x22, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86,
        0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x0F, 0x00,
    ])
    static let rsa4096 = Data([
        0x30, 0x82, 0x02, 0x22, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86,
        0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00, 0x03, 0x82, 0x02, 0x0F, 0x00,
    ])
    static let ecP256 = Data([
        0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02,
        0x01, 0x06, 0x08, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07, 0x03,
        0x42, 0x00,
    ])
    static let ecP384 = Data([
        0x30, 0x76, 0x30, 0x10, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02,
        0x01, 0x06, 0x05, 0x2B, 0x81, 0x04, 0x00, 0x22, 0x03, 0x62, 0x00,
    ])
}

public extension CertificatePinner {
    /// Keys for Kosh's backend: API Gateway (`*.execute-api…amazonaws.com`)
    /// and Cognito (`cognito-idp…amazonaws.com`).
    ///
    /// AWS issues and renews the certificates on its own domains, and a
    /// renewal can bring a new server key, so we pin Amazon's root CAs
    /// instead. The point of pinning still holds: a CA someone installed on
    /// the phone (a proxy's, an MDM's) is not on this list.
    ///
    /// With a custom domain and our own certificate, pin our key plus a
    /// backup key here instead.
    static let awsPins: Set<String> = [
        "++MBgDH5WGvL9Bcn5Be30cRcL0f5O+NyoXuWtQdX1aI=", // Amazon Root CA 1 (RSA 2048), what AWS uses today
        "f0KW/FtqTjs108NpYj42SrGvOB2PpxIVM8nWxjPqJGE=", // Amazon Root CA 2 (RSA 4096)
        "NqvDJlas/GRcYbcWE8S/IceH9cq77kg0jVhZeAPXq8k=", // Amazon Root CA 3 (EC P-256)
        "9+ze1cZgR9KO1kZrVDxA4HQ6voHRCSVNz4RdTCx4U8U=", // Amazon Root CA 4 (EC P-384)
        "KwccWaCgrnaw6tsrrSO61FgLacNgG2MMLq8GE6+oP5I=", // Starfield Services Root G2, cross-signs Amazon's roots
    ]
}
