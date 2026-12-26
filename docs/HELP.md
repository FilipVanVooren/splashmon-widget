# SplashMon help

SplashMon watches [Splash](https://github.com/incoai/splash) inference servers
and shows what they are actually doing: tokens per second, the requests in
flight right now, and how much KV cache, Metal memory and SSD the engine is
holding. It is read-only — every poll is a plain `GET /status`, nothing else.

This document explains every number you will see. Open it any time via the
toolbar’s **?** button, or on macOS through the menu bar:
**Help → SplashMon Help…**.

---

## Getting started

- **Add a server:** Settings → Servers → *Add server*. Accepts bare
  `host:port` (e.g. `mac-studio.local:8000`) or a full `http(s)://…` URL.
  Unix-socket servers are not supported; run `splash serve` on TCP.
- **No server handy?** Settings → Monitoring → *Demo mode* simulates one to
  four servers with realistic traffic, so you can explore (or screenshot) the
  whole UI without a GPU or a model on disk.
- **Authenticated server?** Put the bearer token in the server’s *API key*
  field. Keys stay on this device, in the app’s own container.
- **Poll interval** ranges from 0.25 s to 10 s; 2 s matches the terminal
  monitor’s default.

## Fleet sidebar & toolbar

Each sidebar row shows the server **label** and its **URL** (or the offline
error), a live decode rate with a sparkline of the last ~4 minutes, and two
status dots: green/red for reachability, filled/hollow yellow for engine
readiness. Hover (or long-press) a row for the model name.

The toolbar centre carries the fleet aggregate: a sparkline of total decode
throughput plus the Σ number and an `up` count. Pause and refresh live next
to it; the gear opens settings.

## Overview tab

- **decode / prefill t/s (live)** — derived client-side by differencing the
  engine’s cumulative token counters between polls. This is the number that
  reacts within one poll interval.
- **engine avg** — the engine’s own windowed average. Both are shown because
  they answer different questions: “how fast is it *right now*” vs “how fast
  was it over the window”.
- **Sparklines** — the last 120 samples (~4 minutes at the default interval).
- **TTFT p50/p95** — time to first token, median and 95th percentile, in ms.
- **ITL p50/p95** — inter-token latency during decode.
- **Cycle** — milliseconds per decode step (the inverse of steady-state t/s).
- **Draft acceptance** — speculative-decoding draft hit rate; “—” when the
  model does not speculate.
- **GPU %** and **ctx** — the engine’s GPU share allocation and maximum
  context length.
- **Badges** — readiness, memory pressure and thermal state as reported by
  the engine.
- **Requests & cache** — lifetime submitted/completed/cancelled/timed-out/
  failed counts plus prefix-cache hit rates.

## Sessions tab

Every request currently in flight, oldest first — the longest-running session
stays on top. Each row shows:

- **Phase chip** — `queued` → `prefill` → `decode` (grey/orange/green), with
  waiting variants when the scheduler parks a request.
- **Short id & priority** — first 8 hex chars of the request id; foreground /
  normal / background scheduling class.
- **Progress bar** — while prefilling it tracks prompt tokens processed out
  of total; once decoding it tracks generated tokens against `max_new_tokens`.
- **Age** — wall-clock time since admission.

The footer line repeats the active count, busy lanes and queue depth.

## Memory tab

- **KV cache pool** — stacked bar of pages *active* (green), *prefix-cached*
  (yellow) and free, plus page counts and byte totals. Reclaimable bytes are
  the cached portion the engine could drop under pressure.
- **Metal memory** — current / peak / allocated footprint and engine health;
  a fault reason appears here if the Metal layer reports one.
- **Memory governor** — charged bytes against the limit, headroom, and the
  system pressure level it is acting on.
- **SSD tier** — used space against the limit plus hourly/daily write volumes,
  the numbers that matter for weight offload wear.
- **State cache** — slot entries, in-use slots, bytes and active lanes.
- **Weights** — whether weights are resident, released after idle, or being
  restored, with the idle-release timeout.

## Widgets

- **Families:** home-screen small/medium/large everywhere; Lock Screen,
  StandBy and inline/rectangular accessory variants on iPhone and iPad; the
  system families on Mac desktops and Notification Center.
- **Configuration:** leave a widget on **Auto** to follow the fleet in the
  app (aggregate Σ plus per-server rows on medium/large), or type a
  `host:port` (+ optional API key) to pin one machine — point different
  widget instances at different servers.
- **Freshness:** widgets render the latest snapshot published by the app
  through a shared on-device container. While the app runs anywhere on your
  account they stay about a minute fresh; if it has not run for a while, each
  widget fetches `/status` itself, so a widget never goes blank just because
  the app is closed.
- **Tapping** a widget jumps straight into the matching server (or the fleet
  view); medium and large widgets also carry a refresh button.

## Appearance & privacy

- **Theme:** Settings → Appearance offers System / Light / Dark. Widgets keep
  following the system look unless you tint them individually.
- **Data stays local:** configuration, API keys and cached snapshots live in
  the app’s App Group container on this device. There is no analytics and no
  third-party code; the only network traffic is `GET /status` to servers you
  added. Plain-HTTP LAN servers are supported out of the box.

## Troubleshooting

- **“connection refused”** — `splash serve` is not listening on that host/port;
  check the server is up and reachable from this device.
- **“unauthorized”** — the server expects a bearer token; add it in Settings.
- **“starting up”** — the engine answered 503; it is still loading. Wait and
  the row recovers on its own.
- **Widget looks stale** — pull-to-refresh in the app, tap the widget’s refresh
  button, or toggle the widget’s configuration to force a rebuild.
- **First launch blocked on macOS** — the release binaries are ad-hoc signed:
  right-click the app → Open once.

## About

SplashMon is a native Swift port of the monitoring ideas in the
[splashmon](https://github.com/incoai/splash) terminal monitor, rebuilt for
Apple platforms with SwiftUI and WidgetKit. MIT licensed; source and issue
tracker: [github.com/FilipVanVooren/splashmon-widget](https://github.com/FilipVanVooren/splashmon-widget).