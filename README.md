# Skybound: Arcane League

Offline 3D aerial sports game for Android (Godot 4.8, GDScript). Crimson Phoenix vs Frost Wolves, five riders a side.

## Play
Goals are 10 points, the Aether Wisp (after 60 s, returns 45 s after capture) is 30. Matches are 3 minutes; draws go to sudden death.

Touch: left stick steers (up = faster, down = brake), UP/DOWN height, BOOST, DODGE, SWITCH, PASS/CALL, and a context button (SHOOT/CATCH/STEAL/BLOCK/STRIKE/CAPTURE).
Keys: WASD, Space/C, Shift, E, Q, F, Tab, Esc.

## Install the debug APK
`build/skybound-arcane-league-0.2.0-debug.apk` (arm64, Android 7.0+).

    E:\Android\Sdk\platform-tools\adb.exe install -r build\skybound-arcane-league-0.2.0-debug.apk

Without USB: copy the APK to the phone, open it and allow installs from that app.

## Develop
    blender --background --factory-startup --python tools/gen_assets.py   # models
    godot --headless --fixed-fps 60 --path . -- --selftest                # tests
    godot --path . -- --shots                                             # screenshots into build/
    godot --headless --path . --export-debug Android build/skybound-arcane-league-0.2.0-debug.apk

## Release build (needs your own keystore; never commit it)
Set `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `GODOT_ANDROID_KEYSTORE_RELEASE_USER` and `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`, then use `--export-release`.
