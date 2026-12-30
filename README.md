<div align="center">
  <br />
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/logo-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset=".github/assets/logo-light.svg" />
    <img src=".github/assets/logo-light.svg" alt="QuietSnow" width="96" height="96" />
  </picture>
  <h1>QuietSnow</h1>
  <p>
    <strong>Calm, low-power native macOS desktop snow — settling on window tops, sliding naturally when windows move, with 4-edge pixel companions that sweep the floor clean.</strong>
  </p>
  <p>
    Dark &amp; Light adaptive, zero system permissions, and natively compatible with 590+ Codex Pets &amp; Petdex companions.
  </p>

  <p>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-1e293b?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
    <img src="https://img.shields.io/badge/Apple_Silicon-Metal-2563eb?style=flat-square" alt="Apple Silicon Metal" />
    <img src="https://img.shields.io/badge/CPU-~0.8%25_offscreen_(~2%25_live)-059669?style=flat-square" alt="Low CPU" />
    <img src="https://img.shields.io/badge/RAM-~42_MiB_live-0d9488?style=flat-square" alt="Low Memory" />
    <img src="https://img.shields.io/badge/permissions-zero-6366f1?style=flat-square" alt="Zero Permissions" />
    <img src="https://img.shields.io/badge/Codex_Pets_%2F_Petdex-590%2B-d97706?style=flat-square" alt="Codex Pets & Petdex Compatible" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-475569?style=flat-square" alt="MIT License" /></a>
  </p>

  <p>
    <strong>English</strong> · <a href="README_ZH.md">简体中文</a>
    &nbsp;&nbsp;|&nbsp;&nbsp;
    <a href="#what-makes-quietsnow-different">Highlights</a> ·
    <a href="#install--quick-start">Install</a> ·
    <a href="#core-features">Features</a> ·
    <a href="#create--share-pets">Community Pets</a> ·
    <a href="#roadmap">Roadmap</a> ·
    <a href="#reference">Reference</a>
  </p>
  <br />
</div>

<p align="center">
  <img src=".github/assets/card-companions.png" alt="QuietSnow — 4-Edge Pixel Companions & Desktop Snow" width="100%" />
</p>

---

## What Makes QuietSnow Different

QuietSnow is designed to stay running calmly alongside everyday work. Five focused advantages set it apart from typical desktop snow or pet utilities:

| QuietSnow Advantage | Where It Goes Further |
| :--- | :--- |
| **Native Codex Pets / Petdex Ecosystem** | Most desktop snow apps ship a closed set of sprites; QuietSnow natively auto-discovers 590+ community packs and supports one-click ZIP/folder import. |
| **Dark & Light Adaptive for All-Day Use** | Rather than heavy seasonal visuals, QuietSnow shifts into a crisp icy-blue tint over Light Mode white documents so it stays legible without distraction. |
| **True Window Occlusion & Cached Persistence** | Beyond flat screen overlays, snow settles only on exposed window tops, falls naturally when windows move, and persists via cache across macOS Spaces. |
| **Zero Permissions & Automatic Focus Silence** | Unlike window-tracking tools that ask for Screen Recording or Accessibility, QuietSnow reads only public window geometry and hides automatically on fullscreen apps or blackout screenshot curtains. |
| **4-Edge Interactive Pets & Native Glass UI** | Companions hang on the top bar, peek from side ledges, react to hover rubs and clicks, and sweep floor snow — paired with a lightweight native menu card and 4-icon floating pill. |

---

## Install &amp; Quick Start

> Requires **macOS 14.0+**. Pure Swift, AppKit, and Metal with zero external dependencies.

### Option 1: Download DMG (Recommended)

Download the latest `QuietSnow.dmg` from [GitHub Releases](../../releases), open it, and drag `QuietSnow.app` into **Applications**.

> On first launch of an ad-hoc signed build, right-click `QuietSnow.app` → **Open**, or run `xattr -cr /Applications/QuietSnow.app` once.

### Option 2: Homebrew Cask

