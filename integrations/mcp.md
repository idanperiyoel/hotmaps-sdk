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
`conclusions`, `top_pages`, `visitor_journey`, `funnels`, `heatmap`, `ask_why`, `bug_reports`.

Start with `my_sites` to get a `siteId`, then `analyze_app` for a snapshot.

### Limits

Every MCP tool call counts toward the plan's monthly API allowance
(free: 3,000 calls/month, 60/minute). Over the limit the tool returns
`api_quota_exceeded` or `rate_limited`. Current usage is on the API keys page.
