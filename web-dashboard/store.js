'use strict';

const fs = require('node:fs');
const path = require('node:path');

const DATA_DIR = path.join(__dirname, 'data');
const STATE_FILE = path.join(DATA_DIR, 'state.json');

const MODULE_META = [
  {
    id: 'MOD_GRID_SCALPER',
    code: '01',
    name: 'ZS-X GRID SCALPER',
    shortTag: 'SIDEWAYS / AUTO-TRIM',
    instantTakeover: false,
    description: 'Dual-Side Pending Limit Grid dengan Auto-Trim pemotong layer terjauh. Cocok untuk sesi Asia & market berayun.'
  },
  {
    id: 'MOD_RSI_AVERAGING',
    code: '02',
    name: 'ZS-X RSI AVERAGING',
    shortTag: 'DYNAMIC ATR / BASKET TP',
    instantTakeover: false,
    description: 'Entry selektif RSI + filter tren EMA, jarak averaging dinamis mengikuti ATR, dan penutupan serentak Basket TP.'
  },
  {
    id: 'MOD_TREND_BREAKOUT',
    code: '03',
    name: 'ZS-X TREND BREAKOUT',
    shortTag: 'NON-GRID / SL + TRAILING',
    instantTakeover: false,
    description: 'Single-entry Donchian Breakout + EMA + ATR Stop Loss keras, Auto-Breakeven, dan Trailing Stop. Aman untuk sesi US & tren kencang.'
  },
  {
    id: 'MOD_RECOVERY_HEDGE',
    code: '04',
    name: 'ZS-X RECOVERY HEDGE',
    shortTag: 'AMBIL ALIH INSTAN / HEDGE + TRIM',
    instantTakeover: true,
    description: 'Mengambil alih posisi floating secara instan, memasang hedge terukur, mencicil layer minus terjauh lewat profit pool, dan Basket Exit.'
  },
  {
    id: 'MOD_FOUR_PART_BOX',
    code: '05',
    name: 'ZS-X 4-PART BOX',
    shortTag: 'DOMINASI BOX / TP 100-50-70%',
    instantTakeover: false,
    description: 'Kotak sesi 4-Part (07:00–23:00), entry jam 10:00–17:00 ikuti Dominasi Box, 3 layer dobel (-50/-100) dengan TP dinamis 100%/0% -> 50% -> 30%/70%.'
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
          baseLot: 0.03,
          gridStepUSD: 1.0,
          takeProfitUSD: 1.0,
          pendingLevels: 6,
          maxOpenPerSide: 20,
          autoTrimEnabled: true,
          autoTrimMinLayers: 6,
          autoTrimBufferUSC: 1.0
        },
        MOD_RSI_AVERAGING: {
          baseLot: 0.03,
          timeframeMinutes: 5,
          rsiPeriod: 14,
          rsiOverbought: 70,
          rsiOversold: 30,
          useEmaFilter: true,
          emaPeriod: 200,
          atrPeriod: 14,
          atrMultiplier: 1.8,
          minStepUSD: 2.0,
          lotMultiplier: 1.25,
          maxLot: 0.25,
          maxLayersPerSide: 10,
          basketTpUSD: 1.2,
          basketTpUSC: 0,
          allowRecoveryInSafe: true
        },
        MOD_TREND_BREAKOUT: {
          baseLot: 0.03,
          timeframeMinutes: 15,
          lookbackBars: 20,
          useEmaFilter: true,
          emaPeriod: 100,
          atrPeriod: 14,
          slAtrMultiplier: 1.8,
          minSlUSD: 3.0,
          rrRatio: 2.5,
          breakevenTriggerUSD: 2.5,
          breakevenLockUSD: 0.3,
          trailingStartUSD: 4.0,
          trailingDistUSD: 2.0,
          maxOpenPositions: 1
        },
        MOD_RECOVERY_HEDGE: {
          hedgeRatio: 0.5,
          maxHedgeLot: 0.3,
          maxHedgeOrders: 3,
          triggerLossAmount: 50,
          hedgeTpUSD: 2.5,
          hedgeSlUSD: 3.5,
          hedgeCooldownSec: 30,
          trimBufferAmount: 1.0,
          basketExitProfit: 5.0
        },
        MOD_FOUR_PART_BOX: {
          baseLot: 0.03,
          lotMultiplier: 2.0,
          maxLot: 0.5,
          maxLayers: 3,
          timeframeMinutes: 15,
          utcOffsetHours: 8,
          boxStartTime: '07:00',
          boxEndTime: '23:00',
          entryStartTime: '10:00',
          entryEndTime: '17:00',
          minDominancePct: 51,
          layer2LossUSC: 50,
          layer3LossUSC: 100,
          layer2TpPct: 50,
          layer3SellTpPct: 70,
          minTpRoomUSD: 1.0,
          cycleCooldownSec: 60,
          useEmaFilter: false,
          emaPeriod: 20,
          allowRecoveryInSafe: true,
          ensureProfitTp: false,
          drawBoxOnChart: true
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
        message: 'Sistem ZS-X Personal Dashboard (4 Modul) siap. Menunggu sinkronisasi dari MT5 Master EA.'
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
      return {
        config: deepMergeDefaults(def.config, raw.config),
        telemetry: raw.telemetry || null,
        pendingCommand: raw.pendingCommand || null,
        commandSeq: Number.isFinite(raw.commandSeq) ? raw.commandSeq : 0,
        activityLog: Array.isArray(raw.activityLog) ? raw.activityLog.slice(0, 60) : def.activityLog
      };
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
        const modeTxt = meta?.instantTakeover ? 'Instant Takeover' : 'Graceful Switch';
        changes.push(`${modeTxt} diminta -> ${meta ? meta.name : cfg.targetModule}`);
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
      changes.push(`Target Harian: ${cfg.dailyTarget.enabled ? cfg.dailyTarget.targetUSC : 'NONAKTIF'}`);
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
        g.gridStepUSD = clampNum(inc.gridStepUSD, 0.1, 100, g.gridStepUSD);
        g.takeProfitUSD = clampNum(inc.takeProfitUSD, 0.1, 100, g.takeProfitUSD);
        g.pendingLevels = clampInt(inc.pendingLevels, 1, 25, g.pendingLevels);
        g.maxOpenPerSide = clampInt(inc.maxOpenPerSide, 1, 100, g.maxOpenPerSide);
        if (typeof inc.autoTrimEnabled === 'boolean') g.autoTrimEnabled = inc.autoTrimEnabled;
        g.autoTrimMinLayers = clampInt(inc.autoTrimMinLayers, 2, 50, g.autoTrimMinLayers);
        g.autoTrimBufferUSC = clampNum(inc.autoTrimBufferUSC, 0, 100000, g.autoTrimBufferUSC);
        changes.push(`TUNE Grid Scalper disimpan (Lot ${g.baseLot}, Step ${g.gridStepUSD} USD, TP ${g.takeProfitUSD} USD)`);
      }

      if (patch.params.MOD_RSI_AVERAGING && typeof patch.params.MOD_RSI_AVERAGING === 'object') {
        const r = cfg.params.MOD_RSI_AVERAGING;
        const inc = patch.params.MOD_RSI_AVERAGING;
        r.baseLot = clampNum(inc.baseLot, 0.01, 50, r.baseLot);
        if ([1, 5, 15, 30, 60, 240].includes(Number(inc.timeframeMinutes))) {
          r.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        r.rsiPeriod = clampInt(inc.rsiPeriod, 2, 100, r.rsiPeriod);
        r.rsiOverbought = clampNum(inc.rsiOverbought, 55, 95, r.rsiOverbought);
        r.rsiOversold = clampNum(inc.rsiOversold, 5, 45, r.rsiOversold);
        if (typeof inc.useEmaFilter === 'boolean') r.useEmaFilter = inc.useEmaFilter;
        r.emaPeriod = clampInt(inc.emaPeriod, 10, 500, r.emaPeriod);
        r.atrPeriod = clampInt(inc.atrPeriod, 2, 100, r.atrPeriod);
        r.atrMultiplier = clampNum(inc.atrMultiplier, 0.5, 10, r.atrMultiplier);
        r.minStepUSD = clampNum(inc.minStepUSD, 0.2, 100, r.minStepUSD);
        r.lotMultiplier = clampNum(inc.lotMultiplier, 1.0, 2.5, r.lotMultiplier);
        r.maxLot = clampNum(inc.maxLot, 0.01, 100, r.maxLot);
        r.maxLayersPerSide = clampInt(inc.maxLayersPerSide, 1, 30, r.maxLayersPerSide);
        r.basketTpUSD = clampNum(inc.basketTpUSD, 0.1, 100, r.basketTpUSD);
        r.basketTpUSC = clampNum(inc.basketTpUSC, 0, 1000000, r.basketTpUSC);
        if (typeof inc.allowRecoveryInSafe === 'boolean') r.allowRecoveryInSafe = inc.allowRecoveryInSafe;
        changes.push(`TUNE RSI Averaging disimpan (Lot ${r.baseLot}, M${r.timeframeMinutes}, Mult ${r.lotMultiplier}x)`);
      }

      if (patch.params.MOD_TREND_BREAKOUT && typeof patch.params.MOD_TREND_BREAKOUT === 'object') {
        const t = cfg.params.MOD_TREND_BREAKOUT;
        const inc = patch.params.MOD_TREND_BREAKOUT;
        t.baseLot = clampNum(inc.baseLot, 0.01, 50, t.baseLot);
        if ([1, 5, 15, 30, 60, 240].includes(Number(inc.timeframeMinutes))) {
          t.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        t.lookbackBars = clampInt(inc.lookbackBars, 5, 200, t.lookbackBars);
        if (typeof inc.useEmaFilter === 'boolean') t.useEmaFilter = inc.useEmaFilter;
        t.emaPeriod = clampInt(inc.emaPeriod, 10, 500, t.emaPeriod);
        t.atrPeriod = clampInt(inc.atrPeriod, 2, 100, t.atrPeriod);
        t.slAtrMultiplier = clampNum(inc.slAtrMultiplier, 0.5, 10, t.slAtrMultiplier);
        t.minSlUSD = clampNum(inc.minSlUSD, 0.5, 100, t.minSlUSD);
        t.rrRatio = clampNum(inc.rrRatio, 1.0, 10, t.rrRatio);
        t.breakevenTriggerUSD = clampNum(inc.breakevenTriggerUSD, 0, 100, t.breakevenTriggerUSD);
        t.breakevenLockUSD = clampNum(inc.breakevenLockUSD, 0, 50, t.breakevenLockUSD);
        t.trailingStartUSD = clampNum(inc.trailingStartUSD, 0, 100, t.trailingStartUSD);
        t.trailingDistUSD = clampNum(inc.trailingDistUSD, 0.3, 100, t.trailingDistUSD);
        t.maxOpenPositions = clampInt(inc.maxOpenPositions, 1, 5, t.maxOpenPositions);
        changes.push(`TUNE Trend Breakout disimpan (Lot ${t.baseLot}, M${t.timeframeMinutes}, RR 1:${t.rrRatio})`);
      }

      if (patch.params.MOD_RECOVERY_HEDGE && typeof patch.params.MOD_RECOVERY_HEDGE === 'object') {
        const rec = cfg.params.MOD_RECOVERY_HEDGE;
        const inc = patch.params.MOD_RECOVERY_HEDGE;
        rec.hedgeRatio = clampNum(inc.hedgeRatio, 0.1, 1.0, rec.hedgeRatio);
        rec.maxHedgeLot = clampNum(inc.maxHedgeLot, 0.01, 50, rec.maxHedgeLot);
        rec.maxHedgeOrders = clampInt(inc.maxHedgeOrders, 1, 15, rec.maxHedgeOrders);
        rec.triggerLossAmount = clampNum(inc.triggerLossAmount, 0, 10000000, rec.triggerLossAmount);
        rec.hedgeTpUSD = clampNum(inc.hedgeTpUSD, 0.3, 100, rec.hedgeTpUSD);
        rec.hedgeSlUSD = clampNum(inc.hedgeSlUSD, 0, 100, rec.hedgeSlUSD);
        rec.hedgeCooldownSec = clampInt(inc.hedgeCooldownSec, 5, 3600, rec.hedgeCooldownSec);
        rec.trimBufferAmount = clampNum(inc.trimBufferAmount, 0, 1000000, rec.trimBufferAmount);
        rec.basketExitProfit = clampNum(inc.basketExitProfit, 0, 10000000, rec.basketExitProfit);
        changes.push(`TUNE Recovery Hedge disimpan (Rasio ${Math.round(rec.hedgeRatio * 100)}%, TP ${rec.hedgeTpUSD} USD, Exit +${rec.basketExitProfit})`);
      }

      if (patch.params.MOD_FOUR_PART_BOX && typeof patch.params.MOD_FOUR_PART_BOX === 'object') {
        const fp = cfg.params.MOD_FOUR_PART_BOX;
        const inc = patch.params.MOD_FOUR_PART_BOX;
        fp.baseLot = clampNum(inc.baseLot, 0.01, 50, fp.baseLot);
        fp.lotMultiplier = clampNum(inc.lotMultiplier, 1.0, 4.0, fp.lotMultiplier);
        fp.maxLot = clampNum(inc.maxLot, 0.01, 100, fp.maxLot);
        fp.maxLayers = clampInt(inc.maxLayers, 1, 5, fp.maxLayers);
        if ([1, 5, 15, 30, 60].includes(Number(inc.timeframeMinutes))) {
          fp.timeframeMinutes = Number(inc.timeframeMinutes);
        }
        fp.utcOffsetHours = clampInt(inc.utcOffsetHours, -12, 14, fp.utcOffsetHours);
        if (isValidHHMM(inc.boxStartTime)) fp.boxStartTime = inc.boxStartTime;
        if (isValidHHMM(inc.boxEndTime)) fp.boxEndTime = inc.boxEndTime;
        if (isValidHHMM(inc.entryStartTime)) fp.entryStartTime = inc.entryStartTime;
        if (isValidHHMM(inc.entryEndTime)) fp.entryEndTime = inc.entryEndTime;
        fp.minDominancePct = clampNum(inc.minDominancePct, 50, 90, fp.minDominancePct);
        fp.layer2LossUSC = clampNum(inc.layer2LossUSC, 1, 10000000, fp.layer2LossUSC);
        fp.layer3LossUSC = clampNum(inc.layer3LossUSC, 1, 10000000, fp.layer3LossUSC);
        fp.layer2TpPct = clampNum(inc.layer2TpPct, 10, 90, fp.layer2TpPct);
        fp.layer3SellTpPct = clampNum(inc.layer3SellTpPct, 50, 95, fp.layer3SellTpPct);
        fp.minTpRoomUSD = clampNum(inc.minTpRoomUSD, 0.1, 50, fp.minTpRoomUSD);
        fp.cycleCooldownSec = clampInt(inc.cycleCooldownSec, 5, 3600, fp.cycleCooldownSec);
        if (typeof inc.useEmaFilter === 'boolean') fp.useEmaFilter = inc.useEmaFilter;
        fp.emaPeriod = clampInt(inc.emaPeriod, 5, 500, fp.emaPeriod);
        if (typeof inc.allowRecoveryInSafe === 'boolean') fp.allowRecoveryInSafe = inc.allowRecoveryInSafe;
        if (typeof inc.ensureProfitTp === 'boolean') fp.ensureProfitTp = inc.ensureProfitTp;
        if (typeof inc.drawBoxOnChart === 'boolean') fp.drawBoxOnChart = inc.drawBoxOnChart;
        changes.push(`TUNE 4-Part Box disimpan (Lot ${fp.baseLot} x${fp.lotMultiplier}, Entry ${fp.entryStartTime}–${fp.entryEndTime}, L2 -${fp.layer2LossUSC}/L3 -${fp.layer3LossUSC})`);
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
        const switchLabel = meta?.instantTakeover ? 'Instant Takeover aktif' : 'Graceful Switch selesai';
        this.addLog('success', `${switchLabel}! Modul aktif sekarang: ${meta ? meta.name : clean.activeModule}.`);
      }
      if (!prev.equityGuardTriggered && clean.equityGuardTriggered) {
        this.addLog('danger', `EQUITY GUARD AKTIF! ${clean.stateReason || 'Batas Max Drawdown tersentuh.'}`);
      }
      if (prev.state !== 'TARGET_HIT' && clean.state === 'TARGET_HIT') {
        this.addLog('success', `Target profit harian tercapai (${clean.todayProfit.toFixed(2)} ${clean.accountCurrency})! EA otomatis masuk Mode Aman.`);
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
