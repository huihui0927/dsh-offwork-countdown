/* 插件层：把 core 的悬浮形象挂到页面，并在输入框下方保留一枚小胶囊做开关。 */
const COPY = {
  zh: {
    'dock.idle': '设置下班时间',
    'dock.before': '距上班',
    'dock.working': '距下班',
    'dock.done': '已下班',
    'dock.showPet': '显示形象',
    'dock.hidePet': '收起形象',
    'editor.start': '上班',
    'editor.now': '现在',
    'editor.clear': '清除',
    'editor.close': '完成',
  },
  en: {
    'dock.idle': 'Set off-work time',
    'dock.before': 'Starts in',
    'dock.working': 'Off work in',
    'dock.done': 'Off work',
    'dock.showPet': 'Show buddy',
    'dock.hidePet': 'Hide buddy',
    'editor.start': 'Start',
    'editor.now': 'Now',
    'editor.clear': 'Clear',
    'editor.close': 'Done',
  },
}

const DOCK_CSS = `
.dsh-owc-pill{display:inline-flex;align-items:center;gap:6px;height:28px;padding:0 10px;border-radius:14px;
  border:1px solid var(--dsw-alias-border-l2,#e2e6ee);background:var(--dsw-alias-bg-layer-1,#fff);
  color:var(--dsw-alias-label-secondary,#5b6474);font:inherit;font-size:12px;cursor:pointer;
  transition:background .15s ease,color .15s ease;white-space:nowrap;}
.dsh-owc-pill:hover{background:var(--dsw-alias-interactive-bg-hover,#eef1f7);color:var(--dsw-alias-label-primary,#1c2230);}
.dsh-owc-pill[data-on="false"]{opacity:.72;}
.dsh-owc-val{font-variant-numeric:tabular-nums;font-weight:600;color:var(--dsw-alias-label-primary,#1c2230);}
.dsh-owc-val[data-phase="done"]{color:var(--dsw-alias-state-success-primary,#18a058);}
.dsh-owc-dot{width:5px;height:5px;border-radius:50%;background:currentColor;opacity:.5;}
`

function Dock() {
  const React = require('react')
  const h = React.createElement
  const [state, setState] = React.useState(function () {
    const settings = globalThis.__OWC__.readSettings(window.localStorage)
    return { settings: settings, view: globalThis.__OWC__.displaySettings(settings, new Date()) }
  })

  React.useEffect(function () {
    const tick = function () {
      const settings = globalThis.__OWC__.readSettings(window.localStorage)
      setState({ settings: settings, view: globalThis.__OWC__.displaySettings(settings, new Date()) })
    }
    const id = window.setInterval(tick, 1000)
    window.addEventListener('owc-change', tick)
    window.addEventListener('storage', tick)
    return function () {
      window.clearInterval(id)
      window.removeEventListener('owc-change', tick)
      window.removeEventListener('storage', tick)
    }
  }, [])

  const view = state.view
  const hidden = !!state.settings.hidden
  const label = hidden ? (view.phase === 'idle' ? '下班倒计时' : view.head) : view.head
  const value = view.phase === 'idle' ? null : view.big

  return h(
    'button',
    {
      className: 'dsh-owc-pill',
      type: 'button',
      'data-on': String(!hidden),
      title: hidden ? '点击显示桌面形象' : '点击收起桌面形象',
      onClick: function () {
        globalThis.__OWC__.updateAll({ hidden: !hidden })
      },
    },
    h('span', { className: 'dsh-owc-dot' }),
    h('span', null, label),
    value === null ? null : h('span', { className: 'dsh-owc-val', 'data-phase': view.phase }, value),
  )
}

return {
  name: 'dsh-offwork-countdown',
  inject: ['slots', 'locale'],
  apply(ctx) {
    const namespace = 'dsh-offwork-countdown'
    try {
      ctx.effect(() => ctx.locale.register(namespace, COPY), 'dsh-offwork-countdown: copy')
      const t = ctx.locale.bind(namespace)

      ctx.slots.inject('conversation.composer.dock', () =>
        ctx.slots.register(
          {
            name: 'conversation.composer.dock',
            id: 'offwork-countdown',
            order: 20,
            locale: namespace,
            inject: () => ({ t }),
          },
          Dock,
        ),
      )
    } catch (error) {
      console.error('[dsh-offwork-countdown] dock failed to register:', error)
    }

    // 悬浮形象（纯 DOM，不依赖 React）
    try {
      const mountWhenReady = () => {
        if (!document.body) { requestAnimationFrame(mountWhenReady); return }
        if (globalThis.__OWC__ && globalThis.__OWC__.mounted) return
        try {
          globalThis.__OWC__.mount({})
        } catch (err) {
          console.error('[dsh-offwork-countdown] floating buddy failed:', err)
        }
      }
      ctx.effect(() => {
        mountWhenReady()
        return () => { try { globalThis.__OWC__.unmount() } catch (err) {} }
      }, 'dsh-offwork-countdown: floating buddy')
    } catch (error) {
      console.error('[dsh-offwork-countdown] floating buddy setup failed:', error)
    }
  },
}
