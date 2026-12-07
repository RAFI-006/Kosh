import Foundation

/// An in-memory stand-in for the AWS backend, used with `-mockMode` and in tests.
///
/// It plugs in below `APIClient` as an `HTTPTransport`: requests still go
/// through `Endpoint`, get encoded to JSON, and come back as JSON that the
/// real DTOs decode. Only the network is fake.
///
/// You are signed in as Rafi. Amit, Priya and Rahul are your payees (and
/// on Kosh too, so requests work); payees you add live here until the app quits.
/// Money really moves: transfers debit the balance, and the same
/// `Idempotency-Key` never pays twice. State lives until the app quits.
public actor MockServer: HTTPTransport {
    public static let baseURL = URL(string: "https://mock.kosh.local")!

    /// How many transactions one `GET /transactions` page holds.
    static let pageSize = 10

    private struct MockPerson {
        let id: String
        let name: String
        /// `nil` for a payee added by account number: not on Kosh.
        let handle: String?
        let phone: String?
        let accountNumber: String?
        let ifsc: String?

        var dto: PersonDTO {
            PersonDTO(id: id, name: name, handle: handle, accountLastFour: accountNumber.map { String($0.suffix(4)) }, ifsc: ifsc)
        }
    }

    private struct MockAccount {
        let id: String
        let name: String
        let kind: String
        let lastFour: String
        var balancePaise: Int64

        var dto: AccountDTO {
            AccountDTO(id: id, name: name, kind: kind, lastFour: lastFour, balancePaise: balancePaise)
        }
    }

    private static let meID = "p1"
    private static let seedPeople: [MockPerson] = [
        MockPerson(id: "p1", name: "Rafi Uddin", handle: "rafi", phone: "+919800000001", accountNumber: nil, ifsc: nil),
        MockPerson(id: "p2", name: "Amit Shah", handle: "amit", phone: "+919800000002", accountNumber: "50100234567890", ifsc: "HDFC0001234"),
        MockPerson(id: "p3", name: "Priya Nair", handle: "priya", phone: "+919800000003", accountNumber: "004301556789", ifsc: "ICIC0004321"),
        MockPerson(id: "p4", name: "Rahul Verma", handle: "rahul", phone: "+919800000004", accountNumber: "32145678901", ifsc: "SBIN0007788"),
    ]

    private let now: @Sendable () -> Date
    private let latency: Duration

    private var accounts: [MockAccount]
    /// You, then your payees, oldest first.
    private var people = MockServer.seedPeople
    /// Newest first.
    private var transactions: [TransactionDTO]
    /// Newest first.
    private var requests: [PaymentRequestDTO]
    private var transfersByIdempotencyKey: [String: TransactionDTO] = [:]
    private var nextID = 1000

    /// - Parameters:
    ///   - now: The clock; seeded history is dated relative to it.
    ///   - latency: Delay added to every response, so loading states show in the app.
    public init(now: @escaping @Sendable () -> Date = Date.init, latency: Duration = .zero) {
        self.now = now
        self.latency = latency
        let seed = Self.seed(now: now())
        accounts = seed.accounts
        transactions = seed.transactions
        requests = seed.requests
    }

    // MARK: - HTTPTransport

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if latency > .zero { try await Task.sleep(for: latency) }

        guard let url = request.url else { throw APIError.invalidResponse }
        let path = url.pathComponents.filter { $0 != "/" }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let method = request.httpMethod ?? "GET"

        do {
            // (method, first segment, id, action), e.g. ("POST", "requests", "r1", "pay").
            let segment = { (index: Int) in path.indices.contains(index) ? path[index] : nil }
            guard path.count <= 3 else {
                throw MockFailure(404, "not_found", "No route for \(method) \(url.path).")
            }
            switch (method, segment(0), segment(1), segment(2)) {
            case ("GET", "accounts", nil, nil):
                return try respond(url, accounts.map(\.dto))
            case ("GET", "transactions", nil, nil):
                return try respond(url, transactionPage(cursor: query.value("cursor")))
            case ("GET", "payees", nil, nil):
                return try respond(url, people.filter { $0.id != Self.meID }.map(\.dto))
            case ("POST", "payees", nil, nil):
                return try respond(url, addPayee(request), status: 201)
            case ("GET", "people", nil, nil):
                return try respond(url, searchPeople(query.value("query") ?? ""))
            case ("GET", "people", let personID?, "activity"):
                return try respond(url, activity(with: personID))
            case ("POST", "transfers", nil, nil):
                return try respond(url, transfer(request), status: 201)
            case ("GET", "requests", nil, nil):
                return try respond(url, requests)
            case ("POST", "requests", nil, nil):
                return try respond(url, createRequest(request), status: 201)
            case ("POST", "requests", let requestID?, "pay"):
                return try respond(url, payRequest(requestID))
            case ("POST", "requests", let requestID?, "decline"):
                return try respond(url, declineRequest(requestID))
            default:
                throw MockFailure(404, "not_found", "No route for \(method) \(url.path).")
            }
        } catch let failure as MockFailure {
            return try respond(url, APIErrorBodyDTO(code: failure.code, message: failure.message), status: failure.status)
        }
    }

    // MARK: - Routes

    private func transactionPage(cursor: String?) throws -> TransactionPageDTO {
        let start: Int
        if let cursor {
            guard let offset = Int(cursor), offset >= 0, offset <= transactions.count else {
                throw MockFailure(400, "invalid_cursor", "That page doesn't exist.")
            }
            start = offset
        } else {
            start = 0
        }
        let end = min(start + Self.pageSize, transactions.count)
        return TransactionPageDTO(
            items: Array(transactions[start..<end]),
            nextCursor: end < transactions.count ? String(end) : nil
        )
    }

    /// Searches your payees by name, handle or phone digits; never returns you.
    private func searchPeople(_ rawQuery: String) -> [PersonDTO] {
        var query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.hasPrefix("@") { query.removeFirst() }
        guard !query.isEmpty else { return [] }
        // "98000 00002" or "+91 98000-00002" is a phone search.
        let digits = query.filter { !" +-".contains($0) }
        let isPhone = !digits.isEmpty && digits.allSatisfy(\.isNumber)

        return people
            .filter { $0.id != Self.meID }
            .filter { person in
                person.name.lowercased().contains(query)
                    || (person.handle?.contains(query) ?? false)
                    || (isPhone && (person.phone?.contains(digits) ?? false))
            }
            .map(\.dto)
    }

    /// Checks the details again (the server never trusts the app) and adds
    /// the payee. The same account and IFSC can't be added twice.
    private func addPayee(_ request: URLRequest) throws -> PersonDTO {
        let body = try decodeBody(NewPayeeBodyDTO.self, from: request)
        let name = body.name.trimmingCharacters(in: .whitespaces)
        let ifsc = body.ifsc.uppercased()
        guard (2...50).contains(name.count),
              (9...18).contains(body.accountNumber.count), body.accountNumber.allSatisfy(\.isNumber),
              ifsc.wholeMatch(of: /[A-Z]{4}0[A-Z0-9]{6}/) != nil
        else {
            throw MockFailure(422, "invalid_payee", "Check the name, account number and IFSC.")
        }
        if let existing = people.first(where: { $0.accountNumber == body.accountNumber && $0.ifsc == ifsc }) {
            throw MockFailure(409, "payee_exists", "\(existing.name) is already one of your payees.")
        }
        let payee = MockPerson(id: makeID("p"), name: name, handle: nil, phone: nil, accountNumber: body.accountNumber, ifsc: ifsc)
        people.append(payee)
        return payee.dto
    }

    /// Newest first, like every other list; the use case sorts for display.
    private func activity(with personID: String) throws -> [PersonActivityDTO] {
        _ = try person(personID)
        let sent = transactions
            .filter { $0.counterparty.id == personID }
            .map { PersonActivityDTO(type: "transaction", transaction: $0, request: nil) }
        let asked = requests
            .filter { $0.counterparty.id == personID }
            .map { PersonActivityDTO(type: "request", transaction: nil, request: $0) }
        return (sent + asked).sorted { $0.date > $1.date }
    }

    private func transfer(_ request: URLRequest) throws -> TransactionDTO {
        guard let key = request.value(forHTTPHeaderField: "Idempotency-Key"), !key.isEmpty else {
            throw MockFailure(400, "missing_idempotency_key", "Idempotency-Key header is required.")
        }
        if let earlier = transfersByIdempotencyKey[key] { return earlier }

        let body = try decodeBody(TransferBodyDTO.self, from: request)
        let payee = try person(body.payeeId)
        guard payee.id != Self.meID else {
            throw MockFailure(422, "cannot_pay_self", "You can't send money to yourself.")
        }
        let transaction = try debit(
            accountID: body.fromAccountId,
            amountPaise: body.amountPaise,
            to: payee,
            note: body.note
        )
        transfersByIdempotencyKey[key] = transaction
        return transaction
    }

    private func createRequest(_ request: URLRequest) throws -> PaymentRequestDTO {
        let body = try decodeBody(PaymentRequestBodyDTO.self, from: request)
        let from = try person(body.personId)
        guard from.id != Self.meID else {
            throw MockFailure(422, "cannot_request_self", "You can't request money from yourself.")
        }
        guard from.handle != nil else {
            throw MockFailure(422, "not_on_kosh", "\(from.name) isn't on Kosh, so they can't get requests. You can still pay them.")
        }
        guard body.amountPaise > 0 else {
            throw MockFailure(422, "invalid_amount", "Amount must be more than zero.")
        }
        let created = PaymentRequestDTO(
            id: makeID("r"),
            direction: "outgoing",
            counterparty: from.dto,
            amountPaise: body.amountPaise,
            note: body.note,
            status: "pending",
            createdAt: now()
        )
        requests.insert(created, at: 0)
        return created
    }

    /// Pays an incoming request from your first account.
    private func payRequest(_ requestID: String) throws -> TransactionDTO {
        let index = try pendingIncomingRequestIndex(requestID)
        let request = requests[index]
        guard let account = accounts.first else {
            throw MockFailure(422, "no_account", "You have no account to pay from.")
        }
        let transaction = try debit(
            accountID: account.id,
            amountPaise: request.amountPaise,
            to: try person(request.counterparty.id),
            note: request.note
        )
        requests[index] = request.with(status: "paid")
        return transaction
    }

    private func declineRequest(_ requestID: String) throws -> PaymentRequestDTO {
        let index = try pendingIncomingRequestIndex(requestID)
        requests[index] = requests[index].with(status: "declined")
        return requests[index]
    }

    // MARK: - Rules

    /// The one place money leaves an account: checks, debits, records.
    private func debit(accountID: String, amountPaise: Int64, to payee: MockPerson, note: String?) throws -> TransactionDTO {
        guard amountPaise > 0 else {
            throw MockFailure(422, "invalid_amount", "Amount must be more than zero.")
        }
        guard let index = accounts.firstIndex(where: { $0.id == accountID }) else {
            throw MockFailure(404, "account_not_found", "That account doesn't exist.")
        }
        guard accounts[index].balancePaise >= amountPaise else {
            throw MockFailure(422, "insufficient_funds", "Not enough money in \(accounts[index].name).")
        }
        accounts[index].balancePaise -= amountPaise

        let transaction = TransactionDTO(
            id: makeID("t"),
            reference: Self.makeReference(),
            accountId: accountID,
            direction: "sent",
            amountPaise: amountPaise,
            counterparty: payee.dto,
            note: note,
            createdAt: now()
        )
        transactions.insert(transaction, at: 0)
        return transaction
    }

    private func pendingIncomingRequestIndex(_ requestID: String) throws -> Int {
        guard let index = requests.firstIndex(where: { $0.id == requestID }) else {
            throw MockFailure(404, "request_not_found", "That request doesn't exist.")
        }
        guard requests[index].direction == "incoming" else {
            throw MockFailure(422, "not_incoming", "Only requests sent to you can be paid or declined.")
        }
        guard requests[index].status == "pending" else {
            throw MockFailure(409, "request_not_pending", "That request was already \(requests[index].status).")
        }
        return index
    }

    private func person(_ id: String) throws -> MockPerson {
        guard let person = people.first(where: { $0.id == id }) else {
            throw MockFailure(404, "person_not_found", "That person doesn't exist.")
        }
        return person
    }

    // MARK: - Helpers

    private func decodeBody<Body: Decodable>(_: Body.Type, from request: URLRequest) throws -> Body {
        guard let data = request.httpBody, let body = try? JSONCoding.decoder.decode(Body.self, from: data) else {
            throw MockFailure(400, "invalid_body", "The request body is missing or malformed.")
        }
        return body
    }

    private func respond(_ url: URL, _ body: some Encodable, status: Int = 200) throws -> (Data, HTTPURLResponse) {
        let data = try JSONCoding.encoder.encode(body)
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )
        guard let response else { throw APIError.invalidResponse }
        return (data, response)
    }

    private func makeID(_ prefix: String) -> String {
        nextID += 1
        return "\(prefix)\(nextID)"
    }

    private static func makeReference() -> String {
        "KSH-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(6)
    }
}

