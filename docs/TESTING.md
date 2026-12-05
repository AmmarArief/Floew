# Testing Floew

## Core Unit Tests

`FloewCore` has zero AppKit dependencies and runs directly with SwiftPM:

```bash
swift test
```

## Side-by-Side Testing Build

To test UI and Accessibility changes without touching your production `Floew.app` or `~/Library/Application Support/Floew/`:

```bash
./scripts/build-testing.sh --run
```

This produces `dist/Floew-testing.app` with bundle ID `com.ammar.Floew.testing` and isolated storage at `~/Library/Application Support/Floew-testing/`.
