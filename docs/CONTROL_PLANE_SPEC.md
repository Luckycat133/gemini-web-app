# Open Control Plane HTTP API Specification (v1)

This specification defines the local HTTP Control Plane exposed by `gemini-web-gateway` (`>= 0.1.9`). It is the official contract consumed by **Gemini Web Studio** (macOS) and is intentionally kept open, minimal, and JSON-only so community developers can build **Windows**, **Web**, and **TUI** clients without private hooks.

- **Default Base URL:** `http://127.0.0.1:18090`
- **Content-Type:** `application/json; charset=utf-8`
- **Timestamps:** Unix epoch seconds (`number`, float) unless noted otherwise.

---

## Authentication

When `GEMINI_GATEWAY_API_KEY` is unset (default localhost mode), control plane endpoints accept unauthenticated local requests.

When `GEMINI_GATEWAY_API_KEY` is set on the gateway (`auth_required: true` in `GET /health`), every `/v1/*` request **must** provide the key via either header:

```http
Authorization: Bearer <GEMINI_GATEWAY_API_KEY>
```

or

```http
x-api-key: <GEMINI_GATEWAY_API_KEY>
```

Unauthenticated requests receive HTTP `401 Unauthorized`.

---

## Endpoints

### 1. `GET /health`

Returns gateway liveness, authentication status, transport/approver feature flags, sticky-session counters, and live concurrency summary.

- **Auth:** Public (also reports `auth_required`).

**Example Request:**

```bash
curl -s http://127.0.0.1:18090/health | jq .
```

**Response (`200 OK`):**

```json
{
  "status": "ok",
  "service": "gemini-web-gateway",
  "version": "0.1.25",
  "client_initialized": true,
  "auth_status": "ready",
  "auth_reason": null,
  "web_task_approvals_enabled": true,
  "task_approval_watcher_running": true,
  "task_prefer_conversation_allow": true,
  "mac_app_approver_version": "0.1.9",
  "mac_app_approvals_enabled": true,
  "mac_app_ax_backend": "native",
  "chat_only": false,
  "automatic_transport_fallback": true,
  "temporary_chat": false,
  "process_session_models": ["auto", "carbon", "helium", "neon"],
  "process_session_max_prompt_bytes": 65536,
  "process_session_cooldowns": {},
  "auth_required": false,
  "prompt_cache_ttl_seconds": 900,
  "sticky_sessions": 2,
  "sticky_chats": 3,
  "sticky_hits": 14,
  "sticky_misses": 4,
  "concurrency": {
    "max": 3,
    "active": 1,
    "queued": 0,
    "max_queue": 20,
    "rejected": 0
  }
}
```

| Field | Type | Description |
| --- | --- | --- |
| `status` | `string` | Gateway status (`"ok"`, `"degraded"`). |
| `service` | `string` | Service identifier (`"gemini-web-gateway"`). |
| `version` | `string` | Running gateway semver string. |
| `client_initialized` | `boolean` | Whether the underlying web client is initialized. |
| `auth_status` | `string` | Cookie/session auth state (`"ok"`, `"expired"`, `"missing"`, etc.). |
| `auth_reason` | `string \| null` | Optional diagnostic reason when `auth_status` is not `"ok"`. |
| `web_task_approvals_enabled` | `boolean` | Web task auto-approval enabled flag. |
| `task_approval_watcher_running` | `boolean` | Whether the approval watcher loop is active. |
| `task_prefer_conversation_allow` | `boolean` | Prefer conversation-level allow when approving tasks. |
| `web_task_approvals` | `WebTaskApprovalsSnapshot` | Live Web Task auto-approval telemetry (`enabled`, `watcher_running`, `prefer_conversation_allow`, `last_scan_at`, `active_tasks`, `approved_total`, `recent_approvals`, `last_error`, `last_error_at`; added in `gemini-web-gateway >= 0.1.13`). |
| `mac_app_approver_version` | `string \| null` | Installed macOS approver helper version, if present. |
| `mac_app_approvals_enabled` | `boolean` | macOS `Gemini.app` auto-approval enabled flag. |
| `mac_app_ax_backend` | `string \| null` | Accessibility backend identifier, if active. |
| `chat_only` | `boolean` | Whether tool/task modes are disabled. |
| `automatic_transport_fallback` | `boolean` | Automatic fallback between transports on failure. |
| `temporary_chat` | `boolean` | Whether requests default to temporary chats. |
| `process_session_models` | `string[]` | Models routed via persistent process sessions. |
| `process_session_max_prompt_bytes` | `integer` | Byte ceiling for process-session prompts. |
| `process_session_cooldowns` | `Record<string, integer>` | Remaining cooldown seconds keyed by model ID. |
| `auth_required` | `boolean` | Whether `/v1/*` requires `GEMINI_GATEWAY_API_KEY`. |
| `prompt_cache_ttl_seconds` | `integer` | Sticky/prompt cache TTL in seconds. |
| `sticky_sessions` | `integer` | Active sticky session count. |
| `sticky_chats` | `integer` | Active sticky chat count. |
| `sticky_hits` | `integer` | Total sticky cache hits since start. |
| `sticky_misses` | `integer` | Total sticky cache misses since start. |
| `concurrency` | `ConcurrencySnapshot` | Live semaphore & queue snapshot (`max`, `active`, `queued`, `max_queue`, `rejected`). |

