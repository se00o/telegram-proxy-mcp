#!/usr/bin/env node
/**
 * telegram-proxy-mcp — Zero-dependency MCP (Model Context Protocol) stdio server
 * Enables AI Agents (Claude Desktop, Cursor, Antigravity, Claude Code) to deploy,
 * audit, test, export certs, and manage Telegram webhooks over SSH safely.
 *
 * Security design:
 * - Bot tokens are NEVER requested as raw tool inputs when using tokenEnvVar / remoteEnvFile.
 * - SSH runs with BatchMode=yes so agents never hang on interactive password prompts.
 */
import readline from 'node:readline';
import { execFile } from 'node:child_process';
import https from 'node:https';
import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');

const SERVER_INFO = {
  name: 'telegram-proxy-mcp',
  version: '1.0.0',
};

const TOOLS = [
  {
    name: 'tg_proxy_deploy',
    description:
      'Deploy or update the Telegram Bot API & Webhook HTTPS proxy on a remote Linux server over SSH (Non-Domain IP mode or Domain Let\'s Encrypt mode). Leaves port 443 services (VLESS/Xray/3x-ui) untouched.',
    inputSchema: {
      type: 'object',
      properties: {
        sshHost: {
          type: 'string',
          description: 'SSH host alias or root@ip configured with key-based auth (BatchMode=yes)',
        },
        mode: {
          type: 'string',
          enum: ['ip', 'domain'],
          description: 'TLS mode: "ip" (no domain, self-signed SAN cert) or "domain" (Let\'s Encrypt)',
        },
        ip: {
          type: 'string',
          description: 'Optional public IPv4 in "ip" mode (auto-detected on server if omitted)',
        },
        domain: {
          type: 'string',
          description: 'FQDN domain name (required when mode is "domain")',
        },
        port: {
          type: 'integer',
          default: 8443,
          description: 'HTTPS listen port (default 8443; Telegram webhooks support 443, 80, 88, 8443)',
        },
        webhookUpstream: {
          type: 'string',
          description: 'Optional backend HTTPS URL to forward incoming /webhook POST requests to',
        },
        acmeMode: {
          type: 'string',
          enum: ['webroot', 'standalone'],
          default: 'webroot',
        },
      },
      required: ['sshHost', 'mode'],
    },
  },
  {
    name: 'tg_proxy_doctor',
    description:
      'Run the 9-point health and security audit on an installed telegram-proxy-mcp server over SSH (checks nginx, :8443 listener, :443 coexistence, TLS cert, systemd Restart policy, zero token leaks in logs, /health, and api.telegram.org reachability).',
    inputSchema: {
      type: 'object',
      properties: {
        sshHost: {
          type: 'string',
          description: 'SSH host alias or user@ip of the proxy VPS',
        },
        fix: {
          type: 'boolean',
          default: false,
          description: 'Attempt safe automated repairs (restart nginx, add systemd drop-in, scrub leaked token log lines)',
        },
      },
      required: ['sshHost'],
    },
  },
  {
    name: 'tg_proxy_test',
    description:
      'Verify a Telegram proxy endpoint directly: checks /health, dummy /bot123456:TEST/getMe (expects HTTP 401 from api.telegram.org), and optionally POST /webhook.',
    inputSchema: {
      type: 'object',
      properties: {
        endpoint: {
          type: 'string',
          description: 'Proxy base URL, e.g. https://tg-proxy.example.com:8443 or https://203.0.113.42:8443',
        },
        insecureSelfSigned: {
          type: 'boolean',
          default: false,
          description: 'Set true when testing a No-Domain self-signed IP endpoint without local CA trust',
        },
        testWebhook: {
          type: 'boolean',
          default: false,
          description: 'Also send an empty POST /webhook to confirm upstream reachability',
        },
      },
      required: ['endpoint'],
    },
  },
  {
    name: 'tg_proxy_export_cert',
    description:
      'Fetch the public PEM certificate (/etc/nginx/ssl/tg-proxy/fullchain.pem) from the proxy server over SSH so the application server can trust No-Domain IP mode via NODE_EXTRA_CA_CERTS or SSL_CERT_FILE.',
    inputSchema: {
      type: 'object',
      properties: {
        sshHost: {
          type: 'string',
          description: 'SSH host alias or user@ip of the proxy VPS',
        },
      },
      required: ['sshHost'],
    },
  },
  {
    name: 'tg_proxy_webhook',
    description:
      'Inspect, register, or delete a Telegram Bot webhook via the proxy WITHOUT exposing the raw bot token in the LLM context. Reads the token from a local env var name or remote .env file on appSshHost.',
    inputSchema: {
      type: 'object',
      properties: {
        action: {
          type: 'string',
          enum: ['info', 'set', 'delete'],
        },
        proxySshHost: {
          type: 'string',
          description: 'SSH host of the proxy VPS (runs tg-proxy webhook-* which auto-attaches self-signed cert in IP mode)',
        },
        appSshHost: {
          type: 'string',
          description: 'Optional SSH host of the application server where remoteEnvFile lives',
        },
        remoteEnvFile: {
          type: 'string',
          default: '/root/app/.env',
          description: 'Path to .env file on appSshHost containing TELEGRAM_BOT_TOKEN (used when appSshHost is provided)',
        },
        tokenEnvVar: {
          type: 'string',
          default: 'TELEGRAM_BOT_TOKEN',
          description: 'Local environment variable name containing the bot token (used if appSshHost is omitted)',
        },
        webhookUrl: {
          type: 'string',
          description: 'Custom webhook URL for action=set (defaults to proxy endpoint /webhook)',
        },
        secretToken: {
          type: 'string',
          description: 'Optional X-Telegram-Bot-Api-Secret-Token header value for action=set',
        },
        dropPendingUpdates: {
          type: 'boolean',
          default: false,
        },
      },
      required: ['action', 'proxySshHost'],
    },
  },
];

