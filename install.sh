#!/usr/bin/env bash
# ==============================================================================
# telegram-proxy-mcp — One-command Telegram Bot API & Webhook Proxy Installer
# Safe for existing VPN / Xray / VLESS / 3x-ui services on port 443.
# Modes:
#   - No-Domain Mode (Raw IP + Self-Signed RSA-2048 SAN TLS on :8443)
#   - Domain Mode    (FQDN + Let's Encrypt via acme.sh on :8443)
# ==============================================================================
set -euo pipefail

REPO_RAW_BASE="${TG_PROXY_REPO_RAW:-https://raw.githubusercontent.com/se00o/telegram-proxy-mcp/main}"
CONFIG_DIR="/etc/tg-proxy"
CONFIG_FILE="$CONFIG_DIR/config.env"
SSL_DIR="/etc/nginx/ssl/tg-proxy"
WEBROOT_DIR="/var/www/tg-proxy-acme"
NGINX_CONF="/etc/nginx/conf.d/tg-proxy.conf"
SYSTEMD_DROPIN_DIR="/etc/systemd/system/nginx.service.d"
SYSTEMD_DROPIN_FILE="$SYSTEMD_DROPIN_DIR/tg-proxy-restart.conf"
CLI_TARGET="/usr/local/bin/tg-proxy"
LOCAL_SHARE_DIR="/usr/local/share/tg-proxy"
LOCAL_INSTALLER="$LOCAL_SHARE_DIR/install.sh"

MODE=""
PUBLIC_IP=""
DOMAIN=""
PORT="8443"
WEBHOOK_UPSTREAM=""
ACME_MODE="webroot"
ACME_EMAIL=""
NON_INTERACTIVE=0
JSON_OUTPUT=0
FORCE_REISSUE=0

log()  { if [ "$JSON_OUTPUT" -eq 0 ]; then echo "[tg-proxy] $*"; fi; }
ok()   { if [ "$JSON_OUTPUT" -eq 0 ]; then echo "  [ OK ] $*"; fi; }
warn() { if [ "$JSON_OUTPUT" -eq 0 ]; then echo "  [WARN] $*" >&2; fi; }
die()  {
  if [ "$JSON_OUTPUT" -eq 1 ]; then
    printf '{"status":"error","error":"%s"}\n' "$(printf '%s' "$*" | sed 's/"/\\"/g')"
  else
    echo "  [ERR ] $*" >&2
  fi
  exit 1
}

usage() {
  cat <<'EOF'
Usage: install.sh [options]

Options:
  --mode <ip|domain>          Proxy TLS mode (ip = no domain, self-signed SAN cert; domain = Let's Encrypt)
  --ip <IPV4>                 Public IPv4 for ip mode (auto-detected if omitted)
  --domain <FQDN>             Domain name (required for --mode domain)
  --port <PORT>               HTTPS listen port (default: 8443; Telegram webhooks support 443,80,88,8443)
  --webhook-upstream <URL>    Optional incoming /webhook target URL (e.g. https://app.example.com/api/webhooks/telegram)
  --acme-mode <webroot|standalone>  ACME challenge method in domain mode (default: webroot)
  --email <EMAIL>             Optional email for Let's Encrypt / acme.sh account
  --force-reissue             Force regenerating TLS certificate even if a valid one exists
  --non-interactive           Fail instead of prompting on missing required options
  --json                      Print machine-readable JSON result on stdout
  -h, --help                  Show this help
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --mode) MODE="${2:-}"; shift 2 ;;
    --ip) PUBLIC_IP="${2:-}"; shift 2 ;;
    --domain) DOMAIN="${2:-}"; shift 2 ;;
    --port) PORT="${2:-}"; shift 2 ;;
    --webhook-upstream) WEBHOOK_UPSTREAM="${2:-}"; shift 2 ;;
    --acme-mode) ACME_MODE="${2:-}"; shift 2 ;;
    --email) ACME_EMAIL="${2:-}"; shift 2 ;;
    --force-reissue) FORCE_REISSUE=1; shift ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --json) JSON_OUTPUT=1; NON_INTERACTIVE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

