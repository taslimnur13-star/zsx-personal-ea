'use strict';

let currentState = null;
let pollTimer = null;

const $ = (id) => document.getElementById(id);

function showToast(message, type = 'info') {
  const container = $('toast-container');
  const el = document.createElement('div');
  el.className = `toast ${type}`;
  el.textContent = message;
  container.appendChild(el);
  setTimeout(() => el.remove(), 3400);
}

function fmtNum(val, decimals = 2) {
  const n = Number(val);
  if (!Number.isFinite(n)) return '--';
  return n.toLocaleString('id-ID', {
    minimumFractionDigits: decimals,
    maximumFractionDigits: decimals
  });
}

function fmtTimeWIB(iso) {
  try {
    return new Date(iso).toLocaleTimeString('id-ID', {
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
      hour12: false
    });
  } catch {
    return '--:--';
  }
}

async function apiFetch(url, options = {}) {
  const res = await fetch(url, {
    credentials: 'same-origin',
    headers: { 'Content-Type': 'application/json', ...(options.headers || {}) },
    ...options
  });
  const data = await res.json().catch(() => ({}));
  if (res.status === 401 && !url.includes('/api/auth/login')) {
    showLoginView();
    throw new Error('Sesi berakhir, silakan login ulang.');
  }
  if (!res.ok) {
    throw new Error(data.error || `HTTP ${res.status}`);
  }
  return data;
}

function showLoginView() {
  if (pollTimer) {
    clearInterval(pollTimer);
    pollTimer = null;
  }
  $('app-view').classList.add('hidden');
  $('login-view').classList.remove('hidden');
  $('login-password').focus();
}

function showAppView() {
  $('login-view').classList.add('hidden');
  $('app-view').classList.remove('hidden');
  fetchState();
  if (!pollTimer) {
    pollTimer = setInterval(fetchState, 2500);
  }
}

async function fetchState() {
  try {
    const data = await apiFetch('/api/state');
    currentState = data;
    renderDashboard(data);
  } catch (err) {
    // Abaikan error sementara saat polling
  }
}

async function patchConfig(patch, toastText) {
  try {
    const data = await apiFetch('/api/config', {
      method: 'PATCH',
      body: JSON.stringify(patch)
    });
    currentState = { ...currentState, ...data };
    renderDashboard(currentState);
    if (toastText) showToast(toastText, 'success');
  } catch (err) {
    showToast(err.message, 'danger');
  }
}

async function sendCommand(type) {
  try {
    const data = await apiFetch('/api/command', {
      method: 'POST',
      body: JSON.stringify({ type })
    });
    currentState = { ...currentState, ...data };
    renderDashboard(currentState);
    showToast(
      type === 'CLOSE_ALL'
        ? 'Perintah CLOSE ALL dikirim! EA akan menutup semua posisi dan mengunci sistem.'
        : 'Perintah RESET EQUITY GUARD dikirim ke MT5.',
      type === 'CLOSE_ALL' ? 'warn' : 'success'
    );
  } catch (err) {
    showToast(err.message, 'danger');
  }
}

function getModuleMeta(id) {
  return (currentState?.modules || []).find((m) => m.id === id) || {
    id,
    code: '01',
    name: id,
    shortTag: ''
  };
}

function summarizeActiveParams(modId, cfg) {
  if (modId === 'MOD_TREND_BREAKOUT') {
    const t = cfg.params.MOD_TREND_BREAKOUT;
    return `Lot ${t.baseLot} • M${t.timeframeMinutes} Donchian(${t.lookbackBars}) • SL ${t.minSlUSD} USD • RR 1:${t.rrRatio}`;
  }
  if (modId === 'MOD_CANDLE_MOMENTUM') {
    const m = cfg.params.MOD_CANDLE_MOMENTUM;
    return `Lot ${m.baseLot} • M${m.timeframeMinutes} Body >=${m.minBodyPips}p • TP ${m.tpPips}p • SL ${m.slPips}p • Trail ${m.trailingEnabled ? 'ON' : 'OFF'}`;
  }
  const g = cfg.params.MOD_GRID_SCALPER;
  return `Lot ${g.baseLot} (x${g.lotMultiplier}) • ${g.layersPerSide}+${g.layersPerSide} Layer • Jarak ${g.stepPips}p • TP +${g.tpAfterLastPips}p • SL ${g.slPips > 0 ? g.slPips + 'p' : 'OFF'}`;
}

