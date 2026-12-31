#ifndef EMULATOR_SRC_GRAPHICS_HOST_GPU_RENDERER_SHADERRESERVE_H_
#define EMULATOR_SRC_GRAPHICS_HOST_GPU_RENDERER_SHADERRESERVE_H_

// KYTY_SHADER_RESERVE=<MiB> (0 off; with the weave 120): AMD's Windows driver takes its memory for shaders while the screen is dark.
// Ported from DevList1454/KytyPS5 (GPL-2.0, commits 80dfc2c4, c69dc68c, 6c1d613).

#include <chrono>
#include <filesystem>
#include <string>

namespace Libs::Graphics {
struct GraphicContext;
}

namespace Libs::Graphics::ShaderReserve {

void Start(GraphicContext& graphics, const std::filesystem::path& file, const std::string& signature);
void Stop();
void WorldLoads() noexcept;
void Made(std::chrono::steady_clock::time_point begun, bool made = true) noexcept;

} // namespace Libs::Graphics::ShaderReserve

#endif // EMULATOR_SRC_GRAPHICS_HOST_GPU_RENDERER_SHADERRESERVE_H_
