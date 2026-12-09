# Kosh

A working P2P banking demo for iPhone, with an agentic AI assistant that runs **on the device**.

You add payees (name, account number, IFSC), send money to them, request money, scan QR codes, and see where your money went. An assistant answers questions in plain words and prepares payments as cards. Money only moves after **your tap + Face ID**, never because the model said so.

> **Status legend** used in this README
> ✅ built and working · 🧱 placeholder in code (type exists, logic to come) · 🗓️ planned, not in code yet

---

## Contents

1. [Architecture: Clean Architecture + MVVM](#architecture-clean-architecture--mvvm)
2. [Folder structure](#folder-structure)
3. [Intelligence: the on-device model](#intelligence-the-on-device-model)
4. [Agentic UI](#agentic-ui)
5. [Backend (AWS)](#backend-aws)
6. [Security](#security)
7. [Running the app](#running-the-app)
8. [Testing](#testing)
9. [Roadmap: what's left](#roadmap-whats-left)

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
- **`AppContainer` is the only place that knows whether we talk to AWS (the default) or to the in-memory `MockServer` (UI tests and `-mockMode`).** Everything below it sees the same `APIClient`.
- **The backend owns the money.** The app shows balances but never computes one.

> Flutter comparison: `Domain` ≈ a pure Dart package with entities + abstract repositories; `KoshData` ≈ the `data/` layer with `dio` + `fromJson`; `@Observable` ViewModel ≈ a `ChangeNotifier`/`Cubit`; `AppContainer` ≈ a `get_it`/Riverpod provider setup.

---

## Folder structure

```
Kosh/
├─ README.md
├─ docs/                              Project plan, design, Swift-for-Flutter guides
├─ backend/                           ✅ AWS CDK app (TypeScript), deployed to ap-south-1
│  ├─ lib/                            Stack: Cognito, API Gateway, Lambda, DynamoDB
│  ├─ functions/                      One Lambda per area: profile, accounts, transactions,
│  │                                  payees, people, transfers, requests (+ shared/)
│  ├─ seed/                           Demo users, accounts, payees and history
│  └─ test/                           Jest tests for the stack
├─ .github/workflows/                 🗓️ CI for app and backend
└─ ios/
   ├─ Kosh.xcodeproj
   ├─ Kosh.xcconfig, Config.xcconfig.example   API host + Cognito IDs (no secrets);
   │                                  your own Config.xcconfig is git-ignored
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
      │  │                            Session, SessionStore, CognitoSignInService ✅,
      │  │                            TokenRefresher ✅
      │  └─ Security/                 KeychainStore, BiometricAuthenticator,
      │                               CertificatePinner ✅, ScreenshotShield ✅,
      │                               SecurityMonitor (debugger ✅), DeviceKeySigner 🧱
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

## Backend (AWS)

One CDK stack, `KoshStack`, in `ap-south-1` (Mumbai). Everything is pay-per-use, so it costs close to nothing while idle.

```mermaid
flowchart LR
    App["iOS app"] -- "username + password" --> Cognito["Cognito user pool"]
    Cognito -- "access + refresh tokens" --> App
    App -- "Bearer token" --> API["API Gateway (HTTP API)<br/>JWT authorizer"]
    API --> Lambdas["Lambda (Node 24, ARM)<br/>one per area"]
    Lambdas --> DB[("DynamoDB<br/>one table")]
```

| Piece | What it does |
| --- | --- |
| **Cognito user pool** | Who the users are. No self sign-up: like a bank, the seed script creates the customers. Access tokens last 15 min, refresh tokens 30 days, and sign-out revokes the refresh token. |
| **API Gateway** | Checks the Cognito token on **every** route before any code runs. A missing or bad token gets 401 there. |
| **Lambdas** | One per area. Each takes the user id from the token's `sub`, never from the request. Read-only Lambdas get read-only table access. |
| **DynamoDB** | One table, `PK = USER#<id>`, `SK = ACCOUNT#… / TXN#… / PAYEE#… / REQ#…`. Money moves in a single transaction: debit, credit, both history rows and the idempotency record, all or nothing. |

### Routes

| Route | Lambda | Does |
| --- | --- | --- |
| `GET /me` | profile | Who the token belongs to |
| `GET /accounts` | accounts | Accounts and balances |
| `GET /transactions?cursor=` | transactions | History, newest first, 20 per page |
| `GET /payees` · `POST /payees` | payees | List your payees · add one (name, account number, IFSC) |
| `GET /people?query=` | people | Search your payees by name, handle or phone |
| `GET /people/{id}/activity` | people | Transactions and requests with one payee |
| `POST /transfers` | transfers | Pay a payee. Needs an `Idempotency-Key` header, so a retry never pays twice |
| `GET /requests` · `POST /requests` | requests | List requests · ask a payee on Kosh for money |
| `POST /requests/{id}/pay` · `/decline` | requests | Answer a request sent to you |

Errors come back as `{ "code": "...", "message": "..." }`; the app shows `message` and branches on `code`.

### Deploying

```bash
cd backend
npm install
npx cdk deploy        # prints ApiHost, UserPoolId, UserPoolClientId, TableName
npm run seed          # creates the demo users and resets their data
```

Demo users: `rafi`, `amit`, `priya`, `rahul`, all with password `Kosh1234` (set `KOSH_DEMO_PASSWORD` before seeding to change it). Each has the other three as payees, so money and requests sent between them arrive on the other side. More in [backend/README.md](backend/README.md).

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
| Login | Username + password against Amazon Cognito (`USER_PASSWORD_AUTH`) | ✅ `CognitoSignInService` |
| Token refresh | `TokenRefresher` actor, refresh on expiry and after a 401 | ✅ |
| API auth | Cognito JWT checked by API Gateway on every route | ✅ |
| Network | **Certificate / public-key pinning** | ✅ `CertificatePinner` |
| Device binding | **PKI: Secure Enclave key** signs every transfer | 🧱 `DeviceKeySigner` |
| Screenshots | The app is blacked out in screenshots, recordings and mirroring | ✅ `ScreenshotShield` |
| Runtime checks | Debugger detection with a warning at launch ✅; jailbreak, hooking 🗓️ | `SecurityMonitor` |
| Local cache | SwiftData with Data Protection `.complete`, wiped on sign-out | 🗓️ |

### ✅ Keychain

`KeychainStore` keeps the session (access and refresh tokens) with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`: readable only while the phone is unlocked, never in backups, never copied to another device. Settings that aren't secret live in `UserDefaults`.

### ✅ Face ID and app lock

`BiometricAuthenticator` uses `LocalAuthentication` with a **fresh `LAContext` each time**, so an earlier success is never reused. `AppSession` decides between three phases, `signedOut`, `locked` and `unlocked`, and the lock screen sits on top of the app so unlocking returns you where you were. Turning the lock **off** needs Face ID; turning it on doesn't.

### ✅ Sign-in with Cognito

The app has its own username and password screen and talks to Cognito directly over HTTPS (no SDK, no web login page). A phone app can't keep a secret, so the Cognito app client has none.

1. `CognitoSignInService` sends the username and password with `InitiateAuth` (`USER_PASSWORD_AUTH`). A wrong password and an unknown username give the same "Incorrect username or password.", so nobody can find out who has an account.
2. With the new access token it calls `GET /me` to learn the user's id, name and handle.
3. The `Session` (access token, refresh token, expiry) goes to the Keychain.

`TokenRefresher` is an `actor`: when several calls find the token about to expire, **one** refresh goes to Cognito and the rest wait for it. `APIClient` adds the bearer token to every call; if the API still says 401, it refreshes once and retries. When the refresh token stops working (30 days, or revoked), the app returns to sign-in with "Your session expired." Signing out revokes the refresh token on the server too.

### ✅ Certificate pinning (public-key pinning)

TLS alone trusts any certificate signed by any CA on the phone, including a CA a user or attacker installed to read traffic (Charles, mitmproxy). Pinning makes the app trust **only the keys we list**.

How `CertificatePinner` works:

- It's the `URLSessionDelegate` of the session `APIClient` uses against AWS. It answers the server-trust challenge.
- It runs normal system validation first (`SecTrustEvaluateWithError`), then requires a certificate in the verified chain whose **SHA-256 SPKI hash** is in the pin set. Otherwise it cancels the request and reports the host. For now that's a log line; `SecurityMonitor` will collect these in M4.
- It pins **public keys, not certificates**, so a renewed certificate with the same key still passes. The hashes match `openssl x509 -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64`.
- **What's pinned:** AWS owns and renews the certificates for `*.execute-api…amazonaws.com` and Cognito, and a renewal can bring a new server key. So we pin **Amazon Root CA 1–4 + Starfield Services G2** (five pins, so a CA change on AWS's side doesn't lock users out). A proxy's CA isn't on the list, so the attack is still blocked. With a custom domain and our own certificate, we'd pin our key plus a backup key instead.
- It guards both API Gateway and Cognito: sign-in and token refresh use the same pinned session. Off in mock mode (no network). Debug builds launched with `-noPinning` skip it so Proxyman can read traffic. Release builds always pin.

### 🧱 Device binding with PKI (Secure Enclave signing)

A stolen token alone shouldn't be enough to send money. `DeviceKeySigner` ties payments to **this physical phone** using public-key cryptography:

1. On first sign-in, create a P-256 key pair **inside the Secure Enclave** (`kSecAttrTokenIDSecureEnclave`), usable only after biometrics (`.biometryCurrentSet`). The private key never leaves the chip.
2. Send the **public key** to the backend (`POST /devices`), linked to the user.
3. For every transfer, sign `amount + payee + nonce + timestamp` with the private key and send the signature in a header.
4. The Lambda verifies the signature with the stored public key, rejects reused nonces and old timestamps, and only then moves money.

Result: even with a copied token, a request from another device fails. Done when: *a transfer without a valid signature is rejected.*

### ✅ Screenshot and screen-recording protection

iOS doesn't let an app **block** screenshots, but it can **keep its content out of them**. `ScreenshotShield` moves the window's layer inside the layer of a secure text field (`isSecureTextEntry`), which iOS leaves out of every capture. On screen the app works normally; a screenshot, a screen recording or AirPlay mirroring shows a black window. Because it works on the whole window, sheets and dialogs are covered too. The app switcher is covered separately by `PrivacyCover`.

### 🧱 Debug-mode and runtime detection (`SecurityMonitor`)

**Built:** debugger detection (`sysctl`, `P_TRACED`). If a debugger is attached at launch, the app shows a warning with steps to turn debug mode off before you continue. The rest of the table below is planned.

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

### Backend rules

✅ Cognito JWT checked on every call · user id taken only from the token · atomic DynamoDB transactions (debit, credit, records, idempotency key in one write) · `Idempotency-Key` so the same payment never goes twice · payments only to your own payees · full account numbers never leave the backend · CloudWatch logs (kept 30 days)

🗓️ Device-bound signed transfers · daily limits and a lower cap for payees added in the last 24 h · rate limiting

---

## Running the app

**Needs:** a Mac with Xcode 26+, iOS 17+ (Apple Intelligence features need iOS 26 on a supported device).

```bash
cd ios
open Kosh.xcodeproj      # Run the "Kosh" scheme
```

The app talks to the **live AWS backend** by default:

1. Deploy the backend and seed it (see [Deploying](#deploying)).
2. Copy `ios/Config.xcconfig.example` to `ios/Config.xcconfig` and fill in the API host and Cognito IDs that `npx cdk deploy` printed.
3. Run, and sign in as `rafi` / `Kosh1234` (or `amit`, `priya`, `rahul`).

The sign-in screen tells you which mode you're in: "Secured with Amazon Cognito and Face ID." is live; "Demo mode…" is the mock server. Settings → Mode says the same.

With no API host configured, or with `-mockMode`, the app runs against the in-memory `MockServer` instead: no AWS needed, and only `rafi` / `Kosh1234` signs in. UI tests always use it.

| Launch argument | Effect |
| --- | --- |
| `-mockMode` | Use `MockServer` even when an API host is set |
| `-uiTesting` | Mock server, no mock delay, Face ID auto-approves, mock model, in-memory session |
| `-signedOut` | With `-uiTesting`: start on the sign-in screen |
| `-noPinning` | Debug builds only: turn off certificate pinning, to inspect traffic with a proxy |
| `-noDebugWarning` | Debug builds only: skip the "debugger attached" warning |

**Face ID in the Simulator:** Features → Face ID → Enrolled, then "Matching Face" when the prompt shows.

---

## Testing

| Target | Covers |
| --- | --- |
| `DomainTests` | Money maths, use case rules |
| `KoshDataTests` | `APIClient` (incl. retry after 401), DTO mapping, `MockServer` |
| `CoreTests` | Session phases, lock timing, Cognito sign-in and errors, token refresh, pinning |
| `AITests` | Tools, mock model answers, guardrails |
| `FeaturesTests` | ViewModels |
| `DesignSystemTests` | Money formatting, components |
| `KoshUITests` | End-to-end flows with `-uiTesting` (mock server) |
| `backend/test` | The CDK stack: routes, token checks, table permissions (`npm test`) |

Run all tests from Xcode (⌘U), or a single package with `swift test` inside its folder (`KoshData` also builds for macOS).

---

## Roadmap: what's left

- [x] **Backend**: CDK stack, Cognito, DynamoDB, Lambda functions, seed data
- [x] **Login**: Cognito username + password, `TokenRefresher`, sign-out revokes the token
- [x] **Live data**: every screen loads from AWS; mock server only for UI tests
- [x] **Certificate pinning**: `CertificatePinner` with SPKI hashes of Amazon's roots
- [x] **Screenshot protection**: `ScreenshotShield` blacks out captures
- [ ] **Device key (PKI)**: Secure Enclave key, `POST /devices`, signed transfers verified in Lambda
- [ ] **Jailbreak / hooking detection**: rest of `SecurityMonitor` + `SecurityReport` (debugger detection done)
- [ ] **Backend limits**: daily limits, new-payee cap, rate limiting
- [ ] **Local cache**: SwiftData with Data Protection `.complete`, wiped on sign-out
- [ ] **More AI**: auto-categorise, scam check before paying a new payee, split a bill (stretch)
- [ ] **CI**: GitHub Actions for the app and the backend
- [ ] **Demo**: two-device demo and a 2-minute video

See [docs/PROJECT.md](docs/PROJECT.md#roadmap) for milestones and "done when" checks.

---

## Disclaimer

Kosh is a learning and portfolio project. It is not a real bank and moves no real money. All users and balances are demo data.