function renderDashboard(data) {
  const { config: cfg, telemetry: tel, eaOnline, eaLastSeenSec, modules, activityLog } = data;
  const currency = tel?.accountCurrency || 'USC';

  // 1. Connection Pill
  const pill = $('ea-conn-pill');
  pill.className = `conn-pill ${eaOnline ? 'online' : 'offline'}`;
  $('ea-conn-text').textContent = eaOnline
    ? `MT5 ONLINE (${eaLastSeenSec}s)`
    : (tel ? `MT5 OFFLINE (${eaLastSeenSec}s)` : 'MENUNGGU MT5...');

  // 2. Telemetry
  $('tel-symbol').textContent = tel?.symbol || 'XAUUSDc';
  $('tel-price').textContent = tel?.bid ? `${fmtNum(tel.bid, 2)} / ${fmtNum(tel.ask, 2)}` : '--';
  $('tel-spread').textContent = tel ? `SPREAD ${fmtNum(tel.spreadPoints, 1)} pts` : 'SPREAD -- pts';

  $('tel-balance').textContent = tel ? `${fmtNum(tel.balance, 2)} ${currency}` : '--';
  $('tel-equity').textContent = tel ? `Eq: ${fmtNum(tel.equity, 2)} ${currency}` : 'Eq: --';

  const fltEl = $('tel-floating');
  if (tel) {
    const sign = tel.floatingPL > 0 ? '+' : '';
    fltEl.textContent = `${sign}${fmtNum(tel.floatingPL, 2)} ${currency}`;
    fltEl.className = `metric-value ${tel.floatingPL > 0 ? 'positive' : tel.floatingPL < 0 ? 'negative' : ''}`;
    $('tel-dd').textContent = `DD: ${fmtNum(tel.drawdownPct, 2)}%`;
  } else {
    fltEl.textContent = '--';
    fltEl.className = 'metric-value';
    $('tel-dd').textContent = 'DD: 0.00%';
  }

  const totalOpen = tel ? (tel.openBuyCount + tel.openSellCount) : 0;
  $('tel-positions').textContent = `${totalOpen} POS`;
  $('tel-lots').textContent = tel
    ? `B:${tel.openBuyCount} (${fmtNum(tel.openBuyLots, 2)}) • S:${tel.openSellCount} • P:${tel.pendingCount}`
    : 'B: 0 • S: 0 • P: 0';

  const today = tel ? tel.todayProfit : 0;
  const todayEl = $('tel-today');
  todayEl.textContent = `${today >= 0 ? '+' : ''}${fmtNum(today, 2)} ${currency}`;
  todayEl.className = `metric-value ${today >= 0 ? 'positive' : 'negative'}`;

  const targetVal = cfg.dailyTarget.targetUSC || 1000;
  $('tel-target-sub').textContent = cfg.dailyTarget.enabled
    ? `Target: ${fmtNum(targetVal, 0)} ${currency}`
    : 'Target Harian: OFF';

  const pct = cfg.dailyTarget.enabled && targetVal > 0
    ? Math.max(0, Math.min(100, (today / targetVal) * 100))
    : 0;
  $('tel-target-pct').textContent = cfg.dailyTarget.enabled ? `${Math.round(pct)}%` : 'OFF';
  $('tel-target-bar').style.width = `${pct}%`;

  // 3. Alerts: Equity Guard & Graceful Switch
  const guardTriggered = Boolean(tel?.equityGuardTriggered || tel?.state === 'EQUITY_GUARD');
  $('guard-alert').classList.toggle('hidden', !guardTriggered);
  if (guardTriggered) {
    $('guard-alert-reason').textContent = tel?.stateReason || 'Batas drawdown tercapai. EA terkunci.';
  }

  const activeModId = tel?.activeModule || cfg.targetModule;
  const isSwitching = activeModId !== cfg.targetModule || tel?.state === 'SWITCHING';
  $('switch-banner').classList.toggle('hidden', !isSwitching);
  if (isSwitching) {
    const destMeta = getModuleMeta(cfg.targetModule);
    $('switch-banner-desc').textContent =
      `Kawal ${totalOpen} posisi modul lama hingga 0 sebelum otomatis aktifkan ${destMeta.name}.`;
  }

  // 4. Active Algorithm Card & Module List
  const activeMeta = getModuleMeta(activeModId);
  $('active-mod-name').textContent = activeMeta.name;
  $('active-mod-summary').textContent = summarizeActiveParams(activeModId, cfg);

  const otherModules = modules.filter((m) => m.id !== activeModId);
  $('modules-ready-count').textContent = `${otherModules.length} MODUL SIAP GANTI`;

  const listEl = $('module-list');
  listEl.innerHTML = '';
  for (const mod of otherModules) {
    const isTarget = cfg.targetModule === mod.id && isSwitching;
    const row = document.createElement('div');
    row.className = `module-item ${isTarget ? 'pending-switch' : ''}`;
    row.innerHTML = `
      <div class="mod-code">${mod.code}</div>
      <div class="mod-text">
        <span class="mod-title">${mod.name}</span>
        <span class="mod-tag">${mod.shortTag}</span>
      </div>
      <button type="button" class="btn-pakai ${isTarget ? 'active-switch' : ''}">
        ${isTarget ? 'ANTRIAN...' : 'PAKAI &rarr;'}
      </button>
    `;
    row.querySelector('.btn-pakai').addEventListener('click', () => {
      if (isTarget) {
        patchConfig({ targetModule: activeModId }, `Graceful Switch ke ${mod.name} dibatalkan.`);
      } else {
        patchConfig({ targetModule: mod.id }, `Graceful Switch ke ${mod.name} diaktifkan.`);
      }
    });
    listEl.appendChild(row);
  }

  // 5. System Core Card
  const coreCard = $('core-card');
  const toggleBtn = $('power-toggle');
  toggleBtn.classList.toggle('on', cfg.power);
  toggleBtn.setAttribute('aria-checked', String(cfg.power));

  coreCard.classList.remove('online', 'safe-mode', 'locked-mode');
  if (guardTriggered || (!cfg.power && cfg.stopMode === 'HARD_LOCK')) {
    coreCard.classList.add('locked-mode');
  } else if (!cfg.power || tel?.state === 'TARGET_HIT' || tel?.state === 'SCHEDULE_PAUSE' || tel?.state === 'SAFE_STOP') {
    coreCard.classList.add('safe-mode');
  } else {
    coreCard.classList.add('online');
  }

  if (guardTriggered) {
    $('core-status-title').textContent = 'LOCKED (GUARD)';
    $('core-status-sub').textContent = tel?.stateReason || 'Equity Guard aktif';
  } else if (!cfg.power) {
    $('core-status-title').textContent = cfg.stopMode === 'HARD_LOCK' ? 'KUNCI PENUH' : 'MODE AMAN';
    $('core-status-sub').textContent = cfg.stopMode === 'HARD_LOCK'
      ? 'Semua pending dihapus • Eksekusi dikunci instan'
      : (totalOpen > 0 ? `Mengawal ${totalOpen} posisi tersisa hingga TP` : 'Standby • 0 posisi terbuka');
  } else if (tel?.state === 'TARGET_HIT') {
    $('core-status-title').textContent = 'TARGET TERCAPAI';
    $('core-status-sub').textContent = tel.stateReason || 'Auto Mode Aman hingga besok';
  } else if (tel?.state === 'SCHEDULE_PAUSE') {
    $('core-status-title').textContent = 'JADWAL PAUSE';
    $('core-status-sub').textContent = tel.stateReason || 'Di luar jam aktif';
  } else {
    $('core-status-title').textContent = 'ONLINE';
    $('core-status-sub').textContent = tel?.stateReason || 'Siap menerima sinyal & mengelola order';
  }

  $('btn-mode-safe').classList.toggle('selected', cfg.stopMode === 'SAFE');
  $('btn-mode-lock').classList.toggle('selected', cfg.stopMode === 'HARD_LOCK');

  // 6. Automation Summaries
  $('sched-summary').textContent = cfg.schedule.enabled
    ? `AKTIF • ${cfg.schedule.startTime} – ${cfg.schedule.endTime} (UTC+${cfg.schedule.utcOffsetHours})`
    : 'NONAKTIF (24 JAM)';

  $('target-summary').textContent = cfg.dailyTarget.enabled
    ? `AKTIF • ${fmtNum(cfg.dailyTarget.targetUSC, 0)} ${currency} / HARI`
    : 'NONAKTIF';

  $('guard-summary').textContent = cfg.equityGuard.enabled
    ? `AKTIF • MAX ${cfg.equityGuard.maxDDPct}% (${cfg.equityGuard.action === 'CLOSE_AND_LOCK' ? 'CLOSE & LOCK' : 'LOCK SAJA'})`
    : 'NONAKTIF (TIDAK DISARANKAN)';

  // 7. Activity Log
  const logEl = $('activity-log');
  logEl.innerHTML = '';
  for (const item of (activityLog || []).slice(0, 15)) {
    const row = document.createElement('div');
    row.className = `log-item ${item.level || 'info'}`;
    row.innerHTML = `<span class="log-time">${fmtTimeWIB(item.time)}</span><span class="log-msg"></span>`;
    row.querySelector('.log-msg').textContent = item.message;
    logEl.appendChild(row);
  }
}

