#!/usr/bin/env python3
"""
Iron Bay Pre-Launch Linter (Deterministic + Local Ollama qwen2.5-coder:14b)
Target: ~/gta-district-sim on Apple M4 Mac mini (16 GB Unified Memory)
"""

import json
import os
import re
import sys
import urllib.request
import urllib.error
from pathlib import Path

PROJECT_DIR = Path(os.path.expanduser("~/gta-district-sim"))
OLLAMA_URL = "http://127.0.0.1:11434/api/generate"
OLLAMA_MODEL = os.environ.get("IRON_BAY_LINT_MODEL", "qwen2.5-coder:14b")

FROZEN_AUTOLOADS = ("EventBus", "SaveManager")
SKIP_DIRS = {".godot", ".git", "exports", "builds", "__pycache__"}


def iter_files(suffixes):
    for root, dirs, files in os.walk(PROJECT_DIR):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for fname in sorted(files):
            if any(fname.endswith(s) for s in suffixes):
                yield Path(root) / fname


def lint_json_files():
    issues = []
    missions = {}
    json_files = list(iter_files((".json",)))

    for jf in json_files:
        rel = jf.relative_to(PROJECT_DIR)
        try:
            data = json.loads(jf.read_text(encoding="utf-8"))
        except Exception as exc:
            issues.append(f"[JSON SYNTAX] {rel}: {exc}")
            continue

        if isinstance(data, dict) and "mission_id" in data:
            missions[data["mission_id"]] = (rel, data)

    # Verify mission chain references (e.g., m01 -> m02 -> m03)
    for mid, (rel, data) in missions.items():
        nxt = data.get("next_mission_id")
        if nxt and nxt not in missions:
            issues.append(f"[MISSION CHAIN] {rel}: next_mission_id '{nxt}' not found in data/")

    return len(json_files), issues


def collect_scene_nodes():
    """Extracts declared node names from all .tscn files for quick NodePath checks."""
    scene_nodes = {}
    node_pat = re.compile(r'^\[node\s+name="([^"]+)"', re.MULTILINE)
    for tf in iter_files((".tscn",)):
        rel = str(tf.relative_to(PROJECT_DIR))
        text = tf.read_text(encoding="utf-8", errors="ignore")
        scene_nodes[rel] = set(node_pat.findall(text))
    return scene_nodes


def static_gd_checks(gd_files, scene_nodes):
    issues = []
    all_known_nodes = set().union(*scene_nodes.values()) if scene_nodes else set()
    export_np_pat = re.compile(r'@export\s+var\s+(\w+)\s*:\s*NodePath')

    for gf in gd_files:
        rel = gf.relative_to(PROJECT_DIR)
        text = gf.read_text(encoding="utf-8", errors="ignore")

        # 1. Check frozen autoload mutation anti-patterns
        if gf.name not in ("event_bus.gd", "save_manager.gd"):
            for line_no, line in enumerate(text.splitlines(), 1):
                stripped = line.strip()
                if stripped.startswith("#"):
                    continue
                if re.search(r'\b(EventBus|SaveManager)\.\w+\s*=\s*', stripped):
                    issues.append(
                        f"[FROZEN AUTOLOAD] {rel}:{line_no}: Direct property mutation on frozen autoload -> {stripped}"
                    )

        # 2. Check @export NodePath names against known scene nodes
        for match in export_np_pat.finditer(text):
            var_name = match.group(1)
            pascal_guess = "".join(part.capitalize() for part in var_name.replace("_path", "").split("_"))
            if all_known_nodes and pascal_guess not in all_known_nodes:
                issues.append(
                    f"[NODEPATH HINT] {rel}: '@export var {var_name}: NodePath' (expected node ~'{pascal_guess}' not seen in .tscn files)"
                )

    return issues


def ollama_available():
    try:
        req = urllib.request.Request("http://127.0.0.1:11434/api/tags", method="GET")
        with urllib.request.urlopen(req, timeout=2) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
            models = [m.get("name", "") for m in payload.get("models", [])]
            return True, models
    except Exception:
        return False, []


