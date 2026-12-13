## Arsenal v1.2 (Claude, 2026-12-12): drop-in on-foot weapons for Iron Bay.
## Rebuilt from the Dec 10 arsenal draft to fit the real module system:
## extends scripts/core/activity_module.gd, binds in register_world_nodes(root), uses EventBus
## (notify, player_entered/exited_vehicle, pause_toggled) and save_state()/load_state().
## Hitscan from the camera centre, pooled tracers and impacts (unshaded, no shadows), splash for
## launchers, take_damage(amount, source) on whatever it hits. Fires only on foot.
## Keys (none of the game's taken keys): left mouse fire, hold V aim, mouse wheel or 1-9 pick,
## T reload, X holster / draw, Y test unlock (all weapons, full ammo; turn off in module.json).
extends "res://scripts/core/activity_module.gd"

const MANIFEST_PATH: String = "res://modules/arsenal/module.json"
const DATA_PATH: String = "res://modules/arsenal/arsenal_weapons.json"
const SELF_BIND_DELAY_SEC: float = 3.0
const TRACER_LIFE: float = 0.1
const IMPACT_LIFE: float = 0.35
const SFX_RATE: int = 22050
const PED_HP: float = 60.0

signal weapon_fired(weapon_id: String)
signal weapon_changed(weapon_id: String)

var _cfg: Dictionary = {}
var _weapons: Dictionary = {}            # id -> data
var _order: PackedStringArray = []       # catalogue order
var _owned: PackedStringArray = []
var _ammo: Dictionary = {}               # id -> {"mag": int, "reserve": int}
var _current: String = ""
var _holstered: bool = false
var _in_vehicle: bool = false
var _paused: bool = false
var _cooldown: float = 0.0
var _reload_left: float = 0.0
var _booted: bool = false
var _bound: bool = false
var _bound_by_host: bool = false
var _root: Node = null
var _player: Node3D = null
var _player_rids: Array[RID] = []
var _wanted: Node = null
var _gun: MeshInstance3D = null
var _flash_mesh: MeshInstance3D = null
var _sfx: Array[AudioStreamPlayer] = []
var _sfx_i: int = 0
var _shot_sounds: Dictionary = {}       # "light" / "heavy" / "boom" / "empty" -> AudioStreamWAV
var _hit_marker_t: float = 0.0
var _logged: Dictionary = {}            # one-time diagnostic lines already printed
var _aiming: bool = false
var _fov_before: float = -1.0
var _rng := RandomNumberGenerator.new()

var _fx_root: Node3D = null
var _tracers: Array[MeshInstance3D] = []
var _tracer_t: Array[float] = []
var _tracer_i: int = 0
var _impacts: Array[MeshInstance3D] = []
var _impact_t: Array[float] = []
var _impact_i: int = 0
var _flash: OmniLight3D = null
var _flash_t: float = 0.0

var _hud: CanvasLayer = null
var _ammo_label: Label = null
var _cross: Label = null


func _init() -> void:
	module_id = "arsenal"
	display_name = "Arsenal"


func _ready() -> void:
	print("Arsenal v1.2: module loaded")
	_boot()


func register_world_nodes(root):
	_bound_by_host = true
	_boot()
	_root = root
	call_deferred("_bind")


# ======================================================================
# Setup
# ======================================================================

func _boot() -> void:
	if _booted:
		return
	_booted = true
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_rng.randomize()
	var manifest: Dictionary = _read_json(MANIFEST_PATH)
	_cfg = manifest.get("settings", {})
	_register_inputs(manifest.get("input_actions", {}))
	var data: Dictionary = _read_json(DATA_PATH)
	for w in data.get("weapons", []):
		if w is Dictionary and w.has("id"):
			_weapons[str(w["id"])] = w
			_order.append(str(w["id"]))
	if _owned.is_empty():
		for id in _cfg.get("starter_loadout", ["pistol"]):
			_grant(str(id), false)
	if _current == "" and not _owned.is_empty():
		_current = _owned[0]
	_build_fx()
	_build_hud()
	if is_inside_tree():
		get_tree().create_timer(SELF_BIND_DELAY_SEC, false).timeout.connect(_self_bind)


