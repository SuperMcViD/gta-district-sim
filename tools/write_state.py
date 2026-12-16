#!/usr/bin/env python3
"""Iron Bay STATE.md writer (upgrade item 4).

Reads the project itself and writes STATE.md at the project root, so every LLM
handoff quotes the same facts instead of copying older handoffs.

Usage (from anywhere):  python3 tools/write_state.py
Optional:               GODOT_BIN=/path/to/Godot python3 tools/write_state.py
Standard library only. Read-only except for STATE.md.
"""
import datetime
import json
import os
import pathlib
import re
import subprocess

ROOT = pathlib.Path(__file__).resolve().parent.parent
GODOT_BIN = os.environ.get("GODOT_BIN", "/Applications/Godot.app/Contents/MacOS/Godot")
KEY_RE = re.compile(r"\bKEY_([A-Z0-9_]+)\b")
LOOKED_UP = [
    ("application", "run/main_scene"), ("application", "config/features"), ("application", "run/max_fps"),
    ("physics", "3d/physics_engine"), ("physics", "common/physics_ticks_per_second"),
    ("physics", "common/physics_interpolation"), ("display", "window/size/viewport_width"),
    ("display", "window/size/viewport_height"), ("display", "window/stretch/mode"),
    ("rendering", "anti_aliasing/quality/use_taa"), ("rendering", "scaling_3d/mode"),
    ("rendering", "lights_and_shadows/directional_shadow/size"),
]


def run(cmd, timeout=20):
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return out.stdout.strip() if out.returncode == 0 else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def project_settings():
    vals, section, depth = {}, "", 0
    text = (ROOT / "project.godot").read_text(errors="replace")
    for line in text.splitlines():
        depth += line.count("{") - line.count("}")
        if depth > 0 or not line or line.startswith(";"):
            continue
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1]
            continue
        if "=" in line:
            k, v = line.split("=", 1)
            vals[(section, k.strip())] = v.strip()
    return vals


def modules():
    rows, keys = [], {}
    mdir = ROOT / "modules"
    for d in sorted(p for p in mdir.iterdir() if p.is_dir() and not p.name.startswith(".")):
        scripts = sorted(f.name for f in d.glob("*_module.gd"))
        info = {}
        mj = d / "module.json"
        if mj.exists():
            try:
                info = json.loads(mj.read_text())
            except json.JSONDecodeError as e:
                info = {"_error": str(e)}
        if not scripts and (d / f"{d.name}.gd").exists():
            scripts = [f"{d.name}.gd"]
        code_ver = ""
        for s in scripts:
            m = re.search(r'const\s+VERSION\s*(?::\s*String)?\s*=\s*"([^"]+)"', (d / s).read_text(errors="replace"))
            if m:
                code_ver = m.group(1)
        entry_key = "entry_script" if "entry_script" in info else ("entry" if "entry" in info else "-")
        rows.append((d.name, info.get("version", "-"), code_ver or "-", entry_key,
                     "yes" if mj.exists() else "NO", ", ".join(scripts) or "NONE"))
        for action, binding in (info.get("input_actions") or {}).items():
            for b in (binding if isinstance(binding, list) else [binding]):
                name = str(b).split("+")[-1].upper()
                keys.setdefault(name, set()).add(f"{d.name}/module.json:{action}")
    return rows, keys


def code_keys(keys):
    for base in ("modules", "scripts", "systems"):
        for f in (ROOT / base).rglob("*.gd"):
            for k in set(KEY_RE.findall(f.read_text(errors="replace"))):
                if k not in ("NONE", "MASK_SHIFT", "MASK_CTRL", "MASK_ALT", "MASK_META", "MODIFIER_MASK"):
                    keys.setdefault(k, set()).add(str(f.relative_to(ROOT)))
    return keys


