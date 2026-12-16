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
  if (modId === 'MOD_GRID_SCALPER') {
    const g = cfg.params.MOD_GRID_SCALPER;
    return `Lot ${g.baseLot} • Step ${g.gridStepUSD} USD • TP ${g.takeProfitUSD} USD • Trim ${g.autoTrimEnabled ? 'ON' : 'OFF'}`;
  }
  if (modId === 'MOD_RSI_AVERAGING') {
    const r = cfg.params.MOD_RSI_AVERAGING;
    return `Lot ${r.baseLot} • M${r.timeframeMinutes} RSI(${r.rsiPeriod}) • Mult ${r.lotMultiplier}x • Basket ${r.basketTpUSD} USD`;
  }
  if (modId === 'MOD_TREND_BREAKOUT') {
    const t = cfg.params.MOD_TREND_BREAKOUT;
    return `Lot ${t.baseLot} • M${t.timeframeMinutes} Donchian(${t.lookbackBars}) • SL ${t.minSlUSD} USD • RR 1:${t.rrRatio}`;
  }
  if (modId === 'MOD_RECOVERY_HEDGE') {
    const rec = cfg.params.MOD_RECOVERY_HEDGE;
    return `Hedge ${Math.round(rec.hedgeRatio * 100)}% • TP ${rec.hedgeTpUSD} USD • SL ${rec.hedgeSlUSD > 0 ? rec.hedgeSlUSD + ' USD' : 'Lock'} • Exit +${rec.basketExitProfit}`;
  }
  const fp = cfg.params.MOD_FOUR_PART_BOX;
  return `Lot ${fp.baseLot} (x${fp.lotMultiplier}) • Entry ${fp.entryStartTime}–${fp.entryEndTime} UTC+${fp.utcOffsetHours} • L2 -${fp.layer2LossUSC} / L3 -${fp.layer3LossUSC}`;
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
  $('tel-symbol').textContent = tel?.symbol || 'XAUUSDT';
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
    $('switch-banner-desc').textContent = destMeta.instantTakeover
      ? `Mengambil alih ${totalOpen} posisi secara instan ke ${destMeta.name}...`
      : `Kawal ${totalOpen} posisi modul lama hingga 0 sebelum otomatis aktifkan ${destMeta.name}.`;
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
    const isInstant = Boolean(mod.instantTakeover);
    const btnClass = isTarget ? 'active-switch' : (isInstant ? 'instant-takeover' : '');
    const btnText = isTarget
      ? 'ANTRIAN...'
      : (isInstant ? 'AMBIL ALIH &rarr;' : 'PAKAI &rarr;');

    const row = document.createElement('div');
    row.className = `module-item ${isTarget ? 'pending-switch' : ''}`;
    row.innerHTML = `
      <div class="mod-code">${mod.code}</div>
      <div class="mod-text">
        <span class="mod-title">${mod.name}</span>
        <span class="mod-tag">${mod.shortTag}</span>
      </div>
      <button type="button" class="btn-pakai ${btnClass}">
        ${btnText}
      </button>
    `;
    row.querySelector('.btn-pakai').addEventListener('click', () => {
      if (isTarget) {
        patchConfig({ targetModule: activeModId }, `Perpindahan ke ${mod.name} dibatalkan.`);
      } else {
        patchConfig(
          { targetModule: mod.id },
          isInstant
            ? `Instant Takeover: ${mod.name} segera mengambil alih posisi aktif!`
            : `Graceful Switch ke ${mod.name} diaktifkan.`
        );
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
    openModal('TUNE • ZS-X GRID SCALPER', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">BASE LOT</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${g.baseLot}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD (PTS)</label>
            <input type="number" step="1" min="0" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
          <div>
            <label class="field-label">GRID STEP (USD)</label>
            <input type="number" step="0.05" min="0.1" class="input-dark" name="gridStepUSD" value="${g.gridStepUSD}" required />
          </div>
          <div>
            <label class="field-label">TP PER LEVEL (USD)</label>
            <input type="number" step="0.05" min="0.1" class="input-dark" name="takeProfitUSD" value="${g.takeProfitUSD}" required />
          </div>
          <div>
            <label class="field-label">ANTREAN PENDING / SISI</label>
            <input type="number" step="1" min="1" max="25" class="input-dark" name="pendingLevels" value="${g.pendingLevels}" required />
          </div>
          <div>
            <label class="field-label">MAX OPEN / SISI</label>
            <input type="number" step="1" min="1" max="100" class="input-dark" name="maxOpenPerSide" value="${g.maxOpenPerSide}" required />
          </div>
        </div>
        <label class="toggle-row">
          <span>Aktifkan Auto-Trim (Potong Layer Terjauh)</span>
          <input type="checkbox" name="autoTrimEnabled" ${g.autoTrimEnabled ? 'checked' : ''} />
        </label>
        <div class="form-grid-2">
          <div>
            <label class="field-label">MULAI TRIM >= LAYER</label>
            <input type="number" step="1" min="2" max="50" class="input-dark" name="autoTrimMinLayers" value="${g.autoTrimMinLayers}" required />
          </div>
          <div>
            <label class="field-label">BUFFER SURPLUS (USC)</label>
            <input type="number" step="0.5" min="0" class="input-dark" name="autoTrimBufferUSC" value="${g.autoTrimBufferUSC}" required />
          </div>
        </div>
        <p class="helper-note">Mengubah Lot, Grid Step, atau TP akan otomatis menyusun ulang antrean pending limit di MT5 tanpa mengganggu posisi aktif.</p>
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
              gridStepUSD: Number(f.get('gridStepUSD')),
              takeProfitUSD: Number(f.get('takeProfitUSD')),
              pendingLevels: Number(f.get('pendingLevels')),
              maxOpenPerSide: Number(f.get('maxOpenPerSide')),
              autoTrimEnabled: Boolean(f.get('autoTrimEnabled')),
              autoTrimMinLayers: Number(f.get('autoTrimMinLayers')),
              autoTrimBufferUSC: Number(f.get('autoTrimBufferUSC'))
            }
          }
        }, 'Parameter Grid Scalper diperbarui!');
        closeModal();
      };
    });
  } else if (activeModId === 'MOD_RSI_AVERAGING') {
    const r = cfg.params.MOD_RSI_AVERAGING;
    openModal('TUNE • ZS-X RSI AVERAGING', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">BASE LOT</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${r.baseLot}" required />
          </div>
          <div>
            <label class="field-label">TIMEFRAME</label>
            <select class="select-dark" name="timeframeMinutes">
              ${[1, 5, 15, 30, 60].map((m) => `<option value="${m}" ${r.timeframeMinutes === m ? 'selected' : ''}>M${m}</option>`).join('')}
            </select>
          </div>
          <div>
            <label class="field-label">RSI PERIOD</label>
            <input type="number" min="2" max="100" class="input-dark" name="rsiPeriod" value="${r.rsiPeriod}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD (PTS)</label>
            <input type="number" min="0" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
          <div>
            <label class="field-label">RSI OVERBOUGHT</label>
            <input type="number" min="55" max="95" class="input-dark" name="rsiOverbought" value="${r.rsiOverbought}" required />
          </div>
          <div>
            <label class="field-label">RSI OVERSOLD</label>
            <input type="number" min="5" max="45" class="input-dark" name="rsiOversold" value="${r.rsiOversold}" required />
          </div>
          <div>
            <label class="field-label">ATR MULTIPLIER</label>
            <input type="number" step="0.1" min="0.5" max="10" class="input-dark" name="atrMultiplier" value="${r.atrMultiplier}" required />
          </div>
          <div>
            <label class="field-label">MIN STEP (USD)</label>
            <input type="number" step="0.1" min="0.2" class="input-dark" name="minStepUSD" value="${r.minStepUSD}" required />
          </div>
          <div>
            <label class="field-label">LOT MULTIPLIER</label>
            <input type="number" step="0.05" min="1.0" max="2.5" class="input-dark" name="lotMultiplier" value="${r.lotMultiplier}" required />
          </div>
          <div>
            <label class="field-label">MAX LOT / LAYER</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="maxLot" value="${r.maxLot}" required />
          </div>
          <div>
            <label class="field-label">MAX LAYER / SISI</label>
            <input type="number" min="1" max="30" class="input-dark" name="maxLayersPerSide" value="${r.maxLayersPerSide}" required />
          </div>
          <div>
            <label class="field-label">BASKET TP (USD)</label>
            <input type="number" step="0.1" min="0.1" class="input-dark" name="basketTpUSD" value="${r.basketTpUSD}" required />
          </div>
        </div>
        <label class="toggle-row">
          <span>Filter Tren EMA (${r.emaPeriod})</span>
          <input type="checkbox" name="useEmaFilter" ${r.useEmaFilter ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Izinkan Recovery Layer saat Mode Aman</span>
          <input type="checkbox" name="allowRecoveryInSafe" ${r.allowRecoveryInSafe ? 'checked' : ''} />
        </label>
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
            MOD_RSI_AVERAGING: {
              ...r,
              baseLot: Number(f.get('baseLot')),
              timeframeMinutes: Number(f.get('timeframeMinutes')),
              rsiPeriod: Number(f.get('rsiPeriod')),
              rsiOverbought: Number(f.get('rsiOverbought')),
              rsiOversold: Number(f.get('rsiOversold')),
              atrMultiplier: Number(f.get('atrMultiplier')),
              minStepUSD: Number(f.get('minStepUSD')),
              lotMultiplier: Number(f.get('lotMultiplier')),
              maxLot: Number(f.get('maxLot')),
              maxLayersPerSide: Number(f.get('maxLayersPerSide')),
              basketTpUSD: Number(f.get('basketTpUSD')),
              useEmaFilter: Boolean(f.get('useEmaFilter')),
              allowRecoveryInSafe: Boolean(f.get('allowRecoveryInSafe'))
            }
          }
        }, 'Parameter RSI Smart Averaging diperbarui!');
        closeModal();
      };
    });
  } else if (activeModId === 'MOD_TREND_BREAKOUT') {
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
  } else if (activeModId === 'MOD_RECOVERY_HEDGE') {
    const rec = cfg.params.MOD_RECOVERY_HEDGE;
    const currency = currentState.telemetry?.accountCurrency || 'USC';
    openModal('TUNE • ZS-X RECOVERY HEDGE', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">RASIO HEDGE (0.1 - 1.0)</label>
            <input type="number" step="0.05" min="0.1" max="1.0" class="input-dark" name="hedgeRatio" value="${rec.hedgeRatio}" required />
          </div>
          <div>
            <label class="field-label">MAX HEDGE LOT</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="maxHedgeLot" value="${rec.maxHedgeLot}" required />
          </div>
          <div>
            <label class="field-label">MAX ORDER HEDGE</label>
            <input type="number" step="1" min="1" max="15" class="input-dark" name="maxHedgeOrders" value="${rec.maxHedgeOrders}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD (PTS)</label>
            <input type="number" step="1" min="0" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
          <div>
            <label class="field-label">TRIGGER LOSS (${currency})</label>
            <input type="number" step="1" min="0" class="input-dark" name="triggerLossAmount" value="${rec.triggerLossAmount}" required />
          </div>
          <div>
            <label class="field-label">COOLDOWN HEDGE (DTK)</label>
            <input type="number" step="5" min="5" max="3600" class="input-dark" name="hedgeCooldownSec" value="${rec.hedgeCooldownSec}" required />
          </div>
          <div>
            <label class="field-label">HEDGE TP (USD)</label>
            <input type="number" step="0.1" min="0.3" class="input-dark" name="hedgeTpUSD" value="${rec.hedgeTpUSD}" required />
          </div>
          <div>
            <label class="field-label">HEDGE SL (USD, 0=LOCK)</label>
            <input type="number" step="0.1" min="0" class="input-dark" name="hedgeSlUSD" value="${rec.hedgeSlUSD}" required />
          </div>
          <div>
            <label class="field-label">TRIM BUFFER (${currency})</label>
            <input type="number" step="0.5" min="0" class="input-dark" name="trimBufferAmount" value="${rec.trimBufferAmount}" required />
          </div>
          <div>
            <label class="field-label">BASKET EXIT (+${currency})</label>
            <input type="number" step="1" min="0" class="input-dark" name="basketExitProfit" value="${rec.basketExitProfit}" required />
          </div>
        </div>
        <p class="helper-note">Profit dari order Hedge masuk ke <strong>Trim Pool</strong> untuk mencicil layer minus terdalam. Jika total seluruh posisi + pool mencapai <strong>Basket Exit</strong>, semua posisi ditutup bersih.</p>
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
            MOD_RECOVERY_HEDGE: {
              hedgeRatio: Number(f.get('hedgeRatio')),
              maxHedgeLot: Number(f.get('maxHedgeLot')),
              maxHedgeOrders: Number(f.get('maxHedgeOrders')),
              triggerLossAmount: Number(f.get('triggerLossAmount')),
              hedgeCooldownSec: Number(f.get('hedgeCooldownSec')),
              hedgeTpUSD: Number(f.get('hedgeTpUSD')),
              hedgeSlUSD: Number(f.get('hedgeSlUSD')),
              trimBufferAmount: Number(f.get('trimBufferAmount')),
              basketExitProfit: Number(f.get('basketExitProfit'))
            }
          }
        }, 'Parameter Recovery Hedge diperbarui!');
        closeModal();
      };
    });
  } else {
    const fp = cfg.params.MOD_FOUR_PART_BOX;
    const currency = currentState.telemetry?.accountCurrency || 'USC';
    openModal('TUNE • ZS-X 4-PART BOX', `
      <form id="tune-form" class="modal-body">
        <div class="form-grid-2">
          <div>
            <label class="field-label">BASE LOT (L1)</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="baseLot" value="${fp.baseLot}" required />
          </div>
          <div>
            <label class="field-label">PENGALI LOT (2=DOBEL)</label>
            <input type="number" step="0.1" min="1.0" max="4.0" class="input-dark" name="lotMultiplier" value="${fp.lotMultiplier}" required />
          </div>
          <div>
            <label class="field-label">MAX LAYERS</label>
            <input type="number" step="1" min="1" max="5" class="input-dark" name="maxLayers" value="${fp.maxLayers}" required />
          </div>
          <div>
            <label class="field-label">MAX LOT / LAYER</label>
            <input type="number" step="0.01" min="0.01" class="input-dark" name="maxLot" value="${fp.maxLot}" required />
          </div>
          <div>
            <label class="field-label">TIMEFRAME BOX</label>
            <select class="select-dark" name="timeframeMinutes">
              ${[5, 15, 30, 60].map((m) => `<option value="${m}" ${fp.timeframeMinutes === m ? 'selected' : ''}>M${m}</option>`).join('')}
            </select>
          </div>
          <div>
            <label class="field-label">ZONA WAKTU BOX</label>
            <select class="select-dark" name="utcOffsetHours">
              <option value="7" ${fp.utcOffsetHours === 7 ? 'selected' : ''}>WIB (UTC+7)</option>
              <option value="8" ${fp.utcOffsetHours === 8 ? 'selected' : ''}>WITA (UTC+8)</option>
              <option value="9" ${fp.utcOffsetHours === 9 ? 'selected' : ''}>WIT (UTC+9)</option>
              <option value="0" ${fp.utcOffsetHours === 0 ? 'selected' : ''}>UTC+0</option>
            </select>
          </div>
          <div>
            <label class="field-label">JAM MULAI BOX</label>
            <input type="time" class="input-dark" name="boxStartTime" value="${fp.boxStartTime}" required />
          </div>
          <div>
            <label class="field-label">JAM SELESAI BOX</label>
            <input type="time" class="input-dark" name="boxEndTime" value="${fp.boxEndTime}" required />
          </div>
          <div>
            <label class="field-label">JAM MULAI ENTRY</label>
            <input type="time" class="input-dark" name="entryStartTime" value="${fp.entryStartTime}" required />
          </div>
          <div>
            <label class="field-label">JAM BATAS ENTRY</label>
            <input type="time" class="input-dark" name="entryEndTime" value="${fp.entryEndTime}" required />
          </div>
          <div>
            <label class="field-label">TRIGGER L2 (-${currency})</label>
            <input type="number" step="1" min="1" class="input-dark" name="layer2LossUSC" value="${fp.layer2LossUSC}" required />
          </div>
          <div>
            <label class="field-label">TRIGGER L3 (-${currency})</label>
            <input type="number" step="1" min="1" class="input-dark" name="layer3LossUSC" value="${fp.layer3LossUSC}" required />
          </div>
          <div>
            <label class="field-label">TP LAYER 2 (% BOX)</label>
            <input type="number" step="1" min="10" max="90" class="input-dark" name="layer2TpPct" value="${fp.layer2TpPct}" required />
          </div>
          <div>
            <label class="field-label">TP L3 SELL % (BUY=100-X)</label>
            <input type="number" step="1" min="50" max="95" class="input-dark" name="layer3SellTpPct" value="${fp.layer3SellTpPct}" required />
          </div>
          <div>
            <label class="field-label">MIN DOMINASI (%)</label>
            <input type="number" step="1" min="50" max="90" class="input-dark" name="minDominancePct" value="${fp.minDominancePct}" required />
          </div>
          <div>
            <label class="field-label">MAX SPREAD (PTS)</label>
            <input type="number" step="1" min="0" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
          </div>
          <div>
            <label class="field-label">MIN RUANG TP L1 (USD)</label>
            <input type="number" step="0.1" min="0.1" class="input-dark" name="minTpRoomUSD" value="${fp.minTpRoomUSD}" required />
          </div>
          <div>
            <label class="field-label">COOLDOWN SIKLUS (DTK)</label>
            <input type="number" step="5" min="5" max="3600" class="input-dark" name="cycleCooldownSec" value="${fp.cycleCooldownSec}" required />
          </div>
        </div>
        <label class="toggle-row">
          <span>Gambar Kotak 4-Part &amp; Garis di Chart MT5</span>
          <input type="checkbox" name="drawBoxOnChart" ${fp.drawBoxOnChart ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Filter Tren EMA (${fp.emaPeriod}) Opsional</span>
          <input type="checkbox" name="useEmaFilter" ${fp.useEmaFilter ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Izinkan Layer 2/3 saat Mode Aman</span>
          <input type="checkbox" name="allowRecoveryInSafe" ${fp.allowRecoveryInSafe ? 'checked' : ''} />
        </label>
        <label class="toggle-row">
          <span>Cegah TP di Zona Rugi (Ensure Profit)</span>
          <input type="checkbox" name="ensureProfitTp" ${fp.ensureProfitTp ? 'checked' : ''} />
        </label>
        <p class="helper-note">L1 ikut Dominasi Box (TP 100% BUY / 0% SELL) &rarr; L2 (-${fp.layer2LossUSC}) dobel lot, TP geser ke ${fp.layer2TpPct}% &rarr; L3 (-${fp.layer3LossUSC}) dobel lot, TP geser ke ${fp.layer3SellTpPct}% (SELL) / ${100 - fp.layer3SellTpPct}% (BUY).</p>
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
            MOD_FOUR_PART_BOX: {
              ...fp,
              baseLot: Number(f.get('baseLot')),
              lotMultiplier: Number(f.get('lotMultiplier')),
              maxLayers: Number(f.get('maxLayers')),
              maxLot: Number(f.get('maxLot')),
              timeframeMinutes: Number(f.get('timeframeMinutes')),
              utcOffsetHours: Number(f.get('utcOffsetHours')),
              boxStartTime: String(f.get('boxStartTime')),
              boxEndTime: String(f.get('boxEndTime')),
              entryStartTime: String(f.get('entryStartTime')),
              entryEndTime: String(f.get('entryEndTime')),
              layer2LossUSC: Number(f.get('layer2LossUSC')),
              layer3LossUSC: Number(f.get('layer3LossUSC')),
              layer2TpPct: Number(f.get('layer2TpPct')),
              layer3SellTpPct: Number(f.get('layer3SellTpPct')),
              minDominancePct: Number(f.get('minDominancePct')),
              minTpRoomUSD: Number(f.get('minTpRoomUSD')),
              cycleCooldownSec: Number(f.get('cycleCooldownSec')),
              drawBoxOnChart: Boolean(f.get('drawBoxOnChart')),
              useEmaFilter: Boolean(f.get('useEmaFilter')),
              allowRecoveryInSafe: Boolean(f.get('allowRecoveryInSafe')),
              ensureProfitTp: Boolean(f.get('ensureProfitTp'))
            }
          }
        }, 'Parameter 4-Part Box diperbarui!');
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
  openModal('TARGET PROFIT HARIAN', `
    <form id="target-form" class="modal-body">
      <label class="toggle-row">
        <span>Aktifkan Auto-Stop Target Harian</span>
        <input type="checkbox" name="enabled" ${d.enabled ? 'checked' : ''} />
      </label>
      <div>
        <label class="field-label">TARGET PROFIT (USC)</label>
        <input type="number" step="10" min="10" class="input-dark" name="targetUSC" value="${d.targetUSC}" required />
      </div>
      <p class="helper-note">Begitu realized profit hari ini menyentuh target (default <strong>1.000 USC</strong> = 2,5% dari 40K cent), EA otomatis berhenti membuka siklus baru dan mengawal sisa posisi hingga bersih sampai besok.</p>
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
