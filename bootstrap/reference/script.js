// ИЗМЕРЕНИЕ

const CAMERA_OPEN_POSITION = "full"; // "full" — полное открытие, "middle" — средний датчик.
// Состояние открытой камеры для DSL: false — полностью открыто, "middle" — среднее положение.
const CAMERA_OPEN_STATE = CAMERA_OPEN_POSITION === "middle" ? "middle" : false;

let Tm0=0;  // время заполнение системы, может использоваться для контроля работы насоса
let Tm2=2;  // задержка между закрытием камеры и запуском насоса
let Sc=0;   // скорость сдвига при окрашивании

let Tc=0;   // длительность окрашивания


//---------------------------------------------------------------------------------------------------------------------------
// СТАНДАРТНАЯ ПРОМЫВКА

let Tsc1=10; // длительность продувки перед прокачкой детергента (T5)
let Tsc2=30; // длительность прокачки детергента (T3)
let Tsc3=10; // длительность паузы после прокачки детергента  (T4)
let Tsc4=10; // длительность продувки перед прокачкой растворителя   (T5)
let Tsc5=30; // длительность прокачки растворителя (воды) (T1)
let Tsc6=0;  // длительность паузы после прокачки растворителя   (T4)
let Tsc7=25; // длительность финальной продувки   (T5)

// внешняя промывка иголок - включен клапан 3

let Tsc8=15; // длительность прокачки детергента
let Tsc9=15; // длительность прокачки растворителя (воды)
let Tsc10=15; // длительность продувки

// скорости работы насосов (насос 1 - кровяной насос, насос 2 промывочный насос)
// скорости для стандартной и длительной промывки равны.

let VPAir = [-0.2, 0.8]; // скорости насосов [насос 1, насос 2] при продувке
let VPSol = [-0.1, 0.5]; // скорости насосов [насос 1, насос 2] при прокачке растворителя
let VPDet = [-0.1, 0.5]; // скорости насосов [насос 1, насос 2] при прокачке детергента

//---------------------------------------------------------------------------------------------------------------------------
// ДЛИТЕЛЬНАЯ ПРОМЫВКА

let Tec1=10; // длительность продувки перед прокачкой детергента
let Tec2=100; // длительность прокачки детергента

let Tec3=10; // длительность паузы после прокачки детергента
let Tec4=30; // длительность продувки перед прокачкой растворителя

let Tec5=100; // длительность прокачки растворителя (воды)

let Tec6=10;   // длительность паузы после прокачки растворителя

let Tec7=100; // длительность финальной продувки

// внешняя промывка иголок - включен клапан 3

let Tec8=15; // длительность прокачки детергента

let Tec9=15; // длительность прокачки растворителя (воды)
let Tec10=15; // длительность продувки


//---------------------------------------------------------------------------------------------------------------------------
// ОЧИСТКА

let Tw1=600; // длительность прокачки очистителя из эппендорфа

let VPwCL=[0.3, 0]; // скорость насоса 1 при прокачке очистителя

// после прокачки очистителя запускается цикл длительной промывки


let OK = false;

let AIR = [false, false];
let WATER = [true, false];
let DETERGENT = [true, true];

let INNER = false;
let OUTER = true;

let NONE = 0;
let STOP = 1;
let BREAK = 2;
let ABORT = 3;
let FAIL = 4;
let NEVER = Infinity;

let SOURCE_SWITCH_PAUSE_MS = 250;

const hwExperiment = experiment;

