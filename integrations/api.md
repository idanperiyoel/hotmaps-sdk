# REST API — any language

Base URL: `https://api.hotmaps.doogree.co.il`
Auth: `Authorization: Bearer hm_live_…` (create in the dashboard → API keys).

```bash
curl https://api.hotmaps.doogree.co.il/sites \
  -H "Authorization: Bearer hm_live_…"
```

| Read | Endpoint |
|---|---|
| Your projects | `GET /sites` |
| Traffic overview | `GET /sites/{siteId}/traffic` |
| Frustration / fault findings | `GET /sites/{siteId}/findings?days=7` |
| Page health | `GET /sites/{siteId}/page-health` |
| Top pages / screens | `GET /sites/{siteId}/pages` |
| Funnels | `GET /sites/{siteId}/funnels` |
| One visitor's journey | `GET /sites/{siteId}/visitors/{visitorId}` |
| Heatmap for a page | `GET /sites/{siteId}/heatmap/{pageHash}` |
| WHY-engine conclusions | `GET /sites/{siteId}/conclusions` |
| This month's API usage | `GET /me/api-usage` |

| Write (write key) | Endpoint |
|---|---|
| Ask the WHY-engine | `POST /sites/{siteId}/questions` `{ "question": "…" }` |
| Remote control (pause, sampling, capture mode) | `PATCH /sites/{siteId}` `{ "killSwitch": true }` |

### Limits and errors

Each response carries `x-hm-api-used` and `x-hm-api-limit`. Over the plan's
allowance you get **429** with `{"error":"api_quota_exceeded"}` (monthly) or
`{"error":"rate_limited"}` (per minute, retry after 60 s).

| Plan | Calls / month | Calls / minute |
|---|---|---|
| Free | 3,000 | 60 |
| Paid | 100,000 | 600 |
