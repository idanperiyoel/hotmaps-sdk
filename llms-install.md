# Installing the HotMaps MCP server (for AI agents such as Cline)

HotMaps is a **remote** MCP server — nothing to clone, build or run locally.

1. Ask the user for a HotMaps API key (`hm_live_…`). They create one at
   https://hotmaps.doogree.co.il → **API keys** (free account; a **read** key is
   enough for every tool except `ask_why`). If they have no account yet, they can
   sign up from the terminal with `npx hotmaps init`.
2. Add this server to the MCP settings (Cline: `cline_mcp_settings.json`):

```json
{
  "mcpServers": {
    "hotmaps": {
      "type": "streamableHttp",
      "url": "https://api.hotmaps.doogree.co.il/mcp",
      "headers": { "Authorization": "Bearer hm_live_YOUR_KEY" },
      "disabled": false
    }
  }
}
```

3. Verify: call `my_sites` — it lists the sites/apps the key can read. Then
   `analyze_app { siteId }` for a one-call snapshot.

## Tools

| Tool | What it returns |
|---|---|
| `my_sites` | Sites/apps the key can read (ids, domains). |
| `analyze_app` | **Start here** — traffic, top faults, WHY-engine conclusions, busiest pages. |
| `app_overview` | Traffic over a window. |
| `frustration_signals` | Rage/dead clicks, JS/network errors, crashes — each with where / why / fix and a replay link. |
| `page_health`, `top_pages` | Worst and busiest pages/screens. |
| `visitor_journey` | One user's timeline with replay deep-links. |
| `funnels`, `heatmap` | Drop-off and click/scroll heatmaps. |
| `bug_reports` | User bug reports, each linked to its recording. |
| `agent_health`, `agent_failures` | Did the app's own chatbot / AI agent fail users (asked again, rage-clicked, left, asked for a human, 👎)? Needs the app to report turns with `hotmaps.ai.*` — metadata only. |
| `ai_agent_visitors` | AI agents that visited the site and how far they got. |
| `ask_why` | Ask the WHY-engine a question (needs a **write** key). |

Recordings are of real people: report behaviour, not personal data. Inputs are
masked by HotMaps.
