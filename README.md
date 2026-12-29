<div align="center">

<img src="docs/images/hero.jpg" alt="Skybound: Arcane League: a gold winged crest and broom above a lamplit castle at night" width="100%">

# Skybound: Arcane League

**Take to the sky before the lamps go out**

An offline 3D broom-flying sports game for Android, built with Godot.

[Visit the website and download the game](https://jaimasad23.github.io/skybound-arcane-league_mobile_video_game/)

![Godot 4.8](https://img.shields.io/badge/Godot-4.8-1B2540?logo=godotengine&logoColor=white)
![GDScript](https://img.shields.io/badge/GDScript-1B2540)
![Android 7.0+](https://img.shields.io/badge/Android-7.0%2B-1B2540?logo=android&logoColor=white)
![Offline](https://img.shields.io/badge/network-none-6E5A8A)
![Version](https://img.shields.io/badge/version-1.0.0-C9A45C)

[The game](#the-game) · [Screens](#screens) · [Engineering](#engineering) · [Download](#download) · [Run it](#run-it) · [Tests](#tests) · [Documents](#documents)

</div>

---

> *The stands are full. Your name is on the back of your robe. Three hoops to attack, three to defend.*

Seven riders a side. Fly, pass, shoot, steal and dodge for three minutes. After the first minute a small golden flyer is let loose, and only you can catch it. Catch it and the match is yours, whatever the score.

## The game

| | |
|---|---|
| **Create** | Your own rider: name, body, hairstyle, colours, broom and number |
| **Play** | Seven a side, six hoops, four house teams, three difficulties |
| **Catch** | A golden winged orb that ends the match at once |
| **Hear** | Cheers, gasps, whistles and chants that follow the play |
| **Collect** | Twelve achievements, saved on your phone |

No advertisements, purchases, accounts, analytics or tracking. The app does not ask for internet access.

## Screens

| | |
|:---:|:---:|
| ![Main menu](docs/images/menu.jpg)<br>**Main menu** | ![Character creator](docs/images/creator.jpg)<br>**Create your rider** |
| ![Team presentation](docs/images/intro.jpg)<br>**Meet the other side** | ![A match in progress](docs/images/match.jpg)<br>**Kick-off** |
| ![The golden orb is loose](docs/images/opponents.jpg)<br>**The golden flyer is loose** | ![A dive past the stands](docs/images/attack.jpg)<br>**Past the stands** |
| ![Victory celebration](docs/images/victory.jpg)<br>**Victory** | ![Achievements](docs/images/achievements.jpg)<br>**Achievements** |

<sub>Screenshots from the Windows build of the same game.</sub>

## Engineering

```mermaid
flowchart LR
  H["hud.gd<br/>touch controls"] -->|input| S["sim.gd + sim_ai.gd<br/>rules and AI, no nodes"]
  A["app.gd<br/>menus and flow"] --> S
  S -->|state and events| W["world.gd<br/>3D rendering"]
  S -->|events| A
  A --> D["Store, Audio<br/>saves and sound"]
```

- **Rules apart from pictures.** The whole match runs without a screen, so tests can play complete games.
- **Everything built by script.** Arena, brooms, logo, icon and crowd sounds come from the scripts in `tools/`.
- **One rider model, many riders.** Skinned male and female bodies, posed in code, with colours and hair changed at run time.

### Project structure

```text
scripts/   rules, AI, rendering, controls, menus, saving, sound
tools/     Blender and Python generators for models, art and audio
assets/    models, textures, fonts, sound
tests/     self-test and screenshot run
docs/      the website, published with GitHub Pages
```

## Website

[Visit the website and download the game](https://jaimasad23.github.io/skybound-arcane-league_mobile_video_game/)

## Download

Get `skybound-arcane-league.apk` from [Releases](https://github.com/jaimaSad23/skybound-arcane-league_mobile_video_game/releases). It needs a 64-bit phone with Android 7.0 or later. It is a debug-signed build, not a store release.

To install over USB:

```bash
adb install -r skybound-arcane-league.apk
```

## Controls

By default you fly automatically: the left stick steers, dragging the right side looks and climbs or dives, and there are buttons for shoot or catch, pass, boost (double tap to dodge) and switch rider. Manual controls are in Settings. Keyboard: WASD, Space/C, Shift, E, Q, F, Tab, Esc.

## Run it

You need Godot 4.8. To export for Android you also need JDK 17 and the Android SDK. Open the project in Godot and press Play, or export:

```bash
godot --headless --path . --export-debug Android build/skybound-arcane-league.apk
```

To rebuild the art and sound (Blender and Python; see [CREDITS.md](CREDITS.md) for the source files each needs):

```bash
blender --background --factory-startup --python tools/gen_assets.py
blender --background --factory-startup --python tools/gen_riders.py -- <raw>
blender --background --factory-startup --python tools/gen_icon.py
blender --background --factory-startup --python tools/gen_logo.py
blender --background --factory-startup --python tools/gen_splash.py
python tools/gen_fx.py <samples>
```

A release build needs your own keystore, set through `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `_USER` and `_PASSWORD`. Never commit it.

## Tests

```bash
godot --headless --fixed-fps 60 --path . -- --selftest
godot --path . -- --shots        # screenshots into build/
```

The last run passed all 181 checks. What was and was not tried on a phone is in the [test report](TEST_REPORT.md).

## Documents

| Document | Contents |
|---|---|
| [Test report](TEST_REPORT.md) | What is tested and the results |
| [Status](STATUS.md) | What is done, what is weak, what is next |
| [Credits](CREDITS.md) | Every third-party asset and its licence |

## Licence and credits

No licence has been chosen yet, so all rights are reserved: please ask before you reuse code, art or sound.

This is an unofficial fan project, not affiliated with or endorsed by Warner Bros. See [the note on names](CREDITS.md#names).

The typefaces are Cinzel Decorative and IM Fell English, under the SIL Open Font License.

This project was developed with the help of an AI assistant (Claude), which wrote code, art and documentation under the direction of the project owner.
