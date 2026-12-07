# Kosh

**A working P2P banking demo for iPhone, with an agentic AI assistant that runs on the device.**

*Kosh* (कोष) means "treasury". It's a place where value is kept safe.

Kosh is a functional demo, not a mock-up. Demo users have real accounts on a real AWS backend, money really moves between them, and the AI does real work inside the app.

**The demo moment:** two phones are signed in as Rafi and Amit. Rafi types *"Send Amit 500 for dinner"*. The assistant prepares the payment, Rafi confirms with Face ID, and Amit's balance updates.

> Status: planned · iOS 17+ (AI features on iOS 26+ with Apple Intelligence) · Swift 6 · AWS backend

---

## What it does

### P2P payments (the core)

| Feature | What the user can do |
| --- | --- |
| **Pay people** | Find someone by name, phone or `@handle`, enter an amount, review, confirm with Face ID |
| **Pay again** | One tap on a recent person on Home |
| **Person view** | Chat-style history with one person: sent, received, requests |
| **Request money** | Ask someone to pay; they can pay or decline |
| **Scan and My QR** | Scan a Kosh QR to pay; show your own QR to receive |
| **Receipts** | Success screen with reference number; share receipt |

### Banking basics

| Feature | What the user can do |
| --- | --- |
| **Secure login** | Sign in with OAuth 2.0 + PKCE (Amazon Cognito) |
| **App lock** | Face ID / Touch ID on launch and return, passcode fallback |
| **Home** | Account carousel, Pay again row, quick actions, "Ask Kosh" bar |
| **Transactions** | Full history, search, filters |
| **Settings** | Face ID toggle, trusted device, session timeout, hide balances, sign out |

### AI features

| Feature | What it does | How |
| --- | --- | --- |
| **Agentic assistant** | Answers questions and prepares payments, requests and splits as cards you confirm | On-device model + app tools |
| **Natural-language pay** | "Pay Amit 500 for dinner" fills in the review screen | Structured output (`PaymentIntent`) |
| **Smart insights** | Monthly summary: spending, who you paid most, changes vs last month | On-device model, numbers computed in Swift |
| **Auto-categorise** | Tags transactions (food, rent, travel, friends) and suggests notes | On-device model |
| **Scam check** | Warns before paying a new payee when the note looks like a known scam ("KYC update", "lottery") | Rules decide; model explains in plain words |
| **Split a bill** *(stretch)* | Scan a bill, pick friends, send requests | Vision text recognition + model |

---

## How the assistant works

1. You ask in chat or in the "Ask Kosh" bar.
2. The on-device model decides whether it needs app data.
3. It calls app tools, which use the same use cases as the screens.
4. Tool results go back to the model; it may call more tools.
5. It replies with structured cards (`@Generable`), not plain text.
6. The app loads real values by ID and draws SwiftUI cards.
7. Any money card needs **your tap + Face ID**. The model can never move money.

| Tool | Purpose | Access |
| --- | --- | --- |
| `getAccounts` | Accounts and balances | Read |
| `searchTransactions` | Find transactions by person, category, date | Read |
| `spendingSummary` | Totals by category or person (maths in Swift) | Read |
| `findPerson` | Resolve "Amit" to a payee | Read |
| `getPersonActivity` | History with one person | Read |
| `prepareTransfer` | Validated transfer draft | Draft only |
| `prepareRequest` | Payment request draft | Draft only |
| `openScreen` | Navigate the app | UI only |

**Example questions:** "Send Amit 500 for dinner" · "How much did I pay Priya this month?" · "Who still owes me?" · "Request 1,200 from Rahul for movie tickets" · "Where did most of my money go last month?"

**Safety rules**
- Model output never triggers a write; only the user's confirmation + Face ID does.
- Cards show values loaded by ID, so the model can't invent a balance.
- Tool arguments are validated in Swift (amount, payee, limits).
- Notes and names are untrusted text and can't trigger write tools (prompt-injection safe).
- No personal data leaves the device.
- If the model is unavailable, normal screens and search still work.

---

## Architecture

### iOS app

MVVM + Clean Architecture in local Swift packages. Dependencies point inward.

| Package | Holds |
| --- | --- |
| `Domain` | Models (`Account`, `Transaction`, `Person`, `PaymentRequest`, `Money`), repository protocols, use cases |
| `Data` | `APIClient` (async/await), DTOs, repositories, cache, mock server |
| `Core` | Keychain, biometrics, Secure Enclave signing, pinning, token-refresh actor, security monitor |
| `AI` | `ModelService` (swappable), tools, card types, `PaymentIntent` |
| `Features` | Login, Lock, Home, Pay, Person, Requests, QR, Transactions, Insights, Assistant, Settings |
| `DesignSystem` | Colours, type, cards, buttons (see `DESIGN.md`) |

### Local data

The backend owns the money. The app keeps a read-only copy for speed and offline viewing, and never decides a balance itself.

| Data | Where | Rule |
| --- | --- | --- |
| Balances, transactions, payees | SwiftData cache in `Data` | Shown at once, then refreshed from the API (stale-while-revalidate); shows "as of" time |
| Payments | Nowhere: sent straight to the API | No offline queue; if offline, the payment fails clearly |
| Tokens, device key | Keychain / Secure Enclave | This device only, never in the database |
| Settings | `UserDefaults` | Non-sensitive flags only |

