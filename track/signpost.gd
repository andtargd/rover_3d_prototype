@tool
class_name Signpost
extends Node3D
## Указатель у развилки: чем опасна дорога и куда ведёт. Смотрит на водителя, который едет вдоль -Z узла.
## Столбы и щит твёрдые: за них держится крюк.

@export_multiline var text := ""
@export var color := Color("d99a38")

const BOARD := Vector2(3.4, 1.5) # меньше щит не бывает, под длинную надпись растёт
const LETTER := 0.22         # м, ширина буквы
const LINE := 0.5
const LOW := 1.5             # м от земли до щита

func _ready() -> void:
	var lines := Array(text.split("\n"))
	var longest: int = lines.map(func(line): return line.length()).max()
	var board := Vector2(maxf(BOARD.x, longest * LETTER + 0.4), maxf(BOARD.y, lines.size() * LINE + 0.25))
	var body := StaticBody3D.new()
	add_child(body)
	for side in [-1, 1]:
		var size := Vector3(0.12, LOW + board.y + 0.6, 0.12)
		var at := Vector3(side * board.x * 0.36, (LOW + board.y) / 2.0 - 0.3, 0)
		Look.box(self, size, at, Color("4a3326"))
		Look.collider(body, size, at)
	Look.box(self, Vector3(board.x, board.y, 0.1), Vector3(0, LOW + board.y / 2.0, 0.1), Color("3a2a20"))
	Look.collider(body, Vector3(board.x, board.y, 0.1), Vector3(0, LOW + board.y / 2.0, 0.1))
	Look.box(self, Vector3(board.x, 0.12, 0.12), Vector3(0, LOW + board.y, 0.1), color)
	var label := Label3D.new()
	label.text = text
	label.position = Vector3(0, LOW + board.y / 2.0, 0.17)
	label.font_size = 64
	label.outline_size = 0
	label.pixel_size = 0.0062
	label.modulate = Color("ffe9c4")
	label.line_spacing = -8.0
	add_child(label)