/* ---------- MODALS ---------- */
function openModal(title, htmlContent, bindEvents) {
  $('modal-title').textContent = title;
  $('modal-body').innerHTML = htmlContent;
  $('modal-overlay').classList.remove('hidden');
  if (typeof bindEvents === 'function') bindEvents($('modal-body'));
}

function closeModal() {
  $('modal-overlay').classList.add('hidden');
}

function openTuneModal() {
  if (!currentState) return;
  const cfg = currentState.config;
  const activeModId = currentState.telemetry?.activeModule || cfg.targetModule;

  if (activeModId === 'MOD_GRID_SCALPER') {
    const g = cfg.params.MOD_GRID_SCALPER;
    const lotPreview = Array.from({ length: Math.min(g.layersPerSide, 5) }, (_, i) =>
      (g.baseLot * Math.pow(g.lotMultiplier, i)).toFixed(2)
    ).join(' → ');
    openModal('TUNE • ZS-X GRID STOP SCALPER', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">BASE LOT (LAYER 1)</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${g.baseLot}" required />
          </div>
          <div>
            <label class="field-label">LOT MULTIPLIER</label>
            <input type="number" step="0.1" min="1.0" max="5.0" class="input-dark" name="lotMultiplier" value="${g.lotMultiplier}" required />
          </div>
          <div>
            <label class="field-label">JUMLAH LAYER / SISI</label>
            <input type="number" step="1" min="1" max="10" class="input-dark" name="layersPerSide" value="${g.layersPerSide}" required />
          </div>
          <div>
            <label class="field-label">JARAK LAYER (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="stepPips" value="${g.stepPips}" required />
          </div>
          <div>
            <label class="field-label">TP LEWAT L-${g.layersPerSide} (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="tpAfterLastPips" value="${g.tpAfterLastPips}" required />
          </div>
          <div>
            <label class="field-label">STOP LOSS (PIPS, 0=OFF)</label>
            <input type="number" step="1" min="0" max="500" class="input-dark" name="slPips" value="${g.slPips}" required />
          </div>
          <div>
            <label class="field-label">COOLDOWN SIKLUS (DTK)</label>
            <input type="number" step="1" min="0" max="300" class="input-dark" name="cooldownSec" value="${g.cooldownSec}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD (PTS)</label>
            <input type="number" step="1" min="0" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
        </div>
        <p class="helper-note">
          <strong>Urutan Lot (${g.layersPerSide} Layer):</strong> ${lotPreview} (set Multiplier = 1.0 jika ingin lot flat).<br/>
          Di Gold, <strong>10 pips = 1.00</strong> &amp; <strong>5 pips = 0.50</strong>. EA memasang Buy Stop &amp; Sell Stop bersamaan; jika kena TP atau SL, semua sisa pending &amp; layer langsung dibersihkan otomatis.
        </p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (e) => {
        e.preventDefault();
        const f = new FormData(e.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_GRID_SCALPER: {
              baseLot: Number(f.get('baseLot')),
              lotMultiplier: Number(f.get('lotMultiplier')),
              layersPerSide: Number(f.get('layersPerSide')),
              stepPips: Number(f.get('stepPips')),
              tpAfterLastPips: Number(f.get('tpAfterLastPips')),
              slPips: Number(f.get('slPips')),
              cooldownSec: Number(f.get('cooldownSec'))
            }
          }
        }, 'Parameter Grid Stop Scalper diperbarui!');
        closeModal();
      };
    });
  } else if (activeModId === 'MOD_CANDLE_MOMENTUM') {
    const m = cfg.params.MOD_CANDLE_MOMENTUM;
    openModal('TUNE • ZS-X CANDLE MOMENTUM', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">BASE LOT</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${m.baseLot}" required />
          </div>
          <div>
            <label class="field-label">TIMEFRAME</label>
            <select class="select-dark" name="timeframeMinutes">
              ${[1, 5, 15, 30, 60, 240].map((tf) => `<option value="${tf}" ${m.timeframeMinutes === tf ? 'selected' : ''}>${tf >= 60 ? 'H' + (tf / 60) : 'M' + tf}</option>`).join('')}
            </select>
          </div>
          <div>
            <label class="field-label">TAKE PROFIT (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="tpPips" value="${m.tpPips}" required />
          </div>
          <div>
            <label class="field-label">STOP LOSS (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="slPips" value="${m.slPips}" required />
          </div>
          <div>
            <label class="field-label">MIN BODY CANDLE (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="minBodyPips" value="${m.minBodyPips}" required />
          </div>
          <div>
            <label class="field-label">MIN BODY SOLID (%)</label>
            <input type="number" step="1" min="20" max="100" class="input-dark" name="minBodyRatioPct" value="${m.minBodyRatioPct}" required />
          </div>
          <div>
            <label class="field-label">MULT RATA-RATA BODY</label>
            <input type="number" step="0.1" min="1.0" max="5.0" class="input-dark" name="bodyMultiplier" value="${m.bodyMultiplier}" required />
          </div>
          <div>
            <label class="field-label">EMA PERIOD</label>
            <input type="number" step="1" min="5" max="500" class="input-dark" name="emaPeriod" value="${m.emaPeriod}" required />
          </div>
          <div>
            <label class="field-label">TRAIL START (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="trailingStartPips" value="${m.trailingStartPips}" required />
          </div>
          <div>
            <label class="field-label">TRAIL JARAK (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="trailingDistPips" value="${m.trailingDistPips}" required />
          </div>
          <div>
            <label class="field-label">MAX POSISI AKTIF</label>
            <input type="number" step="1" min="1" max="5" class="input-dark" name="maxOpenPositions" value="${m.maxOpenPositions}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD (PTS)</label>
            <input type="number" step="1" min="0" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
        </div>
        <label class="toggle-row">
          <span>Trailing SL Otomatis Mengikuti Momentum</span>
          <input type="checkbox" name="trailingEnabled" ${m.trailingEnabled ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Filter Arah Tren EMA</span>
          <input type="checkbox" name="useEmaFilter" ${m.useEmaFilter ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Close Jika Muncul Candle Momentum Balik</span>
          <input type="checkbox" name="closeOnOppositeCandle" ${m.closeOnOppositeCandle ? 'checked' : ''} />
        </label>
        <p class="helper-note">Entry otomatis saat muncul candle momentum kuat (body &ge; Min Body Pips &amp; body solid). TP &amp; SL dalam satuan pips Gold (10 pips = 1.00).</p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (e) => {
        e.preventDefault();
        const f = new FormData(e.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_CANDLE_MOMENTUM: {
              ...m,
              baseLot: Number(f.get('baseLot')),
              timeframeMinutes: Number(f.get('timeframeMinutes')),
              tpPips: Number(f.get('tpPips')),
              slPips: Number(f.get('slPips')),
              minBodyPips: Number(f.get('minBodyPips')),
              minBodyRatioPct: Number(f.get('minBodyRatioPct')),
              bodyMultiplier: Number(f.get('bodyMultiplier')),
              emaPeriod: Number(f.get('emaPeriod')),
              trailingStartPips: Number(f.get('trailingStartPips')),
              trailingDistPips: Number(f.get('trailingDistPips')),
              maxOpenPositions: Number(f.get('maxOpenPositions')),
              trailingEnabled: Boolean(f.get('trailingEnabled')),
              useEmaFilter: Boolean(f.get('useEmaFilter')),
              closeOnOppositeCandle: Boolean(f.get('closeOnOppositeCandle'))
            }
          }
        }, 'Parameter Candle Momentum diperbarui!');
        closeModal();
      };
    });
  } else {
    const t = cfg.params.MOD_TREND_BREAKOUT;
    openModal('TUNE • ZS-X TREND BREAKOUT', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">BASE LOT</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${t.baseLot}" required />
          </div>
          <div>
            <label class="field-label">TIMEFRAME</label>
            <select class="select-dark" name="timeframeMinutes">
              ${[5, 15, 30, 60, 240].map((m) => `<option value="${m}" ${t.timeframeMinutes === m ? 'selected' : ''}>${m >= 60 ? 'H' + (m / 60) : 'M' + m}</option>`).join('')}
            </select>
          </div>
          <div>
            <label class="field-label">DONCHIAN BARS</label>
            <input type="number" min="5" max="200" class="input-dark" name="lookbackBars" value="${t.lookbackBars}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD (PTS)</label>
            <input type="number" min="0" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
          <div>
            <label class="field-label">MIN SL (USD)</label>
            <input type="number" step="0.5" min="0.5" class="input-dark" name="minSlUSD" value="${t.minSlUSD}" required />
          </div>
          <div>
            <label class="field-label">SL ATR MULT</label>
            <input type="number" step="0.1" min="0.5" max="10" class="input-dark" name="slAtrMultiplier" value="${t.slAtrMultiplier}" required />
          </div>
          <div>
            <label class="field-label">REWARD : RISK (RR)</label>
            <input type="number" step="0.1" min="1.0" max="10" class="input-dark" name="rrRatio" value="${t.rrRatio}" required />
          </div>
          <div>
            <label class="field-label">MAX POSISI AKTIF</label>
            <input type="number" min="1" max="5" class="input-dark" name="maxOpenPositions" value="${t.maxOpenPositions}" required />
          </div>
          <div>
            <label class="field-label">BE TRIGGER (USD)</label>
            <input type="number" step="0.1" min="0" class="input-dark" name="breakevenTriggerUSD" value="${t.breakevenTriggerUSD}" required />
          </div>
          <div>
            <label class="field-label">BE LOCK (USD)</label>
            <input type="number" step="0.1" min="0" class="input-dark" name="breakevenLockUSD" value="${t.breakevenLockUSD}" required />
          </div>
          <div>
            <label class="field-label">TRAIL START (USD)</label>
            <input type="number" step="0.1" min="0" class="input-dark" name="trailingStartUSD" value="${t.trailingStartUSD}" required />
          </div>
          <div>
            <label class="field-label">TRAIL JARAK (USD)</label>
            <input type="number" step="0.1" min="0.3" class="input-dark" name="trailingDistUSD" value="${t.trailingDistUSD}" required />
          </div>
        </div>
        <label class="toggle-row">
          <span>Filter Tren EMA (${t.emaPeriod})</span>
          <input type="checkbox" name="useEmaFilter" ${t.useEmaFilter ? 'checked' : ''} />
        </label>
        <p class="helper-note">Single-entry tanpa grid/martingale. Stop Loss keras otomatis geser ke Breakeven lalu mengikuti profit dengan Trailing Stop.</p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (e) => {
        e.preventDefault();
        const f = new FormData(e.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_TREND_BREAKOUT: {
              ...t,
              baseLot: Number(f.get('baseLot')),
              timeframeMinutes: Number(f.get('timeframeMinutes')),
              lookbackBars: Number(f.get('lookbackBars')),
              minSlUSD: Number(f.get('minSlUSD')),
              slAtrMultiplier: Number(f.get('slAtrMultiplier')),
              rrRatio: Number(f.get('rrRatio')),
              maxOpenPositions: Number(f.get('maxOpenPositions')),
              breakevenTriggerUSD: Number(f.get('breakevenTriggerUSD')),
              breakevenLockUSD: Number(f.get('breakevenLockUSD')),
              trailingStartUSD: Number(f.get('trailingStartUSD')),
              trailingDistUSD: Number(f.get('trailingDistUSD')),
              useEmaFilter: Boolean(f.get('useEmaFilter'))
            }
          }
        }, 'Parameter Trend Breakout diperbarui!');
        closeModal();
      };
    });
  }
}

