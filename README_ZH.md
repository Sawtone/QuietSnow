<div align="center">
  <br />
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/logo-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset=".github/assets/logo-light.svg" />
    <img src=".github/assets/logo-light.svg" alt="QuietSnow" width="96" height="96" />
  </picture>
  <h1>QuietSnow</h1>
  <p>
    <strong>安静、低功耗的 macOS 原生桌面落雪 —— 薄雪会落在窗口顶边、随窗口移动自然滑落，还有四边贴合的像素小宠陪你一起清雪。</strong>
  </p>
  <p>
    深浅外观自适应，零系统权限；兼容 590+ Codex Pets / Petdex 社区桌宠，开箱即用。
  </p>

  <p>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-1e293b?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
    <img src="https://img.shields.io/badge/Apple_Silicon-Metal-2563eb?style=flat-square" alt="Apple Silicon Metal" />
    <img src="https://img.shields.io/badge/CPU-~0.8%25_离屏_(~2%25_实跑)-059669?style=flat-square" alt="低功耗" />
    <img src="https://img.shields.io/badge/内存-~42_MiB_实跑-0d9488?style=flat-square" alt="低内存" />
    <img src="https://img.shields.io/badge/系统权限-零授权-6366f1?style=flat-square" alt="零权限" />
    <img src="https://img.shields.io/badge/Codex_Pets_%2F_Petdex-590%2B-d97706?style=flat-square" alt="兼容 590+ 社区桌宠" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-475569?style=flat-square" alt="MIT License" /></a>
  </p>

  <p>
    <a href="README.md">English</a> · <strong>简体中文</strong>
    &nbsp;&nbsp;|&nbsp;&nbsp;
    <a href="#我们为什么与众不同">产品特色</a> ·
    <a href="#安装与使用">安装使用</a> ·
    <a href="#核心特性">核心特性</a> ·
    <a href="#共创与分享桌宠">共创桌宠</a> ·
    <a href="#路线图">路线图</a> ·
    <a href="#参考与架构">参考文档</a>
  </p>
  <br />
</div>

<p align="center">
  <img src=".github/assets/card-companions.png" alt="QuietSnow —— 四边贴合像素桌宠与桌面落雪" width="100%" />
</p>

---

## 我们为什么与众不同

QuietSnow 致力于成为一款适合日常长期开启的 macOS 冬日桌面陪伴工具。相比同类桌面落雪或桌宠应用，我们的核心优势集中在五点：

| QuietSnow 优势 | 相比常见方案更好的地方 |
| :--- | :--- |
| **原生兼容 Codex Pets / Petdex 生态** | 多数桌面落雪仅内置少量固定素材，QuietSnow 直接兼容 590+ 社区桌宠包，自动发现、一键导入。 |
| **深浅双外观自适应，适合全天常驻** | 不少特效更偏节日短期展示，QuietSnow 在浅色白底文档上自动切换为清透冰蓝色调，兼顾清晰度与低干扰。 |
| **真实的窗口遮挡、滑落与缓存保留** | 相比简单全屏飘雪浮层，QuietSnow 的雪只落在可见窗口顶边，移动窗口时积雪自然落下，切桌面也会通过缓存保留。 |
| **零系统权限，专注场景自动退场** | 部分窗口联动工具需要屏幕录制或辅助功能授权，QuietSnow 仅读取公开窗口位置，零权限运行，全屏与截图黑幕自动隐藏。 |
| **四边贴合桌宠 + 轻盈原生界面** | 桌宠支持顶边吊杠、侧边探头、悬停轻抚与底边清雪，配合 macOS 原生玻璃风格菜单与极简悬浮胶囊，干净顺手。 |

---

## 安装与使用

> 环境要求：**macOS 14.0+**。纯 Swift + AppKit + Metal 原生构建，零第三方依赖。

### 方式一：下载 DMG 安装包（推荐）

前往 [GitHub Releases](../../releases) 下载最新的 `QuietSnow.dmg`，打开后将 `QuietSnow.app` 拖入「应用程序」即可运行。

> 首次运行本地签名构建时，请右键 `QuietSnow.app` → 点击「打开」，或在终端执行一次 `xattr -cr /Applications/QuietSnow.app`。

### 方式二：Homebrew Cask

