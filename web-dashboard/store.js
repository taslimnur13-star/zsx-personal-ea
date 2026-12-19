'use strict';

const fs = require('node:fs');
const path = require('node:path');

const DATA_DIR = path.join(__dirname, 'data');
const STATE_FILE = path.join(DATA_DIR, 'state.json');

const PAIR_META = [
  {
    id: 'XAUUSD',
    label: 'XAUUSD',
    subLabel: 'GOLD • 1p = 0.10 USD',
    defaultSymbol: 'XAUUSDm',
    pipScaleUSD: 0.1,
    accent: 'gold'
  },
  {
    id: 'BTCUSD',
    label: 'BTCUSD',
    subLabel: 'BITCOIN • 1p = 1.00 USD',
    defaultSymbol: 'BTCUSDm',
    pipScaleUSD: 1.0,
    accent: 'btc'
  }
];

const VALID_PAIR_IDS = new Set(PAIR_META.map((p) => p.id));
const DEFAULT_PAIR_ID = 'XAUUSD';

function resolvePairId(input) {
  const s = String(input || '').trim().toUpperCase();
  if (s === 'BTCUSD' || s.includes('BTC') || s.includes('BITCOIN')) {
    return 'BTCUSD';
  }
  if (VALID_PAIR_IDS.has(s)) {
    return s;
  }
  return DEFAULT_PAIR_ID;
}

const MODULE_META = [
  {
    id: 'MOD_GILINGAN_RECOVERY',
    code: '01',
    name: 'ZS-X GILINGAN RECOVERY',
    shortTag: 'RSI • GILING • CICIL PIPS • ANTI-MC v5.00',
    description: 'Engine Fokus Tunggal: Entry RSI + Layer Menggiling + Cut Loss Reopen + 8 Lapis Pengaman Anti-MC (EMA, RecStep, Zona RSI, Momentum Rider, Cicil % & Pips Pasti, MaxRecLayer, Anti-Ping-Pong & Stop Balas Dendam).'
  }
];

const DEFAULT_MODULE_ID = 'MOD_GILINGAN_RECOVERY';

