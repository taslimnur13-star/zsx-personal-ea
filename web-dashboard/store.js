'use strict';

const fs = require('node:fs');
const path = require('node:path');

const DATA_DIR = path.join(__dirname, 'data');
const STATE_FILE = path.join(DATA_DIR, 'state.json');

const MODULE_META = [
  {
    id: 'MOD_EMA_SCALPER',
    code: '01',
    name: 'ZS-X EMA SCALPER',
    shortTag: 'EMA • L3 TP 10P • +10K/-1K',
    description: 'Entry BUY di atas EMA & SELL di bawah EMA (TP 2p normal, saat 3 layer terbuka TP 10 pips di Layer ke-3), otomatis tutup saat profit +10.000 / rugi -1.000, serta Cut Sisi -100 jika entry terjauh minus.'
  },
  {
    id: 'MOD_GRID_LIMIT',
    code: '02',
    name: 'ZS-X GRID LIMIT SCALPER',
    shortTag: 'LIMIT • TRIM • SL/BASKET',
    description: 'Dual-Side Pending Limit Grid (BUY/SELL LIMIT) + Auto-Trim + Hard SL per tiket + Cut Loss Per Sisi (tutup sisi minus saja) + Basket TP Per Sisi.'
  },
  {
    id: 'MOD_PSAR_TREND',
    code: '03',
    name: 'ZS-X PSAR TREND PRO',
    shortTag: 'PSAR • FLIP/RE-ENTRY • HTF • EMA/VOL',
    description: 'Buy & Sell searah Parabolic SAR dengan gabungan semua opsi di TUNE: Fresh Flip / Re-Entry, Multi-Timeframe HTF PSAR, Filter EMA 21, Filter Volume, SL/Trailing otomatis ikut titik PSAR + Breakeven.'
  },
  {
    id: 'MOD_GILINGAN_RECOVERY',
    code: '04',
    name: 'ZS-X GILINGAN RECOVERY',
    shortTag: 'RSI 3 (49/51) • STEP 0.55 • CUT REOPEN • MOM RIDER',
    description: 'Entry RSI Periode 3 (BUY 51–85, SELL 15–49), menggiling layer tiap 0.55 USD, langsung reopen jumlah total lot setelah Cut Loss, muncul TP & SL+ setelah recovery lunas, plus Booster Momentum Rider (tahan TP saat candle ngebut lalu Snap-TP saat balik arah).'
  }
];

const VALID_MODULE_IDS = new Set(MODULE_META.map((m) => m.id));
const DEFAULT_MODULE_ID = 'MOD_GRID_LIMIT';

