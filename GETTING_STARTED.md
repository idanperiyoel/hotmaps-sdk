# Getting started with HotMaps

Everything you need to go from zero to "I can see what real users hit" — in one page.
Pick the path that fits you; each one ends with the same check: **sessions are arriving**.

- [1. Get an account and a key](#1-get-an-account-and-a-key)
- [2. Connect your project](#2-connect-your-project)
  - [Fastest: one command](#fastest-one-command)
  - [Website / web app](#website--web-app)
  - [Site builders: WordPress, Shopify, Wix, GTM](#site-builders)
  - [Android](#android) · [iPhone / iPad](#iphone--ipad) · [Flutter](#flutter) · [Electron / Tauri](#electron--tauri)
- [3. Verify it records](#3-verify-it-records)
- [4. Tell HotMaps what matters (optional)](#4-tell-hotmaps-what-matters-optional)
- [5. Use it from your AI agent](#5-use-it-from-your-ai-agent)
- [6. Privacy, consent and control](#6-privacy-consent-and-control)
- [7. Plans and limits](#7-plans-and-limits)
- [8. Troubleshooting](#8-troubleshooting)

---

## 1. Get an account and a key

Two equal ways — use whichever you like:

| | Terminal (no dashboard needed) | Dashboard |
|---|---|---|
| Sign up | `npx github:idanperiyoel/hotmaps-sdk init` asks for your email, emails you a code, and sets a password | https://hotmaps.doogree.co.il/signup |
| API key | created automatically and stored in `~/.hotmaps/credentials.json` | Dashboard → **API keys** → New key (`read` to analyse, `write` to create projects) |

Security is identical on both: email code + password (2FA). Keys look like
`hm_live_…`, can be revoked any time from **API keys**, and never belong in client code.

## 2. Connect your project

### Fastest: one command

From your project folder:

```bash
npx github:idanperiyoel/hotmaps-sdk init
```

It detects the stack (Next.js, Vite, plain HTML, WordPress, Shopify theme, Android,
iOS, Flutter, Electron/Tauri), creates the HotMaps project, installs the tag for
websites automatically (or prints the exact lines for apps), and writes
`.hotmaps.json` (safe to commit). Then:

```bash
npx github:idanperiyoel/hotmaps-sdk status
```

Using Claude Code? `claude plugin marketplace add idanperiyoel/hotmaps-sdk`,
`claude plugin install hotmaps@hotmaps`, then ask *"Add HotMaps to this project"*.

### Website / web app

One tag in `<head>` of every page (or the shared layout):

```html
<script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="YOUR_SITE_ID"></script>
```

- **Next.js / React / Vite:** [integrations/nextjs.md](integrations/nextjs.md)
- Single-page apps are handled automatically — route changes become pages in the session.
- Sensitive site? add `data-mask="all"` and every input is masked before it leaves the page.

<a name="site-builders"></a>
### Site builders: WordPress, Shopify, Wix, GTM

| Platform | Guide |
|---|---|
| WordPress / WooCommerce (incl. purchase tracking) | [integrations/wordpress.md](integrations/wordpress.md) |
| Shopify | [integrations/shopify.md](integrations/shopify.md) |
| Wix | [integrations/wix.md](integrations/wix.md) |
| Google Tag Manager | [integrations/gtm.md](integrations/gtm.md) |

### Android

`settings.gradle.kts`:
```kotlin
dependencyResolutionManagement { repositories { google(); mavenCentral(); maven("https://hotmaps.doogree.co.il/maven") } }
```
`app/build.gradle.kts`: `implementation("co.il.doogree:hotmaps:1.3.0")`
`Application.onCreate()`: `HotMaps.start(this, "YOUR_SITE_ID")` — details: [android/README.md](android/README.md)

### iPhone / iPad

Xcode → **File → Add Package Dependencies…** → `https://github.com/idanperiyoel/hotmaps-sdk`
```swift
import HotMaps
HotMaps.start(siteId: "YOUR_SITE_ID")
```
Details (consent mode, masking, crashes, network errors): [ios/README.md](ios/README.md)

### Flutter

```yaml
dependencies:
  hotmaps_flutter:
    git: { url: https://github.com/idanperiyoel/hotmaps-sdk.git, path: flutter/hotmaps_flutter }
```
```dart
Future<void> main() async {
  await HotMaps.start('YOUR_SITE_ID', options: const HotMapsOptions(appName: 'com.example.app'));
  runApp(const HotMapsRecorder(child: MyApp()));
}
// MaterialApp(navigatorObservers: [HotMaps.navigatorObserver], ...)
```
Details: [flutter/hotmaps_flutter/README.md](flutter/hotmaps_flutter/README.md)

### Electron / Tauri

The website tag in your app's `index.html`, plus the project's domain so ingest accepts it:
```html
<script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="YOUR_SITE_ID" data-site-domain="your-project-domain"></script>
```

## 3. Verify it records

Open the site / run the app and use it for a minute, then either:

- `npx github:idanperiyoel/hotmaps-sdk status` → **Recording — sessions are arriving**, or
- `GET https://api.hotmaps.doogree.co.il/sites/YOUR_SITE_ID/install-status` → `"status":"receiving"`, or
- the dashboard's project page shows the first session.

"Installed" is not "recording" — always check. See [Troubleshooting](#8-troubleshooting) if it stays `waiting`.

## 4. Tell HotMaps what matters (optional)

Recordings become far more useful when HotMaps knows the business moments:

```js
hotmaps.identify("user-123", { plan: "pro" });            // who this visitor is (your id)
hotmaps.track("add_to_cart", { sku: "A-1", value: 49.9 }); // any event
hotmaps.track("purchase", { orderId: "1042", value: 199 }); // money → faults get a ₪ value
```
Apps: `HotMaps.identify(...)` / `HotMaps.track(...)` in every SDK. Calls made before the
tag loads are queued (see [integrations/gtm.md](integrations/gtm.md) for the safe pattern).

**Bug reports linked to the recording** (off by default): turn on in the project's
settings — a floating "report a bug" button, or code-only `hotmaps.reportBug("…")`.
Each report links to the exact moment in the replay and is sent to email, a signed
webhook, the dashboard inbox and MCP.

## 5. Use it from your AI agent

- **MCP** (Claude, Cursor, any MCP client): [integrations/mcp.md](integrations/mcp.md)
- **Claude Code plugin** — connect + debug skills: [integrations/claude-code.md](integrations/claude-code.md)
- **REST API** (any language): [integrations/api.md](integrations/api.md)

A good first prompt: *"Use HotMaps to find what broke for users in the last 7 days, open
the replays, find the cause in this repo and fix it."*

## 6. Privacy, consent and control

- Password and payment fields are never captured; `data-mask="all"` masks every input.
- Apps have a **production / consent mode**: nothing is recorded until `setConsent(true)`,
  and a small "recorded" badge is shown.
- An optional consent banner can gate recording until the visitor agrees.
- From the project's settings you can **pause recording instantly**, sample a share of
  sessions, or switch app screen capture off — no code change, no app release.
- All client code in this repository is open source (MIT): read exactly what is collected.
- Recordings are never auto-deleted; you can delete a session or a project any time.

## 7. Plans and limits

| | Free | Paid (from ₪229 + VAT / month) |
|---|---|---|
| Projects | 5 (websites + apps) | unlimited |
| Visitors you can view / month | 1,000 | 5,000 → 100,000 |
| Recordings | 1 GB / month, kept forever | kept forever |
| How far back you can open | 30 days | 90 days; add-on up to full history |
| API + MCP calls | 3,000 / month | 100,000 / month |

Recording never stops on any plan — limits only decide what you can **view**.
Details: https://hotmaps.doogree.co.il/pricing

## 8. Troubleshooting

| Symptom | Fix |
|---|---|
| `status` stays `waiting` | Make sure the page you opened has the tag with **your** `data-site`, then browse for a minute. Ad/tracker blockers in your own browser can block it — try another browser. |
| Website project, but nothing from a staging domain | The project accepts its own domain and its subdomains. Create a separate project for a different domain. |
| App sends nothing | Check the site id, that the app has network access, and (production mode) that `setConsent(true)` was called. |
| `domain_not_claimable` when creating a project | Use your own domain or subdomain (e.g. `shop.example.com`, `myapp.vercel.app`), not `co.il` / `vercel.app` itself. |
| `project_limit` | The free plan allows 5 projects — delete one or upgrade. |
| `429` from the API | Per-minute or monthly API limit for your plan; usage is on the dashboard's **API keys** page. |
| Your site sets a Content-Security-Policy | Allow `https://cdn.hotmaps.doogree.co.il` in `script-src` and `https://ingest.hotmaps.doogree.co.il` in `connect-src`. |

Still stuck? Open an issue in this repository.
