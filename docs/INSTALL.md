# Installing Floew

## From GitHub Releases (Recommended)

1. Download the latest **`Floew-*.dmg`** from [GitHub Releases](https://github.com/AmmarArief/Floew/releases/latest).
2. Open the DMG and drag **Floew.app** into **Applications**.
3. Launch **Floew** from Spotlight or `/Applications`.

Because community DMG builds are ad-hoc signed, if macOS Gatekeeper blocks the first launch, clear the quarantine attribute once:

```bash
xattr -cr /Applications/Floew.app
```

## From a Local Build

```bash
./scripts/build-dmg.sh 1.0.0
open dist/Floew-1.0.0.dmg
```

Drag **Floew.app** into **Applications**, then launch it from Spotlight or `/Applications`.

## Accessibility Permission

On first launch, Floew prompts you to grant Accessibility permission:
1. Open **System Settings → Privacy & Security → Accessibility**.
2. Enable **Floew**.

If macOS does not detect the grant after rebuilding locally (common with ad-hoc builds because the code signature changes on each build), use **Reset & Reopen Floew** inside Floew's Accessibility window, or run:

```bash
tccutil reset Accessibility com.ammar.Floew
```
