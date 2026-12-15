## Iron Bay Street Missions & COD-Style FPS Zombie Survival v1.0.0.
## Plug-in ActivityModule: zero frozen core edits, --disable-module=street_missions safe.
## Hotkeys:
##   M = Open Mission Board (Dead Bay FPS Zombies, Street Circuit Time Trial, Waterfront Bounty, Midtown Courier)
##   Z = Quick-Launch COD-Style FPS Zombie Survival Wave Mode!
extends "res://scripts/core/activity_module.gd"

const EnemyScript = preload("res://modules/street_missions/sm_enemy.gd")
const VERSION: String = "1.1.0"
const MANIFEST_PATH: String = "res://modules/street_missions/module.json"
const MENU_ACTION: String = "missions_menu"
const ZOMBIE_ACTION: String = "zombie_quick_start"
const BUY_ACTION: String = "zombie_buy"
const SFX_RATE: int = 22050
const MYSTERY_WEAPONS: PackedStringArray = ["auto_shotgun", "battle_rifle", "lmg", "minigun", "dmr", "gl", "railgun", "ray_gun"]

# 8-gate street circuit using the v1.11 aligned continuous 7x6 city street grid
const CIRCUIT_GATES: Array[Vector3] = [
	Vector3(-38.0, 0.2, 58.0),
	Vector3(-38.0, 0.2, -90.0),
	Vector3(110.0, 0.2, -90.0),
	Vector3(110.0, 0.2, -16.0),
	Vector3(258.0, 0.2, -16.0),
	Vector3(258.0, 0.2, 132.0),
	Vector3(36.0, 0.2, 132.0),
	Vector3(36.0, 0.2, 58.0),
]

const COURIER_DROPS: Array[Vector3] = [
	Vector3(184.0, 0.2, -16.0),
	Vector3(332.0, 0.2, 58.0),
	Vector3(258.0, 0.2, 132.0),
	Vector3(36.0, 0.2, -90.0),
]

const ZOMBIE_ARENA_CENTER := Vector3(-18.0, 0.2, 58.0)
const BOUNTY_CENTER := Vector3(-48.0, 0.2, 118.0)

var _cfg: Dictionary = {}
var _root: Node = null
var _player: CharacterBody3D = null
var _arsenal: Node = null
var _fps_mod: Node = null
var _police: Node = null
var _bound: bool = false
var _paused: bool = false
var _rng := RandomNumberGenerator.new()

# Active mission state
var _active_mode: String = ""        # "", "zombies", "circuit", "bounty", "courier"
var _mission_holder: Node3D = null
var _enemies: Array[Node3D] = []
var _pickups: Array[Dictionary] = [] # {node, kind, pos, t}
var _beacon: Node3D = null
var _beacon_ring: MeshInstance3D = null
var _beacon_t: float = 0.0

# Zombie survival state
var _z_wave: int = 0
var _z_to_spawn: int = 0
var _z_spawn_cd: float = 0.0
var _z_intermission: float = 0.0
var _z_kills: int = 0
var _z_points: int = 0
var _z_pap_tier: int = 0
var _z_best_wave: int = 0
var _z_local_hp: float = 100.0
var _z_stations: Array[Dictionary] = []  # {kind, pos, cost, label}
var _near_station: Dictionary = {}

# Gate / Bounty / Courier state
var _gate_idx: int = 0
var _timer_left: float = 0.0
var _bounty_left: int = 0

# Audio & HUD
var _sfx: AudioStreamPlayer = null
var _snd_wave: AudioStreamWAV = null
var _snd_buy: AudioStreamWAV = null
var _hud: CanvasLayer = null
var _menu_panel: PanelContainer = null
var _menu_open: bool = false
var _status_card: PanelContainer = null
var _status_title: Label = null
var _status_body: Label = null
var _buy_panel: PanelContainer = null
var _buy_label: Label = null
var _damage_flash: ColorRect = null
var _damage_flash_a: float = 0.0


func _init() -> void:
	module_id = "street_missions"
	display_name = "Street Missions & Dead Bay Zombies"
	version = VERSION


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_rng.randomize()
	var manifest: Dictionary = _read_json(MANIFEST_PATH)
	_cfg = manifest.get("settings", {})
	_register_key(MENU_ACTION, KEY_M)
	_register_key(ZOMBIE_ACTION, KEY_Z)
	_register_key(BUY_ACTION, KEY_U)
	_build_sfx()
	_build_hud()
	print("StreetMissions v%s: module loaded (M = Mission Board, Z = FPS Zombies, U = Zombie Stations)" % VERSION)


func _exit_tree() -> void:
	if is_instance_valid(_sfx):
		_sfx.stop()
		_sfx.stream = null


func register_world_nodes(root: Node) -> void:
	_root = root
	_bound = false
	_clear_active_mission(false)
	call_deferred("_bind")


