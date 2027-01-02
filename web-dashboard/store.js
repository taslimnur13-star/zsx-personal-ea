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
    id: 'MOD_STOP_BREAKOUT',
    code: '01',
    name: 'BUY/SELL STOP GRID',
    shortTag: '10+10 PYRAMID • OCO • BASKET TP',
    description: 'Pasang 10 Buy Stop di atas & 10 Sell Stop di bawah harga berjarak rata, OCO hapus grid lawan, Basket TP/SL & BE/Trail SL+.'
  },
  {
    id: 'MOD_LIMIT_BOUNCE',
    code: '02',
    name: 'BUY/SELL LIMIT',
    shortTag: 'BOUNCE ENGINE • OCO • SMART TRAIL',
    description: 'Pasang Buy Limit di bawah harga & Sell Limit di atas harga, OCO hapus sisi lawan, BE + Trailing SL+, dan cooldown disiplin.'
  },
  {
    id: 'MOD_RSI_99_9',
    code: '03',
    name: 'RSI 99-9',
    shortTag: 'ENTRY+5 LIMIT • TP RSI LAWAN',
    description: 'Entry BUY + pasang 5 BUY LIMIT di RSI <= 9 dan TP di RSI >= 99 (begitu sebaliknya untuk SELL).'
  },
  {
    id: 'MOD_GILINGAN_RECOVERY',
    code: '04',
    name: 'GILINGAN RECOVERY',
    shortTag: 'SPLIT LAYER • RSI 3 (20/75)',
    description: 'Cut Loss total lot dibagi rata per maxLayers saat Recovery dengan jarak layer lebih lebar.'
  },
  {
    id: 'MOD_OB_STAR',
    code: '05',
    name: 'OB STAR (SMC)',
    shortTag: 'BOS/CHoCH • FVG • SWEEP',
    description: 'Order Block limit entry dengan skor bintang (1-3), target likuiditas PDH/PDL/Swing, dan risk % balance.'
  },
  {
    id: 'MOD_RSI_ZONE',
    code: '06',
    name: 'RSI ZONE 15/85',
    shortTag: 'BUY/FULL BUY • TP RSI 50',
    description: 'Cicil BUY di RSI <= 15 (FULL <= 10), cicil SELL di RSI >= 85 (FULL >= 90), tutup semua saat kembali ke RSI 50 & profit.'
  },
  {
    id: 'MOD_MACD_ZONE',
    code: '07',
    name: 'MACD 5/10/85/90',
    shortTag: 'MACD 12/26/9 • MARKET+LIMIT',
    description: 'MACD skala 0-100: entry BUY + Buy Limit di 10 & 5, entry SELL + Sell Limit di 85 & 90, TP di garis tengah 50.'
  }
];

const VALID_MODULE_IDS = new Set(MODULE_META.map((m) => m.id));
const DEFAULT_MODULE_ID = 'MOD_STOP_BREAKOUT';

