# Project notes
- `scripts/sim.gd` + `sim_ai.gd`: all rules and AI, no nodes (testable headless). `world.gd` renders a Sim, `hud.gd` draws touch controls, `app.gd` owns menus and flow. Autoloads: `Store`, `Audio`.
- Models come from `tools/gen_assets.py` and `gen_riders.py` (run once with `m`, once with `f`); do not hand-edit `assets/*.glb`. Profile and AI looks: `scripts/profile.gd`. Logo/icon: `gen_logo.py`, `gen_icon.py`; `assets/branding/{logo,icon}_custom.png` override them. Material names map to PBR in `scripts/materials.gd`. Riders are skinned; `world.gd` poses bones in model space. House names/colours: `scripts/houses.gd` only. Sky, forest, crowd: `scripts/scenery.gd`. No player roles; achievements: `scripts/achievements.gd`; crowd audio/chimes: `tools/gen_fx.py`; startup art: `tools/gen_splash.py`. Licences: CREDITS.md.
- Field: x is the long axis, team 0 attacks +x.
- Run the self-test after changes (see README). Local tool paths: `local.env` (untracked). No Gradle builds.
- Never commit keystores or passwords. Do not push without being asked.