func _bind() -> void:
	if not is_inside_tree():
		return
	_bound = true
	_find_refs()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("pause_toggled") and not bus.is_connected("pause_toggled", _on_pause):
		bus.connect("pause_toggled", _on_pause)


func _on_pause(p: bool) -> void:
	_paused = p
	if p and _menu_open:
		_set_menu_open(false)


func _find_refs() -> void:
	var tree: SceneTree = get_tree()
	_player = null
	for n in tree.get_nodes_in_group("player"):
		if n is CharacterBody3D:
			_player = n as CharacterBody3D
			break
	var reg: Node = get_node_or_null("/root/ModuleRegistry")
	if reg != null and reg.has_method("get_module"):
		_arsenal = reg.call("get_module", "arsenal") as Node
		_fps_mod = reg.call("get_module", "first_person") as Node
		_police = reg.call("get_module", "police_v2") as Node


func save_state() -> Dictionary:
	return {"zombie_best_wave": _z_best_wave}


func load_state(data: Dictionary) -> void:
	if data is Dictionary:
		_z_best_wave = int(data.get("zombie_best_wave", 0))


# ======================================================================
# Input
# ======================================================================

func _unhandled_input(event: InputEvent) -> void:
	if not _bound or _paused:
		return
	if event.is_action_pressed(MENU_ACTION):
		_set_menu_open(not _menu_open)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(ZOMBIE_ACTION):
		if _active_mode == "zombies":
			_notify("Dead Bay Zombies already active — press M to leave or switch missions.")
		else:
			start_zombie_survival()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(BUY_ACTION) and _active_mode == "zombies" and not _near_station.is_empty():
		_buy_zombie_station(_near_station)
		get_viewport().set_input_as_handled()


# ======================================================================
# Mission Launchers
# ======================================================================

func start_zombie_survival() -> void:
	_set_menu_open(false)
	_clear_active_mission(false)
	_find_refs()
	if not is_instance_valid(_root) or not is_instance_valid(_player):
		return
	_ensure_on_foot_at(ZOMBIE_ARENA_CENTER)
	_active_mode = "zombies"
	_z_wave = 0
	_z_kills = 0
	_z_points = 300
	_z_pap_tier = 0
	_z_local_hp = 100.0
	_prepare_holder()
	_build_zombie_arena()
	_clear_wanted()
	if is_instance_valid(_police) and _police.has_method("heal_player"):
		_police.call("heal_player", 100.0)
	if is_instance_valid(_arsenal):
		if _arsenal.has_method("grant_weapon"):
			_arsenal.call("grant_weapon", "shotgun")
			_arsenal.call("grant_weapon", "rifle")
		if _arsenal.has_method("refill_ammo"):
			_arsenal.call("refill_ammo")
	if bool(_cfg.get("zombie_auto_fps", true)) and is_instance_valid(_fps_mod) and _fps_mod.has_method("set_fps_enabled"):
		_fps_mod.call("set_fps_enabled", true, true)
	# Place glowing supply crate at arena center
	_spawn_pickup(ZOMBIE_ARENA_CENTER + Vector3(4.0, 0.0, 0.0), "ammo", 999.0)
	_begin_next_zombie_wave()
	_notify("DEAD BAY: FPS ZOMBIE OUTBREAK! Earn pts for Mystery Box & Pack-a-Punch [U] | Q = FPS | M = Menu", 5.0)


func start_street_circuit() -> void:
	_set_menu_open(false)
	_clear_active_mission(false)
	_find_refs()
	if not is_instance_valid(_root):
		return
	_active_mode = "circuit"
	_gate_idx = 0
	_timer_left = 135.0
	_prepare_holder()
	_build_beacon(Color(0.15, 0.92, 1.0))
	_move_beacon(CIRCUIT_GATES[0])
	_notify("IRON BAY STREET CIRCUIT started! Hit all 8 checkpoints (+$1,800).", 4.0)


func start_waterfront_bounty() -> void:
	_set_menu_open(false)
	_clear_active_mission(false)
	_find_refs()
	if not is_instance_valid(_root) or not is_instance_valid(_player):
		return
	_ensure_on_foot_at(BOUNTY_CENTER + Vector3(14.0, 0.0, -24.0))
	_active_mode = "bounty"
	_timer_left = 150.0
	_prepare_holder()
	if is_instance_valid(_arsenal) and _arsenal.has_method("refill_ammo"):
		_arsenal.call("refill_ammo")
	var offsets: Array[Vector3] = [
		Vector3(-6.0, 0.2, 0.0), Vector3(6.0, 0.2, 4.0), Vector3(-10.0, 0.2, 12.0),
		Vector3(4.0, 0.2, 16.0), Vector3(-2.0, 0.2, 24.0), Vector3(10.0, 0.2, 10.0),
	]
	_bounty_left = offsets.size()
	for off in offsets:
		_spawn_enemy("syndicate", 1.0, BOUNTY_CENTER + off)
	_build_beacon(Color(1.0, 0.32, 0.24))
	_move_beacon(BOUNTY_CENTER + Vector3(0.0, 0.0, 10.0))
	_notify("WATERFRONT BOUNTY: Eliminate all %d syndicate hostiles (+$2,200)!" % _bounty_left, 4.0)