function openScheduleModal() {
  if (!currentState) return;
  const s = currentState.config.schedule;
  openModal('JADWAL ON / OFF OTOMATIS', `
    <form id="sched-form" class="modal-body">
      <label class="toggle-row">
        <span>Aktifkan Filter Jam Trading</span>
        <input type="checkbox" name="enabled" ${s.enabled ? 'checked' : ''} />
      </label>
      <div class="form-grid-2">
        <div>
          <label class="field-label">JAM MULAI</label>
          <input type="time" class="input-dark" name="startTime" value="${s.startTime}" required />
        </div>
        <div>
          <label class="field-label">JAM SELESAI</label>
          <input type="time" class="input-dark" name="endTime" value="${s.endTime}" required />
        </div>
      </div>
      <div>
        <label class="field-label">ZONA WAKTU (UTC OFFSET)</label>
        <select class="select-dark" name="utcOffsetHours">
          <option value="7" ${s.utcOffsetHours === 7 ? 'selected' : ''}>WIB (UTC+7)</option>
          <option value="8" ${s.utcOffsetHours === 8 ? 'selected' : ''}>WITA (UTC+8)</option>
          <option value="9" ${s.utcOffsetHours === 9 ? 'selected' : ''}>WIT (UTC+9)</option>
          <option value="0" ${s.utcOffsetHours === 0 ? 'selected' : ''}>UTC+0</option>
        </select>
      </div>
      <p class="helper-note">Di luar jam aktif, EA otomatis masuk <strong>Mode Aman (Kawal TP)</strong>: menghapus pending baru dan mengawal posisi tersisa hingga tutup.</p>
      <div class="modal-actions">
        <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
        <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN JADWAL</button>
      </div>
    </form>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
    body.querySelector('#sched-form').onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(e.target);
      await patchConfig({
        schedule: {
          enabled: Boolean(f.get('enabled')),
          startTime: String(f.get('startTime')),
          endTime: String(f.get('endTime')),
          utcOffsetHours: Number(f.get('utcOffsetHours'))
        }
      }, 'Jadwal ON/OFF disimpan!');
      closeModal();
    };
  });
}

function openTargetModal() {
  if (!currentState) return;
  const d = currentState.config.dailyTarget;
  const currency = currentState.telemetry?.accountCurrency || 'USC';
  openModal('TARGET PROFIT HARIAN', `
    <form id="target-form" class="modal-body">
      <label class="toggle-row">
        <span>Aktifkan Auto Close All saat Target Tercapai</span>
        <input type="checkbox" name="enabled" ${d.enabled ? 'checked' : ''} />
      </label>
      <div>
        <label class="field-label">TARGET PROFIT (${currency})</label>
        <input type="number" step="10" min="10" class="input-dark" name="targetUSC" value="${d.targetUSC}" required />
      </div>
      <p class="helper-note">Begitu profit hari ini menyentuh target, EA <strong>otomatis menutup SEMUA layer/posisi aktif &amp; menghapus seluruh pending order</strong> (berapapun hasil akhirnya), lalu berhenti hingga besok.</p>
      <div class="modal-actions">
        <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
        <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TARGET</button>
      </div>
    </form>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
    body.querySelector('#target-form').onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(e.target);
      await patchConfig({
        dailyTarget: {
          enabled: Boolean(f.get('enabled')),
          targetUSC: Number(f.get('targetUSC'))
        }
      }, 'Target profit harian disimpan!');
      closeModal();
    };
  });
}