function createDefaultConfig(pairId = DEFAULT_PAIR_ID) {
  const isBtc = resolvePairId(pairId) === 'BTCUSD';
  return {
    power: true,
    stopMode: 'SAFE',
    targetModule: DEFAULT_MODULE_ID,
    maxSpreadPoints: isBtc ? 6000 : 400,
    dailyTarget: {
      enabled: true,
      targetUSC: 1000,
      layerCloseMinLayers: 5,
      layerClosePct: 10
    },
    equityGuard: {
      enabled: true,
      maxDDPct: 25,
      action: 'CLOSE_AND_LOCK'
    },
    schedule: {
      enabled: false,
      utcOffsetHours: 7,
      startTime: '07:00',
      endTime: '19:00'
    },
    params: {
      MOD_STOP_BREAKOUT: {
        lotSize: 0.01,
        layersPerSide: 10,
        entryOffsetPips: isBtc ? 50.0 : 5.0,
        gridStepPips: isBtc ? 30.0 : 3.0,
        stopLossPips: 0.0,
        takeProfitPips: 0.0,
        basketTpMoney: 0.0,
        basketSlMoney: 0.0,
        ocoEnabled: true,
        trailStartPips: isBtc ? 80.0 : 8.0,
        beLockPips: isBtc ? 20.0 : 2.0,
        trailStepPips: isBtc ? 40.0 : 4.0,
        cooldownSec: 10,
        maxPendingAgeSec: 180,
        h1CycleEnabled: true,
        h1CloseMinute: 49,
        h1OpenMinute: 1
      },
      MOD_LIMIT_BOUNCE: {
        lotSize: 0.01,
        entryOffsetPips: isBtc ? 150.0 : 15.0,
        stopLossPips: isBtc ? 200.0 : 20.0,
        takeProfitPips: isBtc ? 350.0 : 35.0,
        ocoEnabled: true,
        followPrice: true,
        trailStartPips: isBtc ? 120.0 : 12.0,
        beLockPips: isBtc ? 30.0 : 3.0,
        trailStepPips: isBtc ? 80.0 : 8.0,
        cooldownSec: 15,
        maxTradesPerDay: 0,
        maxPendingAgeSec: 180
      },
      MOD_RSI_99_9: {
        baseLot: 0.01,
        timeframeMinutes: 1,
        rsiPeriod: 3,
        rsiBuyLevel: 5.0,
        rsiBuyReentryLevel: 1.0,
        rsiResetLevel: 50.0,
        rsiSellLevel: 95.0,
        rsiSellReentryLevel: 99.0,
        rsiHookDelta: 2.0,
        maxLayers: 5,
        layerStepUSD: isBtc ? 60.0 : 0.55,
        stepMultiplier: 1.5,
        deepStepUSD: isBtc ? 250.0 : 2.5,
        layerCooldownSec: 60,
        trailStartPips: isBtc ? 100.0 : 10.0,
        trailDistancePips: isBtc ? 50.0 : 5.0,
        cooldownSec: 3
      },
      MOD_GILINGAN_RECOVERY: {
        baseLot: 0.01,
        timeframeMinutes: 1,
        rsiPeriod: 3,
        rsiBuyLevel: 20.0,
        rsiSellLevel: 75.0,
        pendingOffsetPips: isBtc ? 50.0 : 5.0,
        layerStepUSD: isBtc ? 60.0 : 0.55,
        recoveryLayerStepUSD: isBtc ? 120.0 : 1.1,
        maxLayers: 5,
        maxLot: 1.0,
        cutLossStepUSD: isBtc ? 120.0 : 1.1,
        recoveryTriggerPips: isBtc ? 60.0 : 6.0,
        tpPips: isBtc ? 120.0 : 10.0,
        slPlusLockPips: isBtc ? 25.0 : 2.0,
        slPlusTrailPips: isBtc ? 45.0 : 4.0,
        cooldownSec: 3
      },
      MOD_OB_STAR: {
        timeframeMinutes: 15,
        swingLen: 5,
        lookbackBars: 200,
        minStars: 2,
        riskPct: 1.0,
        fixedLot: 0.0,
        minRR: 2.0,
        slBufferATR: 0.1,
        expiryBars: 32,
        beAtRR: 1.0,
        rrFallback: true
      },
      MOD_RSI_ZONE: {
        baseLot: 0.01,
        timeframeMinutes: 1,
        rsiPeriod: 14,
        buyLevel: 15.0,
        fullBuyLevel: 10.0,
        sellLevel: 85.0,
        fullSellLevel: 90.0,
        tpLevel: 50.0,
        maxNormalLayers: 4,
        maxTotalLayers: 8,
        layerStepUSD: isBtc ? 100.0 : 1.0,
        layerCooldownSec: 15,
        minProfitMoney: 0.0,
        cooldownSec: 5
      },
      MOD_MACD_ZONE: {
        baseLot: 0.01,
        timeframeMinutes: 15,
        fastEMA: 12,
        slowEMA: 26,
        signalSMA: 9,
        normBars: 120,
        buyLevel: 10.0,
        deepBuyLevel: 5.0,
        sellLevel: 85.0,
        deepSellLevel: 90.0,
        tpLevel: 50.0,
        limitLayers: 4,
        limitStepUSD: isBtc ? 100.0 : 1.0,
        maxTotalLayers: 10,
        minProfitMoney: 0.0,
        cooldownSec: 5
      }
    }
  };
}

function createDefaultPairSlot(pairId) {
  const pid = resolvePairId(pairId);
  const label = pid === 'BTCUSD' ? 'BTCUSD' : 'XAUUSD';
  return {
    config: createDefaultConfig(pid),
    telemetry: null,
    equityCurve: [],
    dailyHistory: [],
    pendingCommand: null,
    commandSeq: 0,
    activityLog: [
      {
        id: 1,
        time: new Date().toISOString(),
        level: 'info',
        message: `Slot ${label} v6.0 siap (BUY/SELL STOP Order Engine + Gilingan Recovery).`
      }
    ]
  };
}

