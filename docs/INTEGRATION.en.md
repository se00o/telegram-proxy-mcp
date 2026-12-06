# Framework & SDK Integration Guide (English)

Once your proxy is running at `https://tg-proxy.example.com:8443` (or `https://203.0.113.42:8443` in No-Domain IP mode), point your bot framework's API root to it.

## 0. Trusting the Self-Signed Certificate (No-Domain IP Mode Only)

Never disable TLS verification globally (`NODE_TLS_REJECT_UNAUTHORIZED=0` is unsafe). Instead, export the single public leaf certificate from your proxy VPS to your app server:

```bash
ssh root@203.0.113.42 "tg-proxy cert-export" | sudo tee /etc/ssl/certs/tg-proxy.pem >/dev/null
```

Then export the appropriate CA environment variable for your runtime (for example, inside systemd `Environment=` or `.env`):

```ini
# Node.js (grammY, Telegraf, node-telegram-bot-api, NestJS)
NODE_EXTRA_CA_CERTS=/etc/ssl/certs/tg-proxy.pem

# Python (aiogram, python-telegram-bot, httpx, requests)
SSL_CERT_FILE=/etc/ssl/certs/tg-proxy.pem
REQUESTS_CA_BUNDLE=/etc/ssl/certs/tg-proxy.pem
```

> **Note:** In **Domain Mode (Let's Encrypt)**, skip this step completely — the certificate is already trusted by every OS, browser, and Telegram's webhook servers.

---

## 1. Node.js — grammY

```ts
import { Bot } from "grammy";

const bot = new Bot(process.env.TELEGRAM_BOT_TOKEN!, {
  client: {
    apiRoot: process.env.TELEGRAM_API_ROOT || "https://api.telegram.org",
  },
});
```

## 2. Node.js — Telegraf

```ts
import { Telegraf } from "telegraf";

const bot = new Telegraf(process.env.TELEGRAM_BOT_TOKEN!, {
  telegram: {
    apiRoot: process.env.TELEGRAM_API_ROOT || "https://api.telegram.org",
  },
});
```

## 3. Node.js — NestJS / Direct `fetch`

```ts
const apiRoot = (process.env.TELEGRAM_API_ROOT || "https://api.telegram.org").replace(/\/+$/, "");
const res = await fetch(`${apiRoot}/bot${token}/sendMessage`, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify({ chat_id: chatId, text: "Hello via proxy!" }),
});
```

## 4. Python — aiogram 3.x

```python
import os
from aiogram import Bot
from aiogram.client.session.aiohttp import AiohttpSession
from aiogram.client.telegram import TelegramAPIServer

api_root = os.getenv("TELEGRAM_API_ROOT", "https://api.telegram.org")
session = AiohttpSession(api=TelegramAPIServer.from_base(api_root))
bot = Bot(token=os.environ["TELEGRAM_BOT_TOKEN"], session=session)
```

## 5. Python — python-telegram-bot (v20+)

```python
import os
from telegram.ext import Application

api_root = os.getenv("TELEGRAM_API_ROOT", "https://api.telegram.org").rstrip("/")
app = (
    Application.builder()
    .token(os.environ["TELEGRAM_BOT_TOKEN"])
    .base_url(f"{api_root}/bot")
    .base_file_url(f"{api_root}/file/bot")
    .build()
)
```

## 6. Webhook Registration (Both Modes)

In **Domain Mode**:
```bash
TELEGRAM_BOT_TOKEN="123:ABC" tg-proxy webhook-set \
  --url "https://tg-proxy.example.com:8443/webhook" \
  --secret "my-random-webhook-secret"
```

In **No-Domain IP Mode** (`tg-proxy webhook-set` automatically attaches `-F "certificate=@/etc/nginx/ssl/tg-proxy/fullchain.pem"` so Telegram trusts your self-signed IP SAN cert):
```bash
TELEGRAM_BOT_TOKEN="123:ABC" tg-proxy webhook-set \
  --url "https://203.0.113.42:8443/webhook" \
  --secret "my-random-webhook-secret"
```