func _self_bind() -> void:
	if not _bound_by_host and not _bound:
		_root = get_tree().current_scene
		_bind()


func _bind() -> void:
	if _root == null or not is_instance_valid(_root):
		_root = get_tree().current_scene
	_bound = true
	_find_player()
	_wanted = get_tree().get_first_node_in_group("wanted_controller")
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		_connect(bus, "player_entered_vehicle", _on_entered_vehicle)
		_connect(bus, "player_exited_vehicle", _on_exited_vehicle)
		_connect(bus, "pause_toggled", _on_pause_toggled)
	print("Arsenal v1.2: bound to %s (player %s, %d weapons owned)" % [
		_root.name if _root != null else "nothing", "found" if _player != null else "NOT found", _owned.size()])
	_refresh_hud()


func _connect(src: Node, sig: String, cb: Callable) -> void:
	if src.has_signal(sig) and not src.is_connected(sig, cb):
		src.connect(sig, cb)


func _find_player() -> void:
	_player = null
	var tree: SceneTree = get_tree()
	for n in tree.get_nodes_in_group("player"):
		if n is Node3D and not (n is VehicleBody3D):
			_player = n
			break
	if _player == null and _root != null:
		_player = _root.find_child("Player", true, false) as Node3D
	_player_rids.clear()
	if _player == null:
		return
	var stack: Array[Node] = [_player]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CollisionObject3D:
			_player_rids.append((n as CollisionObject3D).get_rid())
		for c in n.get_children():
			stack.append(c)


func _build_fx() -> void:
	_fx_root = Node3D.new()
	_fx_root.name = "ArsenalFX"
	_fx_root.top_level = true
	add_child(_fx_root)
	var tracer_mat := StandardMaterial3D.new()
	tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer_mat.albedo_color = Color(1.0, 0.9, 0.5, 0.9)
	tracer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var tracer_mesh := BoxMesh.new()
	tracer_mesh.size = Vector3(0.05, 0.05, 1.0)
	tracer_mesh.material = tracer_mat
	for i in range(int(_cfg.get("tracer_pool", 32))):
		var m := MeshInstance3D.new()
		m.mesh = tracer_mesh
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		_fx_root.add_child(m)
		_tracers.append(m)
		_tracer_t.append(0.0)
	var imp_mat := StandardMaterial3D.new()
	imp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	imp_mat.albedo_color = Color(1.0, 0.6, 0.25)
	var imp_mesh := SphereMesh.new()
	imp_mesh.radius = 0.12
	imp_mesh.height = 0.24
	imp_mesh.radial_segments = 8
	imp_mesh.rings = 4
	imp_mesh.material = imp_mat
	for i in range(int(_cfg.get("impact_pool", 32))):
		var m := MeshInstance3D.new()
		m.mesh = imp_mesh
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		_fx_root.add_child(m)
		_impacts.append(m)
		_impact_t.append(0.0)
	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.75, 0.4)
	_flash.omni_range = 4.0
	_flash.light_energy = 0.0
	_flash.shadow_enabled = false
	_flash.visible = false
	_fx_root.add_child(_flash)
	# Muzzle flash you can see from behind the player.
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.8, 0.35)
	var fs := SphereMesh.new()
	fs.radius = 0.14
	fs.height = 0.28
	fs.radial_segments = 8
	fs.rings = 4
	fs.material = fm
	_flash_mesh = MeshInstance3D.new()
	_flash_mesh.mesh = fs
	_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_mesh.visible = false
	_fx_root.add_child(_flash_mesh)
	# Simple gun held at the right hand while a weapon is drawn.
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.08, 0.08, 0.09)
	gm.metallic = 0.6
	gm.roughness = 0.45
	var gb := BoxMesh.new()
	gb.size = Vector3(0.07, 0.11, 0.5)
	gb.material = gm
	_gun = MeshInstance3D.new()
	_gun.mesh = gb
	_gun.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gun.visible = false
	_fx_root.add_child(_gun)
	_build_sfx()


