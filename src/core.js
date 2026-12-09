/* 下班倒计时 · 核心层：时间计算 + 悬浮形象渲染 + 交互
 * 占位符 __PET_URI__ / __FACE_URI__ 由 tools/build.cjs 在构建时替换为 data URI。
 * 同时暴露到 globalThis.__OWC__，便于预览沙盒与插件层复用。
 */
const NS = 'dsh-offwork-countdown'
const STORAGE_KEY = NS + ':v1'
const PET_URI = '__PET_URI__'
const FACE_URI = '__FACE_URI__'

const DEFAULTS = { start: '09:30', hours: 8, hidden: false, pos: null, size: 0.6 }
const HOURS_CHOICES = [8, 8.5]
const SIZE_MIN = 0.08, SIZE_MAX = 1.5, SIZE_STEP = 0.02

/* ---------- 时间 ---------- */

function pad2(n) { return n < 10 ? '0' + n : String(n) }

function parseClock(value) {
  if (typeof value !== 'string') return null
  const m = /^(\d{1,2}):(\d{2})$/.exec(value.trim())
  if (!m) return null
  const h = Number(m[1]), min = Number(m[2])
  if (h > 23 || min > 59) return null
  return h * 60 + min
}

function formatClock(minutes) {
  const m = ((minutes % 1440) + 1440) % 1440
  return pad2(Math.floor(m / 60)) + ':' + pad2(m % 60)
}

function normalizeSettings(raw) {
  const s = Object.assign({}, DEFAULTS, raw && typeof raw === 'object' ? raw : {})
  const start = parseClock(s.start)
  const hours = HOURS_CHOICES.indexOf(Number(s.hours)) >= 0 ? Number(s.hours) : DEFAULTS.hours
  const pos = s.pos && typeof s.pos === 'object' && isFinite(s.pos.x) && isFinite(s.pos.y) ? { x: Number(s.pos.x), y: Number(s.pos.y) } : null
  let size = normalizeSize(s.size)
  let sized = s.sized === true
  // 一次性迁移：早期版本默认 100%，对现在来说偏大，未手动调过就换成新的默认 60%
  if (!sized && Number(s.size) === 1) { size = DEFAULTS.size; sized = false }
  return { start: start == null ? '' : formatClock(start), hours, hidden: !!s.hidden, pos, size, sized }
}

/** 把任意输入收敛到 0.2–1.5、步长 0.05 的显示倍率（0.2 时形象约 50×68px） */
function normalizeSize(value) {
  const n = Number(value)
  if (!isFinite(n) || n <= 0) return DEFAULTS.size
  const clamped = Math.min(SIZE_MAX, Math.max(SIZE_MIN, n))
  return Number((Math.round(clamped / SIZE_STEP) * SIZE_STEP).toFixed(2))
}

function startOn(day, clock) {
  const d = new Date(day.getFullYear(), day.getMonth(), day.getDate())
  d.setMinutes(clock)
  return d
}

/** 返回当前生效的时间窗：{ startMs, endMs, phase }；没有设置时返回 null */
function activeWindow(settings, now) {
  if (!settings || !settings.start) return null
  const clock = parseClock(settings.start)
  if (clock == null) return null
  const spanMs = Math.round(settings.hours * 3600 * 1000)
  const t = (now || new Date()).getTime()
  const candidates = [-2, -1, 0, 1].map((offset) => {
    const day = new Date(t + offset * 86400000)
    const startMs = startOn(day, clock).getTime()
    return { startMs, endMs: startMs + spanMs }
  })
  const current = candidates.filter((w) => t >= w.startMs && t < w.endMs).sort((a, b) => b.endMs - a.endMs)[0]
  if (current) return Object.assign({ phase: 'working' }, current)
  const next = candidates.filter((w) => w.startMs > t).sort((a, b) => a.startMs - b.startMs)[0]
  const last = candidates.filter((w) => w.endMs <= t).sort((a, b) => b.endMs - a.endMs)[0]
  if (last && next) {
    // 两次班次之间：离「刚下班」更近就继续显示加班累计，离「要上班」更近就倒计时上班
    const sinceEnd = t - last.endMs
    const untilNext = next.startMs - t
    return sinceEnd < untilNext
      ? { startMs: last.startMs, endMs: last.endMs, phase: 'done' }
      : { startMs: next.startMs, endMs: next.endMs, phase: 'before' }
  }
  if (next) return { startMs: next.startMs, endMs: next.endMs, phase: 'before' }
  if (last) return { startMs: last.startMs, endMs: last.endMs, phase: 'done' }
  return null
}

function formatClockAt(ms) { const d = new Date(ms); return pad2(d.getHours()) + ':' + pad2(d.getMinutes()) }

