/**
 * @file llmobilegraphics.cpp
 * @brief See llmobilegraphics.h. Values are starting points for phone
 *        GPUs, to be tuned on real hardware; they are not phone-verified.
 */
#include "llmobilegraphics.h"

namespace LLMobile
{

GraphicsSettings presetSettings(GraphicsPreset preset)
{
    switch (preset)
    {
    case GraphicsPreset::BatterySaver:
        return { 64.f, 20000, 4, 0, 0, false, 0, 0, false, 30, 0.66f };
    case GraphicsPreset::Low:
        return { 96.f, 50000, 6, 0, 0, false, 2, 0, false, 30, 0.75f };
    case GraphicsPreset::Balanced:
        return { 128.f, 100000, 10, 1, 1, true, 4, 256, false, 60, 0.85f };
    case GraphicsPreset::High:
        return { 192.f, 200000, 16, 2, 2, true, 8, 512, true, 60, 1.0f };
    case GraphicsPreset::Ultra:
        return { 256.f, 350000, 24, 2, 3, true, 16, 1024, true, 0, 1.0f };
    }
    return presetSettings(GraphicsPreset::Balanced);
}

GraphicsPreset recommendPreset(int totalRamMb, int gpuTier)
{
    if (totalRamMb < 3000 || gpuTier <= 0) return GraphicsPreset::Low;
    if (totalRamMb < 6000 || gpuTier == 1) return GraphicsPreset::Balanced;
    if (gpuTier == 2) return GraphicsPreset::High;
    return GraphicsPreset::High; // Ultra is opt-in, never a first-run default
}

const char* presetName(GraphicsPreset preset)
{
    switch (preset)
    {
    case GraphicsPreset::BatterySaver: return "Battery Saver";
    case GraphicsPreset::Low: return "Low";
    case GraphicsPreset::Balanced: return "Balanced";
    case GraphicsPreset::High: return "High";
    case GraphicsPreset::Ultra: return "Ultra";
    }
    return "Balanced";
}

} // namespace LLMobile
