class_name Yard
extends Node3D
## Свалка вокруг машины: стеллаж, шины, бочки, верстак, таль. Только вид, врезаться в неё нельзя: стоит она на старте маршрута.
## То, что заслонило бы машину от камеры, прячется.

const RUST := Color("7a4326")
const STEEL := Color("5d5a55")
const DARK := Color("2b2623")
const TYRE := Color("1d1a18")
const WOOD := Color("9a7146")
const SHEETS := [Color("7d5a43"), Color("6f6a5e"), Color("8a4b2a"), Color("66705f")]

var _heaps: Array = []       # [узел, угол вокруг машины (0 - корма), дальше от борта, м]
var _sparks: CPUParticles3D

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for heap in [[_rack, 0.35, 1.0], [_sheets, 0.95, 1.9], [_tyres, -0.42, 0.9], [_barrels, -0.85, 1.3], [_hoist, -0.08, 0.7],
			[_bench, 1.55, 1.2], [_tyres, 2.5, 1.6], [_wreck, -1.6, 1.8], [_barrels, -2.55, 1.7]]:
		var node := Node3D.new()
		add_child(node)
		heap[0].call(node)
		_heaps.append([node, heap[1], heap[2]])
	_sparks = _make_sparks()
	add_child(_sparks)

## Расставить кучи вокруг машины на рельефе. Длинной машине места нужно больше.
func arrange(car: Vehicle) -> void:
	if not _sparks:
		return
	var yaw := car.global_rotation.y
	var side := car.plan.width / 2.0
	for heap in _heaps:
		var way := Vector2(sin(heap[1]), cos(heap[1]))
		var along: float = (car.plan.back if way.y > 0.0 else car.plan.reach) + 1.4 + heap[2]
		var local := Vector3(way.x * (side + 1.9 + heap[2]), 0, way.y * along)
		var at := car.global_position + local.rotated(Vector3.UP, yaw)
		at.y = car.track.ground(at.x, at.z)
		var node: Node3D = heap[0]
		node.global_position = at
		node.global_rotation = Vector3(0, yaw + atan2(local.x, local.z) + PI, 0) # лицом (-Z наружу) к машине
	reset_physics_interpolation()

## Спрятать то, что между камерой и машиной.
func clear_view(camera: Camera3D, target: Vector3) -> void:
	var to_camera := camera.global_position - target
	to_camera.y = 0.0
	for heap in _heaps:
		var out: Vector3 = heap[0].global_position - target
		out.y = 0.0
		heap[0].visible = out.normalized().dot(to_camera.normalized()) < 0.35

## Сноп искр: деталь приварили.
func spark(at: Vector3) -> void:
	if not _sparks:
		return
	_sparks.global_position = at
	_sparks.restart()
	_sparks.emitting = true

func _make_sparks() -> CPUParticles3D:
	var sparks := CPUParticles3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.018, 0.09, 0.018)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	mesh.material = material
	sparks.mesh = mesh
	sparks.emitting = false
	sparks.one_shot = true
	sparks.explosiveness = 0.75
	sparks.amount = 60
	sparks.lifetime = 0.7
	sparks.local_coords = false
	sparks.particle_flag_align_y = true
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.12
	sparks.direction = Vector3.UP
	sparks.spread = 80.0
	sparks.initial_velocity_min = 2.0
	sparks.initial_velocity_max = 5.5
	sparks.gravity = Vector3(0, -9.8, 0)
	var fade := Gradient.new()
	fade.set_color(0, Color("fff3c4"))
	fade.set_color(1, Color("e0661c"))
	sparks.color_ramp = fade
	var shrink := Curve.new()
	shrink.add_point(Vector2(0, 1))
	shrink.add_point(Vector2(1, 0))
	sparks.scale_amount_curve = shrink
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return sparks

# Кучи. Начало - на земле, машина в стороне +Z.

