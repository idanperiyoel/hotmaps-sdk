# HotMaps iOS SDK (v0.1.0)

Session replay, heatmaps and frustration/fault analytics for native **iOS** apps.
One line to start; wire-compatible with the HotMaps web and Android SDKs, so iOS
recordings play back in the same dashboard player and LIVE relay.

> **Status:** verified end-to-end on a real iPhone (iOS 26.1) on 2026-12-09 — replay, taps, errors, failed HTTP calls and the purchase funnel all reach the dashboard.

## What it records

- **Screens** — snapshots of the key window as rrweb frames (replay + LIVE).
- **Taps** — with the tapped control's class / accessibility id / label, plus
  **rage taps** and **dead taps** (a tap on something tappable with no redraw).
- **Identity & funnel events** — `identify`, `track`, `stage`.
- **Errors** — uncaught `NSException` crashes, reported errors, failed HTTP calls.
- **Remote config** — the server dials capture mode / sampling / flush / a kill
  switch via the `x-hm-cfg` response header, with no app release (same engine as
  Android: `touch` / `change` / `always`, idle-pause, frames-per-minute cap).

Consent-first: in `.production` mode nothing is recorded until `setConsent(true)`,
and a small "recorded" badge shows while recording. Secure text fields are always
masked in the screen capture; mask any other view with `HotMaps.mask(_:)`.

## Install

### Swift Package Manager (recommended)
In Xcode: **File → Add Package Dependencies…** and paste
`https://github.com/idanperiyoel/hotmaps-sdk` (the manifest is at the repo root),
or add to your own `Package.swift`:

```swift
.package(url: "https://github.com/idanperiyoel/hotmaps-sdk.git", branch: "main")
// then add "HotMaps" to your target's dependencies
```


### CocoaPods
```ruby
pod 'HotMaps', :git => 'https://github.com/idanperiyoel/hotmaps-sdk.git', :tag => 'ios-0.1.0'
```

## Use

```swift
import HotMaps

// In AppDelegate.application(_:didFinishLaunchingWithOptions:) or your App init:
HotMaps.start(siteId: "site_xxxxxxxxxxxxxxxx")

// Production (consent-gated) builds:
var opts = HotMaps.Options()
opts.mode = .production
HotMaps.start(siteId: "site_xxxxxxxxxxxxxxxx", options: opts)
HotMaps.setConsent(true)   // flip from your own consent UI

// Identity & funnel:
HotMaps.identify("user-123", traits: ["role": "driver"])
HotMaps.track("purchase", props: ["value": 99.9, "orderId": "A-1001"])
HotMaps.stage("checkout")

// Wire a failed request (e.g. from a URLSession wrapper):
HotMaps.networkError(method: "POST", url: "https://api…/book", status: 500, durationMs: 1200)

// Bug reports: attach the session id so a report links to the exact recording.
let sid = HotMaps.sessionId()

HotMaps.flush()   // force-send now (e.g. right before a known risky action)
```

### Masking a sensitive view
```swift
HotMaps.mask(myCardNumberField)   // painted over in the recording, never leaves the device
```

## AI agent / chatbot monitoring (0.2.0)

```swift
let turn = HotMaps.ai.ask(conversationId: id, length: question.count)
do { let reply = try await bot(question); turn.answer(length: reply.count) }
catch { turn.fail("timeout") }                      // short machine code
HotMaps.ai.feedback(false, conversationId: id)      // 👍 / 👎
HotMaps.ai.retry(conversationId: id); HotMaps.ai.handoff(conversationId: id)
```

Metadata only: the SDK sends lengths, latency and an ok/error code, never the question or answer text. HotMaps works out the rest from the recording (asked again, rage-tapped, left, asked for a human) and shows it in the dashboard tab **"הבוט שלי"** and through the MCP tools `agent_health` / `agent_failures`.

## Building & testing (on a Mac)

```bash
# from the repo root
swift build          # compiles the library (macOS/iOS toolchain)
swift test           # runs the pure-logic RR tests (no simulator needed)
```

Then build it into a host app and run on a simulator or device via Xcode.

## Verifying it records (do this before shipping)

1. Build a test app (or the Stars Taxi iPhone app) against this package and call
   `HotMaps.start(siteId:)` with a **test site** id.
2. Tap around; background and foreground the app.
3. In the HotMaps dashboard, open the site → **Sessions**. Within ~10s a session
   should appear and the replay should render your taps and screens.
4. Confirm the live manifest lists the tracker before declaring success — an
   install that doesn't reach `Sessions` is *not* recording. (See the project's
   "verify-recording" rule: *installed ≠ recording*.)

### Testing on the Stars Taxi iPhone app
The Stars Taxi app already uses HotMaps' recording backend. Add this package to
its Xcode project, call `HotMaps.start(siteId:)` with the Stars test site id,
run on a device, and check the dashboard. Use a **test** site id so partner
production data stays clean.

## Known limitations (v0.1)

- **Not yet compiled** — authored on Windows; build on a Mac first.
- **No client gzip** — bodies are sent as plain JSON (the server accepts both);
  gzip is a planned size optimization.
- **Redraw detection** — iOS can't observe the host's redraw cadence without
  private hooks, so frames are timer-driven; the core still gates frequency
  (interval, idle-pause, fpm cap) so behaviour matches Android in practice.
- **Cellular budget** — the `cellKB` dial is accepted but byte accounting on
  cellular is a planned refinement; `mediaOnWifiOnly` still holds media off
  metered links by default.
- **Scroll tracking** — taps are captured; continuous scroll heatmaps are a
  follow-up.

## How it maps to the backend

Posts batches to `https://ingest.hotmaps.doogree.co.il/e/native` with the same
body shape as Android (`{ s, sid, vid, pathname, pageHash, start, app, uid?, events }`)
and the same event types (`pv`, `c`, `rr`, `id`, `ev`, `err`, `net`, `rage`,
`dead`). Screen frames are rrweb events (fixed node ids 1–6) so no server or
player change is needed. LIVE uses `…/sessions/:sid/live/{status,publish}`.