For environments with [Homebrew](https://brew.sh) installed. Otherwise, use Option 1.

```bash
brew install --cask sawtone/tap/quietsnow

# Upgrade to the latest release
brew upgrade --cask quietsnow
```

> To migrate from a manual DMG installation, quit QuietSnow and run `brew install --cask --force sawtone/tap/quietsnow`. Existing preferences and imported companions are preserved.

### Option 3: Build from Source (Xcode / Swift 5.9+)

```bash
git clone git@github.com:Sawtone/QuietSnow.git
cd QuietSnow

# Build Release, bundle built-in pixel companions & AppIcon, and ad-hoc sign QuietSnow.app
./Scripts/package.sh
open QuietSnow.app

# Or build a distributable local DMG:
./Scripts/build-dmg.sh
```

> **QuietSnow** lives quietly in your **Menu Bar (`❄️`)** with no Dock icon. Click the snowflake for the control card, or right-click your companion for the 4-icon floating pill. Pausing snowfall stops new flakes while keeping accumulated snow on windows and the floor intact.

---

## Core Features

<p align="center">
  <img src=".github/assets/demo.gif" alt="QuietSnow live physics demo: window-top snowfall, drag & minimize snow collapse, petting, and floor sweeping" width="100%" />
</p>

### 1. Window-Edge Snow Physics & Native Glass UI
- **Exposed Window-Top Settling**: Snow settles strictly on exposed top edges of visible windows, clipped naturally by front-to-back window order.
- **Natural Fall on Window Move & Minimize**: Dragging, minimizing, or closing a window lets unsupported snow collapse immediately under gravity onto lower windows or the screen bottom.
- **Space-Switch Persistence**: Swiping across macOS Spaces keeps each window's accumulated snow preserved via cache.
- **Lightweight Native Glass Controls**: The menu bar card manages pause/resume, density, opacity, and companions; right-clicking a pet opens a clean 4-icon floating pill that expands inline to switch pets.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/hero-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset=".github/assets/hero-light.png" />
    <img src=".github/assets/hero-dark.png" alt="QuietSnow — macOS Developer Desktop with Adaptive Snow and Native Glass UI" width="100%" />
  </picture>
</p>

<p align="center">
  <img src=".github/assets/card-physics-glass.png" alt="Window-move snow fall physics and native glass menu card & floating pill" width="100%" />
</p>

### 2. 4-Edge Pixel Companions & Tactile Interaction
- **Four Built-in Companions**: Includes **Whale-chan** (*44 frames, 11 poses*), **Oneko** (*1989 Public Domain Neko tribute*), **Ferris** (*CC0 Rust mascot tribute*), and **Capybara** (*winter companion*).
- **Calm, Natural Rhythm**: Bottom and floating pets cycle through cozy winter vignettes (*reading, napping, sipping tea, eating rice, puffing breath, stretching*); top bar-hanging and side peeking alternate between calm rest and subtle motion.
- **Edge-Aware Petting & Snow Sweeping**:
  - **Hover rub**: Move your cursor gently back-and-forth over the pet without clicking.
  - **Click & streak**: Gently swings on the top bar, leans on side wooden ledges, or bounces on the floor with floating pixel particles (`♥` / `✦` / `♪`); 3 consecutive pats or rubs trigger a delighted happy animation.
  - **Fast double-click sweep**: Fast double-click on the bottom edge sends the pet dashing across with a snow shovel to clear the floor.
- **590+ Community Codex Pets & Petdex Ready**: Auto-discovers `~/.codex/pets/` and `~/.petdex/pets/` (V1 `8×9` & V2 `8×11`) and imports DIY folders or `.zip` archives right from the menu card.

```bash
# Install any community pet — QuietSnow discovers it automatically
npx petdex install boba
# or browse the community gallery:
npx codex-pet-cli
```

Want to craft your own companion? See [`docs/PET_PACK_SPEC.md`](./docs/PET_PACK_SPEC.md).

### 3. Automatic Fullscreen, Mission Control & Blackout Silence
- **Fullscreen & Mission Control Silence**: Automatically hides snow and pets during fullscreen apps or Mission Control (3-finger swipe up), restoring intact on return with `< 0.01%` CPU while fullscreen-idle.
- **Screenshot Blackout Auto-Hide**: Detects opaque screenshot curtains and blacked-out multi-monitor capture screens (`screencaptureui`, Snipaste, Shottr, CleanShot X, Xnip, PixPin, iShot), while normal desktop screenshots still capture snow and companions naturally.

---

## Create &amp; Share Pets

You don't need to write Swift to co-create with QuietSnow — pixel artists, designers, and everyday users are all welcome:

- **Share a Companion**: Package a folder or `.zip` following [`docs/PET_PACK_SPEC.md`](./docs/PET_PACK_SPEC.md) (or standard Codex Pets / Petdex sheets), verify it via the `+` button in the menu bar card, and post a preview via the **[Community Pet submission template](../../issues/new?template=pet_submission.yml)** or **GitHub Discussions**.
- **Propose Universal Actions**: QuietSnow's cozy winter scenes and 4-edge reactions work across companions — suggest new actions via **[Feature &amp; Action Idea](../../issues/new?template=feature_action.yml)** and popular ideas become shared actions for every pet.
- **Licensing & Guidelines**: Please submit only original artwork or permissively licensed assets (CC0 / MIT / Public Domain). See [`CONTRIBUTING.md`](./CONTRIBUTING.md).

---

## Roadmap

- **Near-Term**
  - [x] **Homebrew Cask installation** (`brew install --cask sawtone/tap/quietsnow`)
  - [x] **Lightweight update check** (zero-dependency GitHub Releases check inside the menu bar card)
- **Long-Term**
  - [ ] **QuietSnow for Windows** — Core physics (`SnowCore`) and the `pet.json` companion format are decoupled from macOS; a native Windows port sharing the exact same community pet ecosystem is planned, and Windows contributors are welcome to collaborate in Discussions.

---

## Privacy by Construction

- **Zero Privacy Permissions**: Never asks for Screen Recording, Accessibility, or Input Monitoring.
- **Geometry-Only Sampling**: Uses `CGWindowListCopyWindowInfo` strictly for window bounds and layer ordering — never reads window titles, pixels, or keystrokes.
- **Zero Telemetry & Zero Dependencies**: No analytics, no tracking, no third-party libraries — the only network request is a read-only GitHub Releases version check (at most once every 24 hours, or when clicking the version badge).

---

## Reference

<details>
<summary><strong>Controls &amp; Gestures</strong></summary>

<br />

| Gesture | Where | Action |
| :--- | :--- | :--- |
| **Hover back-and-forth** | Over pet (any edge) | Soft rub reaction + pixel particles (`♥` / `✦` / `♪`) |
| **Single-click** | On pet (any edge) | Gentle edge reaction (top swing / side lean / bottom bounce; 3× streak triggers happy animation) |
| **Fast double-click (`≤ 0.24s`)** | Bottom pet | Dash across the bottom edge with a shovel to sweep floor snow |
| **Drag to edge** | Pet window | Snap to top bar hang, left/right wooden ledge peek, or bottom floor |
| **Right-click** | On pet | Toggle 4-icon floating pill (tap paw to expand pet switcher) |
| **Click `❄️`** | Menu Bar | Open control card (pause/resume, density, opacity, pet switcher & import, launch at login) |

</details>

<details>
<summary><strong>Performance Benchmarks (Apple Silicon M5)</strong></summary>

<br />

Measured in Release mode on **Apple M5 · macOS · 1512×982 pt @2×** (`swift run -c release SnowLab benchmark` + live `ps` sampling):

| Scenario | Scope | Single-Core CPU | Peak RSS | Frames | Dropped / Late |
| :--- | :--- | ---: | ---: | ---: | ---: |
| **Live `QuietSnow.app`** (`24 fps`) | Real desktop (`CAMetalLayer` + `CGWindowList` + active pet) | **~2.2%** *(2–4% multi-display)* | **~42.0 MiB** | live | — |
| `SnowLab` · Physics Engine (`24 fps`) | Offscreen `SnowEngine` only (incl. floor snowbank) | **0.16%** | 8.64 MiB | 240 | 0 / 0 |
| `SnowLab` · Metal Fine (`24 fps`) | Offscreen engine + Metal GPU render | **0.84%** | 20.89 MiB | 360 | 0 / 0 |
| `SnowLab` · Metal + Window Stress | Offscreen engine + Metal + continuous window moves | **0.79%** | 21.14 MiB | 360 | 0 / 0 |
| `SnowLab` · Metal Light (`24 fps`) | Offscreen engine + Metal GPU render (dense flakes) | **0.97%** | 20.86 MiB | 240 | 0 / 0 |
| `SnowLab` · Fullscreen Silent | Warmed Metal target, `1.5s` fullscreen poll | **0.008%** | 20.91 MiB | 0 | 0 / 0 |
| `SnowLab` · Quartz Fallback (`18 fps`) | Offscreen dirty-rect CoreGraphics CPU fallback | **4.03%** | 33.92 MiB | 108 | 0 / 0 |

> Note: Offscreen `SnowLab` runs exclude desktop window IPC (`CGWindowListCopyWindowInfo`), `WindowServer` presentation, and multi-display scaling, which accounts for the difference between ~0.8% offscreen Metal and ~2–4% live desktop usage.

</details>

<details>
<summary><strong>Architecture &amp; Project Layout</strong></summary>

<br />

```mermaid
flowchart LR
  subgraph App["QuietSnow (AppKit + SwiftUI)"]
    LWP["LiveWindowProvider<br/>Window Geometry &amp; Blackout Detection"]
    SD["SnowDisplay<br/>Click-through Snow Overlay"]
    PD["PetDisplay<br/>4-Edge Interaction, Hover Rub &amp; Particles"]
    UI["GlassChrome / SnowMenu / PetPopover<br/>Menu Bar Card &amp; Floating Micro-Pill"]
  end

  subgraph Core["SnowCore (Deterministic Physics)"]
    SE["SnowEngine<br/>Space Cache &amp; Floor Snowbank"]
    LG["Ledge<br/>Window Occlusion &amp; Move Fall"]
    SF["Snowfall<br/>Airborne Flakes &amp; Falling Fragments"]
  end

  subgraph Render["SnowRender (Dual Backend)"]
    MS["MetalSnow<br/>Instanced GPU Quads (Dark/Light Tone)"]
    SP["SnowPainter<br/>Pixel-Matched Quartz Fallback"]
  end

  subgraph Pet["SnowPet (Companion Engine)"]
    PL["PetPackLoader<br/>Built-in + DIY ZIP + Codex V1/V2"]
    PC["PetController<br/>Still/Active Rhythm &amp; 4-Edge State Machine"]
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
├── Package.swift                  # Zero-dependency SwiftPM manifest (4 modules + SnowLab)
├── Resources/
│   ├── AppIcon.icns               # Native macOS app icon
│   ├── Info.plist                 # LSUIElement menu-bar app metadata
│   └── Pets/
│       ├── whale-chan/            # Whale-chan (44-frame 4×11 transparent PNG)
│       ├── oneko/                 # Oneko (1989 Public Domain Neko tribute, 24-frame PNG)
│       ├── ferris/                # Ferris (CC0 Rust mascot tribute, 24-frame PNG)
│       └── capybara/              # Capybara (24-frame 4×6 transparent PNG)
├── Sources/
│   ├── SnowCore/                  # Deterministic physics, window occlusion, move fall & cache
│   ├── SnowRender/                # Appearance-aware Metal GPU & Quartz CPU renderers
│   ├── SnowPet/                   # 4-edge pet state machine, calm/active rhythm, DIY & Codex loader
│   ├── QuietSnow/                 # AppKit host, LiveWindowProvider, menu card & floating pill
│   └── SnowLab/                   # Offscreen verification, benchmark CLI & README asset renderer
├── Tests/                         # SnowCoreTests, SnowRenderTests, SnowPetTests, QuietSnowTests
├── Scripts/
│   ├── package.sh                 # One-command Release .app builder & signer
│   └── build-dmg.sh               # One-command QuietSnow.dmg packager for Releases
└── docs/
    ├── PET_PACK_SPEC.md           # Community DIY & Codex Pets pack specification
    └── verification/              # Historical benchmark logs
```

```bash
swift test -j 1                    # Run full unit test suite
swift run SnowLab benchmark        # Run offscreen Metal / Quartz benchmarks
swift run SnowLab readme           # Regenerate all README visuals under .github/assets/
swift run SnowLab readme-demo      # Render README animated demo frames
```

</details>

<details>
<summary><strong>FAQ</strong></summary>

<br />

- **Why does macOS say the developer cannot be verified on first launch?**
  Open-source builds are currently ad-hoc signed. Right-click `QuietSnow.app` → **Open**, or run `xattr -cr /Applications/QuietSnow.app` once in Terminal.
- **How does it know window edges without any privacy permissions?**
  macOS exposes window bounding rects and z-order via `CGWindowListCopyWindowInfo` without requiring Screen Recording or Accessibility. QuietSnow never reads window titles, pixels, or input events.
- **Which Macs are supported?**
  Requires macOS 14.0+. Distributed as a Universal Binary supporting both Apple Silicon and Intel Macs, with Metal GPU rendering and a pixel-matched CoreGraphics fallback.
- **How to diagnose missing snow/pet or unexpected window occlusion?**
  Fullscreen, Mission Control, screenshot curtain, and window-edge filtering live in `Sources/QuietSnow/LiveWindowProvider.swift` (`WindowMetadata`). While reproducing the issue, run this read-only command (outputs window geometry and layer only; never reads titles):
  ```bash
  swift -e 'import AppKit; import CoreGraphics; for w in (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []) { let pid = w[kCGWindowOwnerPID as String] as? pid_t ?? 0; let owner = w[kCGWindowOwnerName as String] as? String ?? ""; let layer = w[kCGWindowLayer as String] as? Int ?? 0; let alpha = w[kCGWindowAlpha as String] as? Double ?? 0; let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]; let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "-"; print("\(owner) (\(bundle)) | layer=\(layer) | alpha=\(alpha) | \(b["Width"] ?? 0)x\(b["Height"] ?? 0)@\(b["X"] ?? 0),\(b["Y"] ?? 0)") }'
  ```
  Inspect full-screen overlays at `layer > 24` or shadow-padded `layer = 0` popovers, and attach the output to a [Bug Report](../../issues/new?template=bug_report.yml).

</details>

---

## License &amp; Credits

Released under the [MIT License](LICENSE).

With warm appreciation for the open-source projects and communities that inspired and supported QuietSnow:
- **Oneko (1989)** — classic Public Domain desktop cat heritage
- **Ferris the Crab** — CC0 Rust community mascot
- **Codex Pets &amp; Petdex community** — open pixel companion sprite specification and ecosystem
- **[LINUX DO](https://linux.do/)** — appreciating and supporting the LINUX DO open-source community
