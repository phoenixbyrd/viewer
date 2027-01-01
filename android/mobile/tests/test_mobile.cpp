/**
 * Host tests for the Android mobile layout/touch/graphics modules.
 * No test framework dependency: build and run with any C++17 compiler, or
 * cross-compile for arm64-v8a with the NDK (compile-only check).
 * Exit code 0 = all checks passed.
 */
#include "../llmobilelayout.h"
#include "../llmobiletouch.h"
#include "../llmobilegraphics.h"

#include <cmath>
#include <cstdio>
#include <vector>

static int gFailures = 0;
static int gChecks = 0;
#define CHECK(cond) do { ++gChecks; if (!(cond)) { ++gFailures; \
    std::printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #cond); } } while (0)
#define CHECK_NEAR(a, b, eps) CHECK(std::fabs((a) - (b)) <= (eps))

using namespace LLMobile;

static bool hasEvent(const std::vector<Event>& ev, EventType t)
{
    for (const Event& e : ev) if (e.type == t) return true;
    return false;
}
static const Event* findEvent(const std::vector<Event>& ev, EventType t)
{
    for (const Event& e : ev) if (e.type == t) return &e;
    return nullptr;
}

static TouchController makeController()
{
    TouchController tc;
    // 412x915dp phone portrait-ish geometry, hand-placed like LayoutManager.
    Rect base{16, 700, 128, 128};
    Rect zone{0, 550, 206, 300};
    std::vector<ActionButton> buttons = {
        { ActionId::Jump, {340, 772, 56, 56}, true },
        { ActionId::FlyToggle, {340, 704, 56, 56}, true },
        { ActionId::SitStand, {340, 636, 56, 56}, false }, // hidden
    };
    std::vector<Rect> ui = { {0, 851, 412, 64} }; // bottom nav
    tc.setGeometry(base, zone, buttons, ui);
    return tc;
}

