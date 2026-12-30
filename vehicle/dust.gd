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

## Брызги болота: комья грязи летят вверх и падают обратно.
static func splash(wheel: WheelData) -> CPUParticles3D:
	var drops := CPUParticles3D.new()
	drops.mesh = _puff()
	drops.amount = 26
	drops.lifetime = 0.7
	drops.emitting = false
	drops.local_coords = false
	drops.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	drops.emission_sphere_radius = wheel.width * 0.6
	drops.direction = Vector3.UP
	drops.spread = 42.0
	drops.initial_velocity_min = 1.5
	drops.initial_velocity_max = 4.2
	drops.gravity = Vector3(0, -9.8, 0)
	drops.scale_amount_min = wheel.radius * 0.3
	drops.scale_amount_max = wheel.radius * 1.1
	drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return drops

## Песок из-под колеса: зёрна летят вверх и назад и сразу падают.
static func grit(wheel: WheelData) -> CPUParticles3D:
	var grit := CPUParticles3D.new()
	grit.mesh = _puff()
	grit.amount = 36
	grit.lifetime = 0.55
	grit.emitting = false
	grit.local_coords = false
	grit.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	grit.emission_sphere_radius = wheel.width * 0.5
	grit.direction = Vector3(0, 1.0, 0.7)
	grit.spread = 28.0
	grit.initial_velocity_min = 1.2
	grit.initial_velocity_max = 3.6
	grit.gravity = Vector3(0, -9.8, 0)
	grit.scale_amount_min = wheel.radius * 0.08
	grit.scale_amount_max = wheel.radius * 0.3
	grit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return grit

## Ржавчина и пыль, что сыплются с настила перегруженного моста. area - ширина и длина моста, м.
static func crumbs(area: Vector2) -> CPUParticles3D:
	var crumbs := CPUParticles3D.new()
	crumbs.mesh = _puff()
	crumbs.amount = 60
	crumbs.lifetime = 1.2
	crumbs.emitting = false
	crumbs.one_shot = true
	crumbs.explosiveness = 0.7
	crumbs.local_coords = false
	crumbs.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	crumbs.emission_box_extents = Vector3(area.x / 2.0, 0.1, area.y / 2.0)
	crumbs.direction = Vector3.DOWN
	crumbs.spread = 12.0
	crumbs.initial_velocity_max = 0.6
	crumbs.gravity = Vector3(0, -4.0, 0)
	crumbs.scale_amount_min = 0.12
	crumbs.scale_amount_max = 0.5
	crumbs.color = Color(0.55, 0.36, 0.24, 0.8)
	crumbs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return crumbs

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
	material.billboard_keep_scale = true # иначе размер частицы не действует и каждая выходит метровой
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = texture
	_mesh = QuadMesh.new()
	_mesh.material = material
	return _mesh
