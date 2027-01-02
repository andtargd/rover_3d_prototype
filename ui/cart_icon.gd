extends Control
## Значок телеги: на доске заказов и на карте. Без class_name: причина та же, что у vehicle/cart.gd.

const INK := Color("1c1410")
const SIZE := Vector2(30, 20)

var tint := Color.WHITE

func _init(color := Color.WHITE) -> void:
	tint = color
	custom_minimum_size = SIZE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

func _draw() -> void:
	paint(self, size / 2.0, tint)

## Телега сбоку: дышло, кузов, колесо. at - её середина.
static func paint(canvas: CanvasItem, at: Vector2, color: Color, outline := false) -> void:
	if outline:
		canvas.draw_rect(Rect2(at - Vector2(17, 12), Vector2(34, 24)), INK)
	canvas.draw_line(at + Vector2(-14, 3), at + Vector2(-4, 3), color, 2.5, true)
	canvas.draw_rect(Rect2(at + Vector2(-7, -7), Vector2(20, 9)), color)
	canvas.draw_circle(at + Vector2(3, 4), 5.0, INK)
	canvas.draw_circle(at + Vector2(3, 4), 3.5, color)