int main()
{
    // ---- Layout: compact portrait phone (412x915 dp, gesture bar) ----
    {
        LayoutManager lm;
        Insets in; in.top = 24; in.bottom = 20;
        Layout l = lm.compute(412, 915, in, 2.625f);
        CHECK(l.widthClass == WidthClass::Compact);
        CHECK(l.navMode == NavMode::BottomBar);
        CHECK(!l.landscape);
        CHECK(l.navArea.bottom() <= 915 - 20 + 0.01f);      // above gesture bar
        CHECK(l.joystickBase.inside(l.safeArea));
        CHECK(l.actionCluster.inside(l.safeArea));
        CHECK(!l.joystickBase.overlaps(l.actionCluster));   // thumbs don't collide
        CHECK(!l.joystickBase.overlaps(l.navArea));
        CHECK(l.sheet.width == 412);                        // full-width bottom sheet
        CHECK(l.sheet.bottom() <= l.safeArea.bottom() + 0.01f);
        CHECK(l.worldArea.width == l.safeArea.width);       // world not shrunk
    }
    // ---- Layout: landscape phone (915x412) uses rail, sheet is side panel ----
    {
        LayoutManager lm;
        Insets in; in.left = 28; in.bottom = 16; // cutout on the left
        Layout l = lm.compute(915, 412, in, 2.625f);
        CHECK(l.landscape);
        CHECK(l.navMode == NavMode::Rail);
        CHECK(l.navArea.x >= 28);                           // clear of cutout
        CHECK(l.joystickBase.x >= l.navArea.right());       // clear of rail
        CHECK(l.sheet.width >= 320 && l.sheet.width <= 480);
        CHECK(l.sheet.right() <= l.safeArea.right() + 0.01f);
        CHECK(l.joystickBase.inside(l.safeArea));
        CHECK(l.actionCluster.inside(l.safeArea));
        CHECK(!l.joystickBase.overlaps(l.actionCluster));
    }
    // ---- Layout: tablet expanded (1280x800) ----
    {
        LayoutManager lm;
        Layout l = lm.compute(1280, 800, Insets{}, 2.0f);
        CHECK(l.widthClass == WidthClass::Expanded);
        CHECK(l.navMode == NavMode::Rail);
        CHECK(l.sheet.width <= 480);
        CHECK(l.joystickBase.inside(l.safeArea));
    }
    // ---- Layout: foldable medium portrait (700x1000) uses rail ----
    {
        LayoutManager lm;
        Layout l = lm.compute(700, 1000, Insets{}, 2.0f);
        CHECK(l.widthClass == WidthClass::Medium);
        CHECK(l.navMode == NavMode::Rail);
        CHECK(l.sheet.width <= 480);
    }
    // ---- Layout: keyboard open keeps chat input above the IME ----
    {
        LayoutManager lm;
        Insets in; in.top = 24; in.bottom = 20; in.keyboard = 320;
        Layout l = lm.compute(412, 915, in, 2.625f);
        CHECK_NEAR(l.chatInput.bottom(), 915 - 320, 0.01f);
        CHECK(l.chatInput.height >= 48);                    // touch target floor
    }
    // ---- Layout: small phone (320x568) nothing leaves the safe area ----
    {
        LayoutManager lm;
        Insets in; in.top = 20; in.bottom = 16;
        Layout l = lm.compute(320, 568, in, 2.0f);
        CHECK(l.joystickBase.inside(l.safeArea));
        CHECK(l.actionCluster.inside(l.safeArea));
        CHECK(!l.joystickBase.overlaps(l.actionCluster));
    }
    CHECK_NEAR(LayoutManager::pxToDp(1080, 2.625f), 411.4f, 0.5f);

    // ---- Touch: joystick analog, dead zone, run band, release ----
    {
        TouchController tc = makeController();
        tc.pointerDown(1, 80, 764, 0);            // base center
        auto ev = tc.drainEvents();
        const Event* j = findEvent(ev, EventType::JoystickChanged);
        CHECK(j && std::fabs(j->x) < 0.01f && std::fabs(j->y) < 0.01f);
        tc.pointerMove(1, 80, 764 - 32, 50);      // half radius forward
        ev = tc.drainEvents();
        j = findEvent(ev, EventType::JoystickChanged);
        CHECK(j && j->y > 0.3f && j->y < 0.6f && !j->run);
        tc.pointerMove(1, 80 + 64, 764 - 64, 100); // diagonal, clamped
        ev = tc.drainEvents();
        j = findEvent(ev, EventType::JoystickChanged);
        CHECK(j && std::hypot(j->x, j->y) <= 1.001f && j->run);
        tc.pointerUp(1, 144, 700, 150);
        ev = tc.drainEvents();
        CHECK(hasEvent(ev, EventType::JoystickReleased));
        CHECK(!tc.joystickActive());
    }
    // ---- Touch: floating joystick + cancel stops movement ----
    {
        TouchController tc = makeController();
        tc.pointerDown(7, 60, 640, 0);            // in zone, not in base
        CHECK(tc.joystickActive());
        tc.pointerMove(7, 60, 590, 50);
        auto ev = tc.drainEvents();
        const Event* j = ev.empty() ? nullptr : &ev.back(); // latest sample
        CHECK(j && j->type == EventType::JoystickChanged && j->y > 0.5f);
        tc.pointerCancel(7, 100);
        ev = tc.drainEvents();
        CHECK(hasEvent(ev, EventType::JoystickReleased));
        CHECK(!hasEvent(ev, EventType::Tap));
    }
    // ---- Touch: camera drag, tap, long-press ----
    {
        TouchController tc = makeController();
        tc.pointerDown(1, 206, 300, 0);
        tc.pointerMove(1, 256, 290, 50);
        auto ev = tc.drainEvents();
        const Event* d = findEvent(ev, EventType::CameraDrag);
        CHECK(d && d->dx > 0);
        tc.pointerUp(1, 256, 290, 100);
        ev = tc.drainEvents();
        CHECK(!hasEvent(ev, EventType::Tap));     // drag is not a tap

        tc.pointerDown(2, 206, 300, 1000);
        tc.pointerUp(2, 208, 302, 1150);
        ev = tc.drainEvents();
        CHECK(hasEvent(ev, EventType::Tap));

        tc.pointerDown(3, 206, 300, 2000);
        tc.poll(2600);
        ev = tc.drainEvents();
        CHECK(hasEvent(ev, EventType::LongPress));
        tc.pointerUp(3, 206, 300, 2700);
        ev = tc.drainEvents();
        CHECK(!hasEvent(ev, EventType::Tap));     // long-press is not a tap
    }
    // ---- Touch: multitouch — joystick + camera + button simultaneously ----
    {
        TouchController tc = makeController();
        tc.pointerDown(1, 80, 764, 0);            // joystick thumb
        tc.pointerDown(2, 206, 300, 10);          // camera thumb
        tc.pointerDown(3, 368, 800, 20);          // jump button finger
        tc.pointerMove(1, 80, 720, 50);
        tc.pointerMove(2, 246, 300, 50);
        auto ev = tc.drainEvents();
        CHECK(hasEvent(ev, EventType::JoystickChanged));
        CHECK(hasEvent(ev, EventType::CameraDrag));
        CHECK(hasEvent(ev, EventType::ActionDown));
        tc.pointerUp(3, 368, 800, 80);
        tc.pointerUp(2, 246, 300, 90);
        tc.pointerUp(1, 80, 720, 100);
        ev = tc.drainEvents();
        CHECK(hasEvent(ev, EventType::ActionUp));
        CHECK(hasEvent(ev, EventType::JoystickReleased));
        CHECK(!hasEvent(ev, EventType::Tap));
    }
    // ---- Touch: pinch zoom, no tap on release, no camera jump ----
    {
        TouchController tc = makeController();
        tc.pointerDown(1, 160, 300, 0);
        tc.pointerDown(2, 260, 300, 10);          // pinch starts (100dp apart)
        tc.pointerMove(2, 310, 300, 50);          // spread to 150dp
        auto ev = tc.drainEvents();
        const Event* pz = findEvent(ev, EventType::PinchZoom);
        CHECK(pz && pz->scale > 1.4f && pz->scale < 1.6f);
        CHECK(!hasEvent(ev, EventType::CameraDrag));
        tc.pointerUp(2, 310, 300, 100);
        ev = tc.drainEvents();
        CHECK(!hasEvent(ev, EventType::Tap));
        tc.pointerMove(1, 165, 300, 150);         // remaining finger, small move
        ev = tc.drainEvents();
        const Event* d = findEvent(ev, EventType::CameraDrag);
        CHECK(!d || std::fabs(d->dx) <= 5.01f);   // re-anchored, no jump
        tc.pointerUp(1, 165, 300, 200);
        ev = tc.drainEvents();
        CHECK(!hasEvent(ev, EventType::Tap));     // pinch finger never taps
    }
    // ---- Touch: UI and hidden buttons claim / don't claim correctly ----
    {
        TouchController tc = makeController();
        tc.pointerDown(1, 206, 880, 0);           // bottom nav
        tc.pointerMove(1, 256, 880, 50);
        tc.pointerUp(1, 256, 880, 100);
        auto ev = tc.drainEvents();
        CHECK(ev.empty());                        // UI touch: no world input

        tc.pointerDown(2, 368, 664, 200);         // hidden SitStand button
        tc.pointerUp(2, 368, 664, 300);
        ev = tc.drainEvents();
        CHECK(!hasEvent(ev, EventType::ActionDown)); // hidden = not a control
    }
    // ---- Touch: cancelAll releases everything (backgrounding) ----
    {
        TouchController tc = makeController();
        tc.pointerDown(1, 80, 764, 0);
        tc.pointerDown(2, 206, 300, 0);
        tc.drainEvents();
        tc.cancelAll(100);
        auto ev = tc.drainEvents();
        CHECK(hasEvent(ev, EventType::JoystickReleased));
        CHECK(!tc.joystickActive());
    }

    // ---- Graphics presets are monotonic and sane ----
    {
        auto bs = presetSettings(GraphicsPreset::BatterySaver);
        auto bal = presetSettings(GraphicsPreset::Balanced);
        auto ultra = presetSettings(GraphicsPreset::Ultra);
        CHECK(bs.drawDistanceM < bal.drawDistanceM);
        CHECK(bal.drawDistanceM < ultra.drawDistanceM);
        CHECK(bs.frameRateCap == 30);
        CHECK(ultra.renderScale == 1.0f);
        CHECK(recommendPreset(2048, 0) == GraphicsPreset::Low);
        CHECK(recommendPreset(8192, 3) == GraphicsPreset::High); // Ultra opt-in
    }

    std::printf("%d checks, %d failures\n", gChecks, gFailures);
    return gFailures == 0 ? 0 : 1;
}
