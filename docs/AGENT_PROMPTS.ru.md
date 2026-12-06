# Режим ИИ-агента — готовые промпты (Русский)

Просто скопируйте нужный промпт, замените `<ПЛЕЙСХОЛДЕРЫ>` на свои данные и отправьте в **Antigravity**, **Claude Code**, **Cursor**, **Windsurf**, **OpenCode** или **Codex**.

---

## 1. Установка без домена (по IP сервера)

```text
Изучи репозиторий https://github.com/se00o/telegram-proxy-mcp (файлы AGENTS.md и SKILL.md) и разверни Telegram Bot API прокси на моём зарубежном VPS `<PROXY_SSH_HOST>` в режиме без домена (`--mode ip`) на порту 8443.

Жёсткие правила:
- НЕ трогай и НЕ перезапускай сервисы на 443 порту (там может работать VLESS/Xray/3x-ui).
- Используй `--non-interactive --json`.
- Если у меня есть сервер с приложением `<APP_SSH_HOST>` (опционально: путь к env `<APP_ENV_PATH>`), скопируй туда публичный сертификат в `/etc/ssl/certs/tg-proxy.pem`, настрой `TELEGRAM_API_ROOT` и `NODE_EXTRA_CA_CERTS` / `SSL_CERT_FILE`, а также перерегистрируй вебхук без вывода токена бота в чат.
- В конце прогони `tg-proxy doctor --json`, проверь `/health` и `/bot123456:TEST/getMe` (должен вернуться JSON 401 Unauthorized от Telegram).
```

---

## 2. Установка с доменом (Let's Encrypt)

```text
Изучи репозиторий https://github.com/se00o/telegram-proxy-mcp (файлы AGENTS.md и SKILL.md) и разверни Telegram Bot API прокси на моём зарубежном VPS `<PROXY_SSH_HOST>` для домена `<YOUR_DOMAIN>` (A-запись уже смотрит на сервер) на порту 8443.

Опциональный URL для входящего вебхука: `<https://your-app.example.com/api/webhooks/telegram>`

Жёсткие правила:
- НЕ трогай сервисы на 443 порту.
- Прогони `tg-proxy doctor --json`, проверь `/health` и убедись, что `https://<YOUR_DOMAIN>:8443/bot123456:TEST/getMe` возвращает JSON 401 от Telegram.
- Никогда не выводи токены бота и приватные ключи в ответ.
```

---

## 3. Диагностика и починка уже работавшего прокси

```text
Подключись к `<PROXY_SSH_HOST>`, продиагностируй существующий Telegram-прокси на 8443 порту по гайду https://github.com/se00o/telegram-proxy-mcp/blob/main/SKILL.md:
1. Проверь `nginx -t`, `journalctl -u nginx`, слушающие порты 8443/80/443 (чужие сервисы на 443 не трогай), срок действия SSL и автопродление `acme.sh` / `certbot`.
2. Проверь `/var/log/nginx/` на утечку токенов бота (`/bot<ID>:<TOKEN>`) и ошибки IPv6 `Network is unreachable`.
3. Сначала коротко назови первопричину, затем сделай бэкапы вне `/etc/nginx/`, примени минимальный фикс и проверь `/health` и `/bot123456:TEST/getMe`.
```