function createDefaultConfig(pairId = DEFAULT_PAIR_ID) {
  const isBtc = resolvePairId(pairId) === 'BTCUSD';
  if (isBtc) {
    return {
      power: true,
      stopMode: 'SAFE',
      targetModule: DEFAULT_MODULE_ID,
      maxSpreadPoints: 6000,
      dailyTarget: {
        enabled: true,
        targetUSC: 1000
      },
      equityGuard: {
        enabled: true,
        maxDDPct: 25,
        action: 'CLOSE_AND_LOCK',
        dailyLossEnabled: true,
        dailyLossPct: 8.0,
        usePeakEquityDD: true
      },
      schedule: {
        enabled: false,
        utcOffsetHours: 7,
        startTime: '07:00',
        endTime: '19:00'
      },
      params: {
        MOD_GILINGAN_RECOVERY: {
          baseLot: 0.01,
          timeframeMinutes: 1,
          rsiPeriod: 3,
          rsiBuyLevel: 51.0,
          rsiSellLevel: 49.0,
          layerStepUSD: 60.0,
          lotMultiplier: 1.0,
          maxLayers: 5,
          maxLot: 1.0,
          cutLossStepUSD: 120.0,
          cutLossMoney: 0.0,
          reopenSameTotalLot: true,
          recoveryTriggerPips: 60.0,
          tpPips: 120.0,
          slPlusLockPips: 25.0,
          slPlusTrailPips: 45.0,
          cooldownSec: 3,
          useRecoveryEmaFilter: true,
          recoveryEmaPeriod: 21,
          useRecoveryStep: true,
          recoveryStepUSD: 120.0,
          useRsiZoneCap: true,
          rsiBuyMax: 85.0,
          rsiSellMin: 15.0,
          basketTpMoney: 0.0,
          useMomentumRide: true,
          velocityPips10s: 45.0,
          reversalSnapPips: 30.0,
          usePartialRecLock: true,
          partialRecTriggerPct: 50.0,
          partialRecLockPct: 35.0,
          useRecoveryLayerCap: true,
          maxRecoveryLayers: 2,
          useAntiPingPong: true,
          cutLossCooldownSec: 90,
          maxConsecCutLoss: 2,
          whipsawPauseMin: 15,
          usePipsPartialLock: true,
          pipsPartialTrigger: 120.0,
          useDebtResetGuard: true,
          maxRecoveryCutCycles: 4
        }
      }
    };
  }

  // Default preset XAUUSD (Gold: 1 Pip = 0.10 USD)
  return {
    power: true,
    stopMode: 'SAFE', // 'SAFE' | 'HARD_LOCK'
    targetModule: DEFAULT_MODULE_ID,
    maxSpreadPoints: 400,
    dailyTarget: {
      enabled: true,
      targetUSC: 1000
    },
    equityGuard: {
      enabled: true,
      maxDDPct: 25,
      action: 'CLOSE_AND_LOCK', // 'CLOSE_AND_LOCK' | 'HARD_LOCK_ONLY'
      dailyLossEnabled: true,
      dailyLossPct: 8.0,
      usePeakEquityDD: true
    },
    schedule: {
      enabled: false,
      utcOffsetHours: 7,
      startTime: '07:00',
      endTime: '19:00'
    },
    params: {
      MOD_GILINGAN_RECOVERY: {
        baseLot: 0.02,
        timeframeMinutes: 1,
        rsiPeriod: 3,
        rsiBuyLevel: 51.0,
        rsiSellLevel: 49.0,
        layerStepUSD: 0.55,
        lotMultiplier: 1.0,
        maxLayers: 5,
        maxLot: 1.0,
        cutLossStepUSD: 1.1,
        cutLossMoney: 0.0,
        reopenSameTotalLot: true,
        recoveryTriggerPips: 6.0,
        tpPips: 10.0,
        slPlusLockPips: 2.0,
        slPlusTrailPips: 4.0,
        cooldownSec: 3,
        useRecoveryEmaFilter: true,
        recoveryEmaPeriod: 21,
        useRecoveryStep: true,
        recoveryStepUSD: 1.0,
        useRsiZoneCap: true,
        rsiBuyMax: 85.0,
        rsiSellMin: 15.0,
        basketTpMoney: 0.0,
        useMomentumRide: true,
        velocityPips10s: 4.0,
        reversalSnapPips: 3.0,
        usePartialRecLock: true,
        partialRecTriggerPct: 50.0,
        partialRecLockPct: 35.0,
        useRecoveryLayerCap: true,
        maxRecoveryLayers: 2,
        useAntiPingPong: true,
        cutLossCooldownSec: 90,
        maxConsecCutLoss: 2,
        whipsawPauseMin: 15,
        usePipsPartialLock: true,
        pipsPartialTrigger: 15.0,
        useDebtResetGuard: true,
        maxRecoveryCutCycles: 4
      }
    }
  };
}

function createDefaultPairSlot(pairId) {
  const pid = resolvePairId(pairId);
  const label = pid === 'BTCUSD' ? 'BTCUSD (1p = 1.00 USD)' : 'XAUUSD (1p = 0.10 USD)';
  return {
    config: createDefaultConfig(pid),
    telemetry: null,
    pendingCommand: null,
    commandSeq: 0,
    activityLog: [
      {
        id: 1,
        time: new Date().toISOString(),
        level: 'info',
        message: `Slot ${label} v5.00 siap (Fokus Tunggal: ZS-X Gilingan Recovery + 8 Pengaman Anti-MC).`
      }
    ]
  };
}

function createDefaultState() {
  return {
    schemaVersion: 5,
    pairs: {
      XAUUSD: createDefaultPairSlot('XAUUSD'),
      BTCUSD: createDefaultPairSlot('BTCUSD')
    }
  };
}

