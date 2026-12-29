# Test report, 2026-12-30 (Windows 11, Godot 4.8)
- `--selftest` headless: **81 passed, 0 failed** (possession, goals, restart, timer, overtime, wisp, switching, dodge, orbs, flight, persistence incl. corrupt saves, menu buttons, pause/resume/restart, simulated multitouch, training).
- 12 simulated AI-only matches all finished: 133 goals, 36 wisp captures, no stuck strikers. These have no human player.
- Desktop screenshots at 1600x720: 51-60 FPS, 59-177 draw calls (PC, not the phone).
- APK: signature verifies; `com.talhamuammar.skybound` 0.1.0, arm64-v8a, min SDK 24, target 36, only VIBRATE permission.
- aapt2 warns that the template's themed (monochrome) icon file is missing.
- **Not tested:** installing or running on a phone, real touch, vibration, audio by ear, phone performance.
