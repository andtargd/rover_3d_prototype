class_name Plough
## Собирает навеску из примитивов на носу машины. Столкновения - обычные формы кузова, поэтому низкий край цепляет склоны.

const STEEL := Color("5d5a55")
const RUST := Color("7a4326")

static func attach(car: Vehicle) -> void:
	var data := car.build.plough
	var nose := car.plan.plough_z() # здесь кончается машина, вперёд минус
	var width := car.full_width()
	var low := car.ground_y() + car.plan.plough_clearance()
	var root := Node3D.new()
	car.add_child(root)
	var frame_z := car.plan.axle_z[0] + 0.35 # за передней осью: у тук-тука рама начинается там
	for side in [-1.0, 1.0]: # балки от рамы, внутри колёс
		var x: float = side * (car.build.frame.width * 0.5 - 0.42)
		Look.beam(root, Vector3(x, 0.0, frame_z), Vector3(x, low + 0.3, nose), 0.09, RUST)
	match data.kind:
		PloughData.Kind.WEDGE:
			var plate := Vector3(Vector2(width / 2.0, data.depth).length(), 0.55, 0.08)
			for side in [-1.0, 1.0]:
				_plate(car, root, plate, Vector3(side * width / 4.0, low + 0.275, nose - data.depth / 2.0),
					Vector3(0, -side * atan2(data.depth, width / 2.0), 0), STEEL if side > 0.0 else STEEL.darkened(0.12))
			Look.box(root, Vector3(0.12, 0.65, 0.12), Vector3(0, low + 0.3, nose - data.depth), RUST)
		PloughData.Kind.SPIKES:
			_plate(car, root, Vector3(width, 0.16, 0.14), Vector3(0, low + 0.2, nose - 0.07), Vector3.ZERO, RUST)
			for i in 7:
				var spike := MeshInstance3D.new()
				var cone := CylinderMesh.new()
				cone.top_radius = 0.0
				cone.bottom_radius = 0.05
				cone.height = data.depth
				cone.radial_segments = 6
				cone.rings = 1
				cone.material = Look.flat(STEEL.lightened(0.15))
				spike.mesh = cone
				spike.rotation.x = -PI / 2.0
				spike.position = Vector3((i / 6.0 - 0.5) * (width - 0.16), low + 0.2, nose - 0.1 - data.depth / 2.0)
				root.add_child(spike)
			Look.collider(car, Vector3(width * 0.9, 0.1, data.depth * 0.7), Vector3(0, low + 0.2, nose - data.depth * 0.4))
		PloughData.Kind.SCOOP:
			_plate(car, root, Vector3(width, 0.75, 0.07), Vector3(0, low + 0.4, nose - 0.04), Vector3.ZERO, STEEL)
			# Дно чуть задрано вперёд, иначе ковш втыкается в каждую кочку.
			_plate(car, root, Vector3(width, 0.06, data.depth), Vector3(0, low + 0.07, nose - data.depth / 2.0), Vector3(0.1, 0, 0), STEEL.darkened(0.15))
			for side in [-1.0, 1.0]:
				_plate(car, root, Vector3(0.06, 0.45, data.depth * 0.9), Vector3(side * (width / 2.0 - 0.03), low + 0.3, nose - data.depth * 0.45), Vector3.ZERO, RUST)

static func _plate(car: Vehicle, root: Node3D, size: Vector3, at: Vector3, turn: Vector3, color: Color) -> void:
	Look.box(root, size, at, color).rotation = turn
	Look.collider(car, size, at)
	(car.get_child(-1) as Node3D).rotation = turn
