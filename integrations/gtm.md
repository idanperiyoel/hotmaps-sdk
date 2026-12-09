# Google Tag Manager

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
