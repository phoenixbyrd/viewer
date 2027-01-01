/**
 * @file llmobilelayout.h
 * @brief Centralized responsive layout manager for the Android mobile UI.
 *
 * All dimensions are density-independent pixels (dp). The platform layer
 * converts the Android surface size and system insets to dp once, and every
 * mobile panel asks this manager for its geometry instead of hardcoding
 * positions. This module is deliberately free of viewer/Android headers so
 * it can be unit-tested on the host and cross-compiled for arm64-v8a today;
 * integration binds its output rects to LLView geometry (see
 * android/docs/MOBILE_UI_DESIGN.md).
 */
#ifndef LL_LLMOBILELAYOUT_H
#define LL_LLMOBILELAYOUT_H

namespace LLMobile
{

struct Rect
{
    float x = 0.f;      // left, dp, origin top-left
    float y = 0.f;      // top, dp
    float width = 0.f;
    float height = 0.f;

    float right() const { return x + width; }
    float bottom() const { return y + height; }
    bool contains(float px, float py) const
    {
        return px >= x && px < right() && py >= y && py < bottom();
    }
    bool overlaps(const Rect& other) const
    {
        return x < other.right() && other.x < right()
            && y < other.bottom() && other.y < bottom();
    }
    bool inside(const Rect& outer) const
    {
        return x >= outer.x && y >= outer.y
            && right() <= outer.right() && bottom() <= outer.bottom();
    }
};

struct Insets
{
    float left = 0.f;    // display cutout / gesture areas, dp
    float top = 0.f;     // status bar
    float right = 0.f;
    float bottom = 0.f;  // gesture navigation bar
    float keyboard = 0.f; // IME height when open, else 0
};

enum class WidthClass
{
    Compact,   // phones portrait        (< 600 dp)
    Medium,    // large phones / foldables / small tablets (600-839 dp)
    Expanded   // tablets / desktop-like (>= 840 dp)
};

enum class NavMode
{
    BottomBar, // compact portrait: 5 destinations along the bottom
    Rail       // landscape or medium+: slim left rail, preserves world height
};

struct LayoutConfig
{
    float margin = 16.f;          // comfortable panel margin, dp
    float spacing = 12.f;         // consistent internal spacing, dp
    float touchTarget = 52.f;     // primary touch target, dp (48-56 range)
    float navBarHeight = 64.f;    // bottom navigation height, dp
    float railWidth = 72.f;       // navigation rail width, dp
    float joystickDiameter = 128.f;
    float actionButton = 56.f;    // frequently used control, dp (52-60)
    float uiScale = 1.f;          // user UI scaling preference
};

struct Layout
{
    Rect safeArea;        // viewport minus system insets (keyboard excluded)
    Rect worldArea;       // area the 3D view should occupy (full safe area;
                          // nav/controls overlay it, world is never shrunk
                          // by a permanent toolbar)
    Rect navArea;         // bottom bar or rail
    Rect joystickBase;    // fixed-mode joystick base
    Rect actionCluster;   // bounding box of the right-side action buttons
    Rect sheet;           // modal sheet (chat/inventory/people/settings)
    Rect chatInput;       // chat entry row, always above the keyboard
    WidthClass widthClass = WidthClass::Compact;
    NavMode navMode = NavMode::BottomBar;
    bool landscape = false;
    float density = 1.f;  // px per dp of the surface this was computed for
};

class LayoutManager
{
public:
    explicit LayoutManager(LayoutConfig config = LayoutConfig{})
        : mConfig(config) {}

    void setConfig(const LayoutConfig& config) { mConfig = config; }
    const LayoutConfig& config() const { return mConfig; }

    // viewportWidthDp/HeightDp: full surface size in dp.
    // density: px per dp (only carried through for the renderer).
    // sheetFraction: desired sheet height as a fraction of safe height in
    // portrait (clamped); in landscape/expanded the sheet becomes a
    // right-side panel of bounded width instead.
    Layout compute(float viewportWidthDp, float viewportHeightDp,
                   const Insets& insets, float density = 1.f,
                   float sheetFraction = 0.72f) const;

    static WidthClass classify(float widthDp);
    // Convert a physical pixel size + density to dp.
    static float pxToDp(float px, float density)
    {
        return density > 0.f ? px / density : px;
    }

private:
    LayoutConfig mConfig;
};

} // namespace LLMobile

#endif // LL_LLMOBILELAYOUT_H