---

### 2. `GET /v1/models`

Returns the OpenAI-compatible list of available Gemini models served by the gateway.

- **Auth:** Required when `GEMINI_GATEWAY_API_KEY` is set.

**Example Request:**

```bash
curl -s http://127.0.0.1:18090/v1/models \
  -H "Authorization: Bearer $GEMINI_GATEWAY_API_KEY" | jq .
```

**Response (`200 OK`):**

```json
{
  "object": "list",
  "data": [
    {
      "id": "gemini-4-auto",
      "object": "model",
      "created": 1735689600,
      "owned_by": "gemini-web-mcp"
    },
    {
      "id": "gemini-4-helium",
      "object": "model",
      "created": 1735689600,
      "owned_by": "gemini-web-mcp"
    },
    {
      "id": "gemini-4-neon",
      "object": "model",
      "created": 1735689600,
      "owned_by": "gemini-web-mcp"
    },
    {
      "id": "gemini-4-carbon",
      "object": "model",
      "created": 1735689600,
      "owned_by": "gemini-web-mcp"
    }
  ]
}
```

---

### 3. `GET /v1/quota`

Returns the current account tier, abuse status, and per-bucket quota remaining/limit/reset metadata.

- **Auth:** Required when `GEMINI_GATEWAY_API_KEY` is set.

**Example Request:**

```bash
curl -s http://127.0.0.1:18090/v1/quota \
  -H "x-api-key: $GEMINI_GATEWAY_API_KEY" | jq .
```

**Response (`200 OK`):**

```json
{
  "ok": true,
  "data": {
    "tier": "Google AI Ultra",
    "abuse_status": "CLEAN",
    "quotas": [
      {
        "label": "Pro Thinking",
        "remaining": 82,
        "limit": 100,
        "reset_at": "2026-12-16T00:00:00Z"
      }
    ]
  },
  "error": null
}
```

| Field | Type | Description |
| --- | --- | --- |
| `ok` | `boolean` | `true` if quota fetch succeeded. |
| `data` | `object \| null` | Upstream quota snapshot containing account `tier`, `abuse_status`, and bucket counts (`quotas` / `buckets` / `models` or top-level credits depending on account tier). |
| `error` | `string \| null` | Error message when `ok` is `false`. |

---

### 4. `GET /v1/gateway/queue`

Returns real-time concurrency counters along with currently executing (`running`) and waiting (`queued`) requests.

- **Auth:** Required when `GEMINI_GATEWAY_API_KEY` is set.

**Example Request:**

```bash
curl -s http://127.0.0.1:18090/v1/gateway/queue \
  -H "Authorization: Bearer $GEMINI_GATEWAY_API_KEY" | jq .
```

**Response (`200 OK`):**

```json
{
  "concurrency": {
    "max": 3,
    "active": 1,
    "queued": 1,
    "max_queue": 20,
    "rejected": 0
  },
  "running": [
    {
      "id": "req_01JXYZ...",
      "endpoint": "/v1/chat/completions",
      "model": "gemini-4-helium",
      "thinking_level": "high",
      "state": "running",
      "enqueued_at": 1797379200.12,
      "started_at": 1797379200.15,
      "wait_ms": 30,
      "elapsed_ms": 2410
    }
  ],
  "queued": [
    {
      "id": "req_01JXZ0...",
      "endpoint": "/v1/responses",
      "model": "gemini-4-neon",
      "thinking_level": "none",
      "state": "queued",
      "enqueued_at": 1797379202.10,
      "started_at": null,
      "wait_ms": 460,
      "elapsed_ms": 460
    }
  ]
}
```

