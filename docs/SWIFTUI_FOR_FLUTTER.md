# Swift & SwiftUI for Flutter developers

A quick reference for the iOS ideas Kosh uses, compared with Flutter / Dart, with examples from this repo.

Code marked *(planned)* shows how a part of Kosh will look; it isn't written yet.

**Contents:** [Lookup table](#1-lookup-table) · [Structs vs classes](#2-structs-vs-classes) · [let / var](#3-let-and-var) · [Access control](#4-access-control) · [Packages](#5-packages) · [Views and modifiers](#6-views-and-modifiers) · [State](#7-state) · [Dependency injection](#8-dependency-injection-and-appcontainer) · [Environment](#9-environment) · [Navigation](#10-navigation-router) · [Design system](#11-design-system) · [Async](#12-async-and-concurrency) · [Traps](#13-traps)

---

## 1. Lookup table

| Flutter / Dart | Swift / SwiftUI |
| --- | --- |
| `@freezed` / immutable model class | `struct` |
| `final` | `let` |
| `copyWith()` | `var b = a; b.x = 1` (automatic copy) |
| `==` / `hashCode` (Equatable pkg) | `: Equatable, Hashable` (compiler writes them) |
| `json_serializable` | `: Codable` |
| `sealed class` / union | `enum` with associated values |
| abstract class / interface | `protocol` |
| mixin | `protocol` + `extension` |
| `String?`, `!`, `??` | `String?`, `!`, `??`, plus `if let` / `guard let` |
| `_private` | `private` / `fileprivate` |
| package with `pubspec.yaml` | Swift package with `Package.swift` |
| `import 'package:domain/domain.dart'` | `import Domain` |
| barrel file (`export 'src/…'`) | none: mark types `public` |
| `Widget` (class) | `View` (struct) |
| `StatefulWidget` + `setState` | `@State` |
| value + `onChanged` callback | `@Binding` |
| `ChangeNotifier` / Cubit | `@Observable` class |
| `TextEditingController` | `@Bindable` + `$vm.text` |
| `Provider` / `InheritedWidget` | `@Environment` |
| `get_it` | none built in; Kosh uses `AppContainer` (composition root) |
| `initState` + async load | `.task { await vm.load() }` |
| `dispose` | `.onDisappear`, or `deinit` in a class |
| `Navigator` / `go_router` | `NavigationStack` + `NavigationPath` |
| `Theme.of(context)` | `KoshColor`, `@Environment(\.koshScreen)` |
| `MediaQuery.of(context).size` | `@Environment(\.koshScreen)` (Kosh) / `GeometryReader` |
| `Future<T>` | `async throws -> T` |
| Isolate / `Mutex` around state | `actor` |
| Garbage collector | ARC (reference counting): watch for retain cycles |

---

## 2. Structs vs classes

Dart only has classes; you fake "values" with `final` fields + `copyWith`. Swift has real value types.

| | `struct` (value) | `class` (reference) |
| --- | --- | --- |
| Assigning | Makes a copy | Shares the same object |
| Thread safety | Safe by default (`Sendable`) | Needs care |
| Inheritance | No (use protocols) | Yes |
| Use for | Data | Things with identity, shared state, lifetime |

```swift
var a = Money(minorUnits: 500, currency: .inr)
var b = a
b = Money(minorUnits: 0, currency: .inr)
// a is still 500
```

**Which type for what in Kosh**

| Kind | Swift | Kosh examples |
| --- | --- | --- |
| Data | `struct` | `Money`, `Account`, `Transaction`, `Person`, DTOs, `AppConfig` |
| Fixed set of cases | `enum` | `Router.Tab`, `Router.Destination`, `TransactionStatus` |
| Namespace for constants | `enum` with no cases | `KoshColor`, `KoshSpacing` |
| Screen state | `@Observable final class` | `HomeViewModel`, `Router`, `AppContainer` |
| Shared state used from many tasks | `actor` | `TokenRefresher` |
| Contract with several implementations | `protocol` | `AccountRepository` (real + mock) |

> Start with a struct. Use a class or actor only when you need shared identity or shared mutable state.

---

## 3. `let` and `var`

| Dart | Swift |
| --- | --- |
| `final x = 1` | `let x = 1` |
| `var x = 1` | `var x = 1` |
| `const` | no keyword; a `let` with a literal |

**Difference from Dart:** `let` on a **struct** freezes everything inside it. `let` on a **class** only freezes the reference (same as Dart `final`).

```swift
let m = Money(...)       // struct
m.minorUnits = 0         // ❌ even if minorUnits is `var`

let vm = HomeViewModel() // class
vm.isLoading = true      // ✅ object can change
vm = HomeViewModel()     // ❌ reference can't
```

Swift's `final` keyword means "can't be subclassed": `final class HomeViewModel`.

---

## 4. Access control

Dart: public by default, `_name` is private to the file. Swift: **`internal` by default** (whole module), keywords for the rest.

| Swift | Visible to | Dart |
| --- | --- | --- |
| `open` | Other modules + can subclass | public class |
| `public` | Other modules | public + exported |
| `package` | Modules in the same package | — |
| `internal` *(default)* | Same module | under `lib/src/`, not exported |
| `fileprivate` | Same file | `_name` |
| `private` | Same type | — |

Because each Kosh package is a separate module, anything another package uses needs `public`, **including the `init`** (the automatic one is internal):

```swift
public struct Money: Equatable, Hashable, Codable, Sendable {
    public let minorUnits: Int64
    public let currency: Currency

    public init(minorUnits: Int64, currency: Currency) {
        self.minorUnits = minorUnits
        self.currency = currency
    }
}
```

Read-only from outside (Dart: `_x` + getter):

```swift
public private(set) var accounts: [Account] = []
```

---

## 5. Packages

Each folder in `ios/Packages/` is an independent package, like a local Flutter package with its own `pubspec.yaml`.

| Flutter | Swift |
| --- | --- |
| `packages/domain/` | `ios/Packages/Domain/` |
| `pubspec.yaml` | `Package.swift` |
| `lib/` | `Sources/Domain/` (every file included automatically) |
| `test/` | `Tests/DomainTests/` |
| `domain: { path: ../domain }` | `.package(path: "../Domain")` |

[Features/Package.swift](../ios/Packages/Features/Package.swift) read as a pubspec:

```swift
dependencies: [
    .package(path: "../Domain"),        // domain: { path: ../domain }
    .package(path: "../Core"),
    .package(path: "../AI"),
    .package(path: "../DesignSystem"),
],
```

`Features` does **not** depend on `KoshData`, so a screen can't call the API directly. The compiler enforces Clean Architecture.

Run one package's tests without a simulator:

```bash
cd ios/Packages/Domain && swift test
```

---

## 6. Views and modifiers

| Flutter | SwiftUI |
| --- | --- |
| `class X extends StatelessWidget` | `struct X: View` |
| `build(context)` | `var body: some View` |
| `Column` / `Row` / `Stack` | `VStack` / `HStack` / `ZStack` |
| `ListView.builder` | `List` / `ForEach` in `LazyVStack` |
| `Padding(child: Text())` | `Text().padding()` |
| `SizedBox(height: 8)` | `Spacer().frame(height: 8)` or `VStack(spacing: 8)` |

```swift
// Flutter
Padding(
  padding: EdgeInsets.all(16),
  child: Text('₹1,24,500', style: TextStyle(fontWeight: FontWeight.bold)),
)

// SwiftUI
Text("₹1,24,500")
    .bold()
    .padding(16)
```

**Modifier order matters.** Each modifier wraps the view before it:

```swift
Text("Pay").padding().background(.blue)   // blue includes the padding
Text("Pay").background(.blue).padding()   // blue only behind the text
```

Views are cheap structs that SwiftUI recreates all the time. **Never keep state in a plain property**; use the wrappers below.

---

## 7. State

SwiftUI ships everything needed. Most teams (and banks) use Apple's tools with MVVM; no Bloc/Riverpod-style choice. The one big third-party option is TCA (Redux/Bloc-like).

| SwiftUI | Job | Flutter |
| --- | --- | --- |
| `@State` | Local state owned by the view | `setState` |
| `@Binding` | Child reads **and writes** parent's state | value + `onChanged` |
| `@Observable` | Shared state / view model | `ChangeNotifier`, Cubit |
| `@Bindable` | `$` bindings into an `@Observable` object | `TextEditingController` |
| `@Environment` | Injected for a whole subtree | `Provider` |

### `@State`: local

```swift
struct BalanceToggle: View {
    @State private var isHidden = false

    var body: some View {
        Button(isHidden ? "Show" : "Hide") { isHidden.toggle() } // no setState
    }
}
```

### `@Binding`: child edits parent

```swift
struct AmountField: View {
    @Binding var amount: String
    var body: some View { TextField("Amount", text: $amount) }
}

// parent
@State private var amount = ""
AmountField(amount: $amount)     // `$` passes a two-way binding
```

### `@Observable`: view model *(planned)*

```swift
@MainActor
@Observable
public final class HomeViewModel {
    public private(set) var accounts: [Account] = []
    public private(set) var isLoading = false

    private let getAccounts: GetAccountsUseCase
    public init(getAccounts: GetAccountsUseCase) { self.getAccounts = getAccounts }

    public func load() async {
        isLoading = true               // no notifyListeners()
        defer { isLoading = false }
        accounts = (try? await getAccounts()) ?? []
    }
}

public struct HomeView: View {
    @State private var vm: HomeViewModel     // view owns the VM
    public init(viewModel: HomeViewModel) { _vm = State(initialValue: viewModel) }

    public var body: some View {
        Group {
            if vm.isLoading { ProgressView() }
            else { ForEach(vm.accounts) { AccountCard(account: $0) } }
        }
        .task { await vm.load() }            // like initState + async call
    }
}
```

**How updates work:** while `body` runs, SwiftUI records which properties it **read**. When one of those changes, only the views that read it are redrawn. `ChangeNotifier.notifyListeners()` rebuilds every listener; SwiftUI tracks each property separately.

### `@Bindable`: form fields on a view model

Real Kosh code, [Router.swift](../ios/App/Router.swift):

```swift
struct RootView: View {
    @Bindable var router: Router

    var body: some View {
        TabView(selection: $router.selectedTab) { … }   // writes back into router
    }
}
```

### Who owns what

| Situation | Write |
| --- | --- |
| View creates the VM | `@State private var vm = …` |
| VM passed in, read only | `let vm: HomeViewModel` (tracking still works) |
| VM passed in, need `$vm.x` | `@Bindable var vm: HomeViewModel` |
| App-wide object | `.environment(obj)` at root, `@Environment(Type.self) var obj` below |

### Old API: read it, don't write it

Before iOS 17: `ObservableObject`, `@Published`, `@StateObject`, `@ObservedObject`, `@EnvironmentObject`. You'll see it in tutorials and older bank code. Kosh targets iOS 17+, so use `@Observable` only.

---

## 8. Dependency injection and `AppContainer`

No built-in `get_it`. Kosh uses **manual constructor injection** with one **composition root**: [AppContainer.swift](../ios/App/AppContainer.swift).

| get_it | Kosh |
| --- | --- |
| Register in `main.dart` | Build in `AppContainer.init` |
| `getIt<AccountRepo>()` anywhere (pull) | Passed in through `init` (push) |
| Forgot to register → runtime crash | Forgot to pass → compile error |
| Override in tests via global reset | Pass a fake to `init` |

```swift
// AppContainer (planned additions)
@MainActor @Observable
final class AppContainer {
    let config: AppConfig
    let router: Router
    let accountRepository: AccountRepository          // Domain protocol

    init(config: AppConfig, router: Router = Router()) {
        self.config = config
        self.router = router
        self.accountRepository = config.isMockMode    // pick mock vs real here
            ? MockAccountRepository()
            : RemoteAccountRepository(client: APIClient(baseURL: config.apiBaseURL!))
    }

    func makeHomeViewModel() -> HomeViewModel {
        HomeViewModel(getAccounts: GetAccountsUseCase(repository: accountRepository))
    }
}

// Router
HomeView(viewModel: container.makeHomeViewModel())

// Test: no container needed
let vm = HomeViewModel(getAccounts: GetAccountsUseCase(repository: FakeAccountRepository()))
```

**Rules**
- Only the **App** target imports `KoshData`; it's the one place that knows concrete types.
- Only root views and `Router` touch `AppContainer`. Reading it with `@Environment` deep inside a screen turns it back into a service locator.
- Pass time and IDs in too (a `now: () -> Date`, a `makeID: () -> UUID`), so limit and idempotency tests are repeatable.

### Libraries for bigger apps (not used in Kosh)

| Library | Flutter feel | Solves |
| --- | --- | --- |
| **Factory** | `get_it`, but compiler-checked | Big containers, passing deps through many layers, scopes, many teams |
| **swift-dependencies** | Riverpod `ProviderScope(overrides:)` | Overriding one dependency (time, UUID, a repo) per test |
| **Swinject** | `get_it` (string/type registry) | Older style; runtime errors if not registered |

---

## 9. Environment

`@Environment` = `Provider` / `InheritedWidget`: a value set high in the tree, read anywhere below.

Two kinds:

**Your own `@Observable` object.** From [KoshApp.swift](../ios/App/KoshApp.swift):

```swift
RootView(router: container.router)
    .environment(container)                      // provide

@Environment(AppContainer.self) private var container   // read
```

**A value with a key.** From [KoshScreen.swift](../ios/Packages/DesignSystem/Sources/DesignSystem/Utils/KoshScreen.swift):

```swift
public extension EnvironmentValues {
    var koshScreen: KoshScreen {
        get { self[KoshScreenKey.self] }
        set { self[KoshScreenKey.self] = newValue }
    }
}

@Environment(\.koshScreen) private var screen          // read, like MediaQuery.of(context)
```

Apple's built-in ones work the same way: `\.dismiss`, `\.colorScheme`, `\.scenePhase` (app went to background: used for the app lock).

---

## 10. Navigation (`Router`)

| Flutter | SwiftUI |
| --- | --- |
| `Navigator.push` | `path.append(destination)` |
| `Navigator.popUntil(first)` | `path = NavigationPath()` |
| `go_router` route table | `.navigationDestination(for:)` + an enum |
| `BottomNavigationBar` | `TabView` |

From [Router.swift](../ios/App/Router.swift):

```swift
@MainActor @Observable
final class Router {
    enum Destination: Hashable { case person(id: String), requests, qr }

    var selectedTab: Tab = .home
    var path = NavigationPath()

    func push(_ d: Destination) { path.append(d) }
    func popToRoot() { path = NavigationPath() }
}

NavigationStack(path: $router.path) {
    HomeView()
        .navigationDestination(for: Router.Destination.self, destination: destinationView)
}
```

Navigation is just state: change `router.path` and the screen changes. The AI `openScreen` tool will call `router.push(...)`.

---

## 11. Design system

Lives in the `DesignSystem` package. Rules come from [DESIGN.md](DESIGN.md).

| Flutter | Kosh |
| --- | --- |
| `ThemeData.colorScheme` | `KoshColor` |
| `TextTheme` | `KoshFont` |
| spacing constants | `KoshSpacing` |
| `MediaQuery` + ScreenUtil | `KoshScreen` via `@Environment(\.koshScreen)` |
| shared widgets | `Components/` (`PrimaryButton`, `BalanceCard`, …) |

**Tokens** are a caseless `enum` with `static let`, so nobody can create one ([KoshColor.swift](../ios/Packages/DesignSystem/Sources/DesignSystem/Tokens/KoshColor.swift)):

```swift
public enum KoshColor {
    public static let primary = Color(hex: 0x3730A3)
    public static let success = Color(hex: 0x16A34A)  // credits
    public static let moneyOut = Color(hex: 0x0F172A) // debits: deliberately not red
}

Text("+₹500").foregroundStyle(KoshColor.success)
```

**Responsive sizing.** Set once at the root with `.koshResponsive()`, then:

```swift
@Environment(\.koshScreen) private var screen

Text("₹1,24,500")
    .font(.system(size: screen.font(34), weight: .bold))
    .frame(height: screen.h(180))
    .koshContentColumn()        // standard side margins, max width on iPad
```

**Custom modifier** = a reusable wrapper widget in Flutter:

```swift
public extension View {
    func koshCard() -> some View {
        padding(16)
            .background(KoshColor.card)
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

VStack { … }.koshCard()
```

**Components** are public structs with a public `init`:

```swift
public struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    public init(_ title: String, action: @escaping () -> Void) { … }
    public var body: some View { Button(title, action: action) /* styled */ }
}
```

---

## 12. Async and concurrency

| Dart | Swift |
| --- | --- |
| `Future<T> f() async` | `func f() async throws -> T` |
| `await f()` | `try await f()` |
| `try / catch` | `do { try await f() } catch { … }` |
| fire and forget | `Task { await f() }` |
| `initState` load | `.task { await vm.load() }` (cancelled when view leaves) |
| `Future.wait([a, b])` | `async let a = …; async let b = …; await (a, b)` |
| Isolate / lock | `actor` |
| UI thread | `@MainActor` (put it on view models) |

`actor` example *(planned)*: if five API calls get a 401 at once, only one token refresh runs.

```swift
actor TokenRefresher {
    private var refreshTask: Task<String, Error>?

    func validToken() async throws -> String {
        if let task = refreshTask { return try await task.value }   // join the running one
        let task = Task { try await refresh() }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }
}
```

Swift 6 checks data races at compile time: types crossing threads must be `Sendable` (structs of values are, automatically).

---

## 13. Traps

| Trap | Fix |
| --- | --- |
| Other package can't create your struct | Add `public init` |
| Field not visible from other package | Each property needs `public` |
| State resets when parent redraws | Hold it in `@State`, not a plain `var` |
| `$vm.text` doesn't compile | Declare `@Bindable var vm` (or own it with `@State`) |
| Memory leak in a closure in a class | `[weak self]` (ARC can't free cycles) |
| UI updated off main thread warning | Mark the view model `@MainActor` |
| Using `Double` for money | `Int64` minor units or `Decimal` |
| Copying old `@Published` tutorial code | Translate to `@Observable` |
| Modifiers look wrong | Check their order |
