# Интеграция в проекты и фреймворки (Русский)

Когда прокси запущен на `https://tg-proxy.example.com:8443` (или `https://203.0.113.42:8443` в режиме без домена), достаточно переопределить базовый URL Telegram Bot API в вашем приложении.

## 0. Доверие к самоподписанному сертификату (только для режима без домена / IP)

Не отключайте проверку TLS глобально (`NODE_TLS_REJECT_UNAUTHORIZED=0` — небезопасно). Вместо этого скопируйте публичный сертификат с прокси-VPS на сервер с ботом:

```bash
ssh root@203.0.113.42 "tg-proxy cert-export" | sudo tee /etc/ssl/certs/tg-proxy.pem >/dev/null
```

И добавьте переменную окружения (в `.env` или в `Environment=` systemd-юнита):

```ini
# Node.js (grammY, Telegraf, node-telegram-bot-api, NestJS)
NODE_EXTRA_CA_CERTS=/etc/ssl/certs/tg-proxy.pem

# Python (aiogram, python-telegram-bot, httpx, requests)
SSL_CERT_FILE=/etc/ssl/certs/tg-proxy.pem
REQUESTS_CA_BUNDLE=/etc/ssl/certs/tg-proxy.pem
```

> **Примечание:** в **режиме с доменом (Let's Encrypt)** этот шаг не нужен — сертификат уже доверенный во всех ОС и на серверах Telegram.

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

## 3. Node.js — NestJS / нативный `fetch`

```ts
const apiRoot = (process.env.TELEGRAM_API_ROOT || "https://api.telegram.org").replace(/\/+$/, "");
const res = await fetch(`${apiRoot}/bot${token}/sendMessage`, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify({ chat_id: chatId, text: "Привет через прокси!" }),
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

## 6. Регистрация вебхука (для обоих режимов)

В **режиме с доменом**:
```bash
TELEGRAM_BOT_TOKEN="123:ABC" tg-proxy webhook-set \
  --url "https://tg-proxy.example.com:8443/webhook" \
  --secret "my-random-webhook-secret"
```

В **режиме без домена (IP)** команда `tg-proxy webhook-set` сама прикрепит `-F "certificate=@/etc/nginx/ssl/tg-proxy/fullchain.pem"`, чтобы Telegram принял самоподписанный сертификат с IP SAN:
```bash
TELEGRAM_BOT_TOKEN="123:ABC" tg-proxy webhook-set \
  --url "https://203.0.113.42:8443/webhook" \
  --secret "my-random-webhook-secret"
```