let _cleanOps = [
  // внутренняя промывка
  {txt:"продувка", time:Tsc1, oled:"\x0Cпродувка", html:"Продувка", dst:INNER, src:AIR, pump:VPAir, lift:[true, true], brk:ABORT, rst:BREAK},
  {txt:"детергент", time:Tsc2, oled:"Детергент", html:"Детергент",dst:INNER,  src:DETERGENT, pump:VPDet, lift:[true, true], brk:ABORT},
  {txt:"ожидание", time:Tsc3, oled:"Ожидание", html:"Ожидание", pump:[0, 0], brk:ABORT},
  {txt:"продувка", time:Tsc4, oled:"\x0Cпродувка", html:"Продувка",dst:INNER,  src:AIR, pump:VPAir, lift:[true, true], brk:ABORT},
  {txt:"растворитель", time:Tsc5, oled:"Растворитель", html:"Растворитель",dst:INNER,  src:WATER, pump:VPSol, lift:[true, true], brk:ABORT},
  {txt:"ожидание", time:Tsc6, oled:"Ожидание", html:"Ожидание", pump:[0, 0], brk:ABORT},
  {txt:"продувка", time:Tsc7, oled:"\x0CПродувка", html:"продувка",dst:INNER,  src:AIR, pump:VPAir, lift:[true, true], brk:ABORT},
  // внешняя промывка
  {txt:"детергент", time:Tsc8, oled:"Детергент", html:"Детергент",dst:OUTER,  src:DETERGENT, pump:VPDet, lift:[true, true], brk:ABORT},
  {txt:"растворитель", time:Tsc9, oled:"Растворитель", html:"Растворитель",dst:OUTER,  src:WATER, pump:VPSol, lift:[true, true], brk:ABORT},
];

let _longCleanOps = [
  {txt:"продувка", time:Tec1, oled:"\x0Cпродувка", html:"Продувка", dst:INNER, src:AIR, pump:VPAir, lift:[true, true], brk:ABORT, rst:BREAK},
  {txt:"детергент", time:Tec2, oled:"Детергент", html:"Детергент",dst:INNER,  src:DETERGENT, pump:VPDet, lift:[true, true], brk:ABORT},
  {txt:"ожидание", time:Tec3, oled:"Ожидание", html:"Ожидание", pump:[0, 0], brk:ABORT},
  {txt:"продувка", time:Tec4, oled:"\x0Cпродувка", html:"Продувка",dst:INNER,  src:AIR, pump:VPAir, lift:[true, true], brk:ABORT},
  {txt:"растворитель", time:Tec5, oled:"Растворитель", html:"Растворитель",dst:INNER,  src:WATER, pump:VPSol, lift:[true, true], brk:ABORT},
  {txt:"ожидание", time:Tec6, oled:"Ожидание", html:"Ожидание", pump:[0, 0], brk:ABORT},
  {txt:"продувка", time:Tec7, oled:"\x0CПродувка", html:"продувка",dst:INNER,  src:AIR, pump:VPAir, lift:[true, true], brk:ABORT},
  // внешняя промывка
  {txt:"детергент", time:Tec8, oled:"Детергент", html:"Детергент",dst:OUTER,  src:DETERGENT, pump:VPDet, lift:[true, true], brk:ABORT},
  {txt:"растворитель", time:Tec9, oled:"Растворитель", html:"Растворитель",dst:OUTER,  src:WATER, pump:VPSol, lift:[true, true], brk:ABORT},
];

let _cleanScriptOps = [
  {txt:"старт", src:AIR, pump:[0, 0], route:"/experiment", status:"исследование", brk:FAIL},
  {
    txt:"поставьте стекло",
    lift:[CAMERA_OPEN_STATE, false],
    confirm:{oled:"\x0C\xDC Поставьте\n  стекло", html:"Пожалуйста, поставьте стекло"},
    ok:{
      txt:"закрыть лифт", lift:[true, false], brk:STOP,
      ok:{txt:"проверка стекла", proc:"call", fn:checkGlass, brk:STOP}
    },
    brk:STOP
  },
    _cleanOps,
  {txt:"продувка", oled:"\x0Cпродувка", html:"Продувка", dst:INNER, src:AIR, pump:VPAir, lift:[true, true], time:Tsc7, brk:FAIL, rst:ABORT},
  {txt:"остановить насосы", pump:[0, 0], brk:FAIL},
  {
    txt:"удалите стекло",
    lift:[CAMERA_OPEN_STATE, true],
    confirm:{oled:"\x0C\xDB Удалите\n  стекло", html:"Пожалуйста, удалите стекло"},
    brk:FAIL
  },
  {txt:"готово", oledPrint:"\x0CReady", status:null, lift:[CAMERA_OPEN_STATE, false], pump:[0, 0], route:"/start", reason:"finish", brk:NEVER}
];

