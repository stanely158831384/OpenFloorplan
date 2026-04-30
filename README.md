# RenoScannerPro Workspace

This folder contains the Reno-Scanner Pro MVP architecture scaffold.

## Structure
- `Packages/AppCore`: shared models, protocols, DI contracts, router, hardware guard, feature flags.
- `Packages/DomainServices`: measurement providers, scope intelligence, financial placeholder.
- `Packages/DataTransport`: SwiftData/in-memory repository, PDF compiler, mail handoff, package builder.
- `Packages/Presentation`: SwiftUI flow (Landing -> Intake -> Scanning -> AI Interview -> Review).
- `AppHost`: app bootstrap and Info.plist template for an iOS app target.

## Open in Xcode
1. Open `RenoScannerPro.xcworkspace`.
2. Create a new iOS App target and include `AppHost/RenoScannerProApp.swift` and `AppHost/AppBootstrap.swift`.
3. Add local package dependencies from `Packages/*`.
4. Copy values from `AppHost/Info.plist.template` into your target plist.

## Notes
- Cloud integrations are disabled by default (`FeatureFlags.cloudIntegrationsEnabled = false`).
- `GeminiNanoAdapter` is present as a plug-in slot but currently delegates to `OnDeviceScopeServiceV1`.
- Swift package tests can be run per module with `swift test` inside each package folder.
- Run all package tests with `Scripts/test_all_packages.sh`.
