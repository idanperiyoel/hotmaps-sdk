# Google Tag Manager

## Option A — the HotMaps tag template (no code)

1. Download [`gtm-template/template.tpl`](gtm-template/template.tpl).
2. GTM → **Templates → Tag Templates → New → ⋮ → Import** → pick the file → **Save**.
3. **Tags → New** → choose **HotMaps** → action **Install HotMaps**, paste your project id
   (`site_…`) → trigger **All Pages** → **Save → Submit**.
4. Events: add another HotMaps tag with action **Send an event** (e.g. `lead`, `purchase`)
   or **Identify the signed-in user**, on whatever trigger you already use.

The template only loads `https://cdn.hotmaps.doogree.co.il/*` and only touches
`window.hotmaps.track`, `window.hotmaps.identify` and `window.__hotmapsQueue` (GTM shows
these permissions when you import it).

## Option B — Custom HTML

1. **Tags → New** → Tag type **Custom HTML**.
2. Paste:

```html
<script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="YOUR_SITE_ID"></script>
```

3. Triggering: **All Pages**.
4. **Save → Submit** (publish the container).

Fire events from other GTM tags the same way:

```html
<script>
  (function (e, p) {
    var h = window.hotmaps;
    if (h && h.track) h.track(e, p);
    else (window.__hotmapsQueue = window.__hotmapsQueue || []).push({ m: "track", a: [e, p] });
  })("lead", { form: "contact" });
</script>
```
