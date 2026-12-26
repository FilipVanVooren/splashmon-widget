# splashmon-widget — implementation plan

A native Apple-platform port of [splashmon](https://github.com/incoai/splash) (the
Textual/web monitor for [Splash](https://github.com/incoai/splash) inference
servers), rebuilt as a **native SwiftUI app + WidgetKit widgets** that run on
MacBook, Mac Studio, iPad and iPhone.

Goal in one sentence: *glanceable, always-fresh monitoring of your Splash
fleet — as a home-screen/desktop/Lock Screen widget on every Apple device you
own, backed by a full native app for configuring and deep-diving.*

---

## 1. Product scope

### In scope (v1)

| Surface | What it shows |
|---|---|
| **iPhone / iPad app** | Fleet dashboard, per-server drill-down (TPS + sparkline, live sessions, KV/Metal memory, latency percentiles), server manager, demo mode |
| **Mac app (MacBook / Mac Studio)** | Same app natively (not Catalyst), plus a **menu-bar extra** with a compact fleet popover so it lives next to the clock |
| **Widgets (all platforms)** | Home-screen + Lock Screen (+ StandBy on iPhone, Notification Center on Mac): small / medium / large system families and accessory (circular / inline / rectangular) families; configurable per-widget server choice |
| **Core logic** | Faithful Swift port of splashmon's `/status` parsing, polling, history/live-rate derivation, formatting and demo feed — same semantics, covered by ported unit tests |

### Out of scope (v1, deliberate)

- The Python TUI and web dashboard are **not** embedded; the native app replaces them.
- watchOS / visionOS targets (widget code is structured so these are easy adds).
- Live Activities / Dynamic Island (a natural v2 — the cache layer already fits).
- Historical charts beyond the ~4-minute sparkline window (needs persistence).
- Push updates; widgets pull on their own timeline (see §5).

---

## 2. Upstream → native mapping

Every module of `src/splashmon/` gets a native counterpart with the same
behaviour, so bug-for-bug parity is testable:

| splashmon (Python) | splashmon-widget (Swift) | Notes |
|---|---|---|
| `types.py` (`ServerSnapshot`, `parse_status`, defensive `_dig/_num/_int`) | `SplashMonCore/StatusParser.swift` + model structs | Same "missing key ⇒ nil/0, never crash" contract; payload parsed via `JSONSerialization` into `[String: Any]` then walked defensively, mirroring the dict-walking original |
| `client.py` (`normalize_url`, `HttpSource.poll`, error strings) | `SplashMonCore/SplashClient.swift` | `URLSession` actor; identical URL normalization (bare `host:port`, scheme check, unix rejection); same offline-error vocabulary ("connection refused — is splash serve running?", "unauthorized…", "starting up", "timeout") |
| `history.py` (`ServerHistory`, `HistoryStore`, live-rate differencing) | `SplashMonCore/History.swift` | 120-sample ring buffers; delta-derived live TPS with counter-reset detection and outage re-baselining exactly as upstream |
| `fmt.py` (`human_int/bytes/rate/pct/millis/duration/clock`) | `SplashMonCore/Formatting.swift` | Binary (1024-based) bytes htop-style; all rounding rules ported 1:1 and unit-tested against the same fixtures as `tests/test_fmt.py` |
| `demo.py` (`DemoSource`, session simulation) | `SplashMonCore/DemoFeed.swift` | Simulated servers emitting raw `/status`-shaped payloads through the *same* parser; seeded RNG (`SplitMix64`) so demos/tests are reproducible |
| `ui/app.py` tabs (Fleet / Overview / Sessions / Memory) + status bar | App: `FleetView`, `ServerOverviewView`, `SessionsView`, `MemoryView`, header aggregate | Navigation: sidebar (fleet) + detail sections instead of tabs; toolbar carries pause/refresh/settings and the Σ-decode-tps aggregate like the TUI status bar |
| `web.py` dashboard cards | Widget views (`Widget/`) | The widget *is* the new "dashboard on any screen" |
| CLI flags (`--url`, `--api-key`, `--interval`, `--demo N`) | Settings screen (`MonitorConfig`) | Persisted in App Group so app *and* widgets share one configuration |
| `tests/*.py` | `Packages/SplashMonCore/Tests/` | Ported fixture (`FULL_PAYLOAD`) and assertions; runs with plain `swift test` on the Mac |

---

## 3. Repository & build layout

```
splashmon-widget/
├── project.yml                  # xcodegen spec — single source of truth for the Xcode project
├── SplashMon.xcodeproj          # generated (committed so clone-and-open works)
├── Packages/
│   └── SplashMonCore/           # local Swift package: ALL protocol/model/logic code
│       ├── Package.swift
│       ├── Sources/SplashMonCore/
│       │   ├── Models.swift         # ServerSnapshot & friends (Codable, Sendable, Identifiable)
│       │   ├── StatusParser.swift   # defensive /status JSON parsing
│       │   ├── SplashClient.swift   # async URLSession poller (actor), per-server API keys
│       │   ├── History.swift        # sparklines + live-rate derivation
│       │   ├── Formatting.swift     # human numbers/bytes/rates/durations (+ Int? overloads)
│       │   ├── SeededRandom.swift   # SplitMix64, reproducible demos/tests
│       │   ├── DemoFeed.swift       # simulated servers (raw /status payloads → same parser)
│       │   ├── WidgetCache.swift    # App Group hand-off format app→widgets
│       │   ├── ConfigStore.swift    # App Group persisted server list & settings
│       │   └── Constants.swift      # app-group id, URL scheme, widget kind
│       └── Tests/SplashMonCoreTests/   # 42 tests, incl. loopback stub-server poller E2E
├── Shared/                      # cross-process visuals, compiled into ALL FOUR targets
│   ├── Styles.swift             # phase/status colours, StatusDot
│   └── Charts.swift             # Sparkline, FractionBar, StackedBar, StatTile
├── AppShared/                   # app-only UI/model, compiled into both app targets
│   ├── MonitorModel.swift       # @Observable polling engine (start/stop/pause/demo/deep links)
│   ├── RootView.swift           # NavigationSplitView + toolbar aggregate + settings sheet
│   ├── FleetSidebar.swift       # server cards + Σ footer (TUI status-bar twin)
│   ├── ServerOverviewView.swift SessionsView.swift  MemoryView.swift
│   └── SettingsView.swift       # server CRUD, interval, demo mode, widget help
├── WidgetShared/                # widget-only code, compiled into both extension targets
│   ├── SplashMonWidget.swift    # @main bundle + kind + supported families (per-platform)
│   ├── SnapshotTimelineProvider.swift  # AppIntentTimelineProvider: cache → direct-fetch fallback
│   ├── SelectServerIntent.swift # WidgetConfigurationIntent + refresh button intent
│   └── WidgetViews.swift        # small/medium/large + accessory layouts
├── App/
│   ├── iOS/    SplashMonApp.swift, Assets.xcassets (+ Info.plist/entitlements generated from project.yml)
│   └── macOS/  SplashMacApp.swift, MenuBarContent.swift, Assets.xcassets (+ generated plist/entitlements)
├── Widget/
│   ├── iOS/    Info.plist, entitlements (generated from project.yml)
│   └── macOS/  Info.plist, entitlements (generated)
├── Tools/make_icons.swift       # draws the app icon PNGs (no artwork dependency)
├── docs/PLAN.md  README.md  LICENSE  .gitignore
└── .github/workflows/ci.yml     # swift test + xcodebuild (macOS/iOS/simulator) on PRs
```

**Why xcodegen:** a multi-platform app + two widget extensions + a local
package is ~2k lines of `pbxproj`. Declaring it in `project.yml` keeps the
project reviewable and regenerable (`xcodegen generate`); the generated
`.xcodeproj` is committed so casual clones can just open it.

**Why one shared `SplashMonCore` package:** app targets, widget extensions and
unit tests all link the exact same parsing/polling/history code — including in
the widget sandbox, where the provider fetches directly when the cache is stale.
`swift test` exercises all of it on the Mac without booting a simulator.

**Why separate iOS/macOS targets instead of one multiplatform target:**
deployment floors differ (iOS 17 for interactive/configurable widgets vs
macOS 14 for desktop widgets), entitlements differ (macOS needs App Sandbox +
outbound network), and the menu-bar extra is macOS-only. Two thin entry points
over one shared UI tree keep parity without `#if os()` soup inside views.

Targets produced: `SplashMonIOS` (application), `SplashMonMac` (application),
`SplashMonWidgetIOS` + `SplashMonWidgetMac` (app extensions, each embedded in
its app), `SplashMonCore` (package). Schemes are named after targets;
`PRODUCT_NAME` is "SplashMon" everywhere.

Bundle ids (placeholders — change in `project.yml`, regenerate, set your team):
`dev.splashmon.app.ios`, `dev.splashmon.app.macos`, widget suffix `.widget`;
App Group `group.dev.splashmon`; URL scheme `splashmon://`.

---

## 4. Data flow

```
                 ┌──────────────────────────── app process ────────────────────────────┐
 splash serve ──►│ SplashScreen (actor, URLSession)                                     │
 /status JSON    │   └─ poll() → [ServerSnapshot]  (defensive parse, offline snapshots) │
                 │ MonitorModel (@MainActor)                                            │
                 │   ├─ HistoryStore.observeAll → live TPS + sparklines                │
                 │   ├─ SwiftUI views (fleet / overview / sessions / memory)           │
                 │   └─ WidgetCacheStore.write(FleetCache)  ──► App Group container     │
                 └──────────────────────────────────────────────┬──────────────────────┘
                                                                │ shared JSON file
                 ┌──────────────────────────── widget process ──▼──────────────────────┐
                 │ TimelineProvider: read FleetCache                                    │
                 │   fresh (< 120 s old) → render immediately                           │
                 │   stale / missing    → SplashScreen direct fetch (self-sufficient)   │
                 │ entries: now + reload policy .after(now + 60 s)                      │
                 └───────────────────────────────────────────────────────────────────────┘
```

Key decisions:

1. **App Group as the hand-off bus.** The app writes one atomic
   `splashmon-fleet-cache.json` (temp-file + rename) after every poll batch.
   Widgets read it in `getTimeline`. One file = no merge problems, trivially
   inspectable, and the schema is versioned (`version: 1`) for future migration.
2. **Widgets are self-sufficient, but read-only.** If the cache is missing or
   older than 120 s (app not running for a while, device rebooted), the widget
   provider polls the target itself using the same `SplashClient` (pinned
   custom URL from the widget config, or every server from the shared
   `ConfigStore` in Auto mode). A widget therefore works even if the app has
   never been opened since install — it only needs the servers to be reachable
   from the device (LAN/WireGuard/etc.). Only the app ever *writes* the cache:
   single-writer discipline keeps concurrent widgets from clobbering each
   other's multi-server payload.
3. **No live 2 Hz inside widgets.** WidgetKit forbids continuous background
   work; the widget refresh cadence is timeline-driven (§5). The *app* is the
   live instrument (0.25–10 s polls, sparklines, full session tables).
4. **FleetCache carries display-ready primitives** (live TPS, sparkline
   arrays capped at 60 samples, top sessions, KV fractions, aggregates) so
   widget code never re-derives anything and stays cheap to render.

### Widget refresh & budget math

- Provider returns one entry for *now* with `TimelineReloadPolicy.after(now + 60 s)`;
  provider-scheduled `.after` entries do **not** consume the WidgetCenter reload budget.
- `WidgetCenter.reloadTimelines` is called only on: config change, app entering
  background, manual pull-to-refresh, and the widget's own Refresh button —
  throttled to ≥ 120 s apart. Typical usage stays far below the ~40–70/day/kind limit.
- Net effect: widgets look ≤ ~1–2 min stale while the app runs anywhere on the
  same account/App Group, and stay functional standalone via direct fetch.

---

## 5. Widget behaviour spec

- **Kind:** single `SplashMonServerWidget`, configurable via App Intents
  (`SelectServerIntent`) in two modes: default **Auto** shows the fleet
  aggregate (Σ TPS + online counts, per-server rows on medium/large) from the
  shared cache; typing a custom `host:port` (+ optional API key) pins that
  server, so different gallery instances can watch different machines.
  *Deferred:* a dynamic picker over configured servers — Xcode 27's App
  Intents require custom parameter types to satisfy the private `_IntentValue`
  protocol before they can appear in option pickers; revisit when the SDK
  surface stabilises (§11). The custom-URL path covers the same use cases.
- **Families:** `systemSmall`, `systemMedium`, `systemLarge`, plus
  `accessoryCircular` / `accessoryInline` / `accessoryRectangular`
  (Lock Screen, StandBy on iPhone, Notification Center on Mac).
- **Layouts**
  - *Small:* status dot + label, big live decode TPS, sparkline, KV used bar.
  - *Medium:* small + queue counts (queued/prefill/decode), TTFT p50/p95,
    Metal current/peak, online/offline banner with error string.
  - *Large:* medium + oldest-first top-3 sessions (phase chip, progress, age)
    and a governor/disk row.
  - *Accessory:* dot + TPS (+ tiny spark where space allows); inline is a
    single line: `● Qwen4-35B 412 t/s`.
  - All variants honour light/dark and the widget tinting/rendering modes via
    semantic colors + `containerBackground`.
- **Interaction:** whole widget is a `Link` deep-linking into the app
  (`splashmon://server/<encoded-url>` or `splashmon://fleet`); medium/large get
  a Refresh button (`Button(intent:)` → reloads this widget's timeline).
- **Offline rendering:** red dot + error text; never a blank widget.
- **Demo mode:** when the app's demo toggle is on, the cached payload comes
  from `DemoFeed`, so widgets show simulated traffic too — handy for screenshots.

---

## 6. App behaviour spec

- **Fleet sidebar:** per-server card (dot, model, Σ-contributing live TPS,
  sparkline, KV%, queue chips); selection drives the detail view; footer
  aggregate mirrors the TUI status bar (`n server(s) · Σ x t/s decode`, down count, clock).
- **Detail sections** (segmented): *Overview* (live+avg decode/prefill TPS,
  sparklines, TTFT/ITL percentiles, cycle ms, GPU share, draft acceptance,
  readiness/pressure/thermal badges, request totals, cache hit rate, uptime),
  *Sessions* (id, phase chip `queued→prefill→decode`, priority, prompt
  progress, generated/max, age — oldest first, cross-checked against
  `ACTIVE_PHASES`), *Memory* (KV stacked bar active/cache/free + pages &
  bytes, Metal current/peak/allocated + health, governor charged-vs-limit +
  headroom, disk usage + hour/day write rates, state cache, weights
  released/restoring).
- **Toolbar:** pause/resume, refresh-now, settings; pull-to-refresh on iOS.
- **Settings:** add/edit/remove/reorder servers (label, `host:port` or full
  URL, per-server API key), global poll interval (0.25–10 s), demo mode +
  server count, "how to add the widget" help text per platform. Changes apply
  immediately (poller restarts) and trigger a throttled widget reload.
- **macOS menu bar:** `MenuBarExtra` (window style) listing each server's dot +
  TPS, the fleet aggregate, Pause, Open SplashMon, Settings…, Quit. Uses the
  same `MonitorModel`, so it polls only while the app runs (same constraint as
  any Mac app; widgets cover the unattended case).
- **Deep links:** `splashmon://fleet`, `splashmon://server/<url>`,
  `splashmon://settings` handled via `.onOpenURL` (also powers widget taps).

---

## 7. Configuration, secrets, security notes

- `MonitorConfig` (servers[], pollInterval, demo flag/count) lives in App Group
  `UserDefaults`; both processes read the same store. Atomic JSON write.
- **API keys v1:** stored per-server in the same App Group defaults. This is
  plaintext-on-disk within the app sandbox/container — acceptable for LAN
  inference tokens, but documented; **v2 path:** move to Keychain with
  `kSecAttrAccessGroup` sharing (entitlement already anticipated).
- **ATS:** Splash serves plain HTTP on the LAN, so both app and widget plists
  set `NSAppTransportSecurity → NSAllowsLocalNetworking` *and*
  `NSAllowsArbitraryLoads` (users point the monitor at arbitrary hosts; the
  tool is read-only `GET /status`, matching upstream's unencrypted httpx client).
- No analytics, no third-party dependencies, no background exec authority —
  the app touches the network only where the user pointed it.

---

## 8. Testing & verification strategy

| Layer | How | Where it runs |
|---|---|---|
| Core logic (parser, history, fmt, demo, URL norm, cache, config) | XCTest ported from `splashmon/tests/` — same fixtures & assertions incl. counter-reset, outage re-baseline, monotonic-`started_at` rejection, empty/partial payload tolerance | `swift test` on this machine (no simulator needed) |
| HTTP poller end-to-end | Stub `/status` server (NWListener, loopback) in tests: 200 parse, 401 unauthorized, connection-refused offline mapping | `swift test` |
| App + widget compilation | `xcodebuild -scheme SplashMonIOS/SplashMonMac -destination 'generic/platform=…' build CODE_SIGNING_ALLOWED=NO` (SDK builds need no provisioning) | this machine, CI workflow |
| Project integrity | `xcodegen generate` is deterministic; CI regenerates and diffs | CI |
| Runtime smoke (widget rendering, StandBy, menu bar) | Manual checklist in README (§ "Verify on device") — simulator runtimes here require an authenticated install, so on-device checks are documented, not automated | user devices |

Parity gate before calling v1 done: every behavioural test in upstream
`tests/` has a Swift twin that passes, and both platform schemes build clean.

---

## 9. Build & run (for humans)

1. `brew install xcodegen` (already installed here) — then `xcodegen generate`
   whenever `project.yml` changes.
2. Open `SplashMon.xcodeproj`, set your **Development Team** on all four
   targets (Signing & Capabilities), pick scheme `SplashMonIOS` or
   `SplashMonMac`, Run.
3. Add servers in Settings (or leave the seeded `127.0.0.1:8000` / flip on
   Demo mode).
4. Add widgets: iOS/iPadOS — long-press home screen → **+** → "SplashMon";
   Lock Screen — customize → widgets; iPhone StandBy & Mac Notification
   Center/desktop (macOS 14+: right-click desktop → Edit Widgets) pick up the
   same families automatically.
5. Mac: also look for the gauge icon in the menu bar.

## 10. Risks & mitigations

| Risk | Mitigation |
|---|---|
| Widget reload budget exhaustion makes data look frozen | provider-scheduled `.after` timeline + throttled explicit reloads + direct-fetch fallback (§4/§5) |
| Dynamic-options resolver shape drifts across SDKs | isolated in one small file; fallback parameter (custom URL text field) always available |
| Multi-target duplication rot (iOS/macOS divergence) | all logic in the shared package; views in `Shared/`; per-platform dirs contain only entry points/plists/entitlements |
| Signing/App Group friction on first run | README troubleshooting section; bundle-id/app-group centralized in `project.yml` + `Constants.swift` |
| Plain-HTTP servers blocked by ATS | deliberate ATS opt-outs documented in §7 |
| No simulator runtime in CI/dev box | compile-level verification + `swift test`; runtime checklist documented |

## 11. V2 ideas (parked)

- **Dynamic server picker** in widget configuration, once App Intents exposes
  a public path for custom option values (today: private `_IntentValue`).
- Live Activity for "request in flight" moments (the cache layer fits).
- watchOS companion complication; visionOS volume.
- Keychain-backed API keys (shared access group) replacing App Group defaults.
- Persistent TPS history charts (SwiftData) beyond the 4-minute window.
- Siri/App Intents shortcut ("how's my fleet?").
- Screenshot automation once a simulator runtime is installable here.