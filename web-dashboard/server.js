'use strict';

const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { StateStore } = require('./store');

// Muat .env sederhana tanpa dependency eksternal
function loadDotEnv() {
  const envPath = path.join(__dirname, '.env');
  if (!fs.existsSync(envPath)) return;
  const lines = fs.readFileSync(envPath, 'utf8').split(/\r?\n/);
  for (const rawLine of lines) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq <= 0) continue;
    const key = line.slice(0, eq).trim();
    const val = line.slice(eq + 1).trim().replace(/^["']|["']$/g, '');
    if (process.env[key] === undefined || process.env[key] === '') {
      process.env[key] = val;
    }
  }
}

loadDotEnv();

const PORT = Number(process.env.PORT || 3080);
const HOST = process.env.HOST || '0.0.0.0';
const ADMIN_PASSWORD = process.env.ADMIN_PASSWORD || 'zsx2026';
const EA_API_KEY = process.env.EA_API_KEY || 'zsx-personal-key-2026';
const SESSION_SECRET = process.env.SESSION_SECRET || crypto.createHash('sha256').update(ADMIN_PASSWORD + ':' + EA_API_KEY + ':zsx-session').digest('hex');

const PUBLIC_DIR = path.join(__dirname, 'public');
const SESSION_COOKIE = 'zsx_session';
const SESSION_TTL_MS = 7 * 24 * 60 * 60 * 1000;

const store = new StateStore();

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon'
};

function safeEqual(a, b) {
  const bufA = Buffer.from(String(a || ''), 'utf8');
  const bufB = Buffer.from(String(b || ''), 'utf8');
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

function createSessionToken() {
  const exp = Date.now() + SESSION_TTL_MS;
  const payload = Buffer.from(JSON.stringify({ u: 'owner', exp })).toString('base64url');
  const sig = crypto.createHmac('sha256', SESSION_SECRET).update(payload).digest('base64url');
  return `${payload}.${sig}`;
}

function verifySessionToken(token) {
  if (!token || typeof token !== 'string') return false;
  const parts = token.split('.');
  if (parts.length !== 2) return false;
  const [payload, sig] = parts;
  const expected = crypto.createHmac('sha256', SESSION_SECRET).update(payload).digest('base64url');
  if (!safeEqual(sig, expected)) return false;
  try {
    const data = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8'));
    return Boolean(data && data.exp && Date.now() < data.exp);
  } catch {
    return false;
  }
}

function parseCookies(req) {
  const header = req.headers.cookie || '';
  const cookies = {};
  for (const part of header.split(';')) {
    const idx = part.indexOf('=');
    if (idx > 0) {
      const k = part.slice(0, idx).trim();
      const v = part.slice(idx + 1).trim();
      cookies[k] = decodeURIComponent(v);
    }
  }
  return cookies;
}

function isDashboardAuthed(req) {
  const cookies = parseCookies(req);
  return verifySessionToken(cookies[SESSION_COOKIE]);
}

function sendJson(res, status, data, extraHeaders = {}) {
  const body = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    ...extraHeaders
  });
  res.end(body);
}

function readJsonBody(req, maxBytes = 64 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    req.on('data', (chunk) => {
      total += chunk.length;
      if (total > maxBytes) {
        reject(new Error('Payload terlalu besar'));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      try {
        const text = Buffer.concat(chunks).toString('utf8').replace(/\0+$/, '').trim();
        resolve(text ? JSON.parse(text) : {});
      } catch {
        reject(new Error('Format JSON tidak valid'));
      }
    });
    req.on('error', reject);
  });
}

function maskKey(key) {
  if (!key || key.length <= 8) return '********';
  return key.slice(0, 4) + '••••••••' + key.slice(-4);
}

function serveStatic(req, res, pathname) {
  const relPath = pathname === '/' ? '/index.html' : pathname;
  const safePath = path.normalize(relPath).replace(/^(\.\.[/\\])+/, '');
  const fullPath = path.join(PUBLIC_DIR, safePath);

  if (!fullPath.startsWith(PUBLIC_DIR)) {
    res.writeHead(403);
    res.end('Forbidden');
    return;
  }

  fs.readFile(fullPath, (err, content) => {
    if (err) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Not Found');
      return;
    }
    const ext = path.extname(fullPath).toLowerCase();
    res.writeHead(200, {
      'Content-Type': MIME_TYPES[ext] || 'application/octet-stream',
      'Cache-Control': ext === '.html' ? 'no-cache' : 'public, max-age=60'
    });
    res.end(content);
  });
}