## Gunshot sounds made in code (no audio files): filtered noise with a fast decay.
func _build_sfx() -> void:
	_shot_sounds["light"] = _make_shot(0.18, 26.0, 0.55, 0.9)
	_shot_sounds["heavy"] = _make_shot(0.3, 15.0, 0.35, 1.3)
	_shot_sounds["boom"] = _make_shot(0.7, 6.0, 0.12, 2.6)
	_shot_sounds["empty"] = _make_shot(0.04, 90.0, 0.9, 0.35)
	for i in range(6):
		var sp := AudioStreamPlayer.new()
		sp.volume_db = -4.0
		add_child(sp)
		_sfx.append(sp)


func _make_shot(duration: float, decay: float, lowpass: float, gain: float) -> AudioStreamWAV:
	var n: int = int(SFX_RATE * duration)
	var data := PackedByteArray()
	data.resize(n * 2)
	var prev: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SFX_RATE)
		prev = lerpf(prev, _rng.randf_range(-1.0, 1.0), lowpass)
		var v: float = clampf(prev * exp(-t * decay) * gain, -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SFX_RATE
	wav.stereo = false
	wav.data = data
	return wav


func _play(kind: String) -> void:
	if _sfx.is_empty() or not _shot_sounds.has(kind):
		return
	var sp: AudioStreamPlayer = _sfx[_sfx_i]
	_sfx_i = (_sfx_i + 1) % _sfx.size()
	sp.stream = _shot_sounds[kind]
	sp.pitch_scale = _rng.randf_range(0.92, 1.08)
	sp.play()


func _sound_kind(w: Dictionary) -> String:
	if float(w["splash"]) > 0.0:
		return "boom"
	if float(w["dmg"]) >= 28.0 or int(w["pellets"]) > 1:
		return "heavy"
	return "light"


## Where the gun's barrel ends: right hand, a little ahead of the player, so tracers show from behind.
func _muzzle_point(cam: Camera3D, aim_dir: Vector3) -> Vector3:
	if _player == null:
		return cam.global_position + aim_dir * 1.5
	var right: Vector3 = cam.global_transform.basis.x
	return _player.global_position + Vector3(0, 1.25, 0) + right * 0.38 + aim_dir * 0.75


func _log_once(key: String, line: String) -> void:
	if _logged.has(key):
		return
	_logged[key] = true
	print("Arsenal v1.2: " + line)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "ArsenalHUD"
	_hud.layer = 6
	add_child(_hud)
	_ammo_label = Label.new()
	_ammo_label.anchor_left = 1.0
	_ammo_label.anchor_right = 1.0
	_ammo_label.anchor_top = 1.0
	_ammo_label.anchor_bottom = 1.0
	_ammo_label.offset_left = -360.0
	_ammo_label.offset_right = -24.0
	_ammo_label.offset_top = -124.0
	_ammo_label.offset_bottom = -84.0
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo_label.add_theme_font_size_override("font_size", 20)
	_ammo_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_ammo_label.add_theme_constant_override("outline_size", 6)
	_ammo_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_ammo_label)
	_cross = Label.new()
	_cross.text = "+"
	_cross.set_anchors_preset(Control.PRESET_CENTER)
	_cross.offset_left = -10.0
	_cross.offset_right = 10.0
	_cross.offset_top = -14.0
	_cross.offset_bottom = 14.0
	_cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cross.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cross.add_theme_font_size_override("font_size", 22)
	_cross.add_theme_color_override("font_outline_color", Color.BLACK)
	_cross.add_theme_constant_override("outline_size", 4)
	_cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_cross)


# ======================================================================
# Public API (other modules: shops, missions)
# ======================================================================

func grant_weapon(weapon_id: String) -> bool:
	return _grant(weapon_id, true)


func has_weapon(weapon_id: String) -> bool:
	return _owned.has(weapon_id)


func get_weapon_catalogue() -> Array:
	var out: Array = []
	for id in _order:
		out.append(_weapons[id].duplicate())
	return out


func refill_ammo() -> void:
	for id in _owned:
		_ammo[id] = {"mag": int(_weapons[id]["mag"]), "reserve": int(_weapons[id]["reserve"])}
	_refresh_hud()


