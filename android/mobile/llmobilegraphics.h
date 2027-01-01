/**
 * @file llmobilegraphics.h
 * @brief Mobile graphics presets mapped onto existing viewer settings.
 *
 * Every field names the real setting it drives in
 * indra/newview/app_settings/settings.xml (verified against the tree), so
 * applying a preset is a settings write, not a parallel quality system.
 * Presets never silently disable a feature class: each value is explicit
 * and user-overridable in mobile settings after a preset is chosen.
 */
#ifndef LL_LLMOBILEGRAPHICS_H
#define LL_LLMOBILEGRAPHICS_H

namespace LLMobile
{

enum class GraphicsPreset
{
    BatterySaver,
    Low,
    Balanced,
    High,
    Ultra
};

struct GraphicsSettings
{
    float drawDistanceM;        // RenderFarClip
    int   avatarMaxComplexity;  // RenderAvatarMaxComplexity
    int   avatarMaxNonImpostors;// RenderAvatarMaxNonImpostors
    int   shadowDetail;         // RenderShadowDetail (0 = off)
    int   reflectionDetail;     // RenderReflectionDetail
    bool  reflectionsEnabled;   // RenderReflectionsEnabled
    int   anisotropicLevel;     // RenderAnisotropicLevel (0 = off)
    int   waterRefResolution;   // RenderWaterRefResolution
    bool  ssao;                 // RenderDeferredSSAO
    int   frameRateCap;         // mobile frame pacing cap (0 = display)
    float renderScale;          // fraction of native resolution to render
};

GraphicsSettings presetSettings(GraphicsPreset preset);

// Pick a starting preset from coarse device capability. The user can
// always override; this only chooses the first-run default.
GraphicsPreset recommendPreset(int totalRamMb, int gpuTier /*0 low..3 flagship*/);

const char* presetName(GraphicsPreset preset);

} // namespace LLMobile

#endif // LL_LLMOBILEGRAPHICS_H