function formatRemaining(ms) {
  const total = Math.max(0, Math.ceil(ms / 1000))
  const h = Math.floor(total / 3600)
  const m = Math.floor((total % 3600) / 60)
  const s = total % 60
  return pad2(h) + ':' + pad2(m) + ':' + pad2(s)
}

function formatDuration(ms) {
  const total = Math.max(0, Math.floor(ms / 60000))
  const h = Math.floor(total / 60), m = total % 60
  if (h <= 0) return m + ' 分钟'
  return h + ' 小时' + (m ? ' ' + m + ' 分' : '')
}

function displaySettings(settings, now) {
  const w = activeWindow(settings, now)
  const hoursLabel = settings.hours === 8 ? '8 小时' : '8.5 小时'
  if (!w) {
    return { phase: 'idle', big: '--:--:--', head: '未设置', caption: '设置上班时间', accent: 'idle' }
  }
  const endText = formatClockAt(w.endMs)
  if (w.phase === 'working') {
    return { phase: 'working', big: formatRemaining(w.endMs - (now || new Date()).getTime()), head: '距离下班', caption: endText + ' 下班 · 干满 ' + hoursLabel, accent: 'work' }
  }
  if (w.phase === 'before') {
    return { phase: 'before', big: formatRemaining(w.startMs - (now || new Date()).getTime()), head: '距离上班', caption: formatClockAt(w.startMs) + ' 上班', accent: 'before' }
  }
  return { phase: 'done', big: formatRemaining((now || new Date()).getTime() - w.endMs), head: '已下班', caption: '今天辛苦了 · ' + formatClockAt(w.endMs) + ' 收工', accent: 'done' }
}

/* ---------- 存储 ---------- */

function readSettings(storage) {
  try {
    const raw = storage.getItem(STORAGE_KEY)
    if (!raw) return normalizeSettings(null)
    return normalizeSettings(JSON.parse(raw))
  } catch (err) {
    return normalizeSettings(null)
  }
}

function writeSettings(storage, next) {
  const value = normalizeSettings(next)
  try { storage.setItem(STORAGE_KEY, JSON.stringify(value)) } catch (err) {}
  return value
}

/* ---------- 样式 ---------- */

