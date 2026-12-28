# AI agents over MCP

HotMaps runs a public remote MCP server (Streamable HTTP, stateless):

```
https://api.hotmaps.doogree.co.il/mcp
```

Create a **read** key in the dashboard (API keys → New key). A read key covers
every tool except `ask_why`, which needs a write key.

### Claude Code

```bash
claude mcp add --transport http hotmaps https://api.hotmaps.doogree.co.il/mcp \
  --header "Authorization: Bearer hm_live_…"
```

### Cursor / Claude Desktop / any MCP client

```json
{
  "mcpServers": {
    "hotmaps": {
      "type": "http",
      "url": "https://api.hotmaps.doogree.co.il/mcp",
      "headers": { "Authorization": "Bearer hm_live_…" }
    }
  }
}
```

### Tools

`my_sites`, `analyze_app`, `app_overview`, `frustration_signals`, `page_health`,
`conclusions`, `top_pages`, `visitor_journey`, `funnels`, `heatmap`, `ask_why`, `bug_reports`,
`agent_health`, `agent_failures`, `ai_agent_visitors`.

- `agent_health { siteId, days? }` — did your chatbot / AI agent fail users? OK rate,
  latency, and what users did after each answer (asked again, rage-clicked, left,
  asked for a human, 👎), ranked with a fix hint and a replay link. Needs the app to
  report turns with `hotmaps.ai.*` (metadata only — no conversation text).
- `agent_failures { siteId, days?, flag?, limit? }` — the individual bad turns.
- `ai_agent_visitors { siteId, days? }` — AI agents that visited the site and how far they got.

Start with `my_sites` to get a `siteId`, then `analyze_app` for a snapshot.

### Limits

Every MCP tool call counts toward the plan's monthly API allowance
(free: 3,000 calls/month, 60/minute). Over the limit the tool returns
`api_quota_exceeded` or `rate_limited`. Current usage is on the API keys page.