func _grant(weapon_id: String, announce: bool) -> bool:
	if not _weapons.has(weapon_id) or _owned.has(weapon_id):
		return false
	_owned.append(weapon_id)
	var w: Dictionary = _weapons[weapon_id]
	_ammo[weapon_id] = {"mag": int(w["mag"]), "reserve": int(w["reserve"])}
	if announce:
		_notify("New weapon: %s" % str(w["name"]))
	return true


# ======================================================================
# ActivityModule hooks
# ======================================================================

func get_hud_summary() -> Dictionary:
	if _current == "":
		return {}
	var a: Dictionary = _ammo.get(_current, {})
	return {"weapon": str(_weapons[_current]["name"]), "mag": int(a.get("mag", 0)), "reserve": int(a.get("reserve", 0))}


func save_state() -> Dictionary:
	return {"owned": Array(_owned), "ammo": _ammo.duplicate(true), "current": _current, "holstered": _holstered}


func load_state(data):
	if not (data is Dictionary) or (data as Dictionary).is_empty():
		return
	var owned: Array = data.get("owned", [])
	if owned.is_empty():
		return
	_owned.clear()
	for id in owned:
		if _weapons.has(str(id)):
			_owned.append(str(id))
	var saved_ammo: Dictionary = data.get("ammo", {})
	for id in _owned:
		var w: Dictionary = _weapons[id]
		var a: Dictionary = saved_ammo.get(id, {})
		_ammo[id] = {"mag": clampi(int(a.get("mag", w["mag"])), 0, int(w["mag"])), "reserve": maxi(0, int(a.get("reserve", w["reserve"])))}
	_current = str(data.get("current", ""))
	if not _owned.has(_current):
		_current = _owned[0] if not _owned.is_empty() else ""
	_holstered = bool(data.get("holstered", false))
	_refresh_hud()


# ======================================================================
# Input and per-frame
# ======================================================================

func _unhandled_input(event: InputEvent) -> void:
	if not _bound or _paused or _in_vehicle:
		return
	if event.is_action_pressed("arsenal_next"):
		_cycle(1)
	elif event.is_action_pressed("arsenal_prev"):
		_cycle(-1)
	elif event.is_action_pressed("arsenal_reload"):
		_start_reload()
	elif event.is_action_pressed("arsenal_holster"):
		_holstered = not _holstered
		_set_aim(false)
		_notify("Weapon holstered" if _holstered else "Weapon drawn: %s" % _weapon_name())
		_refresh_hud()
	elif event.is_action_pressed("arsenal_test_unlock") and bool(_cfg.get("allow_test_unlock_key", true)):
		for id in _order:
			_grant(id, false)
		refill_ammo()
		_notify("Test unlock: all %d weapons, full ammo" % _owned.size())
	elif event is InputEventKey and event.pressed and not event.echo:
		var k: int = (event as InputEventKey).keycode
		if k >= KEY_1 and k <= KEY_9:
			var idx: int = k - KEY_1
			if idx < _owned.size():
				_select(_owned[idx])
	elif event.is_action_pressed("arsenal_fire"):
		if _holstered:
			_log_once("holstered", "fire pressed while holstered (press X or a number key to draw)")
			_notify("Weapon is holstered: press X or 1-9 to draw")
		elif _current != "":
			_try_fire()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_tick_fx(delta)
	if not _bound or _current == "":
		return
	if _player != null and not is_instance_valid(_player):
		_find_player()
	_cooldown = maxf(0.0, _cooldown - delta)
	if _reload_left > 0.0:
		_reload_left -= delta
		if _reload_left <= 0.0:
			_finish_reload()
	var armed: bool = not _in_vehicle and not _holstered and not _paused
	_cross.visible = armed and bool(_cfg.get("show_crosshair", true))
	_ammo_label.visible = not _in_vehicle
	if _hit_marker_t > 0.0:
		_hit_marker_t -= delta
		_cross.modulate = Color(1.0, 0.25, 0.2) if _hit_marker_t > 0.0 else Color.WHITE
	_pose_gun(armed)
	if not armed:
		_set_aim(false)
		return
	_set_aim(Input.is_action_pressed("arsenal_aim"))
	# Automatic weapons keep firing while the button is held.
	if float(_weapons[_current]["rpm"]) >= 400.0 and Input.is_action_pressed("arsenal_fire") and not _mouse_over_ui():
		_try_fire()