**`QueueItem` Schema:**

| Field | Type | Description |
| --- | --- | --- |
| `id` | `string` | Unique request identifier. |
| `endpoint` | `string` | Invoked API path (e.g., `/v1/chat/completions`). |
| `model` | `string` | Target model ID. |
| `thinking_level` | `string` | Requested thinking level (e.g., `"none"`, `"low"`, `"high"`). |
| `state` | `string` | `"running"` or `"queued"`. |
| `enqueued_at` | `number` | Epoch seconds when the request entered the scheduler. |
| `started_at` | `number \| null` | Epoch seconds when execution started (`null` while queued). |
| `wait_ms` | `integer` | Time spent waiting in queue (ms). |
| `elapsed_ms` | `integer` | Total elapsed time since enqueue (ms). |

---

### 5. `GET /v1/gateway/config`

Returns the live gateway runtime configuration, including mutable scheduler limits and read-only startup flags.

- **Auth:** Required when `GEMINI_GATEWAY_API_KEY` is set.

**Example Request:**

```bash
curl -s http://127.0.0.1:18090/v1/gateway/config \
  -H "Authorization: Bearer $GEMINI_GATEWAY_API_KEY" | jq .
```

**Response (`200 OK`):**

```json
{
  "max_concurrency": 3,
  "max_queue": 20,
  "queue_timeout_seconds": 120.0,
  "temporary_chat": false,
  "prompt_cache_ttl_seconds": 900,
  "process_session_models": ["auto", "carbon", "helium", "neon"],
  "process_session_max_prompt_bytes": 65536,
  "chat_only": false,
  "web_task_approvals_enabled": true,
  "task_prefer_conversation_allow": true,
  "task_approval_watcher_running": true,
  "mac_app_approvals_enabled": true
}
```

---

### 6. `PATCH /v1/gateway/config`

Hot-updates gateway queue/concurrency limits and Web Task auto-approval flags at runtime without restarting the server. Only provided fields are updated; omit a field to leave it unchanged.

- **Auth:** Required when `GEMINI_GATEWAY_API_KEY` is set.

**Mutable Fields & Validation Bounds:**

| Field | Type | Valid Bounds | Notes |
| --- | --- | --- | --- |
| `max_concurrency` | `integer` | `1..16` | Maximum simultaneous in-flight requests. |
| `max_queue` | `integer \| null` | `null` or `0..1000` | Maximum queued requests (`null` = unbounded, `0` = reject immediately when busy). |
| `queue_timeout_seconds` | `number` | `0..3600` | Seconds a request may wait in queue before timing out (`0` = no wait). |
| `web_task_approvals_enabled` | `boolean` | `true` or `false` | Dynamically starts or cancels the Web Task auto-approval watcher (`gemini-web-gateway >= 0.1.13`). |
| `task_prefer_conversation_allow` | `boolean` | `true` or `false` | Controls whether Web Task auto-approval prefers `"Allow in this conversation"` (`gemini-web-gateway >= 0.1.13`). |

Out-of-range values return HTTP `400 Bad Request` or `422 Unprocessable Entity`.

**Example Request:**

```bash
curl -s -X PATCH http://127.0.0.1:18090/v1/gateway/config \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $GEMINI_GATEWAY_API_KEY" \
  -d '{
    "max_concurrency": 4,
    "max_queue": 50,
    "queue_timeout_seconds": 180
  }' | jq .
```

To clear `max_queue` (unbounded queue), explicitly send `"max_queue": null`:

```bash
curl -s -X PATCH http://127.0.0.1:18090/v1/gateway/config \
  -H "Content-Type: application/json" \
  -H "x-api-key: $GEMINI_GATEWAY_API_KEY" \
  -d '{"max_queue": null}' | jq .
```

**Response (`200 OK`):** Returns the updated `GatewayRuntimeConfig` object (same schema as `GET /v1/gateway/config`).

---

### 7. `GET /v1/gateway/stats`

Returns cumulative usage counters, per-model breakdowns, sticky-session cache efficiency, uptime, and active model cooldowns.

- **Auth:** Required when `GEMINI_GATEWAY_API_KEY` is set.

**Example Request:**

```bash
curl -s http://127.0.0.1:18090/v1/gateway/stats \
  -H "Authorization: Bearer $GEMINI_GATEWAY_API_KEY" | jq .
```

**Response (`200 OK`):**

