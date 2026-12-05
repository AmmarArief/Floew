# Installing Floew

## From a Local Build

```bash
./scripts/build-dmg.sh 1.0.0
open dist/Floew-1.0.0.dmg
```

Drag **Floew.app** into **Applications**, then launch it from Spotlight or `/Applications`.

## Accessibility Permission

On first launch, Floew will prompt you to grant Accessibility permission:
1. Open **System Settings → Privacy & Security → Accessibility**.
2. Enable **Floew**.

If macOS does not detect the grant after rebuilding locally (common with ad-hoc builds because the code signature changes on each build), reset the stale TCC entry and relaunch:

```bash
tccutil reset Accessibility com.ammar.Floew
```