function validateSshHost(host) {
  if (!host || !/^[a-zA-Z0-9._@-]+$/.test(host)) {
    throw new Error(`Invalid sshHost: ${host}`);
  }
}

function shellEscape(val) {
  return `'${String(val).replace(/'/g, `'\\''`)}'`;
}

async function runSsh(host, command, { stdin = undefined, timeoutMs = 120000 } = {}) {
  validateSshHost(host);
  return new Promise((resolve, reject) => {
    const child = execFile(
      'ssh',
      ['-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15', host, command],
      { timeout: timeoutMs, maxBuffer: 4 * 1024 * 1024 },
      (error, stdout, stderr) => {
        if (error) {
          reject(new Error(`SSH command failed (${error.code ?? 'err'}): ${stderr || stdout || error.message}`));
          return;
        }
        resolve({ stdout, stderr });
      },
    );
    if (stdin !== undefined) {
      child.stdin.write(stdin);
      child.stdin.end();
    }
  });
}

function httpRequest(urlStr, { method = 'GET', body = undefined, headers = {}, rejectUnauthorized = true, timeoutMs = 15000 } = {}) {
  return new Promise((resolve, reject) => {
    const url = new URL(urlStr);
    const req = https.request(
      url,
      {
        method,
        headers,
        rejectUnauthorized,
        timeout: timeoutMs,
      },
      (res) => {
        const chunks = [];
        res.on('data', (d) => chunks.push(d));
        res.on('end', () => {
          resolve({
            statusCode: res.statusCode,
            headers: res.headers,
            body: Buffer.concat(chunks).toString('utf8'),
          });
        });
      },
    );
    req.on('timeout', () => {
      req.destroy(new Error(`Request timeout after ${timeoutMs}ms`));
    });
    req.on('error', reject);
    if (body) req.write(body);
    req.end();
  });
}

async function handleToolCall(name, args = {}) {
  if (name === 'tg_proxy_deploy') {
    const { sshHost, mode, ip, domain, port = 8443, webhookUpstream, acmeMode = 'webroot' } = args;
    const installScript = await fs.readFile(path.join(REPO_ROOT, 'install.sh'), 'utf8');
    const cliScript = await fs.readFile(path.join(REPO_ROOT, 'scripts', 'tg-proxy'), 'utf8');

    const flags = ['--mode', mode, '--port', String(port), '--acme-mode', acmeMode, '--non-interactive', '--json'];
    if (ip) flags.push('--ip', ip);
    if (domain) flags.push('--domain', domain);
    if (webhookUpstream) flags.push('--webhook-upstream', webhookUpstream);

    const remoteScript = [
      'set -euo pipefail',
      'TMPD=$(mktemp -d)',
      'trap "rm -rf $TMPD" EXIT',
      'mkdir -p "$TMPD/scripts"',
      `cat > "$TMPD/install.sh" <<'__TG_INSTALL_EOF__'\n${installScript.replace(/\r\n/g, '\n')}\n__TG_INSTALL_EOF__`,
      `cat > "$TMPD/scripts/tg-proxy" <<'__TG_CLI_EOF__'\n${cliScript.replace(/\r\n/g, '\n')}\n__TG_CLI_EOF__`,
      'chmod +x "$TMPD/install.sh" "$TMPD/scripts/tg-proxy"',
      `bash "$TMPD/install.sh" ${flags.map(shellEscape).join(' ')}`,
    ].join('\n');

    const { stdout } = await runSsh(sshHost, 'bash -s', { stdin: remoteScript, timeoutMs: 180000 });
    return { content: [{ type: 'text', text: stdout.trim() }] };
  }

  if (name === 'tg_proxy_doctor') {
    const { sshHost, fix = false } = args;
    const cmd = `tg-proxy doctor --json${fix ? ' --fix' : ''}`;
    const { stdout } = await runSsh(sshHost, cmd);
    return { content: [{ type: 'text', text: stdout.trim() }] };
  }

  if (name === 'tg_proxy_test') {
    const { endpoint, insecureSelfSigned = false, testWebhook = false } = args;
    const base = endpoint.replace(/\/+$/, '');
    const rejectUnauthorized = !insecureSelfSigned;

    const health = await httpRequest(`${base}/health`, { rejectUnauthorized });
    const getMe = await httpRequest(`${base}/bot123456:TEST/getMe`, { rejectUnauthorized });

    const result = {
      endpoint: base,
      tls_verified: rejectUnauthorized,
      health: {
        statusCode: health.statusCode,
        body: health.body.trim(),
      },
      telegram_upstream: {
        statusCode: getMe.statusCode,
        body: getMe.body.trim(),
        reachable: getMe.body.includes('"error_code":401'),
      },
    };

    if (testWebhook) {
      const wh = await httpRequest(`${base}/webhook`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: '{}',
        rejectUnauthorized,
      });
      result.webhook = { statusCode: wh.statusCode };
    }

    return { content: [{ type: 'text', text: JSON.stringify(result, null, 2) }] };
  }

  if (name === 'tg_proxy_export_cert') {
    const { sshHost } = args;
    const { stdout } = await runSsh(sshHost, 'tg-proxy cert-export');
    return { content: [{ type: 'text', text: stdout.trim() }] };
  }

  if (name === 'tg_proxy_webhook') {
    const {
      action,
      proxySshHost,
      appSshHost,
      remoteEnvFile = '/root/app/.env',
      tokenEnvVar = 'TELEGRAM_BOT_TOKEN',
      webhookUrl,
      secretToken,
      dropPendingUpdates = false,
    } = args;

    let token = '';
    if (appSshHost) {
      const cmd = `grep -E "^TELEGRAM_BOT_TOKEN=" ${shellEscape(remoteEnvFile)} | head -n1 | cut -d= -f2- | tr -d "\\"'\\r\\n "`;
      const res = await runSsh(appSshHost, cmd);
      token = res.stdout.trim();
    } else {
      if (!/^[A-Z0-9_]+$/i.test(tokenEnvVar)) throw new Error('Invalid tokenEnvVar');
      token = (process.env[tokenEnvVar] || '').trim();
    }
    if (!token) {
      throw new Error('Could not resolve bot token from appSshHost remoteEnvFile or local tokenEnvVar');
    }

    let remoteCmd = 'tg-proxy ';
    if (action === 'info') {
      remoteCmd += 'webhook-info';
    } else if (action === 'delete') {
      remoteCmd += 'webhook-delete';
    } else if (action === 'set') {
      const setArgs = ['webhook-set'];
      if (webhookUrl) setArgs.push('--url', webhookUrl);
      if (secretToken) setArgs.push('--secret', secretToken);
      if (dropPendingUpdates) setArgs.push('--drop-pending');
      remoteCmd += setArgs.map(shellEscape).join(' ');
    } else {
      throw new Error(`Unsupported action: ${action}`);
    }

    const wrapper = `IFS= read -r TELEGRAM_BOT_TOKEN; export TELEGRAM_BOT_TOKEN; ${remoteCmd}`;
    const { stdout } = await runSsh(proxySshHost, `bash -c ${shellEscape(wrapper)}`, { stdin: `${token}\n` });
    return { content: [{ type: 'text', text: stdout.trim() }] };
  }

  throw new Error(`Unknown tool: ${name}`);
}

