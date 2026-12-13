"""Patch project.godot (collision layers, inputs, rendering) and player_controller.gd (knockback)."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def patch_project_godot():
    pg = ROOT / "project.godot"
    text = pg.read_text(encoding="utf-8")

    if "[layer_names]" not in text:
        text += (
            '\n[layer_names]\n\n'
            '3d_physics/layer_1="world"\n'
            '3d_physics/layer_2="player"\n'
            '3d_physics/layer_4="traffic_signal"\n'
            '3d_physics/layer_5="pedestrian"\n'
        )
    else:
        for idx, lname in [(1, "world"), (2, "player"), (4, "traffic_signal"), (5, "pedestrian")]:
            key = f"3d_physics/layer_{idx}="
            if key not in text:
                text = text.replace("[layer_names]", f'[layer_names]\n\n{key}"{lname}"', 1)

    if "\nhandbrake=" not in text:
        hb_entry = (
            '\nhandbrake={\n'
            '"deadzone": 0.5,\n'
            '"events": [Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":32,"physical_keycode":0,"key_label":0,"unicode":0,"location":0,"echo":false,"script":null)]\n'
            '}\n'
        )
        if "[input]" in text:
            text = text.replace("[input]", "[input]" + hb_entry, 1)
        else:
            text += "\n[input]" + hb_entry

    if "\nnitro=" not in text:
        nt_entry = (
            '\nnitro={\n'
            '"deadzone": 0.5,\n'
            '"events": [Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":4194325,"physical_keycode":0,"key_label":0,"unicode":0,"location":0,"echo":false,"script":null)]\n'
            '}\n'
        )
        if "[input]" in text:
            text = text.replace("[input]", "[input]" + nt_entry, 1)

    render_settings = [
        ("lights_and_shadows/directional_shadow/size", "4096"),
        ("anti_aliasing/quality/use_taa", "true"),
        ("textures/default_filters/anisotropic_filtering_level", "3"),
    ]
    if "[rendering]" not in text:
        text += "\n[rendering]\n\n"
    for k, v in render_settings:
        if k not in text:
            text = text.replace("[rendering]", f"[rendering]\n\n{k}={v}", 1)

    pg.write_text(text, encoding="utf-8")
    print("[PATCH] project.godot updated with layers 1/2/4/5, handbrake/nitro, TAA & 4096 shadows.")


def patch_player_controller():
    pc = ROOT / "scripts/player/player_controller.gd"
    if not pc.exists():
        print("[SKIP] scripts/player/player_controller.gd not found.")
        return
    text = pc.read_text(encoding="utf-8")
    changed = False

    if "player_on_foot" not in text:
        text = re.sub(
            r"(func _ready\(\)[^\n]*\n)",
            r'\1\tadd_to_group(&"player_on_foot")\n',
            text,
            count=1,
        )
        changed = True

    if "func apply_knockback" not in text:
        text += (
            "\nvar _knockback_stun: float = 0.0\n\n"
            "func apply_knockback(v: Vector3) -> void:\n"
            "\tvelocity += v\n"
            "\t_knockback_stun = 0.6\n"
        )
        changed = True

    if changed:
        pc.write_text(text, encoding="utf-8")
        print("[PATCH] scripts/player/player_controller.gd updated with player_on_foot group + apply_knockback.")
    else:
        print("[OK] scripts/player/player_controller.gd already patched.")


if __name__ == "__main__":
    patch_project_godot()
    patch_player_controller()
