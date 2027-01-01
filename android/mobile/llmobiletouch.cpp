/**
 * @file llmobiletouch.cpp
 * @brief Multitouch ownership + gesture recognition. See llmobiletouch.h.
 */
#include "llmobiletouch.h"

#include <algorithm>
#include <cmath>

namespace LLMobile
{

void TouchController::setGeometry(Rect joystickBase, Rect joystickZone,
                                  std::vector<ActionButton> buttons,
                                  std::vector<Rect> uiRects)
{
    mFixedBase = joystickBase;
    mJoystickZone = joystickZone;
    mButtons = std::move(buttons);
    mUiRects = std::move(uiRects);
    if (mJoystickId < 0)
    {
        mActiveBase = mFixedBase;
        mKnobX = mFixedBase.x + mFixedBase.width * 0.5f;
        mKnobY = mFixedBase.y + mFixedBase.height * 0.5f;
    }
}

void TouchController::pointerDown(int32_t id, float x, float y, int64_t timeMs)
{
    Pointer p;
    p.startX = p.lastX = x;
    p.startY = p.lastY = y;
    p.startMs = timeMs;

    // 1. Visible action buttons claim their touches first.
    for (const ActionButton& b : mButtons)
    {
        if (b.visible && b.rect.contains(x, y))
        {
            p.owner = Owner::Action;
            p.action = b.id;
            mPointers[id] = p;
            Event e; e.type = EventType::ActionDown; e.action = b.id;
            e.x = x; e.y = y;
            mEvents.push_back(e);
            return;
        }
    }
    // 2. UI panels/nav claim theirs; they never move the camera.
    for (const Rect& r : mUiRects)
    {
        if (r.contains(x, y))
        {
            p.owner = Owner::UI;
            mPointers[id] = p;
            return;
        }
    }
    // 3. Joystick: fixed base, or floating anywhere in the joystick zone.
    const bool inBase = mFixedBase.contains(x, y);
    const bool inZone = mConfig.floatingJoystick && mJoystickZone.contains(x, y);
    if (mJoystickId < 0 && (inBase || inZone))
    {
        p.owner = Owner::Joystick;
        mPointers[id] = p;
        mJoystickId = id;
        if (inZone && !inBase)
        {
            const float d = mFixedBase.width;
            mActiveBase = { x - d * 0.5f, y - d * 0.5f, d, d };
        }
        else
        {
            mActiveBase = mFixedBase;
        }
        emitJoystick(x, y);
        return;
    }
    // 4. Everything else is world: camera drag / tap / pinch.
    p.owner = Owner::Camera;
    mPointers[id] = p;

    int cameraCount = 0;
    for (const auto& kv : mPointers)
    {
        if (kv.second.owner == Owner::Camera) ++cameraCount;
    }
    if (cameraCount == 2)
    {
        mPinching = true;
        mLastPinchDist = pinchDistance();
        // A pinch is not a tap and not a drag: suppress both for the
        // pointers involved, including on release.
        for (auto& kv : mPointers)
        {
            if (kv.second.owner == Owner::Camera)
            {
                kv.second.movedBeyondTap = true;
            }
        }
    }
}

void TouchController::pointerMove(int32_t id, float x, float y, int64_t /*timeMs*/)
{
    auto it = mPointers.find(id);
    if (it == mPointers.end()) return;
    Pointer& p = it->second;
    const float dx = x - p.lastX;
    const float dy = y - p.lastY;
    p.lastX = x;
    p.lastY = y;
    if (std::hypot(x - p.startX, y - p.startY) > mConfig.tapMaxMoveDp)
    {
        p.movedBeyondTap = true;
    }

    switch (p.owner)
    {
    case Owner::Joystick:
        emitJoystick(x, y);
        break;
    case Owner::Camera:
        if (mPinching)
        {
            const float dist = pinchDistance();
            if (mLastPinchDist > 1.f && dist > 1.f)
            {
                Event e; e.type = EventType::PinchZoom;
                e.scale = dist / mLastPinchDist;
                e.x = x; e.y = y;
                mEvents.push_back(e);
            }
            mLastPinchDist = dist;
        }
        else if (p.movedBeyondTap)
        {
            Event e; e.type = EventType::CameraDrag;
            e.dx = dx * mConfig.cameraSensitivity;
            e.dy = dy * mConfig.cameraSensitivity
                 * (mConfig.invertCameraY ? -1.f : 1.f);
            e.x = x; e.y = y;
            mEvents.push_back(e);
        }
        break;
    default:
        break; // Action/UI/Ignored pointers produce no world input.
    }
}

void TouchController::pointerUp(int32_t id, float x, float y, int64_t timeMs)
{
    auto it = mPointers.find(id);
    if (it == mPointers.end()) return;
    Pointer p = it->second;
    mPointers.erase(it);

    switch (p.owner)
    {
    case Owner::Joystick:
        endJoystick();
        break;
    case Owner::Action:
    {
        Event e; e.type = EventType::ActionUp; e.action = p.action;
        e.x = x; e.y = y;
        mEvents.push_back(e);
        break;
    }
    case Owner::Camera:
    {
        const bool wasPinching = mPinching;
        int cameraCount = 0;
        for (const auto& kv : mPointers)
        {
            if (kv.second.owner == Owner::Camera) ++cameraCount;
        }
        if (cameraCount < 2)
        {
            mPinching = false;
            // Re-anchor the remaining camera pointer so lifting one pinch
            // finger does not make the camera jump.
            for (auto& kv : mPointers)
            {
                if (kv.second.owner == Owner::Camera)
                {
                    kv.second.startX = kv.second.lastX;
                    kv.second.startY = kv.second.lastY;
                    kv.second.movedBeyondTap = true; // still not a tap
                }
            }
        }
        const int64_t held = timeMs - p.startMs;
        if (!wasPinching && !p.movedBeyondTap && !p.longPressFired
            && held <= mConfig.tapMaxMs)
        {
            Event e; e.type = EventType::Tap; e.x = x; e.y = y;
            mEvents.push_back(e);
        }
        break;
    }
    default:
        break;
    }
}

void TouchController::pointerCancel(int32_t id, int64_t timeMs)
{
    // Cancellation is an up with no tap/long-press side effects; a
    // cancelled joystick must stop movement (no stuck avatar).
    auto it = mPointers.find(id);
    if (it == mPointers.end()) return;
    if (it->second.owner == Owner::Camera)
    {
        it->second.movedBeyondTap = true;
    }
    pointerUp(id, it->second.lastX, it->second.lastY, timeMs);
}

void TouchController::cancelAll(int64_t timeMs)
{
    std::vector<int32_t> ids;
    for (const auto& kv : mPointers) ids.push_back(kv.first);
    for (int32_t id : ids) pointerCancel(id, timeMs);
    mPinching = false;
}

void TouchController::poll(int64_t timeMs)
{
    for (auto& kv : mPointers)
    {
        Pointer& p = kv.second;
        if (p.owner == Owner::Camera && !mPinching && !p.movedBeyondTap
            && !p.longPressFired
            && timeMs - p.startMs >= mConfig.longPressMs)
        {
            p.longPressFired = true;
            Event e; e.type = EventType::LongPress;
            e.x = p.lastX; e.y = p.lastY;
            mEvents.push_back(e);
        }
    }
}

std::vector<Event> TouchController::drainEvents()
{
    std::vector<Event> out;
    out.swap(mEvents);
    return out;
}

void TouchController::emitJoystick(float x, float y)
{
    const float cx = mActiveBase.x + mActiveBase.width * 0.5f;
    const float cy = mActiveBase.y + mActiveBase.height * 0.5f;
    const float radius = std::max(1.f, mActiveBase.width * 0.5f);
    float nx = (x - cx) / radius;   // strafe right +
    float ny = (cy - y) / radius;   // forward +
    float mag = std::hypot(nx, ny);
    if (mag > 1.f)
    {
        nx /= mag; ny /= mag; mag = 1.f;
    }
    mKnobX = cx + nx * radius;
    mKnobY = cy - ny * radius;

    // Radial dead zone with rescaling so movement starts smoothly at 0.
    float scaled = 0.f;
    if (mag > mConfig.deadZone)
    {
        scaled = (mag - mConfig.deadZone) / (1.f - mConfig.deadZone);
    }
    scaled = std::clamp(scaled * mConfig.joystickSensitivity, 0.f, 1.f);
    const float dirX = mag > 0.f ? nx / mag : 0.f;
    const float dirY = mag > 0.f ? ny / mag : 0.f;

    Event e; e.type = EventType::JoystickChanged;
    e.x = dirX * scaled;
    e.y = dirY * scaled;
    e.run = scaled >= mConfig.runThreshold;
    mEvents.push_back(e);
}

void TouchController::endJoystick()
{
    mJoystickId = -1;
    mActiveBase = mFixedBase;
    mKnobX = mFixedBase.x + mFixedBase.width * 0.5f;
    mKnobY = mFixedBase.y + mFixedBase.height * 0.5f;
    Event e; e.type = EventType::JoystickReleased;
    mEvents.push_back(e);
}

float TouchController::pinchDistance() const
{
    float xs[2] = {0.f, 0.f}, ys[2] = {0.f, 0.f};
    int n = 0;
    for (const auto& kv : mPointers)
    {
        if (kv.second.owner == Owner::Camera && n < 2)
        {
            xs[n] = kv.second.lastX;
            ys[n] = kv.second.lastY;
            ++n;
        }
    }
    if (n < 2) return 0.f;
    return std::hypot(xs[1] - xs[0], ys[1] - ys[0]);
}

} // namespace LLMobile