const CSS = `
.owc-root{position:fixed;z-index:2147482000;inset:0;pointer-events:none;
  font-family:var(--dsw-font-family,-apple-system,"Segoe UI","Microsoft YaHei",sans-serif);}
.owc-pet{position:absolute;right:24px;bottom:18px;width:calc(250px * var(--owc-scale,1));height:calc(340px * var(--owc-scale,1));pointer-events:auto;
  transform:translate(var(--owc-dx,0px),var(--owc-dy,0px));touch-action:none;user-select:none;
  transition:opacity .18s ease,width .18s ease,height .18s ease;}
.owc-pet[data-dragging="true"]{cursor:grabbing;transition:none;}
.owc-glow{position:absolute;left:50%;bottom:6px;width:210px;height:56px;
  transform:translateX(-50%) scale(var(--owc-scale,1));transform-origin:50% 100%;
  background:radial-gradient(50% 50% at 50% 50%,rgba(96,150,255,.26),rgba(96,150,255,0) 72%);
  filter:blur(3px);mix-blend-mode:screen;}
.owc-stage{position:absolute;left:50%;bottom:0;width:250px;height:340px;margin-left:-125px;
  transform:scale(var(--owc-scale,1));transform-origin:50% 100%;
  display:flex;justify-content:center;align-items:flex-end;
  perspective:680px;perspective-origin:50% 72%;cursor:grab;}
.owc-rig{position:relative;width:100%;height:100%;transform-style:preserve-3d;
  transform:rotateX(var(--owc-rx,0deg)) rotateY(var(--owc-ry,0deg));
  transition:transform .28s ease-out;}
.owc-bob{position:relative;width:100%;height:100%;transform-style:preserve-3d;
  animation:owc-bob 4.6s ease-in-out infinite;}
.owc-depth{position:absolute;left:50%;bottom:22px;height:300px;width:auto;z-index:0;pointer-events:none;
  transform:translateX(-50%) translate(7px,9px) scale(1.005);
  filter:blur(9px) brightness(.5) saturate(.9);opacity:.3;}
.owc-char{position:absolute;left:50%;bottom:22px;height:300px;width:auto;z-index:2;
  transform:translateX(-50%) translateZ(22px);transform-style:preserve-3d;
  filter:drop-shadow(0 14px 20px rgba(24,38,70,.26)) drop-shadow(0 2px 0 rgba(255,255,255,.45));
  will-change:transform;}
.owc-char-rim{display:none;position:absolute;left:50%;bottom:22px;height:300px;width:186px;z-index:3;pointer-events:none;
  transform:translateX(-50%) translateZ(23px);
  background:linear-gradient(112deg,rgba(255,255,255,.5),rgba(255,255,255,0) 34%,rgba(120,180,255,.22) 66%,rgba(120,180,255,0) 82%);
  mix-blend-mode:overlay;opacity:.7;border-radius:48% 48% 40% 40%;}
.owc-shadow{position:absolute;left:50%;bottom:12px;width:calc(150px * var(--owc-scale,1));height:calc(26px * var(--owc-scale,1));transform:translateX(-50%);
  background:radial-gradient(50% 50% at 50% 50%,rgba(20,32,60,.34),rgba(20,32,60,0) 70%);
  animation:owc-shadow 4.6s ease-in-out infinite;}@keyframes owc-bob{0%,100%{transform:translateY(0)}50%{transform:translateY(-7px)}}
@keyframes owc-shadow{0%,100%{transform:translateX(-50%) scale(1);opacity:.85}50%{transform:translateX(-50%) scale(.9);opacity:.6}}

/* 牌子 */
.owc-board{position:absolute;left:50%;bottom:74px;width:156px;transform:translateX(-50%) translateZ(48px) rotate(-2.2deg);
  transform-style:preserve-3d;padding:9px 10px 8px;border-radius:13px;text-align:center;
  background:linear-gradient(168deg,#fffdf6 0%,#fbf4e4 46%,#f2e8d2 100%);
  border:1.5px solid rgba(196,168,112,.85);
  box-shadow:0 14px 26px -10px rgba(26,42,74,.5),0 2px 0 rgba(255,255,255,.9) inset,
    0 -3px 0 rgba(160,132,84,.28) inset,0 0 0 4px rgba(255,255,255,.42);
  color:#20344f;}
.owc-board::before{content:"";position:absolute;inset:-4px;border-radius:16px;pointer-events:none;
  background:linear-gradient(120deg,rgba(255,255,255,.6),rgba(255,255,255,0) 42%,rgba(255,255,255,.35) 74%,rgba(255,255,255,0));
  mix-blend-mode:screen;}
.owc-board::after{content:"";position:absolute;left:50%;top:-9px;width:14px;height:14px;margin-left:-7px;
  border-radius:50%;background:radial-gradient(circle at 34% 30%,#fff3c4,#e0b64f 58%,#a97f22);
  box-shadow:0 1px 2px rgba(0,0,0,.35),0 0 0 1.5px rgba(255,255,255,.7);}
.owc-board-head{font-size:9.5px;letter-spacing:2.6px;color:#8d7351;margin-bottom:1px;}
.owc-board-time{font-size:26px;line-height:1.12;font-weight:800;font-variant-numeric:tabular-nums;
  letter-spacing:.6px;color:#1f3a63;text-shadow:0 1px 0 rgba(255,255,255,.85);}
.owc-board-cap{font-size:9.5px;line-height:1.35;color:#8b8f99;margin-top:2px;white-space:nowrap;
  overflow:hidden;text-overflow:ellipsis;}
.owc-board[data-accent="done"] .owc-board-time{color:#1c7a52;}
.owc-board[data-accent="before"] .owc-board-time{color:#8a6a1f;}
.owc-board[data-accent="idle"] .owc-board-time{color:#98a2b3;font-size:19px;letter-spacing:2px;}

/* 扶牌的小手 */
.owc-hand{position:absolute;bottom:131px;transform-style:preserve-3d;width:15px;height:19px;border-radius:7px 7px 8px 8px;z-index:5;
  background:linear-gradient(180deg,#f9e6db 0%,#f3d2c2 100%);
  box-shadow:0 2px 4px rgba(20,30,55,.28),inset 0 1px 0 rgba(255,255,255,.75);}
.owc-hand::before{content:"";position:absolute;left:-3px;right:-3px;top:-5px;height:7px;border-radius:6px 6px 3px 3px;
  background:linear-gradient(180deg,#3d5787,#25375c);}
.owc-hand::after{content:"";position:absolute;left:-2px;right:-2px;top:1px;height:4px;border-radius:3px;
  background:rgba(255,255,255,.85);opacity:.9;}
.owc-hand-l{left:calc(50% - 62px);transform:translateZ(54px) rotate(-13deg);}
.owc-hand-r{right:calc(50% - 62px);transform:translateZ(54px) rotate(13deg);}

/* 工具按钮 */
.owc-tools{position:absolute;top:8px;right:6px;display:flex;gap:6px;opacity:0;transform:translateY(-4px) scale(clamp(.6,var(--owc-scale,1),1));transform-origin:top right;
  transition:opacity .16s ease,transform .16s ease;pointer-events:none;z-index:6;}
.owc-pet:hover .owc-tools,.owc-tools:focus-within{opacity:1;transform:scale(clamp(.6,var(--owc-scale,1),1));pointer-events:auto;}
.owc-tool{width:26px;height:26px;border-radius:50%;border:1px solid rgba(255,255,255,.7);
  background:rgba(255,255,255,.72);backdrop-filter:blur(6px);color:#3a4a66;font-size:13px;line-height:1;
  display:grid;place-items:center;cursor:pointer;padding:0;box-shadow:0 2px 6px rgba(20,32,60,.18);}
.owc-tool:hover{background:#fff;color:#1b2a45;}

/* 小挂件模式（< 45%）：形象缩到 50px 级时牌子按屏幕像素兜底，时间仍然看得清。
   注意牌子在 .owc-stage 内，会被 --owc-scale 再缩一次，所以这里用 (屏幕像素 / scale) 反算。 */
.owc-tiny .owc-board{width:max(156px,calc(58px / var(--owc-scale,1)));background:rgba(23,38,66,.92);border-color:rgba(255,255,255,.35);box-shadow:0 2px 6px rgba(16,28,52,.32);
  padding:calc(3px / var(--owc-scale,1)) calc(3px / var(--owc-scale,1));
  border-radius:calc(8px / var(--owc-scale,1));bottom:calc(-10px / var(--owc-scale,1));
  transform:translateX(-50%) translateZ(48px) rotate(-2.2deg);}
.owc-tiny .owc-board::before{display:none;}
.owc-tiny .owc-head,.owc-tiny .owc-cap,.owc-tiny .owc-pin,.owc-tiny .owc-hand{display:none;}
.owc-tiny .owc-board-time{font-size:max(26px,calc(9.5px / var(--owc-scale,1)));line-height:1.25;letter-spacing:.2px;color:#fff;}
.owc-tiny .owc-shadow{opacity:.5;}
/* 纳米模式（< 16%，约 20–40px）：牌子彻底让位，只留小人，时间放进悬停提示 */
.owc-nano .owc-board{display:none;}
.owc-nano .owc-shadow{opacity:.4;}
/* 收起后的小图标 */
.owc-chip{position:absolute;right:26px;bottom:32px;width:max(26px,calc(58px * var(--owc-scale,1)));height:max(26px,calc(58px * var(--owc-scale,1)));border-radius:50%;pointer-events:auto;
  border:2px solid rgba(255,255,255,.92);cursor:pointer;padding:0;overflow:visible;
  background:radial-gradient(circle at 50% 30%,#dbeaff,#9cc4ff 72%);
  box-shadow:0 10px 22px -8px rgba(28,44,80,.55),0 0 0 4px rgba(255,255,255,.28);
  animation:owc-chip-in .22s ease-out;}
.owc-chip-face{display:block;width:100%;height:100%;border-radius:50%;overflow:hidden;}
.owc-chip-img{width:100%;height:100%;object-fit:cover;object-position:50% 24%;display:block;transform:scale(1.02);}
.owc-chip-badge{position:absolute;left:50%;bottom:-9px;transform:translateX(-50%);white-space:nowrap;
  font-size:9.5px;font-weight:700;font-variant-numeric:tabular-nums;color:#fff;padding:2px 7px;border-radius:9px;
  background:rgba(23,38,66,.86);letter-spacing:.3px;box-shadow:0 2px 5px rgba(16,28,52,.3);
  border:1px solid rgba(255,255,255,.35);}
.owc-chip:hover{filter:brightness(1.05);}
@keyframes owc-chip-in{from{transform:scale(.7);opacity:0}to{transform:scale(1);opacity:1}}

/* 设置面板 */
.owc-panel{position:absolute;right:calc(100% + 14px);bottom:66px;width:268px;pointer-events:auto;padding:14px;
  border-radius:16px;background:var(--dsw-alias-bg-layer-1,#fff);color:var(--dsw-alias-label-primary,#1c2230);
  border:1px solid var(--dsw-alias-border-l2,#e2e6ee);
  box-shadow:0 20px 50px -18px rgba(16,28,52,.45),0 2px 6px rgba(16,28,52,.08);
  font-size:12px;animation:owc-panel-in .16s ease-out;transform-origin:bottom right;z-index:9;}
@keyframes owc-panel-in{from{opacity:0;transform:scale(.96) translateY(6px)}to{opacity:1;transform:none}}
.owc-panel[data-anchor="root"]{right:24px;bottom:104px;}
.owc-panel h4{margin:0 0 10px;font-size:13px;font-weight:600;display:flex;align-items:center;gap:8px;}
.owc-panel h4 small{font-weight:400;color:var(--dsw-alias-label-tertiary,#8a93a5);font-size:11px;}
.owc-row{display:flex;align-items:center;justify-content:space-between;gap:10px;margin-bottom:10px;}
.owc-row-label{color:var(--dsw-alias-label-secondary,#5b6474);}
.owc-time{font:inherit;font-size:13px;width:96px;padding:4px 6px;text-align:center;border-radius:8px;color:inherit;
  background:var(--dsw-alias-bg-layer-2,#f4f6fa);border:1px solid var(--dsw-alias-border-l2,#e2e6ee);}
.owc-seg{display:inline-flex;padding:2px;border-radius:9px;background:var(--dsw-alias-bg-layer-2,#f4f6fa);
  border:1px solid var(--dsw-alias-border-l2,#e2e6ee);}
.owc-seg button{border:0;background:transparent;color:inherit;font-size:12px;padding:3px 10px;border-radius:7px;cursor:pointer;}
.owc-seg button[data-on="true"]{background:var(--dsw-alias-brand-primary,#3b6ef6);color:#fff;box-shadow:0 1px 2px rgba(0,0,0,.15);}
.owc-actions{display:flex;gap:8px;margin-top:12px;}
.owc-size{display:flex;align-items:center;gap:8px;}
.owc-range{-webkit-appearance:none;appearance:none;width:104px;height:4px;border-radius:3px;
  background:linear-gradient(90deg,var(--dsw-alias-brand-primary,#3b6ef6) var(--owc-fill,50%),var(--dsw-alias-border-l2,#e2e6ee) var(--owc-fill,50%));
  outline:none;cursor:pointer;}
.owc-range::-webkit-slider-thumb{-webkit-appearance:none;width:13px;height:13px;border-radius:50%;background:#fff;
  border:2px solid var(--dsw-alias-brand-primary,#3b6ef6);box-shadow:0 1px 3px rgba(20,32,60,.3);cursor:grab;}
.owc-range::-moz-range-thumb{width:12px;height:12px;border-radius:50%;background:#fff;
  border:2px solid var(--dsw-alias-brand-primary,#3b6ef6);box-shadow:0 1px 3px rgba(20,32,60,.3);cursor:grab;}
.owc-size-val{font-size:11.5px;font-variant-numeric:tabular-nums;min-width:82px;text-align:right;
  color:var(--dsw-alias-label-secondary,#5b6474);}
.owc-btn{flex:1;font-size:12px;padding:6px 8px;border-radius:9px;cursor:pointer;
  border:1px solid var(--dsw-alias-border-l2,#e2e6ee);background:var(--dsw-alias-bg-layer-2,#f4f6fa);color:inherit;}
.owc-btn:hover{background:var(--dsw-alias-interactive-bg-hover,#eceff6);}
.owc-btn[data-primary="true"]{background:var(--dsw-alias-brand-primary,#3b6ef6);border-color:transparent;color:#fff;}
.owc-hint{margin:9px 0 0;font-size:10.5px;line-height:1.5;color:var(--dsw-alias-label-tertiary,#8a93a5);}
`

