extends Control
## Прицел крюка-кошки в центре экрана: серый - цепляться не за что, зелёный - зацепится, рядом метры или кто там: ящик, зомби.
## Подключается через preload, без class_name.

const IDLE := Color(1.0, 0.97, 0.9, 0.55)
const READY := Color("8df07a")
const EDGE := Color(0.12, 0.08, 0.05, 0.7)
const RADIUS := 11.0

var gap := -1.0:             # м до зацепа, -1 - не за что
	set(value):
		if roundi(value) != roundi(gap):
			gap = value
			queue_redraw()

var word := "":              # вместо метров
	set(value):
		if value != word:
			word = value
			queue_redraw()

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_CENTER)

func _draw() -> void:
	var color := READY if gap >= 0.0 else IDLE
	for pass_color: Array in [[EDGE, 5.0], [color, 2.5]]: # тёмный край: прицел виден и на светлом песке
		draw_arc(Vector2.ZERO, RADIUS, 0.0, TAU, 32, pass_color[0], pass_color[1], true)
		for i in 4:
			var way := Vector2.from_angle(i * PI / 2.0)
			draw_line(way * RADIUS, way * (RADIUS + 6.0), pass_color[0], pass_color[1], true)
	draw_circle(Vector2.ZERO, 2.5, color)
	if gap >= 0.0:
		var font := get_theme_default_font()
		var at := Vector2(RADIUS + 14.0, 7.0)
		var text := word if word else "%d м" % roundi(gap)
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, EDGE)
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, color)
