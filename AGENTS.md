# AGENTS.md — Instructions for AI Coding Agents

This repository provides a production-hardened Nginx reverse proxy for the Telegram Bot API (`install.sh`, `scripts/tg-proxy`) plus a zero-dependency Node.js MCP server (`mcp/index.mjs`).

## Architecture Overview
- **Listening port:** `:8443` by default (official Telegram Bot API webhook port; coexists peacefully with VLESS/Xray/3x-ui on `:443`).
- **Two TLS modes:**
  - `ip` (No Domain): Generates an RSA-2048 X.509 certificate with both `CN=<IP>` and `SAN=IP:<IP>`, valid for 10 years, compatible with Telegram `setWebhook` (`certificate=@fullchain.pem`) and client trust stores (`NODE_EXTRA_CA_CERTS` / `SSL_CERT_FILE`).
  - `domain` (Domain): Issues an ECC Let's Encrypt certificate using `acme.sh` (`--webroot` by default) with `--reloadcmd "systemctl reload nginx"`.
- **Hardening built into the Nginx config:**
  - `resolver 1.1.1.1 8.8.8.8 ipv6=off valid=60s;` + dynamic variables in `proxy_pass` (`$tg_api$request_uri`) so VPS hosts without IPv6 routing never suffer `101: Network is unreachable` and Nginx never crashes at boot if `systemd-resolved` starts late.
  - `access_log off;` and `error_log /var/log/nginx/error.log emerg;` on `/bot` and `/file/bot` so bot tokens are never persisted to disk.
  - `client_max_body_size 55m;` to support 50 MB Bot API uploads.
  - `systemd` drop-in (`Restart=on-failure`, `RestartSec=5s`).

## When a User Pastes This Repo to You
1. Ask only for missing essentials if not already known (`sshHost` of overseas VPS, `domain` or "no domain / IP mode", and optionally `appSshHost` / `webhookUpstream`).
2. Never inspect or print `.env` secrets or `TELEGRAM_BOT_TOKEN`.
3. Prefer running `install.sh --non-interactive --json` over SSH (or via the MCP tool `tg_proxy_deploy`).
4. Always run `tg-proxy doctor --json` and verify `/health` + dummy `/bot123456:TEST/getMe` (`401 Unauthorized`).