def ollama_audit_gdscript(gf: Path, model_name: str):
    rel = gf.relative_to(PROJECT_DIR)
    code = gf.read_text(encoding="utf-8", errors="ignore")
    if len(code) > 14000:
        code = code[:14000] + "\n# [TRUNCATED FOR CONTEXT BUDGET]"

    prompt = (
        "You are a strict Godot 4.3+ GDScript static analyzer for the game 'Iron Bay'.\n"
        "Inspect this script ONLY for real bugs that will break Godot 4 compilation or runtime:\n"
        "1. Godot 3 syntax leftovers (e.g., 'export var', 'onready var', 'yield', '.instance()', 'KinematicBody').\n"
        "2. Null-reference risks on unguarded get_node() / %Node lookups.\n"
        "3. Broken signal connect/emit signatures.\n"
        "4. Violations of frozen autoloads (EventBus, SaveManager).\n"
        "If there are NO real issues, reply with exact text: OK\n"
        "Otherwise output max 4 concise bullet points with line hints. No prose.\n\n"
        f"FILE: {rel}\n```gdscript\n{code}\n```"
    )

    endpoints = [
        (
            "http://127.0.0.1:11434/api/generate",
            {"model": model_name, "prompt": prompt, "stream": False, "think": False, "options": {"temperature": 0.1, "num_ctx": 4096}},
            lambda r: r.get("response", ""),
        ),
        (
            "http://127.0.0.1:11434/api/chat",
            {"model": model_name, "messages": [{"role": "user", "content": prompt}], "stream": False, "think": False, "options": {"temperature": 0.1}},
            lambda r: r.get("message", {}).get("content", ""),
        ),
        (
            "http://127.0.0.1:11434/v1/chat/completions",
            {"model": model_name, "messages": [{"role": "user", "content": prompt}], "temperature": 0.1},
            lambda r: r.get("choices", [{}])[0].get("message", {}).get("content", ""),
        ),
    ]

    last_err = None
    for url, payload, extractor in endpoints:
        try:
            req = urllib.request.Request(
                url,
                data=json.dumps(payload).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=180) as resp:
                data = json.loads(resp.read().decode("utf-8"))
                return extractor(data).strip()
        except urllib.error.HTTPError as e:
            last_err = e
            if e.code == 404:
                continue
            raise
    raise last_err


def main():
    if not PROJECT_DIR.exists():
        print(f"ERROR: Project directory not found: {PROJECT_DIR}")
        sys.exit(1)

    print(f"=== Iron Bay Pre-Lint ({PROJECT_DIR}) ===")
    json_count, json_issues = lint_json_files()
    scene_nodes = collect_scene_nodes()
    gd_files = list(iter_files((".gd",)))
    static_issues = static_gd_checks(gd_files, scene_nodes)

    print(f"Scanned: {json_count} JSON files | {len(scene_nodes)} .tscn scenes | {len(gd_files)} .gd scripts")

    all_issues = json_issues + static_issues
    if all_issues:
        print("\n--- Deterministic Checks ---")
        for item in all_issues:
            print(f"  * {item}")
    else:
        print("\n--- Deterministic Checks: PASS (0 issues) ---")

    if "--ai" not in sys.argv:
        print("\n[Fast Mode] Deterministic checks complete (pass --ai to run Ollama audit).")
        sys.exit(1 if json_issues else 0)
    up, models = ollama_available()
    if not up:
        print("\n[Ollama] Local server not reachable at 127.0.0.1:11434 (start with 'ollama serve' for AI pass).")
        sys.exit(1 if json_issues else 0)

    chosen_model = OLLAMA_MODEL
    if models and chosen_model not in models:
        for fallback in ("qwen2.5-coder:14b", "qwen3.5:9b", "deepseek-r1:14b"):
            if fallback in models:
                chosen_model = fallback
                break

    print(f"\n--- Ollama GDScript Audit ({chosen_model}) ---")
    ai_flags = 0
    for gf in gd_files:
        rel = gf.relative_to(PROJECT_DIR)
        try:
            verdict = ollama_audit_gdscript(gf, chosen_model)
        except Exception as exc:
            print(f"  ! {rel}: Ollama request failed ({exc})")
            continue

        if verdict.upper() == "OK" or verdict.upper().startswith("OK\n"):
            print(f"  [OK]   {rel}")
        else:
            ai_flags += 1
            print(f"  [WARN] {rel}")
            for line in verdict.splitlines():
                print(f"         {line}")

    print("\n=== Summary ===")
    print(f"JSON/Static issues: {len(all_issues)} | Ollama warnings: {ai_flags}")
    if len(json_issues) == 0:
        print("Ready for Godot 4 headless/F5 launch.")
    else:
        print("Fix JSON syntax/chain errors before pressing F5 in Godot 4.")
        sys.exit(1)


if __name__ == "__main__":
    main()