let _longCleanScriptOps = [
  {txt:"старт", src:AIR, pump:[0, 0], route:"/experiment", status:"исследование", brk:FAIL},
  {
    txt:"поставьте стекло",
    lift:[CAMERA_OPEN_STATE, false],
    confirm:{oled:"\x0C\xDC Поставьте\n  стекло", html:"Пожалуйста, поставьте стекло"},
    ok:{
      txt:"закрыть лифт", lift:[true, false], brk:STOP,
      ok:{txt:"проверка стекла", proc:"call", fn:checkGlass, brk:STOP}
    },
    brk:STOP
  },
  _longCleanOps,
  {txt:"продувка", oled:"\x0Cпродувка", html:"Продувка", dst:INNER, src:AIR, pump:VPAir, lift:[true, true], time:Tsc7, brk:FAIL, rst:ABORT},
  {txt:"продувка", oled:"\x0Cпродувка", html:"Продувка", dst:OUTER, src:AIR, pump:VPAir, lift:[true, true], time:Tsc10, brk:FAIL, rst:ABORT},
  {txt:"остановить насосы", pump:[0, 0], brk:FAIL},
  {
    txt:"удалите стекло",
    lift:[CAMERA_OPEN_STATE, true],
    confirm:{oled:"\x0C\xDB Удалите\n  стекло", html:"Пожалуйста, удалите стекло"},
    brk:FAIL
  },
  {txt:"готово", oledPrint:"\x0CReady", status:null, lift:[CAMERA_OPEN_STATE, false], pump:[0, 0], dst:INNER, src:AIR, route:"/start", reason:"finish", brk:NEVER}
];

let _experimentOps = [
  {txt:"старт", src:AIR, pump:[0, 0], route:"/experiment", status:"исследование", brk:FAIL},
  {
    txt:"поставьте стекло",
    lift:[CAMERA_OPEN_STATE, false],
    confirm:{oled:"\x0C\xDC Поставьте\n  стекло", html:"Пожалуйста, поставьте стекло"},
    ok:{
      txt:"закрыть лифт", lift:[true, false], brk:STOP,
      ok:{txt:"проверка стекла", proc:"call", fn:checkGlass, brk:STOP}
    },
    brk:STOP
  },
  {
    txt:"поставьте образец",
    lift:[true, false],
    confirm:{oled:"\x0C\xDC Поставьте\n  образец", html:"Пожалуйста, поставьте образец"},
    ok:{txt:"закрыть лифт", lift:[true, true], brk:STOP},
    brk:STOP
  },
  {txt:"пауза", time:Tm2, oled:"\x0Cпауза", html:"пауза", brk:STOP},
  {txt:"заполнение", time:Tm0, oled:"\x0CЗаполнение", html:"Заполнение", pump:function () { return [bloodPumpSpeed(), 0]; }, brk:STOP},
  {
    txt:"меню исследования",
    swMenu:{sw:{"0":{
      short:{t:"/query/click", d:{action:"complete", breakLevel:STOP}},
      long:{t:"/query/click", d:{action:"abort", breakLevel:BREAK}},
      pattern:0x33333333
    }}},
    brk:STOP
  },
  {proc:"experiment", phase:"calibrate", brk:STOP, txt:"калибровка"},
  {proc:"experiment", phase:"measure", brk:STOP, txt:"измерение"},
  {txt:"остановить насосы", pump:[0, 0], brk:BREAK},
  {proc:"experiment", phase:"finalize", brk:BREAK, txt:"калибровка"},
  {proc:"upload", brk:BREAK, txt:"отправка данных"},
  {
    txt:"удалите образец",
    lift:[true, false],
    pump:[0, 0],
    confirm:{oled:"\x0C\xDB Удалите\n  образец", html:"Пожалуйста, удалите образец"},
    ok:{txt:"закрыть лифты", lift:[true, true], brk:ABORT},
    brk:ABORT
  },
  _cleanOps,
  {txt:"продувка", oled:"\x0Cпродувка", html:"Продувка", dst:INNER, src:AIR, pump:VPAir, lift:[true, true], time:Tsc7, brk:FAIL, rst:ABORT},
  {txt:"продувка", oled:"\x0Cпродувка", html:"Продувка", dst:OUTER, src:AIR, pump:VPAir, lift:[true, true], time:Tsc10, brk:FAIL, rst:ABORT},
  {txt:"остановить насосы", pump:[0, 0], brk:FAIL},
  {
    txt:"удалите стекло",
    lift:[CAMERA_OPEN_STATE, true],
    confirm:{oled:"\x0C\xDB Удалите\n  стекло", html:"Пожалуйста, удалите стекло"},
    brk:FAIL
  },
  {txt:"готово", oledPrint:"\x0CReady", status:null, lift:[CAMERA_OPEN_STATE, false], pump:[0, 0], dst:INNER, src:AIR, route:"/start", reason:"finish", brk:NEVER}
];