func _pose_gun(armed: bool) -> void:
	if _gun == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	_gun.visible = armed and cam != null and _player != null
	if not _gun.visible:
		return
	var aim_dir: Vector3 = -cam.global_transform.basis.z
	var tip: Vector3 = _muzzle_point(cam, aim_dir)
	var length: float = clampf(0.3 + float(_weapons[_current]["range"]) / 900.0, 0.3, 1.0)
	_gun.scale = Vector3(1.0, 1.0, length / 0.5)
	var centre: Vector3 = tip - aim_dir * (length * 0.5)
	var up: Vector3 = Vector3.UP if absf(aim_dir.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	_gun.global_transform = Transform3D(Basis.looking_at(aim_dir, up), centre)
	_gun.scale = Vector3(1.0, 1.0, length / 0.5)


## True while the mouse is over a menu or button (e.g. the TAB Empire menu), so clicks go to the menu.
func _mouse_over_ui() -> bool:
	var vp: Viewport = get_viewport()
	if vp == null or not vp.has_method("gui_get_hovered_control"):
		return false
	var c: Control = vp.call("gui_get_hovered_control") as Control
	return c != null and c.mouse_filter != Control.MOUSE_FILTER_IGNORE and c.is_visible_in_tree()


func _cycle(step: int) -> void:
	if _owned.is_empty():
		return
	var i: int = _owned.find(_current)
	_select(_owned[(i + step + _owned.size()) % _owned.size()])


func _select(weapon_id: String) -> void:
	if weapon_id == _current and not _holstered:
		return
	_current = weapon_id
	_holstered = false
	_reload_left = 0.0
	_cooldown = 0.25
	weapon_changed.emit(_current)
	_refresh_hud()


func _start_reload() -> void:
	if _current == "" or _reload_left > 0.0:
		return
	var a: Dictionary = _ammo[_current]
	var w: Dictionary = _weapons[_current]
	if int(a["mag"]) >= int(w["mag"]) or int(a["reserve"]) <= 0:
		return
	_reload_left = clampf(0.9 + float(w["mag"]) * 0.01, 0.9, 3.0)
	_refresh_hud()


func _finish_reload() -> void:
	var a: Dictionary = _ammo[_current]
	var need: int = int(_weapons[_current]["mag"]) - int(a["mag"])
	var take: int = mini(need, int(a["reserve"]))
	a["mag"] = int(a["mag"]) + take
	a["reserve"] = int(a["reserve"]) - take
	_refresh_hud()


# ======================================================================
# Firing
# ======================================================================

func _try_fire() -> void:
	if _cooldown > 0.0 or _reload_left > 0.0 or _in_vehicle or _paused:
		return
	var a: Dictionary = _ammo[_current]
	if int(a["mag"]) <= 0:
		_play("empty")
		_start_reload()
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		_log_once("nocam", "fire blocked: no active camera")
		return
	var w: Dictionary = _weapons[_current]
	a["mag"] = int(a["mag"]) - 1
	_cooldown = 60.0 / maxf(1.0, float(w["rpm"]))
	var space: PhysicsDirectSpaceState3D = cam.get_world_3d().direct_space_state
	var cam_pos: Vector3 = cam.global_position
	var aim_dir: Vector3 = -cam.global_transform.basis.z
	var muzzle: Vector3 = _muzzle_point(cam, aim_dir)
	var start_along: float = 0.0
	if _player != null:
		start_along = maxf(0.0, (_player.global_position - cam_pos).dot(aim_dir))
	var spread: float = float(w["spread"]) * (0.5 if _aiming else 1.0)
	for p in range(maxi(1, int(w["pellets"]))):
		var dir: Vector3 = _spread_dir(aim_dir, cam, spread)
		var from: Vector3 = cam_pos + dir * start_along
		var to: Vector3 = from + dir * float(w["range"])
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.exclude = _player_rids
		q.collide_with_areas = false
		var hit: Dictionary = space.intersect_ray(q)
		var end: Vector3 = to
		if not hit.is_empty():
			end = hit["position"]
			_spawn_impact(end)
			if float(w["splash"]) <= 0.0:
				_apply_hit(hit["collider"], float(w["dmg"]), dir, end)
		if float(w["splash"]) > 0.0 and not hit.is_empty():
			_explode(space, end, float(w["splash"]), float(w["dmg"]))
		_spawn_tracer(muzzle, end)
	_muzzle_flash(muzzle)
	_play(_sound_kind(w))
	_log_once("first_shot", "first shot fired (%s)" % _weapon_name())
	weapon_fired.emit(_current)
	if int(a["mag"]) <= 0:
		_start_reload()
	_refresh_hud()


func _spread_dir(fwd: Vector3, cam: Camera3D, deg: float) -> Vector3:
	if deg <= 0.0:
		return fwd
	var r: float = deg_to_rad(deg) * sqrt(_rng.randf())
	var ang: float = _rng.randf() * TAU
	var right: Vector3 = cam.global_transform.basis.x
	var up: Vector3 = cam.global_transform.basis.y
	return (fwd + right * tan(r) * cos(ang) + up * tan(r) * sin(ang)).normalized()


func _explode(space: PhysicsDirectSpaceState3D, at: Vector3, radius: float, dmg: float) -> void:
	var shape := SphereShape3D.new()
	shape.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis.IDENTITY, at)
	q.exclude = _player_rids
	var seen: Dictionary = {}
	for r in space.intersect_shape(q, 24):
		var col: Object = r.get("collider")
		if col == null or not (col is Node3D) or seen.has(col.get_instance_id()):
			continue
		seen[col.get_instance_id()] = true
		var n3: Node3D = col as Node3D
		var falloff: float = clampf(1.0 - n3.global_position.distance_to(at) / radius, 0.2, 1.0)
		_apply_hit(col, dmg * falloff, (n3.global_position - at).normalized(), n3.global_position)
	_flash.global_position = at + Vector3(0, 1.0, 0)
	_flash.omni_range = radius * 1.5
	_flash.light_energy = 6.0
	_flash.visible = true
	_flash_t = 0.25
	for i in range(6):
		_spawn_impact(at + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0, 1.5), _rng.randf_range(-1, 1)) * radius * 0.3)


