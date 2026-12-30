extends SubViewport
## Карта следов вокруг машины: квадратная картинка, r - глубина канавки, g - высота края. Мир лежит на ней плиткой, поэтому при езде
## она не сдвигается: полоса, которая въезжает с одного края, стирается и занимает место уехавшей. Рисует видеокарта.

const REACH := 0.2           # м: на столько насыпанный край шире колеса
const DRY_REACH := 0.85      # м: то же в песке, там ещё и откос
const OVERLAP := 0.04        # м: полосы заходят друг на друга, чтобы в повороте не было щелей
const NOWHERE := Vector2i(1 << 20, 0)
const TILES := 64            # номера плиток в шейдере: от -64 до 63

var span := 0.0              # м, сторона карты
var middle := NOWHERE        # где середина карты, в шагах
var _step := 1.0             # м: карта едет за машиной такими шагами
var _slots := 1              # span / _step
var _eraser := Node2D.new()
var _stamp := Node2D.new()
var _wipes: Array[Rect2] = [] # что стереть и нарисовать в этом кадре, в точках
var _points := PackedVector2Array()
var _uvs := PackedVector2Array()
var _marks := PackedColorArray()
var _indices := PackedInt32Array()

func _init(side: int, new_span: float, step: float) -> void:
	size = Vector2i(side, side)
	disable_3d = true
	gui_disable_input = true
	render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_eraser.draw.connect(_draw_wipes)
	add_child(_eraser)
	_stamp.material = ShaderMaterial.new()
	_stamp.material.shader = load("res://track/furrow_stamp.gdshader")
	_stamp.material.set_shader_parameter("side", float(side))
	_stamp.draw.connect(_draw_stamps)
	add_child(_stamp)
	cover(new_span, step)

## Сколько метров покрывать. После этого карта пуста и ждёт follow().
func cover(new_span: float, step: float) -> void:
	span = new_span
	_step = step
	_slots = roundi(span / step)
	middle = NOWHERE

func center() -> Vector2:
	return Vector2(middle) * _step

func has(at: Vector3, margin: float) -> bool:
	var away := (Vector2(at.x, at.z) - center()).abs()
	return maxf(away.x, away.y) < span / 2.0 - margin

## Машина здесь. Возвращает въехавшие в карту полосы, в метрах: они чистые, старые следы туда надо нарисовать заново.
func follow(here: Vector2) -> Array[Rect2]:
	var fresh: Array[Rect2] = []
	var slot := Vector2i((here / _step).round())
	if slot == middle:
		return fresh
	var shift := slot - middle
	middle = slot
	_stamp.material.set_shader_parameter("middle", center() * size.x / span)
	@warning_ignore("integer_division")
	var low := slot - Vector2i.ONE * (_slots / 2)
	if maxi(absi(shift.x), absi(shift.y)) >= _slots:
		_wipes = [Rect2(Vector2.ZERO, size)]
		_forget_stamps()
		stamp(Vector3.ZERO, Vector3.RIGHT * 0.1, 0.1, Vector2.ZERO, Vector2.ZERO) # пустой: шейдер отпечатка собирается сейчас, а не на первом песке
		fresh.append(Rect2(Vector2(low) * _step, Vector2.ONE * span))
		return fresh
	var wide := size.x / float(_slots)
	for i in absi(shift.x):
		var column := low.x + (_slots - 1 - i if shift.x > 0 else i)
		_wipes.append(Rect2(posmod(column, _slots) * wide, 0, wide, size.y))
		fresh.append(Rect2(column * _step, low.y * _step, _step, span))
	for i in absi(shift.y):
		var row := low.y + (_slots - 1 - i if shift.y > 0 else i)
		_wipes.append(Rect2(0, posmod(row, _slots) * wide, size.x, wide))
		fresh.append(Rect2(low.x * _step, row * _step, span, _step))
	return fresh

## Канавка по прямой. wide - ширина колеса; deep - глубина в начале и в конце, м; dug - какой она была сначала, если это песок.
func stamp(from: Vector3, to: Vector3, wide: float, deep: Vector2, dug: Vector2) -> void:
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	var way := (b - a).normalized()
	var scale_to := size.x / span
	var reach := wide / 2.0 + (DRY_REACH if dug != Vector2.ZERO else REACH)
	var side := way.orthogonal() * reach
	a -= way * OVERLAP
	b += way * OVERLAP
	var corners: Array[Vector2] = [a + side, a - side, b + side, b - side]
	var low := corners[0].min(corners[1]).min(corners[2]).min(corners[3]) * scale_to
	var high := corners[0].max(corners[1]).max(corners[2]).max(corners[3]) * scale_to
	# След на краю плитки продолжается с другой её стороны.
	for x in range(floori(low.x / size.x), floori(high.x / size.x) + 1):
		for y in range(floori(low.y / size.x), floori(high.y / size.x) + 1):
			var first := _points.size()
			var tile := x + TILES + (y + TILES) * TILES * 2
			for i in 4:
				_points.append(corners[i] * scale_to - Vector2(x, y) * size.x)
				_uvs.append(Vector2(reach if i % 2 == 0 else -reach, tile))
				_marks.append(Color((deep.x if i < 2 else deep.y) / Furrows.DEEP, wide / 2.0, (dug.x if i < 2 else dug.y) / Furrows.DEEP))
			_indices.append_array([first, first + 1, first + 2, first + 1, first + 3, first + 2])

func _process(_delta: float) -> void:
	if _wipes.is_empty() and _points.is_empty():
		return
	_eraser.queue_redraw()
	_stamp.queue_redraw()
	render_target_update_mode = SubViewport.UPDATE_ONCE

func _draw_wipes() -> void:
	for wipe in _wipes:
		_eraser.draw_rect(wipe, Color.BLACK)
	_wipes.clear()

func _draw_stamps() -> void:
	if _points.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(_stamp.get_canvas_item(), _indices, _points, _marks, _uvs)
	_forget_stamps()

func _forget_stamps() -> void:
	_points.clear()
	_uvs.clear()
	_marks.clear()
	_indices.clear()