function deepMergeDefaults(defaults, incoming) {
  if (!incoming || typeof incoming !== 'object' || Array.isArray(incoming)) {
    return structuredClone(defaults);
  }
  const out = structuredClone(defaults);
  for (const key of Object.keys(defaults)) {
    if (incoming[key] === undefined) continue;
    const defVal = defaults[key];
    const incVal = incoming[key];
    if (defVal && typeof defVal === 'object' && !Array.isArray(defVal)) {
      out[key] = deepMergeDefaults(defVal, incVal);
    } else {
      out[key] = incVal;
    }
  }
  return out;
}

function sanitizeSlot(pairId, rawSlot) {
  const defSlot = createDefaultPairSlot(pairId);
  if (!rawSlot || typeof rawSlot !== 'object') return defSlot;

  const cfg = deepMergeDefaults(defSlot.config, rawSlot.config);
  cfg.targetModule = DEFAULT_MODULE_ID;

  let tel = rawSlot.telemetry || null;
  if (tel && typeof tel === 'object') {
    tel.activeModule = DEFAULT_MODULE_ID;
    tel.targetModule = DEFAULT_MODULE_ID;
  } else {
    tel = null;
  }

  return {
    config: cfg,
    telemetry: tel,
    pendingCommand: rawSlot.pendingCommand || null,
    commandSeq: Number.isFinite(rawSlot.commandSeq) ? rawSlot.commandSeq : 0,
    activityLog: Array.isArray(rawSlot.activityLog) ? rawSlot.activityLog.slice(0, 60) : defSlot.activityLog
  };
}

class StateStore {
  constructor() {
    this.state = this._load();
  }

  _load() {
    const def = createDefaultState();
    try {
      if (!fs.existsSync(STATE_FILE)) {
        this._saveRaw(def);
        return def;
      }
      const raw = JSON.parse(fs.readFileSync(STATE_FILE, 'utf8'));

      // Auto-migrasi mulus dari state.json lama -> v5.00 (Fokus Tunggal Gilingan Recovery)
      let loaded;
      if (raw && raw.pairs && typeof raw.pairs === 'object') {
        loaded = {
          schemaVersion: 5,
          pairs: {
            XAUUSD: sanitizeSlot('XAUUSD', raw.pairs.XAUUSD),
            BTCUSD: sanitizeSlot('BTCUSD', raw.pairs.BTCUSD)
          }
        };
      } else {
        const legacyPairId = resolvePairId(raw?.telemetry?.symbol || DEFAULT_PAIR_ID);
        loaded = {
          schemaVersion: 5,
          pairs: {
            XAUUSD: legacyPairId === 'XAUUSD' ? sanitizeSlot('XAUUSD', raw) : createDefaultPairSlot('XAUUSD'),
            BTCUSD: legacyPairId === 'BTCUSD' ? sanitizeSlot('BTCUSD', raw) : createDefaultPairSlot('BTCUSD')
          }
        };
      }

      this._saveRaw(loaded);
      return loaded;
    } catch (err) {
      console.error('[Store] Gagal membaca state.json, memuat default:', err.message);
      return def;
    }
  }

  _saveRaw(data) {
    fs.mkdirSync(DATA_DIR, { recursive: true });
    const tmpFile = STATE_FILE + '.tmp';
    fs.writeFileSync(tmpFile, JSON.stringify(data, null, 2), 'utf8');
    fs.renameSync(tmpFile, STATE_FILE);
  }

  save() {
    this._saveRaw(this.state);
  }

  _getSlot(pairId) {
    const pid = resolvePairId(pairId);
    if (!this.state.pairs[pid]) {
      this.state.pairs[pid] = createDefaultPairSlot(pid);
    }
    return { pairId: pid, slot: this.state.pairs[pid] };
  }

  addLog(pairId, level, message) {
    const { slot } = this._getSlot(pairId);
    const entry = {
      id: Date.now() + Math.floor(Math.random() * 1000),
      time: new Date().toISOString(),
      level,
      message
    };
    slot.activityLog.unshift(entry);
    if (slot.activityLog.length > 60) {
      slot.activityLog.length = 60;
    }
  }

  getModulesMeta() {
    return MODULE_META;
  }