def gltf_tris(path):
    try:
        g = json.loads(path.read_text())
        acc = g["accessors"]
        return sum(acc[p["indices"]]["count"] // 3 for m in g["meshes"] for p in m["primitives"] if "indices" in p)
    except (OSError, KeyError, ValueError, IndexError):
        return -1


def main():
    now = datetime.datetime.now().strftime("%Y-%m-%d %H:%M")
    ps = project_settings()
    ver = run([GODOT_BIN, "--version"]) or "not checked (Godot not found at GODOT_BIN)"
    git_head = run(["git", "-C", str(ROOT), "rev-parse", "--short", "HEAD"])
    git_dirty = run(["git", "-C", str(ROOT), "status", "--porcelain"])
    git_line = (f"commit {git_head}, {len(git_dirty.splitlines())} changed paths" if git_head
                else "NOT a Git repository")
    out = [f"# Iron Bay STATE (generated {now} by tools/write_state.py: do not edit by hand)", "",
           "## Engine and settings", "", f"- Godot: {ver}", f"- Git: {git_line}"]
    for sec, key in LOOKED_UP:
        default = "DEFAULT (unset: Godot Physics for this project)" if key == "3d/physics_engine" else "unset"
        out.append(f"- {sec}/{key}: {ps.get((sec, key), default)}")
    autoloads = [f"{k}" for (s, k) in ps if s == "autoload"]
    out.append(f"- Autoloads: {', '.join(autoloads) or 'none'}")

    rows, keys = modules()
    out += ["", "## Modules (ModuleRegistry reads module.json and sorts by dependencies)", "",
            "| Module | module.json version | code VERSION | entry key | module.json | script |",
            "| --- | --- | --- | --- | --- | --- |"]
    out += [f"| {' | '.join(r)} |" for r in rows]

    keys = code_keys(keys)
    shared = {k: v for k, v in keys.items() if len(v) > 1}
    out += ["", "## Keys used in more than one place (check for collisions)", ""]
    out += [f"- {k}: {', '.join(sorted(v))}" for k, v in sorted(shared.items())] or ["- none"]

    assets = ROOT / "assets"
    files = [p for p in assets.rglob("*") if p.is_file() and not p.name.endswith(".import")]
    big = sorted((p for p in files if p.stat().st_size > 25e6), key=lambda p: -p.stat().st_size)
    active_sources = "\n".join(
        p.read_text(errors="replace")
        for base in ("modules", "scripts", "systems", "scenes")
        if (ROOT / base).exists()
        for p in (ROOT / base).rglob("*")
        if p.suffix in (".gd", ".tscn") and p.is_file()
    )
    out += ["", "## Assets", "", f"- Files (excluding .import): {len(files)}, "
            f"{sum(p.stat().st_size for p in files) / 1e6:.0f} MB"]
    for h in sorted((assets / "hdri").glob("*.hdr")) if (assets / "hdri").exists() else []:
        imported = (h.parent / (h.name + ".import")).exists()
        out.append(f"- HDRI {h.name}: {'imported' if imported else 'NOT imported yet'}")
    for g in sorted((assets / "models").rglob("*.gltf")) if (assets / "models").exists() else []:
        t = gltf_tris(g)
        if t >= 50_000:
            rel = str(g.relative_to(ROOT))
            tag = "ACTIVE" if rel in active_sources else "UNUSED_ON_DISK"
            out.append(f"- Heavy model [{tag}] {rel}: {t:,} triangles")
    for p in big:
        mb = p.stat().st_size / 1e6
        note = "; GitHub rejects files over 100 MB" if mb > 100 else ""
        out.append(f"- Over 25 MB: {p.relative_to(ROOT)} ({mb:.0f} MB{note})")
    man = assets / "asset_manifest.json"
    if man.exists():
        try:
            m = json.loads(man.read_text())
            fields = sorted({k for e in m for k in e}) if isinstance(m, list) else ["(not a list)"]
            out.append(f"- asset_manifest.json: {len(m)} entries, fields: {', '.join(fields)}")
        except json.JSONDecodeError:
            out.append("- asset_manifest.json: invalid JSON")
    ep = ROOT / "export_presets.cfg"
    if ep.exists():
        names = re.findall(r'^name="([^"]+)"', ep.read_text(), re.M)
        out.append(f"- Export presets: {', '.join(names) or 'none'}")

    logs = sorted((ROOT / "logs").glob("gate_*.log")) if (ROOT / "logs").exists() else []
    logs = [p for p in logs if not p.name.startswith("gate_import_")]
    if logs:
        t = logs[-1].read_text(errors="replace")
        out += ["", "## Last startup gate", "",
                f"- {logs[-1].name}: SCRIPT ERROR {t.count('SCRIPT ERROR')}, Parse Error {t.count('Parse Error')}"]
    benches = sorted(p for p in (ROOT / "logs").glob("bench_*.csv") if "headless" not in p.name) if (ROOT / "logs").exists() else []
    if benches:
        lines = [ln for ln in benches[-1].read_text(errors="replace").splitlines() if "IronBayBench SUMMARY:" in ln]
        if lines:
            out += ["", "## Last windowed benchmark", "", f"- {benches[-1].name}: {lines[-1].lstrip('# ')}"]
    # Added Dec 13 2026 (Claude): results section that tools/iron_bay_bench_suite.sh copies to logs/.
    suites = sorted((ROOT / "logs").glob("bench_suite_*.txt")) if (ROOT / "logs").exists() else []
    if suites:
        rows = [ln.rstrip() for ln in suites[-1].read_text(errors="replace").splitlines() if ln.strip()]
        out += ["", "## Last bench suite (tools/iron_bay_bench_suite.sh)", "", f"Source: logs/{suites[-1].name}", "", "```"]
        out += rows + ["```"]
    (ROOT / "STATE.md").write_text("\n".join(out) + "\n")
    print(f"Wrote {ROOT / 'STATE.md'}")


if __name__ == "__main__":
    main()
