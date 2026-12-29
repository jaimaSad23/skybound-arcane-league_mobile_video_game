# Test report, 2026-12-30 (Windows 11, Godot 4.8), build 0.2.0
- `--selftest` headless: **82 passed, 0 failed**, including a live-match check that the Aether Wisp appears at 60 s (measured 60.02 s).
- 12 AI-only matches all finished, no stuck strikers.
- Screenshots at 1600x720 inspected. On this PC (Intel UHD 620): 23-34 ms per frame, about 600-970k triangles, under 300 draw calls.
- Mobile renderer runs on the PC at similar cost; Compatibility stays the default.
- APK 66 MB, signature verifies.
- **Not tested:** anything on the phone (install, frame rate, touch, control size, audio).
