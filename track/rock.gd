@tool
class_name Rock
extends StaticBody3D
## Скала-параллелепипед; начало узла - на земле. Боковые грани ровные, чтобы ширина проезда была точной.

@export var size := Vector3(2, 2.5, 4)
@export var color := Color("8c5536")

func _ready() -> void:
	const BURIED := 1.0
	var full := size + Vector3.UP * BURIED
	var at := Vector3.UP * (size.y - BURIED) / 2.0
	Look.collider(self, full, at)
	Look.box(self, full, at, color)
	# Верхушка для силуэта, выше машины.
	var top := Look.box(self, Vector3(size.x * 0.75, 0.9, size.z * 0.7), Vector3(0, size.y + 0.2, 0), color.lightened(0.08))
	top.rotation = Vector3(0.12, 0.1, 0.08)