  getPairsSummary() {
    const now = Date.now();
    return PAIR_META.map((pm) => {
      const slot = this.state.pairs[pm.id];
      const tel = slot.telemetry;
      const lastSeenSec = tel && tel.receivedAt ? Math.max(0, Math.round((now - tel.receivedAt) / 1000)) : null;
      const online = lastSeenSec !== null && lastSeenSec <= 15;
      return {
        ...pm,
        online,
        lastSeenSec,
        symbol: tel?.symbol || pm.defaultSymbol,
        power: slot.config.power,
        activeModule: DEFAULT_MODULE_ID,
        openCount: tel ? (tel.openBuyCount + tel.openSellCount) : 0,
        floatingPL: tel ? tel.floatingPL : 0,
        accountCurrency: tel?.accountCurrency || 'USC'
      };
    });
  }

  getPublicState(requestedPairId = DEFAULT_PAIR_ID) {
    const { pairId, slot } = this._getSlot(requestedPairId);
    const tel = slot.telemetry;
    const now = Date.now();
    const lastSeenSec = tel && tel.receivedAt ? Math.max(0, Math.round((now - tel.receivedAt) / 1000)) : null;
    const eaOnline = lastSeenSec !== null && lastSeenSec <= 15;

    return {
      pairId,
      pairMeta: PAIR_META.find((p) => p.id === pairId) || PAIR_META[0],
      pairs: this.getPairsSummary(),
      modules: MODULE_META,
      config: slot.config,
      telemetry: tel,
      eaOnline,
      eaLastSeenSec: lastSeenSec,
      pendingCommand: slot.pendingCommand,
      activityLog: slot.activityLog
    };
  }