let _WashScriptOps = [ // Очистка
  {txt:"старт", src:AIR, pump:[0, 0], route:"/experiment", status:"исследование", brk:FAIL},
  {
    txt:"поставьте стекло",
    lift:[CAMERA_OPEN_STATE, false],
    confirm:{oled:"\x0C\xDC Поставьте\n  стекло", html:"Пожалуйста, поставьте стекло"},
    ok:{
      txt:"закрыть лифт", lift:[true, false], brk:STOP,
      ok:{txt:"проверка стекла", proc:"call", fn:checkGlass, brk:STOP}
    },
    brk:STOP
  },
  {
    txt:"поставьте очиститель",
    lift:[true, false],
    confirm:{oled:"\x0C\xDC Поставьте\n  очиститель", html:"Пожалуйста, поставьте очиститель"},
    ok:{txt:"закрыть лифт", lift:[true, true], brk:STOP},
    brk:STOP
  },
  {txt:"пауза", time:Tm2, oled:"\x0Cпауза", html:"пауза", brk:STOP},
  {txt:"очистка", time:Tw1, pump:VPwCL, brk:STOP},
  {txt:"остановить насосы", pump:[0, 0], brk:FAIL},
  {
    txt:"удалите очиститель",
    lift:[true, false],
    confirm:{oled:"\x0C\xDB Удалите\n  образец", html:"Пожалуйста, удалите образец"},
    ok:{txt:"закрыть лифты", lift:[true, true], brk:BREAK},
    brk:BREAK
  },
  _cleanOps,
  {txt:"продувка", oled:"\x0Cпродувка", html:"Продувка", dst:INNER, src:AIR, pump:VPAir, lift:[true, true], time:Tsc7, brk:FAIL, rst:ABORT},
  {txt:"остановить насосы", pump:[0, 0], brk:FAIL},
  {
    txt:"удалите стекло",
    lift:[CAMERA_OPEN_STATE, true],
    confirm:{oled:"\x0C\xDB Удалите\n  стекло", html:"Пожалуйста, удалите стекло"},
    brk:FAIL
  },
  {txt:"готово", oledPrint:"\x0CReady", status:null, lift:[CAMERA_OPEN_STATE, false], pump:[0, 0], dst:INNER, src:AIR, route:"/start", reason:"finish", brk:NEVER}
];

let normalizeRunResult = function (ret, fallbackReason, op) {
  if (ret === undefined || ret === null) {
    return {ran:true, completed:true, reason:fallbackReason || "completed", level:NONE, op:op};
  }
  if (typeof ret === "string") {
    try {
      ret = JSON.parse(ret);
    } catch (e) {
      return {ran:true, completed:true, reason:fallbackReason || ret, level:NONE, op:op};
    }
  }
  if (typeof ret !== "object") {
    return {ran:true, completed:true, reason:fallbackReason || "completed", level:NONE, op:op, value:ret};
  }
  let level = Number(ret.level ?? ret.breakLevel ?? NONE);
  if (!Number.isFinite(level)) {
    level = NONE;
  }
  return {
    ran: ret.ran !== false,
    completed: ret.completed !== false && ret.ran !== false,
    reason: ret.reason || ret.status || fallbackReason || "completed",
    level: level,
    op: op,
    value: ret.value ?? ret,
    saved: ret.saved
  };
};