/// A non-2xx answer from the mock, turned into an `APIErrorBodyDTO`.
private struct MockFailure: Error {
    let status: Int
    let code: String
    let message: String

    init(_ status: Int, _ code: String, _ message: String) {
        self.status = status
        self.code = code
        self.message = message
    }
}

private extension [URLQueryItem] {
    func value(_ name: String) -> String? {
        first { $0.name == name }?.value
    }
}

private extension PersonActivityDTO {
    var date: Date { transaction?.createdAt ?? request?.createdAt ?? .distantPast }
}

private extension PaymentRequestDTO {
    func with(status: String) -> PaymentRequestDTO {
        PaymentRequestDTO(
            id: id,
            direction: direction,
            counterparty: counterparty,
            amountPaise: amountPaise,
            note: note,
            status: status,
            createdAt: createdAt
        )
    }
}

// MARK: - Seed data

extension MockServer {
    private static func seed(now: Date) -> (
        accounts: [MockAccount],
        transactions: [TransactionDTO],
        requests: [PaymentRequestDTO]
    ) {
        func ago(hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }
        func dto(_ id: String) -> PersonDTO { seedPeople.first { $0.id == id }!.dto }

        let accounts = [
            MockAccount(id: "a1", name: "Savings", kind: "savings", lastFour: "4821", balancePaise: 12_550_000),
            MockAccount(id: "a2", name: "Current", kind: "current", lastFour: "7390", balancePaise: 4_200_000),
        ]

        // (hours ago, account, direction, paise, person, note), newest first.
        let history: [(Double, String, String, Int64, String, String?)] = [
            (2, "a1", "sent", 50_000, "p2", "Dinner"),
            (5, "a1", "received", 120_000, "p3", "Concert tickets"),
            (20, "a1", "sent", 35_000, "p4", "Chai and samosa"),
            (26, "a2", "received", 1_500_000, "p2", "Laptop share"),
            (30, "a1", "sent", 80_000, "p3", nil),
            (48, "a1", "sent", 220_000, "p4", "Weekend trip fuel"),
            (52, "a1", "received", 45_000, "p2", "Movie"),
            (70, "a2", "sent", 600_000, "p3", "Rent split"),
            (75, "a1", "sent", 18_000, "p2", "Coffee"),
            (96, "a1", "received", 250_000, "p4", "Paid back"),
            (100, "a1", "sent", 95_000, "p3", "Groceries"),
            (120, "a1", "sent", 40_000, "p2", nil),
            (144, "a2", "received", 300_000, "p3", "Freelance work"),
            (150, "a1", "sent", 65_000, "p4", "Birthday gift"),
            (170, "a1", "received", 20_000, "p2", "Auto fare"),
            (200, "a1", "sent", 150_000, "p3", "Electricity bill"),
            (230, "a1", "sent", 30_000, "p4", "Lunch"),
            (260, "a2", "sent", 450_000, "p2", "Phone EMI"),
            (300, "a1", "received", 75_000, "p3", "Dinner split"),
            (340, "a1", "sent", 12_000, "p2", "Snacks"),
            (400, "a1", "sent", 500_000, "p4", "Goa booking"),
            (460, "a1", "received", 100_000, "p2", "Cricket kit"),
            (520, "a2", "sent", 85_000, "p3", "Books"),
            (600, "a1", "received", 2_000_000, "p4", "Bike sale"),
        ]
        let transactions = history.enumerated().map { index, item in
            TransactionDTO(
                id: "t\(index + 1)",
                reference: String(format: "KSH-%06X", 0xA10000 + index * 7919),
                accountId: item.1,
                direction: item.2,
                amountPaise: item.3,
                counterparty: dto(item.4),
                note: item.5,
                createdAt: ago(hours: item.0)
            )
        }

        let requests = [
            PaymentRequestDTO(
                id: "r1", direction: "incoming", counterparty: dto("p3"), amountPaise: 80_000,
                note: "Movie tickets", status: "pending", createdAt: ago(hours: 3)
            ),
            PaymentRequestDTO(
                id: "r2", direction: "outgoing", counterparty: dto("p4"), amountPaise: 120_000,
                note: "Cab share", status: "pending", createdAt: ago(hours: 10)
            ),
            PaymentRequestDTO(
                id: "r3", direction: "incoming", counterparty: dto("p2"), amountPaise: 25_000,
                note: "Pizza", status: "paid", createdAt: ago(hours: 60)
            ),
            PaymentRequestDTO(
                id: "r4", direction: "incoming", counterparty: dto("p4"), amountPaise: 300_000,
                note: nil, status: "declined", createdAt: ago(hours: 200)
            ),
        ]

        return (accounts, transactions, requests)
    }
}
