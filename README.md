# Kosh

A working P2P banking demo for iPhone, with an agentic AI assistant that runs on the device.

- What we're building and how: [docs/PROJECT.md](docs/PROJECT.md)
- How it should look: [docs/DESIGN.md](docs/DESIGN.md)
- Swift & SwiftUI for Flutter developers: [docs/SWIFTUI_FOR_FLUTTER.md](docs/SWIFTUI_FOR_FLUTTER.md)
- How SwiftUI works inside (trees, state, rendering): [docs/SWIFTUI_INTERNALS.md](docs/SWIFTUI_INTERNALS.md)
- Swift concurrency and data races vs Dart isolates: [docs/SWIFT_CONCURRENCY.md](docs/SWIFT_CONCURRENCY.md)

## Layout

| Folder | What lives here |
| --- | --- |
| `ios/App` | App entry point, dependency container, router |
| `ios/Packages` | Local Swift packages: Domain, Data, Core, AI, Features, DesignSystem |
| `ios/KoshTests`, `ios/KoshUITests` | App-level tests |
| `backend/` | AWS CDK app (TypeScript): stack, Lambda functions, seed data |
| `.github/workflows` | CI for the app and the backend |
