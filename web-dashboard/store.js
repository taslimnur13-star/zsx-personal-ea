'use strict';

const fs = require('node:fs');
const path = require('node:path');

const DATA_DIR = path.join(__dirname, 'data');
const STATE_FILE = path.join(DATA_DIR, 'state.json');

const MODULE_META = [
  {
    id: 'MOD_GRID_SCALPER',
    code: '01',
    name: 'ZS-X GRID STOP SCALPER',
    shortTag: 'BUY/SELL STOP • 4 LAYER',
    description: 'Pasang Buy Stop & Sell Stop bersamaan 4 layer bertingkat menurun (0.04, 0.03, 0.02, 0.01), jarak 10 pips, TP +5 pips lewat layer terakhir, SL 10 pips, otomatis hapus semua layer saat kena TP/SL.'
  },
  {
    id: 'MOD_EMA_SCALPER',
    code: '02',
    name: 'ZS-X EMA SCALPER',
    shortTag: 'EMA • TP 2P • CUT -100 / BSK',
    description: 'Entry BUY di atas EMA & SELL di bawah EMA, TP 2 pips langsung buka lagi; Basket Exit close serentak saat >=2 layer net profit; Cut Sisi -100 jika entry terjauh/terbawah minus (sisi lawan tetap jalan); Cut Total -1.000.'
  },
  {
    id: 'MOD_CANDLE_MOMENTUM',
    code: '03',
    name: 'ZS-X CANDLE MOMENTUM',
    shortTag: 'MOMENTUM / TP + SL TRAIL',
    description: 'Deteksi candle momentum kuat (body besar & solid) lalu entry searah dengan TP & SL dalam pips yang bisa diatur + Trailing SL mengikuti momentum.'
  }
];

const VALID_MODULE_IDS = new Set(MODULE_META.map((m) => m.id));

