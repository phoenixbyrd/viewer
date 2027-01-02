#!/usr/bin/env python3
"""Bounds test for the Android login card (panel_login.xml overlay).

Card is 800x300 UI units, centered by auto-resize spacers. Scaled
window on James's phone is ~890x410 (3120x1440 at UI scale ~3.5);
smaller landscape phones and keyboard-resized heights are checked
too. Controls are (left, top, width, height) in card coordinates,
mirroring the XUI; login_stack children add their panel offsets.
"""
CARD_W, CARD_H = 800, 300
CONTROLS = {
    "sl_logo_small": (50, 24, 220, 106),
    "forgot_password_text": (50, 142, 220, 20),
    "sign_btn": (50, 170, 220, 38),
    "username_combo": (380, 16, 380, 38),
    "remember_name": (380, 56, 220, 24),
    "password_edit": (380, 86, 380, 38),
    "remember_password": (380, 126, 220, 24),
    "location_text": (380, 156, 160, 16),
    "start_location_combo": (380, 174, 380, 38),
    "grid_text": (50, 224, 120, 14),
    "server_combo": (50, 240, 220, 38),
    "connect_btn": (380, 230, 380, 52),
}
# (scaled window w, h, label); keyboard rows use the reshape shift:
# when height < card height and focus is not username, the card is
# shifted up by the deficit so password/start/Log in stay visible.
WINDOWS = [
    (890, 410, "S24 Ultra landscape"),
    (800, 360, "smaller landscape"),
    (1024, 600, "tablet landscape"),
    (890, 240, "keyboard open (shifted)"),
    (800, 220, "keyboard open small (shifted)"),
]

def main():
    fails = 0
    for name, (x, y, w, h) in CONTROLS.items():
        if x < 0 or y < 0 or x + w > CARD_W or y + h > CARD_H:
            print(f"FAIL {name} outside card: {(x, y, w, h)}")
            fails += 1
    # touch targets: fields/buttons >= 36 UI units tall (~126px at
    # scale 3.5, >48dp at 560dpi bucket), Log in 52.
    for name in ("username_combo", "password_edit",
                 "start_location_combo", "server_combo", "sign_btn"):
        if CONTROLS[name][3] < 36:
            print(f"FAIL {name} touch height {CONTROLS[name][3]}")
            fails += 1
    if CONTROLS["connect_btn"][3] < 48:
        print("FAIL connect_btn touch height")
        fails += 1
    for win_w, win_h, label in WINDOWS:
        card_x = max(0, (win_w - CARD_W) // 2)
        shift = max(0, CARD_H - win_h)  # keyboard shift-up
        card_y = max(0, (win_h - CARD_H) // 2) - shift if win_h < CARD_H else (win_h - CARD_H) // 2
        for name, (x, y, w, h) in CONTROLS.items():
            sx, sy = card_x + x, card_y + y
            if sx + w > win_w:
                print(f"FAIL {label}: {name} clipped right")
                fails += 1
            if win_h >= CARD_H and (sy < 0 or sy + h > win_h):
                print(f"FAIL {label}: {name} clipped vertically")
                fails += 1
            if win_h < CARD_H and name in ("password_edit", "start_location_combo", "connect_btn"):
                if sy < 0 or sy + h > win_h:
                    print(f"FAIL {label}: {name} not visible with keyboard")
                    fails += 1
        print(f"{label}: window {win_w}x{win_h} card at ({card_x},{card_y}) shift {shift}")
    print("FAILURES:", fails)
    return 1 if fails else 0

if __name__ == "__main__":
    raise SystemExit(main())
