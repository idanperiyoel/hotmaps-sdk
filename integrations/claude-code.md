# Claude Code, Cursor and other AI coding agents

## Claude Code — plugin (two skills + the MCP server)

```bash
claude plugin marketplace add idanperiyoel/hotmaps-sdk
claude plugin install hotmaps@hotmaps
export HOTMAPS_API_KEY=hm_live_…   # dashboard → API keys (write to connect, read to debug)
```

Then just ask:
- *"Add HotMaps to this project"* → `hotmaps-connect` detects the stack, creates
  the project, installs the tag/SDK and checks that real sessions arrive.
- *"What broke for users since yesterday's deploy?"* → `hotmaps-debug` reads the
  faults over MCP, opens the replays, finds the code and fixes it.

## Cursor

Add the MCP server (Settings → MCP, or `.cursor/mcp.json`):

```json
{
  "mcpServers": {
    "hotmaps": {
      "url": "https://api.hotmaps.doogree.co.il/mcp",
      "headers": { "Authorization": "Bearer hm_live_…" }
    }
  }
}
```

Optional project rule (`.cursor/rules/hotmaps.mdc`):

```markdown
---
description: Use HotMaps to check real-user behaviour before and after changes
alwaysApply: false
---
When asked what broke, why users drop, or to verify a release, call the hotmaps
MCP tools (my_sites → analyze_app → frustration_signals), open the session
replays they reference, map each finding to code, and fix it. Link the replay
https://hotmaps.doogree.co.il/sites/<siteId>/sessions/<sessionId> as proof.
```

## Any other agent

Everything is plain HTTP: see [mcp.md](mcp.md) and [api.md](api.md).
