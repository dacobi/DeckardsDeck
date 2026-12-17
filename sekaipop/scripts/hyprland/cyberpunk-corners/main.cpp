#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/render/Renderer.hpp>

#include <cstdlib>
#include <filesystem>
#include <stdexcept>
#include <string>

static HANDLE PHANDLE = nullptr;

static std::string resolveShaderDir() {
    if (const char* envDir = std::getenv("CYBERPUNK_CORNERS_SHADER_DIR"); envDir && *envDir)
        return std::string{envDir};
    if (const char* xdgData = std::getenv("XDG_DATA_HOME"); xdgData && *xdgData)
        return std::string{xdgData} + "/sekaipop/hypr-shaders/cyberpunk-cut";
    if (const char* home = std::getenv("HOME"); home && *home)
        return std::string{home} + "/.local/share/sekaipop/hypr-shaders/cyberpunk-cut";
    return {};
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    PHANDLE = handle;

    const std::string serverHash = __hyprland_api_get_hash();
    const std::string clientHash = __hyprland_api_get_client_hash();
    if (serverHash != clientHash)
        throw std::runtime_error("[cyberpunk-corners] Hyprland ABI version mismatch");

    const std::string shaderDir = resolveShaderDir();
    if (shaderDir.empty() || !std::filesystem::is_directory(shaderDir))
        throw std::runtime_error("[cyberpunk-corners] Shader directory not found: " + shaderDir);

    if (!g_pHyprRenderer || !g_pHyprRenderer->reloadShaders(shaderDir))
        throw std::runtime_error("[cyberpunk-corners] Failed to reload shaders from: " + shaderDir);

    return {"cyberpunk-corners", "Asymmetric Cyberpunk Cut corners (radius 0 on TL/BR, 45-deg cut on TR/BL)", "DeckardsDeck", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    if (g_pHyprRenderer)
        g_pHyprRenderer->reloadShaders("");
}
