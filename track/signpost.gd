@tool
class_name Signpost
extends Node3D
## Указатель у развилки: чем опасна дорога и куда ведёт. Смотрит на водителя, который едет вдоль -Z узла.

@export_multiline var text := ""
@export var color := Color("d99a38")

const BOARD := Vector2(3.4, 1.5)
const LOW := 1.5             # м от земли до щита

func _ready() -> void:
	for side in [-1, 1]:
		Look.box(self, Vector3(0.12, LOW + BOARD.y + 0.6, 0.12), Vector3(side * BOARD.x * 0.36, (LOW + BOARD.y) / 2.0 - 0.3, 0), Color("4a3326"))
	Look.box(self, Vector3(BOARD.x, BOARD.y, 0.1), Vector3(0, LOW + BOARD.y / 2.0, 0.1), Color("3a2a20"))
	Look.box(self, Vector3(BOARD.x, 0.12, 0.12), Vector3(0, LOW + BOARD.y, 0.1), color)
	var label := Label3D.new()
	label.text = text
	label.position = Vector3(0, LOW + BOARD.y / 2.0, 0.17)
	label.font_size = 64
	label.outline_size = 0
	label.pixel_size = 0.0062
	label.modulate = Color("ffe9c4")
	label.line_spacing = -8.0
	add_child(label)