func start_midtown_courier() -> void:
	_set_menu_open(false)
	_clear_active_mission(false)
	_find_refs()
	if not is_instance_valid(_root):
		return
	_active_mode = "courier"
	_gate_idx = 0
	_timer_left = 150.0
	_prepare_holder()
	_build_beacon(Color(1.0, 0.80, 0.22))
	_move_beacon(COURIER_DROPS[0])
	_notify("MIDTOWN HEIST DROP: Hit all 4 downtown drop zones (+$2,000)!", 4.0)


func abort_mission() -> void:
	var was: String = _active_mode
	_clear_active_mission(true)
	_set_menu_open(false)
	if not was.is_empty():
		_notify("Mission ended — back to Iron Bay Free Roam.")


# ======================================================================
# Per-Frame Update
# ======================================================================

func _process(delta: float) -> void:
	if _damage_flash_a > 0.0 and is_instance_valid(_damage_flash):
		_damage_flash_a = maxf(0.0, _damage_flash_a - delta * 2.2)
		_damage_flash.color.a = _damage_flash_a

	if not _bound or _paused or _active_mode.is_empty():
		if is_instance_valid(_status_card):
			_status_card.visible = false
		if is_instance_valid(_buy_panel):
			_buy_panel.visible = false
		return

	if is_instance_valid(_status_card):
		_status_card.visible = true

	if is_instance_valid(_beacon):
		_beacon_t += delta
		if is_instance_valid(_beacon_ring):
			_beacon_ring.rotation.y = _beacon_t * 1.8

	match _active_mode:
		"zombies":
			_tick_zombies(delta)
		"circuit":
			_tick_gates(delta, CIRCUIT_GATES, 1800, "IRON BAY STREET CIRCUIT")
		"courier":
			_tick_gates(delta, COURIER_DROPS, 2000, "MIDTOWN HEIST DROP")
		"bounty":
			_tick_bounty(delta)


func _tick_zombies(delta: float) -> void:
	# Clean freed enemies
	var alive: Array[Node3D] = []
	for e in _enemies:
		if is_instance_valid(e) and not bool(e.get("_dead")):
			alive.append(e)
	_enemies = alive

	if _z_intermission > 0.0:
		_z_intermission -= delta
		if _z_intermission <= 0.0:
			_begin_next_zombie_wave()
	else:
		var max_active: int = int(_cfg.get("max_active_zombies", 14))
		if _z_to_spawn > 0 and _enemies.size() < max_active:
			_z_spawn_cd -= delta
			if _z_spawn_cd <= 0.0:
				_z_spawn_cd = maxf(0.55, 1.35 - float(_z_wave) * 0.08)
				_spawn_wave_zombie()
				_z_to_spawn -= 1
		elif _z_to_spawn <= 0 and _enemies.is_empty():
			var bonus: int = 400 * _z_wave
			_award_cash(bonus)
			_z_best_wave = maxi(_z_best_wave, _z_wave)
			_z_intermission = 5.0
			if is_instance_valid(_arsenal) and _arsenal.has_method("refill_ammo"):
				_arsenal.call("refill_ammo")
			if is_instance_valid(_police) and _police.has_method("heal_player"):
				_police.call("heal_player", 35.0)
			_notify("WAVE %d CLEARED! +$%d | Ammo Refilled | Next wave in 5s..." % [_z_wave, bonus], 4.2)

	_tick_pickups(delta)
	_tick_zombie_stations()
	var rem: int = _enemies.size() + _z_to_spawn
	var pap_txt: String = "  |  PaP T%d" % _z_pap_tier if _z_pap_tier > 0 else ""
	_status_title.text = "DEAD BAY ZOMBIES — WAVE %d%s" % [_z_wave, pap_txt]
	if _z_intermission > 0.0:
		_status_body.text = "NEXT WAVE IN %.1fs  |  KILLS: %d  |  PTS: %d  |  BEST: W%d" % [_z_intermission, _z_kills, _z_points, _z_best_wave]
	else:
		_status_body.text = "ZOMBIES LEFT: %d  |  KILLS: %d  |  PTS: %d  |  [U] Buy  [M] Menu" % [rem, _z_kills, _z_points]


