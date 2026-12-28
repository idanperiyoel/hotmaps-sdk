# hotmaps_flutter

HotMaps recorder for Flutter apps — Android, iOS, Windows, macOS, Linux from one
package. Same backend, dashboard player, LIVE view and findings as websites.

Captures: screens (Navigator routes), taps + heatmap, **screen replay + LIVE**
(PNG frames of the app's own layer, emitted as rrweb events), Flutter/Dart errors,
rage taps, dead taps (text/image that was tapped but nothing redrew), network
failures you report, identity and funnel events.

Verified against production: 0.1 on the Android emulator and Windows desktop
(2026-11-23); 0.2 on the Android emulator (2026-12-09).

## Use
```dart
Future<void> main() async {
  await HotMaps.start('site_xxxxxxxxxxxxxxxx',             // QA mode: records everything
      options: const HotMapsOptions(appName: 'com.example.app')); // your package id
  runApp(const HotMapsRecorder(child: MyApp()));
}

MaterialApp(navigatorObservers: [HotMaps.navigatorObserver], ...)
```
Optional:
```dart
HotMaps.identify('customer-42', {'plan': 'pro'});
HotMaps.track('purchase', {'value': 129.9});
HotMaps.stage('checkout');
HotMaps.networkError('GET', url, 500, 840);
HotMaps.reportError(e, st);
HotMaps.screen('Settings');            // apps without Navigator routes
const HotMapsMask(child: ...)          // never appears in the recording
```
`appName` should be your package / bundle id: if the project in the dashboard is
locked to a package id, batches from any other app name are dropped.

PRODUCTION mode (`HotMapsOptions(mode: HotMapsMode.production)`) records nothing
until `HotMaps.setConsent(true)` and shows a "● מוקלט" badge while recording.

**Android release builds need** `<uses-permission android:name="android.permission.INTERNET" />`
in `android/app/src/main/AndroidManifest.xml` (Flutter only adds it to debug builds).
macOS needs the `com.apple.security.network.client` entitlement.

## AI agent / chatbot monitoring (0.3.0)

```dart
final turn = HotMaps.ai.ask(conversationId: id, length: question.length);
try { final reply = await bot(question); turn.answer(length: reply.length); }
catch (_) { turn.fail('timeout'); }                 // short machine code
HotMaps.ai.feedback(false, conversationId: id);     // 👍 / 👎
HotMaps.ai.retry(conversationId: id); HotMaps.ai.handoff(conversationId: id);
```

Metadata only: the SDK sends lengths, latency and an ok/error code, never the question or answer text. HotMaps works out the rest from the recording (asked again, rage-tapped, left, asked for a human) and shows it in the dashboard tab **"הבוט שלי"** and through the MCP tools `agent_health` / `agent_failures`.

## Cost discipline
Frames only after Flutter painted something new, ≤1/s (2/s while watched LIVE),
~360px wide, identical frames dropped (≈15–25 KB each). In the default "touch"
mode frames pause after 6s without a touch and resume on the next one. Uploads are
gzipped. On phones, screen media waits for Wi-Fi (`mediaOnWifiOnly`); events always
go. Unsent data is kept on disk, bounded to 20 MB. Same session if the user returns
within 15 minutes. Password (obscured) fields and `HotMapsMask` regions are painted
over on the device.

## Remote control (no app release)
The project owner dials behaviour from the server; the SDK reads it from every
upload response: kill switch, events-only, % of sessions with screen, capture mode
(touch / change / always), frame interval, frames-per-minute cap, upload interval,
daily cellular budget. A killed SDK pings once a minute so it can be switched back on.

## Freezes
A watchdog isolate notices when the UI isolate stops answering for 5s and records
"ANR: app frozen ≥5s on <screen>" — sent when the app recovers, or on the next
launch if the user had to kill it. (Dart cannot capture the frozen isolate's stack.)

## Limits (v0.2)
- Platform views (maps, web views inside Flutter) appear blank in frames.
- Wi-Fi detection is by network interface (no plugin); unknown = treated as cellular.

Example app: `example/` (Android + Windows).
