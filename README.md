# Stub

A free iPhone app for tracking work write-offs. Photograph a receipt, and it gets filed under a tax category and saved to an iCloud Drive folder you pick. No account, no server, no iCloud entitlement.

- `StubCore/`: tax rules, money math, receipt reading. No UI. `swift test` runs its tests.
- `Stub/`: the SwiftUI app (iOS 26).
- `project.yml`: the Xcode project is generated with XcodeGen.

Record keeping only, not tax advice. Public Sans is used under the SIL Open Font License (`LICENSES/`).