func _begin_next_zombie_wave() -> void:
	_z_wave += 1
	_z_to_spawn = 5 + _z_wave * 3
	_z_spawn_cd = 0.6
	_play_sfx(_snd_wave)
	_notify("WAVE %d INCOMING! (%d Zombies)" % [_z_wave, _z_to_spawn], 3.0)


func _build_zombie_arena() -> void:
	_z_stations.clear()
	if not is_instance_valid(_mission_holder):
		return
	# Tactical cover jersey barriers around the Quarantine Plaza
	var cover_body := StaticBody3D.new()
	cover_body.collision_layer = 1
	cover_body.collision_mask = 0
	_mission_holder.add_child(cover_body)
	var conc := StandardMaterial3D.new()
	conc.albedo_color = Color(0.42, 0.43, 0.45)
	conc.roughness = 0.88
	var stripe := StandardMaterial3D.new()
	stripe.albedo_color = Color(0.95, 0.65, 0.12)
	stripe.emission_enabled = true
	stripe.emission = Color(1.0, 0.42, 0.08)
	stripe.emission_energy_multiplier = 1.6
	for spec in [
		[Vector3(-8.0, 0.55, -8.0), Vector3(4.2, 1.1, 0.65)],
		[Vector3(8.0, 0.55, -8.0), Vector3(4.2, 1.1, 0.65)],
		[Vector3(-8.0, 0.55, 8.0), Vector3(4.2, 1.1, 0.65)],
		[Vector3(8.0, 0.55, 8.0), Vector3(4.2, 1.1, 0.65)],
	]:
		var p: Vector3 = ZOMBIE_ARENA_CENTER + (spec[0] as Vector3)
		var sz: Vector3 = spec[1] as Vector3
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sz
		mi.mesh = bm
		mi.material_override = conc
		mi.position = p
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mission_holder.add_child(mi)
		var top_s := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(sz.x, 0.10, sz.z + 0.04)
		top_s.mesh = sm
		top_s.material_override = stripe
		top_s.position = p + Vector3(0.0, 0.42, 0.0)
		top_s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mission_holder.add_child(top_s)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		cs.position = p
		cover_body.add_child(cs)

	# 3 COD-Style Zombie Point Kiosks (Mystery Box, Pack-a-Punch, Jugger-Med)
	_add_zombie_kiosk("mystery", ZOMBIE_ARENA_CENTER + Vector3(-5.5, 0.0, -3.5), 500, Color(1.0, 0.80, 0.18), "MYSTERY BOX\n500 PTS [U]")
	_add_zombie_kiosk("pap", ZOMBIE_ARENA_CENTER + Vector3(0.0, 0.0, -7.5), 1000, Color(0.70, 0.28, 1.0), "PACK-A-PUNCH\n1000 PTS [U]")
	_add_zombie_kiosk("med", ZOMBIE_ARENA_CENTER + Vector3(5.5, 0.0, -3.5), 350, Color(0.22, 0.96, 0.52), "JUGGER-MED 100% HP\n350 PTS [U]")


