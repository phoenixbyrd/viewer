# Mobile UI & Touch Design — mapping onto existing viewer systems

The mobile layer is a presentation/input layer. It does not reimplement
Second Life systems; every control below names the existing API it drives.

## Navigation

Five destinations — World, People, Chat, Inventory, Profile — in a bottom
bar on compact portrait phones and a slim left rail in landscape or on
medium/expanded widths (`LLMobile::LayoutManager`, `android/mobile/
llmobilelayout.*`). The 3D world always gets the full safe area; nav and
panels overlay it. Secondary functions (map, appearance, settings,
teleport history) live in contextual menus / the Profile destination.

Responsive rules are centralized in the layout manager: density-aware dp
geometry, system insets (cutout, gesture bar), keyboard inset for chat,
48–60 dp touch targets, 12–16 dp margins, bottom-sheet panels on compact
portrait and bounded side panels (320–480 dp) in landscape/tablet. No
panel hardcodes its own position.

## Touch controls (`android/mobile/llmobiletouch.*`)

Pointer ownership is decided at finger-down and held for the sequence:
action button > UI rect > joystick > camera/world. A UI or joystick touch
can never become camera movement; a pinch can never emit a tap.

| Gesture | Event | Existing viewer API |
|---|---|---|
| Virtual joystick (fixed or floating, analog, radial dead zone, run band ≥0.92) | `JoystickChanged(x=strafe, y=forward, run)` | `LLViewerJoystick::agentSlide/agentPush(F32)`; `LLAgent::setRunning/clearRunning` + `sendWalkRun` |
| Joystick release/cancel | `JoystickReleased` | zero the analog inputs (no stuck movement) |
| One-finger drag on world | `CameraDrag(dx,dy)` | `LLAgentCamera` orbit/mouselook yaw+pitch path (`cameraOrbitAround/Over` in build focus; agent yaw otherwise) |
| Pinch | `PinchZoom(scale)` | `LLAgentCamera::cameraZoomIn(factor)` / `setCameraZoomFraction` |
| Tap object/avatar | `Tap(x,y)` | existing picking (`LLToolObjPicker` via `LLViewerWindow::handleMouseDown` path) → selection + contextual actions; server permissions unchanged |
| Long-press | `LongPress(x,y)` | contextual menu for picked object/avatar |
| Jump button | `Action(Jump)` | `LLViewerJoystick::agentJump()` |
| Fly toggle | `Action(FlyToggle)` | `LLAgent::toggleFlying()` (respects `enableFlying/canFly`) |
| Sit/Stand | `Action(SitStand)` | `LLAgent::sitDown()/standUp()`, `isSitting()` |
| Run toggle | `Action(RunToggle)` | `LLAgent::setAlwaysRun/clearAlwaysRun` |
| Camera reset | `Action(CameraReset)` | `LLAgentCamera::resetCamera()`; mode via `changeCameraToThirdPerson/Mouselook/Follow` |

Action buttons are contextual: the integration layer sets `visible` from
viewer state (e.g. Sit only when sitting or a sittable object is picked,
Interact only with a selection). Hidden buttons claim no touches — there
are no placeholder controls.

Multitouch is first-class: left thumb joystick + right thumb camera + a
third finger on an action button all work simultaneously (unit-tested).
Lifting one pinch finger re-anchors the other so the camera doesn't jump.

## Feature screens (presentation over existing systems)

- **Chat:** conversation list + thread sheet over `LLFloaterIMContainer`
  session model / `llchathistory` / `groupchatlistener`; nearby chat from
  `llfloaterimnearbychat`. Input row pinned above the IME via the layout
  manager's keyboard inset. Emoji via existing `llemojidictionary`.
- **Inventory:** full-height sheet over `LLInventoryModel` /
  `llfolderviewmodelinventory`; folder navigation, search
  (`llinventoryfilter`), tap-based wear/detach (`llinventoryactions`,
  `LLAgentWearables`) instead of drag-and-drop.
- **People:** nearby/friends/groups over existing avatar-list and
  `llavatarnamecache` data; profile/inspect/IM/teleport-offer actions call
  the same handlers as the desktop floaters.
- **Appearance:** outfit list + wearables over `LLAppearanceMgr` /
  `LLAgentWearables`; body-shape editing as a dedicated full-screen
  panel with camera in `CAMERA_MODE_CUSTOMIZE_AVATAR`
  (`changeCameraToCustomizeAvatar`), not a squeezed desktop floater.
- **Map/teleport:** touch pan/pinch over the existing world-map data;
  search, landmarks, teleport confirmation call existing teleport paths.
- **Object interaction:** tap-pick + contextual sheet (touch, inspect,
  edit entry); advanced build tools as full-screen panels over
  `LLToolMgr`/`LLSelectMgr` state.
- **Settings:** mobile settings sheet writing real viewer settings
  (graphics presets in `llmobilegraphics.*` map to `RenderFarClip`,
  `RenderAvatarMaxComplexity`, `RenderShadowDetail`, …) plus touch
  customization (joystick size/opacity/position, camera sensitivity/
  inversion, button visibility, UI scale) persisted as viewer settings.

## Graphics presets

Battery Saver / Low / Balanced / High / Ultra
(`android/mobile/llmobilegraphics.*`): draw distance, avatar complexity,
shadow/reflection detail, anisotropy, water, SSAO, frame-rate cap, render
scale. First-run default is recommended from RAM/GPU tier (Ultra is
opt-in only); every value stays user-overridable after choosing a preset.
Preset values are starting points to tune on real hardware — they are not
phone-verified.