function openGuardModal() {
  if (!currentState) return;
  const eq = currentState.config.equityGuard;
  openModal('EQUITY GUARD (PROTEKSI MAX DD)', `
    <form id="guard-form" class="modal-body">
      <label class="toggle-row">
        <span>Aktifkan Equity Guard</span>
        <input type="checkbox" name="enabled" ${eq.enabled ? 'checked' : ''} />
      </label>
      <div>
        <label class="field-label">BATAS MAX DRAWDOWN (%)</label>
        <input type="number" step="1" min="5" max="90" class="input-dark" name="maxDDPct" value="${eq.maxDDPct}" required />
      </div>
      <div>
        <label class="field-label">AKSI SAAT DRAWDOWN TERCAPAI</label>
        <select class="select-dark" name="action">
          <option value="CLOSE_AND_LOCK" ${eq.action === 'CLOSE_AND_LOCK' ? 'selected' : ''}>Tutup Semua Posisi &amp; Kunci EA (Paling Aman)</option>
          <option value="HARD_LOCK_ONLY" ${eq.action === 'HARD_LOCK_ONLY' ? 'selected' : ''}>Hapus Pending &amp; Kunci EA (Tanpa Close Posisi)</option>
        </select>
      </div>
      <p class="helper-note">Pada modal 40.000 USC, Max DD <strong>25%</strong> berarti batas floating maksimal <strong>-10.000 USC</strong> untuk menjaga sisa 30.000 USC tetap utuh.</p>
      <div class="modal-actions">
        <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
        <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN PROTEKSI</button>
      </div>
    </form>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
    body.querySelector('#guard-form').onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(e.target);
      await patchConfig({
        equityGuard: {
          enabled: Boolean(f.get('enabled')),
          maxDDPct: Number(f.get('maxDDPct')),
          action: String(f.get('action'))
        }
      }, 'Pengaturan Equity Guard disimpan!');
      closeModal();
    };
  });
}

function openConnectModal() {
  const info = currentState?.connectionInfo || { serverUrl: window.location.origin, maskedApiKey: '****' };
  openModal('KONEKSI MT5 MASTER EA', `
    <div class="modal-body">
      <div>
        <label class="field-label">URL UNTUK INPUT EA (InpServerUrl)</label>
        <div class="code-block">${info.serverUrl}</div>
      </div>
      <div>
        <label class="field-label">API KEY (InpApiKey — dari file .env)</label>
        <div class="code-block">${info.maskedApiKey}</div>
      </div>
      <div class="helper-note">
        <strong>Checklist di MT5:</strong><br/>
        1. Buka <code>Tools &rarr; Options &rarr; Expert Advisors</code>.<br/>
        2. Centang <strong>Allow Algorithmic Trading</strong> &amp; <strong>Allow WebRequest for listed URL</strong>.<br/>
        3. Tambahkan URL <code>${info.serverUrl}</code> ke daftar.<br/>
        4. Pasang <code>ZSX_MasterEA.ex5</code> ke chart <strong>XAUUSDT / XAUUSDc</strong>.
      </div>
      <button type="button" class="btn-cancel" id="m-cancel">TUTUP</button>
    </div>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
  });
}

