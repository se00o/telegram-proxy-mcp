<div align="center">

[![English](https://img.shields.io/badge/lang-English-blue.svg)](./README.md)
[![Русский](https://img.shields.io/badge/lang-Русский-red.svg)](./README.ru.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)
[![Node >= 18](https://img.shields.io/badge/MCP_Server-Node_%3E%3D18_(0_deps)-brightgreen.svg)](#mcp-server-setup)
[![Port 443 Safe](https://img.shields.io/badge/VLESS%2FXray_:443-Safe-orange.svg)](#why-this-project)

# telegram-proxy-mcp

**One-command hardened Nginx reverse proxy for Telegram Bot API & Webhooks on port `:8443` — with Domain (Let's Encrypt) and No-Domain (Raw IP) modes, AI Agent Mode, and a zero-dependency MCP Server.**

<img src="./assets/banner.png" alt="telegram-proxy-mcp architecture" width="100%" />

</div>

---

## Why This Project?

If your backend or bot server is hosted in a region where `api.telegram.org` is blocked or throttled by ISP/DPI filters, you need a clean HTTPS reverse proxy abroad:

- **Reuse your existing VPN/VLESS VPS for `$0` extra:** Port `443` is almost always occupied by Xray / VLESS / 3x-ui / Sing-box. `telegram-proxy-mcp` automatically detects `:443` listeners, **never touches them**, and binds to **`:8443`** — one of the four official ports supported by Telegram webhooks (`443`, `80`, `88`, `8443`).
- **Better than free Cloudflare Workers:** Cloudflare Workers are frequently blocked in the same regions, impose subrequest/CPU limits, and struggle with 50 MB file uploads (`/file/bot...`). This proxy handles 55 MB payloads natively via Nginx.
- **No Domain? No Problem:** Works both with a domain (automated Let's Encrypt ECC certificates via `acme.sh`) **and without a domain** (auto-generates an RSA-2048 X.509 certificate with `CN=<IP>` and `SAN=IP:<IP>`, plus automatic `certificate=@...` multipart upload in `tg-proxy webhook-set`).
- **Production-hardened from real outages:**
  - **Zero bot token leaks:** `access_log off;` + `error_log ... emerg;` on `/bot` and `/file/bot` so your `TELEGRAM_BOT_TOKEN` is never written to Nginx logs.
  - **No IPv6 blackholes:** `resolver 1.1.1.1 8.8.8.8 ipv6=off valid=60s;` eliminates `connect() to [2001:67c:...]:443 failed (101: Network is unreachable)` on IPv4-only VPS hosts.
  - **No boot-time DNS crashes:** Dynamic `$tg_api` / `$webhook_origin` variables prevent Nginx from failing on boot/unattended-upgrades if `systemd-resolved` restarts slightly later.
  - **Self-healing systemd:** Installs `/etc/systemd/system/nginx.service.d/tg-proxy-restart.conf` (`Restart=on-failure`, `RestartSec=5s`).

---

## Two Installation Modes: Domain vs No-Domain

| Feature | Mode 1: **No-Domain (Raw IP)** | Mode 2: **Domain (Let's Encrypt)** |
|---|---|---|
| **Domain / DNS required?** | **No** — uses your VPS IPv4 directly | **Yes** — FQDN `A` record pointing to VPS |
| **Port 80 required?** | **No** — only `:8443/tcp` needed | **Yes** — for HTTP-01 ACME validation/renewal |
| **TLS Certificate** | Self-signed RSA-2048 (`CN=<IP>`, `SAN=IP:<IP>`, 10 yrs) | Trusted Let's Encrypt ECC via `acme.sh` (auto-renews) |
| **Client Trust Setup** | Export `/etc/ssl/certs/tg-proxy.pem` (`NODE_EXTRA_CA_CERTS` / `SSL_CERT_FILE`) | Zero client cert config needed |
| **Telegram Webhooks (`:8443`)** | Supported! (`tg-proxy webhook-set` auto-uploads PEM cert) | Supported natively! |
| **Best for** | Personal bots, internal alerts, fast setup without buying a domain | Public SaaS apps, multi-service setups, zero client-side cert config |

---

## 1-Command Installation

Run on your **overseas Linux VPS** (Ubuntu / Debian / RHEL / Rocky / Alma) as `root`:

### Interactive Wizard (Domain or No-Domain)

```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | sudo bash
```

<img src="./assets/install-ip-mode.png" alt="No-Domain IP Mode installation" width="100%" />

### Non-Interactive: No-Domain (Raw IP Mode)

```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | \
  sudo bash -s -- --mode ip --port 8443 --non-interactive
```

### Non-Interactive: Domain Mode (Let's Encrypt)

```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | \
  sudo bash -s -- \
    --mode domain \
    --domain tg-proxy.example.com \
    --port 8443 \
    --webhook-upstream https://app.example.com/api/webhooks/telegram \
    --non-interactive
```

<img src="./assets/install-domain-mode.png" alt="Domain Mode installation" width="100%" />

---

## CLI Management & 9-Point Security Audit (`tg-proxy`)

The installer places `/usr/local/bin/tg-proxy` on your proxy VPS:

```bash
sudo tg-proxy status              # Show mode, endpoint, TLS expiry & SAN, upstream
sudo tg-proxy doctor              # Run 9-point health & security audit
sudo tg-proxy doctor --fix        # Auto-heal nginx, systemd Restart policy, and scrub leaked logs
sudo tg-proxy set-upstream URL    # Add or change incoming /webhook target
sudo tg-proxy cert-export         # Print public PEM certificate (for No-Domain IP mode)
sudo tg-proxy webhook-info        # Inspect webhook via proxy (reads TELEGRAM_BOT_TOKEN env)
sudo tg-proxy webhook-set         # Register webhook (auto-uploads cert in IP mode!)
sudo tg-proxy uninstall           # Cleanly remove proxy without touching :443 services
```

<img src="./assets/doctor-check.png" alt="tg-proxy doctor output" width="100%" />

---

## AI Agent Mode (Copy-Paste) & MCP Server

You don't even need to SSH in manually — let your AI coding agent (**Antigravity**, **Claude Code**, **Cursor**, **Windsurf**, **OpenCode**, **Codex**) deploy, verify, and wire up your bot automatically.

<img src="./assets/agent-mode.png" alt="AI Agent Mode and MCP execution" width="100%" />

### Option A: Copy-Paste Prompt (Zero Setup)

Copy and paste this into any AI agent that has SSH access to your servers (more templates in [docs/AGENT_PROMPTS.en.md](./docs/AGENT_PROMPTS.en.md)):

```text
Read https://github.com/se00o/telegram-proxy-mcp (AGENTS.md and SKILL.md) and deploy the Telegram Bot API proxy on my overseas VPS `<PROXY_SSH_HOST>` in No-Domain IP mode (or `--mode domain --domain <DOMAIN>`) on port 8443.

Rules:
- Do NOT touch or restart anything on port 443 (my VPN/VLESS runs there).
- Use `--non-interactive --json`.
- Connect it to my app on `<APP_SSH_HOST>` (export cert to `/etc/ssl/certs/tg-proxy.pem` if IP mode, set `TELEGRAM_API_ROOT` and `NODE_EXTRA_CA_CERTS`/`SSL_CERT_FILE`, and register the webhook without printing any bot token).
- Verify with `tg-proxy doctor --json`, `/health`, and `/bot123456:TEST/getMe`.
```

### Option B: Native MCP Server Setup

`telegram-proxy-mcp` ships a **zero-dependency Node.js (>=18) stdio MCP server** ([mcp/index.mjs](./mcp/index.mjs)).

**Claude Code:**
```bash
claude mcp add telegram-proxy -- npx -y github:se00o/telegram-proxy-mcp
```

**Claude Desktop / Cursor / Antigravity (`mcp_config.json`):**
```json
{
  "mcpServers": {
    "telegram-proxy": {
      "command": "npx",
      "args": ["-y", "github:se00o/telegram-proxy-mcp"]
    }
  }
}
```
*(Or clone locally and point `"args": ["/path/to/telegram-proxy-mcp/mcp/index.mjs"]`.)*

**Available MCP Tools:**

| Tool | Purpose |
|---|---|
| `tg_proxy_deploy` | Deploys/updates proxy over SSH (`ip` or `domain` mode, `:8443`, `:443`-safe, returns JSON) |
| `tg_proxy_doctor` | Runs 9-point audit (`--json`, optional `fix: true`) |
| `tg_proxy_test` | Verifies `/health`, `/bot123456:TEST/getMe` (`401` proof), and optional `/webhook` |
| `tg_proxy_export_cert` | Fetches public PEM certificate for IP-mode client trust |
| `tg_proxy_webhook` | **Token-blind** `getWebhookInfo` / `setWebhook` / `deleteWebhook` — reads `TELEGRAM_BOT_TOKEN` from a remote `.env` or local env var name so the raw bot token **never enters the LLM context** |

---

## Connecting Your Bot (grammY, Telegraf, NestJS, aiogram, python-telegram-bot)

See full code examples in **[docs/INTEGRATION.en.md](./docs/INTEGRATION.en.md)**.

Quick summary:
```bash
# Domain mode:
export TELEGRAM_API_ROOT="https://tg-proxy.example.com:8443"

# No-Domain IP mode (recommended secure setup — do NOT disable TLS globally):
ssh root@203.0.113.42 "tg-proxy cert-export" | sudo tee /etc/ssl/certs/tg-proxy.pem >/dev/null
export NODE_EXTRA_CA_CERTS="/etc/ssl/certs/tg-proxy.pem"   # Node.js
export SSL_CERT_FILE="/etc/ssl/certs/tg-proxy.pem"         # Python / OpenSSL
export TELEGRAM_API_ROOT="https://203.0.113.42:8443"
```

Verify from your application server (safe dummy token — real token not needed):
```bash
curl -sS https://tg-proxy.example.com:8443/health
# -> {"status":"ok","service":"telegram-proxy","mode":"domain"}

curl -sS https://tg-proxy.example.com:8443/bot123456:TEST/getMe
# -> {"ok":false,"error_code":401,"description":"Unauthorized"}
```

---

## Security & Privacy Guarantees

1. **Zero token persistence:** Requests to `/bot*` and `/file/bot*` never touch `/var/log/nginx/access.log` or `error.log`.
2. **Token-blind MCP webhook ops:** `tg_proxy_webhook` pipes the token directly via SSH `stdin` into `tg-proxy` without echoing it to stdout or LLM prompts.
3. **Strict TLS in IP mode:** Uses an IP-SAN RSA-2048 cert accepted by both Node/Python (`NODE_EXTRA_CA_CERTS` / `SSL_CERT_FILE`) and Telegram's `setWebhook` validator.
4. **Firewall minimalism:** Only opens `<PORT>/tcp` (and `80/tcp` for Let's Encrypt webroot) if `ufw` is active; never modifies SSH or `:443`.

---

## License

[MIT](./LICENSE) © 2026 [se00o](https://github.com/se00o)