func _add_zombie_kiosk(kind: String, pos: Vector3, cost: int, col: Color, sign_txt: String) -> void:
	var k := Node3D.new()
	k.position = pos
	_mission_holder.add_child(k)
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.14, 0.14, 0.18)
	body_mat.metallic = 0.55
	body_mat.roughness = 0.40
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = col
	glow_mat.emission_enabled = true
	glow_mat.emission = col
	glow_mat.emission_energy_multiplier = 3.2
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.5, 1.15, 0.9) if kind == "mystery" else Vector3(1.15, 2.0, 0.9)
	box.mesh = bm
	box.material_override = body_mat
	box.position = Vector3(0.0, bm.size.y * 0.5, 0.0)
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	k.add_child(box)
	var strip := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(bm.size.x + 0.08, 0.14, bm.size.z + 0.08)
	strip.mesh = sm
	strip.material_override = glow_mat
	strip.position = Vector3(0.0, bm.size.y - 0.15, 0.0)
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	k.add_child(strip)
	var lbl := Label3D.new()
	lbl.text = sign_txt
	lbl.font_size = 28
	lbl.outline_size = 8
	lbl.modulate = col
	lbl.position = Vector3(0.0, bm.size.y + 0.72, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	k.add_child(lbl)
	_z_stations.append({"kind": kind, "pos": pos, "cost": cost, "label": sign_txt.replace("\n", " — ")})


func _tick_zombie_stations() -> void:
	_near_station = {}
	if not is_instance_valid(_player) or not is_instance_valid(_buy_panel):
		return
	var ppos: Vector3 = _player.global_position
	var best_d: float = 3.2
	for st in _z_stations:
		var sp: Vector3 = st["pos"] as Vector3
		var d: float = Vector2(ppos.x - sp.x, ppos.z - sp.z).length()
		if d < best_d:
			best_d = d
			_near_station = st
	_buy_panel.visible = not _near_station.is_empty()
	if not _near_station.is_empty():
		var cost: int = int(_near_station["cost"])
		var can: bool = _z_points >= cost
		_buy_label.text = "[U]  %s  (%s)" % [str(_near_station["label"]), "READY!" if can else ("Need %d more pts" % (cost - _z_points))]


func _buy_zombie_station(st: Dictionary) -> void:
	var cost: int = int(st["cost"])
	var kind: String = str(st["kind"])
	if _z_points < cost:
		_notify("Need %d Zombie Points (%d available)." % [cost, _z_points], 2.0)
		return
	if kind == "pap" and _z_pap_tier >= 3:
		_notify("Pack-a-Punch already MAX Tier 3 (2.5x damage)!", 2.2)
		return
	_z_points -= cost
	_play_sfx(_snd_buy)
	match kind:
		"mystery":
			var pick: String = MYSTERY_WEAPONS[_rng.randi() % MYSTERY_WEAPONS.size()]
			if is_instance_valid(_arsenal):
				if _arsenal.has_method("grant_weapon"):
					_arsenal.call("grant_weapon", pick)
				if _arsenal.has_method("_select"):
					_arsenal.call("_select", pick)
				if _arsenal.has_method("refill_ammo"):
					_arsenal.call("refill_ammo")
			_notify("MYSTERY BOX: Rolled %s! Full ammo!" % pick.replace("_", " ").to_upper(), 3.2)
		"pap":
			_z_pap_tier += 1
			var mult: float = 1.0 + float(_z_pap_tier) * 0.5
			for e in _enemies:
				if is_instance_valid(e):
					e.set("damage_mult", mult)
			if is_instance_valid(_arsenal) and _arsenal.has_method("refill_ammo"):
				_arsenal.call("refill_ammo")
			_notify("PACK-A-PUNCH TIER %d! Weapons now deal %.1fx damage!" % [_z_pap_tier, mult], 3.5)
		"med":
			if is_instance_valid(_police) and _police.has_method("heal_player"):
				_police.call("heal_player", 100.0)
			_z_local_hp = 100.0
			_notify("JUGGER-MED: Health restored to 100%!", 2.5)


func _spawn_wave_zombie() -> void:
	if not is_instance_valid(_player):
		return
	var ang: float = _rng.randf() * TAU
	var dist: float = _rng.randf_range(20.0, 34.0)
	var base: Vector3 = _player.global_position
	var pos := Vector3(clampf(base.x + cos(ang) * dist, -44.0, 330.0), 0.3, clampf(base.z + sin(ang) * dist, -165.0, 205.0))
	var kind: String = "shambler"
	var roll: float = _rng.randf()
	if _z_wave >= 3 and roll > 0.80:
		kind = "brute"
	elif _z_wave >= 2 and roll > 0.52:
		kind = "sprinter"
	var wave_scale: float = 1.0 + float(_z_wave - 1) * 0.14
	_spawn_enemy(kind, wave_scale, pos)


func _spawn_enemy(kind: String, wave_scale: float, pos: Vector3) -> void:
	if not is_instance_valid(_mission_holder):
		return
	var en: CharacterBody3D = EnemyScript.new() as CharacterBody3D
	en.position = pos
	_mission_holder.add_child(en)
	en.call("setup", kind, wave_scale, _player)
	if kind != "syndicate" and _z_pap_tier > 0:
		en.set("damage_mult", 1.0 + float(_z_pap_tier) * 0.5)
	en.connect("eliminated", _on_enemy_eliminated)
	en.connect("attacked_player", _on_enemy_attacked_player)
	_enemies.append(en)


func _on_enemy_eliminated(_enemy: Node3D, is_zombie: bool, pos: Vector3) -> void:
	if is_zombie:
		_z_kills += 1
		_z_points += 80
		if _rng.randf() < 0.28:
			_spawn_pickup(pos + Vector3(0.0, 0.1, 0.0), "health" if _rng.randf() < 0.5 else "ammo", 22.0)
	else:
		_bounty_left = maxi(0, _bounty_left - 1)
		if _active_mode == "bounty" and _bounty_left <= 0:
			_award_cash(2200)
			_notify("WATERFRONT BOUNTY COMPLETE! +$2,200", 4.5)
			_clear_active_mission(false)


func _on_enemy_attacked_player(damage: float) -> void:
	_damage_flash_a = 0.42
	if is_instance_valid(_police) and _police.has_method("_damage_player"):
		_police.call("_damage_player", damage)
		if _police.has_method("get_player_hp") and float(_police.call("get_player_hp")) <= 1.0:
			if _active_mode == "zombies":
				_notify("OVERRUN ON WAVE %d! Kills: %d | Score: %d" % [_z_wave, _z_kills, _z_points], 5.0)
			else:
				_notify("MISSION FAILED — Downed in combat.", 4.0)
			_clear_active_mission(false)
	else:
		_z_local_hp -= damage
		if _z_local_hp <= 0.0:
			_notify("OVERRUN ON WAVE %d! Kills: %d" % [_z_wave, _z_kills], 4.5)
			_clear_active_mission(false)


func _tick_gates(delta: float, gates: Array[Vector3], reward: int, title: String) -> void:
	_timer_left -= delta
	if _timer_left <= 0.0:
		_notify("%s FAILED — Time expired!" % title, 3.5)
		_clear_active_mission(false)
		return
	var actor: Node3D = _active_actor()
	if actor == null:
		return
	var target: Vector3 = gates[_gate_idx]
	var dist: float = Vector2(actor.global_position.x - target.x, actor.global_position.z - target.z).length()
	if dist <= 9.0:
		_gate_idx += 1
		if _gate_idx >= gates.size():
			_award_cash(reward)
			_notify("%s COMPLETE! +$%d" % [title, reward], 4.5)
			_clear_active_mission(false)
			return
		_move_beacon(gates[_gate_idx])
		_notify("Checkpoint %d/%d!" % [_gate_idx, gates.size()], 1.6)
	_status_title.text = "%s — GATE %d/%d" % [title, _gate_idx + 1, gates.size()]
	_status_body.text = "DISTANCE: %d m  |  TIME: %d:%02d  |  [M] Mission Menu" % [int(round(dist)), int(_timer_left) / 60, int(_timer_left) % 60]


func _tick_bounty(delta: float) -> void:
	_timer_left -= delta
	if _timer_left <= 0.0:
		_notify("WATERFRONT BOUNTY FAILED — Time expired!", 3.5)
		_clear_active_mission(false)
		return
	_status_title.text = "WATERFRONT BOUNTY"
	_status_body.text = "HOSTILES LEFT: %d  |  TIME: %d:%02d  |  [M] Mission Menu" % [_bounty_left, int(_timer_left) / 60, int(_timer_left) % 60]


func _spawn_pickup(pos: Vector3, kind: String, life: float) -> void:
	if not is_instance_valid(_mission_holder):
		return
	var node := Node3D.new()
	node.position = Vector3(pos.x, 0.55, pos.z)
	var col: Color = Color(0.20, 1.0, 0.50) if kind == "health" else Color(1.0, 0.78, 0.20)
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 2.8
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.55, 0.45, 0.55)
	mi.mesh = bm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mi)
	var lbl := Label3D.new()
	lbl.text = "+40 HP" if kind == "health" else "MAX AMMO"
	lbl.font_size = 24
	lbl.outline_size = 6
	lbl.modulate = col
	lbl.position = Vector3(0.0, 0.7, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	node.add_child(lbl)
	_mission_holder.add_child(node)
	_pickups.append({"node": node, "kind": kind, "pos": pos, "t": life})


func _tick_pickups(delta: float) -> void:
	if not is_instance_valid(_player):
		return
	var kept: Array[Dictionary] = []
	for pk in _pickups:
		var nd: Node3D = pk["node"] as Node3D
		var t: float = float(pk["t"]) - delta
		pk["t"] = t
		if t <= 0.0 or not is_instance_valid(nd):
			if is_instance_valid(nd):
				nd.queue_free()
			continue
		nd.rotation.y += delta * 2.2
		var d: float = Vector2(_player.global_position.x - nd.global_position.x, _player.global_position.z - nd.global_position.z).length()
		if d < 2.2:
			if str(pk["kind"]) == "health":
				if is_instance_valid(_police) and _police.has_method("heal_player"):
					_police.call("heal_player", 40.0)
				_z_local_hp = minf(100.0, _z_local_hp + 40.0)
				_notify("MEDKIT PICKUP: +40 Health!", 1.8)
			else:
				if is_instance_valid(_arsenal) and _arsenal.has_method("refill_ammo"):
					_arsenal.call("refill_ammo")
				_notify("MAX AMMO REFILLED!", 1.8)
			if t < 500.0:
				nd.queue_free()
				continue
			else:
				pk["t"] = 999.0
		kept.append(pk)
	_pickups = kept


# ======================================================================
# Helpers & HUD
# ======================================================================

func _prepare_holder() -> void:
	if is_instance_valid(_mission_holder):
		_mission_holder.queue_free()
	_mission_holder = Node3D.new()
	_mission_holder.name = "StreetMissionsRuntime"
	_root.add_child(_mission_holder)


func _clear_active_mission(restore_hp: bool) -> void:
	_active_mode = ""
	_enemies.clear()
	_pickups.clear()
	_z_stations.clear()
	_near_station = {}
	_beacon = null
	_beacon_ring = null
	if is_instance_valid(_mission_holder):
		_mission_holder.queue_free()
		_mission_holder = null
	if restore_hp and is_instance_valid(_police) and _police.has_method("heal_player"):
		_police.call("heal_player", 100.0)


func _build_beacon(col: Color) -> void:
	if not is_instance_valid(_mission_holder):
		return
	_beacon = Node3D.new()
	_beacon.name = "StreetMissionBeacon"
	_mission_holder.add_child(_beacon)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col.r, col.g, col.b, 0.36)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 2.4
	var pillar := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.4
	cm.bottom_radius = 1.6
	cm.height = 36.0
	cm.radial_segments = 16
	pillar.mesh = cm
	pillar.material_override = m
	pillar.position = Vector3(0.0, 18.0, 0.0)
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.add_child(pillar)
	_beacon_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 4.2
	tm.outer_radius = 4.6
	tm.rings = 32
	tm.ring_segments = 6
	_beacon_ring.mesh = tm
	_beacon_ring.material_override = m
	_beacon_ring.position = Vector3(0.0, 0.25, 0.0)
	_beacon_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.add_child(_beacon_ring)


