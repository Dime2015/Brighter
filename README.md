<p align="center">
  <img src="Assets/AppIcon-1024.png" width="136" height="136" alt="Brighter App Icon" />
</p>

<h1 align="center">Brighter</h1>

<p align="center">
  <strong>专为 Apple Silicon MacBook Pro（Liquid Retina XDR）打造的极简原生菜单栏屏幕亮度控制工具</strong><br />
  <sub>A minimalist, native macOS menu bar brightness controller crafted for Apple Silicon Liquid Retina XDR displays.</sub>
</p>

<p align="center">
  <a href="#中文介绍">中文</a> · <a href="#english">English</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B-A76549?style=flat-square" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Apple%20Silicon-Liquid%20Retina%20XDR-90533B?style=flat-square" alt="Apple Silicon XDR" />
  <img src="https://img.shields.io/badge/Swift-Native%20AppKit%20%2B%20SwiftUI%20%2B%20Metal-C17C5D?style=flat-square" alt="Swift Native" />
  <img src="https://img.shields.io/badge/License-MIT-78716C?style=flat-square" alt="MIT License" />
</p>

---

<a id="中文介绍"></a>

## 中文介绍

### 为什么做 Brighter？

在搭载 **Liquid Retina XDR** 显示屏的 Apple Silicon MacBook Pro 上，原生系统或现有商业亮度工具往往存在几个体验割裂：

- **最暗档无法真正关黑屏**：部分亮度工具在最低档仍残留微弱背光或靠软件黑色遮罩敷衍；
- **步长过细或体感不均匀**：要么按几十下才能走完整个亮度区间，要么暗部一下过亮、高亮又骤跳；切换时偶有生硬闪烁；
- **600 nits 原生 SDR 与 XDR 边界不清晰**：日常办公最常停在原生 100% SDR（600 nits），既要保证零 Gamma 干预、零额外耗电，又希望需要强光时能顺滑解锁 XDR 满血亮度（1000 nits 全屏持续 / 1600 nits 峰值）。

**Brighter** 专注于做好一件事——把 MacBook Pro 内置 XDR 屏幕的每一档亮度手感、过渡曲线、快捷键与视觉美学都打磨到极致：纯原生 Swift、零第三方依赖、极低内存开销。

---

### 核心特性

