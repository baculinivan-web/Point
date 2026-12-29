# Point MCP Relay (Cloudflare Workers)

Stateless, zero-telemetry WebSocket relay that bridges cloud AI Remote MCP clients (Claude, ChatGPT, Perplexity, Mistral Le Chat, Gemini) to Point running locally on macOS.

- **Free tier**: uses Cloudflare Workers Free + SQLite-backed Durable Objects + WebSocket Hibernation (idle WebSockets do not consume compute).
- **Zero telemetry & zero persistence**: no user database, no analytics, no request logging, observability disabled.
- **Capability URL security**: each Point installation generates a local 256-bit random token stored in macOS Keychain:
  - Mac connects to `wss://<worker-domain>/w/<secret>`
  - AI connector calls `https://<worker-domain>/m/<secret>` (Streamable HTTP JSON-RPC)
  - Regenerating the token in Point Settings immediately revokes the previous URL.

## Deploy to your Cloudflare Free account

```bash
cd mcp-relay
npm install
npx wrangler login
npx wrangler deploy
```

Wrangler will print your worker URL, e.g. `https://point-mcp-relay.<your-subdomain>.workers.dev`.

Paste that base URL into **Point → Settings → Side App → Relay URL**.
