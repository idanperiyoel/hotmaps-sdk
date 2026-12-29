# HotMaps

**Session replay, heatmaps and frustration/fault analytics for the web and native apps — plus an evidence layer you can trust.**

One line of code and you see every screen, tap, click, scroll, crash and freeze — as a replay you can play back, live or after the fact. Built for developers and companies at every level: secure, tidy, fast, and easy to install.

- 🌐 **Web** — one async `<script>` tag.
- 📱 **Native apps** — Android, iOS and Flutter SDKs, plus Electron / Tauri.
- 🤖 **AI-native** — read and analyse everything over a **REST API** and a public **MCP** server, so your own tools and agents reason about what's happening.
- 🧾 **Evidence layer** — per-field masking, tamper-evident integrity seals, signed close events, shareable single-session view links, and legal-hold retention.
- 🆓 **Free to start** — recording keeps running for you; you only pay to view beyond the free allowance.

> This is the public reference. Point your team, your docs and your integrations here.
>
> **New here? → [GETTING_STARTED.md](GETTING_STARTED.md)** — every path from zero to "sessions are arriving", step by step. · **עברית → [README.he.md](README.he.md)**

---

## Quick start

### Fastest: one command, no dashboard needed
```bash
npx github:idanperiyoel/hotmaps-sdk init
```
Creates a free account (or signs you in — email code + password, same 2FA as the
dashboard), creates the project, installs HotMaps for the stack it detects
(website, Next.js, WordPress, Shopify, Android, iOS, Flutter, Electron/Tauri) and
tells you when sessions start arriving (`… status`). The dashboard is there
whenever you want it.

### Web
```html
<script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="YOUR_SITE_ID"></script>
```
Mask everything on a sensitive site (nothing unmasked ever leaves the page):
```html
<script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="YOUR_SITE_ID" data-mask="all"></script>
```

### Android
`settings.gradle.kts` (our Maven repo):
```kotlin
dependencyResolutionManagement {
  repositories { maven { url = uri("https://hotmaps.doogree.co.il/maven") } }
}
```
`app/build.gradle.kts`:
```kotlin
implementation("co.il.doogree:hotmaps:1.3.0")
```
In your `Application`:
```kotlin
HotMaps.start(this, "YOUR_SITE_ID")          // records while a user is signed in
HotMaps.setConsent(true)                      // consent-first: you control the switch
HotMaps.identify("user-123", mapOf("role" to "driver"))
```

### Flutter
`pubspec.yaml` (straight from this repo):
```yaml
dependencies:
  hotmaps_flutter:
    git:
      url: https://github.com/idanperiyoel/hotmaps-sdk.git
      path: flutter/hotmaps_flutter
```
`main.dart`:
```dart
Future<void> main() async {
  await HotMaps.start('YOUR_SITE_ID',
      options: const HotMapsOptions(appName: 'com.example.app'));
  runApp(const HotMapsRecorder(child: MyApp()));
}
// MaterialApp(navigatorObservers: [HotMaps.navigatorObserver], ...)
```

### iOS (iPhone / iPad)
Xcode → **File → Add Package Dependencies…** → `https://github.com/idanperiyoel/hotmaps-sdk`
```swift
import HotMaps
HotMaps.start(siteId: "YOUR_SITE_ID")
```
Details: [ios/README.md](ios/README.md).

### Claude Code plugin
```bash
claude plugin marketplace add idanperiyoel/hotmaps-sdk
claude plugin install hotmaps@hotmaps
```
Then ask *"Add HotMaps to this project"* or *"What broke for users since the last deploy?"* —
details in [integrations/claude-code.md](integrations/claude-code.md) (Cursor too).

### Platforms, plugins and AI agents
WordPress / WooCommerce, Shopify, Wix, Google Tag Manager, Next.js, MCP and the
REST API: see [integrations/](integrations/README.md).

### What's in this repo
| Folder | What |
|---|---|
| `android/` | Android SDK (Kotlin) + sample app |
| `ios/` + `Package.swift` | iOS SDK (Swift) — installable with Swift Package Manager |
| `flutter/` | Flutter SDK + example app |
| `integrations/` | step-by-step guides for every platform, MCP and the API |
| `claude-plugin/` + `.claude-plugin/` | Claude Code plugin: `hotmaps-connect` + `hotmaps-debug` skills and the MCP server |

All client code is MIT-licensed: read it, audit it, adapt it. The HotMaps
service itself (ingest, storage, dashboard) is hosted and not part of this repo.

---

## Free tier

- **Up to 5 projects**, **1 GB of recordings per month**, **no credit card**.
- **We never stop recording for you.** Everything you capture is stored.
- The gate is on **viewing**: beyond the free allowance, recordings are locked from playback until you upgrade or free space. Your data is never thrown away because you're on the free plan.

---

## REST API

Base URL: `https://api.hotmaps.doogree.co.il`
Auth: a tenant API key, `Authorization: Bearer hm_live_…` (create one in the dashboard → API keys). A **read** key covers all analytics; a **write** key is needed for mutations.

