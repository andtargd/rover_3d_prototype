class_name MapPanel
extends CanvasLayer
## Карта по клавише M: дороги с их испытаниями, города, взятые заказы, машина. По ней планируют рейс.

const PAPER := Color("2a1f18")
const LINES := {"packed": Color("e6d3ae"), "shallow_sand": Color("b98650"), "deep_sand": Color("94582f"), "swamp": Color("6f8a4e"), "salt": Color("cfe8f2"), "scree": Color("a89a8c")}
const STEEP := Color("ff6a4d")
const GATE := Color("ff9d3c")
const DECK := Color("9fb4c4")
const DEAD := Color("d8402c")
const LOAD := Color("b3261e")
const LEGEND := [["дорога", LINES.packed], ["неглубокий песок", LINES.shallow_sand], ["глубокий песок", LINES.deep_sand], ["болото", Color("6f8a4e")], ["соль", LINES.salt], ["крутая осыпь", STEEP], ["щель, м", GATE], ["предел моста, т", LOAD], ["хайвей", DECK], ["зомби", DEAD]]
const STEEP_FROM := 24.0     # градусов, круче дорога рисуется красной
const HORDE := 5             # группа от стольких зомби отмечена на карте
const MARGIN := 46.0
const CartIcon := preload("res://ui/cart_icon.gd")

var track: Track
var vehicle: Vehicle
var dispatcher: Dispatcher
var _sheet := Control.new()
var _roads: Array = []       # [линия, цвет, ширина в метрах]

func _ready() -> void:
	layer = 3
	hide()
	var back := ColorRect.new()
	back.color = Color(0.08, 0.06, 0.05, 0.95)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet.theme = preload("res://ui/theme.tres")
	_sheet.draw.connect(_paint)
	add_child(_sheet)

func open(new_track: Track, new_vehicle: Vehicle, new_dispatcher: Dispatcher) -> void:
	if new_track != track:
		track = new_track
		_survey()
	vehicle = new_vehicle
	dispatcher = new_dispatcher
	show()
	_sheet.queue_redraw()

## Собрать линии дорог один раз: крутые куски отдельно, чтобы их было видно.
func _survey() -> void:
	_roads.clear()
	var roads := track.find_children("*", "Road")
	for road: Road in roads.filter(func(road): return road.surface.wet) + roads.filter(func(road): return not road.surface.wet): # болото - пятно под дорогами
		var points := road.points()
		var line := PackedVector2Array()
		for point in points:
			line.append(Vector2(point.x, point.z))
		_roads.append([line, LINES.get(road.surface.key(), LINES.packed), road.width / 0.7 if road.surface.wet else minf(road.width, 16.0)])
		for i in points.size() - 1:
			var way := points[i + 1] - points[i]
			if absf(way.y) > Vector2(way.x, way.z).length() * tan(deg_to_rad(STEEP_FROM)):
				_roads.append([PackedVector2Array([line[i], line[i + 1]]), STEEP, road.width])