func _move_beacon(pos: Vector3) -> void:
	if is_instance_valid(_beacon):
		_beacon.global_position = Vector3(pos.x, 0.0, pos.z)


func _ensure_on_foot_at(pos: Vector3) -> void:
	if not is_instance_valid(_player):
		return
	if ("in_vehicle" in _player) and bool(_player.get("in_vehicle")):
		var prev_v: Variant = _player.get("current_vehicle") if ("current_vehicle" in _player) else null
		if is_instance_valid(prev_v) and _player.has_method("_release_vehicle"):
			_player.call("_release_vehicle", prev_v)
		if _player.has_method("_force_exit_cleanup"):
			_player.call("_force_exit_cleanup")
		var eb: Node = get_node_or_null("/root/EventBus")
		if eb != null and eb.has_signal("player_exited_vehicle"):
			eb.emit_signal("player_exited_vehicle", prev_v)
	_player.global_position = pos + Vector3(0.0, 0.4, 0.0)
	_player.velocity = Vector3.ZERO
	_player.reset_physics_interpolation()


func _active_actor() -> Node3D:
	var v: Node3D = get_tree().get_first_node_in_group("player_vehicle") as Node3D
	if v != null:
		return v
	return _player


func _clear_wanted() -> void:
	var wc: Node = get_tree().get_first_node_in_group("wanted_controller")
	if wc != null and wc.has_method("clear_wanted"):
		wc.call("clear_wanted")