let currentBreakLevel = function () {
  let level = getBreakLevel();
  if (typeof level !== "number" || !Number.isInteger(level) || level < NONE || level > FAIL) {
    throw new Error("Invalid break level response");
  }
  return level;
};

let rememberBreakLevel = function (ctx, level) {
  if (!ctx) {
    return NONE;
  }
  level = Number(level);
  if (!Number.isFinite(level)) {
    level = NONE;
  }
  ctx.breakLevel = Math.max(Number(ctx.breakLevel) || NONE, level);
  return ctx.breakLevel;
};

let effectiveBreakLevel = function (ctx) {
  return Math.max(currentBreakLevel(), Number(ctx && ctx.breakLevel) || NONE);
};

let optionalNumberArg = function (value) {
  let number = Number(value);
  return Number.isFinite(number) ? number : null;
};

let experimentPhaseDurationSec = function (phase, ctx) {
  if (typeof experimentPhaseDuration === "function") {
    let duration = Number(experimentPhaseDuration(phase, optionalNumberArg(ctx && ctx.duration), optionalNumberArg(ctx && ctx.samplerate)));
    if (Number.isFinite(duration) && duration > 0) {
      return duration;
    }
  }
  if (phase === "measure") {
    let duration = Number(ctx && ctx.duration);
    return Number.isFinite(duration) && duration > 0 ? duration : 0;
  }
  return 0;
};

let experimentPhaseLocalStart = function (phase, ctx) {
  if (typeof experimentPhaseProgressStart !== "function") {
    return null;
  }
  let value = Number(experimentPhaseProgressStart(phase, optionalNumberArg(ctx && ctx.duration), optionalNumberArg(ctx && ctx.samplerate)));
  return Number.isFinite(value) && value >= 0 ? value : null;
};

let experimentPhaseLocalSize = function (phase, ctx) {
  if (typeof experimentPhaseProgressDuration !== "function") {
    return null;
  }
  let value = Number(experimentPhaseProgressDuration(phase, optionalNumberArg(ctx && ctx.duration), optionalNumberArg(ctx && ctx.samplerate)));
  return Number.isFinite(value) && value > 0 ? value : null;
};

let operationTime = function (op, ctx) {
  if (!op || typeof op === "function") {
    return 0;
  }
  if (op.time !== undefined && op.time !== null) {
    let time = Number(typeof op.time === "function" ? op.time(op, ctx) : op.time);
    return Number.isFinite(time) && time > 0 ? time : 0;
  }
  if (op.proc === "experiment") {
    return experimentPhaseDurationSec(op.phase, ctx);
  }
  return 0;
};

// Only the interpreter expands DSL and resolves operation durations.
let buildRunPlan = function (op, ctx, steps) {
  if (Array.isArray(op)) {
    for (let item of op) buildRunPlan(item, ctx, steps);
  } else if (op && typeof op !== "function") {
    let ids = ctx.stepIds.get(op);
    if (!ids) ctx.stepIds.set(op, ids = []);
    ids.push(steps.length);
    steps.push({txt:op.html || op.txt || op.status || op.oled || op.proc || "", time:operationTime(op, ctx)});
    if (op.ok !== undefined) buildRunPlan(op.ok, ctx, steps);
  }
  return steps;
};

let operationHardwareState = {
  src: null,
  dst: null,
  pump: [null, null]
};

let sameArrayValues = function (left, right, size) {
  if (!left || !right) {
    return false;
  }
  for (let i = 0; i < size; i++) {
    if (!!left[i] !== !!right[i]) {
      return false;
    }
  }
  return true;
};

let samePumpValue = function (left, right) {
  return left === right || (Number.isNaN(left) && Number.isNaN(right));
};

let invalidateOperationHardwareState = function () {
  operationHardwareState.src = null;
  operationHardwareState.dst = null;
  operationHardwareState.pump = [null, null];
};

let applySource = function (src) {
  if (!src) {
    return;
  }
  valve1(!!src[0]);
  valve2(!!src[1]);
};

