## 0.3.0

* AI-agent monitoring: `HotMaps.ai.ask()` → `turn.answer()` / `turn.fail()`, plus
  `retry`, `feedback`, `handoff`. Sends the `__hm_ai` metadata event (length,
  latency, ok/error code) — never the question or answer text.

## 0.2.0

* Parity with the Android SDK 1.3: server-driven remote config (`x-hm-cfg`) —
  kill switch (with a once-a-minute recovery ping, so un-kill needs no relaunch),
  events-only mode, per-session screen sampling, flush / poll intervals, capture
  mode (touch / change / always), idle gap, frame interval, frames-per-minute cap,
  daily cellular budget.
* Gzip uploads to ingest.
* Screen media waits for Wi-Fi on phones (`mediaOnWifiOnly`, default on) — no
  plugin needed; events always go.
* Freeze (ANR) detection: a watchdog isolate reports a UI isolate blocked ≥5s,
  written to the disk queue so it survives a force-kill.
* `HotMaps.setEnabled(bool)`.
* Verified on the Android emulator against production (2026-12-09).

## 0.1.0

* First release: screens (Navigator routes), taps + heatmap, screen replay + LIVE,
  Flutter/Dart errors, rage and dead taps, identity and funnel events,
  QA / PRODUCTION (consent + badge) modes, 15-minute session continuation,
  bounded disk buffer. Verified on Android and Windows.