func _award_cash(amount: int) -> void:
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("add_cash"):
		sm.call("add_cash", amount)
		if sm.has_method("save_game"):
			sm.call("save_game")


func _build_sfx() -> void:
	_snd_wave = _make_tone(0.55, 190.0, 310.0, 0.36)
	_snd_buy = _make_tone(0.24, 520.0, 1040.0, 0.34)
	_sfx = AudioStreamPlayer.new()
	if AudioServer.get_bus_index(&"UI") >= 0:
		_sfx.bus = &"UI"
	add_child(_sfx)


func _make_tone(dur: float, f0: float, f1: float, gain: float) -> AudioStreamWAV:
	var n: int = int(SFX_RATE * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var ph: float = 0.0
	for i in range(n):
		var u: float = float(i) / float(maxi(1, n))
		var freq: float = lerpf(f0, f1, u)
		ph += TAU * freq / float(SFX_RATE)
		var env: float = sin(PI * u) * gain
		var s: float = (sin(ph) * 0.7 + sin(ph * 1.5) * 0.3) * env
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SFX_RATE
	w.data = data
	return w


func _play_sfx(stream: AudioStreamWAV) -> void:
	if is_instance_valid(_sfx) and stream != null and DisplayServer.get_name() != "headless":
		_sfx.stream = stream
		_sfx.play()


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "StreetMissionsHUD"
	_hud.layer = 16
	add_child(_hud)

	_damage_flash = ColorRect.new()
	_damage_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_flash.color = Color(0.85, 0.05, 0.05, 0.0)
	_damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_damage_flash)

	# Top-right compact Mission / Zombie Wave card
	_status_card = PanelContainer.new()
	_status_card.anchor_left = 1.0
	_status_card.anchor_right = 1.0
	_status_card.anchor_top = 0.0
	_status_card.anchor_bottom = 0.0
	_status_card.offset_left = -430.0
	_status_card.offset_right = -20.0
	_status_card.offset_top = 64.0
	_status_card.offset_bottom = 128.0
	_status_card.visible = false
	_status_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st_sb := StyleBoxFlat.new()
	st_sb.bg_color = Color(0.05, 0.05, 0.09, 0.82)
	st_sb.border_color = Color(1.0, 0.30, 0.28, 0.85)
	st_sb.set_border_width_all(2)
	st_sb.set_corner_radius_all(6)
	st_sb.content_margin_left = 12.0
	st_sb.content_margin_right = 12.0
	st_sb.content_margin_top = 6.0
	st_sb.content_margin_bottom = 6.0
	_status_card.add_theme_stylebox_override("panel", st_sb)
	_hud.add_child(_status_card)

	var svb := VBoxContainer.new()
	svb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_card.add_child(svb)
	_status_title = Label.new()
	_status_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_title.add_theme_font_size_override("font_size", 15)
	_status_title.add_theme_color_override("font_color", Color(1.0, 0.42, 0.36))
	_status_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svb.add_child(_status_title)
	_status_body = Label.new()
	_status_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_body.add_theme_font_size_override("font_size", 12)
	_status_body.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0))
	_status_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svb.add_child(_status_body)

	# Bottom-center Zombie Station buy prompt [U]
	_buy_panel = PanelContainer.new()
	_buy_panel.anchor_left = 0.5
	_buy_panel.anchor_right = 0.5
	_buy_panel.anchor_top = 1.0
	_buy_panel.anchor_bottom = 1.0
	_buy_panel.offset_left = -255.0
	_buy_panel.offset_right = 255.0
	_buy_panel.offset_top = -170.0
	_buy_panel.offset_bottom = -130.0
	_buy_panel.visible = false
	_buy_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buy_panel.add_theme_stylebox_override("panel", st_sb)
	_hud.add_child(_buy_panel)
	_buy_label = Label.new()
	_buy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_buy_label.add_theme_font_size_override("font_size", 15)
	_buy_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.36))
	_buy_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buy_panel.add_child(_buy_label)

	# Centered Mission Board Modal [M]
	_menu_panel = PanelContainer.new()
	_menu_panel.set_anchors_preset(Control.PRESET_CENTER)
	_menu_panel.offset_left = -260.0
	_menu_panel.offset_right = 260.0
	_menu_panel.offset_top = -205.0
	_menu_panel.offset_bottom = 205.0
	_menu_panel.visible = false
	var msb := StyleBoxFlat.new()
	msb.bg_color = Color(0.05, 0.07, 0.11, 0.94)
	msb.border_color = Color(0.95, 0.72, 0.28, 0.90)
	msb.set_border_width_all(2)
	msb.set_corner_radius_all(10)
	msb.content_margin_left = 20.0
	msb.content_margin_right = 20.0
	msb.content_margin_top = 16.0
	msb.content_margin_bottom = 16.0
	_menu_panel.add_theme_stylebox_override("panel", msb)
	_hud.add_child(_menu_panel)

	var mvb := VBoxContainer.new()
	mvb.add_theme_constant_override("separation", 10)
	_menu_panel.add_child(mvb)

	var hdr := Label.new()
	hdr.text = "IRON BAY MISSION BOARD  [M]"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_size_override("font_size", 20)
	hdr.add_theme_color_override("font_color", Color(0.98, 0.80, 0.34))
	mvb.add_child(hdr)

	var sub := Label.new()
	sub.text = "Select a contract or press [Z] anytime for FPS Zombie Survival"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.74, 0.80, 0.88))
	mvb.add_child(sub)

	_add_menu_btn(mvb, "DEAD BAY: FPS ZOMBIE OUTBREAK [Z]  (+$400/Wave, Auto-FPS)", start_zombie_survival)
	_add_menu_btn(mvb, "IRON BAY STREET CIRCUIT  (8-Gate Time Trial, +$1,800)", start_street_circuit)
	_add_menu_btn(mvb, "WATERFRONT BOUNTY  (Eliminate 6 Hostiles, +$2,200)", start_waterfront_bounty)
	_add_menu_btn(mvb, "MIDTOWN HEIST DROP  (4-Stop East City Run, +$2,000)", start_midtown_courier)
	_add_menu_btn(mvb, "End Current Mission / Free Roam", abort_mission)
	_add_menu_btn(mvb, "Close [M]", func(): _set_menu_open(false))


func _add_menu_btn(parent: VBoxContainer, label: String, cb: Callable) -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(0.0, 38.0)
	btn.pressed.connect(cb)
	parent.add_child(btn)


func _set_menu_open(open: bool) -> void:
	_menu_open = open
	if is_instance_valid(_menu_panel):
		_menu_panel.visible = open
	if open and DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _register_key(action_name: String, kc: Key) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
		var ev := InputEventKey.new()
		ev.keycode = kc
		InputMap.action_add_event(action_name, ev)


func _notify(msg: String, dur: float = 3.0) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, dur)


func _read_json(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed as Dictionary if parsed is Dictionary else {}