适用于已安装 [Homebrew](https://brew.sh) 的环境；未安装 Homebrew 请直接使用方式一。

```bash
brew install --cask sawtone/tap/quietsnow

# 升级至最新版本
brew upgrade --cask quietsnow
```

> 若此前通过 DMG 手动安装，退出当前运行的 QuietSnow 后执行 `brew install --cask --force sawtone/tap/quietsnow` 即可交由 Homebrew 接管，现有偏好设置与已导入桌宠不受影响。

### 方式三：从源码构建（需要 Xcode / Swift 5.9+）

```bash
git clone git@github.com:Sawtone/QuietSnow.git
cd QuietSnow

# 编译 Release 版本、打包内置像素小宠并完成本地签名
./Scripts/package.sh
open QuietSnow.app

# 如需打包本地 DMG 安装镜像：
./Scripts/build-dmg.sh
```

> **QuietSnow** 无 Dock 图标，仅常驻顶部**菜单栏（`❄️`）**。点击雪花展开控制卡片；右键桌面小宠弹出四图标悬浮胶囊。暂停落雪后，已积在窗口与底边的雪会继续保留，随时可恢复落雪或让小宠清扫。

---

## 核心特性

<p align="center">
  <img src=".github/assets/demo.gif" alt="QuietSnow 实机物理演示：落雪、拖窗与最小化崩雪、轻抚互动与底边清雪" width="100%" />
</p>

### 1. 窗口物理积雪与原生玻璃界面
- **窗口顶边积雪与遮挡**：雪只落在可见窗口露出的顶边上，按窗口前后层级自然裁切。
- **窗口移动与最小化自然崩雪**：拖动、最小化或关闭窗口时，失去支撑的顶边积雪立刻在原位受重力散落到下方窗口或屏幕底边。
- **切换桌面保留积雪**：三指切换 macOS 虚拟桌面再切回，通过缓存保留各窗口原有的积雪。
- **原生玻璃界面**：顶部菜单栏控制卡片集中管理开关、雪量、浓度与桌宠切换；右键桌宠弹出简洁的四图标悬浮胶囊，点爪印可原地展开全部桌宠头像。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/hero-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset=".github/assets/hero-light.png" />
    <img src=".github/assets/hero-dark.png" alt="QuietSnow —— macOS 开发者桌面与深浅外观自适应控制界面" width="100%" />
  </picture>
</p>

<p align="center">
  <img src=".github/assets/card-physics-glass.png" alt="窗口移动落雪物理与菜单栏卡片、悬浮微胶囊" width="100%" />
</p>

### 2. 四边贴合像素桌宠与轻量互动
- **开箱即用四款像素桌宠**：内置 **大肥鱼 · 鲸鱼娘**（44 帧 11 套动作）、**Oneko**（致敬 1989 公版经典小猫）、**Ferris**（致敬 CC0 Rust 吉祥物）与 **卡皮巴拉**（冬日小水豚）。
- **自然静动节律**：底边与悬空状态会轮换多套冬日微场景（看书、打盹、喝热茶、吃热饭、哈白气、伸懒腰）；顶边吊杠与侧边探头采用静静休息与偶尔微动交替的自然节奏。
- **轻抚互动与四边动作**：
  - **悬停轻抚**：不用按鼠标，在小宠身上轻轻左右滑动即可互动。
  - **单击与连续轻抚**：顶边吊杠会随手势轻轻晃动、侧边会在木板上轻探身、底边会有 Q 弹回弹并飘起像素微粒（`♥` / `✦` / `♪`）；连续轻抚 3 次会触发开心动作。
  - **快速双击清雪**：在底边快速双击，小宠会扛起雪铲沿屏幕底边跑一圈把底雪扫清。
- **原生兼容 590+ Codex Pets / Petdex 社区桌宠**：自动扫描 `~/.codex/pets/` 与 `~/.petdex/pets/`（支持 V1 `8×9` 与 V2 `8×11` 规范），并支持在菜单栏卡片点击 `+` 导入自定义文件夹或 `.zip` 包。

```bash
# 使用社区工具安装桌宠后，QuietSnow 会自动识别并出现在菜单栏与悬浮胶囊中
npx petdex install boba
# 或浏览社区图库：
npx codex-pet-cli
```

想用 Aseprite 等像素工具制作专属桌宠？详见 [`docs/PET_PACK_SPEC.md`](./docs/PET_PACK_SPEC.md)。

### 3. 全屏、调度中心与截图零打扰
- **全屏与调度中心自动静默**：进入全屏应用或三指上滑调度中心（Mission Control）时自动隐藏雪与小宠，退回桌面原样恢复，全屏休眠期 CPU `< 0.01%`。
- **截图黑幕自动退场**：识别全屏截图黑幕与多屏截图黑屏副屏（系统截屏 `screencaptureui`、Snipaste、Shottr、CleanShot X、Xnip、PixPin、iShot），黑幕下自动隐藏，日常正常截图仍自然保留雪景与桌宠。

---

## 共创与分享桌宠

无需会写 Swift，像素画师、设计师和普通用户都可以一起丰富 QuietSnow 的桌面小宠与冬日动作：

- **分享你的桌宠**：按 [`docs/PET_PACK_SPEC.md`](./docs/PET_PACK_SPEC.md)（或 Codex Pets / Petdex 精灵表格式）打包成文件夹或 `.zip`，在菜单栏点 `+` 验证通过后，直接通过 **[分享社区桌宠模板](../../issues/new?template=pet_submission.yml)** 或 **GitHub Discussions** 附预览图分享给大家。
- **提名新通用动作**：QuietSnow 的冬日微场景与四边互动对所有桌宠通用，欢迎通过 **[功能与新动作建议](../../issues/new?template=feature_action.yml)** 提出你想看的动作点子，优质点子会做成通用动作开放给全部小宠。
- **提交代码与素材规范**：请确保分享的素材为原创或明确采用 CC0 / MIT / 公版等宽松协议，详见 [`CONTRIBUTING.md`](./CONTRIBUTING.md)。

---

## 路线图

- **近期计划**
  - [x] **Homebrew Cask 一键安装**（`brew install --cask sawtone/tap/quietsnow`）
  - [x] **轻量内置更新提醒**（菜单栏卡片零依赖检测 GitHub Releases 新版本）
- **远期展望**
  - [ ] **Windows 原生版（QuietSnow for Windows）** —— 核心物理引擎与 `pet.json` 桌宠规范已与平台解耦，未来计划原生移植至 Windows 并复用同一套社区桌宠生态，欢迎有兴趣的开发者在 Discussions 一起推进。

---

## 隐私与零权限

- **零系统授权**：不申请屏幕录制、辅助功能、输入监控等敏感权限。
- **仅读取几何边框**：仅通过 `CGWindowListCopyWindowInfo` 获取窗口矩形与层级，不读取窗口标题、画面像素或键盘输入。
- **零埋点、零第三方依赖**：无任何数据统计与第三方库；唯一外联仅为只读的 GitHub Releases 版本检查（每日最多 1 次，或点击版本号手动触发）。

---

## 参考与架构

<details>
<summary><strong>交互手势速查表</strong></summary>

<br />

| 交互方式 | 位置 | 效果 |
| :--- | :--- | :--- |
| **鼠标悬停左右轻滑** | 小宠身上（任意边） | 温柔轻抚互动 + 像素微粒（`♥` / `✦` / `♪`） |
| **单击轻拍** | 小宠身上（任意边） | 贴边互动反馈（顶边轻晃 / 侧边轻探 / 底边回弹，连续 3 次触发开心动作） |
| **快速双击（≤ 0.24 秒）** | 底边小宠 | 扛起雪铲沿屏幕底边跑一圈清雪 |
| **拖至屏幕四边** | 任意拖动小宠 | 磁吸切换姿态：顶边吊杠、左右侧边探头、底边落地 |
| **右键单击** | 小宠身上 | 弹出四图标悬浮微胶囊（点爪印展开全部桌宠头像） |
| **点击 `❄️`** | 顶部菜单栏 | 弹出控制卡片（暂停/恢复落雪、雪量、浓度、切换或导入桌宠、登录自启） |

</details>

<details>
<summary><strong>实测性能（Apple Silicon M5）</strong></summary>

<br />

在 **Apple M5 · macOS · 1512×982 pt @2×** Release 模式下实测（`swift run -c release SnowLab benchmark` + 真实运行态 `ps` 采样）：

| 场景 | 统计口径 | 单核 CPU | 峰值内存 RSS | 绘制帧数 | 跳帧 / 晚到 |
| :--- | :--- | ---: | ---: | ---: | ---: |
| **真实运行态 `QuietSnow.app`** (`24 fps`) | 实机桌面（Metal 合成 + 窗口采样 + 活跃小宠） | **~2.2%** *（多屏约 2–4%）* | **~42.0 MiB** | 实时 | — |
| `SnowLab` · 纯物理引擎 (`24 fps`) | 离屏 `SnowEngine`（含底部积雪带） | **0.16%** | 8.64 MiB | 240 | 0 / 0 |
| `SnowLab` · Metal 微档 (`24 fps`) | 离屏引擎 + Metal GPU 渲染 | **0.84%** | 20.89 MiB | 360 | 0 / 0 |
| `SnowLab` · Metal 窗口压力 (`24 fps`) | 离屏引擎 + Metal + 连续移动窗口 | **0.79%** | 21.14 MiB | 360 | 0 / 0 |
| `SnowLab` · Metal 轻档 (`24 fps`) | 离屏引擎 + Metal GPU 渲染（更密雪量） | **0.97%** | 20.86 MiB | 240 | 0 / 0 |
| `SnowLab` · 全屏静默 | 保留预热纹理，每 `1.5s` 轮询全屏 | **0.008%** | 20.91 MiB | 0 | 0 / 0 |
| `SnowLab` · Quartz 兜底 (`18 fps`) | 离屏脏矩形 CoreGraphics CPU 回退 | **4.03%** | 33.92 MiB | 108 | 0 / 0 |

> 说明：离屏 `SnowLab` 基准仅测引擎与单屏 Metal 离屏提交，不含真实桌面 `CGWindowListCopyWindowInfo` 窗口查询、`WindowServer` 合成与多屏开销，因此实机多屏常驻约为 2–4% 单核 CPU、~42 MiB 内存。

</details>

<details>
<summary><strong>架构图与仓库目录</strong></summary>

<br />

```mermaid
flowchart LR
  subgraph App["QuietSnow（AppKit + SwiftUI 界面）"]
    LWP["LiveWindowProvider<br/>窗口几何与截图黑幕检测"]
    SD["SnowDisplay<br/>全屏点击穿透雪层"]
    PD["PetDisplay<br/>四边互动、悬停轻抚与像素微粒"]
    UI["GlassChrome / SnowMenu / PetPopover<br/>菜单栏控制卡片与悬浮微胶囊"]
  end

  subgraph Core["SnowCore（确定性物理引擎）"]
    SE["SnowEngine<br/>桌面切换缓存与底部积雪"]
    LG["Ledge<br/>窗口遮挡裁切与移动滑落"]
    SF["Snowfall<br/>飘雪与坠落碎雪粒子"]
  end

  subgraph Render["SnowRender（双后端渲染）"]
    MS["MetalSnow<br/>GPU 实例化渲染（深浅双外观）"]
    SP["SnowPainter<br/>像素级一致的 Quartz 兜底"]
  end

  subgraph Pet["SnowPet（桌宠引擎）"]
    PL["PetPackLoader<br/>内置 + DIY ZIP + Codex V1/V2"]
    PC["PetController<br/>静动节律与四边状态机"]
  end

  LWP --> SE
  SE --> LG & SF
  SE --> SD
  SD --> MS & SP
  PL --> PD
  PC --> PD
  PD -- "sweepFloor()" --> SE
  UI --> SD & PD
```

```text
.
├── Package.swift                  # 零依赖 SwiftPM 清单（4 个核心模块 + SnowLab）
├── Resources/
│   ├── AppIcon.icns               # 原生 macOS 应用图标
│   ├── Info.plist                 # LSUIElement 菜单栏应用配置
│   └── Pets/
│       ├── whale-chan/            # 大肥鱼 · 鲸鱼娘（44 帧 4×11 透明 PNG）
│       ├── oneko/                 # Oneko（致敬 1989 公版小猫，24 帧 4×6 PNG）
│       ├── ferris/                # Ferris（致敬 CC0 Rust 吉祥物，24 帧 4×6 PNG）
│       └── capybara/              # 卡皮巴拉（24 帧 4×6 透明 PNG）
├── Sources/
│   ├── SnowCore/                  # 确定性雪花物理、窗口遮挡、移动滑落与缓存
│   ├── SnowRender/                # 深浅外观自适应 Metal GPU + Quartz CPU 双渲染后端
│   ├── SnowPet/                   # 四边贴合状态机、静动节律、DIY 与 Codex V1/V2 加载器
│   ├── QuietSnow/                 # macOS 菜单栏宿主、LiveWindowProvider 与玻璃风格控件
│   └── SnowLab/                   # 离屏验证、功耗压测与 README 展示图渲染 CLI
├── Tests/                         # SnowCoreTests, SnowRenderTests, SnowPetTests, QuietSnowTests
├── Scripts/
│   ├── package.sh                 # 一键构建并签名 Release 版 QuietSnow.app
│   └── build-dmg.sh               # 一键生成可分发的 QuietSnow.dmg 安装镜像
└── docs/
    ├── PET_PACK_SPEC.md           # 社区 DIY 与 Codex Pets 兼容规范文档
    └── verification/              # 历史性能验证记录
```

```bash
swift test -j 1                    # 运行全量单元测试
swift run SnowLab benchmark        # 运行 Metal / Quartz 离屏功耗压测
swift run SnowLab readme           # 重新渲染 .github/assets/ 下的全部展示图
swift run SnowLab readme-demo      # 渲染 README 动态演示帧序列
```

</details>

<details>
<summary><strong>常见问题（FAQ）</strong></summary>

<br />

- **首次打开提示「无法验证开发者」怎么办？**
  开源构建目前使用本地签名（Ad-hoc），右键 `QuietSnow.app` → 点击「打开」，或在终端执行 `xattr -cr /Applications/QuietSnow.app` 即可正常启动。
- **不需要任何权限，怎么知道窗口位置的？**
  macOS 的 `CGWindowListCopyWindowInfo` 会公开当前屏幕上各窗口的矩形坐标与前后层级，无需屏幕录制或辅助功能授权即可读取；QuietSnow 不会读取窗口标题、画面像素或键盘鼠标输入。
- **支持哪些 Mac？**
  支持 macOS 14.0+，以 Universal Binary 通用架构同时支持 Apple Silicon 与 Intel Mac；具备 Metal GPU 加速与像素一致的 CoreGraphics 回退渲染路径。
- **未显示积雪/桌宠，或窗口遮挡异常如何排查？**
  全屏、调度中心、截图黑幕与窗口边缘过滤逻辑位于 `Sources/QuietSnow/LiveWindowProvider.swift`（`WindowMetadata`）。复现问题时可执行以下只读诊断命令（仅输出窗口几何与层级，不读取窗口标题）：
  ```bash
  swift -e 'import AppKit; import CoreGraphics; for w in (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []) { let pid = w[kCGWindowOwnerPID as String] as? pid_t ?? 0; let owner = w[kCGWindowOwnerName as String] as? String ?? ""; let layer = w[kCGWindowLayer as String] as? Int ?? 0; let alpha = w[kCGWindowAlpha as String] as? Double ?? 0; let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]; let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "-"; print("\(owner) (\(bundle)) | layer=\(layer) | alpha=\(alpha) | \(b["Width"] ?? 0)x\(b["Height"] ?? 0)@\(b["X"] ?? 0),\(b["Y"] ?? 0)") }'
  ```
  重点排查 `layer > 24` 的全屏遮罩或 `layer = 0` 的阴影浮窗，并将输出附于 [Bug Report](../../issues/new?template=bug_report.yml)。

</details>

---

## 开源协议与致谢

基于 [MIT License](LICENSE) 开源。

感谢以下开源作品与社区生态给予的灵感与支持：
- **Oneko (1989)** —— 经典公版桌面小猫文化致敬
- **Ferris the Crab** —— Rust 社区 CC0 吉祥物致敬
- **Codex Pets &amp; Petdex 社区** —— 开放的像素桌宠精灵表规范与丰富生态
- **[LINUX DO](https://linux.do/)** —— 认可并支持 LINUX DO 社区的开源分享精神
