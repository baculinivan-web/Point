import { DurableObject } from "cloudflare:workers";

export interface Env {
  MCP_RELAY: DurableObjectNamespace<McpRelaySession>;
}

interface RelayRequestEnvelope {
  type: "mcp_request";
  reqId: string;
  method: string;
  body: string;
}

interface RelayResponseEnvelope {
  type: "mcp_response";
  reqId: string;
  status: number;
  contentType?: string;
  body: string;
}

const SECRET_PATTERN = /^[A-Za-z0-9_-]{32,128}$/;
const MAX_BODY_BYTES = 1_048_576; // 1 MiB
const REQUEST_TIMEOUT_MS = 25_000;

function corsHeaders(request: Request): Headers {
  const headers = new Headers();
  const origin = request.headers.get("Origin");
  headers.set("Access-Control-Allow-Origin", origin || "*");
  headers.set("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS");
  headers.set(
    "Access-Control-Allow-Headers",
    "Content-Type, Accept, Mcp-Session-Id, MCP-Protocol-Version, Authorization"
  );
  headers.set("Access-Control-Expose-Headers", "Mcp-Session-Id, MCP-Protocol-Version");
  headers.set("Cache-Control", "no-store");
  return headers;
}

function jsonRpcError(
  request: Request,
  status: number,
  code: number,
  message: string
): Response {
  const headers = corsHeaders(request);
  headers.set("Content-Type", "application/json");
  return new Response(
    JSON.stringify({
      jsonrpc: "2.0",
      id: null,
      error: { code, message }
    }),
    { status, headers }
  );
}

async function deriveSessionId(secret: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(`point-mcp-v1:${secret}`)
  );
  const bytes = new Uint8Array(digest);
  let hex = "";
  for (const byte of bytes) {
    hex += byte.toString(16).padStart(2, "0");
  }
  return hex;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders(request) });
    }

    const url = new URL(request.url);
    if (url.pathname === "/health") {
      return new Response("ok", {
        status: 200,
        headers: { "Content-Type": "text/plain", "Cache-Control": "no-store" }
      });
    }

    const match = url.pathname.match(/^\/(w|m)\/([A-Za-z0-9_-]+)\/?$/);
    if (!match) {
      return new Response("Not found", { status: 404 });
    }

    const routeKind = match[1];
    const secret = match[2];
    if (!SECRET_PATTERN.test(secret)) {
      return new Response("Invalid capability token", { status: 400 });
    }

    const doName = await deriveSessionId(secret);
    const stub = env.MCP_RELAY.get(env.MCP_RELAY.idFromName(doName));
    const internalUrl = new URL(request.url);
    internalUrl.pathname = routeKind === "w" ? "/ws" : "/mcp";
    return stub.fetch(new Request(internalUrl.toString(), request));
  }
};

interface PendingRequest {
  resolve: (response: RelayResponseEnvelope) => void;
  reject: (reason: Error) => void;
  timer: ReturnType<typeof setTimeout>;
}

export class McpRelaySession extends DurableObject<Env> {
  private pending = new Map<string, PendingRequest>();

  async fetch(request: Request): Promise<Response> {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders(request) });
    }

    const url = new URL(request.url);
    if (url.pathname === "/ws") {
      return this.handleWebSocketUpgrade(request);
    }

    if (url.pathname === "/mcp") {
      return this.handleMcpHttpRequest(request);
    }

    return new Response("Not found", { status: 404 });
  }

  private handleWebSocketUpgrade(request: Request): Response {
    const upgrade = request.headers.get("Upgrade");
    if (!upgrade || upgrade.toLowerCase() !== "websocket") {
      return new Response("Expected WebSocket upgrade", { status: 426 });
    }

    // Close any previous stale browser socket for this capability token.
    for (const existing of this.ctx.getWebSockets()) {
      try {
        existing.close(1000, "Replaced by newer connection");
      } catch {
        // Ignore already-closed sockets.
      }
    }

    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    this.ctx.acceptWebSocket(server);
    return new Response(null, { status: 101, webSocket: client });
  }

  private async handleMcpHttpRequest(request: Request): Promise<Response> {
    if (request.method === "DELETE") {
      return new Response(null, { status: 204, headers: corsHeaders(request) });
    }

    if (request.method === "GET") {
      // Streamable HTTP allows GET probes or SSE open; return 405 when only request/response JSON is supported.
      return new Response(null, { status: 405, headers: corsHeaders(request) });
    }

    if (request.method !== "POST") {
      return jsonRpcError(request, 405, -32600, "Method not allowed");
    }

    const sockets = this.ctx.getWebSockets();
    const browserSocket = sockets[sockets.length - 1];
    if (!browserSocket) {
      return jsonRpcError(request, 503, -32001, "Point browser is offline");
    }

    const bodyText = await request.text();
    if (bodyText.length > MAX_BODY_BYTES) {
      return jsonRpcError(request, 413, -32600, "Payload too large");
    }

    const reqId = crypto.randomUUID();
    const envelope: RelayRequestEnvelope = {
      type: "mcp_request",
      reqId,
      method: request.method,
      body: bodyText
    };

    try {
      const reply = await this.forwardAndAwait(browserSocket, reqId, envelope);
      const headers = corsHeaders(request);
      if (reply.status === 202 || reply.status === 204) {
        return new Response(null, { status: reply.status, headers });
      }
      headers.set("Content-Type", reply.contentType || "application/json");
      return new Response(reply.body, { status: reply.status, headers });
    } catch (error) {
      const message = error instanceof Error ? error.message : "Relay error";
      const status = message === "Timed out waiting for Point browser" ? 504 : 503;
      return jsonRpcError(request, status, -32002, message);
    }
  }

  private forwardAndAwait(
    socket: WebSocket,
    reqId: string,
    envelope: RelayRequestEnvelope
  ): Promise<RelayResponseEnvelope> {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(reqId);
        reject(new Error("Timed out waiting for Point browser"));
      }, REQUEST_TIMEOUT_MS);

      this.pending.set(reqId, { resolve, reject, timer });

      try {
        socket.send(JSON.stringify(envelope));
      } catch {
        clearTimeout(timer);
        this.pending.delete(reqId);
        reject(new Error("Point browser connection closed"));
      }
    });
  }

  async webSocketMessage(_ws: WebSocket, message: string | ArrayBuffer): Promise<void> {
    const text = typeof message === "string" ? message : new TextDecoder().decode(message);
    if (text === "ping") {
      try {
        _ws.send("pong");
      } catch {
        // Ignore closed socket.
      }
      return;
    }

    let parsed: RelayResponseEnvelope;
    try {
      parsed = JSON.parse(text) as RelayResponseEnvelope;
    } catch {
      return;
    }

    if (parsed.type !== "mcp_response" || typeof parsed.reqId !== "string") {
      return;
    }

    const waiter = this.pending.get(parsed.reqId);
    if (!waiter) return;
    clearTimeout(waiter.timer);
    this.pending.delete(parsed.reqId);
    waiter.resolve(parsed);
  }

  async webSocketClose(ws: WebSocket): Promise<void> {
    this.rejectAllPending("Point browser disconnected");
    try {
      ws.close();
    } catch {
      // Already closed.
    }
  }

  async webSocketError(ws: WebSocket): Promise<void> {
    this.rejectAllPending("Point browser connection error");
    try {
      ws.close();
    } catch {
      // Already closed.
    }
  }

  private rejectAllPending(reason: string): void {
    for (const [reqId, waiter] of this.pending.entries()) {
      clearTimeout(waiter.timer);
      waiter.reject(new Error(reason));
      this.pending.delete(reqId);
    }
  }
}
