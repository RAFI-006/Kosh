# How SwiftUI works inside, compared with Flutter

What happens between "I changed a property" and "the pixel changed": trees, state, identity, rendering. Every idea is mapped to Flutter.

For syntax and day-to-day patterns, see [SWIFTUI_FOR_FLUTTER.md](SWIFTUI_FOR_FLUTTER.md).

> Diagrams use Mermaid. They render on GitHub; in VS Code install a Mermaid preview extension (e.g. "Markdown Preview Mermaid Support").
>
> Apple doesn't document SwiftUI's internals (the AttributeGraph is a private framework). What follows is the accepted model from Apple's WWDC talks and from tooling; names of private parts may change between iOS versions.

**Contents:** [Big picture](#1-big-picture) · [Glossary](#2-glossary) · [The three layers](#3-the-three-layers) · [Where state lives](#4-where-state-lives) · [Identity and lifetime](#5-identity-and-lifetime) · [Observation](#6-observation-how-changes-are-tracked) · [The update cycle](#7-the-update-cycle) · [Environment](#8-environment-flow) · [Navigation](#9-navigation-is-a-tree-change) · [Rendering](#10-rendering-pipeline) · [App lifecycle](#11-app-and-scene-lifecycle) · [UIKit](#12-uikit-and-storyboards) · [Debugging](#13-seeing-it-yourself) · [Summary](#14-one-page-summary)

---

## 1. Big picture

Both frameworks are **declarative**: you describe the UI for the current state, and the framework works out what to change. Both keep **three layers**: cheap descriptions, a long-lived structure that holds state, and something that draws.

```mermaid
flowchart LR
    subgraph Flutter
        direction TB
        FW["Widget tree<br/>(immutable descriptions)"] --> FE["Element tree<br/>(identity + State objects)"]
        FE --> FR["RenderObject tree<br/>(layout + paint)"]
        FR --> FI["Impeller / Skia<br/>(Flutter draws every pixel)"]
    end
    subgraph SwiftUI
        direction TB
        SV["View values<br/>(your structs + body)"] --> SA["AttributeGraph<br/>(identity + @State + dependencies)"]
        SA --> SD["Display list / layers<br/>(+ some native UIKit views)"]
        SD --> SC["Core Animation → Render server<br/>(the system draws)"]
    end
```

| Job | Flutter | SwiftUI |
| --- | --- | --- |
| Describe the UI | Widget | View (a `struct`) |
| Remember identity and state | Element + `State` | **AttributeGraph** |
| Layout and drawing | RenderObject | Layout engine → display list → **CALayers** / UIKit views |
| Put pixels on screen | Impeller inside your app | **Render server**, a separate system process |

The biggest difference is at the bottom: **Flutter paints everything itself; SwiftUI hands the work to the operating system.**

---

## 2. Glossary

| Term | What it is | Flutter equivalent |
| --- | --- | --- |
| **View** | A `struct` conforming to `View`. A description, not a thing on screen | Widget |
| **`body`** | Computed property that returns child views. Re-run when inputs change | `build()` |
| **View hierarchy** | Apple's public name for the tree of views | Widget tree |
| **AttributeGraph** | Private engine holding every view's identity, its state storage and a dependency graph of what reads what | Element tree |
| **Attribute** | One node in that graph: a view's inputs, its `body` output, a `@State` value, a layout result | Element / `State` field |
| **Identity** | How SwiftUI decides two view values are "the same view" over time | Element matching by type + position + `Key` |
| **Structural identity** | Identity from type + position in the code (`if` branch, place in a stack) | Type + position |
| **Explicit identity** | Identity you give with `.id(x)` or `ForEach(items, id:)` | `Key`, `ValueKey` |
| **Lifetime** | From when a view's identity appears in the tree until it disappears. `@State` lives exactly this long | Element mounted → unmounted |
| **Dependency** | "This view's `body` read that property." Recorded automatically | `context.watch` / `dependOnInheritedWidget` |
| **Observation** | Framework behind `@Observable` that records property reads and reports writes | `ChangeNotifier` / `Listenable` |
| **Invalidation** | Marking a node dirty because something it depends on changed | `markNeedsBuild()` |
| **Transaction** | A bundle of changes applied together, carrying the animation to use | One frame's build + `AnimationController` context |
| **Layout** | Parent proposes a size, child chooses, parent places it | Constraints down, sizes up |
| **Display list** | Flat list of drawing instructions SwiftUI produces after layout | Layer tree / `Picture` |
| **CALayer** | Core Animation's drawing unit: a bitmap or content with position, transform, opacity | `Layer` in the layer tree |
| **Core Animation** | Apple's compositing and animation framework, used by all of iOS | Flutter's compositor + Impeller |
| **Render server** | System process (part of `backboardd`) that composites every app's layers and talks to the GPU | Raster thread, but **outside** your app |
| **`UIHostingController`** | UIKit view controller that hosts a SwiftUI tree | `FlutterViewController` hosting the Flutter engine |
| **Run loop** | The main thread's event loop; SwiftUI updates once per turn / frame | Flutter's event loop + `SchedulerBinding` |
| **Frame** | One screen refresh (60 Hz or 120 Hz ProMotion) | Frame / vsync |
| **Scene** | One window of your app with its own state | No direct match (one `FlutterView`) |
| **`scenePhase`** | `.active`, `.inactive`, `.background` | `AppLifecycleState` |

---

## 3. The three layers

### Layer 1: View values (your code)

```swift
struct BalanceCard: View {
    let amount: Money
    var body: some View {
        Text(amount.formatted())
            .font(.title)
            .padding()
    }
}
```

- A `struct`: tiny, on the stack, created and thrown away constantly.
- Has **no** identity of its own and **cannot** hold state between updates. A plain `var` is reset every time.
- `.font(.title).padding()` doesn't change the `Text`. Each modifier wraps it in a new value: `ModifiedContent<ModifiedContent<Text, …>, …>`. This is why modifier **order matters**.

Flutter: a `StatelessWidget`'s `build()`. Same rules: immutable, cheap, rebuilt often.

### Layer 2: AttributeGraph (where SwiftUI remembers)

SwiftUI walks your views once and builds a **graph**: one set of nodes per view identity. It keeps that graph between updates. It stores:

- the view's **identity** (who it is over time),
- its **state storage** (`@State` values live *here*, not in the struct),
- its **dependencies** (which properties its `body` read),
- cached results (`body` output, layout sizes).

```mermaid
flowchart TB
    subgraph "View values (thrown away every update)"
        V1["HomeView struct"] --> V2["VStack"] --> V3["BalanceCard struct"]
    end
    subgraph "AttributeGraph (kept)"
        N1["HomeView node<br/>@State vm → HomeViewModel"]
        N2["VStack node"]
        N3["BalanceCard node<br/>depends on: vm.accounts"]
        N1 --> N2 --> N3
    end
    V1 -.matched by identity.-> N1
    V3 -.matched by identity.-> N3
```

Flutter: the Element tree. Same trick: Widgets are thrown away, Elements stay, and `State` hangs off the Element.

### Layer 3: Rendering (where it becomes pixels)

After layout, SwiftUI produces a **display list** and turns it into **CALayers** (and, for some controls, real **UIKit views**). Core Animation sends the layer tree to the **render server**, which draws it with the GPU. See [section 10](#10-rendering-pipeline).

---

## 4. Where state lives

The struct is recreated all the time, so `@State` can't live in it. The property wrapper is a **handle**; the value lives in the AttributeGraph.

```mermaid
flowchart LR
    S1["PayView struct #1<br/>@State amount (handle)"] -- reads/writes --> G[("AttributeGraph storage<br/>amount = '500'")]
    S2["PayView struct #2<br/>(after redraw)"] -- same handle --> G
    S3["PayView struct #3"] -- same handle --> G
```

| Wrapper | Where the value really lives | How long | Flutter |
| --- | --- | --- | --- |
| `@State` | AttributeGraph, tied to the view's identity | View's lifetime | `State` object on the Element |
| `@Binding` | Nowhere: a get/set reference to someone else's state | — | value + `onChanged` |
| `@Observable` class | Normal heap object (ARC) | While something holds a reference | `ChangeNotifier` instance |
| `@State var vm = VM()` | Graph holds the reference, so the VM lives as long as the view | View's lifetime | `ChangeNotifierProvider(create:)` |
| `@Environment` | Environment values flowing through the graph | While set above | `InheritedWidget` |
| `@AppStorage` | `UserDefaults` on disk | Across launches | `SharedPreferences` |
| `@SceneStorage` | Saved with the window's restoration data | Across app kills | `RestorationMixin` |

---

## 5. Identity and lifetime

**The rule (same as Flutter):** a view's state lives while its **identity** is in the tree. Change the identity → new view → fresh state.

### Structural identity: from position in code

```swift
if isLoading {
    ProgressView()          // identity: "branch 1 of this if"
} else {
    AccountList()           // identity: "branch 2" — created fresh each time we switch to it
}
```

Flutter: switching between two different widget types at the same position unmounts one Element and mounts another.

### Explicit identity: you name it

```swift
ForEach(transactions, id: \.id) { TransactionRow($0) }   // like ValueKey(t.id)

AccountList().id(userID)                                  // like Key(userID)
// userID changes → treated as a brand-new view → its @State is reset
```

### Lifetime diagram

```mermaid
stateDiagram-v2
    [*] --> Appears: identity enters tree
    Appears --> Alive: @State created, .onAppear, .task starts
    Alive --> Alive: body re-runs on changes (state kept)
    Alive --> Gone: identity leaves tree (pop, branch switch, .id change)
    Gone --> [*]: @State destroyed, .onDisappear, .task cancelled
```

Flutter: `initState` → many `build`s → `dispose`.

### Containers that keep hidden views alive

| Container | Views not on screen | Flutter |
| --- | --- | --- |
| `NavigationStack` | Screens below the top **stay alive** | Routes under the top in `Navigator` |
| `TabView` | Visited tabs **stay alive** | `IndexedStack` |
| `if` / `switch` | Removed branch **destroyed** | Same |
| `List`, `LazyVStack` | Off-screen rows may be destroyed / rebuilt | `ListView.builder` |

---

## 6. Observation: how changes are tracked

### SwiftUI (`@Observable`)

The `@Observable` macro rewrites every stored property so that **reading** it registers "who's reading" and **writing** it notifies exactly those readers.

```mermaid
sequenceDiagram
    participant SUI as SwiftUI
    participant Body as HomeView.body
    participant VM as HomeViewModel (@Observable)

    SUI->>Body: run body (tracking ON)
    Body->>VM: read isLoading
    VM-->>SUI: record "HomeView depends on isLoading"
    Body->>VM: read accounts
    VM-->>SUI: record "HomeView depends on accounts"
    Note over SUI: tracking OFF
    VM->>VM: errorMessage = "…" (not read by body)
    Note over SUI: no redraw
    VM->>VM: isLoading = false
    VM-->>SUI: isLoading changed
    SUI->>SUI: invalidate HomeView only
    SUI->>Body: re-run body next frame
```

### Flutter (`ChangeNotifier`)

```mermaid
sequenceDiagram
    participant W as Widget (context.watch)
    participant VM as HomeViewModel (ChangeNotifier)
    W->>VM: addListener
    VM->>VM: errorMessage = "…"
    VM->>W: notifyListeners() → rebuild (even though unused)
    VM->>VM: isLoading = false
    VM->>W: notifyListeners() → rebuild
```

| | Flutter `ChangeNotifier` | SwiftUI `@Observable` |
| --- | --- | --- |
| Who triggers | You call `notifyListeners()` | Assigning the property |
| Granularity | Whole object | **Per property** |
| Who rebuilds | Every listener | Only views whose `body` read that property |
| Fine-grained option | `context.select`, `buildWhen` | Automatic |

Only reads **inside `body`** are tracked. Reading in a button's action or in `.task` doesn't create a dependency.

---

## 7. The update cycle

What happens after `vm.isLoading = false`:

```mermaid
flowchart TB
    A["1 · State change<br/>vm.isLoading = false"] --> B["2 · Invalidate<br/>graph marks dependent nodes dirty"]
    B --> C["3 · Wait for next frame<br/>(changes in this run-loop turn are batched)"]
    C --> D["4 · Re-evaluate<br/>run body only for dirty views"]
    D --> E["5 · Diff by identity<br/>same identity → update; new → create; missing → destroy"]
    E --> F["6 · Layout<br/>only where sizes may have changed"]
    F --> G["7 · Update layers / UIKit views<br/>only what differs"]
    G --> H["8 · Core Animation commit<br/>CATransaction sent to render server"]
    H --> I["9 · Render server + GPU<br/>composite and display"]
```

| Step | Flutter |
| --- | --- |
| 1. State change | `setState` / `notifyListeners` |
| 2. Invalidate | `markNeedsBuild()` |
| 3. Next frame | `scheduleFrame()` → vsync |
| 4. Re-evaluate | `build()` on dirty Elements |
| 5. Diff | `Element.updateChild` (type + key) |
| 6. Layout | `performLayout` on dirty RenderObjects |
| 7. Update draw data | `paint` → layer tree |
| 8. Commit | Scene sent to the raster thread |
| 9. Draw | Impeller rasterises on GPU |

**Animations:** wrap a change in `withAnimation { … }` and step 1 carries an animation in its **transaction**. SwiftUI computes start and end, and Core Animation interpolates the frames **in the render server**. That's why SwiftUI animations stay smooth even if your main thread is briefly busy. Flutter runs animation ticks in the app (`AnimationController` + `Ticker`).

---

## 8. Environment flow

Environment carries values **down** the tree. It doesn't hold or change state; it delivers it.

```mermaid
flowchart TB
    Root["KoshApp<br/>@AppStorage appearance = .dark<br/>.preferredColorScheme(.dark)<br/>.environment(container)<br/>.koshResponsive()"]
    Root --> RV["RootView<br/>sees: colorScheme, container, koshScreen"]
    RV --> Home["HomeView<br/>@Environment(\.koshScreen)"]
    RV --> Pay["PayView"]
    Pay --> Card["ReviewCard<br/>.environment(\.colorScheme, .light)<br/>← override for this subtree only"]
    Card --> Btn["PrimaryButton<br/>sees: .light"]
```

| | Flutter | SwiftUI |
| --- | --- | --- |
| Provide | `Provider(create:)`, `Theme(data:)` | `.environment(obj)`, `.environment(\.key, value)` |
| Read | `context.watch<T>()`, `Theme.of(context)` | `@Environment(T.self)`, `@Environment(\.key)` |
| Override for a subtree | Nest another `Provider` / `Theme` | Apply `.environment` lower down |
| Direction | Down only | Down only |

Reading an environment value is a **dependency**. When it changes (dark mode, size, locale), only the views that read it re-run `body`.

---

## 9. Navigation is a tree change

Navigation is **state** (`router.path`). Changing it adds or removes a subtree.

```mermaid
flowchart LR
    subgraph Before["path = []"]
        NS1["NavigationStack"] --> H1["HomeView<br/>(state alive)"]
    end
    subgraph After["path = [.person('amit')]"]
        NS2["NavigationStack"] --> H2["HomeView<br/>(still alive, hidden)"]
        NS2 --> P2["PersonView<br/>(new identity → new @State)"]
    end
    Before -- "router.push(.person(id: 'amit'))" --> After
    After -- "pop: PersonView identity removed → state destroyed" --> Before
```

Under the hood, `NavigationStack` is backed by `UINavigationController`, so you get the native slide animation and swipe-back gesture for free.

| Flutter | SwiftUI |
| --- | --- |
| `Navigator.push(route)` | `router.path.append(destination)` |
| `Navigator.pop()` | `router.path.removeLast()` |
| Route = new subtree under `Overlay` | Destination = new subtree under `NavigationStack` |
| Previous route stays mounted | Previous screen stays alive |

---

## 10. Rendering pipeline

```mermaid
flowchart TB
    subgraph App["Your app process"]
        direction TB
        SUI["SwiftUI<br/>view values → AttributeGraph → layout"]
        SUI --> DL["Display list"]
        DL --> L["CALayers<br/>+ native UIKit views (UITextField, UICollectionView…)"]
        L --> CA["Core Animation<br/>CATransaction.commit()"]
    end
    subgraph Sys["System process: render server (backboardd)"]
        direction TB
        RS["Layer tree of every app + system UI"] --> GPU["Metal / GPU"]
    end
    CA -- "layer changes (IPC)" --> RS
    GPU --> Screen["Display"]
```

```mermaid
flowchart TB
    subgraph FApp["Flutter app process"]
        direction TB
        FW["Widgets → Elements → RenderObjects"] --> LT["Layer tree"]
        LT --> IMP["Impeller<br/>(raster thread)"]
        IMP --> SURF["One surface (Metal layer)"]
    end
    SURF --> SYS["iOS render server<br/>(just shows Flutter's surface)"]
    SYS --> Screen2["Display"]
```

| | Flutter | SwiftUI |
| --- | --- | --- |
| Who draws buttons, text, lists | Flutter (imitates iOS) | iOS itself |
| What iOS sees | One big surface | A real tree of layers and native views |
| Where animations run | In the app (raster thread) | In the render server |
| Accessibility, text selection, keyboard | Re-implemented by Flutter | Native |
| Looks identical on Android | Yes | iOS only |

### SwiftUI views backed by UIKit

| SwiftUI | Usually backed by |
| --- | --- |
| Whole tree | `UIHostingController` |
| `NavigationStack` | `UINavigationController` |
| `TabView` | `UITabBarController` |
| `List` | `UICollectionView` |
| `ScrollView` | `UIScrollView` |
| `TextField` | `UITextField` |
| `Text`, shapes, stacks | Drawn into layers by SwiftUI |

---

## 11. App and scene lifecycle

```mermaid
flowchart TB
    App["App (@main KoshApp)<br/>≈ Flutter main() + MaterialApp"] --> Scene["Scene (WindowGroup)<br/>one window; iPad can have several"]
    Scene --> Root["RootView + Router"]
    Root --> Tab["TabView"]
    Tab --> NS["NavigationStack per tab"]
    NS --> Screens["Screen views<br/>(each with its own @State VM)"]
```

| Event | Flutter | SwiftUI | Android (for reference) |
| --- | --- | --- | --- |
| App starts | `main()` | `@main struct KoshApp` | `Application.onCreate` |
| Screen created | `initState` | `.onAppear` / `.task` | `onCreate` / `onViewCreated` |
| Screen removed | `dispose` | `.onDisappear`, `.task` cancelled | `onDestroy` |
| App to background | `AppLifecycleState.paused` | `scenePhase == .background` | `onStop` |
| App inactive (switcher, call) | `.inactive` | `scenePhase == .inactive` | `onPause` |
| Rotation | Rebuild with new size | Re-layout; **nothing recreated** | Activity recreated by default |
| Restore after app killed | `RestorationMixin` | `@SceneStorage` | `onSaveInstanceState` |

Kosh uses `scenePhase` for the **app lock** (lock on return from background) and to **hide balances in the app switcher** (`.inactive`).

---

## 12. UIKit and storyboards

UIKit is the older, **imperative** iOS UI framework (Swift or Objective-C). Storyboards are its visual layout files. It's the iOS equivalent of Android Views + XML, before Compose. Many banking apps still use it.

| | UIKit | SwiftUI | Flutter |
| --- | --- | --- | --- |
| Style | Imperative: `label.text = "…"` | Declarative | Declarative |
| Screen | `UIViewController` | A `View` | A `Widget` |
| Layout | Auto Layout constraints / storyboard | Stacks, frames | `Column`, `Row`, constraints |
| State → UI | You update views yourself | Automatic via the graph | Automatic via `build` |
| Lists | `UITableView` + data source + cell reuse | `List` / `ForEach` | `ListView.builder` |

```mermaid
flowchart LR
    subgraph UIKit["UIKit (imperative)"]
        US["state changes"] --> UC["your code:<br/>label.text = …<br/>tableView.reloadData()"] --> UV["UIView tree"]
    end
    subgraph SwiftUIBox["SwiftUI (declarative)"]
        SS["state changes"] --> SG["AttributeGraph re-runs body + diffs"] --> SV2["layers / UIView tree"]
    end
```

They mix: `UIHostingController` puts SwiftUI inside UIKit; `UIViewRepresentable` puts a UIKit view inside SwiftUI.

---

## 13. Seeing it yourself

| Want to see | SwiftUI tool | Flutter equivalent |
| --- | --- | --- |
| Why a view redrew | `let _ = Self._printChanges()` as the first line of `body` (debug only) | DevTools "Track widget rebuilds" |
| How often `body` runs, slow views | Instruments → **SwiftUI** template | DevTools Performance |
| Main-thread hangs | Instruments → **Hangs** / Time Profiler | DevTools CPU profiler |
| The UIKit / layer tree | Xcode **Debug View Hierarchy** button | Widget Inspector |
| Layout boxes | `.border(.red)` on a view | `debugPaintSizeEnabled = true` |

```swift
var body: some View {
    let _ = Self._printChanges()   // prints e.g. "HomeView: @self, _vm changed."
    …
}
```

---

## 14. One-page summary

```mermaid
flowchart LR
    Code["Your View structs<br/>(Widget)"] -- "body" --> Graph["AttributeGraph<br/>(Element tree)<br/>identity · @State · dependencies"]
    State["@State · @Observable · @Environment<br/>(State · ChangeNotifier · InheritedWidget)"] -- "write → invalidate" --> Graph
    Graph -- "re-run dirty bodies, diff, layout" --> Layers["CALayers + UIKit views<br/>(RenderObjects + layers)"]
    Layers -- "commit" --> RS["Render server + GPU<br/>(Impeller, but system-owned)"]
```

1. **Views are descriptions** (structs), like Widgets. Never store state in a plain property.
2. **The AttributeGraph is the Element tree.** It holds identity, `@State` and who-reads-what.
3. **Identity decides lifetime.** Same identity → state kept. New identity (`if` branch, `.id`, push/pop) → fresh state.
4. **Observation is per property and automatic.** Only views whose `body` read a property redraw when it changes.
5. **Environment delivers values down** the tree; it doesn't own state.
6. **Navigation is a tree change** driven by state.
7. **The OS draws.** SwiftUI turns views into Core Animation layers and native UIKit views; the render server composites them. Flutter draws its own pixels.