function createDefaultState() {
  return {
    schemaVersion: 6,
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
  if (!VALID_MODULE_IDS.has(cfg.targetModule)) {
    cfg.targetModule = DEFAULT_MODULE_ID;
  }

  let tel = rawSlot.telemetry || null;
  if (tel && typeof tel === 'object') {
    if (!VALID_MODULE_IDS.has(tel.activeModule)) tel.activeModule = cfg.targetModule;
    if (!VALID_MODULE_IDS.has(tel.targetModule)) tel.targetModule = cfg.targetModule;
    if (!Array.isArray(tel.activePositions)) tel.activePositions = [];
  } else {
    tel = null;
  }

  const curve = Array.isArray(rawSlot.equityCurve)
    ? rawSlot.equityCurve.filter((n) => Number.isFinite(Number(n))).map(Number).slice(-48)
    : [];

  const dailyHistory = Array.isArray(rawSlot.dailyHistory)
    ? rawSlot.dailyHistory
        .filter((d) => d && typeof d === 'object' && /^\d{4}-\d{2}-\d{2}$/.test(String(d.date || '')))
        .map((d) => ({
          date: String(d.date),
          profit: Number(d.profit) || 0,
          trades: Math.max(0, Math.round(Number(d.trades) || 0)),
          wins: Math.max(0, Math.round(Number(d.wins) || 0)),
          maxDrawdownPct: Math.max(0, Number(d.maxDrawdownPct) || 0),
          maxFloatingLoss: Math.min(0, Number(d.maxFloatingLoss) || 0),
          balance: Number(d.balance) || 0,
          updatedAt: String(d.updatedAt || '')
        }))
        .sort((a, b) => b.date.localeCompare(a.date))
        .slice(0, 60)
    : [];

  return {
    config: cfg,
    telemetry: tel,
    equityCurve: curve,
    dailyHistory,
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
      let loaded;
      if (raw && raw.pairs && typeof raw.pairs === 'object') {
        loaded = {
          schemaVersion: 7,
          pairs: {
            XAUUSD: sanitizeSlot('XAUUSD', raw.pairs.XAUUSD),
            BTCUSD: sanitizeSlot('BTCUSD', raw.pairs.BTCUSD)
          }
        };
      } else {
        const legacyPairId = resolvePairId(raw?.telemetry?.symbol || DEFAULT_PAIR_ID);
        loaded = {
          schemaVersion: 7,
          pairs: {
            XAUUSD: legacyPairId === 'XAUUSD' ? sanitizeSlot('XAUUSD', raw) : createDefaultPairSlot('XAUUSD'),
            BTCUSD: legacyPairId === 'BTCUSD' ? sanitizeSlot('BTCUSD', raw) : createDefaultPairSlot('BTCUSD')
          }
        };
      }
      // Saat upgrade dari schema < 6, aktifkan modul default baru MOD_STOP_BREAKOUT
      if (!raw || Number(raw.schemaVersion || 0) < 6) {
        loaded.pairs.XAUUSD.config.targetModule = DEFAULT_MODULE_ID;
        loaded.pairs.BTCUSD.config.targetModule = DEFAULT_MODULE_ID;
      }
      // Saat upgrade dari schema < 7, migrasikan MOD_STOP_BREAKOUT ke default Stop Grid 10+10
      if (!raw || Number(raw.schemaVersion || 0) < 7) {
        loaded.pairs.XAUUSD.config.params.MOD_STOP_BREAKOUT = createDefaultConfig('XAUUSD').params.MOD_STOP_BREAKOUT;
        loaded.pairs.BTCUSD.config.params.MOD_STOP_BREAKOUT = createDefaultConfig('BTCUSD').params.MOD_STOP_BREAKOUT;
      }
      // Pengaman BTCUSD: jika maxSpreadPoints tersisa < 1000 (skala XAU 400), otomatis naikkan ke 6000
      if (loaded.pairs.BTCUSD.config.maxSpreadPoints < 1000) {
        loaded.pairs.BTCUSD.config.maxSpreadPoints = 6000;
        this._saveRaw(loaded);
      } else {
        this._saveRaw(loaded);
      }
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
        activeModule: tel?.activeModule || slot.config.targetModule,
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
    const todayDate = getLocalDateKey(now, slot.config?.schedule?.utcOffsetHours);
    const dailyHistory = Array.isArray(slot.dailyHistory) ? slot.dailyHistory : [];
    const todayEntry = dailyHistory.find((d) => d.date === todayDate) || null;

    return {
      pairId,
      pairMeta: PAIR_META.find((p) => p.id === pairId) || PAIR_META[0],
      pairs: this.getPairsSummary(),
      modules: MODULE_META,
      config: slot.config,
      telemetry: tel,
      equityCurve: slot.equityCurve || [],
      dailyHistory,
      todayDate,
      todayMaxDrawdownPct: todayEntry ? todayEntry.maxDrawdownPct : 0,
      todayMaxFloatingLoss: todayEntry ? todayEntry.maxFloatingLoss : 0,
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
      changes.push(`[${pairId}] System ${cfg.power ? 'RUNNING' : (cfg.stopMode === 'HARD_LOCK' ? 'LOCKED' : 'SAFE STOP')}`);
    }

    if (patch.stopMode === 'SAFE' || patch.stopMode === 'HARD_LOCK') {
      if (patch.stopMode !== cfg.stopMode) {
        cfg.stopMode = patch.stopMode;
        changes.push(`[${pairId}] Stop mode -> ${cfg.stopMode}`);
      }
    }

    if (patch.targetModule && VALID_MODULE_IDS.has(patch.targetModule) && patch.targetModule !== cfg.targetModule) {
      cfg.targetModule = patch.targetModule;
      const meta = MODULE_META.find((m) => m.id === cfg.targetModule);
      changes.push(`[${pairId}] Engine beralih ke ${meta ? meta.name : cfg.targetModule}`);
    }

    if (patch.maxSpreadPoints !== undefined) {
      const v = clampNum(patch.maxSpreadPoints, 0, 50000, cfg.maxSpreadPoints);
      if (v !== cfg.maxSpreadPoints) {
        cfg.maxSpreadPoints = v;
        changes.push(`[${pairId}] Max Spread -> ${v} pts`);
      }
    }

    if (patch.dailyTarget && typeof patch.dailyTarget === 'object') {
      if (typeof patch.dailyTarget.enabled === 'boolean') cfg.dailyTarget.enabled = patch.dailyTarget.enabled;
      if (patch.dailyTarget.targetUSC !== undefined) {
        cfg.dailyTarget.targetUSC = clampNum(patch.dailyTarget.targetUSC, 10, 100000000, cfg.dailyTarget.targetUSC);
      }
      if (patch.dailyTarget.layerCloseMinLayers !== undefined) {
        cfg.dailyTarget.layerCloseMinLayers = clampInt(patch.dailyTarget.layerCloseMinLayers, 0, 30, cfg.dailyTarget.layerCloseMinLayers);
      }
      if (patch.dailyTarget.layerClosePct !== undefined) {
        cfg.dailyTarget.layerClosePct = clampNum(patch.dailyTarget.layerClosePct, 0, 100, cfg.dailyTarget.layerClosePct);
      }
      changes.push(`[${pairId}] Target harian: ${cfg.dailyTarget.enabled ? cfg.dailyTarget.targetUSC : 'OFF'} (Quick-Close ${cfg.dailyTarget.layerCloseMinLayers}L @ ${cfg.dailyTarget.layerClosePct}%)`);
    }

    if (patch.equityGuard && typeof patch.equityGuard === 'object') {
      if (typeof patch.equityGuard.enabled === 'boolean') cfg.equityGuard.enabled = patch.equityGuard.enabled;
      if (patch.equityGuard.maxDDPct !== undefined) {
        cfg.equityGuard.maxDDPct = clampNum(patch.equityGuard.maxDDPct, 1, 95, cfg.equityGuard.maxDDPct);
      }
      if (patch.equityGuard.action === 'CLOSE_AND_LOCK' || patch.equityGuard.action === 'HARD_LOCK_ONLY') {
        cfg.equityGuard.action = patch.equityGuard.action;
      }
      changes.push(`[${pairId}] Risk Guard: ${cfg.equityGuard.enabled ? `Max ${cfg.equityGuard.maxDDPct}%` : 'OFF'}`);
    }

    if (patch.schedule && typeof patch.schedule === 'object') {
      if (typeof patch.schedule.enabled === 'boolean') cfg.schedule.enabled = patch.schedule.enabled;
      if (patch.schedule.utcOffsetHours !== undefined) {
        cfg.schedule.utcOffsetHours = clampInt(patch.schedule.utcOffsetHours, -12, 14, cfg.schedule.utcOffsetHours);
      }
      if (isValidHHMM(patch.schedule.startTime)) cfg.schedule.startTime = patch.schedule.startTime;
      if (isValidHHMM(patch.schedule.endTime)) cfg.schedule.endTime = patch.schedule.endTime;
      changes.push(`[${pairId}] Session: ${cfg.schedule.enabled ? `${cfg.schedule.startTime}-${cfg.schedule.endTime} UTC+${cfg.schedule.utcOffsetHours}` : '24H'}`);
    }

    if (patch.params && typeof patch.params === 'object') {
      if (patch.params.MOD_STOP_BREAKOUT && typeof patch.params.MOD_STOP_BREAKOUT === 'object') {
        const sb = cfg.params.MOD_STOP_BREAKOUT;
        const inc = patch.params.MOD_STOP_BREAKOUT;
        sb.lotSize = clampNum(inc.lotSize, 0.01, 50.0, sb.lotSize);
        sb.layersPerSide = clampInt(inc.layersPerSide, 1, 30, sb.layersPerSide);
        sb.entryOffsetPips = clampNum(inc.entryOffsetPips, 0.5, 5000.0, sb.entryOffsetPips);
        sb.gridStepPips = clampNum(inc.gridStepPips, 0.5, 5000.0, sb.gridStepPips);
        sb.stopLossPips = clampNum(inc.stopLossPips, 0.0, 5000.0, sb.stopLossPips);
        sb.takeProfitPips = clampNum(inc.takeProfitPips, 0.0, 10000.0, sb.takeProfitPips);
        sb.basketTpMoney = clampNum(inc.basketTpMoney, 0.0, 100000000.0, sb.basketTpMoney);
        sb.basketSlMoney = clampNum(inc.basketSlMoney, 0.0, 100000000.0, sb.basketSlMoney);
        if (typeof inc.ocoEnabled === 'boolean') sb.ocoEnabled = inc.ocoEnabled;
        sb.trailStartPips = clampNum(inc.trailStartPips, 0.0, 5000.0, sb.trailStartPips);
        sb.beLockPips = clampNum(inc.beLockPips, 0.0, 5000.0, sb.beLockPips);
        sb.trailStepPips = clampNum(inc.trailStepPips, 0.0, 5000.0, sb.trailStepPips);
        sb.cooldownSec = clampInt(inc.cooldownSec, 0, 3600, sb.cooldownSec);
        sb.maxPendingAgeSec = clampInt(inc.maxPendingAgeSec, 0, 7200, sb.maxPendingAgeSec);
        if (typeof inc.h1CycleEnabled === 'boolean') sb.h1CycleEnabled = inc.h1CycleEnabled;
        sb.h1CloseMinute = clampInt(inc.h1CloseMinute, 1, 59, sb.h1CloseMinute);
        sb.h1OpenMinute = clampInt(inc.h1OpenMinute, 0, Math.max(0, sb.h1CloseMinute - 1), sb.h1OpenMinute);
        changes.push(`[${pairId}] STOP GRID disimpan (${sb.layersPerSide}+${sb.layersPerSide}L, Lot ${sb.lotSize}, Offset ${sb.entryOffsetPips}p, Step ${sb.gridStepPips}p, H1:${sb.h1CycleEnabled ? `ON M${sb.h1OpenMinute}->M${sb.h1CloseMinute}` : 'OFF'})`);
      }

      if (patch.params.MOD_LIMIT_BOUNCE && typeof patch.params.MOD_LIMIT_BOUNCE === 'object') {
        const lb = cfg.params.MOD_LIMIT_BOUNCE;
        const inc = patch.params.MOD_LIMIT_BOUNCE;
        lb.lotSize = clampNum(inc.lotSize, 0.01, 50.0, lb.lotSize);
        lb.entryOffsetPips = clampNum(inc.entryOffsetPips, 1.0, 5000.0, lb.entryOffsetPips);
        lb.stopLossPips = clampNum(inc.stopLossPips, 0.0, 5000.0, lb.stopLossPips);
        lb.takeProfitPips = clampNum(inc.takeProfitPips, 0.0, 10000.0, lb.takeProfitPips);
        if (typeof inc.ocoEnabled === 'boolean') lb.ocoEnabled = inc.ocoEnabled;
        if (typeof inc.followPrice === 'boolean') lb.followPrice = inc.followPrice;
        lb.trailStartPips = clampNum(inc.trailStartPips, 0.0, 5000.0, lb.trailStartPips);
        lb.beLockPips = clampNum(inc.beLockPips, 0.0, 5000.0, lb.beLockPips);
        lb.trailStepPips = clampNum(inc.trailStepPips, 0.0, 5000.0, lb.trailStepPips);
        lb.cooldownSec = clampInt(inc.cooldownSec, 0, 3600, lb.cooldownSec);
        lb.maxTradesPerDay = clampInt(inc.maxTradesPerDay, 0, 500, lb.maxTradesPerDay);
        lb.maxPendingAgeSec = clampInt(inc.maxPendingAgeSec, 0, 7200, lb.maxPendingAgeSec);
        changes.push(`[${pairId}] BUY/SELL LIMIT disimpan (Lot ${lb.lotSize}, Offset ${lb.entryOffsetPips}p, SL ${lb.stopLossPips}p, TP ${lb.takeProfitPips}p)`);
      }

      if (patch.params.MOD_RSI_99_9 && typeof patch.params.MOD_RSI_99_9 === 'object') {
        const r9 = cfg.params.MOD_RSI_99_9;
        const inc = patch.params.MOD_RSI_99_9;
        r9.baseLot = clampNum(inc.baseLot, 0.01, 50.0, r9.baseLot);
        if ([1, 5, 15, 30, 60, 240].includes(Number(inc.timeframeMinutes))) {
          r9.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        r9.rsiPeriod = clampInt(inc.rsiPeriod, 2, 100, r9.rsiPeriod);
        r9.rsiBuyLevel = clampNum(inc.rsiBuyLevel, 1.0, 99.0, r9.rsiBuyLevel);
        r9.rsiBuyReentryLevel = clampNum(inc.rsiBuyReentryLevel, 0.1, 99.0, r9.rsiBuyReentryLevel);
        r9.rsiResetLevel = clampNum(inc.rsiResetLevel, 1.0, 99.0, r9.rsiResetLevel);
        r9.rsiSellLevel = clampNum(inc.rsiSellLevel, 1.0, 99.0, r9.rsiSellLevel);
        r9.rsiSellReentryLevel = clampNum(inc.rsiSellReentryLevel, 1.0, 99.9, r9.rsiSellReentryLevel);
        r9.rsiHookDelta = clampNum(inc.rsiHookDelta, 0.0, 20.0, r9.rsiHookDelta);
        r9.maxLayers = clampInt(inc.maxLayers, 1, 30, r9.maxLayers);
        r9.layerStepUSD = clampNum(inc.layerStepUSD, 0.05, 10000.0, r9.layerStepUSD);
        r9.stepMultiplier = clampNum(inc.stepMultiplier, 1.0, 3.0, r9.stepMultiplier);
        r9.deepStepUSD = clampNum(inc.deepStepUSD, 0.0, 10000.0, r9.deepStepUSD);
        r9.layerCooldownSec = clampInt(inc.layerCooldownSec, 0, 600, r9.layerCooldownSec);
        r9.trailStartPips = clampNum(inc.trailStartPips, 1.0, 5000.0, r9.trailStartPips);
        r9.trailDistancePips = clampNum(inc.trailDistancePips, 1.0, 5000.0, r9.trailDistancePips);
        r9.cooldownSec = clampInt(inc.cooldownSec, 0, 300, r9.cooldownSec);
        changes.push(`[${pairId}] RSI 99-9 disimpan (BUY ${r9.rsiBuyLevel}->${r9.rsiResetLevel}->${r9.rsiBuyReentryLevel}, SELL ${r9.rsiSellLevel}->${r9.rsiResetLevel}->${r9.rsiSellReentryLevel}, Trail ${r9.trailStartPips}/${r9.trailDistancePips}p)`);
      }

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
        gr.pendingOffsetPips = clampNum(inc.pendingOffsetPips, 1.0, 5000.0, gr.pendingOffsetPips);
        gr.layerStepUSD = clampNum(inc.layerStepUSD, 0.05, 10000.0, gr.layerStepUSD);
        gr.recoveryLayerStepUSD = clampNum(inc.recoveryLayerStepUSD, 0.05, 10000.0, gr.recoveryLayerStepUSD);
        gr.maxLayers = clampInt(inc.maxLayers, 1, 30, gr.maxLayers);
        gr.maxLot = clampNum(inc.maxLot, 0.01, 100.0, gr.maxLot);
        if (gr.maxLot < gr.baseLot) gr.maxLot = gr.baseLot;
        gr.cutLossStepUSD = clampNum(inc.cutLossStepUSD, 0.0, 10000.0, gr.cutLossStepUSD);
        gr.recoveryTriggerPips = clampNum(inc.recoveryTriggerPips, 1.0, 10000.0, gr.recoveryTriggerPips);
        gr.tpPips = clampNum(inc.tpPips, 0.0, 10000.0, gr.tpPips);
        gr.slPlusLockPips = clampNum(inc.slPlusLockPips, 0.5, 10000.0, gr.slPlusLockPips);
        gr.slPlusTrailPips = clampNum(inc.slPlusTrailPips, 0.0, 10000.0, gr.slPlusTrailPips);
        gr.cooldownSec = clampInt(inc.cooldownSec, 0, 300, gr.cooldownSec);
        changes.push(`[${pairId}] GILINGAN RECOVERY disimpan (Lot ${gr.baseLot}, Step ${gr.layerStepUSD}/Rec ${gr.recoveryLayerStepUSD}, Max ${gr.maxLayers}L)`);
      }

      if (patch.params.MOD_OB_STAR && typeof patch.params.MOD_OB_STAR === 'object') {
        const ob = cfg.params.MOD_OB_STAR;
        const inc = patch.params.MOD_OB_STAR;
        if ([1, 5, 15, 30, 60, 240].includes(Number(inc.timeframeMinutes))) {
          ob.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        ob.swingLen = clampInt(inc.swingLen, 1, 20, ob.swingLen);
        ob.lookbackBars = clampInt(inc.lookbackBars, 50, 500, ob.lookbackBars);
        ob.minStars = clampInt(inc.minStars, 1, 3, ob.minStars);
        ob.riskPct = clampNum(inc.riskPct, 0.1, 10.0, ob.riskPct);
        ob.fixedLot = clampNum(inc.fixedLot, 0.0, 50.0, ob.fixedLot);
        ob.minRR = clampNum(inc.minRR, 0.5, 10.0, ob.minRR);
        ob.slBufferATR = clampNum(inc.slBufferATR, 0.0, 2.0, ob.slBufferATR);
        ob.expiryBars = clampInt(inc.expiryBars, 1, 200, ob.expiryBars);
        ob.beAtRR = clampNum(inc.beAtRR, 0.0, 10.0, ob.beAtRR);
        if (typeof inc.rrFallback === 'boolean') ob.rrFallback = inc.rrFallback;
        changes.push(`[${pairId}] OB STAR disimpan (M${ob.timeframeMinutes}, *>=${ob.minStars}, RR>=${ob.minRR}, ${ob.fixedLot > 0 ? `Lot ${ob.fixedLot}` : `Risk ${ob.riskPct}%`})`);
      }

      if (patch.params.MOD_RSI_ZONE && typeof patch.params.MOD_RSI_ZONE === 'object') {
        const zn = cfg.params.MOD_RSI_ZONE;
        const inc = patch.params.MOD_RSI_ZONE;
        zn.baseLot = clampNum(inc.baseLot, 0.01, 50.0, zn.baseLot);
        if ([1, 5, 15, 30, 60, 240].includes(Number(inc.timeframeMinutes))) {
          zn.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        zn.rsiPeriod = clampInt(inc.rsiPeriod, 2, 100, zn.rsiPeriod);
        zn.buyLevel = clampNum(inc.buyLevel, 1.0, 49.0, zn.buyLevel);
        zn.fullBuyLevel = clampNum(inc.fullBuyLevel, 0.5, zn.buyLevel, zn.fullBuyLevel);
        zn.sellLevel = clampNum(inc.sellLevel, 51.0, 99.0, zn.sellLevel);
        zn.fullSellLevel = clampNum(inc.fullSellLevel, zn.sellLevel, 99.5, zn.fullSellLevel);
        zn.tpLevel = clampNum(inc.tpLevel, 20.0, 80.0, zn.tpLevel);
        zn.maxNormalLayers = clampInt(inc.maxNormalLayers, 1, 30, zn.maxNormalLayers);
        zn.maxTotalLayers = clampInt(inc.maxTotalLayers, zn.maxNormalLayers, 30, zn.maxTotalLayers);
        zn.layerStepUSD = clampNum(inc.layerStepUSD, 0.05, 10000.0, zn.layerStepUSD);
        zn.layerCooldownSec = clampInt(inc.layerCooldownSec, 0, 600, zn.layerCooldownSec);
        zn.minProfitMoney = clampNum(inc.minProfitMoney, 0.0, 100000000.0, zn.minProfitMoney);
        zn.cooldownSec = clampInt(inc.cooldownSec, 0, 300, zn.cooldownSec);
        changes.push(`[${pairId}] RSI ZONE disimpan (BUY ${zn.buyLevel}/${zn.fullBuyLevel}, SELL ${zn.sellLevel}/${zn.fullSellLevel}, TP ${zn.tpLevel}, ${zn.maxNormalLayers}/${zn.maxTotalLayers}L)`);
      }

      if (patch.params.MOD_MACD_ZONE && typeof patch.params.MOD_MACD_ZONE === 'object') {
        const mc = cfg.params.MOD_MACD_ZONE;
        const inc = patch.params.MOD_MACD_ZONE;
        mc.baseLot = clampNum(inc.baseLot, 0.01, 50.0, mc.baseLot);
        if ([1, 5, 15, 30, 60, 240].includes(Number(inc.timeframeMinutes))) {
          mc.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        mc.fastEMA = clampInt(inc.fastEMA, 2, 100, mc.fastEMA);
        mc.slowEMA = clampInt(inc.slowEMA, mc.fastEMA + 1, 200, mc.slowEMA);
        mc.signalSMA = clampInt(inc.signalSMA, 2, 100, mc.signalSMA);
        mc.normBars = clampInt(inc.normBars, 20, 500, mc.normBars);
        mc.buyLevel = clampNum(inc.buyLevel, 1.0, 49.0, mc.buyLevel);
        mc.deepBuyLevel = clampNum(inc.deepBuyLevel, 0.5, mc.buyLevel, mc.deepBuyLevel);
        mc.sellLevel = clampNum(inc.sellLevel, 51.0, 99.0, mc.sellLevel);
        mc.deepSellLevel = clampNum(inc.deepSellLevel, mc.sellLevel, 99.5, mc.deepSellLevel);
        mc.tpLevel = clampNum(inc.tpLevel, 20.0, 80.0, mc.tpLevel);
        mc.limitLayers = clampInt(inc.limitLayers, 0, 15, mc.limitLayers);
        mc.limitStepUSD = clampNum(inc.limitStepUSD, 0.05, 10000.0, mc.limitStepUSD);
        mc.maxTotalLayers = clampInt(inc.maxTotalLayers, 1, 30, mc.maxTotalLayers);
        mc.minProfitMoney = clampNum(inc.minProfitMoney, 0.0, 100000000.0, mc.minProfitMoney);
        mc.cooldownSec = clampInt(inc.cooldownSec, 0, 300, mc.cooldownSec);
        changes.push(`[${pairId}] MACD ZONE disimpan (M${mc.timeframeMinutes}, BUY ${mc.buyLevel}/${mc.deepBuyLevel}, SELL ${mc.sellLevel}/${mc.deepSellLevel}, TP ${mc.tpLevel}, +${mc.limitLayers} LM)`);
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
      this.addLog(pairId, 'warn', `[${pairId}] CLOSE ALL dikirim ke MT5.`);
    } else if (type === 'RESET_GUARD') {
      this.addLog(pairId, 'info', `[${pairId}] RESET GUARD dikirim ke MT5.`);
    }

    this.save();
    return this.getPublicState(pairId);
  }

  ingestTelemetry(payload) {
    const { pairId, slot } = this._getSlot(payload?.pairId || payload?.symbol);
    const prev = slot.telemetry;
    const now = Date.now();

    const activeMod = VALID_MODULE_IDS.has(payload.activeModule) ? payload.activeModule : slot.config.targetModule;
    const targetMod = VALID_MODULE_IDS.has(payload.targetModule) ? payload.targetModule : slot.config.targetModule;
    const rawPos = Array.isArray(payload.activePositions) ? payload.activePositions.slice(0, 8) : [];
    const activePositions = rawPos.map((p) => ({
      side: p?.side === 'SELL' ? 'SELL' : 'BUY',
      lot: Number(p?.lot) || 0,
      price: Number(p?.price) || 0,
      profit: Number(p?.profit) || 0
    }));

    const equity = Number(payload.equity) || 0;
    const clean = {
      pairId,
      accountNumber: Number(payload.accountNumber) || 0,
      accountCurrency: String(payload.accountCurrency || 'USC').slice(0, 16),
      symbol: String(payload.symbol || (pairId === 'BTCUSD' ? 'BTCUSDm' : 'XAUUSDm')).slice(0, 24),
      bid: Number(payload.bid) || 0,
      ask: Number(payload.ask) || 0,
      spreadPoints: Number(payload.spreadPoints) || 0,
      balance: Number(payload.balance) || 0,
      equity,
      freeMargin: Number(payload.freeMargin) || 0,
      floatingPL: Number(payload.floatingPL) || 0,
      drawdownPct: Number(payload.drawdownPct) || 0,
      todayProfit: Number(payload.todayProfit) || 0,
      todayTrades: Number(payload.todayTrades) || 0,
      todayWins: Number(payload.todayWins) || 0,
      allTimeProfit: Number(payload.allTimeProfit) || 0,
      allTimeTrades: Number(payload.allTimeTrades) || 0,
      allTimeWins: Number(payload.allTimeWins) || 0,
      startBalance: Number(payload.startBalance) || (Number(payload.balance) || 0),
      startDate: String(payload.startDate || '').slice(0, 24),
      buyStopPrice: Number(payload.buyStopPrice) || 0,
      sellStopPrice: Number(payload.sellStopPrice) || 0,
      buyLimitPrice: Number(payload.buyLimitPrice) || 0,
      sellLimitPrice: Number(payload.sellLimitPrice) || 0,
      cooldownLeftSec: Math.max(0, Math.round(Number(payload.cooldownLeftSec) || 0)),
      activePositions,
      openBuyCount: Number(payload.openBuyCount) || 0,
      openSellCount: Number(payload.openSellCount) || 0,
      pendingCount: Number(payload.pendingCount) || 0,
      openBuyLots: Number(payload.openBuyLots) || 0,
      openSellLots: Number(payload.openSellLots) || 0,
      activeModule: activeMod,
      targetModule: targetMod,
      state: String(payload.state || 'RUNNING').slice(0, 32),
      stateLabel: String(payload.stateLabel || 'RUNNING').slice(0, 64),
      stateReason: String(payload.stateReason || '').slice(0, 160),
      equityGuardTriggered: Boolean(payload.equityGuardTriggered),
      lastAckCommandId: Number(payload.lastAckCommandId) || 0,
      receivedAt: now
    };

    if (!Array.isArray(slot.equityCurve)) slot.equityCurve = [];
    if (equity > 0) {
      slot.equityCurve.push(Math.round(equity * 100) / 100);
      if (slot.equityCurve.length > 48) {
        slot.equityCurve = slot.equityCurve.slice(-48);
      }
    }

    if (!prev) {
      this.addLog(pairId, 'success', `[${pairId}] MT5 terhubung: #${clean.accountNumber} (${clean.symbol}).`);
    } else if (!prev.equityGuardTriggered && clean.equityGuardTriggered) {
      this.addLog(pairId, 'danger', `[${pairId}] RISK GUARD AKTIF! ${clean.stateReason}`);
    }

    if (slot.pendingCommand && clean.lastAckCommandId >= slot.pendingCommand.id) {
      this.addLog(pairId, 'success', `[${pairId}] ${slot.pendingCommand.type} dikonfirmasi MT5.`);
      slot.pendingCommand = null;
    }

    slot.telemetry = clean;

    // Catat riwayat Profit & Drawdown puncak harian (maks 60 hari)
    if (!Array.isArray(slot.dailyHistory)) slot.dailyHistory = [];
    const dateKey = getLocalDateKey(now, slot.config?.schedule?.utcOffsetHours);
    let dayRow = slot.dailyHistory.find((d) => d.date === dateKey);
    if (!dayRow) {
      dayRow = {
        date: dateKey,
        profit: 0,
        trades: 0,
        wins: 0,
        maxDrawdownPct: 0,
        maxFloatingLoss: 0,
        balance: clean.balance,
        updatedAt: new Date(now).toISOString()
      };
      slot.dailyHistory.unshift(dayRow);
    }
    dayRow.profit = clean.todayProfit;
    dayRow.trades = clean.todayTrades;
    dayRow.wins = clean.todayWins;
    dayRow.balance = clean.balance;
    if (clean.drawdownPct > dayRow.maxDrawdownPct) {
      dayRow.maxDrawdownPct = Math.round(clean.drawdownPct * 100) / 100;
    }
    if (clean.floatingPL < dayRow.maxFloatingLoss) {
      dayRow.maxFloatingLoss = Math.round(clean.floatingPL * 100) / 100;
    }
    dayRow.updatedAt = new Date(now).toISOString();
    slot.dailyHistory.sort((a, b) => b.date.localeCompare(a.date));
    if (slot.dailyHistory.length > 60) {
      slot.dailyHistory.length = 60;
    }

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

function getLocalDateKey(msTimestamp, utcOffsetHours = 7) {
  const offset = Number.isFinite(Number(utcOffsetHours)) ? Number(utcOffsetHours) : 7;
  const local = new Date(msTimestamp + offset * 3600 * 1000);
  const y = local.getUTCFullYear();
  const m = String(local.getUTCMonth() + 1).padStart(2, '0');
  const d = String(local.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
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
