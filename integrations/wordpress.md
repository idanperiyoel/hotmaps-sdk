# WordPress / WooCommerce

1. Install the free plugin **WPCode** (Plugins → Add New → "WPCode").
2. Code Snippets → **Header & Footer**.
3. Paste into **Header**:

```html
<script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="YOUR_SITE_ID"></script>
```

4. Save, open your site in a new tab and browse a little — the dashboard shows
   the first visitor within seconds.

### WooCommerce purchases (optional)

Report the order on the thank-you page so HotMaps ties revenue to the session.
In your theme's `functions.php`:

```php
add_action('woocommerce_thankyou', function ($order_id) {
  $o = wc_get_order($order_id);
  if (!$o) return;
  printf(
    "<script>(function(e,p){var h=window.hotmaps;if(h&&h.track){h.track(e,p)}else{(window.__hotmapsQueue=window.__hotmapsQueue||[]).push({m:'track',a:[e,p]})}})('purchase',{orderId:%s,value:%s,currency:%s});</script>",
    wp_json_encode((string) $order_id),
    wp_json_encode((float) $o->get_total()),
    wp_json_encode($o->get_currency())
  );
});
```
