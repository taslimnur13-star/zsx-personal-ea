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
    shortTag: 'EMA • L3 TP 10P • +10K/-1K',
    description: 'Entry BUY di atas EMA & SELL di bawah EMA (TP 2p normal, saat 3 layer terbuka TP 10 pips di Layer ke-3), otomatis tutup saat profit +10.000 / rugi -1.000, serta Cut Sisi -100 jika entry terjauh minus.'
  },
  {
    id: 'MOD_SMART_GRID',
    code: '03',
    name: 'ZS-X SMART GRID BASKET',
    shortTag: 'x1.35 • 13P • BASKET MONEY',
    description: 'Grid halus Multiplier 1.35 & Step 13 pips (0.01, 0.01, 0.02, 0.02, 0.03, 0.04), Basket Close by Money (+5 USC serentak), Auto-Compounding konservatif (lot 0.01–0.02), dan Filter Spread Maksimal.'
  },
  {
    id: 'MOD_GRID_LIMIT',
    code: '04',
    name: 'ZS-X GRID LIMIT SCALPER',
    shortTag: 'LIMIT • TRIM • SL/BASKET',
    description: 'Dual-Side Pending Limit Grid (BUY/SELL LIMIT) + Auto-Trim + Hard SL per tiket + Cut Loss Per Sisi (tutup sisi minus saja) + Basket TP Per Sisi.'
  },
  {
    id: 'MOD_VWAP_SCALP',
    code: '05',
    name: 'ZS-X GOLD VWAP SCALP',
    shortTag: 'M5 VWAP • H1 BIAS • 2 TP',
    description: 'Strategi Gold Scalp M5 (Ea_Super_cuan): Bias H1 EMA 21/55 + Session VWAP ±1 SD (07–20 GMT) + RSI(14) + EMA 9/21 + SL 1.2x ATR + Split 2 TP (1.0R & 2.5R) + Trailing 0.5x ATR.'
  },
  {
    id: 'MOD_RSI_MARTI',
    code: '06',
    name: 'ZS-X RSI MARTI',
    shortTag: 'RSI 30/70 • MARTI x1.4 • BASKET',
    description: 'Entry BUY saat RSI <= 30 (Oversold) & SELL saat RSI >= 70 (Overbought) + Averaging Martingale halus (x1.4, step 15p) + Basket TP serentak & Cut Loss Per Sisi.'
  },
  {
    id: 'MOD_TEPOS',
    code: '07',
    name: 'ZS-X TEPOS',
    shortTag: 'LOT FLAT • BB SIDEWAYS • SL KETAT',
    description: 'Scalper tipis tanpa martingale (lot flat) untuk market sideways: entry pantulan Bollinger Bands, TP cepat 8p, Hard SL ketat 12p di broker + Auto Breakeven.'
  },
  {
    id: 'MOD_GILINGAN',
    code: '08',
    name: 'ZS-X GILINGAN',
    shortTag: 'DUAL GRINDER • TP CEPAT • CUT SISI',
    description: 'Mesin Dual-Side Grinder agresif: buka BUY & SELL serentak, panen TP cepat 6p terus-menerus, averaging halus x1.2 tiap 10p + Basket TP & Cut Loss Per Sisi.'
  },
  {
    id: 'MOD_BINGUNG',
    code: '09',
    name: 'ZS-X BINGUNG',
    shortTag: 'HEDGING • ZONE RECOVERY • MARKET GALAU',
    description: 'Strategi Hedging & Zone Recovery untuk market bolak-balik: otomatis buka posisi lawan terukur saat menembus zona 15p hingga seluruh kaki tutup serentak profit + Cut Loss Siklus.'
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
          layer3TpPips: 10.0,
          layerStepPips: 10.0,
          maxOpenPerSide: 10,
          maxSingleLoss: 100.0,
          maxFloatingProfit: 10000.0,
          maxFloatingLoss: 1000.0,
          basketExitEnabled: true,
          basketProfitUSC: 0.5,
          cooldownSec: 5
        },
        MOD_SMART_GRID: {
          baseLot: 0.01,
          lotMultiplier: 1.35,
          gridStepPips: 13.0,
          maxLayersPerSide: 12,
          maxLot: 2.0,
          basketTargetUSC: 5.0,
          basketCutLossUSC: 0.0,
          autoCompoundEnabled: true,
          balancePerStepUSC: 1500.0,
          maxStartLot: 0.02,
          maxSpreadPoints: 350.0,
          dualSideEnabled: true,
          cooldownSec: 3
        },
        MOD_GRID_LIMIT: {
          baseLot: 0.03,
          gridStepUSD: 1.0,
          takeProfitUSD: 1.0,
          stopLossUSD: 25.0,
          pendingLevels: 6,
          maxOpenPerSide: 14,
          autoTrimEnabled: true,
          autoTrimMinLayers: 6,
          autoTrimBufferUSC: 1.0,
          sideCutLossUSC: 500.0,
          sideBasketTpUSC: 10.0,
          cutCooldownSec: 15
        },
        MOD_VWAP_SCALP: {
          useRiskPercent: true,
          riskPct: 0.75,
          baseLot: 0.04,
          maxLot: 2.0,
          execTimeframeMin: 5,
          htfMinutes: 60,
          htfEmaFast: 21,
          htfEmaSlow: 55,
          useHtfBias: true,
          useVwapZone: true,
          vwapStartHourGMT: 7,
          vwapEndHourGMT: 20,
          rsiLength: 14,
          rsiBuyLevel: 52.0,
          rsiSellLevel: 48.0,
          emaFast: 9,
          emaSlow: 21,
          useEmaFilter: true,
          useFvgFilter: false,
          atrLength: 14,
          slAtrMult: 1.2,
          tp1R: 1.0,
          tp2R: 2.5,
          useTrailing: true,
          useSessionFilter: true,
          sessStartHourGMT: 7,
          sessEndHourGMT: 20
        },
        MOD_RSI_MARTI: {
          baseLot: 0.01,
          lotMultiplier: 1.4,
          maxLot: 2.0,
          timeframeMinutes: 5,
          rsiPeriod: 14,
          rsiOversold: 30.0,
          rsiOverbought: 70.0,
          stepPips: 15.0,
          maxLayersPerSide: 8,
          basketTpMoney: 5.0,
          sideCutLossMoney: 500.0,
          cooldownSec: 10
        },
        MOD_TEPOS: {
          baseLot: 0.02,
          timeframeMinutes: 5,
          bbPeriod: 20,
          bbDeviation: 2.0,
          tpPips: 8.0,
          slPips: 12.0,
          trailTriggerPips: 5.0,
          maxOpenPerSide: 2,
          minStepPips: 10.0,
          cooldownSec: 15
        },
        MOD_GILINGAN: {
          baseLot: 0.01,
          lotMultiplier: 1.2,
          maxLot: 1.0,
          stepPips: 10.0,
          tpPips: 6.0,
          maxLayersPerSide: 10,
          basketTpMoney: 8.0,
          sideCutLossMoney: 500.0,
          dualSide: true,
          cooldownSec: 3
        },
        MOD_BINGUNG: {
          baseLot: 0.01,
          recoveryMult: 1.5,
          maxLot: 2.0,
          zonePips: 15.0,
          tpPips: 10.0,
          targetMoney: 5.0,
          maxRecoverySteps: 6,
          maxCycleLossMoney: 500.0,
          emaPeriod: 20,
          cooldownSec: 10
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
        message: 'Sistem ZS-X Personal Dashboard v3.00 siap (9 Modul aktif: 01–05 Core + 06 RSI Marti, 07 Tepos, 08 Gilingan, 09 Bingung).'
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

      // Migrasi otomatis v1.40 -> v1.50+ untuk Modul 01 (0.04 -> 0.03 -> 0.02 -> 0.01, 4 layer)
      const rawGrid = raw?.config?.params?.MOD_GRID_SCALPER;
      if (rawGrid && rawGrid.lotStep === undefined) {
        cfg.params.MOD_GRID_SCALPER.baseLot = def.config.params.MOD_GRID_SCALPER.baseLot;
        cfg.params.MOD_GRID_SCALPER.lotStep = def.config.params.MOD_GRID_SCALPER.lotStep;
        cfg.params.MOD_GRID_SCALPER.layersPerSide = def.config.params.MOD_GRID_SCALPER.layersPerSide;
      }

      // Migrasi otomatis jika sebelumnya aktif di modul lama yang sudah diganti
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
        changes.push(`Max Spread Global diatur ke ${v} pts`);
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
        e.layer3TpPips = clampNum(inc.layer3TpPips, 0.0, 500.0, e.layer3TpPips);
        e.layerStepPips = clampNum(inc.layerStepPips, 1.0, 500.0, e.layerStepPips);
        e.maxOpenPerSide = clampInt(inc.maxOpenPerSide, 1, 50, e.maxOpenPerSide);
        e.maxSingleLoss = clampNum(inc.maxSingleLoss, 0.0, 100000000, e.maxSingleLoss);
        e.maxFloatingProfit = clampNum(inc.maxFloatingProfit, 0.0, 100000000, e.maxFloatingProfit);
        e.maxFloatingLoss = clampNum(inc.maxFloatingLoss, 0.0, 100000000, e.maxFloatingLoss);
        if (typeof inc.basketExitEnabled === 'boolean') e.basketExitEnabled = inc.basketExitEnabled;
        e.basketProfitUSC = clampNum(inc.basketProfitUSC, 0.05, 100000, e.basketProfitUSC);
        e.cooldownSec = clampInt(inc.cooldownSec, 1, 300, e.cooldownSec);
        changes.push(`TUNE EMA Scalper disimpan (Lot ${e.baseLot}, M${e.timeframeMinutes} EMA${e.emaPeriod}, TP ${e.tpPips}p, L3 TP ${e.layer3TpPips}p, +${e.maxFloatingProfit}/-${e.maxFloatingLoss})`);
      }

      if (patch.params.MOD_SMART_GRID && typeof patch.params.MOD_SMART_GRID === 'object') {
        const s = cfg.params.MOD_SMART_GRID;
        const inc = patch.params.MOD_SMART_GRID;
        s.baseLot = clampNum(inc.baseLot, 0.01, 10, s.baseLot);
        s.lotMultiplier = clampNum(inc.lotMultiplier, 1.0, 3.0, s.lotMultiplier);
        s.gridStepPips = clampNum(inc.gridStepPips, 1.0, 500.0, s.gridStepPips);
        s.maxLayersPerSide = clampInt(inc.maxLayersPerSide, 1, 30, s.maxLayersPerSide);
        s.maxLot = clampNum(inc.maxLot, 0.01, 50.0, s.maxLot);
        s.basketTargetUSC = clampNum(inc.basketTargetUSC, 0.1, 1000000, s.basketTargetUSC);
        s.basketCutLossUSC = clampNum(inc.basketCutLossUSC, 0.0, 100000000, s.basketCutLossUSC);
        if (typeof inc.autoCompoundEnabled === 'boolean') s.autoCompoundEnabled = inc.autoCompoundEnabled;
        s.balancePerStepUSC = clampNum(inc.balancePerStepUSC, 100.0, 10000000, s.balancePerStepUSC);
        s.maxStartLot = clampNum(inc.maxStartLot, 0.01, 10.0, s.maxStartLot);
        s.maxSpreadPoints = clampNum(inc.maxSpreadPoints, 0.0, 5000.0, s.maxSpreadPoints);
        if (typeof inc.dualSideEnabled === 'boolean') s.dualSideEnabled = inc.dualSideEnabled;
        s.cooldownSec = clampInt(inc.cooldownSec, 0, 300, s.cooldownSec);
        changes.push(`TUNE Smart Grid Basket disimpan (Lot ${s.baseLot} x${s.lotMultiplier}, Step ${s.gridStepPips}p, Basket +${s.basketTargetUSC}, MaxSpd ${s.maxSpreadPoints})`);
      }

      if (patch.params.MOD_GRID_LIMIT && typeof patch.params.MOD_GRID_LIMIT === 'object') {
        const gl = cfg.params.MOD_GRID_LIMIT;
        const inc = patch.params.MOD_GRID_LIMIT;
        gl.baseLot = clampNum(inc.baseLot, 0.01, 50, gl.baseLot);
        gl.gridStepUSD = clampNum(inc.gridStepUSD, 0.1, 100, gl.gridStepUSD);
        gl.takeProfitUSD = clampNum(inc.takeProfitUSD, 0.1, 100, gl.takeProfitUSD);
        gl.stopLossUSD = clampNum(inc.stopLossUSD, 0.0, 500, gl.stopLossUSD);
        gl.pendingLevels = clampInt(inc.pendingLevels, 1, 25, gl.pendingLevels);
        gl.maxOpenPerSide = clampInt(inc.maxOpenPerSide, 1, 100, gl.maxOpenPerSide);
        if (typeof inc.autoTrimEnabled === 'boolean') gl.autoTrimEnabled = inc.autoTrimEnabled;
        gl.autoTrimMinLayers = clampInt(inc.autoTrimMinLayers, 2, 50, gl.autoTrimMinLayers);
        gl.autoTrimBufferUSC = clampNum(inc.autoTrimBufferUSC, 0, 100000, gl.autoTrimBufferUSC);
        gl.sideCutLossUSC = clampNum(inc.sideCutLossUSC, 0, 100000000, gl.sideCutLossUSC);
        gl.sideBasketTpUSC = clampNum(inc.sideBasketTpUSC, 0, 100000000, gl.sideBasketTpUSC);
        gl.cutCooldownSec = clampInt(inc.cutCooldownSec, 0, 300, gl.cutCooldownSec);
        changes.push(`TUNE Grid Limit disimpan (Lot ${gl.baseLot}, Step ${gl.gridStepUSD}, TP ${gl.takeProfitUSD}, SL ${gl.stopLossUSD}, CutSisi -${gl.sideCutLossUSC}, BskTP +${gl.sideBasketTpUSC})`);
      }

      if (patch.params.MOD_VWAP_SCALP && typeof patch.params.MOD_VWAP_SCALP === 'object') {
        const vw = cfg.params.MOD_VWAP_SCALP;
        const inc = patch.params.MOD_VWAP_SCALP;
        if (typeof inc.useRiskPercent === 'boolean') vw.useRiskPercent = inc.useRiskPercent;
        vw.riskPct = clampNum(inc.riskPct, 0.05, 10.0, vw.riskPct);
        vw.baseLot = clampNum(inc.baseLot, 0.01, 50.0, vw.baseLot);
        vw.maxLot = clampNum(inc.maxLot, 0.01, 50.0, vw.maxLot);
        if ([1, 5, 15, 30, 60].includes(Number(inc.execTimeframeMin))) {
          vw.execTimeframeMin = Number(inc.execTimeframeMin);
        }
        if ([15, 30, 60, 240].includes(Number(inc.htfMinutes))) {
          vw.htfMinutes = Number(inc.htfMinutes);
        }
        vw.htfEmaFast = clampInt(inc.htfEmaFast, 2, 300, vw.htfEmaFast);
        vw.htfEmaSlow = clampInt(inc.htfEmaSlow, 3, 500, vw.htfEmaSlow);
        if (typeof inc.useHtfBias === 'boolean') vw.useHtfBias = inc.useHtfBias;
        if (typeof inc.useVwapZone === 'boolean') vw.useVwapZone = inc.useVwapZone;
        vw.vwapStartHourGMT = clampInt(inc.vwapStartHourGMT, 0, 23, vw.vwapStartHourGMT);
        vw.vwapEndHourGMT = clampInt(inc.vwapEndHourGMT, 0, 23, vw.vwapEndHourGMT);
        vw.rsiLength = clampInt(inc.rsiLength, 2, 100, vw.rsiLength);
        vw.rsiBuyLevel = clampNum(inc.rsiBuyLevel, 10.0, 90.0, vw.rsiBuyLevel);
        vw.rsiSellLevel = clampNum(inc.rsiSellLevel, 10.0, 90.0, vw.rsiSellLevel);
        vw.emaFast = clampInt(inc.emaFast, 2, 200, vw.emaFast);
        vw.emaSlow = clampInt(inc.emaSlow, 3, 300, vw.emaSlow);
        if (typeof inc.useEmaFilter === 'boolean') vw.useEmaFilter = inc.useEmaFilter;
        if (typeof inc.useFvgFilter === 'boolean') vw.useFvgFilter = inc.useFvgFilter;
        vw.atrLength = clampInt(inc.atrLength, 2, 100, vw.atrLength);
        vw.slAtrMult = clampNum(inc.slAtrMult, 0.3, 10.0, vw.slAtrMult);
        vw.tp1R = clampNum(inc.tp1R, 0.3, 10.0, vw.tp1R);
        vw.tp2R = clampNum(inc.tp2R, 0.5, 20.0, vw.tp2R);
        if (vw.tp2R < vw.tp1R) vw.tp2R = vw.tp1R;
        if (typeof inc.useTrailing === 'boolean') vw.useTrailing = inc.useTrailing;
        if (typeof inc.useSessionFilter === 'boolean') vw.useSessionFilter = inc.useSessionFilter;
        vw.sessStartHourGMT = clampInt(inc.sessStartHourGMT, 0, 23, vw.sessStartHourGMT);
        vw.sessEndHourGMT = clampInt(inc.sessEndHourGMT, 0, 23, vw.sessEndHourGMT);
        const htfLbl = vw.htfMinutes >= 60 ? `H${vw.htfMinutes / 60}` : `M${vw.htfMinutes}`;
        changes.push(`TUNE Gold VWAP Scalp disimpan (${vw.useRiskPercent ? `Risk ${vw.riskPct}%` : `Lot ${vw.baseLot}`}, M${vw.execTimeframeMin}/${htfLbl}, SL ${vw.slAtrMult}xATR, TP ${vw.tp1R}R/${vw.tp2R}R)`);
      }

      if (patch.params.MOD_RSI_MARTI && typeof patch.params.MOD_RSI_MARTI === 'object') {
        const rm = cfg.params.MOD_RSI_MARTI;
        const inc = patch.params.MOD_RSI_MARTI;
        rm.baseLot = clampNum(inc.baseLot, 0.01, 20.0, rm.baseLot);
        rm.lotMultiplier = clampNum(inc.lotMultiplier, 1.0, 3.0, rm.lotMultiplier);
        rm.maxLot = clampNum(inc.maxLot, 0.01, 50.0, rm.maxLot);
        if ([1, 5, 15, 30, 60].includes(Number(inc.timeframeMinutes))) {
          rm.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        rm.rsiPeriod = clampInt(inc.rsiPeriod, 2, 100, rm.rsiPeriod);
        rm.rsiOversold = clampNum(inc.rsiOversold, 5.0, 49.0, rm.rsiOversold);
        rm.rsiOverbought = clampNum(inc.rsiOverbought, 51.0, 95.0, rm.rsiOverbought);
        rm.stepPips = clampNum(inc.stepPips, 1.0, 500.0, rm.stepPips);
        rm.maxLayersPerSide = clampInt(inc.maxLayersPerSide, 1, 25, rm.maxLayersPerSide);
        rm.basketTpMoney = clampNum(inc.basketTpMoney, 0.1, 100000000, rm.basketTpMoney);
        rm.sideCutLossMoney = clampNum(inc.sideCutLossMoney, 0.0, 100000000, rm.sideCutLossMoney);
        rm.cooldownSec = clampInt(inc.cooldownSec, 0, 300, rm.cooldownSec);
        changes.push(`TUNE RSI Marti disimpan (Lot ${rm.baseLot} x${rm.lotMultiplier}, M${rm.timeframeMinutes} RSI ${rm.rsiOversold}/${rm.rsiOverbought}, Step ${rm.stepPips}p, Bsk +${rm.basketTpMoney}, Cut -${rm.sideCutLossMoney})`);
      }

      if (patch.params.MOD_TEPOS && typeof patch.params.MOD_TEPOS === 'object') {
        const tp = cfg.params.MOD_TEPOS;
        const inc = patch.params.MOD_TEPOS;
        tp.baseLot = clampNum(inc.baseLot, 0.01, 50.0, tp.baseLot);
        if ([1, 5, 15, 30, 60].includes(Number(inc.timeframeMinutes))) {
          tp.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        tp.bbPeriod = clampInt(inc.bbPeriod, 5, 200, tp.bbPeriod);
        tp.bbDeviation = clampNum(inc.bbDeviation, 0.5, 5.0, tp.bbDeviation);
        tp.tpPips = clampNum(inc.tpPips, 1.0, 500.0, tp.tpPips);
        tp.slPips = clampNum(inc.slPips, 0.0, 500.0, tp.slPips);
        tp.trailTriggerPips = clampNum(inc.trailTriggerPips, 0.0, 500.0, tp.trailTriggerPips);
        tp.maxOpenPerSide = clampInt(inc.maxOpenPerSide, 1, 10, tp.maxOpenPerSide);
        tp.minStepPips = clampNum(inc.minStepPips, 1.0, 500.0, tp.minStepPips);
        tp.cooldownSec = clampInt(inc.cooldownSec, 0, 300, tp.cooldownSec);
        changes.push(`TUNE Tepos disimpan (Lot Flat ${tp.baseLot}, M${tp.timeframeMinutes} BB ${tp.bbPeriod}/${tp.bbDeviation}, TP ${tp.tpPips}p, SL ${tp.slPips}p, BE ${tp.trailTriggerPips}p)`);
      }

      if (patch.params.MOD_GILINGAN && typeof patch.params.MOD_GILINGAN === 'object') {
        const g = cfg.params.MOD_GILINGAN;
        const inc = patch.params.MOD_GILINGAN;
        g.baseLot = clampNum(inc.baseLot, 0.01, 20.0, g.baseLot);
        g.lotMultiplier = clampNum(inc.lotMultiplier, 1.0, 3.0, g.lotMultiplier);
        g.maxLot = clampNum(inc.maxLot, 0.01, 50.0, g.maxLot);
        g.stepPips = clampNum(inc.stepPips, 1.0, 500.0, g.stepPips);
        g.tpPips = clampNum(inc.tpPips, 1.0, 500.0, g.tpPips);
        g.maxLayersPerSide = clampInt(inc.maxLayersPerSide, 1, 30, g.maxLayersPerSide);
        g.basketTpMoney = clampNum(inc.basketTpMoney, 0.0, 100000000, g.basketTpMoney);
        g.sideCutLossMoney = clampNum(inc.sideCutLossMoney, 0.0, 100000000, g.sideCutLossMoney);
        if (typeof inc.dualSide === 'boolean') g.dualSide = inc.dualSide;
        g.cooldownSec = clampInt(inc.cooldownSec, 0, 300, g.cooldownSec);
        changes.push(`TUNE Gilingan disimpan (Lot ${g.baseLot} x${g.lotMultiplier}, Step ${g.stepPips}p, TP ${g.tpPips}p, Bsk +${g.basketTpMoney}, Cut -${g.sideCutLossMoney})`);
      }

      if (patch.params.MOD_BINGUNG && typeof patch.params.MOD_BINGUNG === 'object') {
        const b = cfg.params.MOD_BINGUNG;
        const inc = patch.params.MOD_BINGUNG;
        b.baseLot = clampNum(inc.baseLot, 0.01, 20.0, b.baseLot);
        b.recoveryMult = clampNum(inc.recoveryMult, 1.1, 3.0, b.recoveryMult);
        b.maxLot = clampNum(inc.maxLot, 0.01, 50.0, b.maxLot);
        b.zonePips = clampNum(inc.zonePips, 2.0, 500.0, b.zonePips);
        b.tpPips = clampNum(inc.tpPips, 0.0, 500.0, b.tpPips);
        b.targetMoney = clampNum(inc.targetMoney, 0.1, 100000000, b.targetMoney);
        b.maxRecoverySteps = clampInt(inc.maxRecoverySteps, 2, 12, b.maxRecoverySteps);
        b.maxCycleLossMoney = clampNum(inc.maxCycleLossMoney, 0.0, 100000000, b.maxCycleLossMoney);
        b.emaPeriod = clampInt(inc.emaPeriod, 2, 200, b.emaPeriod);
        b.cooldownSec = clampInt(inc.cooldownSec, 0, 300, b.cooldownSec);
        changes.push(`TUNE Bingung disimpan (Lot ${b.baseLot} x${b.recoveryMult}, Zona ${b.zonePips}p, MaxStep ${b.maxRecoverySteps}, TP +${b.targetMoney}, Cut -${b.maxCycleLossMoney})`);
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
