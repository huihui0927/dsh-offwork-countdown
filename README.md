# 下班倒计时 · Off-work Countdown

一个「输入上班时间，自动倒计时到下班」的小工具，两种形态：

| 形态 | 说明 |
|---|---|
| **DSH 插件** | 装进 DeepSeek Harness，在输入框下方显示胶囊；另有一个桌面悬浮的小女仆，举牌显示剩余时间，可拖动 / 缩放 / 隐藏 |
| **桌面独立版** | `desktop/` 里的原生 exe 挂件（.NET/WPF，单文件 33KB），不依赖 DSH，双击即用，透明无边框、始终置顶；收起后缩成 60px 圆头像，`Ctrl+Alt+H` 随时开关 |

支持 8 小时 / 8.5 小时工作制、跨夜班次（22:00 + 8.5h → 次日 06:30 下班）、下班后显示加班时长。

![网页版](docs/web-working.png)

![桌面版](docs/desktop-widget.png)

## 功能

**倒计时逻辑**
- 输入上班时间（24 小时制）+ 选择 8 / 8.5 小时
- 自动算出下班时间，每秒刷新
- 跨夜班次正确：先看「昨天上班」的窗口是否还开着，再看今天
- 三种状态：距离上班 / 距离下班 / 已下班（绿色，显示加班时长）

**网页版插件**
- 输入框下方胶囊，实时显示 `距离下班 04:53:28`
- 桌面悬浮形象：小女仆举牌，指针移动时带轻微 3D 视差
- 可拖动位置、可缩到 20px、可收成圆头像、可完全隐藏
- 尺寸 8%–150% 无级调节，小于 45% 自动简化牌子，小于 20% 只留小人

**桌面独立版**
- 透明无边框、始终置顶、不占任务栏
- 左键拖动、拖右下角小三角缩放（或滚轮）、右键菜单、托盘图标
- 位置/时间/尺寸存本地 `settings.json`，开机自启一键安装

## 安装

### 方式一：作为 DSH 插件

```bash
# 本仓库根目录即插件包（package.json 里有 dsh 字段）
dsh plugin add link:<本仓库路径> --profile desktop
```

或把目录放到 `D:\Dsh\plugins\` 下，用 DSH 的插件管理器安装。装完在 **设置 → 插件** 里能看到「下班倒计时」，刷新页面后输入框下方出现胶囊。

### 方式二：桌面独立版

把 `desktop/` 整个文件夹拷到任意位置，双击 `启动小女仆.vbs` 即可；想要开机自启就跑一次 `安装开机自启.cmd`。

## 目录结构

```
.
├── client.js            插件客户端（构建产物，含内联图片）
├── index.js             插件 Host 侧（空实现）
├── cordis.patch.yml     bundle 声明
├── icon.svg             插件图标
├── locale/              中英文案
├── src/                 源码：core.js（UI+逻辑）、glue.js（插件层）
├── tools/               构建与素材流水线
│   ├── build.cjs        把 src 打包成 client.js（内联 WebP）
│   ├── test-core.cjs    逻辑单元测试（node 直接跑）
│   ├── cutout.cjs       从原画抠图（去白底 + 羽化）
│   └── make-assets.cjs  生成 pet.webp / face.webp
└── desktop/             桌面独立版（C# + WPF，编译好的 exe + 源码 + 编译脚本）
```

## 开发

```bash
# 改完 src/ 后重新构建
node tools/build.cjs

# 跑逻辑测试
node tools/test-core.cjs

# 素材：先抠图，再生成 webp
node tools/cutout.cjs <原画.png> 34 2 190 256 tools/pet-front3.png 640
node tools/make-assets.cjs
```

`tools/cutout.cjs` 依赖 [sharp](https://sharp.pixelplumbing.com/)；只改 `src/` 里的逻辑与样式则不需要它。

## 实现要点

- 时间窗口：`startOn(day, clock)` + `activeWindow(now)` 先试昨天的窗口再试今天的，跨夜自然正确
- 悬浮层是页面级 `position:fixed`，z-index 2147482000，`pointer-events` 只在形象上开启，不挡页面点击
- 缩放用一个 CSS 变量 `--owc-scale` 驱动所有尺寸，避免各元素单独换算
- 桌面版是 C# 写的原生 WPF 程序：`AllowsTransparency` + `Topmost` + `ShowInTaskbar=false`，再用 `SetWindowPos(HWND_TOPMOST)` 兜住 Electron 宿主抢 z 序的问题；用系统自带 `csc.exe` 编译，单文件 33KB

## 已知限制

- 网页版悬浮层是**页面级**的：最小化 DSH 会一起消失；桌面版不是「壁纸层」窗口，`Win+D` 时会一起被收起
- 形象是 PNG + 阴影 + 视差的伪 3D，不是可旋转的 3D 模型
- 桌面版依赖 .NET Framework 4.8（Win10 1903+/Win11 自带），不需要 PowerShell/Node

## License

MIT