let applyDestination = function (dst) {
  if (dst === undefined || dst === null || typeof valve3 !== "function") {
    return;
  }
  valve3(!!dst);
};

let applyPumps = function (pump) {
  if (!pump) {
    return;
  }
  if (pump.length > 0) {
    pump1(pump[0]);
  }
  if (pump.length > 1) {
    pump2(pump[1]);
  }
};

let resolvePump = function (pump, op, ctx) {
  if (typeof pump === "function") {
    return pump(op, ctx);
  }
  return pump;
};

let applyPumpChanges = function (pump) {
  if (!pump) {
    return;
  }
  let nextPump = operationHardwareState.pump.slice();
  if (pump.length > 0 && !samePumpValue(operationHardwareState.pump[0], pump[0])) {
    pump1(pump[0]);
    nextPump[0] = pump[0];
  }
  if (pump.length > 1 && !samePumpValue(operationHardwareState.pump[1], pump[1])) {
    pump2(pump[1]);
    nextPump[1] = pump[1];
  }
  operationHardwareState.pump = nextPump;
};

let applyOperationSource = function (op) {
  let hasSource = !!op.src;
  let hasDestination = op.dst !== undefined && op.dst !== null;
  let sourceChanged = hasSource && !sameArrayValues(operationHardwareState.src, op.src, Math.min(op.src.length, 2));
  let destinationChanged = hasDestination && operationHardwareState.dst !== !!op.dst;
  if (sourceChanged || destinationChanged) {
    pumpsOff();
    operationHardwareState.pump = [0, 0];
    if (sourceChanged) {
      applySource(op.src);
      operationHardwareState.src = [!!op.src[0], !!op.src[1]];
    }
    if (destinationChanged) {
      applyDestination(op.dst);
      operationHardwareState.dst = !!op.dst;
    }
    sleepMs(SOURCE_SWITCH_PAUSE_MS);
  }
  return sourceChanged || destinationChanged;
};

let applyLifts = function (lift, threshold) {
  if (!lift) {
    return;
  }
  if (lift.length > 0) {
    if (lift[0] === "middle") {
      if (!liftOpenMiddle(undefined, threshold)) return false;
    } else if (lift[0]) {
      if (!liftClose(undefined, threshold)) {
        return false;
      }
    } else {
      if (!liftOpen(undefined, threshold)) return false;
    }
  }
  if (lift.length > 1) {
    if (!(lift[1] ? sliftClose(undefined, threshold) : sliftOpen(undefined, threshold))) return false;
  }
  return true;
};

let processors = {};

let confirmText = function (value, index, fallback) {
  if (Array.isArray(value)) {
    return value[index] || fallback;
  }
  if (typeof value === "string") {
    return index === 0 ? value : fallback;
  }
  if (value) {
    return (index === 0 ? value.oled : value.html) || fallback;
  }
  return fallback;
};

processors.progress = function (op, ctx, index) {
  applyOperationSource(op);
  if (applyLifts(op.lift, op.brk ?? FAIL) === false) {
    return normalizeRunResult({level:currentBreakLevel(), completed:false, reason:"lift"}, "lift", op);
  }
  applyPumpChanges(resolvePump(op.pump, op, ctx));
  if (op.route !== undefined) {
    uiNavigate(op.route, op.reason || op.txt || "");
  }
  if (op.status !== undefined) {
    statusText(op.status);
  } else if (op.txt !== undefined) {
    statusText(op.txt);
  }
  if (op.swMenu !== undefined) {
    swMenu(op.swMenu);
  }
  if (op.oledPrint !== undefined) {
    oledPrint(op.oledPrint);
  }
  if (op.time !== undefined && op.time !== null) {
    let time = operationTime(op, ctx);
    let oled = op.oled || op.txt || "";
    let progressResult = runWait(ctx.runId, time, op.brk ?? FAIL, effectiveBreakLevel(ctx), oled);
    let normalizedProgressResult = normalizeRunResult(progressResult, "completed", op);
    if (normalizedProgressResult.completed === false) {
      return normalizedProgressResult;
    }
  }
  if (op.confirm !== undefined) {
    let ok = confirm(confirmText(op.confirm, 0, op.txt || ""), confirmText(op.confirm, 1, op.txt || ""), op.brk ?? FAIL);
    if (!ok) {
      return normalizeRunResult({level:currentBreakLevel(), completed:false, reason:"cancel"}, "cancel", op);
    }
  }
  if (op.ok !== undefined) {
    if (index !== undefined) runStep(ctx.runId, index, "done");
    return run(op.ok, ctx);
  }
  return normalizeRunResult({level:currentBreakLevel()}, "completed", op);
};

