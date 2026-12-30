# SnowboardMaster Gudauri — iOS Edition (Native Swift + SwiftUI)

Standalone, offline-first iPhone snowboard & ski tracker built specifically for **Gudauri Ski Resort (Georgia)** — designed to compile automatically on GitHub Actions (`macos-latest`) into an unsigned `.ipa` for **$0 free installation via SideStore**.

## Features

- **Full-Day Pocket Tracking (`CoreLocation` + `CMAltimeter` + `CMMotionManager`)**:
  - Background GPS + barometric sensor fusion (`ElevationFusionEngine`), automatic `Run` / `Lift` / `Hike` / `Idle` segmentation against bundled Gudauri pistes & lifts, 50Hz IMU jump airtime & carving G-force detection, `AVSpeechSynthesizer` run voice callouts, and 15-second crash-safe checkpoints.
- **100% Offline 3D MapLibre Terrain (`WKWebView` + `127.0.0.1` Loopback Asset Server)**:
  - Bundled Gudauri Terrarium DEM (`z10–z14`), offline satellite tiles (`z11–z15`), `resort.geojson` pistes/lifts, `Alpine Topo`, `Slope Angle`, `Aspect`, `Sun & Shade` solar raytracing, `Personal Heatmap`, `Route Planner`, `Pinned Places`, plus offline 2026 Gudauri & Kobi piste maps.
- **Season Logbook, 3D Camera Replay, Compare & Highlights PDF Poster**:
  - One-page **Alpine Dark Highlights PDF** export (for both full **Session** and individual **Run `#N`**, with optional `Include Notes` toggle, offline satellite speed-track map, elevation/speed profile, activity breakdown, PR badges, and Hebrew/English BiDi typography) + GPX 1.1 export via native iOS Share Sheet.
- **Gudauri Live Mountain Conditions & Hebrew Packing Checklist**:
  - 3-band Open-Meteo Gudauri forecast (Base 2000m, Mid 2700m, Summit 3270m), wind-hold risk alerts, `gudauri.com` lift status parser, live webcams catalog, and RTL Hebrew packing checklist.

## Building `.ipa` Without a Mac (from Windows)

Push this repository to GitHub — [`.github/workflows/build-ipa.yml`](.github/workflows/build-ipa.yml) automatically runs `xcodegen generate`, runs `XCTest` unit tests, archives the Release iOS app, and uploads `SnowboardMasterGudauri.ipa` ready for **SideStore**.

See **[SIDESTORE_GUIDE.md](SIDESTORE_GUIDE.md)** for the full Hebrew step-by-step setup guide.
