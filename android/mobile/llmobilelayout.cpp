/**
 * @file llmobilelayout.cpp
 * @brief Responsive layout rules. See llmobilelayout.h.
 */
#include "llmobilelayout.h"

#include <algorithm>

namespace LLMobile
{

WidthClass LayoutManager::classify(float widthDp)
{
    if (widthDp < 600.f) return WidthClass::Compact;
    if (widthDp < 840.f) return WidthClass::Medium;
    return WidthClass::Expanded;
}

Layout LayoutManager::compute(float viewportWidthDp, float viewportHeightDp,
                              const Insets& insets, float density,
                              float sheetFraction) const
{
    Layout out;
    const float scale = std::clamp(mConfig.uiScale, 0.8f, 1.4f);
    const float margin = mConfig.margin * scale;
    const float spacing = mConfig.spacing * scale;

    out.density = density > 0.f ? density : 1.f;
    out.landscape = viewportWidthDp > viewportHeightDp;
    out.widthClass = classify(viewportWidthDp);

    // Safe area: never place controls under a cutout or the gesture bar.
    out.safeArea.x = insets.left;
    out.safeArea.y = insets.top;
    out.safeArea.width = std::max(0.f, viewportWidthDp - insets.left - insets.right);
    out.safeArea.height = std::max(0.f, viewportHeightDp - insets.top - insets.bottom);

    // The 3D world gets the whole safe area; navigation and controls are
    // overlays, so opening a panel never resizes/reflows the world view.
    out.worldArea = out.safeArea;

    // Navigation: bottom bar only for compact portrait. Landscape phones
    // and anything medium+ get a slim rail so world height is preserved.
    out.navMode = (!out.landscape && out.widthClass == WidthClass::Compact)
                      ? NavMode::BottomBar
                      : NavMode::Rail;
    if (out.navMode == NavMode::BottomBar)
    {
        const float h = mConfig.navBarHeight * scale;
        out.navArea = { out.safeArea.x, out.safeArea.bottom() - h,
                        out.safeArea.width, h };
    }
    else
    {
        const float w = mConfig.railWidth * scale;
        out.navArea = { out.safeArea.x, out.safeArea.y, w, out.safeArea.height };
    }

    // Content column starts after the rail (if any).
    const float contentLeft = (out.navMode == NavMode::Rail)
                                  ? out.navArea.right()
                                  : out.safeArea.x;
    const float contentBottom = (out.navMode == NavMode::BottomBar)
                                    ? out.navArea.y
                                    : out.safeArea.bottom();

    // Fixed joystick base: lower-left of the content area, above the
    // bottom bar, inside the safe area.
    const float joy = mConfig.joystickDiameter * scale;
    out.joystickBase = { contentLeft + margin,
                         contentBottom - margin - joy, joy, joy };

    // Action cluster: right edge, vertically stacked buttons anchored to
    // the same baseline as the joystick. Height fits 4 buttons; callers
    // show only contextually relevant ones inside this box.
    const float btn = mConfig.actionButton * scale;
    const float clusterH = btn * 4.f + spacing * 3.f;
    out.actionCluster = { out.safeArea.right() - margin - btn,
                          contentBottom - margin - clusterH, btn, clusterH };

    // Modal sheet: bottom sheet on compact portrait; bounded right-side
    // panel in landscape or on medium/expanded widths so the world stays
    // visible beside it.
    if (!out.landscape && out.widthClass == WidthClass::Compact)
    {
        const float frac = std::clamp(sheetFraction, 0.35f, 0.92f);
        const float h = out.safeArea.height * frac;
        out.sheet = { out.safeArea.x, out.safeArea.bottom() - h,
                      out.safeArea.width, h };
    }
    else
    {
        const float w = std::clamp(out.safeArea.width * 0.42f, 320.f, 480.f);
        out.sheet = { out.safeArea.right() - w, out.safeArea.y,
                      w, out.safeArea.height };
    }

    // Chat input row: pinned directly above the IME (or above the bottom
    // bar when the keyboard is closed) so it is never covered.
    const float inputH = std::max(48.f, mConfig.touchTarget * scale);
    const float keyboardTop = viewportHeightDp - insets.keyboard;
    float inputBottom = std::min(contentBottom, keyboardTop);
    if (insets.keyboard > 0.f)
    {
        inputBottom = keyboardTop; // sit flush on the keyboard
    }
    out.chatInput = { contentLeft + margin, inputBottom - inputH,
                      std::max(0.f, out.safeArea.right() - contentLeft - margin * 2.f),
                      inputH };

    return out;
}

} // namespace LLMobile
