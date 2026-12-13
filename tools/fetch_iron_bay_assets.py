"""Iron Bay asset fetcher. Stdlib only, re-runnable, writes manifest and credits."""
import hashlib
import json
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
A = ROOT / "assets"
HDR = {"User-Agent": "IronBayAssetFetcher/1.0"}
PH_API = "https://api.polyhaven.com/files/"
RAW = "https://raw.githubusercontent.com/"

PH_HDRI = ["belfast_sunset_puresky", "industrial_sunset_02_puresky"]
PH_TEX = ["asphalt_02", "concrete_pavement_02", "coast_sand_01"]
TEX_KEYS = {"diffuse": "diff", "nor_gl": "nor_gl", "rough": "rough", "ao": "ao", "arm": "arm"}
PH_MODELS = {
    "props": [
        "street_lamp_01",
        "fire_hydrant",
        "concrete_road_barrier",
        "concrete_road_barrier_02",
        "utility_box_01",
        "water_manhole_cover",
        "modular_wooden_pier",
    ],
    "facades": [
        "modular_urban_apartments_facade",
        "modular_factory_facade",
        "modular_fire_escape",
        "rollershutter_door",
    ],
    "nature": [
        "island_tree_01",
        "island_tree_02",
        "island_tree_03",
        "jacaranda_tree",
        "coast_rocks_01",
    ],
}

K_RACE = "KenneyNL/Starter-Kit-Racing/main/"
K_CITY = "KenneyNL/Starter-Kit-City-Builder/main/"
GITHUB = [
    (
        "KhronosGroup/glTF-Sample-Assets/main/Models/CarConcept/glTF-Binary/CarConcept.glb",
        "models/vehicles/CarConcept.glb",
        "CC-BY-4.0",
    ),
    *[
        (K_RACE + f"models/vehicle-truck-{c}.glb", f"models/vehicles/vehicle-truck-{c}.glb", "CC0")
        for c in ("yellow", "green", "purple", "red")
    ],
    *[
        (K_RACE + f"audio/{n}.ogg", f"audio/vehicles/{n}.ogg", "CC0")
        for n in ("engine", "skid", "impact")
    ],
    (K_RACE + "sprites/smoke.png", "vfx/smoke.png", "CC0"),
    *[
        (K_CITY + f"models/{n}.glb", f"models/city/kenney/{n}.glb", "CC0")
        for n in (
            "road-straight",
            "road-straight-lightposts",
            "road-corner",
            "road-intersection",
            "road-split",
            "pavement",
            "building-small-a",
            "building-small-b",
            "building-small-c",
            "building-small-d",
            "building-garage",
        )
    ],
    (K_CITY + "models/Textures/colormap.png", "models/city/kenney/Textures/colormap.png", "CC0"),
]

manifest = []
warnings = []


def get_json(url):
    req = urllib.request.Request(url, headers=HDR)
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def fetch(url, dest, size=None, md5=None, lic="CC0"):
    dest.parent.mkdir(parents=True, exist_ok=True)
    need = True
    if dest.exists():
        if size is None or dest.stat().st_size == size:
            need = False
    if need:
        tmp = dest.with_name(dest.name + ".part")
        err = None
        for attempt in range(3):
            try:
                h = hashlib.md5()
                req = urllib.request.Request(url, headers=HDR)
                with urllib.request.urlopen(req, timeout=180) as r, open(tmp, "wb") as f:
                    while True:
                        chunk = r.read(1 << 16)
                        if not chunk:
                            break
                        f.write(chunk)
                        h.update(chunk)
                if md5 and not (h.hexdigest() == md5):
                    raise IOError("md5 mismatch")
                tmp.replace(dest)
                err = None
                break
            except (urllib.error.URLError, IOError, TimeoutError) as e:
                err = e
                time.sleep(2 * (attempt + 1))
        if err:
            warnings.append(f"WARN skipped {dest.name}: {err}")
            print("warn", dest.relative_to(ROOT), err, flush=True)
            return
    sha = hashlib.sha256(dest.read_bytes()).hexdigest()
    manifest.append(
        {"file": str(dest.relative_to(ROOT)), "url": url, "sha256": sha, "license": lic}
    )
    print("ok  ", dest.relative_to(ROOT), flush=True)


def ci(d, key):
    for k, v in d.items():
        if k.lower() == key:
            return v
    return None


def main():
    for pid in PH_HDRI:
        try:
            e = get_json(PH_API + pid)["hdri"]["2k"]["hdr"]
            fetch(e["url"], A / "hdri" / f"{pid}_2k.hdr", e.get("size"), e.get("md5"))
        except Exception as exc:
            warnings.append(f"WARN hdri {pid}: {exc}")
            print("warn hdri", pid, exc, flush=True)

    for pid in PH_TEX:
        try:
            files = get_json(PH_API + pid)
            for key, suffix in TEX_KEYS.items():
                node = ci(files, key)
                if node and "2k" in node and "jpg" in node["2k"]:
                    e = node["2k"]["jpg"]
                    fetch(
                        e["url"],
                        A / "textures" / pid / f"{pid}_{suffix}_2k.jpg",
                        e.get("size"),
                        e.get("md5"),
                    )
        except Exception as exc:
            warnings.append(f"WARN tex {pid}: {exc}")
            print("warn tex", pid, exc, flush=True)

    for sub, ids in PH_MODELS.items():
        for pid in ids:
            try:
                g = get_json(PH_API + pid)["gltf"]["2k"]["gltf"]
                base = A / "models" / "city" / sub / pid
                fetch(g["url"], base / f"{pid}_2k.gltf", g.get("size"), g.get("md5"))
                for rel, inc in g.get("include", {}).items():
                    fetch(inc["url"], base / rel, inc.get("size"), inc.get("md5"))
            except Exception as exc:
                warnings.append(f"WARN model {pid}: {exc}")
                print("warn model", pid, exc, flush=True)

    for path, dest, lic in GITHUB:
        fetch(RAW + path, A / dest, lic=lic)

    manual_dirs = [A / "models/vehicles/kenney_car_kit", A / "models/characters/ual"]
    for mdir in manual_dirs:
        if mdir.exists():
            for p in sorted(mdir.rglob("*.glb")):
                sha = hashlib.sha256(p.read_bytes()).hexdigest()
                manifest.append(
                    {
                        "file": str(p.relative_to(ROOT)),
                        "url": "manual",
                        "sha256": sha,
                        "license": "CC0",
                    }
                )

    (A / "asset_manifest.json").write_text(json.dumps(manifest, indent=1), encoding="utf-8")
    (A / "CREDITS.md").write_text(
        "# Iron Bay asset credits\n\n"
        "- HDRIs, textures, props, facades, trees: Poly Haven (polyhaven.com), CC0.\n"
        "- Trucks, audio, smoke, city blockout kit: Kenney (kenney.nl), CC0.\n"
        "- Car Concept: Eric Chadwick / Darmstadt Graphics Group GmbH, CC-BY 4.0, "
        "from Khronos glTF-Sample-Assets (based on a CC0 model by Unity Fan).\n"
        "- Character + animations (manual): Quaternius Universal Animation Library, CC0.\n"
        "- Police / city cars (manual): Kenney Car Kit, CC0.\n",
        encoding="utf-8",
    )
    print(f"done: {len(manifest)} files verified ({len(warnings)} warnings).", flush=True)


if __name__ == "__main__":
    main()
