<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-dark.png">
  <img src="docs/logo-light.png" alt="AirStats" width="96">
</picture>

<h2>AirStats · Widescreen Cockpit Edition</h2>

极轻量的 macOS 菜单栏系统监控（基于 [byrencheema/airstats](https://github.com/byrencheema/airstats) 深度重设计）

[下载 Apple Silicon DMG](https://github.com/Mereithhh/airstats/releases/latest/download/AirStats-arm64.dmg) · [Release 页面](https://github.com/Mereithhh/airstats/releases/latest) · [更多 Mac 应用](https://wanglu.cv/apps/)

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/cockpit-dark.png">
  <img src="docs/screenshots/cockpit-light.png" alt="AirStats 660pt Widescreen Bento Cockpit" width="660">
</picture>

</div>

---

## 为什么做这个分支？

原版 [AirStats](https://github.com/byrencheema/airstats) 的底层采集架构非常克制——直接走 Mach / IOKit / sysctl / AppleSMC，常驻菜单栏几乎不吃 CPU。但用在大屏 Mac（如 Mac Studio）上时，竖排面板容易撑爆屏幕、默认缺中文、每核利用率要层层展开，且看不到进程级 GPU 占用和台式机整机功耗。

这个版本在保留原版极低资源占用的前提下，从第一性原理彻底重做了整个交互与视觉：

- **极简对齐菜单栏**：默认只留最核心的 `CPU · 内存 · GPU` 三项（15pt 垂直色条 + 居中对齐，CoreGraphics 直绘，常驻仅约 `0.0%–0.3%` CPU、约 `37 MB` 内存）。
- **单通道毛玻璃 Bento 桌面仪表盘（`⌘D` / 全局快捷键 / 顶栏「桌面视图」）**：原生可缩放 `NSWindow`（窗口级单层硬件 `NSVisualEffectView` + 统一雾面卡片 + 局部光标涟漪，零嵌套模糊、零卡片上浮）；一屏展开 SoC 硬件拓扑总线、四环实时负荷、CPU 每核热力矩阵、统一内存五段交互条、GPU Metal 显存分配/活跃双轨、磁盘双向读写镜像波、整机功耗电费与可搜索三列进程中心；支持窗口置顶与全局「跟随系统 / 深色 / 浅色」一键切换（同步菜单栏面板与设置），关闭即销毁视图树、后台 0 开销。
- **异步单 Canvas GPU 渲染 & 按域隔离更新**：核心热力矩阵、历史趋势图、磁盘双向镜像波与 Hero 迷你曲线全部改写为 `Canvas(rendersAsynchronously: true)` 离屏 GPU 光栅化；`MetricsEngine` 按 9 个指标域拆分 `@Observable` 状态，单秒采样零冗余整树重绘。
- **660pt 宽屏 Bento 下拉驾驶舱**：顶行 4 列对称卡片（CPU · 内存 · GPU · 磁盘可用）+ 中行三列常驻热门排行（**最耗 CPU · 最耗内存 · 最耗 GPU**）+ 底部无边框毛玻璃可自定义指标胶囊，一屏全收、零滚动。
- **按需双栏抽屉（手风琴互斥）**：点顶行任意卡片展开双栏详情（左指标/每核矩阵，右 5m / 24h 交互趋势图），默认单开不撑爆屏幕（按住 `⇧ Shift` 可同时固定多个）。
- **Apple Silicon 统一内存 GPU 透视 & 本地模型感知**：内存卡片直接标出 `含 GPU X.X GB` Metal 分配，同时读取 `Alloc system memory`（显存分配）与 `In use system memory`（活跃显存）；复用已采样进程表零开销识别运行中的本地推理服务（`oMLX` / `Ollama` / `llama.cpp` / `MLX` / `LM Studio` / `vLLM`），有模型常驻时自动提示，空载零干扰。
- **免 root 进程级 GPU 排名**：通过 IOKit `AGXDeviceUserClient` 增量采样 Metal GPU 耗时，无需 `sudo` 即可定位最吃 GPU 的进程（含 `WindowServer` 与常驻显存权重进程）。
- **渐进式进程体检 + 按应用聚合**：
  - 鼠标悬停任意进程，CPU / 内存 / GPU 三列同步联动高亮同一 PID（同款 App 的 Helper 弱高亮）。
  - 一键切换 `按进程 | 按应用`（快捷键 `G`）把 Chrome / Electron 多进程合并统计，支持 `Top 5 / Top 10`（快捷键 `E`）。
  - 点击任意进程原地展开体检卡：6 维实时指标 + 按需读取 `KERN_PROCARGS2` 完整启动命令 + 唤起 / 访达定位 / 复制命令 / 安全退出（二次确认，按住 `⌥` 强制 `SIGKILL`，Apple 系统进程锁定保护）。
- **台式机整机功耗 & 可配置电费估算**：通过 AppleSMC 电源轨（`PSTR` / `PD0R` / `PDTR`）在 Mac Studio / Mac mini 等无电池台式机上也能读取真实整机瓦数，按地区电价（默认新加坡 SP Group `S$0.3116/kWh`，支持一键切换中国大陆/香港/美国/日本或自定义货币与单价）估算日/月电费。
- **可自定义底栏胶囊 & 全局快捷键**：温度、网速、功耗电费、风扇转速、VPN/IP、磁盘读写、系统负载、外设电量、电池电量全部可点击展开详情；在「设置 → 快捷键」支持自定义全局快捷键随时呼出/收起状态面板或桌面仪表盘（Carbon 全局热键，无需辅助功能权限）。
- **全中文界面 + 零延迟冷启动**：启动预热全采集器与面板视图树，点击即出无空白闪动；严格光标规范（仅按钮手型、仅图表十字）；支持面板内快捷键 `1–4` 速切抽屉、`⌘D` 打开桌面视图、`Esc` 逐层收起。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/dashboard-dark.png">
    <img src="docs/screenshots/dashboard-light.png" alt="AirStats 独立毛玻璃 Bento 桌面仪表盘" width="760">
  </picture>
</p>

## 安装使用

### 系统要求

- macOS 14 (Sonoma) 及以上
- Apple Silicon (`arm64`) 预编译包直接下载；Intel Mac 可从源码构建

### 方式一：下载预编译 DMG

1. 前往 [Releases](https://github.com/Mereithhh/airstats/releases/latest) 下载 `AirStats-arm64.dmg`。
2. 打开 DMG，将 `AirStats.app` 拖入「应用程序」文件夹。
3. **关于临时签名**：当前发布包使用本地 ad-hoc 签名（未经 Apple 公证）。如果首次打开被 macOS 拦截，请在终端执行一次以下命令后打开，或直接从源码在本机构建：

```sh
xattr -dr com.apple.quarantine /Applications/AirStats.app
open /Applications/AirStats.app
```

### 方式二：从源码一键构建安装（仅需 Command Line Tools）

```sh
git clone https://github.com/Mereithhh/airstats.git
cd airstats
Scripts/build-local.sh release
cp -R .build/arm64-apple-macosx/release/AirStats.app /Applications/
open /Applications/AirStats.app
```

打包 DMG：

```sh
Scripts/package-dmg.sh
```

## 命令行调试工具

```sh
# 实测本机硬件采集（CPU/内存/GPU/SMC 整机功耗/免 root 进程 GPU%）
.build/arm64-apple-macosx/release/AirStats --probe

# 使用合成数据离屏渲染暗/亮色 2x 截图（面板 + 桌面仪表盘）
.build/arm64-apple-macosx/release/AirStats --render panel dashboard --dark --light --scale 2 --out /tmp/airstats-preview
```

## 致谢与许可

本项目基于 [byrencheema/airstats](https://github.com/byrencheema/airstats) 魔改，沿用 **MIT License**（见 [LICENSE](LICENSE)）。感谢原作者构建了极其克制、优雅的零依赖底层采集架构。
