# Archstone (AMD Fork)

**Demon's Souls (PS5) on PC — AMD-focused fork of [FateController/Archstone](https://github.com/FateController/Archstone) (v0.1.15 AMD beta).**

[![Latest Release](https://img.shields.io/github/v/release/Nameless-p1q8/Archstone?include_prereleases&label=release)](https://github.com/Nameless-p1q8/Archstone/releases) [![License: GPL-2.0](https://img.shields.io/badge/license-GPL--2.0-blue.svg)](LICENSE)

> **AMD Focus & AI Disclosure:** This fork is developed **with the help of AI** and is aimed **primarily at AMD Radeon GPUs** (tested on **AMD Radeon RX 9070 XT 16 GB** + **Ryzen 7 7800X3D**, Windows 11, Adrenalin 26.12.1). NVIDIA and Intel GPUs are not tested on this fork — NVIDIA users may prefer upstream [FateController/Archstone](https://github.com/FateController/Archstone).

Unofficial Windows port forked from [FateController/Archstone](https://github.com/FateController/Archstone), based on [AnyPS5](https://github.com/boykopovar/AnyPS5) (AnyKyty branch) and [KytyPS5](https://github.com/chenxiao07/KytyPS5) / [DevList1454/KytyPS5](https://github.com/DevList1454/KytyPS5), built on the original [Kyty](LICENSES/Kyty-MIT.txt) project by InoriRus. See [CREDITS.md](CREDITS.md) and [LICENSES/](LICENSES/INDEX.md) for full attribution and third-party license texts.

Archstone converts *your own decrypted copy* of the game into a native Windows executable on your PC and replaces the console's graphics driver with a high-performance Vulkan renderer.

> **No game files or proprietary AMD/NVIDIA binaries are included in this repository or in any release.** No executable, shader, texture, audio, encryption key, or signed driver DLL is distributed. You must provide your own legally obtained, decrypted copy of Demon's Souls (`01.007.000` recommended; `01.005.000` is also supported on this fork).

---

## Screenshots

| 1440p Native Gameplay (Boletaria 1-1) | Live In-Game PC Settings Menu (`F1`) |
| :---: | :---: |
| ![1440p Native Gameplay](docs/screenshots/gameplay-1440p.jpg) | ![In-Game F1 Menu](docs/screenshots/menu-f1.jpg) |

---

## What This AMD Fork Adds

- **AMD FSR 4.1.2 / FSR 3.1 Upscaling & FSR 4.0.2 Frame Generation (2x)** — Built with MIT API headers from [AMD FidelityFX SDK v2.4.0](https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK) (`KYTY_FRAMEGEN_FSR=1`), 3-slot LRU upscaler context pool (prevents menu `vkDeviceWaitIdle` thrashing), live F1 sharpness slider support, clamped frame-time delta, and version-independent HUD canvas masking so HUD elements do not ghost during Frame Generation. Includes [`Installer-AMD-FSR4.ps1`](lanceur/moteur/Installer-AMD-FSR4.ps1) to install AMD's official signed Vulkan runtime DLLs into `amd/`.
- **AMD Black-Screen & Shader Cache Fixes** — Fixes the black 3D world after cutscenes on AMD FSR (`scePsmlMfsrGetDispatchMfsrPacket900` parameter normalization + jitter guard) and runs AMD offline shader precompilation as `DSRemake.exe` so `amdvlk64.dll` pipeline keys match at runtime.
- **Major Stutter & Freeze Reductions (Backported from [DevList1454/KytyPS5](https://github.com/DevList1454/KytyPS5))** — Includes `KYTY_FLAT_VOLUMES` (eliminates 3–16 s particle compute pipeline freezes on area entry), `KYTY_SHADER_RESERVE` (eliminates AMD shader VRAM allocation stalls), `KYTY_EMPTY_HANDED`, `KYTY_PAGE_PATIENCE`, `KYTY_TABLE_STORE_FORMATS`, `KYTY_LEVELS_CURRENT`, `KYTY_LAYERS_AT_ONCE`, and `KYTY_BDA_SPAN_CAP`.
- **`01.005.000` Game Version Support** — Full runtime parity (`[dette-temps]` real frame time fix eliminating slow-motion movement, `[copie-jeu]` large-copy interception, `[ombres]` spot-shadow cadence, `game-menu` detection, and version-independent FSR HUD detection). Note: `01.007.000` still benefits from upstream's 26,165 pre-recorded shader hints (`complet.hints`), while `01.005.000` caches specialized pipelines on first visit via `PlayedPipelines`.

## Key Features

- **Native PC Settings Menu (`F1` / `Start + Select`)** — Real-time graphics, display, audio, controls, and session controls (Restart / Quit with two-step confirmation). Available in **13 in-game languages**, displaying as a live side-panel over gameplay and switching to a clean opaque view over in-game menus.
- **Live Upscaling & Frame Generation** — Hot-switch between native TAA, **NVIDIA DLSS** (with selectable models), and **AMD FSR 3**, plus **DLSS Frame Generation** (up to Multi-Frame Gen on RTX 50 series) and **FSR 3 Frame Generation**, without restarting.
- **Automatic Controller & Keyboard Prompts** — All 24 in-game button icons switch live between **PlayStation**, **Xbox**, and **Keyboard & Mouse** based on your last input, styled to match the original UI.
- **4 VRAM Texture Quality Tiers** — `Max (PS5)`, `High (8 GB)`, `Medium (6 GB, -3.8 GB VRAM)`, and `Low (4 GB, -4.0 GB VRAM)` alongside synchronized presets (`Low / Medium / High / Ultra`) for both high-end and modest GPUs.
- **Clean FPS Overlay** — Minimalist corner FPS counter with color-coded `Base XX` real frame rate, frame time, 1% lows, and clean `DLSS FG / FSR 3 FG` display when Frame Generation is active.
- **Shader Preparation & Auto-Updater** — Prepares shaders from your own game files, using several CPU cores, to reduce stutter in game. Interrupted work resumes where it stopped. Archstone checks GitHub Releases for updates and installs them when you click **Update**.
- **ThinLTO + Native Windows PGO Engine** — Optimized Vulkan translation layer with multi-threaded command weaving and CPU visibility culling.

---

## Measured Performance (AMD Hardware)

Tested in-game on **AMD Ryzen 7 7800X3D + AMD Radeon RX 9070 XT 16 GB** (Windows 11, 32 GB RAM, Adrenalin 26.12.1) at **2560×1440**:

| Configuration | Native Real FPS (Median) | Displayed FPS (with 2x FG) | Notes |
| --- | --- | --- | --- |
| 1440p — **AMD FSR 4.1.2** (`1704×960 → 2560×1440`) + **FSR 4.0.2 2x Frame Gen** | **~98 fps** (`p10 ~78`, `p90 ~122`) | **~190–200 fps** | Full 12-minute gameplay telemetry; `gpu_wait > 20 ms = 0` |

*This fork is built and tested specifically on AMD Radeon hardware (RX 9070 XT). Other AMD GPUs (RDNA 2/3/4) should work with FSR 3.1/4, while NVIDIA and Intel GPUs are untested on this fork.*

---

## Requirements

- **OS:** Windows 10 or Windows 11 (64-bit) on an **NTFS** drive.
- **GPU:** **AMD Radeon GPU** (tested on **RX 9070 XT 16 GB**; RDNA 2/3/4 recommended with up-to-date Adrenalin Vulkan drivers; 8–16 GB VRAM recommended for High/Max textures, 4–6 GB minimum with Medium/Low tiers). NVIDIA and Intel GPUs are untested on this fork.
- **RAM:** 32 GB recommended, with the Windows page file left on. Large levels such as Boletaria need a lot of memory, especially with Max textures. **16 GB PCs can run out of memory and blue-screen:** use Medium or Low textures and close other programs. 8 GB is not supported.
- **Game copy:** Your own **decrypted (ELF)** or **unencrypted (fake-signed) SELF** copy of Demon's Souls (`PPSA01340` / `PPSA01341` / `PPSA01342` / `PPSA01343`, version `01.007.000` recommended or `01.005.000`). Truly Sony-encrypted retail SELF files cannot be decrypted on PC.

---

## Installation

1. Download the latest AMD beta release ZIP from the [Releases page](https://github.com/Nameless-p1q8/Archstone/releases) (or build locally — see [BUILD.md](BUILD.md)).
2. Extract the archive anywhere on an **NTFS** drive.
3. *(Optional, recommended for AMD FSR 4 / 3.1 & Frame Generation)* Run `moteur\Installer-AMD-FSR4.ps1` to download AMD's official signed FidelityFX SDK 2.4 Vulkan runtime DLLs into `amd/`.
4. Run `Archstone.exe`. The launcher detects your game copy automatically (or lets you select its folder).
5. Archstone verifies your copy and builds the native Windows executable locally. Your original game files are only read and never modified. Keep them in place: the installed game still reads its data from that folder.
6. Archstone prepares the shaders. **Prepare every world now** gives the smoothest result on `01.007.000`. On `01.005.000`, static shaders are precompiled offline and specialized variants are saved automatically to `PlayedPipelines` as you play.

### What's New in This AMD Fork

- **AMD FSR 4.1.2 + FSR 4.0.2 Frame Generation** via FidelityFX SDK 2.4 (`KYTY_FRAMEGEN_FSR=1`), with 3-slot LRU context pool, F1 sharpness slider, and version-independent HUD canvas masking.
- **`KYTY_FLAT_VOLUMES` & KytyPS5 Stutter Backports** — Eliminates 3–16 s particle compute recompile freezes, AMD shader VRAM allocation stalls (`KYTY_SHADER_RESERVE`), and lock convoys (`KYTY_EMPTY_HANDED`, `KYTY_PAGE_PATIENCE`, `KYTY_TABLE_STORE_FORMATS`, `KYTY_LEVELS_CURRENT`, `KYTY_LAYERS_AT_ONCE`, `KYTY_BDA_SPAN_CAP`).
- **Full `01.005.000` Parity** — Fixed AMD black world after cutscenes, slow-motion movement (`[dette-temps]`), page-fault spikes (`[copie-jeu]`), shadow cadence (`[ombres]`), and `game-menu` detection.
- The ZIP includes third-party notices in [LICENSES](LICENSES/). See [CREDITS.md](CREDITS.md) for full upstream attribution.
- See the [upstream changelog](CHANGELOG.md) and [build instructions](BUILD.md).

| Game Copy Format | Status |
| --- | --- |
| Extracted folder | Tested (EU). A US copy was confirmed working by a player. |
| `.zar`, `.pkg`, `.ffpkg`, `.ffpfs`, `.ffpfsc`, `.exfat` | Detected and extracted automatically (untested on full retail dumps) |
| `.zip`, `.rar`, `.7z` | Extract first |

### Updating from an earlier version

Open `Archstone.exe` and click **Update** when the banner appears, or use **Help → Check for updates** in the launcher (the update is checked against the published SHA-256 and rolls back automatically if interrupted). You can also extract `Archstone-0.1.15-beta.zip` directly over your existing Archstone folder while the launcher and game are closed. Your converted game, saves, settings, shaders and DLSS files are kept.

> **NVIDIA DLSS:** DLSS binaries are not redistributed in Archstone. On RTX cards, the launcher offers to download them directly from NVIDIA after you accept NVIDIA's license.

---

## Troubleshooting

- **"Game copy is incomplete" (`misc`):** Fixed in v0.1.7 for a common case. Some extraction tools skip empty files, and earlier versions required one inside `misc`. Update, then select the same folder again. If a file is really missing, the message now names it.
- **Crash before the first image on NVIDIA:** v0.1.7 adds a safeguard for a driver fault seen on some cards. If the game still closes at startup, please report it with your driver version and logs.
- **Shader preparation failed:** Click **Try again**. Finished work is kept. **Play anyway** opens the launcher without the prepared shaders, so expect more stutter.
- **Encrypted game files:** Archstone cannot decrypt retail files and does not provide any decryption tool.
- **Windows SmartScreen warning:** `Archstone.exe` is not signed. Check the SHA-256 above before choosing *More info → Run anyway*.
- **GPU driver updates:** A new driver may require the shaders to be prepared again.

## Known Issues

- Memory-related shutdowns may still occur on some configurations, especially during longer play sessions or demanding areas. Memory safety protections remain enabled to help prevent system instability — keep the Windows page file set to system-managed and use Medium or Low textures if memory is tight.
- Scenery can be missing at first when an area loads for the first time on a new install.
- A freeze reported on some NVIDIA laptops.
- The world preview video at an archstone can look corrupted the first time it opens.
- Flickering in Soul Form and when collecting souls.
- Black screen or freeze reported by a player in world 3-2 (Tower of Latria).
- First-visit shader compilation stutters on `01.005.000` (each new specialized shader compiles once and is then cached in `PlayedPipelines`; `01.007.000` covers most upfront via `complet.hints`).
- Built and tested on AMD Radeon GPUs (RX 9070 XT). NVIDIA and Intel GPUs have not been tested on this fork. Archstone is Windows-only.

## Reporting a Bug

[Open an issue](https://github.com/Nameless-p1q8/Archstone/issues) with your Archstone version, game ID (`PPSA…`), CPU, GPU, driver version and Windows version. For a crash, attach the matching `jeu-*.err` **and** `jeu-*.out` files from `donnees/journaux/`. Remove personal paths first, and never upload game files.

> **Stay safe:** Archstone is only distributed through this repository. Never run a command posted in a comment, even if it claims to fix a bug.

---

## Contributing

Want to help improve Archstone? I welcome bug reports, testing on different PCs, documentation improvements, and code contributions. If you can reproduce a crash or a frame rate drop, sharing the exact spot and the steps that trigger it is a great place to start.

Read the [contribution guide](CONTRIBUTING.md) or [browse open issues](https://github.com/Nameless-p1q8/Archstone/issues).

## Source Layout

| Folder | Description |
| --- | --- |
| `lanceur/` | Windows launcher, installer, and WebView2 UI |
| `moteur/` | Vulkan graphics engine and shader recompiler |
| `moteur-pont/` | Bridge between the recompiled game and the graphics engine |
| `core/` | Executable relinker and PS5 system library shims |
| `tp/`, `3rdparty/` | Open-source third-party libraries |

---

## License & Credits

Licensed under **GPL-2.0** — see [LICENSE](LICENSE).  
Archstone builds upon the work of several open-source projects — see [CREDITS.md](CREDITS.md).

Archstone is an independent project and is not affiliated with Sony Interactive Entertainment, Bluepoint Games, or FromSoftware.
