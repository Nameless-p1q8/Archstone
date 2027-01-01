# Archstone Credits

Fate leads the Archstone project and its PC port.

Archstone is an unofficial Windows port based on **AnyPS5** and **KytyPS5**, built on the original **Kyty** project.

## Core Foundations

- **[AnyPS5](https://github.com/boykopovar/AnyPS5)** (AnyKyty branch) — binary relinking port foundation, PS5 compatibility layer, and engine integration.
- **[KytyPS5](https://github.com/chenxiao07/KytyPS5)** by **chenxiao07** and contributors, including **DevList1454** (`KytyPS5-DSW` build `v20261221`, commit `342b776c619771e1db5b3a21e6186b3709e94668`) — Vulkan graphics engine and shader tools.
- **InoriRus** — original **Kyty** codebase distributed under the [MIT License](LICENSES/Kyty-MIT.txt).

## Additional Open-Source Contributions

- **Xarishark** — GitHub Actions CI and automated release packaging (PR #14).
- **[todojuegos67-bot/KytyPS5](https://github.com/todojuegos67-bot/KytyPS5)** — free-block reuse in memory management.
- **Fyzenon** (`rwwo8/yotei-port`) — GPU transfer saturation fix.
- **danzig666** — `far-ps5pkg` package reader.
- **[shadPS4](https://github.com/shadps4-emu/shadPS4)** — compatibility components inherited via AnyPS5.
- **IFreemz**, **bbport**, and **KytyPS5** contributors — DLSS/NGX bridge header interface.
- **AMD / SDK 9.00 (`01.005.000`) & RX 9000 / FSR 4 fork fixes** (`Nameless-p1q8/Archstone`, built on **FateController/Archstone**, **chenxiao07/KytyPS5**, **DevList1454/KytyPS5**, and **GPUOpen-LibrariesAndSDKs/FidelityFX-SDK** `v2.4.0`):
  - SDK 9.00 `scePsmlMfsrGetDispatchMfsrPacket900` parameter normalization (fixes AMD FSR 3/4 black 3D world after cutscenes caused by shifted jitter/motionScale offsets) and defensive FSR jitter bounds guard.
  - Full `01.005.000` runtime parity: installer/launcher support, `TimeStepAtLoad` (`[dette-temps]` real frame time fix eliminating slow-motion movement after >120 FPS menus), `CopieJeu` (`[copie-jeu]` `libc.prx` large-copy interception eliminating tens of thousands of page faults/sec), and `OmbresLampes` (`[ombres]` spot-shadow cadence optimization).
  - AMD FidelityFX SDK 2.4 (`KYTY_FRAMEGEN_FSR=1`) integration using MIT API headers from **[GPUOpen-LibrariesAndSDKs/FidelityFX-SDK](https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK)** `v2.4.0`, enabling **AMD FSR 4.1.2 AI Upscaling** (RX 9000) / **FSR 3.1** and **AMD FSR 4 / 3.1 Frame Generation** (`KYTY_FRAMEGEN_BACKEND=fsr` with `KYTY_FG_HUDLESS=1`) when AMD's official signed Vulkan runtime DLLs are installed in `amd/` (via `lanceur/moteur/Installer-AMD-FSR4.ps1`).
  - Stutter and lock-contention upgrades backported from **[DevList1454/KytyPS5](https://github.com/DevList1454/KytyPS5)** (`v20261221` -> `v20261231`, GPL-2.0):
    - `KYTY_SHADER_RESERVE` (`80dfc2c4`, `c69dc68c`, `6c1d613`) — pre-reserves AMD Windows shader VRAM blocks while the screen is dark, eliminating 25–69 ms `amdvlk64.dll` mid-frame allocation freezes.
    - `KYTY_EMPTY_HANDED` (`b7269b1e`, `d130178`) — write faults release locks before yielding CPU, cutting GPU-thread lock waits from ~31 ms to ~0.04 ms.
    - `KYTY_PAGE_PATIENCE` (`c6c40a68`) — 200 µs spin patience on page-region locks, eliminating Windows thread-switch lock convoys.
    - `KYTY_TABLE_STORE_FORMATS` (`cefe097d`, `a8f27993`) — teaches shader pairs encountered with multiple vertex formats to stay on the fast table path instead of falling back every frame.
    - `KYTY_LEVELS_CURRENT` (`025d5dd`, `e061151`, `4c8d9ff`, `7dd0c49`) — caches clean mip levels on streaming textures so weave workers and draws avoid redundant dirty-range checks.
    - `KYTY_LAYERS_AT_ONCE` (`8ef0a6c`) — batches multi-layer format-conversion image copies instead of copying one layer at a time with per-layer barriers.
    - `KYTY_BDA_SPAN_CAP` (`63960b1`) — raises BDA incremental span cap with weave and bounds disjoint windows, avoiding full address-space rebuild spikes on area entry.
    - `KYTY_FLAT_VOLUMES` (`edafb4d`, `ce1dae0`, `ee42ddf`, `6c0e474`, `e81640e`, `4eecc25`) — presents small 2D placeholder textures bound to 3D volume slots as 1-slice 3D volumes during level streaming, eliminating 3–16 s synchronous `CreateComputePipeline` particle shader re-specialization freezes on area entry.
    - `KYTY_SPARE_BLOCK` (`85c62b1`, `646eec7`, `04956f5`, `f6c3763`, `2420e17`, `48025c4`) — keeps spare device-local VMA memory blocks ready on a background thread and recycles freed blocks, eliminating 5–17 ms AMD Windows `vkAllocateMemory` / `vkFreeMemory` GPU-thread hitches.
  - AMD Windows performance & freeze fixes: enabled `VK_PIPELINE_CREATE_DISABLE_OPTIMIZATION_BIT` fast-first pipeline build (`PipelineBuild::Fast` + background optimization) on AMD proprietary Vulkan drivers (`vk::DriverId::eAmdProprietary`) to prevent multi-second synchronous LLPC compute shader compile freezes; eliminated redundant 1440p backbuffer copy and `loadOp=eLoad` in `RecordHudless`, downsampled FSR UI alpha mask to 540p, and bounded `fsr_hud_mask.frag` inpainting taps by ~9× (`48` max vs `448` max) so HUD masking adds negligible GPU/present-queue cost.
  - FSR 4 / Frame Generation & `01.005.000` polish fixes: 3-slot LRU context pool in `FsrRuntimeUpscaler` (prevents menu `vkDeviceWaitIdle` thrashing when secondary 3D preview views alternate), live F1 sharpness slider support for AMD FSR 4.1.2, clamped `frameTimeDelta` (prevents post-load exposure flashes), live output dimensions wired into `DemonsSoulsHdOutput` plus version-independent composite-draw FSR HUD canvas discovery (enables zero-ghosting FSR 4.0.2 HUD masking on `01.005.000` and any patch without hardcoded `01.007.000` UI shader hashes), and `01.005.000` `game-menu` detection in `SceneGuardAtLoad`.
  - AMD Windows offline shader precompilation fixes (running the precompiler as `DSRemake.exe` following upstream `chenxiao07/KytyPS5`'s `made-as-kyty_emulator` pattern so `amdvlk64.dll` generates matching `vkGetPipelineKeyKHR` keys, disabling NVIDIA-only shard-cap splitting on AMD, cross-shard `plan.bin` deduplication, `01.005.000` offline seed precompilation, and periodic `PlayedPipelines` saving).

## Licenses & Third-Party Components

- Archstone is distributed under the [GNU General Public License v2.0](LICENSE).
- Verbatim license texts and notices for bundled and linked third-party libraries — including **Kyty** (MIT), **mimalloc** (MIT), **AMD FidelityFX SDK** (MIT), **FFmpeg** (LGPL-2.1+), **libjpeg-turbo / IJG**, **SDL2**, **VMA**, **fmt**, **Tracy**, **xxHash**, **zstd**, **Zydis**, and others — are included in [`LICENSES/`](LICENSES/INDEX.md).
- **FFmpeg** is built under LGPL-2.1+ from `KytyPS5/ext-ffmpeg-core` (`9ac4cfd195f1`, see `LICENSES/FFmpeg-SOURCE.txt`).

All rights to *Demon's Souls* and its game content belong to their respective owners.
