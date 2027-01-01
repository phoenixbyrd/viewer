/**
 * @file llmobiletouch.h
 * @brief Multitouch control system: virtual joystick, camera drag/pinch,
 *        tap / long-press selection, contextual action buttons.
 *
 * Pointer ownership is decided once, at finger-down, and kept for the whole
 * sequence: a touch that starts on the joystick, an action button, or any
 * UI rect can never turn into camera movement, and a pinch can never emit a
 * tap on release. Output is a queue of semantic events; the integration
 * layer maps them onto the viewer's existing APIs (documented in
 * android/docs/MOBILE_UI_DESIGN.md):
 *
 *   JoystickChanged -> LLViewerJoystick::agentPush/agentSlide (analog F32),
 *                      LLAgent::setRunning/clearRunning for the run band
 *   CameraDrag      -> LLAgentCamera orbit / mouselook yaw+pitch path
 *   PinchZoom       -> LLAgentCamera::cameraZoomIn(factor) /
 *                      setCameraZoomFraction
 *   Tap / LongPress -> LLViewerWindow picking (LLToolObjPicker) at the
 *                      point, then contextual menu; server permissions are
 *                      untouched
 *   Action          -> LLAgent::toggleFlying / sitDown / standUp /
 *                      LLViewerJoystick::agentJump / resetCamera, etc.
 *
 * Coordinates are dp, origin top-left. Time is monotonic milliseconds.
 * No viewer/Android headers: host-testable and arm64-cross-compilable.
 */
#ifndef LL_LLMOBILETOUCH_H
#define LL_LLMOBILETOUCH_H

#include "llmobilelayout.h"

#include <cstdint>
#include <map>
#include <vector>

namespace LLMobile
{

enum class ActionId
{
    Jump,
    RunToggle,
    SitStand,
    FlyToggle,
    Interact,
    CameraReset
};

struct ActionButton
{
    ActionId id;
    Rect rect;
    bool visible = true; // contextual: hidden buttons claim no touches
};

enum class EventType
{
    JoystickChanged, // x = strafe [-1,1], y = forward [-1,1], run flag
    JoystickReleased,
    CameraDrag,      // dx, dy in dp since last event
    PinchZoom,       // scale factor relative to previous pinch distance
    Tap,             // x, y
    LongPress,       // x, y
    ActionDown,      // action id
    ActionUp         // action id
};

struct Event
{
    EventType type;
    float x = 0.f;
    float y = 0.f;
    float dx = 0.f;
    float dy = 0.f;
    float scale = 1.f;
    bool run = false;
    ActionId action = ActionId::Jump;
};

struct TouchConfig
{
    float deadZone = 0.12f;        // fraction of joystick radius
    float runThreshold = 0.92f;    // magnitude at/above which avatar runs
    float joystickSensitivity = 1.f;
    float cameraSensitivity = 1.f; // multiplier on drag deltas
    bool invertCameraY = false;
    bool floatingJoystick = true;  // base appears where the thumb lands
    float tapMaxMoveDp = 10.f;
    int64_t tapMaxMs = 300;
    int64_t longPressMs = 500;
};

class TouchController
{
public:
    explicit TouchController(TouchConfig config = TouchConfig{})
        : mConfig(config) {}

    void setConfig(const TouchConfig& config) { mConfig = config; }

    // Geometry from LayoutManager. uiRects are panels/nav/etc. that claim
    // their own touches. joystickZone is where a floating joystick may
    // start (lower-left content area); joystickBase is the fixed base.
    void setGeometry(Rect joystickBase, Rect joystickZone,
                     std::vector<ActionButton> buttons,
                     std::vector<Rect> uiRects);

    void pointerDown(int32_t id, float x, float y, int64_t timeMs);
    void pointerMove(int32_t id, float x, float y, int64_t timeMs);
    void pointerUp(int32_t id, float x, float y, int64_t timeMs);
    void pointerCancel(int32_t id, int64_t timeMs);
    void cancelAll(int64_t timeMs);
    // Call once per frame so long-press fires while the finger is held.
    void poll(int64_t timeMs);

    std::vector<Event> drainEvents();

    // Current joystick state (for rendering the knob).
    bool joystickActive() const { return mJoystickId >= 0; }
    Rect joystickBaseRect() const { return mActiveBase; }
    float joystickKnobX() const { return mKnobX; }
    float joystickKnobY() const { return mKnobY; }

private:
    enum class Owner { Joystick, Camera, Action, UI, Ignored };
    struct Pointer
    {
        Owner owner = Owner::Ignored;
        float startX = 0.f, startY = 0.f;
        float lastX = 0.f, lastY = 0.f;
        int64_t startMs = 0;
        bool longPressFired = false;
        bool movedBeyondTap = false;
        ActionId action = ActionId::Jump;
    };

    void emitJoystick(float x, float y);
    void endJoystick();
    float pinchDistance() const;

    TouchConfig mConfig;
    Rect mFixedBase;
    Rect mJoystickZone;
    std::vector<ActionButton> mButtons;
    std::vector<Rect> mUiRects;

    std::map<int32_t, Pointer> mPointers;
    std::vector<Event> mEvents;

    int32_t mJoystickId = -1;
    Rect mActiveBase;
    float mKnobX = 0.f, mKnobY = 0.f;

    // Pinch state: two camera pointers.
    bool mPinching = false;
    float mLastPinchDist = 0.f;
};

} // namespace LLMobile

#endif // LL_LLMOBILETOUCH_H