## Damages what was hit: take_damage(amount, source) on the node or up to 4 parents (the game's
## contract), then simple fallbacks so pedestrians and cars still react.
func _apply_hit(collider: Object, dmg: float, dir: Vector3, at: Vector3) -> void:
	if collider == null or not (collider is Node):
		return
	var n: Node = collider as Node
	var target: Node = n
	for i in range(5):
		if target == null:
			break
		if target == _player or (target.is_in_group("player") and not (target is VehicleBody3D)):
			return
		if target.has_method("take_damage"):
			target.call("take_damage", dmg, _player if _player != null else self)
			_hit_marker_t = 0.15
			_log_once("first_hit", "first hit on %s" % target.name)
			_report_crime(target)
			return
		for m in ["apply_damage", "damage", "hit"]:
			if target.has_method(m):
				target.call(m, dmg)
				_report_crime(target)
				return
		target = target.get_parent()
	# No damage method anywhere: push physics bodies, down pedestrians.
	if n is RigidBody3D:
		(n as RigidBody3D).apply_impulse(dir * dmg * 0.08, at - (n as RigidBody3D).global_position)
		_report_crime(n)
		return
	var ped: Node = _pedestrian_of(n)
	if ped != null:
		_hit_marker_t = 0.15
		_log_once("first_ped", "first hit on pedestrian %s" % ped.name)
		var hp: float = float(ped.get_meta("arsenal_hp", PED_HP)) - dmg
		ped.set_meta("arsenal_hp", hp)
		_report_crime(ped)
		if hp <= 0.0 and bool(_cfg.get("hide_pedestrian_when_downed", true)) and ped is Node3D:
			(ped as Node3D).visible = false
			ped.process_mode = Node.PROCESS_MODE_DISABLED
			if ped is CollisionObject3D:
				(ped as CollisionObject3D).collision_layer = 0


