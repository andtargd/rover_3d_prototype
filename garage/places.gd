class_name Places
extends Control
## Места на машине, куда ставятся детали: контуры поверх картинки и подписи. Пустое место обведено пунктиром.
## Нажать можно и на подпись, и на саму деталь.

signal chosen(slot: String)

const AMBER := Color("ffc562")
const FAINT := Color(1.0, 0.85, 0.6, 0.4)
const INK := Color("2a1810")
const GAP := 6.0             # пикселей между подписями
const AWAY := 64.0           # пикселей от детали до подписи
const DASH := 7.0

enum Need { FILLED, SPARE, MISSING } # занято; можно занять (нос, третья ось); без этого не поедет

var selected := ""
var area := Rect2()          # здесь помещаются подписи
var _car: Vehicle
var _spots: Array[Dictionary] = [] # {slot, need, center, corners, lines}: точки в координатах машины
var _chips := {}             # место -> Button
var _hovered := ""
var _shapes: Array = []      # [место, многоугольник на экране, расстояние до камеры]
var _anchors := {}           # место -> точка на экране

func setup(car: Vehicle, data: BuildData) -> void:
	_car = car
	_spots.clear()
	var plan := car.plan
	for i in plan.wheels.size():
		var slot := plan.wheel_slot(i)
		for x: float in plan.wheel_places(i):
			_add_wheel(slot, Vector3(x, plan.ground + plan.wheels[i].radius, plan.axle_z[i]), plan.wheels[i].radius, plan.tread(i), Need.MISSING if slot in plan.empty else Need.FILLED)
	if data.frame.spare_axle and not data.has_extra():
		var like := plan.wheels[-1]
		for side in [-1.0, 1.0]:
			_add_wheel("middle_wheel", Vector3(side * (data.frame.width - like.width) / 2.0, plan.ground + like.radius, data.frame.spare_axle.z), like.radius, like.width, Need.SPARE)
	var engine := plan.build.engine.size()
	_add_box("engine", plan.engine_point, Vector3.ONE * engine, Need.MISSING if "engine" in plan.empty else Need.FILLED)
	var tall := maxf(plan.bay.wall, plan.bay.grid.z * Cargo.BOX_HEIGHT)
	_add_box("bay", Vector3(0, plan.bed + tall / 2.0, plan.bed_z), Vector3(plan.bay.outside().x, tall, plan.bay.outside().y), Need.FILLED)
	var depth := data.plough.depth if data.plough else 0.5
	var low := plan.plough_clearance() if data.plough else 0.3
	_add_box("plough", Vector3(0, plan.ground + low + 0.28, plan.plough_z() - depth / 2.0), Vector3(plan.width, 0.56, depth), Need.FILLED if data.plough else Need.SPARE)

func need(slot: String) -> Need:
	for spot in _spots:
		if spot.slot == slot:
			return spot.need
	return Need.FILLED

## Все точки места в координатах машины: сюда летят искры.
func centers(slot: String) -> Array:
	return _spots.filter(func(spot): return spot.slot == slot).map(func(spot): return spot.center)

func _add_wheel(slot: String, center: Vector3, radius: float, width: float, state: Need) -> void:
	var lines: Array[PackedVector3Array] = []
	var corners := PackedVector3Array()
	for side in [-0.5, 0.5]:
		var ring := PackedVector3Array()
		for i in 25:
			var angle := i * TAU / 24.0
			ring.append(center + Vector3(side * width, sin(angle) * radius, cos(angle) * radius))
		lines.append(ring)
		corners.append_array(ring)
	_spots.append({slot = slot, need = state, center = center, corners = corners, lines = lines})

func _add_box(slot: String, center: Vector3, box: Vector3, state: Need) -> void:
	var corners := PackedVector3Array()
	for i in 8:
		corners.append(center + box / 2.0 * Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1))
	var lines: Array[PackedVector3Array] = []
	for i in 8:
		for bit in [1, 2, 4]:
			if not i & bit:
				lines.append(PackedVector3Array([corners[i], corners[i | bit]]))
	_spots.append({slot = slot, need = state, center = center, corners = corners, lines = lines})

## Подписи: место -> что на нём стоит.
func caption(captions: Dictionary) -> void:
	for slot: String in _chips.keys():
		if slot not in captions:
			_chips[slot].queue_free()
			_chips.erase(slot)
	for slot: String in captions:
		if not _chips.has(slot):
			var chip := Button.new()
			chip.focus_mode = Control.FOCUS_NONE
			chip.add_theme_font_size_override("font_size", 13)
			chip.pressed.connect(func(): chosen.emit(slot))
			chip.mouse_entered.connect(func(): _hovered = slot)
			chip.mouse_exited.connect(func(): _hovered = "")
			add_child(chip)
			_chips[slot] = chip
		_chips[slot].text = captions[slot]
		_chips[slot].reset_size()
		if need(slot) == Need.MISSING:
			_chips[slot].add_theme_color_override("font_color", AMBER)
		else:
			_chips[slot].remove_theme_color_override("font_color")