/* ---------- 视图 ---------- */

function renderBoard(s) {
  return '' +
    '<div class="owc-board" data-accent="' + s.accent + '">' +
      '<div class="owc-board-head">' + s.head + '</div>' +
      '<div class="owc-board-time" data-owc="time">' + s.big + '</div>' +
      '<div class="owc-board-cap" data-owc="cap">' + s.caption + '</div>' +
    '</div>'
}

function renderPet(state) {
  const s = state.view
  return '' +
    '<div class="owc-pet" data-dragging="false">' +
      '<div class="owc-glow"></div>' +
      '<div class="owc-stage">' +
        '<div class="owc-rig"><div class="owc-bob">' +
          '<img class="owc-depth" alt="" src="' + PET_URI + '" draggable="false">' +
          '<img class="owc-char" alt="" src="' + PET_URI + '" draggable="false">' +
          '<div class="owc-char-rim"></div>' +
          '<div class="owc-shadow"></div>' +
          renderBoard(s) +
          '<div class="owc-hand owc-hand-l"></div>' +
          '<div class="owc-hand owc-hand-r"></div>' +
        '</div></div>' +
      '</div>' +
      '<div class="owc-tools">' +
        '<button class="owc-tool" data-owc="settings" title="设置">⚙</button>' +
        '<button class="owc-tool" data-owc="hide" title="收起">–</button>' +
      '</div>' +
    '</div>'
}

