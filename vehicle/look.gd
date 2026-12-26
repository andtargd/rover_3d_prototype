class_name Look
## Общие плоские материалы и примитивы.

static func flat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	material.metallic_specular = 0.1
	return material

static func box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = flat(color)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	parent.add_child(node)
	return node

static func collider(parent: Node3D, size: Vector3, at: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var node := CollisionShape3D.new()
	node.shape = shape
	node.position = at
	parent.add_child(node)

## Балка квадратного сечения между двумя точками.
static func beam(parent: Node3D, from: Vector3, to: Vector3, thick: float, color: Color) -> MeshInstance3D:
	var node := box(parent, Vector3(thick, thick, 1.0), Vector3.ZERO, color)
	stretch(node, from, to)
	return node

static func stretch(node: Node3D, from: Vector3, to: Vector3) -> void:
	var way := to - from
	var length := maxf(way.length(), 0.001)
	var side := Vector3.UP if absf(way.y) < length * 0.9 else Vector3.BACK
	var turn := Basis.looking_at(way / length, side)
	node.transform = Transform3D(Basis(turn.x, turn.y, turn.z * length), (from + to) / 2.0)