processors.experiment = function (op, ctx) {
  statusText(op.txt);
  runRange(ctx.runId, experimentPhaseLocalStart(op.phase, ctx), experimentPhaseLocalSize(op.phase, ctx));
  let ret = op.phase
    ? experimentPhase(op.phase, optionalNumberArg(ctx.duration), optionalNumberArg(ctx.samplerate))
    : hwExperiment(optionalNumberArg(ctx.duration), optionalNumberArg(ctx.samplerate));
  invalidateOperationHardwareState();
  return normalizeRunResult(ret, "completed", op);
};

processors.upload = function (op, ctx) {
  statusText(op.txt);
  let ret = uploadExperiment();
  return normalizeRunResult(ret, "completed", op);
};

processors.call = function (op, ctx) {
  let ret = op.fn(op, ctx);
  invalidateOperationHardwareState();
  if (ret === undefined || ret === null) {
    ret = {level:currentBreakLevel()};
  }
  return normalizeRunResult(ret, "completed", op);
};

let runObject = function (op, ctx) {
  ctx = ctx || {};
  if (op.rst !== undefined && op.rst !== null) {
    clearBreak(op.rst);
    if ((Number(ctx.breakLevel) || NONE) <= op.rst) {
      ctx.breakLevel = NONE;
    }
  }

  let ids = ctx.stepIds.get(op);
  let index = ids && ids.shift();
  let brk = op.brk ?? FAIL;
  let level = effectiveBreakLevel(ctx);
  if (op.force !== true && brk !== NEVER && level >= brk) {
    if (index !== undefined) runStep(ctx.runId, index, "skipped");
    rememberBreakLevel(ctx, level);
    return {ran:false, completed:false, reason:"skipped", level:level, op:op};
  }

  let proc = op.proc || "progress";
  let processor = processors[proc];
  if (!processor) {
    throw new Error("Unknown operation processor: " + proc);
  }
  if (index !== undefined) runStep(ctx.runId, index, "current", brk, proc === "progress");
  let result = normalizeRunResult(processor(op, ctx, index), "completed", op);
  rememberBreakLevel(ctx, result.level);
  if (index !== undefined) runStep(ctx.runId, index, result.completed === false || (brk !== NEVER && result.level > brk) ? "skipped" : "done");
  return result;
};

let executeOperation = function (op, ctx) {
  if (Array.isArray(op)) {
    let result = {ran:true, completed:true, reason:"completed", level:effectiveBreakLevel(ctx), op:op};
    let breakResult = null;
    for (let i = 0; i < op.length; i++) {
      result = run(op[i], ctx);
      if (breakResult === null && result.level >= STOP) {
        breakResult = result;
      }
    }
    return breakResult || result;
  }
  if (typeof op === "function") {
    return run({proc:"call", fn:op}, ctx);
  }
  return runObject(op, ctx);
};

let run = function (op, ctx) {
  ctx = ctx || {};
  if (ctx.runId !== undefined) return executeOperation(op, ctx);
  ctx.stepIds = new WeakMap();
  ctx.runId = runBegin(ctx.title, buildRunPlan(op, ctx, []));
  let reason = "error";
  try {
    let result = executeOperation(op, ctx);
    reason = result.reason;
    return result;
  } finally {
    try { runEnd(ctx.runId, reason); }
    finally { delete ctx.runId; delete ctx.stepIds; }
  }
};

let query=function (oledText, htmlText, threshold) {
  statusSubText("запрос");
  swMenu({sw:{
    "0":{
      short:{t:"/query/click", d:{action:"confirm"}},
      long:{t:"/query/click", d:{action:"cancel"}},
      pattern:0x00ff00ff
    }
  }});
  let ret=requestAction(oledText, htmlText, false, null, threshold ?? STOP);
  swMenu({sw:{}});
  statusSubText();
  return !ret;
};

