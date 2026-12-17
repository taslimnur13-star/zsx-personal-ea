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

function formatLotLadder(baseLot, lotStep, layers) {
  return Array.from({ length: Math.min(layers, 6) }, (_, i) =>
    Math.max(0.01, baseLot + i * lotStep).toFixed(2)
  ).join('→');
}

function formatSmartGridCurve(baseLot, mult, count = 6) {
  return Array.from({ length: count }, (_, i) =>
    Math.max(0.01, Math.round(baseLot * Math.pow(mult, i) * 100) / 100).toFixed(2)
  ).join(', ');
}

function summarizeActiveParams(modId, cfg) {
  if (modId === 'MOD_EMA_SCALPER') {
    const e = cfg.params.MOD_EMA_SCALPER;
    return `Lot ${e.baseLot} • M${e.timeframeMinutes} EMA(${e.emaPeriod}) • TP ${e.tpPips}p • L3 TP ${e.layer3TpPips}p • +${e.maxFloatingProfit}/-${e.maxFloatingLoss}`;
  }
  if (modId === 'MOD_SMART_GRID') {
    const s = cfg.params.MOD_SMART_GRID;
    return `Lot ${s.baseLot} (x${s.lotMultiplier}) • Step ${s.gridStepPips}p • Basket +${s.basketTargetUSC} • Spd <=${s.maxSpreadPoints}`;
  }
  if (modId === 'MOD_GRID_LIMIT') {
    const gl = cfg.params.MOD_GRID_LIMIT;
    return `Lot ${gl.baseLot} • Step ${gl.gridStepUSD} • TP ${gl.takeProfitUSD} • SL ${gl.stopLossUSD > 0 ? gl.stopLossUSD : 'OFF'} • CutSisi -${gl.sideCutLossUSC} • Bsk +${gl.sideBasketTpUSC}`;
  }
  if (modId === 'MOD_VWAP_SCALP') {
    const vw = cfg.params.MOD_VWAP_SCALP;
    const lotText = vw.useRiskPercent ? `Risk ${vw.riskPct}%` : `Lot ${vw.baseLot}`;
    const htfText = vw.htfMinutes >= 60 ? `H${vw.htfMinutes / 60}` : `M${vw.htfMinutes}`;
    return `${lotText} • M${vw.execTimeframeMin}/${htfText} VWAP • RSI ${vw.rsiBuyLevel}/${vw.rsiSellLevel} • SL ${vw.slAtrMult}xATR • TP ${vw.tp1R}R/${vw.tp2R}R`;
  }
  if (modId === 'MOD_RSI_MARTI') {
    const rm = cfg.params.MOD_RSI_MARTI;
    return `Lot ${rm.baseLot} (x${rm.lotMultiplier}) • M${rm.timeframeMinutes} RSI(${rm.rsiPeriod}) ${rm.rsiOversold}/${rm.rsiOverbought} • Step ${rm.stepPips}p • Bsk +${rm.basketTpMoney}`;
  }
  if (modId === 'MOD_TEPOS') {
    const tp = cfg.params.MOD_TEPOS;
    return `Lot Flat ${tp.baseLot} • M${tp.timeframeMinutes} BB(${tp.bbPeriod}/${tp.bbDeviation}) • TP ${tp.tpPips}p • SL ${tp.slPips > 0 ? tp.slPips + 'p' : 'OFF'} • BE ${tp.trailTriggerPips}p`;
  }
  if (modId === 'MOD_GILINGAN') {
    const g = cfg.params.MOD_GILINGAN;
    return `Lot ${g.baseLot} (x${g.lotMultiplier}) • Step ${g.stepPips}p • TP ${g.tpPips}p • Bsk +${g.basketTpMoney} • Cut -${g.sideCutLossMoney}`;
  }
  if (modId === 'MOD_BINGUNG') {
    const b = cfg.params.MOD_BINGUNG;
    return `Lot ${b.baseLot} (x${b.recoveryMult}) • Zona ${b.zonePips}p • Max ${b.maxRecoverySteps} Step • TP +${b.targetMoney} • Cut -${b.maxCycleLossMoney}`;
  }
  const g = cfg.params.MOD_GRID_SCALPER;
  const ladder = formatLotLadder(g.baseLot, g.lotStep, g.layersPerSide);
  return `Lot ${ladder} • Jarak ${g.stepPips}p • TP +${g.tpAfterLastPips}p • SL ${g.slPips > 0 ? g.slPips + 'p' : 'OFF'}`;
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
    const lotPreview = Array.from({ length: Math.min(g.layersPerSide, 6) }, (_, i) =>
      Math.max(0.01, g.baseLot + i * g.lotStep).toFixed(2)
    ).join(' → ');
    openModal('TUNE • ZS-X GRID STOP SCALPER', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">LOT LAYER 1 (AWAL)</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${g.baseLot}" required />
          </div>
          <div>
            <label class="field-label">STEP LOT / LAYER</label>
            <input type="number" step="0.01" min="-10" max="10" class="input-dark" name="lotStep" value="${g.lotStep}" required />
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
          <strong>Urutan Lot (${g.layersPerSide} Layer):</strong> ${lotPreview} (isi Step <code>-0.01</code> untuk menurun, <code>0</code> untuk flat).<br/>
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
              lotStep: Number(f.get('lotStep')),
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
  } else if (activeModId === 'MOD_SMART_GRID') {
    const s = cfg.params.MOD_SMART_GRID;
    const currency = currentState.telemetry?.accountCurrency || 'USC';
    const lotCurve = formatSmartGridCurve(s.baseLot, s.lotMultiplier, 6);
    openModal('TUNE • ZS-X SMART GRID BASKET', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">LOT AWAL DASAR</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${s.baseLot}" required />
          </div>
          <div>
            <label class="field-label">MULTIPLIER LOT</label>
            <input type="number" step="0.05" min="1.0" max="3.0" class="input-dark" name="lotMultiplier" value="${s.lotMultiplier}" required />
          </div>
          <div>
            <label class="field-label">GRID STEP (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="gridStepPips" value="${s.gridStepPips}" required />
          </div>
          <div>
            <label class="field-label">BASKET TARGET (${currency})</label>
            <input type="number" step="0.5" min="0.1" class="input-dark" name="basketTargetUSC" value="${s.basketTargetUSC}" required />
          </div>
          <div>
            <label class="field-label">MAX LAYER / SISI</label>
            <input type="number" step="1" min="1" max="30" class="input-dark" name="maxLayersPerSide" value="${s.maxLayersPerSide}" required />
          </div>
          <div>
            <label class="field-label">FILTER SPREAD MAX (PTS)</label>
            <input type="number" step="10" min="0" max="5000" class="input-dark" name="sgMaxSpreadPoints" value="${s.maxSpreadPoints}" required />
          </div>
          <div>
            <label class="field-label">SALDO / STEP +0.01 (${currency})</label>
            <input type="number" step="100" min="100" class="input-dark" name="balancePerStepUSC" value="${s.balancePerStepUSC}" required />
          </div>
          <div>
            <label class="field-label">BATAS LOT AWAL MAX</label>
            <input type="number" step="0.01" min="0.01" max="10" class="input-dark" name="maxStartLot" value="${s.maxStartLot}" required />
          </div>
          <div>
            <label class="field-label">MAX LOT / ORDER</label>
            <input type="number" step="0.1" min="0.01" max="50" class="input-dark" name="maxLot" value="${s.maxLot}" required />
          </div>
          <div>
            <label class="field-label">CUT LOSS BASKET (0=OFF)</label>
            <input type="number" step="50" min="0" class="input-dark" name="basketCutLossUSC" value="${s.basketCutLossUSC}" required />
          </div>
          <div>
            <label class="field-label">COOLDOWN BASKET (DTK)</label>
            <input type="number" step="1" min="0" max="300" class="input-dark" name="cooldownSec" value="${s.cooldownSec}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD GLOBAL (PTS)</label>
            <input type="number" step="1" min="0" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
        </div>
        <label class="toggle-row">
          <span>Auto-Compounding Konservatif (Jaga Lot Awal 0.01–${s.maxStartLot})</span>
          <input type="checkbox" name="autoCompoundEnabled" ${s.autoCompoundEnabled ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Dual-Side (Keranjang BUY &amp; SELL Bersamaan)</span>
          <input type="checkbox" name="dualSideEnabled" ${s.dualSideEnabled ? 'checked' : ''} />
        </label>
        <p class="helper-note">
          <strong>Kurva Lot 6 Layer:</strong> ${lotCurve} (Step ${s.gridStepPips} pips = ${(s.gridStepPips * 0.1).toFixed(2)} Gold).<br/>
          <strong>Basket Close Money:</strong> tutup serentak semua tiket per keranjang saat net profit &ge; <strong>+${s.basketTargetUSC} ${currency}</strong> (tanpa tiket tertinggal saat spread melebar). Filter Spread menahan layer baru saat rollover/news.
        </p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const f = new FormData(ev.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_SMART_GRID: {
              baseLot: Number(f.get('baseLot')),
              lotMultiplier: Number(f.get('lotMultiplier')),
              gridStepPips: Number(f.get('gridStepPips')),
              maxLayersPerSide: Number(f.get('maxLayersPerSide')),
              maxLot: Number(f.get('maxLot')),
              basketTargetUSC: Number(f.get('basketTargetUSC')),
              basketCutLossUSC: Number(f.get('basketCutLossUSC')),
              autoCompoundEnabled: Boolean(f.get('autoCompoundEnabled')),
              balancePerStepUSC: Number(f.get('balancePerStepUSC')),
              maxStartLot: Number(f.get('maxStartLot')),
              maxSpreadPoints: Number(f.get('sgMaxSpreadPoints')),
              dualSideEnabled: Boolean(f.get('dualSideEnabled')),
              cooldownSec: Number(f.get('cooldownSec'))
            }
          }
        }, 'Parameter Smart Grid Basket diperbarui!');
        closeModal();
      };
    });
  } else if (activeModId === 'MOD_GRID_LIMIT') {
    const gl = cfg.params.MOD_GRID_LIMIT;
    const currency = currentState.telemetry?.accountCurrency || 'USC';
    openModal('TUNE • ZS-X GRID LIMIT SCALPER', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">BASE LOT</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${gl.baseLot}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD (PTS)</label>
            <input type="number" step="1" min="0" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
          <div>
            <label class="field-label">GRID STEP (USD)</label>
            <input type="number" step="0.05" min="0.1" class="input-dark" name="gridStepUSD" value="${gl.gridStepUSD}" required />
          </div>
          <div>
            <label class="field-label">TP PER LEVEL (USD)</label>
            <input type="number" step="0.05" min="0.1" class="input-dark" name="takeProfitUSD" value="${gl.takeProfitUSD}" required />
          </div>
          <div>
            <label class="field-label">HARD SL / TIKET (USD, 0=OFF)</label>
            <input type="number" step="1" min="0" max="500" class="input-dark" name="stopLossUSD" value="${gl.stopLossUSD}" required />
          </div>
          <div>
            <label class="field-label">CUT LOSS PER SISI (${currency})</label>
            <input type="number" step="50" min="0" class="input-dark" name="sideCutLossUSC" value="${gl.sideCutLossUSC}" required />
          </div>
          <div>
            <label class="field-label">BASKET TP PER SISI (${currency})</label>
            <input type="number" step="1" min="0" class="input-dark" name="sideBasketTpUSC" value="${gl.sideBasketTpUSC}" required />
          </div>
          <div>
            <label class="field-label">COOLDOWN CUT SISI (DTK)</label>
            <input type="number" step="1" min="0" max="300" class="input-dark" name="cutCooldownSec" value="${gl.cutCooldownSec}" required />
          </div>
          <div>
            <label class="field-label">ANTREAN PENDING / SISI</label>
            <input type="number" step="1" min="1" max="25" class="input-dark" name="pendingLevels" value="${gl.pendingLevels}" required />
          </div>
          <div>
            <label class="field-label">MAX OPEN / SISI</label>
            <input type="number" step="1" min="1" max="100" class="input-dark" name="maxOpenPerSide" value="${gl.maxOpenPerSide}" required />
          </div>
        </div>
        <label class="toggle-row">
          <span>Aktifkan Auto-Trim (Potong Layer Terjauh)</span>
          <input type="checkbox" name="autoTrimEnabled" ${gl.autoTrimEnabled ? 'checked' : ''} />
        </label>
        <div class="form-grid-2">
          <div>
            <label class="field-label">MULAI TRIM &gt;= LAYER</label>
            <input type="number" step="1" min="2" max="50" class="input-dark" name="autoTrimMinLayers" value="${gl.autoTrimMinLayers}" required />
          </div>
          <div>
            <label class="field-label">BUFFER SURPLUS (${currency})</label>
            <input type="number" step="0.5" min="0" class="input-dark" name="autoTrimBufferUSC" value="${gl.autoTrimBufferUSC}" required />
          </div>
        </div>
        <p class="helper-note">
          <strong>Proteksi 3 Lapis:</strong> Hard SL <strong>${gl.stopLossUSD > 0 ? gl.stopLossUSD + ' USD' : 'OFF'}</strong> per tiket, <strong>Cut Loss Per Sisi -${gl.sideCutLossUSC} ${currency}</strong> (tutup sisi minus saja, sisi lawan tetap panen), dan <strong>Basket TP +${gl.sideBasketTpUSC} ${currency}</strong> (tutup serentak &ge;2 layer net profit). Isi <code>0</code> untuk mematikan fitur tertentu.
        </p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const f = new FormData(ev.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_GRID_LIMIT: {
              baseLot: Number(f.get('baseLot')),
              gridStepUSD: Number(f.get('gridStepUSD')),
              takeProfitUSD: Number(f.get('takeProfitUSD')),
              stopLossUSD: Number(f.get('stopLossUSD')),
              pendingLevels: Number(f.get('pendingLevels')),
              maxOpenPerSide: Number(f.get('maxOpenPerSide')),
              autoTrimEnabled: Boolean(f.get('autoTrimEnabled')),
              autoTrimMinLayers: Number(f.get('autoTrimMinLayers')),
              autoTrimBufferUSC: Number(f.get('autoTrimBufferUSC')),
              sideCutLossUSC: Number(f.get('sideCutLossUSC')),
              sideBasketTpUSC: Number(f.get('sideBasketTpUSC')),
              cutCooldownSec: Number(f.get('cutCooldownSec'))
            }
          }
        }, 'Parameter Grid Limit Scalper diperbarui!');
        closeModal();
      };
    });
  } else if (activeModId === 'MOD_VWAP_SCALP') {
    const vw = cfg.params.MOD_VWAP_SCALP;
    openModal('TUNE • ZS-X GOLD VWAP SCALP', `
      <form id="tune-form" class="modal-body">
        <label class="toggle-row">
          <span>Auto-Lot Risk % Equity (OFF = pakai Lot Tetap)</span>
          <input type="checkbox" name="useRiskPercent" ${vw.useRiskPercent ? 'checked' : ''} />
        </label>
        <div class="form-grid-2">
          <div>
            <label class="field-label">RISK % PER SINYAL</label>
            <input type="number" step="0.05" min="0.05" max="10" class="input-dark" name="riskPct" value="${vw.riskPct}" required />
          </div>
          <div>
            <label class="field-label">LOT TETAP (JIKA RISK OFF)</label>
            <input type="number" step="0.01" min="0.01" max="50" class="input-dark" name="baseLot" value="${vw.baseLot}" required />
          </div>
          <div>
            <label class="field-label">BATAS LOT MAKSIMAL</label>
            <input type="number" step="0.1" min="0.01" max="50" class="input-dark" name="maxLot" value="${vw.maxLot}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD GLOBAL (PTS)</label>
            <input type="number" step="10" min="0" max="5000" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
          <div>
            <label class="field-label">TF EKSEKUSI</label>
            <select class="select-dark" name="execTimeframeMin">
              ${[1, 5, 15, 30, 60].map((tf) => `<option value="${tf}" ${vw.execTimeframeMin === tf ? 'selected' : ''}>${tf >= 60 ? 'H' + (tf / 60) : 'M' + tf}</option>`).join('')}
            </select>
          </div>
          <div>
            <label class="field-label">TF BIAS HTF</label>
            <select class="select-dark" name="htfMinutes">
              ${[15, 30, 60, 240].map((tf) => `<option value="${tf}" ${vw.htfMinutes === tf ? 'selected' : ''}>${tf >= 60 ? 'H' + (tf / 60) : 'M' + tf}</option>`).join('')}
            </select>
          </div>
          <div>
            <label class="field-label">HTF EMA FAST</label>
            <input type="number" step="1" min="2" max="300" class="input-dark" name="htfEmaFast" value="${vw.htfEmaFast}" required />
          </div>
          <div>
            <label class="field-label">HTF EMA SLOW</label>
            <input type="number" step="1" min="3" max="500" class="input-dark" name="htfEmaSlow" value="${vw.htfEmaSlow}" required />
          </div>
          <div>
            <label class="field-label">M5 EMA FAST</label>
            <input type="number" step="1" min="2" max="200" class="input-dark" name="emaFast" value="${vw.emaFast}" required />
          </div>
          <div>
            <label class="field-label">M5 EMA SLOW</label>
            <input type="number" step="1" min="3" max="300" class="input-dark" name="emaSlow" value="${vw.emaSlow}" required />
          </div>
          <div>
            <label class="field-label">RSI LENGTH</label>
            <input type="number" step="1" min="2" max="100" class="input-dark" name="rsiLength" value="${vw.rsiLength}" required />
          </div>
          <div>
            <label class="field-label">ATR LENGTH</label>
            <input type="number" step="1" min="2" max="100" class="input-dark" name="atrLength" value="${vw.atrLength}" required />
          </div>
          <div>
            <label class="field-label">RSI BUY CROSS (&ge;)</label>
            <input type="number" step="1" min="10" max="90" class="input-dark" name="rsiBuyLevel" value="${vw.rsiBuyLevel}" required />
          </div>
          <div>
            <label class="field-label">RSI SELL CROSS (&le;)</label>
            <input type="number" step="1" min="10" max="90" class="input-dark" name="rsiSellLevel" value="${vw.rsiSellLevel}" required />
          </div>
          <div>
            <label class="field-label">SL = ATR &times;</label>
            <input type="number" step="0.1" min="0.3" max="10" class="input-dark" name="slAtrMult" value="${vw.slAtrMult}" required />
          </div>
          <div>
            <label class="field-label">TP1 = SL &times; (50% LOT)</label>
            <input type="number" step="0.1" min="0.3" max="10" class="input-dark" name="tp1R" value="${vw.tp1R}" required />
          </div>
          <div>
            <label class="field-label">TP2 = SL &times; (SISA 50%)</label>
            <input type="number" step="0.1" min="0.5" max="20" class="input-dark" name="tp2R" value="${vw.tp2R}" required />
          </div>
          <div>
            <label class="field-label">VWAP MULAI (JAM GMT)</label>
            <input type="number" step="1" min="0" max="23" class="input-dark" name="vwapStartHourGMT" value="${vw.vwapStartHourGMT}" required />
          </div>
          <div>
            <label class="field-label">VWAP SELESAI (JAM GMT)</label>
            <input type="number" step="1" min="0" max="23" class="input-dark" name="vwapEndHourGMT" value="${vw.vwapEndHourGMT}" required />
          </div>
          <div>
            <label class="field-label">SESI ENTRY MULAI (GMT)</label>
            <input type="number" step="1" min="0" max="23" class="input-dark" name="sessStartHourGMT" value="${vw.sessStartHourGMT}" required />
          </div>
          <div>
            <label class="field-label">SESI ENTRY SELESAI (GMT)</label>
            <input type="number" step="1" min="0" max="23" class="input-dark" name="sessEndHourGMT" value="${vw.sessEndHourGMT}" required />
          </div>
        </div>
        <label class="toggle-row">
          <span>Wajib Bias HTF (EMA ${vw.htfEmaFast}/${vw.htfEmaSlow})</span>
          <input type="checkbox" name="useHtfBias" ${vw.useHtfBias ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Wajib Zona VWAP &plusmn;1 SD (Buy &le;-1SD, Sell &ge;+1SD)</span>
          <input type="checkbox" name="useVwapZone" ${vw.useVwapZone ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Wajib Filter EMA M5 (${vw.emaFast}/${vw.emaSlow})</span>
          <input type="checkbox" name="useEmaFilter" ${vw.useEmaFilter ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Wajib Filter FVG (Ekstra Selektif)</span>
          <input type="checkbox" name="useFvgFilter" ${vw.useFvgFilter ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Trailing Stop (0.5&times; ATR) + Breakeven Setelah TP1</span>
          <input type="checkbox" name="useTrailing" ${vw.useTrailing ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Filter Sesi London + NY (${vw.sessStartHourGMT}:00–${vw.sessEndHourGMT}:00 GMT)</span>
          <input type="checkbox" name="useSessionFilter" ${vw.useSessionFilter ? 'checked' : ''} />
        </label>
        <p class="helper-note">
          <strong>Konversi Penuh Ea_Super_cuan:</strong> 1 sinyal masuk <strong>2 order split 50/50</strong> (TP1 <strong>${vw.tp1R}R</strong> &amp; TP2 <strong>${vw.tp2R}R</strong> + Trailing). Jam <code>07–20 GMT</code> = <strong>14:00–03:00 WIB</strong>. Max Spread memakai filter global Exness (<code>${cfg.maxSpreadPoints} pts</code>).
        </p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const f = new FormData(ev.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_VWAP_SCALP: {
              useRiskPercent: Boolean(f.get('useRiskPercent')),
              riskPct: Number(f.get('riskPct')),
              baseLot: Number(f.get('baseLot')),
              maxLot: Number(f.get('maxLot')),
              execTimeframeMin: Number(f.get('execTimeframeMin')),
              htfMinutes: Number(f.get('htfMinutes')),
              htfEmaFast: Number(f.get('htfEmaFast')),
              htfEmaSlow: Number(f.get('htfEmaSlow')),
              useHtfBias: Boolean(f.get('useHtfBias')),
              useVwapZone: Boolean(f.get('useVwapZone')),
              vwapStartHourGMT: Number(f.get('vwapStartHourGMT')),
              vwapEndHourGMT: Number(f.get('vwapEndHourGMT')),
              rsiLength: Number(f.get('rsiLength')),
              rsiBuyLevel: Number(f.get('rsiBuyLevel')),
              rsiSellLevel: Number(f.get('rsiSellLevel')),
              emaFast: Number(f.get('emaFast')),
              emaSlow: Number(f.get('emaSlow')),
              useEmaFilter: Boolean(f.get('useEmaFilter')),
              useFvgFilter: Boolean(f.get('useFvgFilter')),
              atrLength: Number(f.get('atrLength')),
              slAtrMult: Number(f.get('slAtrMult')),
              tp1R: Number(f.get('tp1R')),
              tp2R: Number(f.get('tp2R')),
              useTrailing: Boolean(f.get('useTrailing')),
              useSessionFilter: Boolean(f.get('useSessionFilter')),
              sessStartHourGMT: Number(f.get('sessStartHourGMT')),
              sessEndHourGMT: Number(f.get('sessEndHourGMT'))
            }
          }
        }, 'Parameter Gold VWAP Scalp M5 diperbarui!');
        closeModal();
      };
    });
  } else if (activeModId === 'MOD_RSI_MARTI') {
    const rm = cfg.params.MOD_RSI_MARTI;
    const currency = currentState.telemetry?.accountCurrency || 'USC';
    const lotCurve = formatSmartGridCurve(rm.baseLot, rm.lotMultiplier, 6);
    openModal('TUNE • ZS-X RSI MARTI', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">LOT AWAL (LAYER 1)</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${rm.baseLot}" required />
          </div>
          <div>
            <label class="field-label">MULTIPLIER MARTI</label>
            <input type="number" step="0.05" min="1.0" max="3.0" class="input-dark" name="lotMultiplier" value="${rm.lotMultiplier}" required />
          </div>
          <div>
            <label class="field-label">MAX LOT / ORDER</label>
            <input type="number" step="0.1" min="0.01" max="50" class="input-dark" name="maxLot" value="${rm.maxLot}" required />
          </div>
          <div>
            <label class="field-label">TIMEFRAME RSI</label>
            <select class="select-dark" name="timeframeMinutes">
              ${[1, 5, 15, 30, 60].map((tf) => `<option value="${tf}" ${rm.timeframeMinutes === tf ? 'selected' : ''}>${tf >= 60 ? 'H' + (tf / 60) : 'M' + tf}</option>`).join('')}
            </select>
          </div>
          <div>
            <label class="field-label">PERIODE RSI</label>
            <input type="number" step="1" min="2" max="100" class="input-dark" name="rsiPeriod" value="${rm.rsiPeriod}" required />
          </div>
          <div>
            <label class="field-label">STEP MARTI (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="stepPips" value="${rm.stepPips}" required />
          </div>
          <div>
            <label class="field-label">RSI BUY (&le; OVERSOLD)</label>
            <input type="number" step="1" min="5" max="49" class="input-dark" name="rsiOversold" value="${rm.rsiOversold}" required />
          </div>
          <div>
            <label class="field-label">RSI SELL (&ge; OVERBOUGHT)</label>
            <input type="number" step="1" min="51" max="95" class="input-dark" name="rsiOverbought" value="${rm.rsiOverbought}" required />
          </div>
          <div>
            <label class="field-label">MAX LAYER / SISI</label>
            <input type="number" step="1" min="1" max="25" class="input-dark" name="maxLayersPerSide" value="${rm.maxLayersPerSide}" required />
          </div>
          <div>
            <label class="field-label">BASKET TP (${currency})</label>
            <input type="number" step="1" min="0.1" class="input-dark" name="basketTpMoney" value="${rm.basketTpMoney}" required />
          </div>
          <div>
            <label class="field-label">CUT LOSS SISI (${currency})</label>
            <input type="number" step="50" min="0" class="input-dark" name="sideCutLossMoney" value="${rm.sideCutLossMoney}" required />
          </div>
          <div>
            <label class="field-label">COOLDOWN (DTK)</label>
            <input type="number" step="1" min="0" max="300" class="input-dark" name="cooldownSec" value="${rm.cooldownSec}" required />
          </div>
        </div>
        <div>
          <label class="field-label">MAX SPREAD GLOBAL (PTS)</label>
          <input type="number" step="10" min="0" max="5000" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
        </div>
        <p class="helper-note">
          <strong>Kurva Lot 6 Layer:</strong> ${lotCurve}. Entry BUY saat RSI &le; <strong>${rm.rsiOversold}</strong>, SELL saat RSI &ge; <strong>${rm.rsiOverbought}</strong>. Sesuaikan Basket TP &amp; Cut Sisi dengan mata uang akun (<strong>${currency}</strong>).
        </p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const f = new FormData(ev.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_RSI_MARTI: {
              baseLot: Number(f.get('baseLot')),
              lotMultiplier: Number(f.get('lotMultiplier')),
              maxLot: Number(f.get('maxLot')),
              timeframeMinutes: Number(f.get('timeframeMinutes')),
              rsiPeriod: Number(f.get('rsiPeriod')),
              rsiOversold: Number(f.get('rsiOversold')),
              rsiOverbought: Number(f.get('rsiOverbought')),
              stepPips: Number(f.get('stepPips')),
              maxLayersPerSide: Number(f.get('maxLayersPerSide')),
              basketTpMoney: Number(f.get('basketTpMoney')),
              sideCutLossMoney: Number(f.get('sideCutLossMoney')),
              cooldownSec: Number(f.get('cooldownSec'))
            }
          }
        }, 'Parameter ZS-X RSI MARTI diperbarui!');
        closeModal();
      };
    });
  } else if (activeModId === 'MOD_TEPOS') {
    const tp = cfg.params.MOD_TEPOS;
    openModal('TUNE • ZS-X TEPOS', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">LOT FLAT (NO MARTI)</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${tp.baseLot}" required />
          </div>
          <div>
            <label class="field-label">TIMEFRAME BB</label>
            <select class="select-dark" name="timeframeMinutes">
              ${[1, 5, 15, 30, 60].map((tf) => `<option value="${tf}" ${tp.timeframeMinutes === tf ? 'selected' : ''}>${tf >= 60 ? 'H' + (tf / 60) : 'M' + tf}</option>`).join('')}
            </select>
          </div>
          <div>
            <label class="field-label">PERIODE BOLLINGER</label>
            <input type="number" step="1" min="5" max="200" class="input-dark" name="bbPeriod" value="${tp.bbPeriod}" required />
          </div>
          <div>
            <label class="field-label">DEVIASI BB</label>
            <input type="number" step="0.1" min="0.5" max="5" class="input-dark" name="bbDeviation" value="${tp.bbDeviation}" required />
          </div>
          <div>
            <label class="field-label">TP TIPIS (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="tpPips" value="${tp.tpPips}" required />
          </div>
          <div>
            <label class="field-label">HARD SL KETAT (PIPS, 0=OFF)</label>
            <input type="number" step="1" min="0" max="500" class="input-dark" name="slPips" value="${tp.slPips}" required />
          </div>
          <div>
            <label class="field-label">BREAKEVEN TRIGGER (PIPS)</label>
            <input type="number" step="1" min="0" max="500" class="input-dark" name="trailTriggerPips" value="${tp.trailTriggerPips}" required />
          </div>
          <div>
            <label class="field-label">MAX POSISI / SISI</label>
            <input type="number" step="1" min="1" max="10" class="input-dark" name="maxOpenPerSide" value="${tp.maxOpenPerSide}" required />
          </div>
          <div>
            <label class="field-label">JARAK MIN ENTRY (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="minStepPips" value="${tp.minStepPips}" required />
          </div>
          <div>
            <label class="field-label">COOLDOWN ENTRY (DTK)</label>
            <input type="number" step="1" min="0" max="300" class="input-dark" name="cooldownSec" value="${tp.cooldownSec}" required />
          </div>
        </div>
        <div>
          <label class="field-label">MAX SPREAD GLOBAL (PTS)</label>
          <input type="number" step="10" min="0" max="5000" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
        </div>
        <p class="helper-note">
          <strong>Scalper Tipis Tanpa Martingale:</strong> entry pantulan Lower/Upper Bollinger Band dengan <strong>Lot Flat ${tp.baseLot}</strong>, Hard TP <strong>${tp.tpPips} pips</strong>, Hard SL <strong>${tp.slPips} pips</strong>, dan otomatis geser SL ke Breakeven setelah profit <strong>+${tp.trailTriggerPips} pips</strong>.
        </p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const f = new FormData(ev.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_TEPOS: {
              baseLot: Number(f.get('baseLot')),
              timeframeMinutes: Number(f.get('timeframeMinutes')),
              bbPeriod: Number(f.get('bbPeriod')),
              bbDeviation: Number(f.get('bbDeviation')),
              tpPips: Number(f.get('tpPips')),
              slPips: Number(f.get('slPips')),
              trailTriggerPips: Number(f.get('trailTriggerPips')),
              maxOpenPerSide: Number(f.get('maxOpenPerSide')),
              minStepPips: Number(f.get('minStepPips')),
              cooldownSec: Number(f.get('cooldownSec'))
            }
          }
        }, 'Parameter ZS-X TEPOS diperbarui!');
        closeModal();
      };
    });
  } else if (activeModId === 'MOD_GILINGAN') {
    const g = cfg.params.MOD_GILINGAN;
    const currency = currentState.telemetry?.accountCurrency || 'USC';
    openModal('TUNE • ZS-X GILINGAN', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">LOT AWAL / SISI</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${g.baseLot}" required />
          </div>
          <div>
            <label class="field-label">MULTIPLIER (1.0=FLAT)</label>
            <input type="number" step="0.05" min="1.0" max="3.0" class="input-dark" name="lotMultiplier" value="${g.lotMultiplier}" required />
          </div>
          <div>
            <label class="field-label">MAX LOT / ORDER</label>
            <input type="number" step="0.1" min="0.01" max="50" class="input-dark" name="maxLot" value="${g.maxLot}" required />
          </div>
          <div>
            <label class="field-label">STEP LAYER (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="stepPips" value="${g.stepPips}" required />
          </div>
          <div>
            <label class="field-label">TP CEPAT / TIKET (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="tpPips" value="${g.tpPips}" required />
          </div>
          <div>
            <label class="field-label">MAX LAYER / SISI</label>
            <input type="number" step="1" min="1" max="30" class="input-dark" name="maxLayersPerSide" value="${g.maxLayersPerSide}" required />
          </div>
          <div>
            <label class="field-label">BASKET TP &ge;2L (${currency})</label>
            <input type="number" step="1" min="0" class="input-dark" name="basketTpMoney" value="${g.basketTpMoney}" required />
          </div>
          <div>
            <label class="field-label">CUT LOSS SISI (${currency})</label>
            <input type="number" step="50" min="0" class="input-dark" name="sideCutLossMoney" value="${g.sideCutLossMoney}" required />
          </div>
          <div>
            <label class="field-label">COOLDOWN (DTK)</label>
            <input type="number" step="1" min="0" max="300" class="input-dark" name="cooldownSec" value="${g.cooldownSec}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD GLOBAL (PTS)</label>
            <input type="number" step="10" min="0" max="5000" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
        </div>
        <label class="toggle-row">
          <span>Giling 2 Arah (BUY &amp; SELL Bersamaan; OFF = Searah EMA)</span>
          <input type="checkbox" name="dualSide" ${g.dualSide ? 'checked' : ''} />
        </label>
        <p class="helper-note">
          <strong>Mesin Gilingan:</strong> buka BUY &amp; SELL instan dengan TP cepat <strong>${g.tpPips} pips</strong> (begitu TP langsung buka lagi). Sesuaikan Basket TP &amp; Cut Sisi dengan mata uang akun (<strong>${currency}</strong>).
        </p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const f = new FormData(ev.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_GILINGAN: {
              baseLot: Number(f.get('baseLot')),
              lotMultiplier: Number(f.get('lotMultiplier')),
              maxLot: Number(f.get('maxLot')),
              stepPips: Number(f.get('stepPips')),
              tpPips: Number(f.get('tpPips')),
              maxLayersPerSide: Number(f.get('maxLayersPerSide')),
              basketTpMoney: Number(f.get('basketTpMoney')),
              sideCutLossMoney: Number(f.get('sideCutLossMoney')),
              dualSide: Boolean(f.get('dualSide')),
              cooldownSec: Number(f.get('cooldownSec'))
            }
          }
        }, 'Parameter ZS-X GILINGAN diperbarui!');
        closeModal();
      };
    });
  } else if (activeModId === 'MOD_BINGUNG') {
    const b = cfg.params.MOD_BINGUNG;
    const currency = currentState.telemetry?.accountCurrency || 'USC';
    openModal('TUNE • ZS-X BINGUNG', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">LOT AWAL (STEP 1)</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${b.baseLot}" required />
          </div>
          <div>
            <label class="field-label">PENGALI HEDGE / RECOVERY</label>
            <input type="number" step="0.05" min="1.1" max="3.0" class="input-dark" name="recoveryMult" value="${b.recoveryMult}" required />
          </div>
          <div>
            <label class="field-label">MAX LOT / ORDER</label>
            <input type="number" step="0.1" min="0.01" max="50" class="input-dark" name="maxLot" value="${b.maxLot}" required />
          </div>
          <div>
            <label class="field-label">LEBAR ZONA HEDGE (PIPS)</label>
            <input type="number" step="1" min="2" max="500" class="input-dark" name="zonePips" value="${b.zonePips}" required />
          </div>
          <div>
            <label class="field-label">TP STEP 1 (PIPS, 0=UANG)</label>
            <input type="number" step="1" min="0" max="500" class="input-dark" name="tpPips" value="${b.tpPips}" required />
          </div>
          <div>
            <label class="field-label">TARGET RECOVERY (${currency})</label>
            <input type="number" step="1" min="0.1" class="input-dark" name="targetMoney" value="${b.targetMoney}" required />
          </div>
          <div>
            <label class="field-label">MAX STEP BOLAK-BALIK</label>
            <input type="number" step="1" min="2" max="12" class="input-dark" name="maxRecoverySteps" value="${b.maxRecoverySteps}" required />
          </div>
          <div>
            <label class="field-label">CUT LOSS SIKLUS (${currency})</label>
            <input type="number" step="50" min="0" class="input-dark" name="maxCycleLossMoney" value="${b.maxCycleLossMoney}" required />
          </div>
          <div>
            <label class="field-label">EMA M5 ARAH STEP 1</label>
            <input type="number" step="1" min="2" max="200" class="input-dark" name="emaPeriod" value="${b.emaPeriod}" required />
          </div>
          <div>
            <label class="field-label">COOLDOWN SIKLUS (DTK)</label>
            <input type="number" step="1" min="0" max="300" class="input-dark" name="cooldownSec" value="${b.cooldownSec}" required />
          </div>
        </div>
        <div>
          <label class="field-label">MAX SPREAD GLOBAL (PTS)</label>
          <input type="number" step="10" min="0" max="5000" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
        </div>
        <p class="helper-note">
          <strong>Hedging &amp; Zone Recovery:</strong> buka Step 1 searah EMA(${b.emaPeriod}); jika harga berbalik <strong>${b.zonePips} pips</strong>, otomatis buka posisi lawan <strong>x${b.recoveryMult}</strong> sampai gabungan net profit &ge; <strong>+${b.targetMoney} ${currency}</strong> -> tutup semua serentak (dibatasi maksimal ${b.maxRecoverySteps} step &amp; Cut Loss -${b.maxCycleLossMoney} ${currency}).
        </p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const f = new FormData(ev.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_BINGUNG: {
              baseLot: Number(f.get('baseLot')),
              recoveryMult: Number(f.get('recoveryMult')),
              maxLot: Number(f.get('maxLot')),
              zonePips: Number(f.get('zonePips')),
              tpPips: Number(f.get('tpPips')),
              targetMoney: Number(f.get('targetMoney')),
              maxRecoverySteps: Number(f.get('maxRecoverySteps')),
              maxCycleLossMoney: Number(f.get('maxCycleLossMoney')),
              emaPeriod: Number(f.get('emaPeriod')),
              cooldownSec: Number(f.get('cooldownSec'))
            }
          }
        }, 'Parameter ZS-X BINGUNG diperbarui!');
        closeModal();
      };
    });
  } else {
    const e = cfg.params.MOD_EMA_SCALPER;
    const currency = currentState.telemetry?.accountCurrency || 'USC';
    openModal('TUNE • ZS-X EMA SCALPER', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">BASE LOT</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${e.baseLot}" required />
          </div>
          <div>
            <label class="field-label">TIMEFRAME EMA</label>
            <select class="select-dark" name="timeframeMinutes">
              ${[1, 5, 15, 30, 60, 240].map((tf) => `<option value="${tf}" ${e.timeframeMinutes === tf ? 'selected' : ''}>${tf >= 60 ? 'H' + (tf / 60) : 'M' + tf}</option>`).join('')}
            </select>
          </div>
          <div>
            <label class="field-label">PERIODE EMA</label>
            <input type="number" step="1" min="2" max="500" class="input-dark" name="emaPeriod" value="${e.emaPeriod}" required />
          </div>
          <div>
            <label class="field-label">TP NORMAL 1-2 LAYER (PIPS)</label>
            <input type="number" step="0.5" min="0.5" max="500" class="input-dark" name="tpPips" value="${e.tpPips}" required />
          </div>
          <div>
            <label class="field-label">TP DI LAYER KE-3 (PIPS)</label>
            <input type="number" step="1" min="0" max="500" class="input-dark" name="layer3TpPips" value="${e.layer3TpPips}" required />
          </div>
          <div>
            <label class="field-label">JARAK TAMBAH LAYER (PIPS)</label>
            <input type="number" step="1" min="1" max="500" class="input-dark" name="layerStepPips" value="${e.layerStepPips}" required />
          </div>
          <div>
            <label class="field-label">TARGET PROFIT TOTAL (${currency})</label>
            <input type="number" step="100" min="0" class="input-dark" name="maxFloatingProfit" value="${e.maxFloatingProfit}" required />
          </div>
          <div>
            <label class="field-label">CUT LOSS TOTAL (${currency})</label>
            <input type="number" step="50" min="0" class="input-dark" name="maxFloatingLoss" value="${e.maxFloatingLoss}" required />
          </div>
          <div>
            <label class="field-label">CUT SISI TERJAUH (${currency})</label>
            <input type="number" step="10" min="0" class="input-dark" name="maxSingleLoss" value="${e.maxSingleLoss}" required />
          </div>
          <div>
            <label class="field-label">MAX LAYER / SISI</label>
            <input type="number" step="1" min="1" max="50" class="input-dark" name="maxOpenPerSide" value="${e.maxOpenPerSide}" required />
          </div>
          <div>
            <label class="field-label">NET PROFIT BASKET 2L (${currency})</label>
            <input type="number" step="0.1" min="0.05" class="input-dark" name="basketProfitUSC" value="${e.basketProfitUSC}" required />
          </div>
          <div>
            <label class="field-label">COOLDOWN CUT/TP (DTK)</label>
            <input type="number" step="1" min="1" max="300" class="input-dark" name="cooldownSec" value="${e.cooldownSec}" required />
          </div>
        </div>
        <div>
          <label class="field-label">MAX SPREAD GLOBAL (PTS)</label>
          <input type="number" step="1" min="0" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
        </div>
        <label class="toggle-row">
          <span>Basket Exit Saat 2 Layer Net Profit</span>
          <input type="checkbox" name="basketExitEnabled" ${e.basketExitEnabled ? 'checked' : ''} />
        </label>
        <p class="helper-note">
          <strong>1–2 Layer:</strong> TP <strong>${e.tpPips} pips</strong> / Basket Exit. <strong>&ge;3 Layer Terbuka:</strong> semua posisi sisi tsb otomatis diset TP <strong>${e.layer3TpPips} pips dari entry Layer ke-3</strong>.<br/>
          <strong>Proteksi Uang:</strong> Profit &ge; <strong>+${e.maxFloatingProfit} ${currency}</strong> atau Rugi &le; <strong>-${e.maxFloatingLoss} ${currency}</strong> langsung tutup semua posisi (0 = OFF). Entry terjauh minus <strong>-${e.maxSingleLoss} ${currency}</strong> tutup semua posisi sisi itu saja.
        </p>
        <div class="modal-actions">
          <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
          <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
        </div>
      </form>
    `, (body) => {
      body.querySelector('#m-cancel').onclick = closeModal;
      body.querySelector('#tune-form').onsubmit = async (ev) => {
        ev.preventDefault();
        const f = new FormData(ev.target);
        await patchConfig({
          maxSpreadPoints: Number(f.get('maxSpreadPoints')),
          params: {
            MOD_EMA_SCALPER: {
              baseLot: Number(f.get('baseLot')),
              timeframeMinutes: Number(f.get('timeframeMinutes')),
              emaPeriod: Number(f.get('emaPeriod')),
              tpPips: Number(f.get('tpPips')),
              layer3TpPips: Number(f.get('layer3TpPips')),
              layerStepPips: Number(f.get('layerStepPips')),
              maxOpenPerSide: Number(f.get('maxOpenPerSide')),
              maxSingleLoss: Number(f.get('maxSingleLoss')),
              maxFloatingProfit: Number(f.get('maxFloatingProfit')),
              maxFloatingLoss: Number(f.get('maxFloatingLoss')),
              basketExitEnabled: Boolean(f.get('basketExitEnabled')),
              basketProfitUSC: Number(f.get('basketProfitUSC')),
              cooldownSec: Number(f.get('cooldownSec'))
            }
          }
        }, 'Parameter EMA Scalper diperbarui!');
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
