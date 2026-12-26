class_name Dust
## Пыль из-под колеса: мягкие клубы, цвет берётся у поверхности.

static var _mesh: QuadMesh

static func make(wheel: WheelData) -> CPUParticles3D:
	var dust := CPUParticles3D.new()
	dust.mesh = _puff()
	dust.amount = 14
	dust.lifetime = 0.9
	dust.emitting = false
	dust.local_coords = false
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	dust.emission_sphere_radius = wheel.width * 0.5
	dust.direction = Vector3.UP
	dust.spread = 50.0
	dust.initial_velocity_min = 0.5
	dust.initial_velocity_max = 1.6
	dust.gravity = Vector3(0, 0.3, 0)
	dust.scale_amount_min = wheel.radius * 1.2
	dust.scale_amount_max = wheel.radius * 2.6
	var growth := Curve.new()
	growth.add_point(Vector2(0, 0.35))
	growth.add_point(Vector2(1, 1))
	dust.scale_amount_curve = growth
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1, 1, 1, 0))
	dust.color_ramp = fade
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return dust

## Дым из мотора повреждённой машины.
static func smoke() -> CPUParticles3D:
	var smoke := CPUParticles3D.new()
	smoke.mesh = _puff()
	smoke.amount = 18
	smoke.lifetime = 1.6
	smoke.local_coords = false
	smoke.direction = Vector3.UP
	smoke.spread = 15.0
	smoke.initial_velocity_min = 1.0
	smoke.initial_velocity_max = 1.8
	smoke.gravity = Vector3(0, 0.6, 0)
	smoke.scale_amount_min = 0.4
	smoke.scale_amount_max = 0.9
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.8))
	fade.set_color(1, Color(1, 1, 1, 0))
	smoke.color_ramp = fade
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return smoke

static func _puff() -> QuadMesh:
	if _mesh:
		return _mesh
	var spot := Gradient.new()
	spot.set_color(0, Color.WHITE)
	spot.set_color(1, Color(1, 1, 1, 0))
	var texture := GradientTexture2D.new()
	texture.gradient = spot
	texture.width = 32
	texture.height = 32
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = texture
	_mesh = QuadMesh.new()
	_mesh.material = material
	return _mesh
