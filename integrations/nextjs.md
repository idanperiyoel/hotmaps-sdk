# Next.js / React / Vite

### Next.js (App Router) — `app/layout.tsx`

```tsx
import Script from "next/script";

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html>
      <body>
        {children}
        <Script
          src="https://cdn.hotmaps.doogree.co.il/d.js"
          data-site="YOUR_SITE_ID"
          strategy="afterInteractive"
        />
      </body>
    </html>
  );
}
```

### Vite / Create React App — `index.html`

```html
<head>
  <script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="YOUR_SITE_ID"></script>
</head>
```

### Events and identity from your code

```ts
declare global { interface Window { hotmaps?: { track(n: string, p?: Record<string, string | number | boolean>): void; identify(uid: string, t?: Record<string, string | number | boolean>): void } } }

window.hotmaps?.track("add_to_cart", { sku: "A-1", value: 49.9 });
window.hotmaps?.identify("user-123", { plan: "pro" });
```

Single-page apps are handled automatically: route changes become new pages in
the session.
