# Third-party assets
| Asset | Source | Licence |
|---|---|---|
| Base human mesh, rig, weights, eyes, skins, hair, eyebrows | github.com/makehumancommunity/makehuman and makehuman_system_assets_cc0 | CC0 |
| Orchestral samples (harp, strings, flute, French horn, glockenspiel, timpani, snare, bass drum) | VSCO 2 Community Edition, github.com/sgossner/VSCO-2-CE | CC0 |
| fir_sapling_medium, pine_sapling_small (rendered to sprites) | polyhaven.com | CC0 |
| Stone, roof, wood, leather, linen, grass, rock, metal textures | polyhaven.com | CC0 |
| kloppenheim_06_puresky (sky) | polyhaven.com | CC0 |
| Cinzel Decorative font (headings, logo) | github.com/google/fonts (ofl/cinzeldecorative) | SIL OFL 1.1, see assets/cinzel_decorative_OFL.txt |
| IM Fell English font (text) | github.com/google/fonts (ofl/imfellenglish) | SIL OFL 1.1, see assets/im_fell_OFL.txt |

Costumes, robes, brooms, arena, UI art, icon, compositions and ambience are made by the scripts in `tools/`.

## Names
Gryffindor, Slytherin, Ravenclaw, Hufflepuff, Quidditch, Quaffle, Bludger and Golden Snitch are trademarks of Warner Bros. Entertainment. This is an unofficial personal project; no official crests, logos, music or assets are used. House names are in `scripts/houses.gd`; the sport terms are in `hud.gd` and `app.gd`. Change them all before publishing or distributing the game.

## Rebuild inputs
`gen_riders.py` wants a folder with `mh/` (base.obj, default.mhskel, default_weights.mhw, eyes.obj, eye.png) and `pack/` (skins, hair, eyebrows from the system assets pack). `gen_sprites.py` wants `<asset>/<asset>.blend`; `gen_audio.py` wants the sample .wav files.

- MakeHuman (CC0): male and female young body shape targets; hair short03, long01, bob01, afro01; low-poly eyes, eyebrow001, eyelashes01.