- **真正物理灭屏（0 nits）**：第 0 档通过底层 `DisplayServices` 直接关闭 mini-LED 物理背光，屏幕彻底全黑，绝非软件黑膜遮罩。
- **解锁 XDR 满亮度天花板**：参考开源项目 [BrightIntosh](https://github.com/niklasr22/BrightIntosh) 的原理，使用 `1×1 px` 低功耗 Metal EDR 触发层（`CAMetalLayer.wantsExtendedDynamicRangeContent = true`）配合安全基准 Gamma 缩放，将屏幕推至面板硬件上限（~1000 nits 全屏持续 / 1600 nits 局部高光峰值）。
- **精准锚定 600 nits 原生 SDR 满亮**：`0 ~ 600 nits` 区间**完全不开启 Metal 触发层、不触碰 Gamma 表**（100% 原生色准、零额外耗电）；超过 600 nits 后再平滑进入 XDR 扩展区。
- **人眼感知分段非线性曲线**：默认 **均衡 14 步**（10 步 SDR `0 → 600` + 4 步 XDR `600 → 满血`），暗光微调低至 `~4 nits`，日常区感知均匀，内置 **精简 10 步 / 均衡 14 步 / 细腻 18 步** 预设，并支持逐档自定义。
- **60fps 感知空间柔性过渡 + 长按渐进加速**：
  - 在人眼感知坐标 `p = (nits/600)^(1/2.2)` 下以 60Hz Cubic Ease-Out 缓动（默认 `240ms`），彻底消除暗部爆闪与 Gamma 跳变；
  - **长按 `F1 / F2` 渐进加速滑行**：起步柔和克制，按住越久沿 S 曲线丝滑提速直达全黑或满血 XDR；从 SDR 向上滑过 **600 nits** 时自带 `135ms` 轻柔磁吸停顿，松手即稳稳锁在 600 nits。
- **直达快捷键 + 鼠标快捷键兼容**：
  - `⇧ Shift + F1`：立即平滑降至 **0 nits 全黑灭屏**；
  - `⇧ Shift + F2`：当前 `< 600 nits` 时精准直达 **600 nits SDR 满亮**；`≥ 600 nits` 时直达**自定义 XDR 目标亮度（默认 1200 nits）**，再按一次直冲满血 XDR（修饰键可切换为 `⌃ Control` 或 `⌥ Option`）；
  - **原生同时支持 `⌘ Command + F1 / F2`**（兼容标准功能键码与媒体键事件），已绑定 `⌘F1 / ⌘F2` 的鼠标按键与滚轮无需重新配置即可直接调亮度。
- **窑变粘土橙（Matte Terracotta Clay）视觉语言**：
  - 全出血写实 1/3 太阳弧 App Icon + 同源 1/3 日出弧菜单栏图标（OFF / SDR / XDR 三态）；
  - 顶部烟熏液态玻璃（Liquid Glass）全胶囊悬浮 HUD（可切换顶部/底部）；
  - 精致刻度尺亮度游标 Popover + 独立双栏原生设置窗口。
- **全局 CLI 接口（面向脚本与 AI Agent）**：内置 `brighter` 命令行工具，通过本地 Unix Domain Socket 毫秒级读写亮度与全部设置，支持 `--json` 结构化输出。
- **多屏原生 & DDC/CI 硬件控制**：
  - 自动识别 **内置 Liquid Retina XDR**、**Apple Studio Display / Pro Display XDR**（原生 `DisplayServices` 60fps 硬件控制）与 **戴尔/LG/明基等普通外接显示器**（Apple Silicon `IOAVService` 原生 DDC/CI I2C 协议，不支持时平滑降级为 Gamma 调暗）；
  - 三种屏幕路由模式随时切换：**跟随鼠标**（默认，鼠标在哪块屏就只调哪块屏，HUD 同步浮现于该屏顶部）、**多屏百分比联动**、**锁定指定单屏**；外接屏降至 0 档自动叠加纯黑点击穿透遮罩实现真正息屏。
- **离桌防休眠 & 息屏三态循环（Vibe Coding 专用）**：
  - 默认快捷键 **`⌥⇧ F1`**（可在设置中自由录制任意组合键）：
    - 第 1 下：**微光防休眠**（默认保持 1 小时不休眠不锁屏，所有屏幕降至最低微光）；
    - 第 2 下：**息屏防休眠**（保持电脑全速在线不休眠，所有屏幕彻底全黑息屏）；
    - 第 3 下：**恢复正常**（释放防休眠并平滑恢复原亮度）；
  - 防休眠期间随时按 `F1 / F2` 调亮度会自动解除防休眠模式。
- **安全兜底与过夜常驻**：禁用 macOS 自动终止与 App Nap（不影响正常休眠续航），休眠/DarkWake/解锁后自动自愈重建 `CGEventTap`，退出与异常信号时可靠还原系统 Gamma 与 `IOPMAssertion`；内置 128KB 轮转诊断日志（`brighter logs`）。

---

### 图标与状态预览

<p align="center">
  <img src="docs/images/menubar-icons.png" width="280" alt="Brighter Menu Bar 1/3 Solar Limb Icons (OFF / SDR / XDR)" /><br />
  <sub>菜单栏 1/3 日出弧三态图标：OFF（灭屏） · SDR（自适应单色） · XDR（窑变粘土橙微缩版）</sub>
</p>

---

### 安装与构建

#### 环境要求
- Apple Silicon MacBook Pro（支持 Liquid Retina XDR 内置屏）
- macOS 14.0+ 与 Xcode / Swift 6 工具链

#### 一键构建并安装到 `/Applications/Brighter.app`

```bash
git clone https://github.com/Dime2015/Brighter.git
cd Brighter
./Scripts/build-app.sh
```

脚本会自动完成：
1. 编译 arm64 Release 原生二进制；
2. 原地打包安装至 `/Applications/Brighter.app`（若本机有 Apple Development 签名证书会自动签名，后续原地升级不丢失辅助功能权限；否则自动使用 ad-hoc 本地签名）；
3. 自动将全局 CLI 软链接至 `/opt/homebrew/bin/brighter`（或 `/usr/local/bin/brighter`）；
4. 启动 Brighter。

> **权限说明**：首次启动后请在 **系统设置 → 隐私与安全性 → 辅助功能** 中勾选 **Brighter**，以便接管键盘 `F1 / F2` 与 `⌘F1 / ⌘F2` 亮度键（授权后约 1.5 秒自动生效，无需重启）。若同时运行 Lunar、BetterDisplay、BrightIntosh 等亮度工具，建议先退出以免争抢亮度键与 Gamma 表。

---

### 快捷键一览

| 快捷键 | 功能 |
| :--- | :--- |
| `F1` / `F2`（单按） | 沿非线性曲线柔和单步降 / 升亮度 |
| `F1` / `F2`（长按） | 60fps 感知空间渐进加速滑行（向上经过 600 nits 带轻柔磁吸停顿） |
| `⇧ + F1` | 平滑直达 **0 nits 物理全黑灭屏** |
| `⇧ + F2`（当前 `< 600`） | 精准直达 **600 nits 原生 SDR 满亮**（不开启 EDR） |
| `⇧ + F2`（当前 `≥ 600`） | 直达 **自定义 XDR 目标亮度**（默认 1200 nits；已在目标档再按直冲满血 XDR） |
| `⌘ + F1` / `⌘ + F2` | 兼容鼠标绑定的亮度减 / 加（`⌘⇧F1 / ⌘⇧F2` 同样支持直达） |
| `⌥⇧ + F1`（可自定义） | **三态循环**：微光防休眠（1h）→ 息屏防休眠（1h）→ 恢复正常（按 `F1/F2` 自动解除） |
| `⌥ + F1` / `⌥ + F2` | 透传系统原生「显示器设置」（当直达修饰键为 `⇧ Shift` 时） |

---

### CLI 命令行接口（脚本 & AI 友好）

安装后可直接在终端或任意自动化脚本 / AI Agent 中使用 `brighter` 命令，实时操控正在运行的 Brighter：

```bash
# 查看实时亮度、档位、EDR 状态与全部配置
brighter status
brighter status --json

# 实时调节亮度 / 档位 / 单步（支持 --display cursor|builtin|external|all|<id>）
brighter set 300 --hud            # 设到 300 nits 并弹出顶部 HUD
brighter set 400 --display external
brighter set off                  # 物理全黑灭屏 (0 nits)
brighter set sdr-max              # 精准 600 nits 原生 SDR 100%
brighter set xdr-target           # 跳到自定义 XDR 目标亮度
brighter set xdr-max              # 满血 XDR 天花板
brighter set --level 10           # 跳到指定档位
brighter step up --hud            # 单步提亮
brighter step down --hud          # 单步调暗

# Vibe Coding 防休眠 & 息屏三态控制
brighter awake cycle --hud        # 正常 -> 微光防休眠 -> 息屏防休眠 -> 恢复
brighter awake dim --minutes 60
brighter awake blackout --minutes 60
brighter awake off

# 读取与实时修改全部 App 设置
brighter config get --json
brighter config set \
  --routing cursor \              # cursor (跟随鼠标) | sync (多屏联动) | lock (锁定单屏)
  --awake-minutes 60 \            # 防休眠时长 (0 = 常开)
  --preset balanced \             # compact (10步) | balanced (14步) | fine (18步)
  --transition-ms 240 \           # 柔性过渡时长 (60..480 ms)
  --jump-modifier shift \         # shift | control | option
  --jump-xdr-nits 1200 \          # XDR 快捷直达目标 (700..1600)
  --hud-position top \            # top | bottom
  --hud-enabled true \
  --hold-acceleration true \      # 长按渐进加速开关
  --cmd-f-keys true \             # ⌘F1 / ⌘F2 鼠标快捷键开关
  --launch-at-login true

# 查看轻量诊断日志
brighter logs

# 读取或微调非线性亮度曲线
brighter curve get --json
brighter curve set 3 25           # 微调第 3 档为 25 nits
brighter curve set-all 0,4,12,28,55,95,150,225,325,450,600,780,1000,1280,1600
brighter curve reset
```

---

<a id="english"></a>

## English

### Why Brighter?

Built specifically for **Apple Silicon MacBook Pro (Liquid Retina XDR)** displays, **Brighter** solves everyday frustrations with both macOS's native 16-step brightness control and heavyweight third-party monitor managers:

- **True 0-nit physical blackout**: Level `0` turns off the mini-LED backlight at the hardware level via `DisplayServices`, instead of faking darkness with a translucent black overlay.
- **Full XDR peak luminance unlock**: Inspired by [BrightIntosh](https://github.com/niklasr22/BrightIntosh), Brighter spawns a lightweight `1×1 px` Metal EDR trigger (`CAMetalLayer.wantsExtendedDynamicRangeContent = true`) paired with calibrated Gamma scaling to unlock full panel XDR headroom (~1000 nits sustained / 1600 nits peak).
- **Clean 600-nit native SDR anchor**: Everything from `0` to `600 nits` drives native hardware backlight **only** — no Metal layer, no Gamma modifications, 100% native color accuracy, zero extra battery drain.
- **Perceptually tuned nonlinear curve**: Defaults to a **14-step segmented curve** (`10 SDR + 4 XDR`, with `10 / 14 / 18` step presets and full per-stop customization), starting as low as `~4 nits` for pitch-dark rooms.
- **Silky 60fps perceptual fades & accelerated long-press**:
  - Interpolates strictly in human perceptual space `p = (nits/600)^(1/2.2)` with 60Hz cubic ease-out (`240ms` default) and lockstep EDR readiness gating — zero dark-end flashes, zero Gamma strobing.
  - Holding `F1 / F2` smoothly accelerates along an S-curve toward `0` or `MAX XDR`, with a subtle `135ms` magnetic detent at **600 nits** when climbing out of SDR.
- **Instant jump shortcuts + mouse-friendly `⌘F1 / ⌘F2`**:
  - `⇧ + F1`: Smoothly drop to **0 nits physical blackout**.
  - `⇧ + F2`: Jump cleanly to **600 nits native SDR MAX** when `< 600 nits`; jump to your **customizable XDR target** (default `1200 nits`) when `≥ 600 nits` (press again at target for full XDR).
  - Native support for **`⌘ + F1 / F2`** (both standard function keycodes and media keys) so mouse buttons/wheels bound to `⌘F1 / ⌘F2` work out of the box.
- **Matte Terracotta Clay design language**: Full-bleed hyper-realistic 1/3 solar limb App Icon, matching 3-state 1/3 solar limb menu bar icon, smoked Liquid Glass top capsule HUD, precision graduated ruler dial popover, and native sidebar Settings window.
- **Multi-display hardware control & 3 routing modes**: Drives Built-in Liquid Retina XDR, Apple Studio Display / Pro Display XDR (`DisplayServices`), and third-party external monitors like Dell/LG/BenQ via native Apple Silicon `IOAVService` DDC/CI (with automatic Gamma fallback and true 0-nit blackout shields). Switch effortlessly between **Follow Cursor** (default), **Sync All Displays**, and **Lock to Display**.
- **3-state Vibe Coding Stay-Awake & Blackout shortcut (`⌥⇧F1`, customizable)**: Press once for 1-hour ultra-dim keep-awake, press twice for 1-hour full blackout keep-awake (Mac stays online for remote Vibe Coding), press a third time to restore — or press `F1 / F2` anytime to auto-cancel.
- **Built-in `brighter` CLI**: Script & AI-agent friendly CLI (`status`, `set --display`, `awake`, `config`, `curve`, `logs`) over a local Unix Domain Socket with `--json` output.
- **Reliable ColorSync / Gamma safety**: Automatically disengages EDR and restores system Gamma on quit, `SIGINT`/`SIGTERM`, sleep/wake, clamshell, and display reconfiguration.

### Build & Install

```bash
git clone https://github.com/Dime2015/Brighter.git
cd Brighter
./Scripts/build-app.sh
```

Grant **Accessibility** permission to **Brighter** in *System Settings → Privacy & Security → Accessibility* so it can intercept `F1 / F2` and `⌘F1 / ⌘F2` brightness keys.

> **Tip**: Quit other brightness/gamma utilities (such as Lunar, BetterDisplay, or BrightIntosh) before running Brighter to avoid key-tap and Gamma table conflicts.

### Project Structure

```text
Brighter/
├── Package.swift
├── Scripts/
│   └── build-app.sh                 # Release build, in-place TCC-preserving upgrade, codesign & CLI link
├── Assets/
│   ├── AppIcon-1024.png             # Full-bleed 1/3 solar limb App Icon artwork
│   ├── AppIcon.icns                 # Multi-resolution macOS icon bundle
│   ├── Brighter.xcassets/           # Xcode Asset Catalog source
│   └── CompiledAssets/Assets.car    # Compiled native macOS Asset Catalog
└── Sources/Brighter/
    ├── App/BrighterApp.swift        # Entry point, menu bar status item, signal safety handlers
    ├── Core/
    │   ├── DisplayServicesBridge.swift     # Dynamic dlopen bridge to DisplayServices.framework
    │   ├── EDREngine.swift                 # 1x1 Metal EDR trigger + flicker-free Gamma scaling
    │   ├── BrightnessModel.swift           # Dynamic perceptual curves, presets & preferences
    │   ├── BrightnessKeyInterceptor.swift  # CGEventTap for F1/F2, ⌘F1/⌘F2 & jump modifiers
    │   ├── BrighterController.swift        # 60Hz perceptual ease-out & accelerated hold glide
    │   ├── BrighterIPC.swift               # Local Unix Domain Socket live IPC server/client
    │   └── BrighterCLI.swift               # `brighter` CLI subcommands & JSON output
    └── UI/
        ├── BrighterTheme.swift             # Matte terracotta clay theme & 1/3 solar limb icons
        ├── LunarBigSlider.swift            # Precision graduated ruler brightness dial
        ├── MenuBarPopoverView.swift        # Menu bar popover
        ├── BrightnessHUD.swift             # Top Liquid Glass capsule OSD
        └── SettingsWindow.swift            # Native two-pane Settings window
```

---

### 致谢 / Acknowledgments

- [**BrightIntosh**](https://github.com/niklasr22/BrightIntosh) by Niklas Rousset — 开源 `1×1 Metal EDR + Gamma Table` 解锁方案参考 / Open-source `1×1 Metal EDR + Gamma Table` unlock technique inspiration.
- **Lunar** — 精密刻度尺滑块与顶部液态玻璃 OSD 视觉灵感 / Visual design inspiration for the precision ruler dial and Liquid Glass OSD aesthetic.

### License

MIT License — see [LICENSE](LICENSE).