const server = http.createServer(async (req, res) => {
  const parsedUrl = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  const pathname = parsedUrl.pathname;
  const method = req.method.toUpperCase();

  try {
    // 1. Health check (multi-pair summary + backward-compat eaOnline)
    if (method === 'GET' && pathname === '/api/health') {
      const pairParam = parsedUrl.searchParams.get('pair');
      const pairs = store.getPairsSummary();
      const pub = store.getPublicState(pairParam || 'XAUUSD');
      const anyOnline = pairs.some((p) => p.online);
      return sendJson(res, 200, {
        ok: true,
        eaOnline: pairParam ? pub.eaOnline : anyOnline,
        eaLastSeenSec: pub.eaLastSeenSec,
        pairs: pairs.map((p) => ({ id: p.id, symbol: p.symbol, online: p.online, lastSeenSec: p.lastSeenSec }))
      });
    }

    // 2. EA MT5 Sync Endpoint (X-API-Key auth, auto-routing berdasarkan symbol XAUUSD / BTCUSD)
    if (method === 'POST' && pathname === '/api/ea/sync') {
      const incomingKey = req.headers['x-api-key'] || '';
      if (!safeEqual(incomingKey, EA_API_KEY)) {
        return sendJson(res, 401, { ok: false, error: 'Invalid API Key' });
      }
      const body = await readJsonBody(req);
      const reply = store.ingestTelemetry(body);
      return sendJson(res, 200, reply);
    }

    // 3. Dashboard Login
    if (method === 'POST' && pathname === '/api/auth/login') {
      const body = await readJsonBody(req);
      if (!safeEqual(body.password, ADMIN_PASSWORD)) {
        return sendJson(res, 401, { ok: false, error: 'Password salah.' });
      }
      const token = createSessionToken();
      const isHttps = req.headers['x-forwarded-proto'] === 'https';
      const cookie = `${SESSION_COOKIE}=${encodeURIComponent(token)}; Path=/; HttpOnly; SameSite=Lax; Max-Age=${Math.floor(SESSION_TTL_MS / 1000)}${isHttps ? '; Secure' : ''}`;
      return sendJson(res, 200, { ok: true }, { 'Set-Cookie': cookie });
    }

    // 4. Dashboard Logout
    if (method === 'POST' && pathname === '/api/auth/logout') {
      const cookie = `${SESSION_COOKIE}=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0`;
      return sendJson(res, 200, { ok: true }, { 'Set-Cookie': cookie });
    }

    // 5. Auth Status
    if (method === 'GET' && pathname === '/api/auth/me') {
      return sendJson(res, 200, { authenticated: isDashboardAuthed(req) });
    }

    // 6. Dashboard Protected Endpoints (mendukung ?pair=XAUUSD | ?pair=BTCUSD)
    if (pathname.startsWith('/api/')) {
      if (!isDashboardAuthed(req)) {
        return sendJson(res, 401, { ok: false, error: 'Silakan login terlebih dahulu.' });
      }

      const queryPair = parsedUrl.searchParams.get('pair');

      if (method === 'GET' && pathname === '/api/state') {
        const host = req.headers.host || `127.0.0.1:${PORT}`;
        const proto = req.headers['x-forwarded-proto'] || 'http';
        return sendJson(res, 200, {
          ...store.getPublicState(queryPair || 'XAUUSD'),
          connectionInfo: {
            serverUrl: `${proto}://${host}`,
            maskedApiKey: maskKey(EA_API_KEY)
          }
        });
      }

      if (method === 'PATCH' && pathname === '/api/config') {
        const patch = await readJsonBody(req);
        const pairId = queryPair || patch.pairId || 'XAUUSD';
        const updated = store.updateConfig(pairId, patch);
        return sendJson(res, 200, { ok: true, ...updated });
      }

      if (method === 'POST' && pathname === '/api/command') {
        const body = await readJsonBody(req);
        const pairId = queryPair || body.pairId || 'XAUUSD';
        const updated = store.queueCommand(pairId, body.type);
        return sendJson(res, 200, { ok: true, ...updated });
      }

      return sendJson(res, 404, { ok: false, error: 'Endpoint tidak ditemukan' });
    }

    // 7. Static Web Dashboard assets
    if (method === 'GET' || method === 'HEAD') {
      return serveStatic(req, res, pathname);
    }

    res.writeHead(405);
    res.end('Method Not Allowed');
  } catch (err) {
    console.error('[Server Error]', err.message);
    sendJson(res, 400, { ok: false, error: err.message });
  }
});

server.listen(PORT, HOST, () => {
  console.log('==================================================');
  console.log('  ZS-X Personal EA Control Dashboard & Sync API');
  console.log('==================================================');
  console.log(`  Dashboard URL : http://127.0.0.1:${PORT}`);
  console.log(`  EA Sync URL   : http://127.0.0.1:${PORT}/api/ea/sync`);
  console.log(`  Admin Pass    : ${ADMIN_PASSWORD === 'zsx2026' ? 'zsx2026 (default - ganti di .env)' : '(custom dari .env)'}`);
  console.log('==================================================');
});
