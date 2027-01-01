# archstoneForAmd

**AMD-focused fork of [FateController/Archstone](https://github.com/FateController/Archstone) — *Demon's Souls* (PS5) unofficial Windows PC port.**

[![Latest Release](https://img.shields.io/github/v/release/Nameless-p1q8/Archstone?include_prereleases&label=release)](https://github.com/Nameless-p1q8/Archstone/releases) [![License: GPL-2.0](https://img.shields.io/badge/license-GPL--2.0-blue.svg)](LICENSE) [![GPU: AMD Radeon](https://img.shields.io/badge/GPU-AMD%20Radeon-ED1C24.svg)](#tested-performance)

> **Notice:** Built **with the help of AI** on top of [FateController/Archstone](https://github.com/FateController/Archstone), aimed **primarily at AMD Radeon GPUs** and tested on **AMD hardware** (**RX 9070 XT 16 GB** + **Ryzen 7 7800X3D**, Windows 11, Adrenalin 26.12.1). NVIDIA and Intel GPUs are not tested here — NVIDIA users should use upstream [FateController/Archstone](https://github.com/FateController/Archstone).
>
> **No game files or proprietary AMD binaries are distributed.** You must provide your own legally obtained, decrypted copy of *Demon's Souls* (`01.007.000` recommended; `01.005.000` also supported).

---

## Screenshots

| 1440p Gameplay (Boletaria 1-1) | In-Game PC Settings (`F1`) |
| :---: | :---: |
| ![1440p Gameplay](docs/screenshots/gameplay-1440p.jpg) | ![In-Game F1 Menu](docs/screenshots/menu-f1.jpg) |

---

## What This Fork Adds for AMD

Everything from upstream **Archstone** (native Windows relinking, `F1` PC settings menu, VRAM texture tiers, controller/KB&M prompts, FPS overlay), plus:

- **AMD FSR 4.1.2 / FSR 3.1 Upscaling & FSR 4.0.2 Frame Generation (2x)** — Built against MIT headers from [AMD FidelityFX SDK v2.4.0](https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK) (`KYTY_FRAMEGEN_FSR=1`), with a 3-slot LRU context pool (no menu stalls), live `F1` sharpness slider, clamped frame-time delta, and version-independent HUD canvas masking (zero HUD ghosting). Includes [`Installer-AMD-FSR4.ps1`](lanceur/moteur/Installer-AMD-FSR4.ps1) to fetch AMD's official signed Vulkan DLLs into `amd/`.
- **AMD Black-Screen & Pipeline Cache Fixes** — Fixes the black 3D world after cutscenes on AMD FSR (`scePsmlMfsrGetDispatchMfsrPacket900` normalization + jitter guard) and runs offline shader precompilation as `DSRemake.exe` so `amdvlk64.dll` pipeline keys match at runtime (`0% → 80–91%+` hit rate).
- **Major Stutter & Freeze Fixes** *(backported from [DevList1454/KytyPS5](https://github.com/DevList1454/KytyPS5))* — `KYTY_FLAT_VOLUMES` (eliminates 3–16 s compute particle freezes on area entry), `KYTY_SHADER_RESERVE` (eliminates AMD shader VRAM allocation stalls), `KYTY_EMPTY_HANDED`, `KYTY_PAGE_PATIENCE`, `KYTY_TABLE_STORE_FORMATS`, `KYTY_LEVELS_CURRENT`, `KYTY_LAYERS_AT_ONCE`, and `KYTY_BDA_SPAN_CAP`.
- **`01.005.000` Game Version Parity** — `[dette-temps]` real frame-time fix (eliminates slow-motion movement), `[copie-jeu]` large-copy interception, `[ombres]` spot-shadow cadence, `game-menu` detection, and automatic FSR HUD detection.

---

## Tested Performance

Measured across a 12-minute gameplay session on **AMD Ryzen 7 7800X3D + AMD Radeon RX 9070 XT 16 GB** (Windows 11, 32 GB RAM, Adrenalin 26.12.1):

| Mode (2560×1440) | Native FPS (Median) | Displayed FPS (2x FG) | Notes |
| --- | --- | --- | --- |
| **AMD FSR 4.1.2** (`1704×960 → 2560×1440`) + **FSR 4.0.2 FG** | **~98 fps** (`p10 ~78`, `p90 ~122`) | **~190–200 fps** | `gpu_wait > 20 ms = 0` |

---

## Requirements & Setup

- **OS:** Windows 10/11 (64-bit) on an **NTFS** drive.
- **GPU:** **AMD Radeon GPU** with up-to-date Adrenalin Vulkan drivers (8–16 GB VRAM recommended; 4–6 GB minimum using Medium/Low textures).
- **RAM:** 32 GB recommended with Windows page file enabled (16 GB requires Medium/Low textures).
- **Game Copy:** Your own decrypted (`ELF` / fake-signed `SELF`) copy of *Demon's Souls* (`PPSA01340`–`PPSA01343`, **`01.007.000`** recommended or **`01.005.000`**).

### Installation
1. Download the latest ZIP from [Releases](https://github.com/Nameless-p1q8/Archstone/releases) and extract it to an **NTFS** drive.
2. *(Recommended for FSR 4 / 3.1 + Frame Gen)* Run `moteur\Installer-AMD-FSR4.ps1` to download AMD's official signed FidelityFX SDK 2.4 runtime DLLs into `amd/`.
3. Run `Archstone.exe` and select your decrypted game folder. Original game files are never modified and must stay in place.
4. Let shader preparation complete. (`01.007.000` precompiles specialized hints upfront via `complet.hints`; `01.005.000` precompiles static shaders offline and caches specialized variants automatically in `PlayedPipelines` on first visit.)
5. To enable AMD FSR Frame Generation, launch with `KYTY_FRAMEGEN_BACKEND=fsr`, `KYTY_FRAMEGEN=1`, `KYTY_FG_HUDLESS=1`.

> **Updating:** Extract a new release ZIP directly over your Archstone folder while the game and launcher are closed. Your converted game, saves, settings, shaders, and `amd/` DLLs are preserved.

---

## Notes & Bug Reports

- Updating your AMD Adrenalin driver may require re-running shader preparation.
- On `01.005.000`, entering a brand-new area can still compile a few specialized graphics shaders once (automatically cached afterward in `PlayedPipelines`).
- Built and tested exclusively on AMD Radeon GPUs on Windows.
- Found an AMD-specific bug? [Open an issue](https://github.com/Nameless-p1q8/Archstone/issues) with your CPU, AMD GPU, Adrenalin driver version, game version (`01.007.000` / `01.005.000`), and the matching `jeu-*.out` + `jeu-*.err` logs from `donnees/journaux/`.

To build from source, see [BUILD.md](BUILD.md).

---

## Credits & License

All foundational PC port, launcher, UI, and relinking work belongs to **[FateController/Archstone](https://github.com/FateController/Archstone)**, built on the **[AnyPS5](https://github.com/boykopovar/AnyPS5)** binary relinking/compatibility layer and the Vulkan graphics engine & shader recompiler from the PS5 emulators **[KytyPS5](https://github.com/chenxiao07/KytyPS5)**, **[DevList1454/KytyPS5](https://github.com/DevList1454/KytyPS5)**, and **InoriRus's [Kyty](LICENSES/Kyty-MIT.txt)**.

Licensed under **GPL-2.0** — see [LICENSE](LICENSE), [CREDITS.md](CREDITS.md), and [LICENSES/](LICENSES/INDEX.md) for complete attribution and third-party notices.

*Independent project — not affiliated with Sony Interactive Entertainment, Bluepoint Games, FromSoftware, or AMD.*