- The cache file uses Data Protection (`.complete`), so it can't be read while the phone is locked.
- The cache is wiped on sign-out.
- SwiftData `@Model` types live in `Data`; `Domain` keeps plain structs, and repositories map between them.
- Added after the real API works (M3), not before.

### Backend (AWS, serverless)

| Piece | Service | Job |
| --- | --- | --- |
| Auth | Amazon Cognito | OAuth 2.0 + PKCE, JWTs, 4 seeded demo users |
| API | API Gateway (HTTP API) | Routes, JWT check on every call |
| Logic | AWS Lambda (TypeScript) | One small function per area |
| Data | DynamoDB (single table) | Users, accounts, transactions, requests, devices, idempotency keys |
| Infra | AWS CDK | Whole stack deployed with one command |
| Logs | CloudWatch | Errors and request logs |

| Endpoint | Purpose |
| --- | --- |
| `GET /me`, `GET /accounts` | Profile and balances |
| `GET /transactions?cursor=` | Paged history |
| `GET /payees`, `POST /payees` | Your payees; add one (name, account number, IFSC; Face ID in the app first) |
| `GET /people?query=` | Search your payees |
| `GET /people/{id}/activity` | Person view |
| `POST /transfers` | Send money (`Idempotency-Key` + device signature required) |
| `POST /requests`, `POST /requests/{id}/pay`, `POST /requests/{id}/decline` | Requests |
| `POST /devices` | Register the device's public key |

**Rules the backend enforces**
- **Atomic transfers:** one DynamoDB transaction debits, credits, writes both records and the idempotency key, and fails on low balance.
- **Idempotency:** the same key never pays twice.
- **Device signing:** amount, payee, nonce and timestamp signed with the Secure Enclave key and verified in Lambda.
- **Limits:** daily limit, lower cap for payees added in the last 24 hours.
- **Payees only:** money goes only to your payees. The same account and IFSC can't be added twice; requests only go to payees who are on Kosh.

---

## Security

**App:** Keychain tokens (this device only), Face ID lock, Secure Enclave device key, public-key pinning, security monitor (debugger, jailbreak, hooking: reports risk, doesn't just crash), balances hidden in screenshots and the app switcher, session timeout after 2 minutes, no secrets in the binary.

**Backend:** Cognito JWTs, device binding, signed transfers, atomic writes, idempotency, limits, rate limiting, CloudWatch logs.

**Rule of thumb:** client checks are signals; the backend decides.

---

## Project structure

```
kosh/
├─ ios/
│  ├─ App/                 KoshApp.swift, AppContainer.swift, Router.swift
│  ├─ Packages/            Domain, Data, Core, AI, Features, DesignSystem
│  ├─ KoshTests/
│  └─ KoshUITests/
├─ backend/                AWS CDK app (TypeScript)
│  ├─ lib/kosh-stack.ts
│  ├─ functions/           accounts, transactions, people, transfers, requests, devices
│  └─ seed/                demo users and history
├─ docs/                   PROJECT.md, DESIGN.md
└─ .github/workflows/      ios.yml, backend.yml
```

---

## Getting started

**Needs:** a Mac with the latest Xcode (26+), Node.js 20+, an AWS account with the AWS CLI configured, and an Apple Intelligence–capable device for AI features.

```bash
# Backend
cd backend
npm install
npx cdk deploy          # prints the API URL and Cognito IDs
npm run seed            # creates Rafi, Amit, Priya, Rahul

# iOS
cd ../ios
cp Config.xcconfig.example Config.xcconfig   # paste the API host and Cognito IDs
open Kosh.xcodeproj
```

- `-mockMode` launch argument: run without AWS (used by UI tests)
- Demo P2P: run on two simulators or devices, sign in as Rafi and Amit

---

## Roadmap

| Milestone | Goal | Done when |
| --- | --- | --- |
| **M1** Backend base | CDK stack, Cognito, DynamoDB, seed data, `GET /accounts`, `GET /transactions` | `curl` with a token returns Rafi's accounts |
| **M2** App shell | Models, `APIClient` (real + mock), Home and Transactions UI | Home shows real balances from AWS |
| **M3** Login + send money | Cognito PKCE login, Keychain, token refresh, Pay flow, `POST /transfers` | Rafi pays Amit; both balances update |
| **M4** Security | Face ID lock, device key + signed transfers, pinning, security monitor, screen protection, session timeout | Transfer fails without a valid signature |
| **M5** More P2P + tests | Requests, person view, QR, unit + UI tests, CI for app and backend | CI green on both |
| **M6** AI | Assistant + tools, natural-language pay, insights, auto-categorise, scam check | "Send Amit 500 for dinner" works end to end |
| **M7** Demo | Two-device demo, polish, 2-minute video | Demo runs without notes |

**Stretch:** split a bill from a scanned receipt · push notification "Money received" · Siri via App Intents · Evaluations for the assistant · Crashlytics / MetricKit

> Real backend + full AI in one week is tight. If time runs short, finish M1–M4 and M6 first; they make the strongest demo.

---

## Disclaimer

Kosh is a learning and portfolio project. It is not a real bank and moves no real money. All users and balances are demo data.
