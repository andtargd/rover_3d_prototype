@tool
class_name Debris
extends StaticBody3D
## Обломки из простых форм. Начало узла - на земле.

enum Kind { CAR, PIPE, BARRELS, MAST }

@export var kind := Kind.CAR

const RUST := Color("7d4426")
const DARK := Color("35261f")

func _ready() -> void:
	match kind:
		Kind.CAR: # остов машины, вросший в песок
			_part(Vector3(1.8, 0.7, 4.0), Vector3(0, 0.25, 0), RUST)
			_part(Vector3(1.5, 0.6, 1.9), Vector3(0, 0.85, 0.3), RUST.lightened(0.1))
			Look.box(self, Vector3(1.56, 0.35, 1.5), Vector3(0, 0.9, 0.3), DARK)
			Look.box(self, Vector3(1.3, 0.05, 1.0), Vector3(0.1, 0.68, -1.4), DARK).rotation.x = 0.5
			for side in [-1, 1]:
				Look.box(self, Vector3(0.2, 0.6, 0.6), Vector3(side * 0.95, 0.15, 1.2), DARK)
		Kind.PIPE:
			for i in 3:
				_part(Vector3(1.1, 1.1, 1.8), Vector3(0, 0.35, (i - 1) * 2.0), RUST.darkened(0.1 * i))
				Look.box(self, Vector3(0.8, 0.8, 1.84), Vector3(0, 0.35, (i - 1) * 2.0), DARK)
		Kind.BARRELS:
			for at in [Vector3(-0.5, 0.4, 0), Vector3(0.4, 0.4, 0.3), Vector3(0, 0.3, -0.8)]:
				_part(Vector3(0.6, 0.9, 0.6), at, RUST.lightened(0.08 * at.x))
				Look.box(self, Vector3(0.64, 0.08, 0.64), at + Vector3.UP * 0.15, DARK)
		Kind.MAST:
			_part(Vector3(0.35, 7.0, 0.35), Vector3(0, 2.8, 0), DARK)
			for i in 3:
				Look.box(self, Vector3(2.6 - i * 0.6, 0.12, 0.12), Vector3(0, 3.2 + i * 1.2, 0), RUST)
			Look.box(self, Vector3(1.2, 0.8, 0.06), Vector3(0.7, 4.0, 0.1), RUST.lightened(0.15))

func _part(size: Vector3, at: Vector3, color: Color) -> void:
	Look.box(self, size, at, color)
	Look.collider(self, size, at)
