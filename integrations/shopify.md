# Shopify

1. Online Store → **Themes** → ⋯ → **Edit code**.
2. Open `layout/theme.liquid`.
3. Paste right before `</head>`:

```html
<script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="YOUR_SITE_ID"></script>
```

4. **Save**. Open the store in a new tab and browse — the first visitor shows up
   in the dashboard within seconds.

Checkout pages on Shopify are hosted by Shopify and can't load third-party
scripts on non-Plus plans; the storefront, product, and cart pages are recorded.
