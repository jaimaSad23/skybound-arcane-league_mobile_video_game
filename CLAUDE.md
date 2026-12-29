# Project notes
- `scripts/sim.gd` + `sim_ai.gd`: all rules and AI, no nodes (testable headless). `world.gd` renders a Sim, `hud.gd` draws touch controls, `app.gd` owns menus and flow. Autoloads: `Store`, `Audio`.
- Models come from `tools/gen_assets.py`; do not hand-edit `assets/*.glb`. Material names map to PBR in `scripts/materials.gd`; riders are packed to one surface per part. Sky, forest, crowd: `scripts/scenery.gd`. Licences: CREDITS.md.
- Field: x is the long axis, team 0 attacks +x.
- Run the self-test after changes (see README). Local tool paths: `local.env` (untracked). No Gradle builds.
- Never commit keystores or passwords. Do not push without being asked.