function renderChip(state) {
  return '' +
    '<button class="owc-chip" data-owc="chip" title="展开下班倒计时">' +
      '<span class="owc-chip-face"><img class="owc-chip-img" alt="" src="' + FACE_URI + '" draggable="false"></span>' +
      '<span class="owc-chip-badge" data-owc="chip-badge">' + state.view.big + '</span>' +
    '</button>'
}

function renderPanel(state) {
  const st = state.settings
  return '' +
    '<div class="owc-panel" data-owc="panel">' +
      '<h4>下班倒计时 <small>拖着我可以换位置</small></h4>' +
      '<div class="owc-row"><span class="owc-row-label">上班时间</span>' +
        '<input class="owc-time" type="time" step="300" data-owc="start" value="' + (st.start || DEFAULTS.start) + '"></div>' +
      '<div class="owc-row"><span class="owc-row-label">计薪时长</span>' +
        '<span class="owc-seg">' +
          HOURS_CHOICES.map(function (h) {
            return '<button data-owc="hours" data-hours="' + h + '" data-on="' + (st.hours === h) + '">' + (h === 8 ? '8 小时' : '8.5 小时') + '</button>'
          }).join('') +
        '</span></div>' +
      '<div class="owc-row"><span class="owc-row-label">显示大小</span>' +
        '<span class="owc-size"><input class="owc-range" type="range" data-owc="size" min="' + Math.round(SIZE_MIN * 100) +
          '" max="' + Math.round(SIZE_MAX * 100) + '" step="' + Math.round(SIZE_STEP * 100) +
          '" value="' + Math.round(st.size * 100) + '" style="--owc-fill:' + Math.round((st.size - SIZE_MIN) / (SIZE_MAX - SIZE_MIN) * 100) + '%">' +
          '<b class="owc-size-val" data-owc="size-val">' + Math.round(st.size * 100) + '% · ' + Math.round(250 * st.size) + 'px</b></span></div>' +
      '<div class="owc-actions">' +
        '<button class="owc-btn" data-owc="now">现在上班</button>' +
        '<button class="owc-btn" data-owc="clear">清除</button>' +
        '<button class="owc-btn" data-primary="true" data-owc="close">完成</button>' +
      '</div>' +
      '<p class="owc-hint">进入工作时间后自动倒计时；跨夜班次会顺延到次日。按 Esc 关闭面板。</p>' +
    '</div>'
}

