# Swift concurrency and data races, compared with Dart isolates

Why two pieces of code running at once can corrupt data, how Dart avoids it with isolates, and how Swift avoids it with actors and `Sendable` while still sharing memory. Every idea is mapped to Dart / Flutter.

For syntax and day-to-day patterns, see [SWIFTUI_FOR_FLUTTER.md](SWIFTUI_FOR_FLUTTER.md). For how SwiftUI updates the screen, see [SWIFTUI_INTERNALS.md](SWIFTUI_INTERNALS.md).

> Diagrams use Mermaid. They render on GitHub; in VS Code install a Mermaid preview extension (e.g. "Markdown Preview Mermaid Support").
>
> Kosh builds in **Swift 6 language mode** (`SWIFT_VERSION = 6.0`, packages on `swift-tools-version: 6.0`). In this mode data-race mistakes are **compile errors**, not warnings. Behaviour described here is Swift 6.0; later changes are marked.

**Contents:** [The problem](#1-the-problem-a-data-race) · [Glossary](#2-glossary) · [Dart's answer](#3-darts-answer-dont-share-memory) · [Swift's answer](#4-swifts-answer-share-memory-but-prove-its-safe) · [Isolation domains](#5-isolation-domains-swifts-isolates) · [Sendable](#6-sendable-what-may-cross-a-boundary) · [Actors](#7-actors-a-mini-isolate-that-shares-the-heap) · [MainActor](#8-mainactor-the-ui-thread) · [Tasks](#9-tasks-where-code-runs) · [Kosh walkthrough](#10-kosh-walkthrough-paying-someone) · [Races Swift can't stop](#11-races-the-compiler-cant-catch) · [Escape hatches](#12-escape-hatches) · [Errors](#13-compiler-errors-and-fixes) · [Summary](#14-one-page-summary)

---

## 1. The problem: a data race

A **data race** happens when:

1. two threads touch the **same memory**,
2. **at the same time**,
3. and **at least one of them writes**.

Simple picture: two people editing the same line of a shared notebook with no rule about who goes first. One person's change can wipe out the other's, or the line ends up half-and-half.

```swift
final class Wallet {
    var balance = 100
}

let wallet = Wallet()

// Two threads, same object, both writing:
DispatchQueue.global().async { wallet.balance -= 30 }
DispatchQueue.global().async { wallet.balance -= 50 }
// Expected 20. Could end up 70 or 50.
```

`balance -= 30` is really three steps: **read** 100, **subtract**, **write** 70. If both threads read 100 before either writes, one subtraction is lost:

```mermaid
sequenceDiagram
    participant A as Thread A (-30)
    participant M as balance in memory
    participant B as Thread B (-50)
    A->>M: read 100
    B->>M: read 100
    A->>M: write 70
    B->>M: write 50
    Note over M: Final 50. The -30 is lost.
```

In a banking app that is a wrong balance. Worse, races on things like arrays or dictionaries can **crash** or corrupt memory. And they're random: they may pass every test and appear only on a user's phone.

**Swift 6 refuses to compile the code above.** The rest of this document explains how.

---

## 2. Glossary

| Term | What it is | Dart equivalent |
| --- | --- | --- |
| **Thread** | A path of execution the CPU runs. Many can run at once on different cores | Hidden; each isolate has its own |
| **Heap / shared memory** | Where objects (class instances) live. In Swift, **all threads share one heap** | Each isolate has **its own** heap |
| **Data race** | Same memory, same time, at least one write, no coordination | Impossible between isolates |
| **Race condition** | Wrong result because of *timing order*, even without a data race | Possible in Dart too (async gaps) |
| **Concurrency domain / isolation domain** | A "zone" where code runs one piece at a time: the main actor, one actor, or non-isolated code | An isolate |
| **`actor`** | A type that protects its own state by running one call at a time | A small isolate, but sharing the heap |
| **`@MainActor`** | The isolation domain of the main (UI) thread | The main (UI) isolate |
| **`Sendable`** | "This value is safe to pass to another domain" | A message `SendPort.send` accepts |
| **`Task`** | A unit of async work | Roughly an un-awaited `Future` |
| **`await`** | A point where this code may pause and let other code run | Same meaning as in Dart |
| **Cooperative thread pool** | A small set of background threads Swift runs async code on (about one per CPU core) | Isolate worker threads |
| **Actor hop** | Moving execution from one domain to another (e.g. background → main) | Sending a message to another isolate |
| **Reentrancy** | While an actor waits at an `await`, it may start running another call | Another event running in the gap of an `await` in Dart |

---

## 3. Dart's answer: don't share memory

Dart prevents data races **by design**: isolates never share mutable memory.

```mermaid
flowchart LR
    subgraph I1["Main isolate"]
        H1["Own heap<br/>(widgets, state)"]
        E1["Event loop<br/>(one thing at a time)"]
    end
    subgraph I2["Worker isolate"]
        H2["Own heap"]
        E2["Event loop"]
    end
    I1 -- "SendPort.send(msg)<br/>msg is COPIED" --> I2
    I2 -- "result COPIED back" --> I1
```

- Each isolate has its **own heap** and a **single-threaded event loop**. Inside one isolate, only one piece of Dart code runs at a time.
- To talk to another isolate you **send a message**. The message is copied (deep copy), so the other side gets its own object.
- Some things can't be sent (an open `Socket`, a `ReceivePort`, ...). Dart finds out **at runtime** and throws.

```dart
// Heavy work off the UI isolate
final total = await Isolate.run(() {
  return transactions.fold<int>(0, (sum, t) => sum + t.amountPaise);
}); // `transactions` was copied into the new isolate
```

**Trade-off:** safe and simple, but copying big data costs time and memory, and you can't have two isolates work on the same object.

---

## 4. Swift's answer: share memory, but prove it's safe

Swift threads **share one heap**. There's no copying when work moves to another thread, so it's fast, but nothing *physically* stops two threads from touching the same object.

So Swift adds a **compile-time proof**:

```mermaid
flowchart TB
    subgraph Heap["ONE shared heap"]
        O1["Wallet object"]
        O2["TransferDraft copies"]
    end
    MA["@MainActor<br/>(UI thread)"] --- Heap
    AC["actor TokenRefresher"] --- Heap
    NI["Non-isolated async code<br/>(thread pool)"] --- Heap
    C{{"Compiler checks every<br/>value crossing a domain:<br/>is it Sendable?"}}
    MA -.-> C
    C -.-> NI
```

The rules, in plain words:

1. Code is split into **isolation domains** (section 5). Inside one domain, only one thing runs at a time, so no races there.
2. When a value **moves between domains**, it must be **`Sendable`** (section 6): either a copy (struct), immutable, or protected (actor).
3. **Mutable shared state** must live inside an **actor** (section 7), so access is one-at-a-time.

The compiler checks all of this. If it builds in Swift 6 mode, it has no data races (unless you used an escape hatch, section 12).

| | Dart | Swift |
| --- | --- | --- |
| Memory | Separate heap per isolate | One shared heap |
| Passing data | Copied | Shared (no copy) or copied for structs |
| Safety check | Runtime (`send` throws) | **Compile time** (`Sendable`) |
| Protecting state | Keep it in one isolate | Keep it in one actor |
| Cost of crossing | Copy the message | Almost free (a thread hop) |

---

## 5. Isolation domains: Swift's "isolates"

An **isolation domain** is Swift's version of an isolate *without* a separate heap. There are three kinds:

| Domain | Who's in it | Runs on | Dart mapping |
| --- | --- | --- | --- |
| **`@MainActor`** | View models, UI code | The main thread | Main (UI) isolate |
| **An `actor` instance** | That actor's methods and properties | Any pool thread, one call at a time | A worker isolate holding some state |
| **Non-isolated** | Plain `async` functions, structs, use cases | The cooperative thread pool | Code inside `Isolate.run` |

Rule of thumb: **inside a domain, code runs one at a time. Across domains, code runs in parallel**, so only `Sendable` values may cross.

```swift
@MainActor final class PayViewModel { ... }      // domain: main actor
actor TokenRefresher { ... }                      // domain: this actor
struct SendMoneyUseCase { func execute(...) async } // non-isolated
```

Crossing a domain always needs `await`, because you might have to wait your turn:

```swift
let token = await refresher.validToken()  // hop into the actor's domain
```

Same idea as Dart, where talking to another isolate is always async.

---

## 6. `Sendable`: what may cross a boundary

`Sendable` is a **marker protocol**: no methods, no runtime cost. It tells the compiler: "sharing this between domains can't cause a race."

### What's Sendable

| Kind | Sendable when... | Why it's safe |
| --- | --- | --- |
| `struct` / `enum` | every stored property is Sendable | Each side gets **its own copy** (like a Dart message) |
| `final class` | all properties are `let` and Sendable | Shared, but **nobody can change it** |
| Class with `var` | **No** | Shared **and** changeable: the race recipe |
| `actor` | Always | Changes happen one at a time |
| `@MainActor` class | Always | Everything happens on the main thread |
| Closure | Marked `@Sendable`, captures only Sendable values | A closure carries what it captures |
| `Int`, `String`, `UUID`, `Date`, `Decimal`, arrays/optionals of Sendable | Always | Standard library |

### Kosh example

```swift
public struct TransferDraft: Identifiable, Hashable, Sendable {
    public let id: UUID                  // Sendable
    public let fromAccountID: Account.ID // Sendable
    public let payee: Person             // Person is a Sendable struct
    public let amount: Money             // Money is a Sendable struct
    public let note: String?             // Sendable
}
```

The compiler checks every property. If someone later added a mutable class to `Person`, `Person` **and** `TransferDraft` would both stop compiling.

### Why it's written out explicitly

Swift infers `Sendable` for **non-public** structs and enums. Domain types are `public` (used from other packages), and for public types Swift won't guess: being Sendable is a promise to every caller. So in `Domain` every model and every repository protocol says `Sendable` explicitly.

### Struct copies vs class sharing

```swift
struct DraftValue { var amount: Int }
final class DraftRef { var amount: Int = 0 }

var a = DraftValue(amount: 100)
var b = a          // COPY
b.amount = 5000    // a.amount is still 100

let x = DraftRef()
let y = x          // SAME object
y.amount = 5000    // x.amount is now 5000 too
```

A struct behaves like a Dart isolate message: the other side can't affect your copy. A class behaves like a shared object, which is why classes need extra rules.

---

## 7. Actors: a mini-isolate that shares the heap

An **actor** is a class-like type with a built-in queue: **only one call runs inside it at a time**. Its stored properties can only be touched from inside.

Fixing the wallet from section 1:

```swift
actor Wallet {
    private(set) var balance = 100

    func withdraw(_ amount: Int) {
        balance -= amount   // no other call can run in between
    }
}

let wallet = Wallet()
async let a: Void = wallet.withdraw(30)
async let b: Void = wallet.withdraw(50)
_ = await (a, b)
print(await wallet.balance) // always 20
```

```mermaid
sequenceDiagram
    participant A as Task A
    participant W as actor Wallet (queue)
    participant B as Task B
    A->>W: withdraw(30)
    B->>W: withdraw(50) (waits its turn)
    W-->>A: done, balance 70
    W-->>B: done, balance 20
```

The Dart version needs a whole isolate and message passing:

```dart
// Dart: state lives in one isolate; others send it messages.
// Safe, but every call is a copied message through a port.
```

| | Dart isolate | Swift actor |
| --- | --- | --- |
| Own heap | Yes | No (shared heap) |
| One thing at a time | Yes | Yes |
| Cost to create | Heavy (ms, memory) | Light (just an object) |
| Calling it | `SendPort` messages | Normal method call with `await` |
| How many you'd make | A few | As many as you need |

### Kosh: `TokenRefresher`

If five API calls get a `401` at the same moment, we want **one** token refresh, not five. That's shared mutable state ("is a refresh running?"), so it lives in an actor (`ios/Packages/Core/Sources/Core/Auth/TokenRefresher.swift`, planned):

```swift
public actor TokenRefresher {
    private var refreshTask: Task<String, Error>?

    public func validToken() async throws -> String {
        if let task = refreshTask { return try await task.value } // join the running one
        let task = Task { try await refresh() }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }
}
```

---

## 8. `@MainActor`: the UI thread

UIKit and SwiftUI must only be touched from the **main thread**. `@MainActor` is a single, app-wide actor tied to that thread.

```swift
@MainActor @Observable
final class PayViewModel {
    var isSending = false
    var receipt: Transaction?
}
```

- Every property and method runs on the main thread.
- A `@MainActor` class is automatically `Sendable` (all access is serialised).
- Calling it from background code needs `await` (a hop back to main).

Dart parallel: the main isolate where all widget code runs. Difference: in Dart you *can't* run code elsewhere without a new isolate; in Swift, non-isolated async code runs on background threads **by default** (in Swift 6.0), and `@MainActor` pins things to the UI thread.

> Swift 6.2 added an opt-in setting to make code `@MainActor` by default, and `@concurrent` to explicitly move work off it. Kosh is on 6.0 settings, so neither applies yet.

---

## 9. Tasks: where code runs

| Swift | Runs in | Dart mapping |
| --- | --- | --- |
| `Task { ... }` | **Same domain as where it was created** (from a `@MainActor` method → main actor) | `Future(() { ... })` in the same isolate |
| `Task.detached { ... }` | No domain (thread pool) | `Isolate.run`, minus the copying |
| `async let x = f()` | Child task, runs in parallel | `Future.wait` |
| `.task { }` view modifier | Main actor, cancelled when view disappears | `initState` + cancel in `dispose` |
| A non-isolated `async func` | Thread pool (Swift 6.0) | Code in a worker isolate |

### Example: heavy work off the UI thread

Dart:

```dart
final total = await Isolate.run(() => sumPaise(transactions)); // copies the list
```

Swift:

```swift
// Non-isolated: runs on the thread pool, not the main thread.
nonisolated func sumPaise(_ items: [Transaction]) async -> Int64 {
    items.reduce(0) { $0 + $1.amount.paise }
}

@MainActor func showTotal() async {
    total = await sumPaise(transactions) // [Transaction] is Sendable: no copy of objects needed
}
```

The array of structs is `Sendable`, so it crosses safely. Swift arrays are copy-on-write: no actual copying happens unless someone changes it.

---

## 10. Kosh walkthrough: paying someone

Following one `TransferDraft` from the button tap to the backend:

```mermaid
sequenceDiagram
    participant UI as PayView (@MainActor)
    participant VM as PayViewModel (@MainActor)
    participant UC as SendMoneyUseCase (non-isolated, Sendable)
    participant R as TransferRepository (Sendable)
    participant N as URLSession (thread pool)
    UI->>VM: confirm(draft)
    VM->>UC: await execute(draft)  [draft crosses: must be Sendable]
    UC->>R: await send(draft)
    R->>N: await data(for: request)
    N-->>R: response
    R-->>UC: Transaction  [crosses back: must be Sendable]
    UC-->>VM: Transaction (back on main actor)
    VM-->>UI: receipt shown
```

```swift
@MainActor @Observable
final class PayViewModel {
    private let sendMoney: SendMoneyUseCase
    var isSending = false
    var receipt: Transaction?

    func confirm(_ draft: TransferDraft) async {
        guard !isSending else { return }    // double-tap guard (see section 11)
        isSending = true
        defer { isSending = false }
        do {
            receipt = try await sendMoney.execute(draft) // hop off main, then back
        } catch { /* show error */ }
    }
}
```

What each piece guarantees:

| Piece | Why it's safe |
| --- | --- |
| `TransferDraft` | Immutable `Sendable` struct. The network code gets a copy; nobody can change the amount after the user confirmed it |
| `SendMoneyUseCase: Sendable` | A struct holding only a `Sendable` repository. Can be called from any domain |
| `TransferRepository: Sendable` | Protocol requirement, so **every** implementation (real, fake, mock) must be thread-safe |
| `Transaction` | `Sendable` struct, safe to return to the main actor |
| `PayViewModel` | `@MainActor`: `isSending` and `receipt` only change on the main thread |

The assistant's `prepareTransfer` tool may build a draft off the main thread. Because `TransferDraft` is `Sendable`, handing it to the main-actor confirm screen compiles and is safe.

---

## 11. Races the compiler can't catch

Swift 6 stops **data races** (memory corruption). It does **not** stop **logic races**: wrong results because things happened in an unexpected order. Dart has the same problem inside one isolate.

### Actor reentrancy

While an actor is paused at an `await`, **another call can run inside it**.

```swift
actor Wallet {
    var balance = 100

    func withdraw(_ amount: Int) async throws {
        guard balance >= amount else { throw WalletError.insufficient }
        try await api.confirm(amount)   // ⚠️ paused; another withdraw can run now
        balance -= amount               // balance may have changed meanwhile
    }
}
```

Two `withdraw(80)` calls could both pass the `guard` and take the balance to `-60`.

**Fix:** do the check and the change with **no `await` between them**, or re-check after the `await`:

```swift
func withdraw(_ amount: Int) async throws {
    guard balance >= amount else { throw WalletError.insufficient }
    balance -= amount                   // reserve first, synchronously
    do { try await api.confirm(amount) }
    catch { balance += amount; throw error } // undo on failure
}
```

Dart has exactly the same trap:

```dart
Future<void> withdraw(int amount) async {
  if (balance < amount) throw Insufficient();
  await api.confirm(amount);   // other events run here
  balance -= amount;
}
```

### Double tap on "Pay"

Two taps → two `confirm` calls on the main actor. No data race, but two payments. Kosh defends twice:

1. `isSending` guard in the view model (UI level).
2. `TransferDraft.id` is the `Idempotency-Key`, so the backend ignores a repeat of the same draft (server level).

---

## 12. Escape hatches

Use only when you truly need them, with a comment explaining why.

| Tool | What it does | When |
| --- | --- | --- |
| `@unchecked Sendable` | "Trust me, I protect this class myself" (e.g. with a lock). Compiler stops checking | Wrapping an old thread-safe class |
| `Mutex` (`Synchronization`, iOS 18+) | A lock around a value | Tiny, synchronous shared state where an actor is overkill |
| `nonisolated(unsafe) var` | Turns off checks for one variable | Almost never |
| `sending` parameter | Pass a **non**-Sendable value if the caller gives it up completely | Handing off a freshly made object (closest thing to Dart's `Isolate.exit` transfer) |
| `@preconcurrency import` | Silences warnings from a library not yet updated for Swift 6 | Third-party SDKs |

Swift 6 also understands simple hand-offs on its own ("region-based isolation"): if you create a non-Sendable object and never use it again after passing it to another domain, the compiler allows it.

---

## 13. Compiler errors and fixes

| Error (shortened) | Meaning | Fix |
| --- | --- | --- |
| *Capture of 'x' with non-sendable type in a `@Sendable` closure* | A `Task` / closure grabbed a mutable class | Make the type a struct, an actor, or `@MainActor` |
| *Stored property 'p' of 'Sendable'-conforming struct has non-sendable type* | One field breaks the promise | Make that field's type `Sendable` |
| *Main actor-isolated property can not be referenced from a nonisolated context* | Touching UI state from background code | `await` it, or mark the caller `@MainActor` |
| *Actor-isolated property can not be mutated from outside the actor* | Changing actor state directly | Add a method on the actor and `await` it |
| *Sending 'x' risks causing data races* | You passed a non-Sendable value and still use it after | Stop using it after passing, or make it `Sendable` |
| *Static property 'shared' is not concurrency-safe* | A global/static `var` is shared mutable state | Make it `let`, put it in an actor, or `@MainActor` |

---

## 14. One-page summary

| Idea | Dart / Flutter | Swift |
| --- | --- | --- |
| How safety is achieved | Don't share memory | Share memory, prove safety at compile time |
| Unit of isolation | Isolate (own heap + event loop) | Isolation domain: `@MainActor`, an `actor`, or non-isolated |
| UI thread | Main isolate | `@MainActor` |
| Protected mutable state | State kept inside one isolate | `actor` |
| What can be passed | Messages that can be copied (checked at runtime) | `Sendable` values (checked at compile time) |
| Cost of passing | Deep copy | Usually none |
| Background work | `Isolate.run` / `compute` | Non-isolated `async func`, `Task.detached` |
| Logic races at `await` | Possible | Possible (actor reentrancy) |

**Rules we follow in Kosh:**

1. Domain models are **immutable `Sendable` structs**.
2. Repository protocols and use cases are **`Sendable`**.
3. View models are **`@MainActor @Observable`** classes.
4. Shared mutable state outside the UI (token refresh, caches) lives in an **`actor`**.
5. Never change state across an `await` without re-checking it.
6. Money-moving calls are **idempotent** (`TransferDraft.id`), because no compiler can stop a double tap.