const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });

function send(msg) {
  process.stdout.write(`${JSON.stringify(msg)}\n`);
}

rl.on('line', async (line) => {
  const trimmed = line.trim();
  if (!trimmed) return;
  let req;
  try {
    req = JSON.parse(trimmed);
  } catch {
    return;
  }

  const { id, method, params } = req;
  if (id === undefined) return;

  try {
    if (method === 'initialize') {
      send({
        jsonrpc: '2.0',
        id,
        result: {
          protocolVersion: params?.protocolVersion || '2024-11-05',
          capabilities: { tools: {} },
          serverInfo: SERVER_INFO,
        },
      });
    } else if (method === 'ping') {
      send({ jsonrpc: '2.0', id, result: {} });
    } else if (method === 'tools/list') {
      send({ jsonrpc: '2.0', id, result: { tools: TOOLS } });
    } else if (method === 'tools/call') {
      const result = await handleToolCall(params?.name, params?.arguments);
      send({ jsonrpc: '2.0', id, result });
    } else {
      send({
        jsonrpc: '2.0',
        id,
        error: { code: -32601, message: `Method not found: ${method}` },
      });
    }
  } catch (err) {
    send({
      jsonrpc: '2.0',
      id,
      result: {
        isError: true,
        content: [{ type: 'text', text: String(err?.message || err) }],
      },
    });
  }
});