func _tyre(parent: Node3D, at: Vector3, radius: float, width: float, turn := Vector3.ZERO) -> void:
	var node := Node3D.new()
	node.position = at
	node.rotation = turn
	parent.add_child(node)
	for part in [[radius, width, TYRE], [radius * 0.55, width + 0.02, RUST]]:
		var mesh := CylinderMesh.new()
		mesh.top_radius = part[0]
		mesh.bottom_radius = part[0]
		mesh.height = part[1]
		mesh.radial_segments = 14
		mesh.rings = 1
		mesh.material = Look.flat(part[2])
		var view := MeshInstance3D.new()
		view.mesh = mesh
		node.add_child(view)

## Стеллаж: внизу колёса, посередине моторы, наверху хлам.
func _rack(parent: Node3D) -> void:
	for x in [-1.3, 1.3]:
		for z in [-0.3, 0.3]:
			Look.beam(parent, Vector3(x, -0.3, z), Vector3(x, 2.15, z), 0.08, STEEL)
	for y in [0.25, 1.05, 1.85]:
		Look.box(parent, Vector3(2.7, 0.06, 0.7), Vector3(0, y, 0), WOOD)
	for i in 5: # колёса стоят на ребре
		_tyre(parent, Vector3(-1.0 + i * 0.36, 0.6, 0), [0.32, 0.32, 0.36, 0.32, 0.34][i], 0.16, Vector3(0, 0, PI / 2.0))
	Look.box(parent, Vector3(0.42, 0.42, 0.42), Vector3(0.95, 0.5, 0), RUST)
	for i in 3:
		var size: float = [0.37, 0.46, 0.55][i]
		var at := Vector3(-0.9 + i * 0.75, 1.08 + size / 2.0, 0)
		Look.box(parent, Vector3.ONE * size, at, Color("55504a"))
		Look.box(parent, Vector3(size * 0.7, 0.08, size * 0.8), at + Vector3.UP * (size / 2.0 + 0.02), DARK)
	Look.box(parent, Vector3(0.7, 0.3, 0.5), Vector3(-0.85, 2.03, 0), Color("d99a38"))
	Look.box(parent, Vector3(0.5, 0.22, 0.4), Vector3(-0.1, 1.99, 0.05), Color("66705f")).rotation.y = 0.3
	Look.box(parent, Vector3(0.8, 0.12, 0.3), Vector3(0.75, 1.95, 0), STEEL).rotation.y = -0.2

## Забор из ржавых листов.
func _sheets(parent: Node3D) -> void:
	for i in 5:
		var x := (i - 2) * 1.05
		var tall: float = [2.3, 2.6, 2.1, 2.5, 2.2][i]
		Look.box(parent, Vector3(1.0, tall, 0.05), Vector3(x, tall / 2.0 - 0.3, 0), SHEETS[i % 4]).rotation = Vector3(-0.05, 0, [0.03, -0.02, 0.05, -0.04, 0.02][i])
		for k in 3: # гофра
			Look.box(parent, Vector3(0.06, tall, 0.04), Vector3(x + (k - 1) * 0.3, tall / 2.0 - 0.3, 0.04), SHEETS[i % 4].darkened(0.15)).rotation.x = -0.05
	Look.beam(parent, Vector3(-2.6, 1.3, -0.1), Vector3(2.6, 1.4, -0.1), 0.1, WOOD)

func _tyres(parent: Node3D) -> void:
	for i in 4:
		_tyre(parent, Vector3([0.0, 0.05, -0.04, 0.03][i], 0.1 + i * 0.23, 0), [0.5, 0.48, 0.46, 0.42][i], 0.22)
	for i in 2:
		_tyre(parent, Vector3(0.95, 0.1 + i * 0.2, 0.15), 0.42, 0.2)
	_tyre(parent, Vector3(0.45, 0.4, 0.62), 0.45, 0.2, Vector3(1.25, 0, 0))

func _barrels(parent: Node3D) -> void:
	for at in [Vector3(0, 0, 0), Vector3(0.68, 0, 0.12), Vector3(0.3, 0, -0.6)]:
		_barrel(parent, at + Vector3.UP * 0.4, Vector3.ZERO, RUST if at.x < 0.5 else Color("3f6d74"))
	_barrel(parent, Vector3(-0.85, 0.28, 0.3), Vector3(PI / 2.0, 0.5, 0), Color("a8481f"))

