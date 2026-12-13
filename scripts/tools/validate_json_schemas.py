import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA_DIR = ROOT / "data"

MISSION_ID_RE = re.compile(r"^m[0-9]{2}_[a-z0-9_]+$")
VEHICLE_ID_RE = re.compile(r"^[a-z0-9_]+$")
VALID_OBJ_TYPES = {"reach_point", "enter_vehicle", "deliver_vehicle", "evade_heat"}
VALID_VEH_CLASSES = {"sedan", "sport", "muscle", "suv_truck", "service"}


def is_vec3(val: object) -> bool:
    return (
        isinstance(val, list)
        and len(val) == 3
        and all(isinstance(x, (int, float)) and not isinstance(x, bool) for x in val)
    )


def validate_mission(path: Path) -> list[str]:
    errors: list[str] = []
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        return [f"{path}: root must be an object"]

    req = [
        "mission_id",
        "title",
        "district_id",
        "giver_npc",
        "start_pos",
        "max_wanted_tier",
        "reward_cash",
        "objectives",
    ]
    for k in req:
        if k not in data:
            errors.append(f"{path}: missing required key '{k}'")

    allowed = set(req) | {"time_limit_sec"}
    extra = set(data.keys()) - allowed
    if extra:
        errors.append(f"{path}: unexpected keys {sorted(extra)}")

    if "mission_id" in data and (
        not isinstance(data["mission_id"], str) or not MISSION_ID_RE.match(data["mission_id"])
    ):
        errors.append(f"{path}: invalid mission_id '{data.get('mission_id')}'")

    if "start_pos" in data and not is_vec3(data["start_pos"]):
        errors.append(f"{path}: start_pos must be a 3-number list")

    if "max_wanted_tier" in data and (
        type(data["max_wanted_tier"]) is not int or not (0 <= data["max_wanted_tier"] <= 5)
    ):
        errors.append(f"{path}: max_wanted_tier must be int 0..5")

    if "reward_cash" in data and (
        type(data["reward_cash"]) is not int or data["reward_cash"] < 0
    ):
        errors.append(f"{path}: reward_cash must be non-negative int")

    objs = data.get("objectives")
    if not isinstance(objs, list) or len(objs) < 1:
        errors.append(f"{path}: objectives must be a non-empty list")
    else:
        for idx, obj in enumerate(objs):
            if not isinstance(obj, dict):
                errors.append(f"{path}: objectives[{idx}] must be an object")
                continue
            for oreq in ("step_id", "type", "target_pos", "radius_m", "next_step_id"):
                if oreq not in obj:
                    errors.append(f"{path}: objectives[{idx}] missing '{oreq}'")
            oallowed = {"step_id", "type", "target_pos", "radius_m", "required_vehicle_id", "next_step_id"}
            oextra = set(obj.keys()) - oallowed
            if oextra:
                errors.append(f"{path}: objectives[{idx}] unexpected keys {sorted(oextra)}")
            if obj.get("type") not in VALID_OBJ_TYPES:
                errors.append(f"{path}: objectives[{idx}] invalid type '{obj.get('type')}'")
            if not is_vec3(obj.get("target_pos")):
                errors.append(f"{path}: objectives[{idx}] target_pos must be 3 numbers")
            rad = obj.get("radius_m")
            if not isinstance(rad, (int, float)) or isinstance(rad, bool) or rad <= 0:
                errors.append(f"{path}: objectives[{idx}] radius_m must be > 0")
            nxt = obj.get("next_step_id")
            if nxt is not None and not isinstance(nxt, str):
                errors.append(f"{path}: objectives[{idx}] next_step_id must be string or null")

    return errors


def validate_vehicle(path: Path) -> list[str]:
    errors: list[str] = []
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        return [f"{path}: root must be an object"]

    req = [
        "vehicle_id",
        "display_name",
        "class",
        "mass_kg",
        "max_speed_mps",
        "engine_force_n",
        "brake_force_n",
        "max_steer_deg",
        "grip_lateral",
        "camera_distance_m",
        "seat_offsets",
    ]
    for k in req:
        if k not in data:
            errors.append(f"{path}: missing required key '{k}'")

    extra = set(data.keys()) - set(req)
    if extra:
        errors.append(f"{path}: unexpected keys {sorted(extra)}")

    if not isinstance(data.get("vehicle_id"), str) or not VEHICLE_ID_RE.match(data["vehicle_id"]):
        errors.append(f"{path}: invalid vehicle_id '{data.get('vehicle_id')}'")

    if data.get("class") not in VALID_VEH_CLASSES:
        errors.append(f"{path}: invalid class '{data.get('class')}'")

    seats = data.get("seat_offsets")
    if not isinstance(seats, dict) or not is_vec3(seats.get("driver")):
        errors.append(f"{path}: seat_offsets.driver must be a 3-number list")
    else:
        for seat_name, coords in seats.items():
            if not is_vec3(coords):
                errors.append(f"{path}: seat_offsets.{seat_name} must be a 3-number list")

    return errors


def main() -> int:
    all_errors: list[str] = []
    for p in sorted((DATA_DIR / "missions").glob("*.json")):
        all_errors.extend(validate_mission(p))
    for p in sorted((DATA_DIR / "vehicles").glob("*.json")):
        all_errors.extend(validate_vehicle(p))

    if all_errors:
        for err in all_errors:
            print(f"[FAIL] {err}", file=sys.stderr)
        return 1

    print("[OK] All v0.1 mission and vehicle JSON files passed validation.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
