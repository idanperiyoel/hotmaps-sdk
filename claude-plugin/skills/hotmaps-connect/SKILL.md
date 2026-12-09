---
name: hotmaps-connect
description: Connect the current project to HotMaps (session replay, heatmaps, crash/freeze/fault analytics) — detects the stack (any website, Next.js/React/Vite, WordPress, Shopify, Android, iOS, Flutter, Electron/Tauri), creates the HotMaps project, installs the right tag or SDK, and verifies that real sessions are arriving. Use when the user asks to add session replay, heatmaps, user recordings, real-user monitoring, "see what users do", or to connect HotMaps.
---

# Connect a project to HotMaps

HotMaps records what real users actually do — every screen, tap, scroll, error,
failed request, crash and freeze — as replays you can play back, plus heatmaps
and frustration signals. Free tier: 5 projects, 1 GB of recordings per month,
1,000 viewed visitors per month, no card.

## 0. Key

You need a HotMaps **write** API key (`hm_live_…`). If `HOTMAPS_API_KEY` is not
set in the environment:
1. Ask the user to sign up / sign in at https://hotmaps.doogree.co.il
   (dashboard → **API keys** → New key → scope **write**).
2. Ask them to put it in the shell environment as `HOTMAPS_API_KEY` or in the
   project's git-ignored `.env`. Never write the key into client code or commit it.

API base: `https://api.hotmaps.doogree.co.il`, header `Authorization: Bearer $HOTMAPS_API_KEY`.

## 1. Detect the stack

Look at the repo and pick ONE path:

| Found | Path |
|---|---|
| `next.config.*`, `app/layout.*` | Website — Next.js |
| `index.html` + Vite/CRA | Website — `<head>` of index.html |
| WordPress theme / `functions.php` | Website — WordPress (WPCode or theme header) |
| `layout/theme.liquid` | Website — Shopify |
| Plain HTML site | Website — every page's `<head>` (or the shared layout) |
| `build.gradle(.kts)` with `com.android.application` | App — Android |
| `*.xcodeproj` / `Package.swift` app target | App — iOS |
| `pubspec.yaml` with `flutter:` | App — Flutter |
| `electron` / `@tauri-apps` in package.json / Cargo.toml | App — desktop (use the website tag + `data-site-domain`) |

Tell the user in one line what you detected.

## 2. Create the project (idempotent)

First reuse: if `.hotmaps.json` exists in the repo root, read `siteId` from it
and skip to step 3. Otherwise list existing projects and reuse one that matches:

```bash
curl -s https://api.hotmaps.doogree.co.il/sites -H "Authorization: Bearer $HOTMAPS_API_KEY"
```

Website (use the production domain, e.g. `example.com`):
```bash
curl -s -X POST https://api.hotmaps.doogree.co.il/sites \
  -H "Authorization: Bearer $HOTMAPS_API_KEY" -H "content-type: application/json" \
  -d '{"domain":"example.com","name":"My site"}'
# then mark it verified so recording starts immediately:
curl -s -X POST https://api.hotmaps.doogree.co.il/sites/SITE_ID/verify -H "Authorization: Bearer $HOTMAPS_API_KEY"
```

App (platform = `android` | `ios` | `flutter` | `desktop`; `appId` = package /
bundle id — locks the project to that app):
```bash
curl -s -X POST https://api.hotmaps.doogree.co.il/sites \
  -H "Authorization: Bearer $HOTMAPS_API_KEY" -H "content-type: application/json" \
  -d '{"kind":"app","platform":"android","name":"My app","appId":"com.example.app"}'
```

`403 project_limit` = the free plan's 5 projects are used — tell the user.
Save `{ "siteId": "…", "kind": "web|app" }` to `.hotmaps.json` (not secret; commit it).

## 3. Install

**Website** — one tag in `<head>`:
```html
<script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="SITE_ID"></script>
```
Next.js App Router: `next/script` with `strategy="afterInteractive"` in the root layout.
Desktop shells add `data-site-domain="<project domain>"`.

**Android** — `settings.gradle.kts`: `maven("https://hotmaps.doogree.co.il/maven")`;
`app/build.gradle.kts`: `implementation("co.il.doogree:hotmaps:1.3.0")`;
in `Application.onCreate`: `HotMaps.start(this, "SITE_ID")`.

**iOS** — Swift Package `https://github.com/idanperiyoel/hotmaps-sdk`, product
`HotMaps`; at launch: `HotMaps.start(siteId: "SITE_ID")`.

**Flutter** — pubspec:
```yaml
hotmaps_flutter:
  git: { url: https://github.com/idanperiyoel/hotmaps-sdk.git, path: flutter/hotmaps_flutter }
```
`main()`: `await HotMaps.start('SITE_ID', options: const HotMapsOptions(appName: 'com.example.app'));`
then `runApp(const HotMapsRecorder(child: MyApp()));` and add
`HotMaps.navigatorObserver` to `navigatorObservers`.

Optional but valuable — report the business moments so faults are tied to money:
`hotmaps.track('purchase', {orderId, value})`, `hotmaps.identify(userId)` on web;
`HotMaps.track(...)` / `HotMaps.identify(...)` in the SDKs.

Privacy: password and payment fields are never captured; use `data-mask="all"`
(web) or the SDK's production/consent mode for consent-first recording.

## 4. Verify — never report success before this

```bash
curl -s https://api.hotmaps.doogree.co.il/sites/SITE_ID/install-status -H "Authorization: Bearer $HOTMAPS_API_KEY"
```
- `receiving` → done. ✅
- `waiting` → ask the user to open the site / run the app and use it for a
  minute, then check again. Installed is not the same as recording.
- `not_verified` → run the verify call from step 2.

Finish with: project id, what was installed where, the dashboard link
`https://hotmaps.doogree.co.il/sites/SITE_ID`, and a reminder that the
`hotmaps-debug` skill can read faults over MCP.
