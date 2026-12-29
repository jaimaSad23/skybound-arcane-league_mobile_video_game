# Project notes
- `scripts/sim.gd` + `sim_ai.gd`: all rules and AI, no nodes (testable headless). `world.gd` renders a Sim, `hud.gd` draws touch controls, `app.gd` owns menus and flow. Autoloads: `Store`, `Audio`.
- Models come from `tools/gen_assets.py`; do not hand-edit `assets/*.glb`. One vertex-colour material.
- Field: x is the long axis, team 0 attacks +x.
- Run the self-test after changes (see README). Local tool paths: `local.env` (untracked). No Gradle builds.
- Never commit keystores or passwords. Do not push without being asked.
