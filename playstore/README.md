# Google Play assets

Graphics and declarations for WODrounds on Google Play, versioned per release as `appstore/`
is for the App Store. Not served by Pages.

- `1.0/<locale>/phone-1..3.png`: phone screenshots (1080 x 1920) for en-US, da-DK and es-MX, in
  the light poster style of the App Store set, rendered from [`manifest-1.0.json`](manifest-1.0.json)
  with the hub's `tools/appstore_screenshots.py` (slot `android-phone`).
- `raw/`: the captures they are made from, on the WODrounds_Pixel emulator in dark mode, with
  Android's demo mode for a clean status bar and `Capture` (debug builds) for the screen.
- `1.0/icon-512.png`: the Play icon, the dark app icon (the launcher icon's source) at 512 x 512.
- `1.0/feature-graphic.png`: 1024 x 500, 24-bit, no alpha.
- `1.0/fgs-declaration.md` and `1.0/fgs-specialuse.mp4`: the foreground service declaration and
  its video.
- `<version>/store-text.md`: What's New in every language, from 1.0.1 on.
