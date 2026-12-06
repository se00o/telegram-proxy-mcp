<div align="center">

[![English](https://img.shields.io/badge/lang-English-blue.svg)](./README.md)
[![Русский](https://img.shields.io/badge/lang-Русский-red.svg)](./README.ru.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)
[![Node >= 18](https://img.shields.io/badge/MCP_Server-Node_%3E%3D18_(0_deps)-brightgreen.svg)](#настройка-mcp-сервера)
[![Port 443 Safe](https://img.shields.io/badge/VLESS%2FXray_:443-Safe-orange.svg)](#зачем-это-нужно)

# telegram-proxy-mcp

**Установка HTTPS-прокси для Telegram Bot API и Webhooks на зарубежном VPS одной командой (порт `:8443`) — с поддержкой домена (Let's Encrypt) и без домена (по IP), режимом ИИ-агента и MCP-сервером без зависимостей.**

<img src="./assets/banner.png" alt="Архитектура telegram-proxy-mcp" width="100%" />

</div>

---

## Зачем это нужно?

Если ваш бэкенд или бот работает на сервере в регионе, где `api.telegram.org` блокируется или режется ТСПУ/DPI провайдера, вам нужен быстрый и стабильный HTTPS-прокси на зарубежном VPS:

- **Можно поставить на уже существующий VPS с VPN (VLESS / Xray / 3x-ui) за 0 ₽ сверху:** порт `443` почти всегда занят VPN-сервисом. `telegram-proxy-mcp` автоматически определяет слушателя на `:443`, **не трогает его** и поднимает Nginx на порту **`:8443`** — одном из четырёх официальных портов, которые принимает Telegram для вебхуков (`443`, `80`, `88`, `8443`).
- **Надёжнее бесплатных Cloudflare Workers:** Workers часто попадают под те же блокировки, имеют лимиты CPU и плохо переваривают загрузку/скачивание файлов до 50 МБ (`/file/bot...`). Nginx проксирует их нативно без ограничений.
- **Работает даже без домена:** можно развернуть как с доменом (автоматический ECC-сертификат Let's Encrypt через `acme.sh`), так и **вообще без домена** — установщик сам сгенерирует RSA-2048 сертификат с `CN=<IP>` и `SAN=IP:<IP>`, а `tg-proxy webhook-set` автоматически прикрепит его при регистрации вебхука!
- **Закалён на реальных продакшен-сбоях:**
  - **Никаких утечек токена в логи:** `access_log off;` + `error_log ... emerg;` на `/bot` и `/file/bot` гарантируют, что ваш `TELEGRAM_BOT_TOKEN` никогда не запишется на диск в логи Nginx.
  - **Нет зависаний и ошибок IPv6:** `resolver 1.1.1.1 8.8.8.8 ipv6=off valid=60s;` убирает ошибки `connect() to [2001:67c:...]:443 failed (101: Network is unreachable)` на серверах без внешнего IPv6.
  - **Не падает при рестарте DNS:** динамические переменные в `proxy_pass` (`$tg_api$request_uri`) защищают Nginx от падения во время автообновлений (`unattended-upgrade`), если `systemd-resolved` перезагружается позже Nginx.
  - **Самовосстановление:** добавляется systemd drop-in `/etc/systemd/system/nginx.service.d/tg-proxy-restart.conf` (`Restart=on-failure`, `RestartSec=5s`).

---

## Два варианта установки: с доменом и без домена

| Параметр | Вариант 1: **Без домена (по IP)** | Вариант 2: **С доменом (Let's Encrypt)** |
|---|---|---|
| **Нужен ли домен и DNS?** | **Нет** — используется публичный IPv4 сервера | **Да** — A-запись домена должна смотреть на VPS |
| **Нужен ли открытый порт 80?** | **Нет** — нужен только `:8443/tcp` | **Да** — для HTTP-01 проверки и автопродления Let's Encrypt |
| **TLS-сертификат** | Самоподписанный RSA-2048 (`CN=<IP>`, `SAN=IP:<IP>`, на 10 лет) | Доверенный Let's Encrypt ECC через `acme.sh` (автопродление) |
| **Настройка на сервере с ботом** | Экспорт `/etc/ssl/certs/tg-proxy.pem` (`NODE_EXTRA_CA_CERTS` / `SSL_CERT_FILE`) | Ничего дополнительно настраивать не нужно |
| **Вебхуки Telegram (`:8443`)** | Работают! (`tg-proxy webhook-set` сам загрузит сертификат в Telegram) | Работают из коробки! |
| **Когда выбирать** | Быстрый старт, личные боты, уведомления без покупки домена | Продакшен-проекты, публичные SaaS, ноль настроек доверия на клиенте |

---

## Установка одной консольной командой

Выполните на **зарубежном Linux VPS** (Ubuntu / Debian / RHEL / Rocky / Alma) от `root`:

### Интерактивный мастер (сам спросит: с доменом или без)

```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | sudo bash
```

<img src="./assets/install-ip-mode.png" alt="Установка в режиме без домена по IP" width="100%" />

### Автоматически: без домена (по IP)

```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | \
  sudo bash -s -- --mode ip --port 8443 --non-interactive
```

### Автоматически: с доменом (Let's Encrypt)

```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | \
  sudo bash -s -- \
    --mode domain \
    --domain tg-proxy.example.com \
    --port 8443 \
    --webhook-upstream https://app.example.com/api/webhooks/telegram \
    --non-interactive
```

<img src="./assets/install-domain-mode.png" alt="Установка в режиме с доменом" width="100%" />

---

## Управление и 9-ступенчатый аудит (`tg-proxy`)

После установки на сервере доступна утилита `/usr/local/bin/tg-proxy`:

```bash
sudo tg-proxy status              # Режим, адрес, срок сертификата и SAN, апстрим вебхука
sudo tg-proxy doctor              # 9 проверок здоровья и безопасности (включая поиск утечек токена)
sudo tg-proxy doctor --fix        # Автолечение nginx, политики Restart и очистка старых логов
sudo tg-proxy set-upstream URL    # Добавить или сменить адрес для входящих вебхуков
sudo tg-proxy cert-export         # Вывести публичный PEM-сертификат (для режима без домена)
sudo tg-proxy webhook-info        # Проверить getWebhookInfo через прокси (берёт TELEGRAM_BOT_TOKEN из env)
sudo tg-proxy webhook-set         # Зарегистрировать вебхук (в IP-режиме сам прикрепит сертификат!)
sudo tg-proxy uninstall           # Аккуратно удалить прокси, не затрагивая сервисы на :443
```

<img src="./assets/doctor-check.png" alt="Вывод диагностики tg-proxy doctor" width="100%" />

---

## Агентский режим (скопировал и вставил) и MCP-сервер

Можно вообще ничего не настраивать руками — просто дайте задачу вашему ИИ-агенту (**Antigravity**, **Claude Code**, **Cursor**, **Windsurf**, **OpenCode**, **Codex**).

<img src="./assets/agent-mode.png" alt="Агентский режим и работа MCP-сервера" width="100%" />

### Вариант А: Просто скопировать промпт агенту

Скопируйте текст ниже, подставьте свои SSH-хосты и отправьте агенту (больше готовых промптов — в [docs/AGENT_PROMPTS.ru.md](./docs/AGENT_PROMPTS.ru.md)):

```text
Изучи репозиторий https://github.com/se00o/telegram-proxy-mcp (файлы AGENTS.md и SKILL.md) и разверни Telegram Bot API прокси на моём зарубежном VPS `<PROXY_SSH_HOST>` в режиме без домена (`--mode ip`) на порту 8443 (или `--mode domain --domain <DOMAIN>`).

Жёсткие правила:
- НЕ трогай и НЕ перезапускай сервисы на 443 порту (там работает VLESS/Xray).
- Используй `--non-interactive --json`.
- Подключи прокси к моему приложению на `<APP_SSH_HOST>`: в режиме без домена экспортируй публичный сертификат в `/etc/ssl/certs/tg-proxy.pem`, пропиши `TELEGRAM_API_ROOT` и `NODE_EXTRA_CA_CERTS`/`SSL_CERT_FILE`, и зарегистрируй вебхук без вывода токена бота в чат.
- Прогони `tg-proxy doctor --json`, проверь `/health` и `/bot123456:TEST/getMe`.
```

### Вариант Б: Подключение как MCP-сервер

В репозитории есть **MCP-сервер на Node.js >= 18 без внешних зависимостей** ([mcp/index.mjs](./mcp/index.mjs)).

**Для Claude Code:**
```bash
claude mcp add telegram-proxy -- npx -y github:se00o/telegram-proxy-mcp
```

**Для Claude Desktop / Cursor / Antigravity (`mcp_config.json`):**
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
*(Либо склонируйте репозиторий локально и укажите путь к `/path/to/telegram-proxy-mcp/mcp/index.mjs`.)*

**Доступные MCP-инструменты:**

| Инструмент | Что делает |
|---|---|
| `tg_proxy_deploy` | Ставит или обновляет прокси по SSH (`ip` или `domain`, `:8443`, не трогает `:443`) |
| `tg_proxy_doctor` | Запускает 9-ступенчатый аудит (`--json`, опционально `fix: true`) |
| `tg_proxy_test` | Проверяет `/health`, `/bot123456:TEST/getMe` (ответ 401 от Telegram) и `/webhook` |
| `tg_proxy_export_cert` | Забирает публичный PEM-сертификат с прокси-VPS для IP-режима |
| `tg_proxy_webhook` | **Не светит токен в контекст LLM:** читает `TELEGRAM_BOT_TOKEN` из `.env` на сервере приложения или локальной переменной и вызывает `getWebhookInfo` / `setWebhook` / `deleteWebhook` |

---

## Подключение к боту (grammY, Telegraf, NestJS, aiogram, python-telegram-bot)

Подробные примеры кода для всех популярных фреймворков собраны в **[docs/INTEGRATION.ru.md](./docs/INTEGRATION.ru.md)**.

Короткая шпаргалка:
```bash
# Вариант с доменом:
export TELEGRAM_API_ROOT="https://tg-proxy.example.com:8443"

# Вариант без домена (по IP, без отключения проверки TLS):
ssh root@203.0.113.42 "tg-proxy cert-export" | sudo tee /etc/ssl/certs/tg-proxy.pem >/dev/null
export NODE_EXTRA_CA_CERTS="/etc/ssl/certs/tg-proxy.pem"   # Node.js
export SSL_CERT_FILE="/etc/ssl/certs/tg-proxy.pem"         # Python / OpenSSL
export TELEGRAM_API_ROOT="https://203.0.113.42:8443"
```

Проверка с вашего российского/основного VPS (используется фиктивный токен, реальный не нужен):
```bash
curl -sS https://tg-proxy.example.com:8443/health
# -> {"status":"ok","service":"telegram-proxy","mode":"domain"}

curl -sS https://tg-proxy.example.com:8443/bot123456:TEST/getMe
# -> {"ok":false,"error_code":401,"description":"Unauthorized"}
```

---

## Безопасность и приватность

1. **Токен бота никогда не попадает в логи:** запросы к `/bot*` и `/file/bot*` не пишутся ни в `access.log`, ни в `error.log`.
2. **Токен не утекает в контекст ИИ:** MCP-инструмент `tg_proxy_webhook` передаёт токен по SSH `stdin` напрямую в утилиту `tg-proxy` без печати в вывод.
3. **Честный TLS даже по IP:** генерируется сертификат с расширением `SAN=IP:<IP>`, которому доверяют Node.js, Python и сам Telegram при `setWebhook`.
4. **Минимальное вмешательство в файрвол:** при активном `ufw` открывается только выбранный порт прокси (`8443/tcp`) и `80/tcp` (только для Let's Encrypt), SSH и `:443` не меняются.

---

## Лицензия

[MIT](./LICENSE) © 2026 [se00o](https://github.com/se00o)
