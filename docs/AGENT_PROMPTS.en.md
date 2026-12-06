# AI Agent Mode — Ready-to-Copy Prompts (English)

Just copy one of the prompts below, replace the `<PLACEHOLDERS>`, and paste it into **Antigravity**, **Claude Code**, **Cursor**, **Windsurf**, **OpenCode**, or **ChatGPT Codex**.

---

## 1. Deploy Without a Domain (Raw IP Mode)

```text
Read https://github.com/se00o/telegram-proxy-mcp (AGENTS.md and SKILL.md) and deploy the Telegram Bot API proxy on my overseas VPS `<PROXY_SSH_HOST>` in No-Domain IP mode on port 8443.

Rules:
- Do NOT touch or restart anything on port 443 (my VPN/VLESS runs there).
- Use `--non-interactive --json`.
- If I have an app server `<APP_SSH_HOST>` (optional: path `<APP_ENV_PATH>`), export the self-signed public cert to `/etc/ssl/certs/tg-proxy.pem`, set `TELEGRAM_API_ROOT` and `NODE_EXTRA_CA_CERTS` / `SSL_CERT_FILE`, and wire up the webhook without printing any bot tokens.
- Verify everything with `tg-proxy doctor --json`, `/health`, and `/bot123456:TEST/getMe`.
```

---

## 2. Deploy With a Domain (Let's Encrypt Mode)

```text
Read https://github.com/se00o/telegram-proxy-mcp (AGENTS.md and SKILL.md) and deploy the Telegram Bot API proxy on my overseas VPS `<PROXY_SSH_HOST>` using domain `<YOUR_DOMAIN>` (DNS A record already points to the VPS) on port 8443.

Optional webhook forwarding target: `<https://your-app.example.com/api/webhooks/telegram>`

Rules:
- Do NOT touch or restart anything on port 443.
- Run `tg-proxy doctor --json`, check `/health`, and verify `https://<YOUR_DOMAIN>:8443/bot123456:TEST/getMe` returns Telegram 401 Unauthorized.
- Never print bot tokens or private keys.
```

---

## 3. Diagnose & Fix an Existing Broken Proxy

```text
Connect to `<PROXY_SSH_HOST>`, inspect the existing Telegram Nginx proxy on port 8443 following https://github.com/se00o/telegram-proxy-mcp/blob/main/SKILL.md:
1. Check `nginx -t`, systemd logs, port 8443/80/443 listeners (do NOT touch port 443), SSL expiry, and IPv6/DNS errors.
2. Check `/var/log/nginx/` for leaked bot tokens and scrub them if found.
3. Explain the root cause first, apply the minimal fix with backups outside `/etc/nginx/`, and verify `/health` and `/bot123456:TEST/getMe`.
```