func _pedestrian_of(n: Node) -> Node:
	var cur: Node = n
	for i in range(4):
		if cur == null:
			return null
		for g in ["pedestrian", "pedestrians", "npc", "civilian"]:
			if cur.is_in_group(g):
				return cur
		var sc: Script = cur.get_script() as Script
		if sc != null:
			var nm: String = (str(sc.get_global_name()) + " " + sc.resource_path.get_file()).to_lower()
			if nm.contains("pedestrian") or nm.contains("civilian") or nm.contains("npc"):
				return cur
		cur = cur.get_parent()
	return null


func _report_crime(_target: Node) -> void:
	if not bool(_cfg.get("raise_wanted_on_hit", true)):
		return
	if _wanted == null or not is_instance_valid(_wanted):
		_wanted = get_tree().get_first_node_in_group("wanted_controller")
	if _wanted == null:
		return
	for m in ["add_heat", "add_wanted_heat", "report_crime", "raise_wanted"]:
		if _wanted.has_method(m):
			var argc: int = 1
			for info in _wanted.get_method_list():
				if str(info["name"]) == m:
					argc = (info["args"] as Array).size()
					break
			if argc == 0:
				_wanted.call(m)
			else:
				_wanted.call(m, 10.0)
			return


# ======================================================================
# Effects (pooled, no allocations while firing)
# ======================================================================