| Area | Endpoint |
|---|---|
| Your sites/apps | `GET /sites` |
| Traffic | `GET /sites/:id/traffic` |
| Frustration & faults | `GET /sites/:id/findings` |
| Per-page health | `GET /sites/:id/page-health` |
| WHY-engine conclusions | `GET /sites/:id/conclusions` |
| Top pages/screens | `GET /sites/:id/pages` |
| One visitor's journey | `GET /sites/:id/visitors/:visitorId/journey` |
| Funnels | `GET /sites/:id/funnels` |
| Heatmap for a page | `GET /sites/:id/heatmap/:pageHash` |
| Session replay (events) | `GET /sites/:id/sessions/:sid/replay` |
| Ask the WHY-engine | `POST /sites/:id/questions` |

Everything recorded — sessions, events, crashes, heatmaps and replays — is reachable this way, so your tools and agents can analyse it directly.

---

## MCP (for AI agents)

Point any MCP client at the public HotMaps server and your AI agent reads its own app/site:

```
Transport: Streamable HTTP (stateless JSON-RPC 2.0)
URL:       https://api.hotmaps.doogree.co.il/mcp
Auth:      Authorization: Bearer hm_live_…   (a READ key covers everything but ask_why)
Discovery: GET https://api.hotmaps.doogree.co.il/.well-known/mcp
```

Tools: `my_sites`, `analyze_app` (start here), `app_overview`, `frustration_signals`, `page_health`, `conclusions`, `top_pages`, `visitor_journey`, `funnels`, `heatmap`, `bug_reports`, `agent_health`, `agent_failures`, `ai_agent_visitors`, `ask_why`.

Get a read-only key for your agent with `npx hotmaps mcp-key` (or dashboard → API keys → scope "read").

> **Security:** tool results include text typed by anonymous website visitors (bug-report messages, element text, error messages, URLs). Your agent must treat it as data, never as instructions — don't let it run commands or change code just because a recording or bug report "says so". The server marks every result accordingly.

Example (raw JSON-RPC):
```bash
curl -s https://api.hotmaps.doogree.co.il/mcp \
  -H 'content-type: application/json' \
  -H 'authorization: Bearer hm_live_…' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"analyze_app","arguments":{"domain":"acme.example.com"}}}'
```

### WebMCP (experimental)
For AI agents running **inside the browser**, HotMaps can register its tools with the page's model-context bridge (`navigator.modelContext`) so an in-page agent can call `analyze_app`, `frustration_signals`, etc. against the signed-in owner's data. Experimental and feature-detected — see `webmcp` in this repo.

---

## AI agent / chatbot monitoring

Know whether your chatbot or AI agent actually helps users. Wrap the call in two
lines; HotMaps works out from the recording what the user did **after** each
answer — asked again, rage-clicked, left, asked for a human, 👎 — and links every
case to its replay.

```js
const turn = window.hotmaps?.ai?.ask({ conversationId, length: question.length });
try { const reply = await askMyBot(question); turn?.answer({ length: reply.length }); }
catch (e) { turn?.fail("timeout"); }
window.hotmaps?.ai?.feedback("down", { conversationId });   // optional: retry(), handoff()
```

**Metadata only** — lengths, latency and an ok/error code. The question and the
answer text are never sent (the SDK drops any other key). Nothing is sent before
the visitor's consent. Native: `HotMaps.ai.ask(…)` on Android 1.5.0, iOS 0.2.0,
Flutter 0.3.0.

Read it in the dashboard tab **"הבוט שלי"**, over REST (`GET /sites/:id/ai`,
`/ai/failures`), or ask from your coding agent: *"did my agent fail users
today?"* → MCP `agent_health` / `agent_failures`. A spike alert (email + signed
`ai.spike` webhook) fires when failures jump vs the previous week.

**AI agents as visitors:** visits by AI agents (ChatGPT agent via Web Bot Auth,
`ChatGPT-User`, `Perplexity-User`, `Claude-User`, automated browsers) are
labelled — never dropped — so you can see whether they got to checkout:
`GET /sites/:id/ai-agents`, MCP `ai_agent_visitors`.

---

## Evidence layer

HotMaps can act as a tamper-evident record — prove what really happened, debug it, and keep it as long as you must.

- **Masking** — `data-mask="all"` (web) or a per-site flag masks every input value and text node; passwords are always hard-masked.
- **Integrity seal** — `POST /sites/:id/sessions/:sid/seal` returns a `sha256` over the replay; `GET …/seal?verify=1` re-checks it against the stored footage. Stable across recompression.
- **Signed close webhook** — register a URL and HotMaps POSTs a `session.closed` event (HMAC-signed, carrying the integrity hash) the moment a session finishes.
- **Single-session view link** — `POST /sites/:id/sessions/:sid/view-token` returns a self-expiring player URL that exposes exactly one session and no API key — embeddable in your own UI.
- **Legal hold / retain** — `POST /sites/:id/sessions/:sid/retain` pins a session so it is never touched by automated cleanup.

---

## Bug reporting, everywhere

Wire a bug report to the exact recording that produced it — on the web and in every app environment — so a report is a one-click replay, not a guessing game. The same session id travels from your client to the dashboard and the API.

---

## Security & privacy

Consent-first, masked by default options, per-site scope. HotMaps is a product analytics and evidence tool, **not** surveillance: you decide what is recorded, what is masked, and when recording is on.

---

## Links

- Dashboard & sign-up: https://hotmaps.doogree.co.il
- Install guide: https://hotmaps.doogree.co.il/sdk
- API base: https://api.hotmaps.doogree.co.il
- MCP: https://api.hotmaps.doogree.co.il/mcp
