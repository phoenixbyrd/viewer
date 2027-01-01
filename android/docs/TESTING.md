# Android port — testing

## What is tested today (automated, host)

`android/mobile/tests/test_mobile.cpp` — 68 checks, run in CI and locally:

- Layout: compact portrait phone (412×915 dp), landscape phone with
  cutout (915×412), foldable medium (700×1000), tablet expanded
  (1280×800), small phone (320×568): safe-area containment, no
  joystick/action-cluster/nav overlap, bottom-bar vs rail selection,
  bottom-sheet vs side-panel bounds, chat input pinned above the IME,
  px→dp conversion.
- Touch: joystick analog output/dead zone/run band/diagonal clamp,
  floating joystick, cancel stops movement, camera drag vs tap
  discrimination, long-press (and long-press ≠ tap), simultaneous
  joystick + camera + action button, pinch scale with no tap on release
  and no camera jump when one pinch finger lifts, UI touches produce no
  world input, hidden action buttons claim nothing, cancel-all on
  backgrounding.
- Graphics presets: monotonic draw distance, frame caps, recommendation
  logic (Ultra never a first-run default).

Plus an arm64-v8a cross-compile of the modules with NDK 28.2 (compile
check only; nothing has run on a phone yet).

## Device test plan (when a viewer build exists)

Nothing below can be claimed until it runs on real hardware; host tests
do not prove on-phone behavior.

1. Install/launch on phone + tablet; login; world entry.
2. Joystick walk/run/diagonal; fly; sit/stand; jump.
3. Camera drag orbit, pinch zoom, mouselook/third-person, reset.
4. Tap object/avatar selection, long-press contextual menu, interact.
5. Nearby chat, IM, group chat with IME open (input + latest messages
   visible); inventory browse/search/wear; people/friends; teleport.
6. Appearance/outfits; map pan/pinch/search.
7. Rotation both ways mid-session; fold/unfold; split-screen resize.
8. Background/foreground, screen lock, incoming call/notification,
   audio focus loss, network drop/reconnect, low-memory pressure.
9. Graphics presets on low/mid/flagship hardware; sustained-session
   thermals and stability.
10. Screenshots: portrait/landscape gameplay, chat, inventory, people,
    settings, touch configuration — inspected for clipping/overlap.
