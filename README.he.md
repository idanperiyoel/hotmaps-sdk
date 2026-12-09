<div dir="rtl">

# HotMaps — מדריך חיבור בעברית

**HotMaps מקליט מה המשתמשים באמת עושים** — באתר, ב-Android, ב-iPhone וב-Flutter — ואומר מה נשבר, איפה, למה ואיך לתקן.
חינם: 5 פרויקטים, 1GB הקלטות בחודש, 1,000 גולשים לצפייה בחודש, בלי כרטיס אשראי.

## הדרך הכי מהירה — פקודה אחת

מתוך תיקיית הפרויקט:

```bash
npx github:idanperiyoel/hotmaps-sdk init
```

הפקודה פותחת חשבון חינם (או מחברת לחשבון קיים — קוד במייל + סיסמה), מזהה אם זה אתר, Next.js, WordPress, Shopify, Android, iPhone או Flutter, יוצרת פרויקט ומתקינה. בסוף:

```bash
npx github:idanperiyoel/hotmaps-sdk status
```

מראה אם ההקלטות מגיעות. **לא צריך להיכנס לממשק** — אבל הוא תמיד שם: https://hotmaps.doogree.co.il

## אתר — שורה אחת

```html
<script async src="https://cdn.hotmaps.doogree.co.il/d.js" data-site="YOUR_SITE_ID"></script>
```

ב-`<head>` של כל עמוד. מדריכים מדויקים: [WordPress](integrations/wordpress.md) · [Shopify](integrations/shopify.md) · [Wix](integrations/wix.md) · [Google Tag Manager](integrations/gtm.md) · [Next.js](integrations/nextjs.md)

## אפליקציות

- **Android:** [android/README.md](android/README.md)
- **iPhone / iPad:** ב-Xcode → Add Package Dependencies → `https://github.com/idanperiyoel/hotmaps-sdk`
- **Flutter:** [flutter/hotmaps_flutter/README.md](flutter/hotmaps_flutter/README.md)

## סוכן AI

- **Claude Code:** `claude plugin marketplace add idanperiyoel/hotmaps-sdk` ואז "חבר HotMaps לפרויקט"
- **MCP / Cursor:** [integrations/mcp.md](integrations/mcp.md) · **API:** [integrations/api.md](integrations/api.md)

## פרטיות

סיסמאות ותשלומים לא נקלטים לעולם, אפשר להסתיר כל שדה, מצב הסכמה לאפליקציות, והשהיה מרחוק בלחיצה. כל הקוד של ה-SDK פתוח כאן — רואים בדיוק מה נאסף.

המדריך המלא (באנגלית): [GETTING_STARTED.md](GETTING_STARTED.md)

</div>
