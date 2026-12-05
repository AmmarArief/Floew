# Testing FastLaunch

## Core Unit Tests

`FastLaunchCore` has zero AppKit dependencies and runs directly with SwiftPM:

```bash
swift test
```

## Side-by-Side Testing Build

To test UI and Accessibility changes without touching your production `FastLaunch.app` or `~/Library/Application Support/FastLaunch/`:

```bash
./scripts/build-testing.sh --run
```

This produces `dist/FastLaunch-testing.app` with bundle ID `com.ammar.FastLaunch.testing` and isolated storage at `~/Library/Application Support/FastLaunch-testing/`.