function openCloseAllModal() {
  const tel = currentState?.telemetry;
  const openPos = tel ? (tel.openBuyCount + tel.openSellCount) : 0;
  openModal('KONFIRMASI DARURAT • CLOSE ALL', `
    <div class="modal-body">
      <p class="helper-note" style="border:1px solid rgba(239,68,68,0.45);color:#fecaca;">
        Perintah ini akan <strong>menghapus semua pending order</strong>, <strong>menutup ${openPos} posisi aktif</strong> pada MT5 di harga market saat ini, dan mengunci System Core ke <strong>KUNCI PENUH</strong>.
      </p>
      <div class="modal-actions">
        <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
        <button type="button" class="btn-danger-solid" id="m-confirm-close">YA, CLOSE ALL</button>
      </div>
    </div>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
    body.querySelector('#m-confirm-close').onclick = async () => {
      await sendCommand('CLOSE_ALL');
      closeModal();
    };
  });
}

/* ---------- EVENT BINDINGS ---------- */
$('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const pw = $('login-password').value;
  $('login-error').classList.add('hidden');
  $('login-btn').disabled = true;
  try {
    await apiFetch('/api/auth/login', {
      method: 'POST',
      body: JSON.stringify({ password: pw })
    });
    $('login-password').value = '';
    showAppView();
  } catch (err) {
    $('login-error').textContent = err.message;
    $('login-error').classList.remove('hidden');
  } finally {
    $('login-btn').disabled = false;
  }
});

$('btn-logout').addEventListener('click', async () => {
  await apiFetch('/api/auth/logout', { method: 'POST' }).catch(() => {});
  showLoginView();
});

$('power-toggle').addEventListener('click', () => {
  if (!currentState) return;
  const nextPower = !currentState.config.power;
  patchConfig(
    { power: nextPower },
    nextPower
      ? 'System Core diaktifkan (ONLINE).'
      : `System Core dimatikan (${currentState.config.stopMode === 'HARD_LOCK' ? 'Kunci Penuh' : 'Mode Aman'}).`
  );
});

$('btn-mode-safe').addEventListener('click', () => {
  patchConfig({ stopMode: 'SAFE' }, 'Perilaku OFF diatur ke Mode Aman (Kawal TP).');
});

$('btn-mode-lock').addEventListener('click', () => {
  patchConfig({ stopMode: 'HARD_LOCK' }, 'Perilaku OFF diatur ke Kunci Penuh (Instan).');
});

$('btn-open-tune').addEventListener('click', openTuneModal);
$('btn-open-schedule').addEventListener('click', openScheduleModal);
$('btn-open-target').addEventListener('click', openTargetModal);
$('btn-open-guard').addEventListener('click', openGuardModal);
$('btn-open-connect').addEventListener('click', openConnectModal);
$('btn-open-close-all').addEventListener('click', openCloseAllModal);
$('btn-reset-guard').addEventListener('click', () => sendCommand('RESET_GUARD'));

$('modal-close-btn').addEventListener('click', closeModal);
$('modal-overlay').addEventListener('click', (e) => {
  if (e.target === $('modal-overlay')) closeModal();
});

// Boot
(async function init() {
  try {
    const auth = await apiFetch('/api/auth/me');
    if (auth.authenticated) showAppView();
    else showLoginView();
  } catch {
    showLoginView();
  }
})();
