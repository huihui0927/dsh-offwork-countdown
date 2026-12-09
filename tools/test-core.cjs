// 核心层冒烟测试：不依赖 DOM，只验时间计算与文案
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')

const code = fs.readFileSync(path.join(__dirname, '..', 'dist', 'core.preview.js'), 'utf8')
const sandbox = { console, setTimeout, clearTimeout, setInterval, clearInterval, Date, Math, JSON }
sandbox.globalThis = sandbox
vm.createContext(sandbox)
vm.runInContext(code, sandbox, { filename: 'core.preview.js' })
const OWC = sandbox.__OWC__
if (!OWC) throw new Error('core 没有暴露 __OWC__')

const results = []
function check(name, fn) {
  try { fn(); results.push(['ok', name]) } catch (err) { results.push(['FAIL', name + ' → ' + err.message]) }
}
function eq(actual, expected, label) {
  if (actual !== expected) throw new Error((label || '') + ' 期望 ' + JSON.stringify(expected) + '，实际 ' + JSON.stringify(actual))
}
function at(y, mo, d, h, mi) { return new Date(y, mo - 1, d, h, mi, 0, 0) }

check('8.5h 工作态：09:30 → 18:00', () => {
  const s = OWC.normalizeSettings({ start: '09:30', hours: 8.5 })
  const v = OWC.displaySettings(s, at(2026, 12, 9, 13, 0))
  eq(v.phase, 'working')
  eq(v.big, '05:00:00')
  eq(v.head, '距离下班')
  eq(v.caption, '18:00 下班 · 干满 8.5 小时')
})

check('8h 工作态：10:00 → 18:00', () => {
  const s = OWC.normalizeSettings({ start: '10:00', hours: 8 })
  const v = OWC.displaySettings(s, at(2026, 12, 9, 12, 30))
  eq(v.big, '05:30:00')
  eq(v.caption, '18:00 下班 · 干满 8 小时')
})

check('跨夜班：22:00 + 8.5h，次日 02:00 仍在计时', () => {
  const s = OWC.normalizeSettings({ start: '22:00', hours: 8.5 })
  const v = OWC.displaySettings(s, at(2026, 12, 9, 2, 0))
  eq(v.phase, 'working')
  eq(v.big, '04:30:00')
  eq(v.caption, '06:30 下班 · 干满 8.5 小时')
})

check('下班后累计加班', () => {
  const s = OWC.normalizeSettings({ start: '09:30', hours: 8 })
  const v = OWC.displaySettings(s, at(2026, 12, 9, 18, 30))
  eq(v.phase, 'done')
  eq(v.big, '01:00:00')
  eq(v.accent, 'done')
})

check('未到上班：显示距上班', () => {
  const s = OWC.normalizeSettings({ start: '09:30', hours: 8 })
  const v = OWC.displaySettings(s, at(2026, 12, 10, 8, 0))
  eq(v.phase, 'before')
  eq(v.big, '01:30:00')
  eq(v.caption, '09:30 上班')
})

check('未设置时为 idle', () => {
  const v = OWC.displaySettings(OWC.normalizeSettings({ start: '' }), at(2026, 12, 9, 13, 0))
  eq(v.phase, 'idle')
  eq(v.big, '--:--:--')
})

check('非法输入回落到未设置', () => {
  const s = OWC.normalizeSettings({ start: '25:99', hours: 7.5 })
  eq(s.start, '')
  eq(s.hours, 8)
})

check('formatRemaining 向上取整到秒', () => {
  eq(OWC.formatRemaining(3661500), '01:01:02')
  eq(OWC.formatRemaining(-500), '00:00:00')
})

check('formatClockAt 用本地时区', () => {
  eq(OWC.formatClockAt(at(2026, 12, 9, 18, 5).getTime()), '18:05')
})

check('显示大小：归一化与夹紧', () => {
  eq(OWC.normalizeSize(1.23), 1.24)
  eq(OWC.normalizeSize(0.2), 0.2)
  eq(OWC.normalizeSize(50 / 250), 0.2)
  eq(OWC.normalizeSize(9), 1.5)
  eq(OWC.normalizeSize(0.33), 0.34)
  eq(OWC.normalizeSize(0.1), 0.1)
  eq(OWC.normalizeSize(0.05), 0.08)
  eq(OWC.normalizeSize('abc'), 0.6)
  eq(OWC.normalizeSettings({ start: '09:30', size: 1.4 }).size, 1.4)
  eq(OWC.normalizeSettings({ start: '09:30' }).size, 0.6)
  eq(OWC.normalizeSettings({ start: '09:30', size: 1 }).size, 0.6)
  eq(OWC.normalizeSettings({ start: '09:30', size: 1, sized: true }).size, 1)
})
const failed = results.filter((r) => r[0] !== 'ok')
for (const r of results) console.log(r[0] === 'ok' ? 'ok   ' + r[1] : 'FAIL ' + r[1])
console.log('\n' + (results.length - failed.length) + '/' + results.length + ' passed')
process.exit(failed.length ? 1 : 0)
