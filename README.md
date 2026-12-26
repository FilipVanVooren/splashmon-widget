# splashmon-widget

A **native Apple-platform monitor for [Splash](https://github.com/incoai/splash)
inference servers** — the SwiftUI/WidgetKit sibling of the terminal
[splashmon](https://github.com/incoai/splash) TUI. Point it at one or more
`splash serve` instances and watch tokens-per-second, live sessions and
KV/Metal memory **as widgets** on MacBook, Mac Studio, iPad and iPhone, with a
full native app for configuring and deep-diving.

Read-only by design: like upstream, it never touches your models or queue
beyond `GET /status`.

![Platform matrix](docs/platforms.svg)

## Prebuilt binaries (install without building)

Each tag carries ready-to-install artifacts on the
[Releases page](https://github.com/FilipVanVooren/splashmon-widget/releases):

| Artifact | Devices | Notes |
|---|---|---|
| `SplashMon-macOS-universal.dmg` / `.zip` | MacBook & Mac Studio (Apple Silicon **and** Intel) | Ad-hoc signed, widgets embedded. No Developer-ID notarisation yet: on first launch right-click → **Open** (or `xattr -dr com.apple.quarantine /Applications/SplashMon.app`). |
| `SplashMon-ios-unsigned.ipa` | iPhone & iPad | Unsigned out of necessity (no provisioning profile exists outside an authenticated Apple-ID session). Install with any sideloader — AltStore, SideStore, SlowBike… — using your own free Apple ID; no compiling anywhere. Widget extension included; free personal teams re-sign every 7 days. |

Building from source stays fully supported (and is what CI keeps honest); the
binaries exist so day-to-day use needs zero toolchain.

## What you get

| Surface | Highlights |
|---|---|
| **Widgets** (iOS/iPadOS/macOS) | Home-screen small/medium/large + Lock Screen & StandBy accessory families (iPhone/iPad). Live decode TPS with sparkline, KV pool bar, queue chips, TTFT, Metal footprint, top sessions. Tap to jump into the app; refresh button on medium/large. |
| **iPhone / iPad app** | Fleet sidebar → per-server Overview / Sessions / Memory sections, pull-to-refresh, pause/resume, full server manager, demo mode, System/Light/Dark theme picker, and an in-app help guide (bundled markdown, toolbar **?**). |
| **Mac app** | Same native app (no Catalyst) **plus a menu-bar extra**: one row per server with live TPS, fleet Σ, pause/open/settings/quit. |
| **Core (`SplashMonCore`)** | Faithful Swift port of upstream's `/status` parsing, polling, history/live-rate derivation, formatting and demo feed — 42 unit tests mirroring the Python suite. |

Throughput numbers mean what upstream's mean: the engine's windowed average
**plus** a client-derived *live* rate (cumulative counter deltas between
polls), so the big number reacts within one poll interval.

## How widgets stay fresh without an app running

1. The app polls every configured server (default 2 s), keeps 120-sample
   sparkline histories, and after each round writes one atomic
   `splashmon-fleet-cache.json` into the shared **App Group** container.
2. Widget timeline providers read that cache. Fresh (< 2 min) → render.
3. Stale or missing (app closed for days, device rebooted) → the widget
   **fetches `/status` itself** using the same core poller and the API keys
   from the shared config, so widgets are self-sufficient.
4. Widgets reschedule themselves ~60 s ahead via provider timelines; explicit
   `WidgetCenter` reloads (config change, backgrounding, manual) are throttled
   to stay far inside Apple's daily budget.

Full architecture, refresh-budget math and port mapping: **[docs/PLAN.md](docs/PLAN.md)**.

## Build & run

Requirements: macOS with **Xcode 27+** (any recent Xcode with iOS 17 / macOS 14
SDKs works), and [`xcodegen`](https://github.com/yonaskolb/XcodeGen) if you
change `project.yml` (`brew install xcodegen`). The generated
`SplashMon.xcodeproj` is committed, so a plain clone opens fine.

```bash
git clone <this repo> && cd splashmon-widget
open SplashMon.xcodeproj
```

1. Select scheme **SplashMonIOS** (run on iPhone/iPad/simulator) or
   **SplashMonMac** (run on this Mac).
2. In *Signing & Capabilities*, pick your **Development Team** on the app
   target (the embedded widget extension inherits it; simulator runs need no
   team at all).
3. Run. A fresh install seeds one server at `http://127.0.0.1:8000` — or open
   **Settings → Demo mode** to explore against simulated servers with no GPU
   or model anywhere near.

Command-line builds (what CI runs):

```bash
xcodegen generate   # only after editing project.yml
xcodebuild -scheme SplashMonMac -destination 'generic/platform=macOS' \
    -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
xcodebuild -scheme SplashMonIOS -destination 'generic/platform=iOS' \
    -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

### Adding the widgets

- **iPhone / iPad home screen:** long-press → **+** → search “SplashMon”.
- **Lock Screen / StandBy (iPhone):** customize → Widgets → SplashMon;
  rectangular/circular/inline variants come from the same widget.
- **MacBook / Mac Studio:** right-click desktop → **Edit Widgets…** (or drag
  from Notification Center); also glance at the menu-bar gauge icon.

Each widget instance is configurable in the gallery: leave it on **Auto** to
follow the app's fleet (aggregate Σ plus per-server rows on medium/large), or
type a `host:port` (+ optional API key) to pin that machine — point different
instances at different servers.

## Configuration reference

| Setting | Where | Upstream equivalent |
|---|---|---|
| Servers (label, `host:port`/URL, per-server API key) | Settings → Servers | `splashmon --url … --api-key …` |
| Poll interval (0.25–10 s) | Settings → Monitoring | `--interval` |
| Demo mode + simulated server count | Settings → Monitoring | `--demo N` |
| Per-widget server pin | Widget gallery configuration | n/a (new) |

Servers and settings live in App Group defaults, shared by the app and every
widget. Plain-HTTP LAN servers are supported out of the box (ATS opted out on
purpose — see [docs/PLAN.md §7](docs/PLAN.md)).

## Tests

```bash
cd Packages/SplashMonCore && swift test
```

42 tests: parser tolerance (missing/wrong-typed keys, bool-vs-number traps),
history live-rate derivation (counter resets, outage re-baselining), formatters
against upstream fixtures, URL normalization, the demo feed's invariants, the
App Group cache round-trip, config persistence, and end-to-end polling against
a loopback stub `/status` server (200/401/refused paths).

CI (`.github/workflows/ci.yml`) runs the suite plus both platform builds on
every push.

## Troubleshooting

- **“No servers yet” but you added one** — check the red footer line in the
  sidebar for URL validation errors; bare `host:port` is fine, `unix:` sockets
  are not (run `splash serve` on TCP, like upstream).
- **Widget shows stale/offline while the app is open** — widgets refresh on
  their own ~1-minute timeline; tap the refresh button (medium/large) or
  toggle the widget's configuration to force an immediate rebuild.
- **App Group empty on first run (macOS)** — make sure the *extension* target
  has the same team + App Group capability as its app; sandboxed Mac builds
  need `network.client` (already in the entitlements).
- **Signing prompts on simulator** — none needed; on devices set a team once
  per target and let Xcode manage profiles.

## Credits & license

Port of the monitoring concepts in
[splashmon](https://github.com/incoai/splash)' Textual TUI and web dashboard,
built for the [Splash](https://github.com/incoai/splash) inference engine.
MIT licensed — see [LICENSE](LICENSE). Detailed plan and decisions:
[docs/PLAN.md](docs/PLAN.md).