function createDefaultState() {
  return {
    config: {
      power: true,
      stopMode: 'SAFE', // 'SAFE' | 'HARD_LOCK'
      targetModule: 'MOD_GRID_SCALPER',
      maxSpreadPoints: 400,
      dailyTarget: {
        enabled: true,
        targetUSC: 1000
      },
      equityGuard: {
        enabled: true,
        maxDDPct: 25,
        action: 'CLOSE_AND_LOCK' // 'CLOSE_AND_LOCK' | 'HARD_LOCK_ONLY'
      },
      schedule: {
        enabled: false,
        utcOffsetHours: 7,
        startTime: '07:00',
        endTime: '19:00'
      },
      params: {
        MOD_GRID_SCALPER: {
          baseLot: 0.04,
          lotStep: -0.01,
          layersPerSide: 4,
          stepPips: 10.0,
          tpAfterLastPips: 5.0,
          slPips: 10.0,
          cooldownSec: 3
        },
        MOD_EMA_SCALPER: {
          baseLot: 0.03,
          timeframeMinutes: 1,
          emaPeriod: 50,
          tpPips: 2.0,
          layerStepPips: 10.0,
          maxOpenPerSide: 10,
          maxSingleLoss: 100.0,
          maxFloatingLoss: 1000.0,
          basketExitEnabled: true,
          basketProfitUSC: 0.5,
          cooldownSec: 5
        },
        MOD_CANDLE_MOMENTUM: {
          baseLot: 0.03,
          timeframeMinutes: 5,
          minBodyPips: 15.0,
          minBodyRatioPct: 65.0,
          avgBodyBars: 10,
          bodyMultiplier: 1.5,
          useEmaFilter: true,
          emaPeriod: 50,
          tpPips: 15.0,
          slPips: 10.0,
          trailingEnabled: true,
          trailingStartPips: 8.0,
          trailingDistPips: 5.0,
          closeOnOppositeCandle: false,
          maxOpenPositions: 1
        }
      }
    },
    telemetry: null,
    pendingCommand: null,
    commandSeq: 0,
    activityLog: [
      {
        id: 1,
        time: new Date().toISOString(),
        level: 'info',
        message: 'Sistem ZS-X Personal Dashboard v1.60 siap (Grid Stop 4-Layer, EMA Scalper Cut Sisi -100 + Basket Exit & Candle Momentum).'
      }
    ]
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
      const cfg = deepMergeDefaults(def.config, raw.config);

      // Migrasi otomatis v1.40 -> v1.50 untuk Modul 01 (0.04 -> 0.03 -> 0.02 -> 0.01, 4 layer)
      const rawGrid = raw?.config?.params?.MOD_GRID_SCALPER;
      if (rawGrid && rawGrid.lotStep === undefined) {
        cfg.params.MOD_GRID_SCALPER.baseLot = def.config.params.MOD_GRID_SCALPER.baseLot;
        cfg.params.MOD_GRID_SCALPER.lotStep = def.config.params.MOD_GRID_SCALPER.lotStep;
        cfg.params.MOD_GRID_SCALPER.layersPerSide = def.config.params.MOD_GRID_SCALPER.layersPerSide;
      }

      // Migrasi otomatis jika sebelumnya aktif di modul lama yang sudah dihapus (misal MOD_TREND_BREAKOUT)
      if (!VALID_MODULE_IDS.has(cfg.targetModule)) {
        cfg.targetModule = 'MOD_GRID_SCALPER';
      }

      let tel = raw.telemetry || null;
      if (tel) {
        if (!VALID_MODULE_IDS.has(tel.activeModule)) tel.activeModule = 'MOD_GRID_SCALPER';
        if (!VALID_MODULE_IDS.has(tel.targetModule)) tel.targetModule = 'MOD_GRID_SCALPER';
      }

      const loaded = {
        config: cfg,
        telemetry: tel,
        pendingCommand: raw.pendingCommand || null,
        commandSeq: Number.isFinite(raw.commandSeq) ? raw.commandSeq : 0,
        activityLog: Array.isArray(raw.activityLog) ? raw.activityLog.slice(0, 60) : def.activityLog
      };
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

  addLog(level, message) {
    const entry = {
      id: Date.now() + Math.floor(Math.random() * 1000),
      time: new Date().toISOString(),
      level,
      message
    };
    this.state.activityLog.unshift(entry);
    if (this.state.activityLog.length > 60) {
      this.state.activityLog.length = 60;
    }
  }

  getModulesMeta() {
    return MODULE_META;
  }

  getPublicState() {
    const tel = this.state.telemetry;
    const now = Date.now();
    const lastSeenSec = tel && tel.receivedAt ? Math.max(0, Math.round((now - tel.receivedAt) / 1000)) : null;
    const eaOnline = lastSeenSec !== null && lastSeenSec <= 15;

    return {
      modules: MODULE_META,
      config: this.state.config,
      telemetry: tel,
      eaOnline,
      eaLastSeenSec: lastSeenSec,
      pendingCommand: this.state.pendingCommand,
      activityLog: this.state.activityLog
    };
  }

  updateConfig(patch) {
    const cfg = this.state.config;
    const changes = [];

    if (typeof patch.power === 'boolean' && patch.power !== cfg.power) {
      cfg.power = patch.power;
      changes.push(cfg.power ? 'System Core dinyalakan (ONLINE)' : `System Core dimatikan (${cfg.stopMode === 'HARD_LOCK' ? 'Kunci Penuh' : 'Mode Aman'})`);
    }

    if (patch.stopMode === 'SAFE' || patch.stopMode === 'HARD_LOCK') {
      if (patch.stopMode !== cfg.stopMode) {
        cfg.stopMode = patch.stopMode;
        changes.push(`Perilaku OFF diubah ke ${cfg.stopMode === 'HARD_LOCK' ? 'KUNCI PENUH (INSTAN)' : 'MODE AMAN (KAWAL TP)'}`);
      }
    }

    if (VALID_MODULE_IDS.has(patch.targetModule)) {
      if (patch.targetModule !== cfg.targetModule) {
        cfg.targetModule = patch.targetModule;
        const meta = MODULE_META.find((m) => m.id === cfg.targetModule);
        changes.push(`Graceful Switch diminta -> ${meta ? meta.name : cfg.targetModule}`);
      }
    }

    if (patch.maxSpreadPoints !== undefined) {
      const v = clampNum(patch.maxSpreadPoints, 0, 5000, cfg.maxSpreadPoints);
      if (v !== cfg.maxSpreadPoints) {
        cfg.maxSpreadPoints = v;
        changes.push(`Max Spread diatur ke ${v} pts`);
      }
    }

    if (patch.dailyTarget && typeof patch.dailyTarget === 'object') {
      if (typeof patch.dailyTarget.enabled === 'boolean') {
        cfg.dailyTarget.enabled = patch.dailyTarget.enabled;
      }
      if (patch.dailyTarget.targetUSC !== undefined) {
        cfg.dailyTarget.targetUSC = clampNum(patch.dailyTarget.targetUSC, 10, 100000000, cfg.dailyTarget.targetUSC);
      }
      changes.push(`Target Harian (Auto Close All): ${cfg.dailyTarget.enabled ? cfg.dailyTarget.targetUSC : 'NONAKTIF'}`);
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
      changes.push(`Equity Guard: ${cfg.equityGuard.enabled ? `ON (Max DD ${cfg.equityGuard.maxDDPct}%)` : 'NONAKTIF'}`);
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
      changes.push(`Jadwal ON/OFF: ${cfg.schedule.enabled ? `${cfg.schedule.startTime}–${cfg.schedule.endTime} UTC+${cfg.schedule.utcOffsetHours}` : 'NONAKTIF (24 JAM)'}`);
    }

    if (patch.params && typeof patch.params === 'object') {
      if (patch.params.MOD_GRID_SCALPER && typeof patch.params.MOD_GRID_SCALPER === 'object') {
        const g = cfg.params.MOD_GRID_SCALPER;
        const inc = patch.params.MOD_GRID_SCALPER;
        g.baseLot = clampNum(inc.baseLot, 0.01, 50, g.baseLot);
        g.lotStep = clampNum(inc.lotStep, -10.0, 10.0, g.lotStep);
        g.layersPerSide = clampInt(inc.layersPerSide, 1, 10, g.layersPerSide);
        g.stepPips = clampNum(inc.stepPips, 1.0, 500.0, g.stepPips);
        g.tpAfterLastPips = clampNum(inc.tpAfterLastPips, 1.0, 500.0, g.tpAfterLastPips);
        g.slPips = clampNum(inc.slPips, 0.0, 500.0, g.slPips);
        g.cooldownSec = clampInt(inc.cooldownSec, 0, 300, g.cooldownSec);
        changes.push(`TUNE Grid Stop Scalper disimpan (Lot ${g.baseLot} step ${g.lotStep >= 0 ? '+' : ''}${g.lotStep}, ${g.layersPerSide} Layer, Step ${g.stepPips}p, TP +${g.tpAfterLastPips}p, SL ${g.slPips}p)`);
      }

      if (patch.params.MOD_EMA_SCALPER && typeof patch.params.MOD_EMA_SCALPER === 'object') {
        const e = cfg.params.MOD_EMA_SCALPER;
        const inc = patch.params.MOD_EMA_SCALPER;
        e.baseLot = clampNum(inc.baseLot, 0.01, 50, e.baseLot);
        if ([1, 5, 15, 30, 60, 240].includes(Number(inc.timeframeMinutes))) {
          e.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        e.emaPeriod = clampInt(inc.emaPeriod, 2, 500, e.emaPeriod);
        e.tpPips = clampNum(inc.tpPips, 0.5, 500.0, e.tpPips);
        e.layerStepPips = clampNum(inc.layerStepPips, 1.0, 500.0, e.layerStepPips);
        e.maxOpenPerSide = clampInt(inc.maxOpenPerSide, 1, 50, e.maxOpenPerSide);
        e.maxSingleLoss = clampNum(inc.maxSingleLoss, 0.0, 100000000, e.maxSingleLoss);
        e.maxFloatingLoss = clampNum(inc.maxFloatingLoss, 0.0, 100000000, e.maxFloatingLoss);
        if (typeof inc.basketExitEnabled === 'boolean') e.basketExitEnabled = inc.basketExitEnabled;
        e.basketProfitUSC = clampNum(inc.basketProfitUSC, 0.05, 100000, e.basketProfitUSC);
        e.cooldownSec = clampInt(inc.cooldownSec, 1, 300, e.cooldownSec);
        changes.push(`TUNE EMA Scalper disimpan (Lot ${e.baseLot}, M${e.timeframeMinutes} EMA${e.emaPeriod}, TP ${e.tpPips}p, CutSisi -${e.maxSingleLoss}, CutTot -${e.maxFloatingLoss}, Basket ${e.basketExitEnabled ? 'ON' : 'OFF'})`);
      }

      if (patch.params.MOD_CANDLE_MOMENTUM && typeof patch.params.MOD_CANDLE_MOMENTUM === 'object') {
        const m = cfg.params.MOD_CANDLE_MOMENTUM;
        const inc = patch.params.MOD_CANDLE_MOMENTUM;
        m.baseLot = clampNum(inc.baseLot, 0.01, 50, m.baseLot);
        if ([1, 5, 15, 30, 60, 240].includes(Number(inc.timeframeMinutes))) {
          m.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        m.minBodyPips = clampNum(inc.minBodyPips, 1.0, 500.0, m.minBodyPips);
        m.minBodyRatioPct = clampNum(inc.minBodyRatioPct, 20.0, 100.0, m.minBodyRatioPct);
        m.avgBodyBars = clampInt(inc.avgBodyBars, 3, 100, m.avgBodyBars);
        m.bodyMultiplier = clampNum(inc.bodyMultiplier, 1.0, 5.0, m.bodyMultiplier);
        if (typeof inc.useEmaFilter === 'boolean') m.useEmaFilter = inc.useEmaFilter;
        m.emaPeriod = clampInt(inc.emaPeriod, 5, 500, m.emaPeriod);
        m.tpPips = clampNum(inc.tpPips, 1.0, 500.0, m.tpPips);
        m.slPips = clampNum(inc.slPips, 1.0, 500.0, m.slPips);
        if (typeof inc.trailingEnabled === 'boolean') m.trailingEnabled = inc.trailingEnabled;
        m.trailingStartPips = clampNum(inc.trailingStartPips, 1.0, 500.0, m.trailingStartPips);
        m.trailingDistPips = clampNum(inc.trailingDistPips, 1.0, 500.0, m.trailingDistPips);
        if (typeof inc.closeOnOppositeCandle === 'boolean') m.closeOnOppositeCandle = inc.closeOnOppositeCandle;
        m.maxOpenPositions = clampInt(inc.maxOpenPositions, 1, 5, m.maxOpenPositions);
        changes.push(`TUNE Candle Momentum disimpan (Lot ${m.baseLot}, M${m.timeframeMinutes}, Body >=${m.minBodyPips}p, TP ${m.tpPips}p, SL ${m.slPips}p)`);
      }
    }

    for (const msg of changes) {
      this.addLog('info', msg);
    }
    this.save();
    return this.getPublicState();
  }

  queueCommand(type) {
    if (type !== 'CLOSE_ALL' && type !== 'RESET_GUARD') {
      throw new Error('Perintah tidak valid');
    }
    this.state.commandSeq += 1;
    this.state.pendingCommand = {
      id: this.state.commandSeq,
      type,
      createdAt: new Date().toISOString()
    };

    if (type === 'CLOSE_ALL') {
      this.state.config.power = false;
      this.state.config.stopMode = 'HARD_LOCK';
      this.addLog('warn', 'Perintah darurat CLOSE ALL dikirim ke MT5 (System Core dikunci).');
    } else if (type === 'RESET_GUARD') {
      this.addLog('info', 'Perintah RESET EQUITY GUARD dikirim ke MT5.');
    }

    this.save();
    return this.getPublicState();
  }

  ingestTelemetry(payload) {
    const prev = this.state.telemetry;
    const now = Date.now();

    const activeMod = VALID_MODULE_IDS.has(payload.activeModule) ? payload.activeModule : 'MOD_GRID_SCALPER';
    const targetMod = VALID_MODULE_IDS.has(payload.targetModule) ? payload.targetModule : 'MOD_GRID_SCALPER';

    const clean = {
      accountNumber: Number(payload.accountNumber) || 0,
      accountCurrency: String(payload.accountCurrency || 'USC').slice(0, 16),
      symbol: String(payload.symbol || 'XAUUSDT').slice(0, 24),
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
      trimProfitPool: Number(payload.trimProfitPool) || 0,
      activeModule: activeMod,
      targetModule: targetMod,
      state: String(payload.state || 'RUNNING').slice(0, 32),
      stateLabel: String(payload.stateLabel || 'ONLINE').slice(0, 64),
      stateReason: String(payload.stateReason || '').slice(0, 160),
      equityGuardTriggered: Boolean(payload.equityGuardTriggered),
      lastAckCommandId: Number(payload.lastAckCommandId) || 0,
      receivedAt: now
    };

    if (!prev) {
      this.addLog('success', `MT5 terhubung: Akun #${clean.accountNumber} (${clean.symbol}, Balance ${clean.balance.toFixed(2)} ${clean.accountCurrency}).`);
    } else {
      if (prev.activeModule !== clean.activeModule) {
        const meta = MODULE_META.find((m) => m.id === clean.activeModule);
        this.addLog('success', `Graceful Switch selesai! Modul aktif sekarang: ${meta ? meta.name : clean.activeModule}.`);
      }
      if (!prev.equityGuardTriggered && clean.equityGuardTriggered) {
        this.addLog('danger', `EQUITY GUARD AKTIF! ${clean.stateReason || 'Batas Max Drawdown tersentuh.'}`);
      }
      if (prev.state !== 'TARGET_HIT' && clean.state === 'TARGET_HIT') {
        this.addLog('success', `Target profit harian tercapai! Semua layer & pending ditutup otomatis (Net ${clean.todayProfit.toFixed(2)} ${clean.accountCurrency}).`);
      }
    }

    if (this.state.pendingCommand && clean.lastAckCommandId >= this.state.pendingCommand.id) {
      this.addLog('success', `Perintah ${this.state.pendingCommand.type} dikonfirmasi selesai oleh MT5.`);
      this.state.pendingCommand = null;
    }

    this.state.telemetry = clean;
    this.save();

    return {
      ok: true,
      serverTime: new Date(now).toISOString(),
      config: this.state.config,
      pendingCommand: this.state.pendingCommand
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

module.exports = { StateStore, MODULE_META };