[ "$(id -u)" -eq 0 ] || die "Run as root (sudo bash install.sh)"
[ "$(uname -s)" = "Linux" ] || die "Linux is required"

# Detect existing port 443 service (never touch it!)
PORT443_INFO="$(ss -tlnp 2>/dev/null | grep -E '[:.]443\b' | head -n1 || true)"
if [ -n "$PORT443_INFO" ]; then
  log "[SAFE] Existing service on :443 detected and will NOT be touched: $PORT443_INFO"
fi

detect_public_ip() {
  local ip=""
  ip="$(curl -4 -fsS -m 5 https://api.ipify.org 2>/dev/null || curl -4 -fsS -m 5 https://ifconfig.me/ip 2>/dev/null || true)"
  ip="$(printf '%s' "$ip" | tr -d '[:space:]')"
  printf '%s' "$ip"
}

prompt_tty() {
  local prompt="$1" default_val="${2:-}" reply=""
  if [ -r /dev/tty ]; then
    if [ -n "$default_val" ]; then
      printf "%s [%s]: " "$prompt" "$default_val" >/dev/tty
    else
      printf "%s: " "$prompt" >/dev/tty
    fi
    IFS= read -r reply </dev/tty || true
  fi
  if [ -z "$reply" ]; then reply="$default_val"; fi
  printf '%s' "$reply"
}

if [ "$NON_INTERACTIVE" -eq 0 ]; then
  if [ -z "$MODE" ]; then
    echo "" >/dev/tty
    echo "=== telegram-proxy-mcp Installer ===" >/dev/tty
    echo "  1) No-Domain Mode (Raw IP + Self-Signed SAN TLS on :8443)" >/dev/tty
    echo "  2) Domain Mode    (FQDN + Let's Encrypt TLS on :8443)" >/dev/tty
    choice="$(prompt_tty "Choose mode (1 or 2)" "1")"
    case "$choice" in
      2|domain) MODE="domain" ;;
      *) MODE="ip" ;;
    esac
  fi
  if [ "$MODE" = "domain" ] && [ -z "$DOMAIN" ]; then
    DOMAIN="$(prompt_tty "Enter domain name (FQDN pointing to this server)" "")"
  fi
  if [ "$MODE" = "ip" ] && [ -z "$PUBLIC_IP" ]; then
    detected_ip="$(detect_public_ip)"
    PUBLIC_IP="$(prompt_tty "Enter server public IPv4" "$detected_ip")"
  fi
  PORT="$(prompt_tty "HTTPS listen port (Telegram webhooks support 443, 80, 88, 8443)" "$PORT")"
  if [ -z "$WEBHOOK_UPSTREAM" ]; then
    WEBHOOK_UPSTREAM="$(prompt_tty "Optional incoming /webhook target URL (leave empty to skip)" "")"
  fi
fi

[ -n "$MODE" ] || MODE="ip"
case "$MODE" in
  ip|domain) ;;
  *) die "Invalid --mode '$MODE'. Use 'ip' or 'domain'." ;;
esac

if ! [[ "$PORT" =~ ^[0-9]+$ ]] || [ "$PORT" -lt 1 ] || [ "$PORT" -gt 65535 ]; then
  die "Invalid --port '$PORT'"
fi
if [ "$PORT" = "443" ] && [ -n "$PORT443_INFO" ]; then
  die "Port 443 is already used by another service ($PORT443_INFO). Choose --port 8443 instead."
fi

# Check if target port is used by a non-nginx process
PORT_OWNER="$(ss -tlnp 2>/dev/null | grep -E "[:.]$PORT\b" || true)"
if [ -n "$PORT_OWNER" ] && ! printf '%s' "$PORT_OWNER" | grep -q "nginx"; then
  die "Port $PORT is already in use by another process: $PORT_OWNER"
fi

if [ "$MODE" = "domain" ]; then
  [ -n "$DOMAIN" ] || die "--domain is required in domain mode"
  SERVER_HOST="$DOMAIN"
  ENDPOINT="https://${DOMAIN}:${PORT}"
