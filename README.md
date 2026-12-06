# telegram-proxy-mcp

[![English](https://img.shields.io/badge/lang-English-blue.svg)](./README.md)
[![Русский](https://img.shields.io/badge/lang-Русский-red.svg)](./README.ru.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)
[![Zero-Dep MCP](https://img.shields.io/badge/MCP_Server-Node_%3E%3D18_(0_deps)-brightgreen.svg)](#5-native-mcp-server-setup)
[![VLESS Port 443 Safe](https://img.shields.io/badge/VLESS%2FXray_:443-Safe-orange.svg)](#1-why-port-8443-and-why-this-project)

**One-command hardened Nginx reverse proxy for Telegram Bot API & Webhooks on port `:8443` — supporting Domain (Let's Encrypt) and No-Domain (Raw IP) modes, AI Agent Mode, and a zero-dependency MCP Server.**

**Quick links:** [Installer `install.sh`](./install.sh) • [CLI `tg-proxy`](./scripts/tg-proxy) • [MCP Server `mcp/index.mjs`](./mcp/index.mjs) • [AI Agent Prompts](./docs/AGENT_PROMPTS.en.md) • [Bot Integration Guide](./docs/INTEGRATION.en.md) • [`AGENTS.md`](./AGENTS.md) • [`SKILL.md`](./SKILL.md)

![telegram-proxy-mcp architecture](./assets/en/banner.png)

---

## Table of Contents

1. [Why Port 8443 and Why This Project](#1-why-port-8443-and-why-this-project)
2. [Mode Comparison: No-Domain (Raw IP) vs Domain (Let's Encrypt)](#2-mode-comparison-no-domain-raw-ip-vs-domain-lets-encrypt)
3. [Quick Start: 1-Command Installation](#3-quick-start-1-command-installation)
4. [AI Agent Mode (Copy-Paste Prompts)](#4-ai-agent-mode-copy-paste-prompts)
5. [Native MCP Server Setup](#5-native-mcp-server-setup)
6. [CLI Management & 9-Point Audit (`tg-proxy`)](#6-cli-management--9-point-audit-tg-proxy)
7. [Connecting Your Bot (Node.js, Python, Webhook)](#7-connecting-your-bot-nodejs-python-webhook)
8. [Security Architecture](#8-security-architecture)
9. [Repository Structure](#9-repository-structure)

---

## 1. Why Port 8443 and Why This Project

If your backend or bot server runs in a region where `api.telegram.org` is blocked or throttled by ISP/DPI filters, you need an overseas HTTPS reverse proxy:

- **Coexists with VLESS / Xray / 3x-ui for `$0` extra:** Port `443` is almost always occupied by a VPN service. [`install.sh`](./install.sh) detects existing `:443` listeners, **leaves them untouched**, and binds Nginx to **`:8443`** — one of the four official ports allowed by the [Telegram Bot API `setWebhook` spec](https://core.telegram.org/bots/api#setwebhook) (`443`, `80`, `88`, `8443`).
- **More reliable than free Cloudflare Workers:** Workers are frequently blocked in the same regions, enforce CPU limits, and struggle with 50 MB Bot API media uploads (`/file/bot`). Nginx proxies 55 MB payloads natively.
- **Battle-hardened from real production outages:**
  - **Zero token leaks to disk:** `access_log off;` and `error_log ... emerg;` on `/bot` and `/file/bot` ensure your `TELEGRAM_BOT_TOKEN` is never written to Nginx logs.
  - **No IPv6 blackholes:** `resolver 1.1.1.1 8.8.8.8 ipv6=off valid=60s;` eliminates `connect() to [2001:67c:...]:443 failed (101: Network is unreachable)` on IPv4-only VPS boxes.
  - **No boot-time DNS crashes:** Dynamic `$tg_api$request_uri` and `$webhook_origin` variables keep Nginx alive across `unattended-upgrade` or reboots even if `systemd-resolved` starts slightly later.
  - **Self-healing systemd:** Adds `/etc/systemd/system/nginx.service.d/tg-proxy-restart.conf` (`Restart=on-failure`, `RestartSec=5s`).

---

## 2. Mode Comparison: No-Domain (Raw IP) vs Domain (Let's Encrypt)

| Feature | Mode 1: **No-Domain (Raw IP)** | Mode 2: **Domain (Let's Encrypt)** |
|---|---|---|
| **Domain / DNS required?** | **No** — uses your VPS public IPv4 directly | **Yes** — FQDN `A` record pointing to the VPS |
| **Port 80 required?** | **No** — only `:8443/tcp` needed | **Yes** — for HTTP-01 validation & renewal via [acme.sh](https://github.com/acmesh-official/acme.sh) |
| **TLS Certificate** | Self-signed RSA-2048 (`CN=<IP>`, `SAN=IP:<IP>`, 10 yrs) | Trusted Let's Encrypt ECC with auto-renewal |
| **Client Trust Setup** | Export `/etc/ssl/certs/tg-proxy.pem` (`NODE_EXTRA_CA_CERTS` / `SSL_CERT_FILE`) | Zero client-side cert setup needed |
| **Telegram Webhooks (`:8443`)** | Supported! (`tg-proxy webhook-set` auto-uploads the PEM cert) | Supported natively |
| **Best for** | Personal bots, internal alerts, fast setup without buying a domain | Public SaaS apps, multi-service setups, zero client config |

---

## 3. Quick Start: 1-Command Installation

Run as `root` on your **overseas Linux VPS** (Ubuntu / Debian / RHEL / Rocky / Alma):

### Interactive Wizard (Choose IP or Domain Mode)

```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | sudo bash
```

![No-Domain IP Mode installation](./assets/en/install-ip.png)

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

![Domain Mode installation](./assets/en/install-domain.png)

> [!TIP]
> View all [`install.sh`](./install.sh) flags (including `--acme-mode standalone`, `--email`, and `--json` for CI/automation) with `bash install.sh --help`.

---

## 4. AI Agent Mode (Copy-Paste Prompts)

Using **Antigravity**, **Claude Code**, **Cursor**, **Windsurf**, **OpenCode**, or **Codex**? Click **Copy** on one of the ready-to-use prompts below, replace the `<PLACEHOLDERS>`, and send it to your agent. More templates are in [`docs/AGENT_PROMPTS.en.md`](./docs/AGENT_PROMPTS.en.md).

### Prompt 1: Deploy Without a Domain (Raw IP Mode)

```text
Read https://github.com/se00o/telegram-proxy-mcp (AGENTS.md and SKILL.md) and deploy the Telegram Bot API proxy on my overseas VPS <PROXY_SSH_HOST> in No-Domain IP mode (--mode ip) on port 8443.

Rules:
- Do NOT touch or restart anything on port 443 (my VPN/VLESS runs there).
- Use --non-interactive --json.
- Connect it to my app on <APP_SSH_HOST>: export the self-signed public cert to /etc/ssl/certs/tg-proxy.pem, set TELEGRAM_API_ROOT and NODE_EXTRA_CA_CERTS / SSL_CERT_FILE, and wire up the webhook without printing any bot token.
- Run tg-proxy doctor --json, check /health, and verify /bot123456:TEST/getMe.
```

### Prompt 2: Deploy With a Domain (Let's Encrypt)

```text
Read https://github.com/se00o/telegram-proxy-mcp (AGENTS.md and SKILL.md) and deploy the Telegram Bot API proxy on my overseas VPS <PROXY_SSH_HOST> for domain <YOUR_DOMAIN> (DNS A record already points to the VPS) on port 8443.

Optional webhook forwarding target: <https://app.example.com/api/webhooks/telegram>

Rules:
- Do NOT touch or restart anything on port 443.
- Run tg-proxy doctor --json, check /health, and verify https://<YOUR_DOMAIN>:8443/bot123456:TEST/getMe returns HTTP 401 from api.telegram.org.
- Never print bot tokens or private keys.
```

<details>
<summary><strong>Prompt 3: Diagnose & Fix an Existing Broken Proxy</strong></summary>

```text
Connect to <PROXY_SSH_HOST> and audit the existing Telegram Nginx proxy on port 8443 following https://github.com/se00o/telegram-proxy-mcp/blob/main/SKILL.md:
1. Check nginx -t, journalctl -u nginx, listening ports 8443/80/443 (do NOT touch port 443), SSL expiry, and acme.sh / certbot renewal config.
2. Check /var/log/nginx/ for leaked bot tokens (/bot<ID>:<TOKEN>) and IPv6 Network is unreachable errors.
3. State the root cause first, back up files outside /etc/nginx/, apply the minimal fix, and verify /health and /bot123456:TEST/getMe.
```

</details>

### How the Agent Executes It

Example execution trace using the built-in MCP tools ([`mcp/index.mjs`](./mcp/index.mjs)):

![AI Agent and MCP Server execution trace](./assets/en/mcp-execution.png)

---

## 5. Native MCP Server Setup

`telegram-proxy-mcp` includes a **zero-dependency Node.js (>= 18) stdio [Model Context Protocol (MCP)](https://modelcontextprotocol.io/) server** at [`mcp/index.mjs`](./mcp/index.mjs).

### Claude Code

```bash
claude mcp add telegram-proxy -- npx -y github:se00o/telegram-proxy-mcp
```

### Antigravity / Cursor / Claude Desktop (`mcp_config.json`)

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

> [!NOTE]
> You can also clone locally and set `"args": ["/path/to/telegram-proxy-mcp/mcp/index.mjs"]`.

### Available MCP Tools

| Tool | Purpose |
|---|---|
| `tg_proxy_deploy` | Deploys/updates proxy over SSH (`ip` or `domain` mode, `:8443`, `:443`-safe, returns JSON) |
| `tg_proxy_doctor` | Runs 9-point health & security audit (`--json`, optional `fix: true`) |
| `tg_proxy_test` | Verifies `/health`, `/bot123456:TEST/getMe` (`401` proof), and `POST /webhook` |
| `tg_proxy_export_cert` | Fetches the public PEM certificate for IP-mode client trust |
| `tg_proxy_webhook` | **Token-blind** webhook ops: reads `TELEGRAM_BOT_TOKEN` from a remote `.env` or local env var via SSH `stdin` so the raw token **never enters the LLM context** |

---

## 6. CLI Management & 9-Point Audit (`tg-proxy`)

The installer installs [`/usr/local/bin/tg-proxy`](./scripts/tg-proxy) on your proxy VPS:

```bash
sudo tg-proxy status              # Show mode, endpoint, TLS expiry & SAN, upstream
sudo tg-proxy doctor              # Run 9-point health & security audit
sudo tg-proxy doctor --fix        # Auto-heal nginx, systemd Restart policy, and scrub logs
sudo tg-proxy set-upstream URL    # Set or update incoming /webhook target
sudo tg-proxy cert-export         # Print public PEM certificate (for No-Domain IP mode)
sudo tg-proxy webhook-info        # Inspect getWebhookInfo (uses TELEGRAM_BOT_TOKEN env)
sudo tg-proxy webhook-set         # Register webhook (auto-uploads cert in IP mode!)
sudo tg-proxy uninstall           # Remove proxy cleanly without touching :443 services
```

![tg-proxy doctor output](./assets/en/doctor.png)

---

## 7. Connecting Your Bot (Node.js, Python, Webhook)

Full framework examples (**grammY**, **Telegraf**, **NestJS / fetch**, **aiogram 3**, **python-telegram-bot**, and webhook registration) are available in **[`docs/INTEGRATION.en.md`](./docs/INTEGRATION.en.md)**.

### Domain Mode (`--mode domain`)

```bash
export TELEGRAM_API_ROOT="https://tg-proxy.example.com:8443"
```

### No-Domain IP Mode (`--mode ip`)

> [!IMPORTANT]
> Never disable TLS verification globally (`NODE_TLS_REJECT_UNAUTHORIZED=0` opens MITM risks). Export the proxy's public leaf certificate to your app server instead:

```bash
ssh root@203.0.113.42 "tg-proxy cert-export" | sudo tee /etc/ssl/certs/tg-proxy.pem >/dev/null

export NODE_EXTRA_CA_CERTS="/etc/ssl/certs/tg-proxy.pem"   # Node.js
export SSL_CERT_FILE="/etc/ssl/certs/tg-proxy.pem"         # Python / OpenSSL
export TELEGRAM_API_ROOT="https://203.0.113.42:8443"
```

Verify connectivity from your application server (safe dummy token — real token not needed):

```bash
curl -sS https://tg-proxy.example.com:8443/health
# -> {"status":"ok","service":"telegram-proxy","mode":"domain"}

curl -sS https://tg-proxy.example.com:8443/bot123456:TEST/getMe
# -> {"ok":false,"error_code":401,"description":"Unauthorized"}
```

---

## 8. Security Architecture

1. **Zero token persistence:** `access_log off;` and `error_log ... emerg;` on `/bot` and `/file/bot` keep bot tokens off disk.
2. **Token-blind MCP webhook management:** [`tg_proxy_webhook`](./mcp/index.mjs) pipes the token over SSH `stdin` directly into `tg-proxy` without echoing it to stdout or LLM prompts.
3. **Strict TLS in IP mode:** Generates an IP-SAN RSA-2048 certificate matching [Telegram's self-signed webhook requirements](https://core.telegram.org/bots/self-signed) (`CN=<IP>` + `subjectAltName = IP:<IP>`).
4. **Minimal firewall footprint:** Only opens `<PORT>/tcp` (and `80/tcp` for Let's Encrypt webroot) when `ufw` is active; never modifies SSH or `:443`.

---

## 9. Repository Structure

| File | Description |
|---|---|
| [`install.sh`](./install.sh) | One-command installer (interactive wizard + `--non-interactive --json`) |
| [`scripts/tg-proxy`](./scripts/tg-proxy) | Management & audit CLI: `status`, `doctor`, `cert-export`, `webhook-*`, `uninstall` |
| [`mcp/index.mjs`](./mcp/index.mjs) | Zero-dependency stdio MCP server (JSON-RPC 2.0, Node >= 18) |
| [`package.json`](./package.json) | Package manifest for `npx -y github:se00o/telegram-proxy-mcp` |
| [`AGENTS.md`](./AGENTS.md) | Architectural guidance for AI coding agents |
| [`SKILL.md`](./SKILL.md) | Reusable Agent Skill with safe deployment & verification steps |
| [`docs/AGENT_PROMPTS.en.md`](./docs/AGENT_PROMPTS.en.md) | Copy-paste AI Agent prompts (EN) • [Русский](./docs/AGENT_PROMPTS.ru.md) |
| [`docs/INTEGRATION.en.md`](./docs/INTEGRATION.en.md) | Bot framework integration snippets (EN) • [Русский](./docs/INTEGRATION.ru.md) |
| [`README.ru.md`](./README.ru.md) | Russian documentation |
| [`LICENSE`](./LICENSE) | MIT License |
