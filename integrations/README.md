# Connect HotMaps from anywhere

Every path ends in the same place: your project in the dashboard. Create a free
project at https://hotmaps.doogree.co.il (5 projects, 1 GB of recordings per
month, free forever) and copy its `YOUR_SITE_ID`.

| You have | How |
|---|---|
| Any website | one `<script>` tag in `<head>` (below) |
| WordPress / WooCommerce | [wordpress.md](wordpress.md) |
| Shopify | [shopify.md](shopify.md) |
| Wix | [wix.md](wix.md) |
| Google Tag Manager | [gtm.md](gtm.md) |
| Next.js / React / Vite | [nextjs.md](nextjs.md) |
| Android app | [../android](../android) |
| iPhone / iPad app | Swift Package Manager — this repo's URL |
| Flutter app | [../flutter](../flutter) |
| Electron / Tauri | the website tag in your `index.html` with `data-site-domain` |
| AI agent (Claude, Cursor, …) | [mcp.md](mcp.md) · Claude Code plugin: [claude-code.md](claude-code.md) |
| Your own code, any language | [api.md](api.md) |

## The website tag

```html
<script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="YOUR_SITE_ID"></script>
```

Recording is consent-first and masked: password and payment fields are never
captured, and `data-mask="all"` masks every input on sensitive sites.

## Security model

- The site id is a **public** identifier: it lets a page *send* data to its own
  project, never read it. Website data is accepted only from the project's own
  domain; app projects can be locked to their package / bundle id.
- **Reading** data needs a personal API key (`hm_live_…`), created in the
  dashboard, scoped read or write, revocable at any time, and metered by plan.
- No secret ever belongs in client code. If you find one, report it to us.
