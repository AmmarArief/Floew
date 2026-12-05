# Contributing to Floew

Contributions are welcome!

## Local Setup

1. Clone the repo and verify tests pass:
   ```bash
   swift test
   ```
2. Build and launch the side-by-side testing build:
   ```bash
   ./scripts/build-testing.sh --run
   ```
3. Before opening a PR, verify both `swift test` and an unsigned Xcode build succeed:
   ```bash
   xcodebuild -project FloewApp/FloewApp.xcodeproj -scheme Floew -configuration Debug CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
   ```
