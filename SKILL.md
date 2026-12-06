---
name: telegram-proxy-mcp
description: Deploy, diagnose, and manage a Telegram Bot API & Webhook reverse proxy on an overseas Linux VPS (port 8443, safe for existing VLESS/Xray/3x-ui on port 443) with Domain (Let's Encrypt) or No-Domain (Raw IP + Self-Signed SAN TLS) modes.
---

# telegram-proxy-mcp Skill

Use this skill when the user wants to bypass ISP/DPI blocks on `api.telegram.org` by turning an overseas Linux VPS into a lightweight Nginx reverse proxy on port `8443`, or when diagnosing/fixing an existing Telegram Bot API proxy.

## Hard Safety Rules (NEVER violate)
1. **Never touch port 443 services**: Many overseas VPS boxes already run Xray, VLESS, 3x-ui, Sing-box, or Caddy on `:443`. Always deploy on `:8443` (or another free Telegram-supported webhook port: `443, 80, 88, 8443`) unless `:443` is explicitly confirmed free.
2. **Never log or print bot tokens**: The installer configures `access_log off;` and `error_log ... emerg;` on `/bot` and `/file/bot`. Never echo raw `TELEGRAM_BOT_TOKEN` values into chat or logs.
3. **Never disable UFW globally or alter SSH rules**: Open only the chosen proxy port (`8443/tcp`) and `80/tcp` (if using Domain HTTP-01 webroot).
4. **In No-Domain IP mode, never tell clients to set `NODE_TLS_REJECT_UNAUTHORIZED=0`**: Always export `/etc/nginx/ssl/tg-proxy/fullchain.pem` to the app server and set `NODE_EXTRA_CA_CERTS` / `SSL_CERT_FILE` / `REQUESTS_CA_BUNDLE`, and let `tg-proxy webhook-set` upload the public certificate via `setWebhook`.

## Non-Interactive Deployment (Agent CLI)

### Option A: No-Domain Mode (Raw IP + Self-Signed SAN TLS)
```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | \
  sudo bash -s -- --mode ip --port 8443 --non-interactive --json
```
Optional incoming webhook forwarding:
```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | \
  sudo bash -s -- --mode ip --port 8443 \
  --webhook-upstream "https://app.example.com/api/webhooks/telegram" \
  --non-interactive --json
```

### Option B: Domain Mode (Let's Encrypt via acme.sh)
Requires an `A` DNS record pointing to the VPS and TCP port `80` reachable for HTTP-01 verification:
```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | \
  sudo bash -s -- --mode domain --domain tg-proxy.example.com --port 8443 \
  --webhook-upstream "https://app.example.com/api/webhooks/telegram" \
  --non-interactive --json
```

## Post-Deploy Verification (Required)
1. Run `sudo tg-proxy doctor --json` on the proxy VPS — confirm `"status":"ok"` and `"problems":0`.
2. From the application server, verify:
   - `curl -sS https://<ENDPOINT>:8443/health` -> `{"status":"ok","service":"telegram-proxy",...}`
   - `curl -sS https://<ENDPOINT>:8443/bot123456:TEST/getMe` -> `{"ok":false,"error_code":401,"description":"Unauthorized"}` (proves end-to-end reachability to `api.telegram.org` without using a real token).
3. In IP mode, export the self-signed certificate to the app server:
   `ssh <PROXY_HOST> "tg-proxy cert-export" > /etc/ssl/certs/tg-proxy.pem`
4. Register webhook without exposing the bot token to chat:
   Use MCP tool `tg_proxy_webhook` or pipe `TELEGRAM_BOT_TOKEN` on the server to `tg-proxy webhook-set`.