/* ---------- 挂载与交互 ---------- */

function injectStyle(doc) {
  if (!doc || doc.getElementById('owc-style')) return
  const el = doc.createElement('style')
  el.id = 'owc-style'
  el.textContent = CSS
  ;(doc.head || doc.documentElement).appendChild(el)
}

/**
 * 挂载悬浮形象。
 * opts: { doc?, storage?, onChange?, standalone? }
 */
function mount(opts) {
  const o = opts || {}
  const doc = o.doc || (typeof document !== 'undefined' ? document : null)
  const win = doc ? doc.defaultView : null
  const storage = o.storage || (win && win.localStorage) || null
  if (!doc) return null
  injectStyle(doc)

  const state = {
    settings: readSettings(storage),
    view: displaySettings(readSettings(storage), new Date()),
    panel: false,
    drag: null,
    timer: 0,
    pos: null,
  }
  state.pos = state.settings.pos || null

  const root = doc.createElement('div')
  root.className = 'owc-root'
  root.setAttribute('data-owc-root', '')
  doc.body.appendChild(root)

  function vw() { return (win && win.innerWidth) || 1280 }
  function vh() { return (win && win.innerHeight) || 800 }
  const PET_W = 250, PET_H = 340, PAD = 8

  function scale() { return state.settings.size || 1 }
  function setScale(value) {
    root.style.setProperty('--owc-scale', String(value))
    // 特别小的尺寸下牌子会小到看不清，切到「小挂件」样式：保留可读的时间
    root.classList.toggle('owc-tiny', value < 0.45 && value >= 0.2)
    root.classList.toggle('owc-nano', value < 0.2)
  }
  setScale(scale())

  function clampPos(p) {
    if (!p) return null
    const w = PET_W * scale(), h = PET_H * scale()
    return {
      x: Math.max(PAD, Math.min(vw() - w - PAD, p.x)),
      y: Math.max(PAD, Math.min(vh() - h - PAD, p.y)),
    }
  }

  function applyPos() {
    const pet = root.querySelector('.owc-bob') ? root.querySelector('.owc-pet') : null
    if (!pet) return
    if (state.pos) {
      pet.style.left = state.pos.x + 'px'
      pet.style.top = state.pos.y + 'px'
      pet.style.right = 'auto'
      pet.style.bottom = 'auto'
    } else {
      pet.style.left = 'auto'
      pet.style.top = 'auto'
      pet.style.right = '24px'
      pet.style.bottom = '18px'
    }
    const chip = root.querySelector('.owc-chip')
    if (chip && state.pos) {
      const w = PET_W * scale(), h = PET_H * scale(), c = 58 * scale()
      chip.style.left = clampPos({ x: state.pos.x + w - c - 8, y: state.pos.y + h - c - 10 }).x + 'px'
      chip.style.top = clampPos({ x: state.pos.x + w - c - 8, y: state.pos.y + h - c - 10 }).y + 'px'
      chip.style.right = 'auto'
      chip.style.bottom = 'auto'
    }
  }

  function draw() {
    state.view = displaySettings(state.settings, new Date())
    const v = state.view
    const timeEl = root.querySelector('[data-owc="time"]')
    const capEl = root.querySelector('[data-owc="cap"]')
    const headEl = root.querySelector('.owc-board-head')
    const boardEl = root.querySelector('.owc-board')
    if (boardEl) boardEl.setAttribute('data-accent', v.accent)
    if (timeEl) timeEl.textContent = v.big
    if (capEl) capEl.textContent = v.caption
    if (headEl) headEl.textContent = v.head
    const badge = root.querySelector('[data-owc="chip-badge"]')
    if (badge) badge.textContent = v.phase === 'idle' ? '设置' : v.big
    const petEl = root.querySelector('.owc-pet')
    if (petEl) petEl.setAttribute('title', v.head + ' ' + v.big + ' · ' + v.caption)
    if (o.onChange) { try { o.onChange(state.settings, v) } catch (err) {} }
  }

  function paint() {
    const hidden = state.settings.hidden
    setScale(scale())
    root.innerHTML = hidden ? renderChip(state) : renderPet(state)
    applyPos()
    bind()
    draw()
    if (state.panel) togglePanel(true)
  }

  function save(next) {
    state.settings = writeSettings(storage, next)
    state.pos = state.settings.pos
    paint()
    broadcast(win)
  }

  function togglePanel(open) {
    state.panel = open == null ? !state.panel : !!open
    const old = root.querySelector('[data-owc="panel"]')
    if (old) old.remove()
    if (state.panel) {
      const pet = root.querySelector('.owc-pet')
      const host = pet || root
      host.insertAdjacentHTML('beforeend', renderPanel(state))
      const panel = host.querySelector('[data-owc="panel"]')
      if (panel) {
        if (!pet) { panel.setAttribute('data-anchor', 'root'); panel.style.pointerEvents = 'auto' }
        bind()
      }
      const input = root.querySelector('[data-owc="start"]')
      if (input) setTimeout(function () { try { input.focus() } catch (err) {} }, 30)
    }
  }

  // 事件委托：root 常驻，内部 DOM 每次重建都不影响交互（避免「插入后忘了绑定」这类死按钮）
  let bound = false
  function bind() {
    if (bound) return
    bound = true
    // 用捕获阶段挂在 window 上：宿主页面里任何 stopPropagation 的冒泡拦截都挡不住我们
    const sink = win || root
    sink.addEventListener('click', onRootClick, true)
    sink.addEventListener('input', onRootInput, true)
    sink.addEventListener('change', onRootChange, true)
    sink.addEventListener('pointerdown', onRootPointerDown, true)
    sink.addEventListener('pointermove', onRootPointerMove, true)
    sink.addEventListener('pointerup', onRootPointerUp, true)
    sink.addEventListener('pointercancel', onRootPointerCancel, true)
    root.addEventListener('pointerleave', onRootPointerLeave)
  }

  function closest(el, sel) {
    return el && el.closest ? el.closest(sel) : null
  }

  function onRootClick(e) {
    const el = closest(e.target, '[data-owc]')
    if (!el || !root.contains(el)) return
    const kind = el.getAttribute('data-owc')
    if (kind === 'settings') { e.stopPropagation(); togglePanel() }
    else if (kind === 'hide') { e.stopPropagation(); save(Object.assign({}, state.settings, { hidden: true })) }
    else if (kind === 'chip') { save(Object.assign({}, state.settings, { hidden: false })) }
    else if (kind === 'hours') { save(Object.assign({}, state.settings, { hours: Number(el.getAttribute('data-hours')) })) }
    else if (kind === 'now') {
      const d = new Date()
      save(Object.assign({}, state.settings, { start: formatClock(d.getHours() * 60 + d.getMinutes()) }))
    }
    else if (kind === 'clear') { save(Object.assign({}, state.settings, { start: '', hidden: false })) }
    else if (kind === 'close') { togglePanel(false) }
  }

  function previewSize(input) {
    const v = normalizeSize(Number(input.value) / 100)
    setScale(v)
    const label = root.querySelector('[data-owc="size-val"]')
    if (label) label.textContent = Math.round(v * 100) + '% · ' + Math.round(250 * v) + 'px'
    input.style.setProperty('--owc-fill', Math.round((v - SIZE_MIN) / (SIZE_MAX - SIZE_MIN) * 100) + '%')
    const pet = root.querySelector('.owc-pet')
    if (pet) { pet.style.width = 250 * v + 'px'; pet.style.height = 340 * v + 'px' }
  }

  function onRootInput(e) {
    if (!e.target || !root.contains(e.target)) return
    if (e.target.getAttribute && e.target.getAttribute('data-owc') === 'size') previewSize(e.target)
  }

  function onRootChange(e) {
    const el = e.target
    if (!el || !el.getAttribute || !root.contains(el)) return
    const kind = el.getAttribute('data-owc')
    if (kind === 'size') {
      save(Object.assign({}, state.settings, { size: normalizeSize(Number(el.value) / 100), sized: true }))
    } else if (kind === 'start') {
      const v = parseClock(el.value)
      if (v == null) return
      save(Object.assign({}, state.settings, { start: formatClock(v) }))
    }
  }

  function onRootPointerDown(e) {
    const stage = closest(e.target, '.owc-stage')
    if (!stage || e.button !== 0) return
    const pet = root.querySelector('.owc-pet')
    state.drag = {
      dx: e.clientX - (state.pos ? state.pos.x : vw() - PET_W * scale() - 24),
      dy: e.clientY - (state.pos ? state.pos.y : vh() - PET_H * scale() - 18),
    }
    if (pet) pet.setAttribute('data-dragging', 'true')
    try { stage.setPointerCapture(e.pointerId) } catch (err) {}
    e.preventDefault()
  }

  function onRootPointerMove(e) {
    if (state.drag) {
      state.pos = clampPos({ x: e.clientX - state.drag.dx, y: e.clientY - state.drag.dy })
      applyPos()
      return
    }
    const stage = closest(e.target, '.owc-stage')
    if (!stage) return
    const rect = stage.getBoundingClientRect()
    const nx = (e.clientX - rect.left) / rect.width - 0.5
    const ny = (e.clientY - rect.top) / rect.height - 0.5
    const rig = root.querySelector('.owc-rig')
    if (rig) {
      rig.style.setProperty('--owc-ry', (nx * 12).toFixed(2) + 'deg')
      rig.style.setProperty('--owc-rx', (-ny * 9).toFixed(2) + 'deg')
    }
  }

  function endDrag() {
    if (!state.drag) return
    state.drag = null
    const pet = root.querySelector('.owc-pet')
    if (pet) pet.setAttribute('data-dragging', 'false')
  }

  function onRootPointerUp() {
    if (!state.drag) return
    const pos = state.pos
    endDrag()
    save(Object.assign({}, state.settings, { pos }))
  }

  function onRootPointerCancel() { endDrag() }

  function onRootPointerLeave(e) {
    if (!e.target || !closest(e.target, '.owc-stage')) return
    const rig = root.querySelector('.owc-rig')
    if (rig) { rig.style.setProperty('--owc-ry', '0deg'); rig.style.setProperty('--owc-rx', '0deg') }
  }
  // 每秒刷新；存储变化时同步（多窗口/多标签）
  function tick() {
    draw()
    if (state.settings.start && state.view.phase === 'done' && state.view.phase !== state.lastPhase) paint()
    state.lastPhase = state.view.phase
  }
  state.timer = (win ? win.setInterval : setInterval)(tick, 1000)

  function onStorage(e) {
    if (!e || e.key !== STORAGE_KEY) return
    state.settings = readSettings(storage)
    state.pos = state.settings.pos
    paint()
  }
  if (win) win.addEventListener('storage', onStorage)

  function onKey(e) {
    if (e && e.key === 'Escape' && state.panel) { togglePanel(false) }
  }
  if (doc) doc.addEventListener('keydown', onKey)

  paint()

  const controller = {
    element: root,
    update: function (next) {
      if (next) {
        state.settings = writeSettings(storage, Object.assign({}, state.settings, next))
        state.pos = state.settings.pos
      }
      paint()
      broadcast(win)
    },
    refresh: draw,
    togglePanel: togglePanel,
    destroy: function () {
      if (win) win.clearInterval(state.timer)
      if (win) win.removeEventListener('storage', onStorage)
      if (doc) doc.removeEventListener('keydown', onKey)
      root.remove()
      if (CURRENT === controller) CURRENT = null
    },
  }
  CURRENT = controller
  broadcast(win)
  return controller
}

/* 当前挂载实例：供胶囊按钮与其他窗口驱动 */
let CURRENT = null

function broadcast(win) {
  if (!win) return
  try { win.dispatchEvent(new win.Event('owc-change')) } catch (err) {}
}

function updateAll(patch) {
  if (!CURRENT) return null
  return CURRENT.update(patch)
}

function unmount() {
  if (CURRENT) { try { CURRENT.destroy() } catch (err) {} CURRENT = null }
}

const API = {
  NS, STORAGE_KEY, CSS, PET_URI, FACE_URI,
  DEFAULTS, HOURS_CHOICES,
  get mounted() { return !!CURRENT },
  updateAll, unmount,
  parseClock, formatClock, normalizeSettings, startOn, activeWindow,
  formatRemaining, formatDuration, formatClockAt, displaySettings,
  readSettings, writeSettings,
  normalizeSize,
  renderPet, renderChip, renderPanel, mount, injectStyle,
  __TEST__: { startOn, activeWindow, displaySettings, normalizeSettings, formatRemaining },
}

if (typeof globalThis !== 'undefined') globalThis.__OWC__ = API
