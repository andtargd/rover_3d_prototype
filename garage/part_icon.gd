class_name PartIcon
extends Control
## Рисунок детали на полке. Колёса между собой и моторы между собой - в одном масштабе, у отсека видны места под ящики.

const DARK := Color("1d1a18")
const RUST := Color("8f5a35")
const STEEL := Color("7d776e")
const BOX := Color("d99a38")
const WHEEL_SCALE := 36.0    # пикселей на метр
const ENGINE_SCALE := 42.0

var part: Resource

func _init(of: Resource) -> void:
	part = of
	custom_minimum_size = Vector2(48, 42)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	var center := size / 2.0
	if part is WheelData:
		draw_circle(center, part.radius * WHEEL_SCALE, DARK)
		draw_circle(center, part.radius * WHEEL_SCALE * 0.55, RUST)
		draw_circle(center, 2.5, Color.WHITE)
	elif part is EngineData:
		var side: float = part.size() * ENGINE_SCALE
		_block(center, Vector2(side, side * 0.8), STEEL)
		_block(center - Vector2(0, side * 0.45), Vector2(side * 0.7, side * 0.16), RUST)
		for i in 3:
			draw_line(center + Vector2((i - 1) * side * 0.25, -side * 0.25), center + Vector2((i - 1) * side * 0.25, side * 0.3), DARK, 1.5)
	elif part is BayData:
		_bay(center)
	elif part is PloughData:
		_plough(center)
	else:
		draw_line(center - Vector2(8, 8), center + Vector2(8, 8), STEEL, 2.0)
		draw_line(center - Vector2(8, -8), center + Vector2(8, -8), STEEL, 2.0)

func _block(at: Vector2, area: Vector2, color: Color) -> void:
	draw_rect(Rect2(at - area / 2.0, area), color)

## Вид сверху, нос слева. Второй ярус светлее, решётка на крыше отдельно впереди.
func _bay(center: Vector2) -> void:
	var grid: Vector3i = part.grid
	var rack: Vector2i = part.rack
	var columns := grid.y + (rack.y + 1 if rack else 0)
	var cell := minf(9.0, minf(size.x / columns, size.y / maxf(grid.x, rack.x)))
	var from := center.x - columns * cell / 2.0
	if rack:
		_cells(Vector2(from, center.y), Vector2i(rack.y, rack.x), cell, BOX.darkened(0.25))
		from += (rack.y + 1) * cell
	_cells(Vector2(from, center.y), Vector2i(grid.y, grid.x), cell, BOX if grid.z == 1 else BOX.lightened(0.35))

func _cells(from: Vector2, area: Vector2i, cell: float, color: Color) -> void:
	for x in area.x:
		for y in area.y:
			draw_rect(Rect2(from + Vector2(x, y - area.y / 2.0) * cell + Vector2.ONE * 0.5, Vector2.ONE * (cell - 1.0)), color)

func _plough(center: Vector2) -> void:
	match part.kind:
		PloughData.Kind.WEDGE:
			draw_colored_polygon(PackedVector2Array([center + Vector2(-18, 10), center + Vector2(0, -12), center + Vector2(18, 10), center + Vector2(0, 2)]), STEEL)
		PloughData.Kind.SPIKES:
			_block(center + Vector2(0, 8), Vector2(38, 5), RUST)
			for i in 5:
				var x := (i - 2) * 8.0
				draw_colored_polygon(PackedVector2Array([center + Vector2(x - 2.5, 6), center + Vector2(x, -13), center + Vector2(x + 2.5, 6)]), STEEL)
		PloughData.Kind.SCOOP:
			draw_polyline(PackedVector2Array([center + Vector2(-17, -11), center + Vector2(-17, 9), center + Vector2(17, 9), center + Vector2(17, -11)]), STEEL, 5.0)