function createDefaultState() {
  return {
    config: {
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
        action: 'CLOSE_AND_LOCK' // 'CLOSE_AND_LOCK' | 'HARD_LOCK_ONLY'
      },
      schedule: {
        enabled: false,
        utcOffsetHours: 7,
        startTime: '07:00',
        endTime: '19:00'
      },
      params: {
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
        MOD_PSAR_TREND: {
          baseLot: 0.02,
          timeframeMinutes: 5,
          psarStep: 0.02,
          psarMax: 0.2,
          freshFlipOnly: true,
          useHtfPsar: false,
          htfMinutes: 15,
          useEmaFilter: true,
          emaPeriod: 21,
          useVolFilter: false,
          volMultiplier: 1.0,
          usePsarTrail: true,
          psarBufferPips: 3.0,
          tpPips: 30.0,
          slPips: 20.0,
          beTriggerPips: 8.0,
          closeOnPsarFlip: true,
          maxDistFromEmaPips: 0.0,
          maxOpenPerSide: 1,
          cooldownSec: 10
        },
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
          reversalSnapPips: 3.0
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
        message: 'Sistem ZS-X Personal Dashboard v3.70 siap (Modul 04 dilengkapi Booster Momentum Velocity Rider + Reversal Snap-TP).'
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

      // Migrasi mulus jika sebelumnya aktif di MOD_VOLUME_TREND -> langsung ke MOD_PSAR_TREND
      if (cfg.targetModule === 'MOD_VOLUME_TREND') {
        cfg.targetModule = 'MOD_PSAR_TREND';
      } else if (!VALID_MODULE_IDS.has(cfg.targetModule)) {
        cfg.targetModule = DEFAULT_MODULE_ID;
      }

      let tel = raw.telemetry || null;
      if (tel) {
        if (tel.activeModule === 'MOD_VOLUME_TREND') tel.activeModule = 'MOD_PSAR_TREND';
        else if (!VALID_MODULE_IDS.has(tel.activeModule)) tel.activeModule = DEFAULT_MODULE_ID;
        if (tel.targetModule === 'MOD_VOLUME_TREND') tel.targetModule = 'MOD_PSAR_TREND';
        else if (!VALID_MODULE_IDS.has(tel.targetModule)) tel.targetModule = DEFAULT_MODULE_ID;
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

      if (patch.params.MOD_PSAR_TREND && typeof patch.params.MOD_PSAR_TREND === 'object') {
        const ps = cfg.params.MOD_PSAR_TREND;
        const inc = patch.params.MOD_PSAR_TREND;
        ps.baseLot = clampNum(inc.baseLot, 0.01, 50.0, ps.baseLot);
        if ([1, 5, 15, 30, 60, 240].includes(Number(inc.timeframeMinutes))) {
          ps.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        ps.psarStep = clampNum(inc.psarStep, 0.001, 0.5, ps.psarStep);
        ps.psarMax = clampNum(inc.psarMax, 0.05, 1.0, ps.psarMax);
        if (ps.psarMax < ps.psarStep) ps.psarMax = ps.psarStep;
        if (typeof inc.freshFlipOnly === 'boolean') ps.freshFlipOnly = inc.freshFlipOnly;
        if (typeof inc.useHtfPsar === 'boolean') ps.useHtfPsar = inc.useHtfPsar;
        if ([5, 15, 30, 60, 240].includes(Number(inc.htfMinutes))) {
          ps.htfMinutes = Number(inc.htfMinutes);
        }
        if (typeof inc.useEmaFilter === 'boolean') ps.useEmaFilter = inc.useEmaFilter;
        ps.emaPeriod = clampInt(inc.emaPeriod, 2, 500, ps.emaPeriod);
        if (typeof inc.useVolFilter === 'boolean') ps.useVolFilter = inc.useVolFilter;
        ps.volMultiplier = clampNum(inc.volMultiplier, 0.0, 5.0, ps.volMultiplier);
        if (typeof inc.usePsarTrail === 'boolean') ps.usePsarTrail = inc.usePsarTrail;
        ps.psarBufferPips = clampNum(inc.psarBufferPips, 0.0, 100.0, ps.psarBufferPips);
        ps.tpPips = clampNum(inc.tpPips, 0.0, 500.0, ps.tpPips);
        ps.slPips = clampNum(inc.slPips, 0.0, 500.0, ps.slPips);
        ps.beTriggerPips = clampNum(inc.beTriggerPips, 0.0, 500.0, ps.beTriggerPips);
        if (typeof inc.closeOnPsarFlip === 'boolean') ps.closeOnPsarFlip = inc.closeOnPsarFlip;
        ps.maxDistFromEmaPips = clampNum(inc.maxDistFromEmaPips, 0.0, 500.0, ps.maxDistFromEmaPips);
        ps.maxOpenPerSide = clampInt(inc.maxOpenPerSide, 1, 5, ps.maxOpenPerSide);
        ps.cooldownSec = clampInt(inc.cooldownSec, 0, 300, ps.cooldownSec);
        const modeTxt = ps.freshFlipOnly ? 'FreshFlip' : 'ReEntry';
        const htfTxt = ps.useHtfPsar ? `HTF M${ps.htfMinutes}` : 'HTF OFF';
        const emaTxt = ps.useEmaFilter ? `EMA${ps.emaPeriod} ON` : 'EMA OFF';
        const volTxt = ps.useVolFilter ? `Vol ${ps.volMultiplier}x` : 'Vol OFF';
        changes.push(`TUNE PSAR Trend Pro disimpan (Lot ${ps.baseLot}, M${ps.timeframeMinutes}, PSAR ${ps.psarStep}/${ps.psarMax}, ${modeTxt}, ${htfTxt}, ${emaTxt}, ${volTxt}, TP ${ps.tpPips}p, SL ${ps.slPips}p)`);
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
        gr.layerStepUSD = clampNum(inc.layerStepUSD, 0.05, 100.0, gr.layerStepUSD);
        gr.lotMultiplier = clampNum(inc.lotMultiplier, 1.0, 3.0, gr.lotMultiplier);
        gr.maxLayers = clampInt(inc.maxLayers, 1, 30, gr.maxLayers);
        gr.maxLot = clampNum(inc.maxLot, 0.01, 100.0, gr.maxLot);
        if (gr.maxLot < gr.baseLot) gr.maxLot = gr.baseLot;
        gr.cutLossStepUSD = clampNum(inc.cutLossStepUSD, 0.0, 100.0, gr.cutLossStepUSD);
        gr.cutLossMoney = clampNum(inc.cutLossMoney, 0.0, 100000000.0, gr.cutLossMoney);
        if (typeof inc.reopenSameTotalLot === 'boolean') gr.reopenSameTotalLot = inc.reopenSameTotalLot;
        gr.recoveryTriggerPips = clampNum(inc.recoveryTriggerPips, 1.0, 500.0, gr.recoveryTriggerPips);
        gr.tpPips = clampNum(inc.tpPips, 0.0, 500.0, gr.tpPips);
        gr.slPlusLockPips = clampNum(inc.slPlusLockPips, 0.5, 500.0, gr.slPlusLockPips);
        gr.slPlusTrailPips = clampNum(inc.slPlusTrailPips, 0.0, 500.0, gr.slPlusTrailPips);
        gr.cooldownSec = clampInt(inc.cooldownSec, 0, 300, gr.cooldownSec);
        if (typeof inc.useRecoveryEmaFilter === 'boolean') gr.useRecoveryEmaFilter = inc.useRecoveryEmaFilter;
        gr.recoveryEmaPeriod = clampInt(inc.recoveryEmaPeriod, 2, 500, gr.recoveryEmaPeriod);
        if (typeof inc.useRecoveryStep === 'boolean') gr.useRecoveryStep = inc.useRecoveryStep;
        gr.recoveryStepUSD = clampNum(inc.recoveryStepUSD, 0.05, 100.0, gr.recoveryStepUSD);
        if (typeof inc.useRsiZoneCap === 'boolean') gr.useRsiZoneCap = inc.useRsiZoneCap;
        gr.rsiBuyMax = clampNum(inc.rsiBuyMax, 52.0, 99.9, gr.rsiBuyMax);
        gr.rsiSellMin = clampNum(inc.rsiSellMin, 0.1, 48.0, gr.rsiSellMin);
        if (gr.rsiBuyMax <= gr.rsiBuyLevel) gr.rsiBuyMax = Math.min(99.9, gr.rsiBuyLevel + 5.0);
        if (gr.rsiSellMin >= gr.rsiSellLevel) gr.rsiSellMin = Math.max(0.1, gr.rsiSellLevel - 5.0);
        gr.basketTpMoney = clampNum(inc.basketTpMoney, 0.0, 100000000.0, gr.basketTpMoney);
        if (typeof inc.useMomentumRide === 'boolean') gr.useMomentumRide = inc.useMomentumRide;
        gr.velocityPips10s = clampNum(inc.velocityPips10s, 0.5, 100.0, gr.velocityPips10s);
        gr.reversalSnapPips = clampNum(inc.reversalSnapPips, 0.5, 100.0, gr.reversalSnapPips);
        const emaRecTxt = gr.useRecoveryEmaFilter ? `RecEMA(${gr.recoveryEmaPeriod}) ON` : 'RecEMA OFF';
        const stepRecTxt = gr.useRecoveryStep ? `RecStep ${gr.recoveryStepUSD}` : 'RecStep OFF';
        const zoneTxt = gr.useRsiZoneCap ? `Zona ${gr.rsiSellMin}–${gr.rsiBuyMax}` : 'Zona OFF';
        const momTxt = gr.useMomentumRide ? `MomRide ${gr.velocityPips10s}/${gr.reversalSnapPips}p` : 'MomRide OFF';
        changes.push(`TUNE Gilingan Recovery disimpan (Lot ${gr.baseLot}, M${gr.timeframeMinutes} RSI(${gr.rsiPeriod}), ${zoneTxt}, ${emaRecTxt}, ${stepRecTxt}, ${momTxt}, BskTP ${gr.basketTpMoney})`);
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

    const activeMod = VALID_MODULE_IDS.has(payload.activeModule) ? payload.activeModule : DEFAULT_MODULE_ID;
    const targetMod = VALID_MODULE_IDS.has(payload.targetModule) ? payload.targetModule : DEFAULT_MODULE_ID;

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
