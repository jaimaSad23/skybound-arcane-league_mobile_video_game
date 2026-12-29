"""Downloads the CC0 (Poly Haven) textures/sky and the OFL Cinzel font. Usage: python -I fetch_assets.py <repo>"""
import json
import os
import sys
import urllib.request

ROOT = sys.argv[1]
TEX = {"stone": "medieval_blocks_03", "roof": "roof_slates_03", "wood": "weathered_brown_planks",
       "leather": "brown_leather", "linen": "rough_linen", "grass": "sparse_grass",
       "rock": "cliff_side", "metal": "metal_plate"}


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "game-asset-fetch/1.0"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def save(url, path):
    data = get(url)
    with open(os.path.join(ROOT, path), "wb") as f:
        f.write(data)
    print(path, len(data) // 1024, "KB")


for name, asset in TEX.items():
    files = json.loads(get("https://api.polyhaven.com/files/" + asset))
    for kind, key in (("albedo", "Diffuse"), ("normal", "nor_gl"), ("rough", "Rough")):
        if key in files:
            save(files[key]["1k"]["jpg"]["url"], f"assets/textures/{name}_{kind}.jpg")
        else:
            print("no", key, asset)
sky = json.loads(get("https://api.polyhaven.com/files/kloppenheim_06_puresky"))
save(sky["hdri"]["2k"]["hdr"]["url"], "assets/textures/sky.hdr")
save("https://github.com/google/fonts/raw/main/ofl/cinzel/Cinzel%5Bwght%5D.ttf", "assets/cinzel.ttf")
save("https://github.com/google/fonts/raw/main/ofl/cinzel/OFL.txt", "assets/cinzel_OFL.txt")