func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	if _tracers.is_empty():
		return
	var length: float = from.distance_to(to)
	if length < 0.3:
		return
	var m: MeshInstance3D = _tracers[_tracer_i]
	_tracer_t[_tracer_i] = TRACER_LIFE
	_tracer_i = (_tracer_i + 1) % _tracers.size()
	var mid: Vector3 = (from + to) * 0.5
	var up: Vector3 = Vector3.UP if absf((to - from).normalized().dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	m.global_transform = Transform3D(Basis.looking_at(to - from, up), mid)
	m.scale = Vector3(1.0, 1.0, length)
	m.visible = true


func _spawn_impact(at: Vector3) -> void:
	if _impacts.is_empty():
		return
	var m: MeshInstance3D = _impacts[_impact_i]
	_impact_t[_impact_i] = IMPACT_LIFE
	_impact_i = (_impact_i + 1) % _impacts.size()
	m.global_position = at
	m.visible = true


func _muzzle_flash(at: Vector3) -> void:
	if _flash_t > 0.1:
		return
	_flash.global_position = at
	_flash.omni_range = 4.0
	_flash.light_energy = 2.5
	_flash.visible = true
	_flash_t = 0.06
	_flash_mesh.global_position = at
	_flash_mesh.scale = Vector3.ONE * _rng.randf_range(0.8, 1.3)
	_flash_mesh.visible = true


func _tick_fx(delta: float) -> void:
	for i in range(_tracers.size()):
		if _tracer_t[i] > 0.0:
			_tracer_t[i] -= delta
			if _tracer_t[i] <= 0.0:
				_tracers[i].visible = false
	for i in range(_impacts.size()):
		if _impact_t[i] > 0.0:
			_impact_t[i] -= delta
			if _impact_t[i] <= 0.0:
				_impacts[i].visible = false
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0:
			_flash.visible = false
			_flash_mesh.visible = false


# ======================================================================
# Aim, HUD, helpers
# ======================================================================

func _set_aim(on: bool) -> void:
	if on == _aiming:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	_aiming = on
	if cam == null:
		return
	if on:
		_fov_before = cam.fov
		cam.fov = maxf(30.0, cam.fov - float(_cfg.get("aim_fov_drop", 15.0)))
	elif _fov_before > 0.0:
		cam.fov = _fov_before
		_fov_before = -1.0


func _refresh_hud() -> void:
	if _ammo_label == null:
		return
	if _current == "":
		_ammo_label.text = ""
		return
	if _holstered:
		_ammo_label.text = "Holstered (X to draw)"
		return
	var a: Dictionary = _ammo.get(_current, {})
	var line: String = "%s   %d / %d" % [_weapon_name(), int(a.get("mag", 0)), int(a.get("reserve", 0))]
	if _reload_left > 0.0:
		line += "   reloading"
	_ammo_label.text = line


func _weapon_name() -> String:
	return str(_weapons[_current]["name"]) if _weapons.has(_current) else ""


func _notify(msg: String) -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null and bus.has_method("notify"):
		bus.call("notify", msg, 2.5)
	else:
		print("Arsenal: " + msg)


func _on_entered_vehicle(_vehicle: Node) -> void:
	_in_vehicle = true
	_set_aim(false)
	_reload_left = 0.0


func _on_exited_vehicle(_vehicle: Node) -> void:
	_in_vehicle = false
	if _player == null or not is_instance_valid(_player):
		_find_player()


func _on_pause_toggled(is_paused: bool) -> void:
	_paused = is_paused
	if is_paused:
		_set_aim(false)


func _read_json(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("Arsenal: missing " + path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


## Each action takes one name or a list: a key name ("T"), MOUSE_LEFT / MOUSE_RIGHT / MOUSE_WHEEL_UP /
## MOUSE_WHEEL_DOWN, or an Xbox-layout pad input: JOY_RT, JOY_LT, JOY_RB, JOY_LB, JOY_A, JOY_B, JOY_X,
## JOY_Y, JOY_DPAD_UP, JOY_DPAD_DOWN, JOY_DPAD_LEFT, JOY_DPAD_RIGHT.
func _register_inputs(actions: Dictionary) -> void:
	var mouse: Dictionary = {
		"MOUSE_LEFT": MOUSE_BUTTON_LEFT, "MOUSE_RIGHT": MOUSE_BUTTON_RIGHT,
		"MOUSE_WHEEL_UP": MOUSE_BUTTON_WHEEL_UP, "MOUSE_WHEEL_DOWN": MOUSE_BUTTON_WHEEL_DOWN}
	var joy_buttons: Dictionary = {
		"JOY_A": JOY_BUTTON_A, "JOY_B": JOY_BUTTON_B, "JOY_X": JOY_BUTTON_X, "JOY_Y": JOY_BUTTON_Y,
		"JOY_LB": JOY_BUTTON_LEFT_SHOULDER, "JOY_RB": JOY_BUTTON_RIGHT_SHOULDER,
		"JOY_DPAD_UP": JOY_BUTTON_DPAD_UP, "JOY_DPAD_DOWN": JOY_BUTTON_DPAD_DOWN,
		"JOY_DPAD_LEFT": JOY_BUTTON_DPAD_LEFT, "JOY_DPAD_RIGHT": JOY_BUTTON_DPAD_RIGHT}
	var joy_axes: Dictionary = {"JOY_RT": JOY_AXIS_TRIGGER_RIGHT, "JOY_LT": JOY_AXIS_TRIGGER_LEFT}
	for action_key in actions:
		var action_name: String = str(action_key)
		if InputMap.has_action(action_name):
			continue
		InputMap.add_action(action_name, 0.4)
		var specs: Array = actions[action_key] if actions[action_key] is Array else [actions[action_key]]
		for spec_v in specs:
			var spec: String = str(spec_v)
			if mouse.has(spec):
				var mb := InputEventMouseButton.new()
				mb.button_index = mouse[spec]
				InputMap.action_add_event(action_name, mb)
			elif joy_buttons.has(spec):
				var jb := InputEventJoypadButton.new()
				jb.device = -1
				jb.button_index = joy_buttons[spec]
				InputMap.action_add_event(action_name, jb)
			elif joy_axes.has(spec):
				var jm := InputEventJoypadMotion.new()
				jm.device = -1
				jm.axis = joy_axes[spec]
				jm.axis_value = 1.0
				InputMap.action_add_event(action_name, jm)
			else:
				var kc: Key = OS.find_keycode_from_string(spec)
				if kc != KEY_NONE:
					var ev := InputEventKey.new()
					ev.keycode = kc
					InputMap.action_add_event(action_name, ev)