else
  if [ -z "$PUBLIC_IP" ]; then
    PUBLIC_IP="$(detect_public_ip)"
  fi
  [ -n "$PUBLIC_IP" ] || die "Could not auto-detect public IPv4; pass --ip <IPV4>"
  if ! [[ "$PUBLIC_IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
    die "Invalid IPv4 address '$PUBLIC_IP'"
  fi
  SERVER_HOST="$PUBLIC_IP"
  ENDPOINT="https://${PUBLIC_IP}:${PORT}"
fi

if [ -n "$WEBHOOK_UPSTREAM" ]; then
  if ! [[ "$WEBHOOK_UPSTREAM" =~ ^https?://[^[:space:]]+$ ]]; then
    die "Invalid --webhook-upstream '$WEBHOOK_UPSTREAM' (must start with http:// or https://)"
  fi
  if [ "$PORT" != "8443" ] && [ "$PORT" != "443" ] && [ "$PORT" != "80" ] && [ "$PORT" != "88" ]; then
    warn "Telegram Bot API setWebhook only delivers webhooks to ports 443, 80, 88, or 8443 (selected: $PORT)."
  fi
fi

HAD_NGINX=0
command -v nginx >/dev/null 2>&1 && HAD_NGINX=1

log "Installing dependencies (nginx, openssl, curl, socat)..."
if command -v apt-get >/dev/null 2>&1; then
  DEBIAN_FRONTEND=noninteractive apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq nginx openssl curl socat ca-certificates >/dev/null || true
  if [ "$HAD_NGINX" -eq 0 ] && [ -L /etc/nginx/sites-enabled/default ]; then
    # Fresh nginx install enables a default :80 site that fails if :80 is busy or shouldn't be exposed in IP mode
    rm -f /etc/nginx/sites-enabled/default
    dpkg --configure -a >/dev/null 2>&1 || true
  fi
elif command -v dnf >/dev/null 2>&1; then
  dnf install -y -q nginx openssl curl socat ca-certificates >/dev/null
elif command -v yum >/dev/null 2>&1; then
  yum install -y -q nginx openssl curl socat ca-certificates >/dev/null
else
  die "Unsupported package manager (need apt-get, dnf, or yum)"
fi
ok "Dependencies installed"

mkdir -p "$CONFIG_DIR" "$SSL_DIR" "$WEBROOT_DIR/.well-known/acme-challenge" "$SYSTEMD_DROPIN_DIR"
chmod 700 "$CONFIG_DIR"

# Ensure nginx.conf loads conf.d/*.conf
if [ -f /etc/nginx/nginx.conf ] && ! grep -q "conf.d/\*.conf" /etc/nginx/nginx.conf; then
  die "/etc/nginx/nginx.conf does not include /etc/nginx/conf.d/*.conf"
fi

# Systemd auto-restart drop-in so transient DNS or reboot hiccups never leave nginx dead
cat > "$SYSTEMD_DROPIN_FILE" <<'EOF'
[Service]
Restart=on-failure
RestartSec=5s
EOF
chmod 644 "$SYSTEMD_DROPIN_FILE"
systemctl daemon-reload
ok "Systemd Restart=on-failure drop-in configured"

ACME_SERVER_BLOCK=""
if [ "$MODE" = "domain" ]; then
  PORT80_OWNER="$(ss -tlnp 2>/dev/null | grep -E '[:.]80\b' || true)"
  if [ "$ACME_MODE" = "webroot" ]; then
    if [ -n "$PORT80_OWNER" ] && ! printf '%s' "$PORT80_OWNER" | grep -q "nginx"; then
      die "Port 80 is occupied by a non-nginx service ($PORT80_OWNER). Free port 80 or use --mode ip."
    fi
    cat > "$NGINX_CONF" <<EOF
server {
    listen 80;
    listen [::]:80;
    server_name $DOMAIN;
    server_tokens off;

    location /.well-known/acme-challenge/ {
        root $WEBROOT_DIR;
    }

    location / {
        return 404;
    }
}
EOF
    nginx -t >/dev/null
    systemctl enable nginx >/dev/null 2>&1 || true
    systemctl restart nginx
    ACME_SERVER_BLOCK=$(cat <<EOF
server {
    listen 80;
    listen [::]:80;
    server_name $DOMAIN;
    server_tokens off;

    location /.well-known/acme-challenge/ {
        root $WEBROOT_DIR;
    }

    location / {
        return 404;
    }
}

EOF
)
  fi

  if [ ! -x /root/.acme.sh/acme.sh ]; then
    log "Installing acme.sh..."
    if [ -n "$ACME_EMAIL" ]; then
      curl -fsSL https://get.acme.sh | sh -s -- --email "$ACME_EMAIL" >/dev/null 2>&1
    else
      curl -fsSL https://get.acme.sh | sh >/dev/null 2>&1
    fi
  fi

  log "Issuing Let's Encrypt TLS certificate for $DOMAIN ($ACME_MODE)..."
  /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt >/dev/null 2>&1 || true
  if [ "$ACME_MODE" = "standalone" ]; then
    if [ -n "$PORT80_OWNER" ]; then
      die "Port 80 must be free for --acme-mode standalone"
    fi
    /root/.acme.sh/acme.sh --issue -d "$DOMAIN" --standalone --ecc --force >/dev/null
  else
    /root/.acme.sh/acme.sh --issue -d "$DOMAIN" -w "$WEBROOT_DIR" --ecc --force >/dev/null
  fi
  /root/.acme.sh/acme.sh --install-cert -d "$DOMAIN" --ecc \
    --key-file "$SSL_DIR/privkey.pem" \
    --fullchain-file "$SSL_DIR/fullchain.pem" \
    --reloadcmd "systemctl reload nginx" >/dev/null
  chmod 600 "$SSL_DIR/privkey.pem"
  chmod 644 "$SSL_DIR/fullchain.pem"
  ok "Let's Encrypt certificate issued and installed"
else
  EXISTING_IP_SAN=""
  if [ -f "$SSL_DIR/fullchain.pem" ] && [ -f "$SSL_DIR/privkey.pem" ] && openssl x509 -checkend 86400 -noout -in "$SSL_DIR/fullchain.pem" >/dev/null 2>&1; then
    EXISTING_IP_SAN="$(openssl x509 -noout -ext subjectAltName -in "$SSL_DIR/fullchain.pem" 2>/dev/null || true)"
  fi

  if [ "$FORCE_REISSUE" -eq 0 ] && printf '%s' "$EXISTING_IP_SAN" | grep -q "IP Address:${PUBLIC_IP}"; then
    ok "Reusing existing valid self-signed IP SAN certificate for $PUBLIC_IP"
  else
    log "Generating self-signed RSA-2048 TLS cert with CN=$PUBLIC_IP and SAN=IP:$PUBLIC_IP..."
    OPENSSL_CNF="$(mktemp)"
    cat > "$OPENSSL_CNF" <<EOF
[req]
default_bits       = 2048
distinguished_name = req_distinguished_name
req_extensions     = v3_req
x509_extensions    = v3_req
prompt             = no

[req_distinguished_name]
CN = $PUBLIC_IP

[v3_req]
subjectAltName = @alt_names
basicConstraints = critical,CA:TRUE
keyUsage = critical,digitalSignature,keyEncipherment,keyCertSign
extendedKeyUsage = serverAuth

[alt_names]
IP.1 = $PUBLIC_IP
EOF
    openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
      -keyout "$SSL_DIR/privkey.pem" \
      -out "$SSL_DIR/fullchain.pem" \
      -config "$OPENSSL_CNF" >/dev/null 2>&1
    rm -f "$OPENSSL_CNF"
    chmod 600 "$SSL_DIR/privkey.pem"
    chmod 644 "$SSL_DIR/fullchain.pem"
    ok "Self-signed IP SAN certificate created (valid 10 years)"
  fi
fi

if [ -n "$WEBHOOK_UPSTREAM" ]; then
  WEBHOOK_SCHEME_HOST="$(printf '%s' "$WEBHOOK_UPSTREAM" | sed -E 's|^(https?://[^/]+).*|\1|')"
  WEBHOOK_HOST="$(printf '%s' "$WEBHOOK_SCHEME_HOST" | sed -E 's|^https?://([^:/]+).*|\1|')"
  WEBHOOK_PATH="$(printf '%s' "$WEBHOOK_UPSTREAM" | sed -E 's|^https?://[^/]+(/.*)?$|\1|')"
  [ -n "$WEBHOOK_PATH" ] || WEBHOOK_PATH="/"
  WEBHOOK_BLOCK=$(cat <<EOF
    # Incoming Webhook: Telegram -> Proxy (:$PORT) -> App Backend
    location /webhook {
        set \$webhook_origin "$WEBHOOK_SCHEME_HOST";
        proxy_pass \$webhook_origin${WEBHOOK_PATH}\$is_args\$args;
        proxy_set_header Host $WEBHOOK_HOST;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
        proxy_pass_request_headers on;
        proxy_ssl_server_name on;
    }
EOF
)
else
  WEBHOOK_BLOCK=$(cat <<'EOF'
    # Incoming Webhook disabled (configure later via: tg-proxy set-upstream <URL>)
    location /webhook {
        default_type application/json;
        return 404 '{"ok":false,"error":"webhook upstream not configured"}\n';
    }
EOF
)
fi

cat > "$NGINX_CONF" <<EOF
$ACME_SERVER_BLOCK
server {
    listen $PORT ssl;
    listen [::]:$PORT ssl;

    server_name $SERVER_HOST;
    server_tokens off;

    ssl_certificate $SSL_DIR/fullchain.pem;
    ssl_certificate_key $SSL_DIR/privkey.pem;

    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;

    resolver 1.1.1.1 8.8.8.8 ipv6=off valid=60s;
    resolver_timeout 5s;

    client_max_body_size 55m;
    proxy_connect_timeout 30s;
    proxy_send_timeout 120s;
    proxy_read_timeout 120s;

$WEBHOOK_BLOCK

    # Outgoing Bot API requests -> https://api.telegram.org
    # access_log off prevents leaking bot tokens into nginx logs
    location /bot {
        access_log off;
        error_log /var/log/nginx/error.log emerg;
        set \$tg_api "https://api.telegram.org";
        proxy_pass \$tg_api\$request_uri;
        proxy_ssl_server_name on;
        proxy_set_header Host api.telegram.org;
    }

    location /file/bot {
        access_log off;
        error_log /var/log/nginx/error.log emerg;
        set \$tg_api "https://api.telegram.org";
        proxy_pass \$tg_api\$request_uri;
        proxy_ssl_server_name on;
        proxy_set_header Host api.telegram.org;
    }

    location = /health {
        access_log off;
        default_type application/json;
        return 200 '{"status":"ok","service":"telegram-proxy","mode":"$MODE"}\n';
    }

    location / {
        return 404;
    }
}
EOF
chmod 644 "$NGINX_CONF"

nginx -t >/dev/null 2>&1 || die "nginx -t failed; inspect $NGINX_CONF"
systemctl enable nginx >/dev/null 2>&1 || true
systemctl restart nginx
ok "Nginx configured and started on port $PORT"

if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
  ufw allow "$PORT/tcp" >/dev/null 2>&1 || true
  if [ "$MODE" = "domain" ] && [ "$ACME_MODE" = "webroot" ]; then
    ufw allow 80/tcp >/dev/null 2>&1 || true
  fi
  ok "ufw rule added for $PORT/tcp"
fi

cat > "$CONFIG_FILE" <<EOF
MODE=$MODE
SERVER_HOST=$SERVER_HOST
PUBLIC_IP=$PUBLIC_IP
DOMAIN=$DOMAIN
PORT=$PORT
ENDPOINT=$ENDPOINT
WEBHOOK_UPSTREAM=$WEBHOOK_UPSTREAM
SSL_DIR=$SSL_DIR
NGINX_CONF=$NGINX_CONF
EOF
chmod 600 "$CONFIG_FILE"

SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -e "${BASH_SOURCE[0]:-}" ]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
fi

mkdir -p "$LOCAL_SHARE_DIR"
if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/install.sh" ]; then
  if [ "$SCRIPT_DIR/install.sh" != "$LOCAL_INSTALLER" ]; then
    cp "$SCRIPT_DIR/install.sh" "$LOCAL_INSTALLER"
  fi
else
  curl -fsSL "$REPO_RAW_BASE/install.sh" -o "$LOCAL_INSTALLER" 2>/dev/null || true
fi
[ -f "$LOCAL_INSTALLER" ] && chmod 755 "$LOCAL_INSTALLER" || true

if [ -n "${TG_PROXY_LOCAL_CLI:-}" ] && [ -f "${TG_PROXY_LOCAL_CLI}" ]; then
  cp "${TG_PROXY_LOCAL_CLI}" "$CLI_TARGET"
elif [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/scripts/tg-proxy" ]; then
  cp "$SCRIPT_DIR/scripts/tg-proxy" "$CLI_TARGET"
else
  curl -fsSL "$REPO_RAW_BASE/scripts/tg-proxy" -o "$CLI_TARGET"
fi
chmod 755 "$CLI_TARGET"
ok "Installed CLI: $CLI_TARGET"

HEALTH_OK=0
TELEGRAM_OK=0
if curl -sk -m 5 "https://127.0.0.1:${PORT}/health" | grep -q '"status":"ok"'; then
  HEALTH_OK=1
  ok "Local /health check passed"
else
  die "Local /health check failed on 127.0.0.1:${PORT}"
fi

TG_CHECK="$(curl -sk -m 15 "https://127.0.0.1:${PORT}/bot123456:TEST/getMe" || true)"
if printf '%s' "$TG_CHECK" | grep -q '"error_code":401'; then
  TELEGRAM_OK=1
  ok "Upstream api.telegram.org reachable via proxy (401 Unauthorized on dummy token)"
else
  warn "Upstream check returned unexpected output: $TG_CHECK"
fi

if [ "$JSON_OUTPUT" -eq 1 ]; then
  printf '{"status":"ok","mode":"%s","host":"%s","port":%s,"endpoint":"%s","webhook_url":"%s/webhook","webhook_upstream":"%s","cert_path":"%s/fullchain.pem","health_ok":%s,"telegram_ok":%s}\n' \
    "$MODE" "$SERVER_HOST" "$PORT" "$ENDPOINT" "$ENDPOINT" "$WEBHOOK_UPSTREAM" "$SSL_DIR" \
    "$([ "$HEALTH_OK" -eq 1 ] && echo true || echo false)" \
    "$([ "$TELEGRAM_OK" -eq 1 ] && echo true || echo false)"
else
  echo ""
  echo "=================================================================="
  echo "  telegram-proxy-mcp is LIVE!"
  echo "=================================================================="
  echo "  Mode:          $MODE"
  echo "  API Root:      $ENDPOINT"
  echo "  Health URL:    $ENDPOINT/health"
  echo "  Webhook URL:   $ENDPOINT/webhook"
  if [ -n "$WEBHOOK_UPSTREAM" ]; then
    echo "  Webhook ->     $WEBHOOK_UPSTREAM"
  fi
  echo "  CLI:           tg-proxy doctor | tg-proxy status"
  if [ "$MODE" = "ip" ]; then
    echo ""
    echo "  [No-Domain IP Mode] On your app server, trust the self-signed cert:"
    echo "    scp root@$PUBLIC_IP:$SSL_DIR/fullchain.pem /etc/ssl/certs/tg-proxy.pem"
    echo "    export NODE_EXTRA_CA_CERTS=/etc/ssl/certs/tg-proxy.pem   # Node.js"
    echo "    export SSL_CERT_FILE=/etc/ssl/certs/tg-proxy.pem         # Python / OpenSSL"
    echo "    export TELEGRAM_API_ROOT=$ENDPOINT"
  else
    echo ""
    echo "  On your app server, set:"
    echo "    export TELEGRAM_API_ROOT=$ENDPOINT"
  fi
  echo "=================================================================="
fi
