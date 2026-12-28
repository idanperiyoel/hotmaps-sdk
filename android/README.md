# HotMaps Android SDK (Kotlin) — v1.1

Records what happens in an Android app and streams it to HotMaps — the same
backend, dashboard player, LIVE view and findings as websites:

| Captured | How |
|---|---|
| Screens | `ActivityLifecycleCallbacks` → page views |
| Taps + heatmap | transparent `Window.Callback` proxy (target text/id) |
| **Screen replay + LIVE** | small JPEG frames via `PixelCopy`, emitted as rrweb events |
| Rage taps | 3+ taps within 0.8s and 40dp |
| Dead taps | tap on text/image/button after which the app did not redraw for 1s |
| Crashes | chained `UncaughtExceptionHandler` — saved to disk, sent on next launch |
| Freezes (ANR) | watchdog: main thread blocked ≥5s, with its stack |
| Network failures | `HotMaps.networkError(...)` (call from your HTTP layer) |
| Identity, funnel, sales | `identify` / `track` / `stage` |

Verified end-to-end on an emulator (API 36) against production
(2026-11-23): replay plays in the dashboard player, LIVE streams to a viewer,
signals land in `session_signals`. Sample app: `sample/`.

## Use — one line
```kotlin
class MyApp : Application() {
    override fun onCreate() {
        super.onCreate()
        HotMaps.start(this, "site_xxxxxxxxxxxxxxxx")   // QA mode: records everything
    }
}
```
Optional:
```kotlin
HotMaps.identify("customer-42", mapOf("plan" to "pro"))
HotMaps.track("purchase", mapOf("value" to 129.9, "orderId" to "1042"))
HotMaps.stage("checkout")                 // visitor|interested|cart|checkout|purchase|returning
HotMaps.networkError("GET", url, 500, 840)
HotMaps.reportError(throwable)
HotMaps.mask(view)                        // never appears in the recording
HotMaps.sessionId()                       // attach to your own bug reports
```

### Modes
- **QA** (default) — records everything immediately. For your own test builds.
- **PRODUCTION** — records nothing until `HotMaps.setConsent(true)` (after the
  user accepted terms that say they are recorded); while recording a small
  "● מוקלט" badge is shown on screen.
```kotlin
HotMaps.start(this, "site_…", HotMaps.Options().apply { mode = HotMaps.Mode.PRODUCTION })
```

## AI agent / chatbot monitoring (1.5.0)

```kotlin
val turn = HotMaps.ai.ask(conversationId, question.length)
try { val reply = bot(question); turn.answer(reply.length) }
catch (e: Exception) { turn.fail("timeout") }      // short machine code
HotMaps.ai.feedback(up = false, conversationId)     // 👍 / 👎
HotMaps.ai.retry(conversationId); HotMaps.ai.handoff(conversationId)
```

Metadata only: the SDK sends lengths, latency and an ok/error code, never the question or answer text. HotMaps works out the rest from the recording (asked again, rage-tapped, left, asked for a human) and shows it in the dashboard tab **"הבוט שלי"** and through the MCP tools `agent_health` / `agent_failures`.

## Invisible to the app and the user's connection
- No dependencies (only `org.json` + `HttpURLConnection` from the platform).
- Frames only when the app actually redrew; ≤1/s (2/s while someone watches
  LIVE); ~360px wide, JPEG; identical frames dropped. Typical frame ≈ 8–15 KB.
- Screen media waits for an un-metered network (Wi-Fi) by default
  (`mediaOnWifiOnly`); events always go. LIVE overrides while a viewer watches.
- Everything unsent (offline, crash, waiting for Wi-Fi) is kept on disk, bounded
  to 20 MB (oldest local copy dropped first) and sent later.
- A return within 15 minutes continues the same session, even after the app was killed.
- Every hook is wrapped — the SDK never throws into the app.
- Password fields are painted over on the device before encoding.

Permissions: `INTERNET`, `ACCESS_NETWORK_STATE` (both normal, auto-granted).

## Build
```
JAVA_HOME = Android Studio's jbr
gradle :hotmaps:assembleRelease   # → hotmaps/build/outputs/aar/hotmaps-release.aar
gradle :sample:assembleDebug
```

## Limits (v1.1)
- Flutter apps: use `sdk/flutter/hotmaps_flutter` (Flutter draws on its own surface).
- Jetpack Compose: screens + replay + taps work; tap target text comes from the
  View layer only (Compose semantics lookup not yet wired).
- Network failures are reported manually (no OkHttp hook — zero dependencies).
