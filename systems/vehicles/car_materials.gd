class_name CarMaterials
extends RefCounted

const KENNEY_COLORMAP := "res://assets/models/vehicles/Textures/colormap.png"
static var _colormap: Texture2D = null

## Kenney vehicles colour themselves from this palette atlas. It was never fetched, so the trucks
## (hero pickup + traffic) rendered plain white. Imported texture first, raw PNG as a fallback.
static func kenney_colormap() -> Texture2D:
	if _colormap != null:
		return _colormap
	if ResourceLoader.exists(KENNEY_COLORMAP):
		_colormap = load(KENNEY_COLORMAP) as Texture2D
	elif FileAccess.file_exists(KENNEY_COLORMAP):
		var img: Image = Image.load_from_file(KENNEY_COLORMAP)
		if img != null:
			_colormap = ImageTexture.create_from_image(img)
	return _colormap

static func apply(root: Node, paint_tint: Color = Color(1, 1, 1, 0), glass_keywords: Array = ["glass", "window", "windshield"]) -> void:
	var meshes: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	for node in meshes:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var lower_node: String = str(mi.name).to_lower()
		if lower_node.contains("khronos") or lower_node.contains("logo") or lower_node.contains("badge") or lower_node.contains("decal"):
			mi.visible = false
			continue
		for s in mi.mesh.get_surface_count():
			var src: Material = mi.get_active_material(s)
			if not (src is BaseMaterial3D):
				continue
			var m: BaseMaterial3D = src.duplicate() as BaseMaterial3D
			var mat_name: String = (str(src.resource_name) + " " + lower_node).to_lower()
			if mat_name.contains("khronos") or mat_name.contains("logo"):
				mi.visible = false
				break
			if mat_name.contains("colormap"):
				if m.albedo_texture == null:
					m.albedo_texture = kenney_colormap()
				m.albedo_color = Color.WHITE
				m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
				m.metallic = 0.15
				m.roughness = 0.42
				m.clearcoat_enabled = true
				m.clearcoat = 0.6
				m.clearcoat_roughness = 0.08
				mi.set_surface_override_material(s, m)
				continue
			var is_glass: bool = false
			for k in glass_keywords:
				if mat_name.contains(str(k)):
					is_glass = true
					break
			if is_glass:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.albedo_color = Color(0.05, 0.07, 0.09, 0.38)
				m.roughness = 0.02
				m.metallic = 0.0
			elif mat_name.contains("headlight") or mat_name.contains("frontlight") or mat_name.contains("lamp"):
				m.emission_enabled = true
				m.emission = Color(1.0, 0.96, 0.84)
				m.emission_energy_multiplier = 4.2
			elif mat_name.contains("taillight") or mat_name.contains("brakelight") or mat_name.contains("rearlight"):
				m.emission_enabled = true
				m.emission = Color(1.0, 0.12, 0.08)
				m.emission_energy_multiplier = 4.2
			elif mat_name.contains("tire") or mat_name.contains("rubber") or mat_name.contains("wheel_dark"):
				m.roughness = 0.85
				m.metallic = 0.05
			elif mat_name.contains("paint 2") or mat_name.contains("paint2"):
				m.albedo_color = Color(0.018, 0.019, 0.022)
				m.metallic = 0.55
				m.roughness = 0.18
				m.clearcoat_enabled = true
				m.clearcoat = 1.0
				m.clearcoat_roughness = 0.02
			else:
				m.clearcoat_enabled = true
				m.clearcoat = 0.9
				m.clearcoat_roughness = 0.04
				m.metallic = maxf(m.metallic, 0.45)
				m.roughness = minf(m.roughness, 0.36)
				if paint_tint.a > 0.05 and (mat_name.contains("paint") or mat_name.contains("body") or mat_name.contains("car")):
					m.albedo_color = paint_tint
			mi.set_surface_override_material(s, m)