  updateConfig(requestedPairId, patch) {
    if (requestedPairId && typeof requestedPairId === 'object' && patch === undefined) {
      patch = requestedPairId;
      requestedPairId = patch.pairId || DEFAULT_PAIR_ID;
    }
    const { pairId, slot } = this._getSlot(requestedPairId || patch?.pairId);
    const cfg = slot.config;
    const changes = [];

    if (typeof patch.power === 'boolean' && patch.power !== cfg.power) {
      cfg.power = patch.power;
      changes.push(`[${pairId}] System Core ${cfg.power ? 'dinyalakan (ONLINE)' : `dimatikan (${cfg.stopMode === 'HARD_LOCK' ? 'Kunci Penuh' : 'Mode Aman'})`}`);
    }

    if (patch.stopMode === 'SAFE' || patch.stopMode === 'HARD_LOCK') {
      if (patch.stopMode !== cfg.stopMode) {
        cfg.stopMode = patch.stopMode;
        changes.push(`[${pairId}] Perilaku OFF diubah ke ${cfg.stopMode === 'HARD_LOCK' ? 'KUNCI PENUH (INSTAN)' : 'MODE AMAN (KAWAL TP)'}`);
      }
    }

    cfg.targetModule = DEFAULT_MODULE_ID;

    if (patch.maxSpreadPoints !== undefined) {
      const v = clampNum(patch.maxSpreadPoints, 0, 50000, cfg.maxSpreadPoints);
      if (v !== cfg.maxSpreadPoints) {
        cfg.maxSpreadPoints = v;
        changes.push(`[${pairId}] Max Spread Global diatur ke ${v} pts`);
      }
    }

    if (patch.dailyTarget && typeof patch.dailyTarget === 'object') {
      if (typeof patch.dailyTarget.enabled === 'boolean') {
        cfg.dailyTarget.enabled = patch.dailyTarget.enabled;
      }
      if (patch.dailyTarget.targetUSC !== undefined) {
        cfg.dailyTarget.targetUSC = clampNum(patch.dailyTarget.targetUSC, 10, 100000000, cfg.dailyTarget.targetUSC);
      }
      changes.push(`[${pairId}] Target Harian (Auto Close All): ${cfg.dailyTarget.enabled ? cfg.dailyTarget.targetUSC : 'NONAKTIF'}`);
    }

    if (patch.equityGuard && typeof patch.equityGuard === 'object') {
      if (typeof patch.equityGuard.enabled === 'boolean') {
        cfg.equityGuard.enabled = patch.equityGuard.enabled;
      }
      if (patch.equityGuard.maxDDPct !== undefined) {
        cfg.equityGuard.maxDDPct = clampNum(patch.equityGuard.maxDDPct, 1, 95, cfg.equityGuard.maxDDPct);
      }
      if (patch.equityGuard.action === 'CLOSE_AND_LOCK' || patch.equityGuard.action === 'HARD_LOCK_ONLY') {
        cfg.equityGuard.action = patch.equityGuard.action;
      }
      if (typeof patch.equityGuard.dailyLossEnabled === 'boolean') {
        cfg.equityGuard.dailyLossEnabled = patch.equityGuard.dailyLossEnabled;
      }
      if (patch.equityGuard.dailyLossPct !== undefined) {
        cfg.equityGuard.dailyLossPct = clampNum(patch.equityGuard.dailyLossPct, 1, 90, cfg.equityGuard.dailyLossPct);
      }
      if (typeof patch.equityGuard.usePeakEquityDD === 'boolean') {
        cfg.equityGuard.usePeakEquityDD = patch.equityGuard.usePeakEquityDD;
      }
      const ddTxt = cfg.equityGuard.enabled ? `MaxDD ${cfg.equityGuard.maxDDPct}% (${cfg.equityGuard.usePeakEquityDD ? 'PeakEq' : 'Float'})` : 'DD OFF';
      const dlTxt = cfg.equityGuard.dailyLossEnabled ? `DailyLoss -${cfg.equityGuard.dailyLossPct}%` : 'DailyLoss OFF';
      changes.push(`[${pairId}] Proteksi Equity Guard: ${ddTxt} | ${dlTxt}`);
    }

    if (patch.schedule && typeof patch.schedule === 'object') {
      if (typeof patch.schedule.enabled === 'boolean') {
        cfg.schedule.enabled = patch.schedule.enabled;
      }
      if (patch.schedule.utcOffsetHours !== undefined) {
        cfg.schedule.utcOffsetHours = clampInt(patch.schedule.utcOffsetHours, -12, 14, cfg.schedule.utcOffsetHours);
      }
      if (isValidHHMM(patch.schedule.startTime)) {
        cfg.schedule.startTime = patch.schedule.startTime;
      }
      if (isValidHHMM(patch.schedule.endTime)) {
        cfg.schedule.endTime = patch.schedule.endTime;
      }
      changes.push(`[${pairId}] Jadwal ON/OFF: ${cfg.schedule.enabled ? `${cfg.schedule.startTime}–${cfg.schedule.endTime} UTC+${cfg.schedule.utcOffsetHours}` : 'NONAKTIF (24 JAM)'}`);
    }

    if (patch.params && typeof patch.params === 'object') {
      if (patch.params.MOD_GILINGAN_RECOVERY && typeof patch.params.MOD_GILINGAN_RECOVERY === 'object') {
        const gr = cfg.params.MOD_GILINGAN_RECOVERY;
        const inc = patch.params.MOD_GILINGAN_RECOVERY;
        gr.baseLot = clampNum(inc.baseLot, 0.01, 50.0, gr.baseLot);
        if ([1, 5, 15, 30, 60, 240].includes(Number(inc.timeframeMinutes))) {
          gr.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        gr.rsiPeriod = clampInt(inc.rsiPeriod, 2, 100, gr.rsiPeriod);
        gr.rsiBuyLevel = clampNum(inc.rsiBuyLevel, 1.0, 99.0, gr.rsiBuyLevel);
        gr.rsiSellLevel = clampNum(inc.rsiSellLevel, 1.0, 99.0, gr.rsiSellLevel);
        gr.layerStepUSD = clampNum(inc.layerStepUSD, 0.05, 10000.0, gr.layerStepUSD);
        gr.lotMultiplier = clampNum(inc.lotMultiplier, 1.0, 3.0, gr.lotMultiplier);
        gr.maxLayers = clampInt(inc.maxLayers, 1, 30, gr.maxLayers);
        gr.maxLot = clampNum(inc.maxLot, 0.01, 100.0, gr.maxLot);
        if (gr.maxLot < gr.baseLot) gr.maxLot = gr.baseLot;
        gr.cutLossStepUSD = clampNum(inc.cutLossStepUSD, 0.0, 10000.0, gr.cutLossStepUSD);
        gr.cutLossMoney = clampNum(inc.cutLossMoney, 0.0, 100000000.0, gr.cutLossMoney);
        if (typeof inc.reopenSameTotalLot === 'boolean') gr.reopenSameTotalLot = inc.reopenSameTotalLot;
        gr.recoveryTriggerPips = clampNum(inc.recoveryTriggerPips, 1.0, 10000.0, gr.recoveryTriggerPips);
        gr.tpPips = clampNum(inc.tpPips, 0.0, 10000.0, gr.tpPips);
        gr.slPlusLockPips = clampNum(inc.slPlusLockPips, 0.5, 10000.0, gr.slPlusLockPips);
        gr.slPlusTrailPips = clampNum(inc.slPlusTrailPips, 0.0, 10000.0, gr.slPlusTrailPips);
        gr.cooldownSec = clampInt(inc.cooldownSec, 0, 300, gr.cooldownSec);
        if (typeof inc.useRecoveryEmaFilter === 'boolean') gr.useRecoveryEmaFilter = inc.useRecoveryEmaFilter;
        gr.recoveryEmaPeriod = clampInt(inc.recoveryEmaPeriod, 2, 500, gr.recoveryEmaPeriod);
        if (typeof inc.useRecoveryStep === 'boolean') gr.useRecoveryStep = inc.useRecoveryStep;
        gr.recoveryStepUSD = clampNum(inc.recoveryStepUSD, 0.05, 10000.0, gr.recoveryStepUSD);
        if (typeof inc.useRsiZoneCap === 'boolean') gr.useRsiZoneCap = inc.useRsiZoneCap;
        gr.rsiBuyMax = clampNum(inc.rsiBuyMax, 52.0, 99.9, gr.rsiBuyMax);
        gr.rsiSellMin = clampNum(inc.rsiSellMin, 0.1, 48.0, gr.rsiSellMin);
        if (gr.rsiBuyMax <= gr.rsiBuyLevel) gr.rsiBuyMax = Math.min(99.9, gr.rsiBuyLevel + 5.0);
        if (gr.rsiSellMin >= gr.rsiSellLevel) gr.rsiSellMin = Math.max(0.1, gr.rsiSellLevel - 5.0);
        gr.basketTpMoney = clampNum(inc.basketTpMoney, 0.0, 100000000.0, gr.basketTpMoney);
        if (typeof inc.useMomentumRide === 'boolean') gr.useMomentumRide = inc.useMomentumRide;
        gr.velocityPips10s = clampNum(inc.velocityPips10s, 0.5, 5000.0, gr.velocityPips10s);
        gr.reversalSnapPips = clampNum(inc.reversalSnapPips, 0.5, 5000.0, gr.reversalSnapPips);
        if (typeof inc.usePartialRecLock === 'boolean') gr.usePartialRecLock = inc.usePartialRecLock;
        gr.partialRecTriggerPct = clampNum(inc.partialRecTriggerPct, 10.0, 95.0, gr.partialRecTriggerPct);
        gr.partialRecLockPct = clampNum(inc.partialRecLockPct, 5.0, 90.0, gr.partialRecLockPct);
        if (gr.partialRecLockPct > gr.partialRecTriggerPct - 5.0) {
          gr.partialRecLockPct = Math.max(5.0, gr.partialRecTriggerPct - 5.0);
        }
        if (typeof inc.useRecoveryLayerCap === 'boolean') gr.useRecoveryLayerCap = inc.useRecoveryLayerCap;
        gr.maxRecoveryLayers = clampInt(inc.maxRecoveryLayers, 1, 30, gr.maxRecoveryLayers);
        if (typeof inc.useAntiPingPong === 'boolean') gr.useAntiPingPong = inc.useAntiPingPong;
        gr.cutLossCooldownSec = clampInt(inc.cutLossCooldownSec, 0, 3600, gr.cutLossCooldownSec);
        gr.maxConsecCutLoss = clampInt(inc.maxConsecCutLoss, 1, 10, gr.maxConsecCutLoss);
        gr.whipsawPauseMin = clampInt(inc.whipsawPauseMin, 1, 240, gr.whipsawPauseMin);
        if (typeof inc.usePipsPartialLock === 'boolean') gr.usePipsPartialLock = inc.usePipsPartialLock;
        gr.pipsPartialTrigger = clampNum(inc.pipsPartialTrigger, 1.0, 10000.0, gr.pipsPartialTrigger);
        if (typeof inc.useDebtResetGuard === 'boolean') gr.useDebtResetGuard = inc.useDebtResetGuard;
        gr.maxRecoveryCutCycles = clampInt(inc.maxRecoveryCutCycles, 1, 20, gr.maxRecoveryCutCycles);
        const emaRecTxt = gr.useRecoveryEmaFilter ? `RecEMA(${gr.recoveryEmaPeriod}) ON` : 'RecEMA OFF';
        const stepRecTxt = gr.useRecoveryStep ? `RecStep ${gr.recoveryStepUSD}` : 'RecStep OFF';
        const zoneTxt = gr.useRsiZoneCap ? `Zona ${gr.rsiSellMin}–${gr.rsiBuyMax}` : 'Zona OFF';
        const momTxt = gr.useMomentumRide ? `MomRide ${gr.velocityPips10s}/${gr.reversalSnapPips}p` : 'MomRide OFF';
        const cicilTxt = gr.usePartialRecLock ? `Cicil ${gr.partialRecTriggerPct}%->${gr.partialRecLockPct}%` : 'Cicil OFF';
        const capTxt = gr.useRecoveryLayerCap ? `MaxRecL ${gr.maxRecoveryLayers}` : 'MaxRecL OFF';
        const antiPpTxt = gr.useAntiPingPong ? `AntiPP ${gr.cutLossCooldownSec}s/${gr.maxConsecCutLoss}x->${gr.whipsawPauseMin}m` : 'AntiPP OFF';
        const pipsLockTxt = gr.usePipsPartialLock ? `PipsLock +${gr.pipsPartialTrigger}p` : 'PipsLock OFF';
        const resetTxt = gr.useDebtResetGuard ? `ResetHutang ${gr.maxRecoveryCutCycles}x` : 'ResetHutang OFF';
        changes.push(`[${pairId}] TUNE Gilingan Recovery disimpan (Lot ${gr.baseLot}, M${gr.timeframeMinutes} RSI(${gr.rsiPeriod}), Step ${gr.layerStepUSD}, ${zoneTxt}, ${emaRecTxt}, ${stepRecTxt}, ${momTxt}, ${cicilTxt}, ${capTxt}, ${antiPpTxt}, ${pipsLockTxt}, ${resetTxt})`);
      }
    }

    for (const msg of changes) {
      this.addLog(pairId, 'info', msg);
    }
    this.save();
    return this.getPublicState(pairId);
  }

  queueCommand(requestedPairId, type) {
    if (type === undefined && (requestedPairId === 'CLOSE_ALL' || requestedPairId === 'RESET_GUARD')) {
      type = requestedPairId;
      requestedPairId = DEFAULT_PAIR_ID;
    }
    if (type !== 'CLOSE_ALL' && type !== 'RESET_GUARD') {
      throw new Error('Perintah tidak valid');
    }
    const { pairId, slot } = this._getSlot(requestedPairId);
    slot.commandSeq += 1;
    slot.pendingCommand = {
      id: slot.commandSeq,
      type,
      createdAt: new Date().toISOString()
    };

    if (type === 'CLOSE_ALL') {
      slot.config.power = false;
      slot.config.stopMode = 'HARD_LOCK';
      this.addLog(pairId, 'warn', `[${pairId}] Perintah darurat CLOSE ALL dikirim ke MT5 (System Core ${pairId} dikunci).`);
    } else if (type === 'RESET_GUARD') {
      this.addLog(pairId, 'info', `[${pairId}] Perintah RESET EQUITY GUARD dikirim ke MT5.`);
    }

    this.save();
    return this.getPublicState(pairId);
  }

  ingestTelemetry(payload) {
    const { pairId, slot } = this._getSlot(payload?.pairId || payload?.symbol);
    const prev = slot.telemetry;
    const now = Date.now();

    const clean = {
      pairId,
      accountNumber: Number(payload.accountNumber) || 0,
      accountCurrency: String(payload.accountCurrency || 'USC').slice(0, 16),
      symbol: String(payload.symbol || (pairId === 'BTCUSD' ? 'BTCUSDm' : 'XAUUSDm')).slice(0, 24),
      bid: Number(payload.bid) || 0,
      ask: Number(payload.ask) || 0,
      spreadPoints: Number(payload.spreadPoints) || 0,
      balance: Number(payload.balance) || 0,
      equity: Number(payload.equity) || 0,
      freeMargin: Number(payload.freeMargin) || 0,
      floatingPL: Number(payload.floatingPL) || 0,
      drawdownPct: Number(payload.drawdownPct) || 0,
      todayProfit: Number(payload.todayProfit) || 0,
      openBuyCount: Number(payload.openBuyCount) || 0,
      openSellCount: Number(payload.openSellCount) || 0,
      pendingCount: Number(payload.pendingCount) || 0,
      openBuyLots: Number(payload.openBuyLots) || 0,
      openSellLots: Number(payload.openSellLots) || 0,
      activeModule: DEFAULT_MODULE_ID,
      targetModule: DEFAULT_MODULE_ID,
      state: String(payload.state || 'RUNNING').slice(0, 32),
      stateLabel: String(payload.stateLabel || 'ONLINE').slice(0, 64),
      stateReason: String(payload.stateReason || '').slice(0, 160),
      equityGuardTriggered: Boolean(payload.equityGuardTriggered),
      lastAckCommandId: Number(payload.lastAckCommandId) || 0,
      receivedAt: now
    };

    if (!prev) {
      this.addLog(pairId, 'success', `[${pairId}] MT5 terhubung: Akun #${clean.accountNumber} (${clean.symbol}, Balance ${clean.balance.toFixed(2)} ${clean.accountCurrency}).`);
    } else {
      if (!prev.equityGuardTriggered && clean.equityGuardTriggered) {
        this.addLog(pairId, 'danger', `[${pairId}] EQUITY GUARD AKTIF! ${clean.stateReason || 'Batas Max Drawdown tersentuh.'}`);
      }
      if (prev.state !== 'DAILY_LOSS' && clean.state === 'DAILY_LOSS') {
        this.addLog(pairId, 'danger', `[${pairId}] BATAS RUGI HARIAN TERCAPAI! ${clean.stateReason || 'Close All & Stop sampai besok.'}`);
      }
      if (prev.state !== 'TARGET_HIT' && clean.state === 'TARGET_HIT') {
        this.addLog(pairId, 'success', `[${pairId}] Target profit harian tercapai! Semua layer ${clean.symbol} ditutup (Net ${clean.todayProfit.toFixed(2)} ${clean.accountCurrency}).`);
      }
    }

    if (slot.pendingCommand && clean.lastAckCommandId >= slot.pendingCommand.id) {
      this.addLog(pairId, 'success', `[${pairId}] Perintah ${slot.pendingCommand.type} dikonfirmasi selesai oleh MT5.`);
      slot.pendingCommand = null;
    }

    slot.telemetry = clean;
    this.save();

    return {
      ok: true,
      pairId,
      serverTime: new Date(now).toISOString(),
      config: slot.config,
      pendingCommand: slot.pendingCommand
    };
  }
}

function clampNum(val, min, max, fallback) {
  const n = Number(val);
  if (!Number.isFinite(n)) return fallback;
  return Math.round(Math.min(max, Math.max(min, n)) * 10000) / 10000;
}

function clampInt(val, min, max, fallback) {
  const n = Math.round(Number(val));
  if (!Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, n));
}

function isValidHHMM(str) {
  return typeof str === 'string' && /^([01]\d|2[0-3]):[0-5]\d$/.test(str);
}

module.exports = { StateStore, MODULE_META, PAIR_META, resolvePairId };