let confirm=function (oledText, htmlText, threshold) {
  statusSubText("запрос");
  swMenu({sw:{
    "0":{
      short:{t:"/query/click", d:{action:"confirm"}},
      long:{t:"/query/click", d:{action:"confirm"}},
      pattern:0x00ff00ff
    }
  }});
  let ret=requestAction(oledText, htmlText, true, null, threshold ?? STOP);
  swMenu({sw:{}});
  statusSubText();
  return !ret;
};

const origLiftClose = liftClose;
liftClose = function (...args) {
  statusSubText("закрываем");
  try {
    return origLiftClose.apply(this, args);
  } finally {
    statusSubText("");
  }
};

function checkGlass(op, ctx) {
  const threshold = op.brk;
  const camera = conf.hardware.camera;
  if (!camera || typeof camera.cap !== "number" || !Number.isFinite(camera.cap)
      || typeof camera.tolerance !== "number" || !Number.isFinite(camera.tolerance)
      || camera.tolerance < 0) {
    throw new Error("Invalid hardware.camera.cap/tolerance settings");
  }

  while (effectiveBreakLevel(ctx) < threshold) {
    const cap = getCap();
    if (effectiveBreakLevel(ctx) >= threshold || !Number.isFinite(cap)) break;
    if (cap >= camera.cap - camera.tolerance && cap <= camera.cap + camera.tolerance) return;

    if (!applyLifts([CAMERA_OPEN_STATE], threshold) || effectiveBreakLevel(ctx) >= threshold) break;
    if (!confirm("\x0CПлохо установлено стекло", "Плохо установлено стекло", threshold)
        || effectiveBreakLevel(ctx) >= threshold) break;
    if (!liftClose(undefined, threshold)) break;
  }

  return {completed:false, reason:"glass-check", level:Math.max(threshold, effectiveBreakLevel(ctx))};
}

const origLiftOpen = liftOpen;
const origLiftOpenMiddle = liftOpenMiddle;
liftOpenMiddle = function (...args) {
  statusSubText("приоткрываем");
  try {
    return origLiftOpenMiddle.apply(this, args);
  } finally {
    statusSubText("");
  }
};

liftOpen = function (...args) {
  statusSubText("открываем");
  const ret = origLiftOpen.apply(this, args);
  statusSubText("");
  return ret;
};

const origSliftClose = sliftClose;
sliftClose = function (...args) {
  statusSubText("закрываем");
  const ret = origSliftClose.apply(this, args);
  statusSubText("");
  return ret;
};

const origSliftOpen = sliftOpen;
sliftOpen = function (...args) {
  statusSubText("открываем");
  const ret = origSliftOpen.apply(this, args);
  statusSubText("");
  return ret;
};

let liftsOpen = function () {
  statusSubText("открываем");
  origLiftOpenMiddle(0);
  origSliftOpen(0);
  let ret = !!origLiftOpenMiddle() && !!origSliftOpen();
  statusSubText("");
  return ret;
};

let liftsClose = function () {
  statusSubText("закрываем");
  origLiftClose(0);
  origSliftClose(0);
  let ret = !!liftClose() && !!origSliftClose();
  statusSubText("");
  return ret;
};

let pumpsOff=function () {
  pump1(0); pump2(0);
};

let allOff=function () {
  pump1(0); pump2(0);
  valve1(false); valve2(false);
};

let mm=function () {
  swMenu({sw:{
    "0":{
      pattern:-1,
      short:{t:"/run/js", d:{"script":"exp(900,1);"}},
      long:{t:"/run/js", d:{"script":"exp(300,10);"}},
    },
    "2":{pattern:0},
    "1":{
        pattern:0,
        short:{t:"/run/js", d:{"script":"liftToggle();"}},
    }
  }});
};

let exp = function (d, s, title) {
  return run(_experimentOps, {duration:d, samplerate:s, title:title || "Исследование"});
};
mm();
"Script loaded";