func _barrel(parent: Node3D, at: Vector3, turn: Vector3, color: Color) -> void:
	var node := Node3D.new()
	node.position = at
	node.rotation = turn
	parent.add_child(node)
	for part in [[0.29, 0.88, 0.0, color], [0.31, 0.05, 0.15, color.darkened(0.2)], [0.31, 0.05, -0.15, color.darkened(0.2)], [0.25, 0.89, 0.0, DARK]]:
		var mesh := CylinderMesh.new()
		mesh.top_radius = part[0]
		mesh.bottom_radius = part[0]
		mesh.height = part[1]
		mesh.radial_segments = 12
		mesh.rings = 1
		mesh.material = Look.flat(part[3])
		var view := MeshInstance3D.new()
		view.mesh = mesh
		view.position.y = part[2]
		node.add_child(view)

## Верстак с тисками и лампой.
func _bench(parent: Node3D) -> void:
	Look.box(parent, Vector3(2.0, 0.1, 0.75), Vector3(0, 0.85, 0), WOOD)
	for x in [-0.88, 0.88]:
		for z in [-0.28, 0.28]:
			Look.beam(parent, Vector3(x, -0.3, z), Vector3(x, 0.82, z), 0.09, WOOD.darkened(0.2))
	Look.box(parent, Vector3(0.3, 0.2, 0.22), Vector3(-0.6, 1.0, 0.18), STEEL)
	Look.box(parent, Vector3(0.12, 0.12, 0.34), Vector3(-0.6, 1.12, 0.24), STEEL.lightened(0.1))
	Look.box(parent, Vector3(0.6, 0.18, 0.3), Vector3(0.3, 0.99, -0.05), Color("9c2f22")) # ящик с инструментом
	Look.beam(parent, Vector3(0.05, 1.16, -0.05), Vector3(0.55, 1.16, -0.05), 0.04, DARK)
	Look.beam(parent, Vector3(0.85, 0.9, -0.25), Vector3(0.75, 1.55, -0.1), 0.04, DARK)
	Look.box(parent, Vector3(0.24, 0.1, 0.2), Vector3(0.7, 1.55, 0.0), Color("ffe9a8"))
	_tyre(parent, Vector3(0.1, 0.2, 0.1), 0.4, 0.2)

## Таль: две ноги, балка и цепь с крюком.
func _hoist(parent: Node3D) -> void:
	for x in [-1.5, 1.5]:
		for z in [-0.6, 0.6]:
			Look.beam(parent, Vector3(x * 1.05, -0.3, z), Vector3(x, 3.1, 0), 0.1, STEEL)
	Look.beam(parent, Vector3(-1.7, 3.1, 0), Vector3(1.7, 3.1, 0), 0.14, RUST)
	Look.box(parent, Vector3(0.26, 0.3, 0.26), Vector3(0.3, 2.9, 0), Color("d99a38"))
	Look.beam(parent, Vector3(0.3, 2.8, 0), Vector3(0.3, 1.75, 0), 0.03, DARK)
	Look.box(parent, Vector3(0.5, 0.5, 0.5), Vector3(0.3, 1.5, 0), Color("55504a"))

## Ободранный кузов на земле.
func _wreck(parent: Node3D) -> void:
	var body := Color("6d5646")
	Look.box(parent, Vector3(3.6, 0.45, 1.5), Vector3(0, 0.3, 0), body).rotation.z = 0.05
	Look.box(parent, Vector3(1.5, 0.05, 1.3), Vector3(0.2, 1.05, 0), body.darkened(0.1)).rotation.z = 0.05
	for x in [-0.55, 0.95]:
		for z in [-0.62, 0.62]:
			Look.beam(parent, Vector3(x * 1.25, 0.5, z * 1.1), Vector3(x, 1.03, z), 0.06, body.darkened(0.2))
	Look.box(parent, Vector3(1.0, 0.05, 1.3), Vector3(-1.35, 0.75, -0.15), RUST).rotation.z = 0.5 # капот задран
	Look.box(parent, Vector3(0.2, 0.12, 1.4), Vector3(-1.8, 0.25, 0), STEEL)