## Место под курсором: ближнее к камере.
func at(point: Vector2) -> String:
	var best := ""
	var nearest := INF
	for shape in _shapes:
		if shape[2] < nearest and Geometry2D.is_point_in_polygon(point, shape[1]):
			nearest = shape[2]
			best = shape[0]
	return best

func hover(point: Vector2) -> void:
	_hovered = at(point)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hovered else Control.CURSOR_ARROW

## Пересчитать, где места на экране. Вызывает гараж после того, как поставил камеру.
func follow(camera: Camera3D) -> void:
	_shapes.clear()
	_anchors.clear()
	var depth := {}
	for spot in _spots:
		var points := PackedVector2Array()
		for corner: Vector3 in spot.corners:
			points.append(camera.unproject_position(_car.global_transform * corner))
		var away := camera.global_position.distance_to(_car.global_transform * (spot.center as Vector3))
		_shapes.append([spot.slot, Geometry2D.convex_hull(points), away])
		if away < depth.get(spot.slot, INF): # подпись у ближнего колеса
			depth[spot.slot] = away
			_anchors[spot.slot] = camera.unproject_position(_car.global_transform * (spot.center as Vector3))
		spot.flat = spot.lines.map(func(line: PackedVector3Array):
			var flat := PackedVector2Array()
			for point in line:
				flat.append(camera.unproject_position(_car.global_transform * point))
			return flat)
	_arrange(camera.unproject_position(_car.global_position))
	queue_redraw()

## Подписи расходятся от середины машины и не наезжают друг на друга.
func _arrange(middle: Vector2) -> void:
	var boxes := {}
	for slot: String in _chips:
		if not _anchors.has(slot):
			continue
		var out: Vector2 = _anchors[slot] - middle
		out = out.normalized() if out.length() > 12.0 else Vector2.UP
		if slot in ["bay", "engine"]: # они внутри машины, а колёса внизу
			out = Vector2(out.x * 0.7, -1.0).normalized()
		elif slot.ends_with("_wheel"):
			out = Vector2(out.x, maxf(out.y, 0.5)).normalized()
		var extent: Vector2 = _chips[slot].size
		boxes[slot] = Rect2(_anchors[slot] + out * AWAY - extent / 2.0, extent)
	for turn in 12:
		for a: String in boxes:
			for b: String in boxes:
				if a >= b:
					continue
				var one: Rect2 = boxes[a].grow(GAP / 2.0)
				var two: Rect2 = boxes[b].grow(GAP / 2.0)
				if not one.intersects(two):
					continue
				var over := one.intersection(two).size
				var push := Vector2(0, over.y / 2.0) if over.y < over.x else Vector2(over.x / 2.0, 0)
				var side := (one.get_center() - two.get_center()).sign()
				if side.x == 0.0: side.x = 1.0
				if side.y == 0.0: side.y = 1.0
				boxes[a].position += push * side
				boxes[b].position -= push * side
		for slot: String in boxes:
			boxes[slot].position = boxes[slot].position.clamp(area.position, (area.end - boxes[slot].size).max(area.position))
	for slot: String in boxes:
		_chips[slot].position = boxes[slot].position.round()

func _draw() -> void:
	for spot in _spots:
		if not spot.has("flat"):
			continue
		var active: bool = spot.slot in [selected, _hovered]
		if spot.need == Need.FILLED and not active:
			continue
		var color := AMBER if active or spot.need == Need.MISSING else FAINT
		for line: PackedVector2Array in spot.flat:
			if spot.need == Need.FILLED:
				draw_polyline(line, color, 2.0, true)
			else:
				_dashed(line, color, 2.0 if spot.need == Need.MISSING or active else 1.5)
	for slot: String in _chips:
		if not _anchors.has(slot):
			continue
		var chip: Rect2 = _chips[slot].get_rect()
		var to: Vector2 = (_anchors[slot] as Vector2).clamp(chip.position, chip.end)
		var color := AMBER if slot in [selected, _hovered] else Color(1.0, 0.94, 0.85, 0.7)
		draw_line(_anchors[slot], to, INK, 3.5, true)
		draw_line(_anchors[slot], to, color, 1.5, true)
		draw_circle(_anchors[slot], 4.5, INK)
		draw_circle(_anchors[slot], 3.0, color)
		if slot == selected:
			draw_rect(chip.grow(2.0), AMBER, false, 2.0)

## Пунктир вдоль ломаной: на окружности штрихи не сбиваются на каждом звене.
func _dashed(line: PackedVector2Array, color: Color, width: float) -> void:
	var walked := 0.0
	for i in line.size() - 1:
		var from := line[i]
		var length := from.distance_to(line[i + 1])
		if length < 0.01 or length > 4000.0:
			continue
		var way := (line[i + 1] - from) / length
		var at_now := 0.0
		while at_now < length:
			var phase := fmod(walked + at_now, DASH * 2.0)
			var step := minf((DASH if phase < DASH else DASH * 2.0) - phase + 0.01, length - at_now)
			if phase < DASH:
				draw_line(from + way * at_now, from + way * (at_now + step), color, width)
			at_now += step
		walked += length