```json
{
  "started_at": 1797375600.0,
  "uptime_seconds": 3600,
  "version": "0.1.25",
  "totals": {
    "requests_total": 42,
    "requests_ok": 40,
    "requests_failed": 2,
    "sticky_hits": 28,
    "sticky_misses": 14,
    "tool_calls_total": 19,
    "input_tokens_est": 124500,
    "output_tokens_est": 31200,
    "cached_tokens_est": 48000,
    "total_elapsed_ms": 195400,
    "avg_latency_ms": 4652
  },
  "by_model": {
    "gemini-4-helium": {
      "requests_total": 30,
      "requests_ok": 29,
      "requests_failed": 1,
      "sticky_hits": 22,
      "sticky_misses": 8,
      "tool_calls_total": 15,
      "input_tokens_est": 98000,
      "output_tokens_est": 24000,
      "cached_tokens_est": 41000,
      "total_elapsed_ms": 162000,
      "avg_latency_ms": 5400
    }
  },
  "sticky": {
    "sessions": 2,
    "chats": 3,
    "hits": 28,
    "misses": 14,
    "ttl_seconds": 900
  },
  "concurrency": {
    "max": 3,
    "active": 0,
    "queued": 0,
    "max_queue": 20,
    "rejected": 0
  },
  "process_session_cooldowns": {}
}
```

---

### 8. `GET /v1/gateway/requests`

Returns recent completed/failed request telemetry records from the in-memory ring buffer.

- **Auth:** Required when `GEMINI_GATEWAY_API_KEY` is set.
- **Query Parameters:**
  - `limit` (`integer`, optional): Maximum number of records to return (most recent first).
  - `model` (`string`, optional): Filter by exact model ID (e.g., `gemini-4-helium`; legacy `hydrogen` aliases map to `helium`).
  - `status` (`string`, optional): Filter by status (e.g., `ok`, `error`).

**Example Request:**

```bash
curl -s "http://127.0.0.1:18090/v1/gateway/requests?limit=20&model=gemini-4-helium&status=ok" \
  -H "Authorization: Bearer $GEMINI_GATEWAY_API_KEY" | jq .
```

**Response (`200 OK`):**

```json
{
  "count": 1,
  "requests": [
    {
      "id": "req_01JXYA...",
      "timestamp": 1797379180.44,
      "endpoint": "/v1/chat/completions",
      "model": "gemini-4-helium",
      "thinking_level": "high",
      "transport": "process_session",
      "temporary": false,
      "sticky_hit": true,
      "tools_count": 6,
      "tool_calls_count": 1,
      "input_tokens_est": 3200,
      "output_tokens_est": 410,
      "cached_tokens_est": 1800,
      "wait_ms": 12,
      "elapsed_ms": 4120,
      "status": "ok",
      "error_type": null,
      "error_code": null
    }
  ]
}
```

---

## Building a Community Client (Windows / Web / TUI)

Because every control plane operation is plain HTTP + JSON, you can build a native Windows tray app, browser dashboard, or terminal UI (`ratatui` / `textual` / `ink`) against `gemini-web-gateway` directly.

### Recommended Polling Cadence

| Endpoint | Recommended Interval | Notes |
| --- | --- | --- |
| `GET /v1/gateway/queue` | **1–2 seconds** | Lightweight in-memory snapshot; ideal for live concurrency bars and active request rows. |
| `GET /v1/gateway/stats` | **5 seconds** | Aggregate counters, latency averages, and per-model breakdown. |
| `GET /v1/gateway/requests` | **5 seconds** (or on tab focus) | Pass `?limit=50` to keep payloads small. |
| `GET /v1/quota` | **30 seconds** | Avoids unnecessary upstream quota checks. |
| `GET /health` | **On connect / 10–15 seconds** | Detects gateway restarts, `auth_status` transitions, and `auth_required`. |

### Privacy Guarantees

- **No prompt or response text** is ever stored in the request ring buffer or returned by `/v1/gateway/requests` or `/v1/gateway/stats`.
- **No raw cookies or session tokens** are exposed by any control plane endpoint.
- Only operational metadata (request ID, model, transport, token estimates, timings, and error codes) is recorded.

### CORS Configuration (Web Clients)

Browser-based dashboards running on another origin (e.g., `http://localhost:5173`) require CORS headers enabled on the gateway. Set `GEMINI_API_CORS_ORIGINS` before starting `gemini-web-gateway`:

```bash
export GEMINI_API_CORS_ORIGINS="http://localhost:5173,http://127.0.0.1:5173"
```

Include `Authorization` and `x-api-key` in your client requests only when `auth_required` is `true`.
