# Kosh

A working P2P banking demo for iPhone, with an agentic AI assistant that runs **on the device**.

You add payees (name, account number, IFSC), send money to them, request money, scan QR codes, and see where your money went. An assistant answers questions in plain words and prepares payments as cards. Money only moves after **your tap + Face ID**, never because the model said so.

> **Status legend** used in this README
> ✅ built and working · 🧱 placeholder in code (type exists, logic to come) · 🗓️ planned, not in code yet
KoshStack.ApiHost = 6d4x9tzaol.execute-api.ap-south-1.amazonaws.com
KoshStack.ApiUrl = https://6d4x9tzaol.execute-api.ap-south-1.amazonaws.com
KoshStack.TableName = KoshStack-TableCD117FA1-BMYQDWDV8E60
KoshStack.UserPoolClientId = 3d98v2t6e02c5hvjgmonlipbdh
KoshStack.UserPoolId = ap-south-1_CKZCfXVRF
---

## Contents

1. [Architecture: Clean Architecture + MVVM](#architecture-clean-architecture--mvvm)
2. [Folder structure](#folder-structure)
3. [Intelligence: the on-device model](#intelligence-the-on-device-model)
4. [Agentic UI](#agentic-ui)
5. [Security](#security)
6. [Running the app](#running-the-app)
7. [Testing](#testing)
8. [Roadmap: what's left](#roadmap-whats-left)

---
## Architecture: Clean Architecture + MVVM

The app is split into **local Swift packages**. Each package is a layer, and the compiler enforces the rule that **dependencies point inward**: `Domain` knows nothing about networking, SwiftUI, or AI.

```mermaid
flowchart TD
    App["App<br/>(entry point, DI container, router)"]
    Features["Features<br/>(SwiftUI views + ViewModels)"]
    AI["AI<br/>(model, tools, cards)"]
    Core["Core<br/>(auth, Keychain, Face ID, security)"]
    DS["DesignSystem<br/>(tokens, components)"]
    Data["KoshData<br/>(API client, DTOs, repositories, mock server)"]
    Domain["Domain<br/>(models, repository protocols, use cases)"]

    App --> Features
    App --> Data
    App --> Core
    App --> AI
    Features --> AI
    Features --> Core
    Features --> DS
    Features --> Domain
    AI --> Domain
    AI --> DS
    Data --> Domain
```

### The layers

| Layer | Package | Depends on | Holds |
| --- | --- | --- | --- |
| **Domain** (innermost) | `Domain` | nothing | Plain structs (`Account`, `Transaction`, `Person`, `Money`, `TransferDraft`), repository **protocols**, and use cases (`SendMoneyUseCase`, `FindPersonUseCase`, …) |
| **Data** | `KoshData` | `Domain` | `APIClient` (async/await), endpoints, DTOs, `…RepositoryImpl` classes that map DTOs → domain models, `MockServer`, response cache |
| **Core** | `Core` | nothing | Sign-in session, Keychain, Face ID, and the security services |
| **AI** | `AI` | `Domain`, `DesignSystem` | `ModelService` protocol, Apple Intelligence + mock models, assistant tools, card types |
| **Presentation** | `Features` | `Domain`, `Core`, `AI`, `DesignSystem` | One folder per screen: a SwiftUI `View` + an `@Observable` `ViewModel` |
| **UI kit** | `DesignSystem` | nothing | Colours, fonts, spacing, buttons, cards, money formatting |
| **Composition root** | `ios/App` | everything | `AppContainer` builds every object once and hands them to views; `Router` owns navigation |

### How one request flows

```
PayView ──▶ PayViewModel ──▶ SendMoneyUseCase ──▶ TransferRepository (protocol, Domain)
                                                         ▲
                                                         │ implemented by
                                              TransferRepositoryImpl (KoshData)
                                                         │
                                              APIClient ──▶ AWS API  or  MockServer
```

- **ViewModels call use cases, never the API.** A use case holds one business rule.
- **Repositories are protocols in `Domain`** and implementations in `KoshData`. Tests and previews swap them freely.
- **`AppContainer` is the only place that knows whether we talk to AWS or to the in-memory `MockServer`.** Everything below it sees the same `APIClient`.
- **The backend owns the money.** The app shows balances but never computes one.

> Flutter comparison: `Domain` ≈ a pure Dart package with entities + abstract repositories; `KoshData` ≈ the `data/` layer with `dio` + `fromJson`; `@Observable` ViewModel ≈ a `ChangeNotifier`/`Cubit`; `AppContainer` ≈ a `get_it`/Riverpod provider setup.

---

## Folder structure

```
Kosh/
├─ README.md
├─ docs/                              Project plan, design, Swift-for-Flutter guides
├─ backend/                           🗓️ AWS CDK app (TypeScript), empty for now
│  ├─ lib/                            Stack: Cognito, API Gateway, Lambda, DynamoDB
│  ├─ functions/                      One Lambda per area: accounts, transfers, …
│  └─ seed/                           Demo users and history
├─ .github/workflows/                 🗓️ CI for app and backend
└─ ios/
   ├─ Kosh.xcodeproj
   ├─ Kosh.xcconfig, Config.xcconfig.example   API host + Cognito IDs (no secrets)
   ├─ App/
   │  ├─ KoshApp.swift                @main entry point
   │  ├─ AppContainer.swift           Dependency container + AppConfig (launch args)
   │  └─ Router.swift                 Tabs, navigation stack, RootView, lock overlay
   ├─ KoshTests/  KoshUITests/        App-level tests
   └─ Packages/
      ├─ Domain/
      │  ├─ Models/                   Account, Transaction, Person, Money, PaymentRequest,
      │  │                            TransferDraft, NewPayee, PayCode, errors
      │  ├─ Repositories/             Protocols: Account, Transaction, Person, Payee,
      │  │                            Transfer, PaymentRequest
      │  └─ UseCases/                 GetAccounts, GetTransactions, FindPerson, SendMoney,
      │                               RequestMoney, Payee and PaymentRequest use cases
      ├─ KoshData/
      │  ├─ Network/                  APIClient, Endpoint, JSON coding
      │  ├─ DTOs/                     Wire types + mapping to Domain
      │  ├─ Repositories/             …RepositoryImpl, error (refusal) mapping
      │  ├─ Cache/                    ResponseCache
      │  └─ Mock/                     MockServer: the whole API in memory
      ├─ Core/
      │  ├─ Auth/                     AppSession (signed out / locked / unlocked),
      │  │                            Session, SessionStore, TokenRefresher 🧱
      │  └─ Security/                 KeychainStore, BiometricAuthenticator,
      │                               CertificatePinner ✅, DeviceKeySigner 🧱,
      │                               SecurityMonitor 🧱
      ├─ AI/
      │  ├─ Model/                    ModelService, FoundationModelService (Apple
      │  │                            Intelligence), FoundationTools, MockModelService,
      │  │                            SpendingSummary
      │  ├─ Tools/                    AssistantTools + one file per tool
      │  ├─ Cards/                    AssistantCard, AssistantReply, AppScreen
      │  └─ Intents/                  PaymentIntent, RequestDraft
      ├─ Features/
      │  ├─ Login/  Lock/  Home/  Pay/  Person/  Requests/
      │  ├─ QR/  Transactions/  Insights/  Assistant/  Settings/
      │  └─ Shared/                   Amount field, privacy cover, preview data, …
      └─ DesignSystem/
         ├─ Tokens/                   KoshColor, KoshFont, KoshSpacing
         ├─ Components/               Buttons, cards, rows, avatars, AICard
         ├─ Formatting/               KoshMoney (₹ formatting)
         └─ Utils/                    KoshScreen (responsive sizing)
```

Every package has its own `Tests/` folder, so each layer is tested on its own.

---

## Intelligence: the on-device model

The assistant runs **on the phone**. No chat text, balance or payee leaves the device to reach an AI service.

### Two models, one contract

```swift
public protocol ModelService: Sendable {
    var label: String { get }
    func respond(to message: String, tools: AssistantTools) async -> AssistantReply
}
```

| Model | When it's used | How it works |
| --- | --- | --- |
| `FoundationModelService` ✅ | iOS 26+ on a phone with Apple Intelligence turned on and downloaded | Apple's `FoundationModels` framework: a `LanguageModelSession` with instructions and **tool calling**. The session is kept in an `actor` so follow-ups ("send him 200 more") keep context. |
| `MockModelService` ✅ | Everywhere else, and always under UI tests | Pattern matching instead of a neural network, but the **same tools and the same limits**. Swapping models changes how well it understands, not what it's allowed to do. |

`AppContainer.makeModel` picks one once at launch.

### Tool calling

The model never touches data directly. It calls **tools**, and each tool calls the same use cases the screens use. Every argument is checked in Swift.

| Tool | What it does | Access |
| --- | --- | --- |
| `getBalances` | Accounts and balances | Read |
| `getPayees` | The people you can pay | Read |
| `searchPayments` | Payments with one person, totals, by period | Read |
| `getPendingRequests` | Who owes you, what you owe | Read |
| `spendingSummary` | Sent / received in a period, top person (maths in Swift) | Read |
| `preparePayment` | Builds a **draft** payment | Draft only |
| `prepareRequest` | Builds a **draft** request | Draft only |
| `openScreen` | Shows a button that opens a screen | UI only |

The tool list is kept short on purpose: every tool description uses part of the small on-device model's context window.

### Guardrails

- **The model can't move money.** No tool sends anything. Only the user's tap + Face ID does.
- **The model can't invent numbers.** Cards hold values that a tool loaded or checked, never figures the model wrote.
- **Draft wording is fixed in Swift.** For payment drafts the app writes the sentence itself ("Nothing is sent until you do"), so the model can't claim a payment went through.
- **Prompt-injection safe.** Notes and names are untrusted text: they are shown, never interpreted, and can't trigger a write.
- **Input is capped** at 500 characters; if the conversation outgrows the context window, the session restarts once.
- **Model errors become plain messages** (refusal, unsupported language, busy), and the normal screens keep working.

---

## Agentic UI

"Agentic UI" here means the assistant **answers with interactive SwiftUI cards, not just text**, and those cards are real app UI you can act on.

```mermaid
sequenceDiagram
    actor U as You
    participant V as AssistantView
    participant M as Model (on device)
    participant T as AssistantTools
    participant UC as Use cases
    U->>V: "Send Amit 500 for dinner"
    V->>M: respond(to:tools:)
    M->>T: findPerson / preparePayment
    T->>UC: validate payee, amount, balance
    UC-->>T: checked values
    T-->>M: "Draft ready, not sent"
    M-->>V: AssistantReply(text, cards, steps)
    V-->>U: Transfer draft card
    U->>V: Tap "Confirm"
    V->>U: Face ID
    V->>UC: SendMoneyUseCase
```

### Cards (`AssistantCard`)

| Card | Shows | Action |
| --- | --- | --- |
| `transferDraft` | Payee, amount, note, from-account | Confirm → Face ID → send |
| `requestDraft` | Person, amount, note | Send request |
| `accounts` | Balances (respects "Hide balances") | — |
| `payees` | Your payees | — |
| `transactions` | A filtered list | Tap through |
| `summary` | Spending summary | — |
| `requests` | Pending requests | — |
| `openScreen` | A button | Opens Transactions / Requests / QR / Insights / Settings via `Router.open` |

Each reply also carries **steps** (the tools used, in order), shown under the answer, so you can see how the assistant reached its result.

---

## Security

**Rule of thumb: client checks are signals; the backend decides.** Anything on the phone can be tampered with, so every client-side check reports risk, and the server makes the final call.

### Overview

| Area | Feature | Status |
| --- | --- | --- |
| Secrets at rest | Keychain, `WhenUnlockedThisDeviceOnly` | ✅ |
| Local auth | Face ID / passcode before payments, adding payees, turning the lock off | ✅ |
| App lock | Locks on launch and after time in background (immediately / 1 / 2 / 5 min) | ✅ |
| App switcher | `PrivacyCover` hides balances when the app isn't active | ✅ |
| Balance privacy | "Hide balances" setting | ✅ |
| Login | OAuth 2.0 **PKCE** with Amazon Cognito | 🗓️ (mock sign-in today) |
| Token refresh | `TokenRefresher` actor | 🧱 |
| Network | **Certificate / public-key pinning** | ✅ `CertificatePinner` |
| Device binding | **PKI: Secure Enclave key** signs every transfer | 🧱 `DeviceKeySigner` |
| Screenshots | Hide sensitive screens from screenshots and screen recording | 🗓️ |
| Runtime checks | **Debug / debugger detection**, jailbreak, hooking | 🧱 `SecurityMonitor` |
| Local cache | SwiftData with Data Protection `.complete`, wiped on sign-out | 🗓️ |

### ✅ Keychain

`KeychainStore` keeps the session token with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`: readable only while the phone is unlocked, never in backups, never copied to another device. Settings that aren't secret live in `UserDefaults`.

### ✅ Face ID and app lock

`BiometricAuthenticator` uses `LocalAuthentication` with a **fresh `LAContext` each time**, so an earlier success is never reused. `AppSession` decides between three phases, `signedOut`, `locked` and `unlocked`, and the lock screen sits on top of the app so unlocking returns you where you were. Turning the lock **off** needs Face ID; turning it on doesn't.

### 🗓️ Login with OAuth 2.0 + PKCE

PKCE (Proof Key for Code Exchange) protects the login redirect on a public client like a mobile app, which can't keep a client secret:

1. The app makes a random `code_verifier` and sends its SHA-256 hash (`code_challenge`) to Cognito's login page (`ASWebAuthenticationSession`).
2. Cognito returns an authorization code.
3. The app trades the code + the original `code_verifier` for tokens.

An attacker who steals the code can't use it without the verifier. Tokens go to the Keychain; `TokenRefresher` (an `actor`, so parallel requests share **one** refresh) renews them.

### ✅ Certificate pinning (public-key pinning)

TLS alone trusts any certificate signed by any CA on the phone, including a CA a user or attacker installed to read traffic (Charles, mitmproxy). Pinning makes the app trust **only the keys we list**.

How `CertificatePinner` works:

- It's the `URLSessionDelegate` of the session `APIClient` uses against AWS. It answers the server-trust challenge.
- It runs normal system validation first (`SecTrustEvaluateWithError`), then requires a certificate in the verified chain whose **SHA-256 SPKI hash** is in the pin set. Otherwise it cancels the request and reports the host. For now that's a log line; `SecurityMonitor` will collect these in M4.
- It pins **public keys, not certificates**, so a renewed certificate with the same key still passes. The hashes match `openssl x509 -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64`.
- **What's pinned:** AWS owns and renews the certificates for `*.execute-api…amazonaws.com` and Cognito, and a renewal can bring a new server key. So we pin **Amazon Root CA 1–4 + Starfield Services G2** (five pins, so a CA change on AWS's side doesn't lock users out). A proxy's CA isn't on the list, so the attack is still blocked. With a custom domain and our own certificate, we'd pin our key plus a backup key instead.
- Off in mock mode (no network). Debug builds launched with `-noPinning` skip it so Proxyman can read traffic. Release builds always pin.

### 🧱 Device binding with PKI (Secure Enclave signing)

A stolen token alone shouldn't be enough to send money. `DeviceKeySigner` ties payments to **this physical phone** using public-key cryptography:

1. On first sign-in, create a P-256 key pair **inside the Secure Enclave** (`kSecAttrTokenIDSecureEnclave`), usable only after biometrics (`.biometryCurrentSet`). The private key never leaves the chip.
2. Send the **public key** to the backend (`POST /devices`), linked to the user.
3. For every transfer, sign `amount + payee + nonce + timestamp` with the private key and send the signature in a header.
4. The Lambda verifies the signature with the stored public key, rejects reused nonces and old timestamps, and only then moves money.

Result: even with a copied token, a request from another device fails. Done when: *a transfer without a valid signature is rejected.*

### 🗓️ Screenshot and screen-recording protection

iOS doesn't let an app **block** screenshots, but it can **keep sensitive content out of them**:

- **Hide content in captures:** put sensitive views (balances, account numbers, the QR code, the receipt) inside the layer of a `UITextField` with `isSecureTextEntry = true`. iOS blanks that layer in screenshots, screen recordings, AirPlay mirroring and the app switcher. Wrapped as a SwiftUI modifier, e.g. `.screenshotProtected()` in `DesignSystem`.
- **Screen recording:** watch `UIScreen.main.isCaptured` / `UIScreen.capturedDidChangeNotification`, and cover balances while recording or mirroring is on.
- **After a screenshot:** listen for `UIApplication.userDidTakeScreenshotNotification` to show a gentle warning ("Screenshots can expose your account details") and report it to `SecurityMonitor`.
- **App switcher:** already done with `PrivacyCover` ✅.

### 🧱 Debug-mode and runtime detection (`SecurityMonitor`)

The monitor checks the environment and **reports risk; it doesn't just crash** the app. The app can then hide sensitive actions, and the backend can apply stricter limits.

| Check | How |
| --- | --- |
| **Debug build** | `#if DEBUG` compile flag; release builds strip debug-only code paths |
| **Debugger attached** | `sysctl` with `KERN_PROC_PID` and check the `P_TRACED` flag |
| **Jailbreak** | Known paths (`/Applications/Cydia.app`, `/bin/bash`, `/usr/sbin/sshd`), writing outside the sandbox, `cydia://` URL scheme |
| **Hooking / tampering** | Scan loaded images (`_dyld_image_count`, `_dyld_get_image_name`) for Frida, Substrate, libhooker; check `DYLD_INSERT_LIBRARIES` |
| **Simulator** | `#if targetEnvironment(simulator)` |
| **Pinning failure / screenshot** | Events from `CertificatePinner` and the screenshot observer |

Output: a `SecurityReport` (risk level + reasons) sent with sensitive requests and shown in Settings → Security.

### Backend rules (🗓️)

Cognito JWT checked on every call · device-bound signed transfers · atomic DynamoDB transactions (debit, credit, records, idempotency key in one write) · `Idempotency-Key` so the same payment never goes twice · daily limits and a lower cap for payees added in the last 24 h · payments only to your own payees · rate limiting · CloudWatch logs.

---

## Running the app

**Needs:** a Mac with Xcode 26+, iOS 17+ (Apple Intelligence features need iOS 26 on a supported device).

```bash
cd ios
open Kosh.xcodeproj      # Run the "Kosh" scheme
```

With no API host configured, the app runs in **demo mode** against the in-memory `MockServer`: no AWS needed. You're signed in as Rafi with seeded payees and history.

| Launch argument | Effect |
| --- | --- |
| `-mockMode` | Use `MockServer` even when an API host is set |
| `-uiTesting` | No mock delay, Face ID auto-approves, mock model, in-memory session |
| `-signedOut` | With `-uiTesting`: start on the sign-in screen |
| `-noPinning` | Debug builds only: turn off certificate pinning, to inspect traffic with a proxy |

**Face ID in the Simulator:** Features → Face ID → Enrolled, then "Matching Face" when the prompt shows.

**Live mode (later):** copy `Config.xcconfig.example` to `Config.xcconfig` and fill in the API host and Cognito IDs from `npx cdk deploy`.

---

## Testing

| Target | Covers |
| --- | --- |
| `DomainTests` | Money maths, use case rules |
| `KoshDataTests` | `APIClient`, DTO mapping, `MockServer` |
| `CoreTests` | Session phases, lock timing |
| `AITests` | Tools, mock model answers, guardrails |
| `FeaturesTests` | ViewModels |
| `DesignSystemTests` | Money formatting, components |
| `KoshUITests` | End-to-end flows with `-uiTesting` |

Run all tests from Xcode (⌘U), or a single package with `swift test` inside its folder (`KoshData` also builds for macOS).

---

## Roadmap: what's left

- [ ] **Backend**: CDK stack, Cognito, DynamoDB, Lambda functions, seed data
- [ ] **Login**: Cognito OAuth 2.0 + PKCE, `TokenRefresher`
- [ ] **Certificate pinning**: `CertificatePinner` with SPKI hashes + backup pin
- [ ] **Device key (PKI)**: Secure Enclave key, `POST /devices`, signed transfers verified in Lambda
- [ ] **Screenshot protection**: secure-layer modifier, recording detection, screenshot warning
- [ ] **Debug / jailbreak / hooking detection**: `SecurityMonitor` + `SecurityReport`
- [ ] **Local cache**: SwiftData with Data Protection `.complete`, wiped on sign-out
- [ ] **More AI**: auto-categorise, scam check before paying a new payee, split a bill (stretch)
- [ ] **CI**: GitHub Actions for the app and the backend
- [ ] **Demo**: two-device demo and a 2-minute video

See [docs/PROJECT.md](docs/PROJECT.md#roadmap) for milestones and "done when" checks.

---

## Disclaimer

Kosh is a learning and portfolio project. It is not a real bank and moves no real money. All users and balances are demo data.
