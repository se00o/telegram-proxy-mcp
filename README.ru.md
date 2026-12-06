# telegram-proxy-mcp

[![English](https://img.shields.io/badge/lang-English-blue.svg)](./README.md)
[![Русский](https://img.shields.io/badge/lang-Русский-red.svg)](./README.ru.md)
[![Лицензия MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)
[![MCP без зависимостей](https://img.shields.io/badge/MCP_Server-Node_%3E%3D18_(0_deps)-brightgreen.svg)](#5-подключение-mcp-сервера)
[![Безопасно для VLESS :443](https://img.shields.io/badge/VLESS%2FXray_:443-Safe-orange.svg)](#1-почему-порт-8443-и-зачем-этот-проект)

**Закалённый HTTPS реверс-прокси для Telegram Bot API и Webhooks на порту `:8443` — установка в одну команду, работа с доменом и без домена (по IP), готовый агентский режим и MCP-сервер без зависимостей.**

**Быстрые ссылки:** [Автоустановщик `install.sh`](./install.sh) • [CLI-утилита `tg-proxy`](./scripts/tg-proxy) • [MCP-сервер `mcp/index.mjs`](./mcp/index.mjs) • [Промпты для ИИ-агентов](./docs/AGENT_PROMPTS.ru.md) • [Примеры интеграции с ботами](./docs/INTEGRATION.ru.md) • [Инструкция для агентов (`AGENTS.md`)](./AGENTS.md) • [Скилл (`SKILL.md`)](./SKILL.md)

![Архитектура telegram-proxy-mcp](./assets/ru/banner.png)

---

## Содержание

1. [Почему порт 8443 и зачем этот проект](#1-почему-порт-8443-и-зачем-этот-проект)
2. [Сравнение режимов: без домена (по IP) и с доменом](#2-сравнение-режимов-без-домена-по-ip-и-с-доменом)
3. [Быстрый старт: установка одной командой](#3-быстрый-старт-установка-одной-командой)
4. [Установка через ИИ-агента (готовые промпты для копирования)](#4-установка-через-ии-агента-готовые-промпты-для-копирования)
5. [Подключение MCP-сервера](#5-подключение-mcp-сервера)
6. [Управление и 9-ступенчатая диагностика (`tg-proxy`)](#6-управление-и-9-ступенчатая-диагностика-tg-proxy)
7. [Интеграция с ботом (Node.js, Python, Webhook)](#7-интеграция-с-ботом-nodejs-python-webhook)
8. [Архитектура безопасности](#8-архитектура-безопасности)
9. [Структура репозитория](#9-структура-репозитория)

---

## 1. Почему порт 8443 и зачем этот проект

Если ваш бэкенд или бот крутится на VPS в регионе, где `api.telegram.org` блокируется или режется ТСПУ/DPI провайдера, ему нужен быстрый зарубежный HTTPS-прокси.

- **Бесплатное соседство с VLESS / Xray / 3x-ui на одном VPS:** порт `443` почти всегда уже занят VPN-сервером. Скрипт [`install.sh`](./install.sh) проверяет слушателя на `:443`, **не трогает его** и поднимает Nginx на порту **`:8443`** — это один из четырёх официальных портов, разрешённых для входящих вебхуков в [документации Telegram Bot API (`setWebhook`)](https://core.telegram.org/bots/api#setwebhook) (`443`, `80`, `88`, `8443`).
- **Надёжнее бесплатных Cloudflare Workers:** Workers часто попадают под те же блокировки, режут тяжёлые запросы по CPU и нестабильны на загрузке/скачивании медиафайлов до 50 МБ через `/file/bot`. Nginx проксирует 55 МБ нативно без ограничений.
- **Продумано по итогам реальных инцидентов:**
  - **Ноль утечек токена на диск:** на маршрутах `/bot` и `/file/bot` принудительно выставлены `access_log off;` и `error_log ... emerg;`, чтобы токен бота никогда не оседал в логах Nginx.
  - **Защита от IPv6 blackhole:** `resolver 1.1.1.1 8.8.8.8 ipv6=off valid=60s;` устраняет ошибки `connect() to [2001:67c:...]:443 failed (101: Network is unreachable)` на серверах без IPv6-маршрута.
  - **Защита от падения при рестарте DNS:** динамические переменные `$tg_api$request_uri` и `$webhook_origin` не дают Nginx упасть при `unattended-upgrade` или перезагрузке, если `systemd-resolved` поднялся на секунду позже.
  - **Самовосстановление:** создаётся drop-in `/etc/systemd/system/nginx.service.d/tg-proxy-restart.conf` с `Restart=on-failure` и `RestartSec=5s`.

---

## 2. Сравнение режимов: без домена (по IP) и с доменом

| Параметр | Вариант 1: **Без домена (по IP)** | Вариант 2: **С доменом (Let's Encrypt)** |
|---|---|---|
| **Нужен ли домен и DNS?** | **Нет** — используется публичный IPv4 сервера | **Да** — A-запись домена должна смотреть на VPS |
| **Нужен ли открытый порт 80?** | **Нет** — достаточно открыть `:8443/tcp` | **Да** — нужен для HTTP-01 проверки и продления через [acme.sh](https://github.com/acmesh-official/acme.sh) |
| **TLS-сертификат** | Самоподписанный RSA-2048 (`CN=<IP>`, `SAN=IP:<IP>`, на 10 лет) | Доверенный ECC-сертификат Let's Encrypt с автопродлением |
| **Настройка на сервере с ботом** | Скопировать `/etc/ssl/certs/tg-proxy.pem` (`NODE_EXTRA_CA_CERTS` / `SSL_CERT_FILE`) | Ничего дополнительно настраивать не нужно |
| **Вебхуки Telegram (`:8443`)** | Поддерживаются! (`tg-proxy webhook-set` сам загрузит сертификат в Telegram) | Поддерживаются из коробки |
| **Когда выбирать** | Быстрый запуск, личные боты и алерты без покупки домена | Публичные проекты и SaaS, ноль настроек доверия на клиенте |

---

## 3. Быстрый старт: установка одной командой

Выполните на **зарубежном Linux VPS** (Ubuntu / Debian / RHEL / Rocky / Alma) с правами `root`:

### Интерактивный мастер (выбор режима по IP или с доменом)

```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | sudo bash
```

![Установка без домена по IP сервера](./assets/ru/install-ip.png)

### Неинтерактивный запуск: без домена (`--mode ip`)

```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | \
  sudo bash -s -- --mode ip --port 8443 --non-interactive
```

### Неинтерактивный запуск: с доменом (`--mode domain`)

```bash
curl -fsSL https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main/install.sh | \
  sudo bash -s -- \
    --mode domain \
    --domain tg-proxy.example.com \
    --port 8443 \
    --webhook-upstream https://app.example.com/api/webhooks/telegram \
    --non-interactive
```

![Установка с доменом и Let's Encrypt](./assets/ru/install-domain.png)

> [!TIP]
> Все доступные флаги скрипта [`install.sh`](./install.sh) (включая `--acme-mode standalone`, `--email` и `--json` для автоматизации) можно посмотреть командой `bash install.sh --help`.

---

## 4. Установка через ИИ-агента (готовые промпты для копирования)

Если вы пользуетесь **Antigravity**, **Claude Code**, **Cursor**, **Windsurf**, **OpenCode** или **Codex**, просто нажмите кнопку **Copy** у нужного блока ниже, подставьте свои `<SSH_HOST>` и отправьте задачу агенту. Дополнительные сценарии есть в [`docs/AGENT_PROMPTS.ru.md`](./docs/AGENT_PROMPTS.ru.md).

### Промпт 1: Установка без домена (только по IP)

```text
Изучи репозиторий https://github.com/se00o/telegram-proxy-mcp (файлы AGENTS.md и SKILL.md) и разверни Telegram Bot API прокси на моём зарубежном VPS <PROXY_SSH_HOST> в режиме без домена (--mode ip) на порту 8443.

Жёсткие правила:
- НЕ трогай и НЕ перезапускай сервисы на 443 порту (там может работать VLESS/Xray/3x-ui).
- Используй --non-interactive --json.
- Подключи прокси к моему приложению на <APP_SSH_HOST>: скопируй публичный сертификат в /etc/ssl/certs/tg-proxy.pem, настрой TELEGRAM_API_ROOT и NODE_EXTRA_CA_CERTS / SSL_CERT_FILE и перерегистрируй вебхук без вывода токена бота в чат.
- В конце прогони tg-proxy doctor --json, проверь /health и /bot123456:TEST/getMe.
```

### Промпт 2: Установка с доменом (Let's Encrypt)

```text
Изучи репозиторий https://github.com/se00o/telegram-proxy-mcp (файлы AGENTS.md и SKILL.md) и разверни Telegram Bot API прокси на моём зарубежном VPS <PROXY_SSH_HOST> для домена <YOUR_DOMAIN> (A-запись уже указывает на сервер) на порту 8443.

Опциональный URL для входящего вебхука: <https://app.example.com/api/webhooks/telegram>

Жёсткие правила:
- НЕ трогай сервисы на 443 порту.
- Прогони tg-proxy doctor --json, проверь /health и убедись, что https://<YOUR_DOMAIN>:8443/bot123456:TEST/getMe возвращает JSON 401 от api.telegram.org.
- Никогда не выводи токены бота и приватные ключи в ответ.
```

<details>
<summary><strong>Промпт 3: Диагностика и починка уже существующего прокси</strong></summary>

```text
Подключись к <PROXY_SSH_HOST>, продиагностируй существующий Telegram-прокси на 8443 порту по инструкции https://github.com/se00o/telegram-proxy-mcp/blob/main/SKILL.md:
1. Проверь nginx -t, journalctl -u nginx, слушающие порты 8443/80/443 (чужие сервисы на 443 не трогай), срок действия SSL и автопродление acme.sh / certbot.
2. Проверь /var/log/nginx/ на утечку токенов бота (/bot<ID>:<TOKEN>) и ошибки IPv6 Network is unreachable.
3. Сначала коротко назови первопричину, затем сделай бэкапы вне /etc/nginx/, примени минимальный фикс и проверь /health и /bot123456:TEST/getMe.
```

</details>

### Как агент выполняет эту задачу на практике

Ниже — пример трассировки работы агента через встроенные MCP-инструменты ([`mcp/index.mjs`](./mcp/index.mjs)):

![Пример автоматического выполнения агентом через MCP](./assets/ru/mcp-execution.png)

---

## 5. Подключение MCP-сервера

В комплекте идёт stdio-сервер [Model Context Protocol (MCP)](https://modelcontextprotocol.io/) на чистом **Node.js >= 18 без внешних зависимостей** — исходный код в [`mcp/index.mjs`](./mcp/index.mjs).

### Установка в Claude Code

```bash
claude mcp add telegram-proxy -- npx -y github:se00o/telegram-proxy-mcp
```

### Конфиг для Antigravity / Cursor / Claude Desktop (`mcp_config.json`)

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
> Можно также склонировать репозиторий локально и указать путь `"args": ["/path/to/telegram-proxy-mcp/mcp/index.mjs"]`.

### Инструменты MCP-сервера

| Инструмент | Назначение |
|---|---|
| `tg_proxy_deploy` | Устанавливает или обновляет прокси по SSH (`ip` или `domain`, порт `8443`, не трогает `:443`) |
| `tg_proxy_doctor` | Запускает 9-ступенчатый аудит в JSON (`--json`, опционально `fix: true`) |
| `tg_proxy_test` | Проверяет `/health`, `/bot123456:TEST/getMe` (ответ `401` от Telegram) и `POST /webhook` |
| `tg_proxy_export_cert` | Скачивает публичный PEM-сертификат для доверия на клиенте в режиме без домена |
| `tg_proxy_webhook` | **Изоляция секрета:** читает `TELEGRAM_BOT_TOKEN` из `.env` на сервере приложения и передаёт его через SSH `stdin`, не засвечивая токен в контекст LLM |

---

## 6. Управление и 9-ступенчатая диагностика (`tg-proxy`)

После установки в системе появляется CLI-утилита [`/usr/local/bin/tg-proxy`](./scripts/tg-proxy):

```bash
sudo tg-proxy status              # Режим, адрес, срок SSL и SAN, апстрим вебхука
sudo tg-proxy doctor              # 9 проверок здоровья, сертификата и отсутствия токенов в логах
sudo tg-proxy doctor --fix        # Автолечение nginx, политики Restart и очистка старых логов
sudo tg-proxy set-upstream URL    # Задать или сменить адрес для входящих вебхуков
sudo tg-proxy cert-export         # Вывести публичный PEM-сертификат (для режима без домена)
sudo tg-proxy webhook-info        # Проверить getWebhookInfo (токен берётся из TELEGRAM_BOT_TOKEN)
sudo tg-proxy webhook-set         # Зарегистрировать вебхук (в IP-режиме сам прикрепит сертификат)
sudo tg-proxy uninstall           # Аккуратно удалить прокси, не затрагивая сервисы на :443
```

![Результат диагностики tg-proxy doctor](./assets/ru/doctor.png)

---

## 7. Интеграция с ботом (Node.js, Python, Webhook)

Полные примеры для **grammY**, **Telegraf**, **NestJS / fetch**, **aiogram 3**, **python-telegram-bot** и регистрации вебхуков вынесены в отдельный гайд: **[`docs/INTEGRATION.ru.md`](./docs/INTEGRATION.ru.md)**.

### С доменом (`--mode domain`)

Достаточно указать базовый URL прокси:

```bash
export TELEGRAM_API_ROOT="https://tg-proxy.example.com:8443"
```

### Без домена (`--mode ip`)

> [!IMPORTANT]
> Не отключайте проверку TLS глобально (`NODE_TLS_REJECT_UNAUTHORIZED=0` делает приложение уязвимым к MITM). Экспортируйте конкретный публичный сертификат вашего прокси в хранилище доверия приложения:

```bash
ssh root@203.0.113.42 "tg-proxy cert-export" | sudo tee /etc/ssl/certs/tg-proxy.pem >/dev/null

export NODE_EXTRA_CA_CERTS="/etc/ssl/certs/tg-proxy.pem"   # Node.js
export SSL_CERT_FILE="/etc/ssl/certs/tg-proxy.pem"         # Python / OpenSSL
export TELEGRAM_API_ROOT="https://203.0.113.42:8443"
```

Проверка связи с российского/основного VPS (используется заведомо фиктивный токен):

```bash
curl -sS https://tg-proxy.example.com:8443/health
# -> {"status":"ok","service":"telegram-proxy","mode":"domain"}

curl -sS https://tg-proxy.example.com:8443/bot123456:TEST/getMe
# -> {"ok":false,"error_code":401,"description":"Unauthorized"}
```

---

## 8. Архитектура безопасности

1. **Никаких токенов на диске:** директивы `access_log off;` и `error_log ... emerg;` на `/bot` и `/file/bot` полностью исключают запись `TELEGRAM_BOT_TOKEN` в логи.
2. **Невидимость токенов для LLM:** [`tg_proxy_webhook`](./mcp/index.mjs) передаёт токен по SSH `stdin` напрямую в `tg-proxy` и никогда не печатает его в `stdout`.
3. **Честный TLS по IP (SAN + `setWebhook`):** самоподписанный сертификат содержит и `CN=<IP>`, и расширение `subjectAltName = IP:<IP>` согласно [требованиям Telegram для self-signed вебхуков](https://core.telegram.org/bots/self-signed).
4. **Минимальные правила файрвола:** при активном `ufw` открывается только порт прокси (`8443/tcp`) и `80/tcp` (только для Let's Encrypt webroot); правила SSH и `:443` не изменяются.

---

## 9. Структура репозитория

| Файл | Описание |
|---|---|
| [`install.sh`](./install.sh) | Автоустановщик одной командой (интерактивный мастер + `--non-interactive --json`) |
| [`scripts/tg-proxy`](./scripts/tg-proxy) | CLI-утилита управления: `status`, `doctor`, `cert-export`, `webhook-*`, `uninstall` |
| [`mcp/index.mjs`](./mcp/index.mjs) | MCP-сервер (stdio JSON-RPC 2.0, Node >= 18, без зависимостей) |
| [`package.json`](./package.json) | Манифест пакета для запуска через `npx -y github:se00o/telegram-proxy-mcp` |
| [`AGENTS.md`](./AGENTS.md) | Архитектурные инструкции для ИИ-агентов |
| [`SKILL.md`](./SKILL.md) | Навык (Skill) с правилами безопасного деплоя и проверки |
| [`docs/AGENT_PROMPTS.ru.md`](./docs/AGENT_PROMPTS.ru.md) | Готовые промпты для ИИ-агентов (RU) • [English](./docs/AGENT_PROMPTS.en.md) |
| [`docs/INTEGRATION.ru.md`](./docs/INTEGRATION.ru.md) | Примеры интеграции в фреймворки (RU) • [English](./docs/INTEGRATION.en.md) |
| [`README.md`](./README.md) | Документация на английском языке |
| [`LICENSE`](./LICENSE) | Лицензия MIT |
