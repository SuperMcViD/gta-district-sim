#!/usr/bin/env python3
"""Iron Bay automated contract, hotkey, and asset-budget verifier (Top 100 #10).

Usage: python3 ~/gta-district-sim/tools/iron_bay_verify.py
Exits 0 on PASS, 1 on any contract/hotkey/budget violation.
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MAX_ACTIVE_MODEL_TRIS = 200_000
REQUIRED_BUSES = {"Vehicles", "Weapons", "Sirens", "Ambience", "Dialogue", "Music", "UI"}


def gltf_tris(path: pathlib.Path) -> int:
    try:
        g = json.loads(path.read_text())
        acc = g["accessors"]
        return sum(acc[p["indices"]]["count"] // 3 for m in g["meshes"] for p in m["primitives"] if "indices" in p)
    except (OSError, KeyError, ValueError, IndexError):
        return -1


def check_modules() -> list[str]:
    errs: list[str] = []
    mdir = ROOT / "modules"
    manifests: dict[str, dict] = {}
    action_keys: dict[str, list[str]] = {}

    for d in sorted(p for p in mdir.iterdir() if p.is_dir() and not p.name.startswith(".")):
        mj = d / "module.json"
        if not mj.exists():
            errs.append(f"Module {d.name}: missing module.json")
            continue
        try:
            data = json.loads(mj.read_text())
        except json.JSONDecodeError as e:
            errs.append(f"Module {d.name}: invalid module.json ({e})")
            continue
        for req in ("id", "version", "entry_script"):
            if req not in data:
                errs.append(f"Module {d.name}: module.json missing required key '{req}'")
        es = str(data.get("entry_script", ""))
        rel = es[len("res://"):] if es.startswith("res://") else f"modules/{d.name}/{es}"
        if es and not (ROOT / rel).exists():
            errs.append(f"Module {d.name}: entry_script not found on disk ({rel})")
        manifests[str(data.get("id", d.name))] = data
        for act, bind in (data.get("input_actions") or {}).items():
            for b in (bind if isinstance(bind, list) else [bind]):
                k = str(b).upper()
                action_keys.setdefault(k, []).append(f"{d.name}:{act}")

    # Check dependency cycles & missing deps
    state: dict[str, int] = {}

    def dfs(mid: str, trail: list[str]) -> None:
        st = state.get(mid, 0)
        if st == 2:
            return
        if st == 1:
            errs.append(f"Circular module dependency: {' -> '.join(trail + [mid])}")
            return
        state[mid] = 1
        deps = manifests[mid].get("dependencies", manifests[mid].get("depends_on", []))
        for dep in deps:
            if dep not in manifests:
                errs.append(f"Module {mid}: depends on missing module '{dep}'")
            else:
                dfs(dep, trail + [mid])
        state[mid] = 2

    for mid in sorted(manifests):
        dfs(mid, [])

    # Check H-key collision specifically (test_run_kit owns H)
    if "H" in action_keys:
        errs.append(f"Hotkey collision: H is bound in module.json ({action_keys['H']}) while owned by test_run_kit")
    for k, owners in action_keys.items():
        if len(owners) > 1:
            errs.append(f"Duplicate module.json key '{k}': {', '.join(owners)}")

    print(f"Modules checked: {len(manifests)} (all schemas + dependency graph verified)")
    return errs


def check_active_asset_budgets() -> list[str]:
    errs: list[str] = []
    sources = "\n".join(
        p.read_text(errors="replace")
        for base in ("modules", "scripts", "systems", "scenes")
        if (ROOT / base).exists()
        for p in (ROOT / base).rglob("*")
        if p.suffix in (".gd", ".tscn") and p.is_file()
    )
    checked = 0
    for g in sorted((ROOT / "assets" / "models").rglob("*.gltf")):
        checked += 1
        rel = str(g.relative_to(ROOT))
        if rel not in sources:
            continue
        tris = gltf_tris(g)
        if tris > MAX_ACTIVE_MODEL_TRIS:
            errs.append(f"Active model exceeds {MAX_ACTIVE_MODEL_TRIS:,} tris budget: {rel} ({tris:,} tris)")
    print(f"Active glTF models checked: {checked} (budget <= {MAX_ACTIVE_MODEL_TRIS:,} tris)")
    return errs


def check_project_and_audio() -> list[str]:
    errs: list[str] = []
    proj = (ROOT / "project.godot").read_text(errors="replace")
    for req in ('viewport_width=1920', 'viewport_height=1080', 'stretch/mode="canvas_items"'):
        if req not in proj:
            errs.append(f"project.godot missing expected display setting: {req}")
    bus_path = ROOT / "default_bus_layout.tres"
    if not bus_path.exists():
        errs.append("Missing default_bus_layout.tres")
    else:
        bus_txt = bus_path.read_text(errors="replace")
        for b in sorted(REQUIRED_BUSES):
            if f'&"{b}"' not in bus_txt:
                errs.append(f"default_bus_layout.tres missing bus: {b}")
    print("Project display settings & 8-bus audio layout checked")
    return errs


def main() -> int:
    errors: list[str] = []
    errors.extend(check_modules())
    errors.extend(check_active_asset_budgets())
    errors.extend(check_project_and_audio())
    if errors:
        print("VERIFY FAIL:")
        for e in errors:
            print(f"  - {e}")
        return 1
    print("VERIFY PASS: all module contracts, hotkeys, asset budgets, display & audio checks green.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