func _paint() -> void:
	if not is_instance_valid(track) or not is_instance_valid(vehicle):
		return
	var font := _sheet.get_theme_default_font()
	var side := minf(_sheet.size.x, _sheet.size.y) - MARGIN * 2.0
	var zoom := side / (track.half * 2.0)
	var middle := _sheet.size / 2.0
	var spot := func(at: Vector3) -> Vector2: return middle + Vector2(at.x, at.z) * zoom
	_sheet.draw_rect(Rect2(middle - Vector2.ONE * side / 2.0, Vector2.ONE * side), PAPER)
	for item in _roads:
		var line := PackedVector2Array()
		for point: Vector2 in item[0]:
			line.append(middle + point * zoom)
		_sheet.draw_polyline(line, item[1], maxf(item[2] * zoom * 0.7, 2.0), true)
	for bridge: Bridge in track.find_children("*", "Bridge"):
		var reach := bridge.global_basis.z * bridge.length / 2.0
		_sheet.draw_line(spot.call(bridge.global_position - reach), spot.call(bridge.global_position + reach), LINES.packed.lightened(0.5), 4.0, true)
		if bridge.state == Bridge.State.FALLEN:
			var at: Vector2 = spot.call(bridge.global_position)
			for way: Vector2 in [Vector2(11, 11), Vector2(11, -11)]:
				_sheet.draw_line(at - way, at + way, DEAD, 4.0, true)
	for highway: Highway in track.find_children("*", "Highway"):
		var from := 0.0
		for i in highway.gaps.size() + 1:
			var last := i == highway.gaps.size()
			var to := highway.length if last else highway.gaps[i].x - highway.gaps[i].y / 2.0
			_sheet.draw_line(spot.call(highway.point(from)), spot.call(highway.point(to)), DECK, 6.0, true)
			if not last:
				from = highway.gaps[i].x + highway.gaps[i].y / 2.0
	for group: ZombieGroup in track.find_children("*", "ZombieGroup"):
		if group.count >= HORDE:
			_sheet.draw_circle(spot.call(group.global_position), 3.0 + group.count * 0.35, DEAD)
	for ridge: Ridge in track.find_children("*", "Ridge"):
		var at: Vector2 = spot.call(ridge.global_position)
		var wing := Vector2(ridge.global_basis.x.x, ridge.global_basis.x.z) * ridge.wings * zoom
		_sheet.draw_line(at - wing, at + wing, GATE, 3.0, true)
		_text(font, at + Vector2(8, -6), ("%.1f" % ridge.gap).replace(".", ","), 14, GATE)
	for bridge: Bridge in track.find_children("*", "Bridge"):
		if bridge.limit > 0.0:
			# Тот же круглый знак, что стоит у въезда.
			var text := Bridge.tons(bridge.limit).trim_suffix(" т")
			var at: Vector2 = spot.call(bridge.global_position) + Vector2(20, -20)
			_sheet.draw_circle(at, 14.0, LOAD)
			_sheet.draw_circle(at, 11.0, Color("efe6d6"))
			var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			_sheet.draw_string(font, at + Vector2(-wide / 2.0, 5.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("1c1410"))
	for town in track.settlements():
		_paint_town(font, spot.call(town.global_position), town)
	_paint_cart(font, spot)
	_paint_car(spot.call(vehicle.global_position))
	var row := Vector2(24, 40)
	_text(font, row, "Карта (M - закрыть)", 20, Color("fff0d9"))
	for item in LEGEND:
		row.y += 26.0
		_sheet.draw_rect(Rect2(row + Vector2(0, -10), Vector2(16, 10)), item[1])
		_text(font, row + Vector2(24, 0), item[0], 15, Color("e8d8be"))

	# Как подъехать к городам, куда везём груз.
	row.y = _sheet.size.y - 24.0
	for town: Settlement in (dispatcher.destinations() if dispatcher.towns else []):
		_text(font, row, "%s: %s" % [town.title, town.approach.to_lower()], 14, town.color.lightened(0.45))
		row.y -= 22.0

func _paint_town(font: Font, at: Vector2, town: Settlement) -> void:
	_sheet.draw_circle(at, 11.0, Color("1c1410"))
	_sheet.draw_circle(at, 8.5, town.color)
	var orders := dispatcher.for_town(town) if dispatcher.towns else ([] as Array[Order])
	var title := town.title
	if orders:
		var boxes: int = orders.reduce(func(sum, order): return sum + order.left, 0)
		title += " · везём %s" % " и ".join(([str(boxes)] if boxes else []) + (["телегу"] if orders.any(func(order): return order.is_cart()) else []))
		for order in orders:
			if order.urgent():
				title += ", " + order.hurry()
	if town == dispatcher.target:
		_sheet.draw_arc(at, 15.0, 0.0, TAU, 32, Color("fff0d9"), 2.5, true)
	var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	# У верхних городов подпись снизу, чтобы не вылезала за лист.
	var shift := Vector2(-width / 2.0, 32.0 if at.y < _sheet.size.y / 2.0 else -20.0)
	_text(font, at + shift, title, 16, town.color.lightened(0.45))

## Телега из заказа, если она не на сцепке: цветом города, куда её везут.
func _paint_cart(font: Font, spot: Callable) -> void:
	var order := dispatcher.cart_order() if dispatcher.towns else null
	if not order or not is_instance_valid(order.cart_body) or order.cart_body == vehicle.cart:
		return
	var at: Vector2 = spot.call(order.cart_body.global_position)
	var color := order.to.color.lightened(0.45)
	if at.distance_to(spot.call(vehicle.global_position)) < 30.0: # рядом с машиной значки легли бы друг на друга
		at.x += 36.0
	CartIcon.paint(_sheet, at, color, true)
	_text(font, at + Vector2(22, 5), "телега лежит" if order.cart_body.is_down() else "телега", 14, color)

func _paint_car(at: Vector2) -> void:
	var ahead := Vector2(-vehicle.global_basis.z.x, -vehicle.global_basis.z.z).normalized()
	var wide := ahead.orthogonal()
	_sheet.draw_colored_polygon(PackedVector2Array([at + ahead * 15.0, at - ahead * 9.0 + wide * 9.0, at - ahead * 4.0, at - ahead * 9.0 - wide * 9.0]), Color("fff0d9"))

func _text(font: Font, at: Vector2, text: String, size: int, color: Color) -> void:
	_sheet.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color("150f0b"))
	_sheet.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
