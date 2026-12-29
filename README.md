# Skybound: Arcane League

Offline 3D aerial sports game for Android (Godot 4.8, GDScript). Seven a side. Pick your house, your opponent, one of three brooms and a difficulty.

## Play
Goals are 10 points; a match is 3 minutes. The Golden Snitch appears after 60 s: only the rider you control can catch it, and catching it wins at once. Every rider can fly, catch, pass, shoot, defend and dodge. Twelve achievements are saved on the device.

Arcade controls (default): you fly automatically; left stick steers, drag the right side to look and climb or dive; SHOOT/context button, PASS, BOOST (double tap to dodge), SWITCH. Manual controls are in Settings.
Keys: WASD, Space/C, Shift, E, Q, F, Tab, Esc.

## Install the debug APK
`build/skybound-arcane-league-1.0.0-debug.apk` (arm64, Android 7.0+).

    E:\Android\Sdk\platform-tools\adb.exe install -r build\skybound-arcane-league-1.0.0-debug.apk

Without USB: copy the APK to the phone, open it and allow installs from that app.

Settings has Low / Medium / High graphics (default Medium).

## Develop
    blender --background --factory-startup --python tools/gen_assets.py   # arena, balls
    blender --background --factory-startup --python tools/gen_riders.py -- <raw>   # riders, brooms (see CREDITS.md)
    blender --background --factory-startup --python tools/gen_icon.py     # app icon
    blender --background --factory-startup --python tools/gen_logo.py     # title logo
    blender --background --factory-startup --python tools/gen_splash.py   # startup art (after the logo)
    python tools/gen_fx.py <samples>                                      # crowd reactions, chimes
    godot --headless --fixed-fps 60 --path . -- --selftest                # tests
    godot --path . -- --shots                                             # screenshots into build/
    godot --headless --path . --export-debug Android build/skybound-arcane-league-1.0.0-debug.apk

## Release build (needs your own keystore; never commit it)
Set `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `GODOT_ANDROID_KEYSTORE_RELEASE_USER` and `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`, then use `--export-release`.

Own artwork: put `logo_custom.png` (transparent) in `assets/branding/`, or a square `icon_custom.png` there and rerun `tools/gen_icon.py`, then export.
