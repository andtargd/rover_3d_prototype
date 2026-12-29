class_name Furrows
extends Node3D
## Вид колеи. Колёса рисуют следы на карте 512×512 точек, она покрывает 40×40 м вокруг машины.
## Рядом с машиной вместо рельефа лежит мелкая сетка, и шейдер опускает её по этой карте; дальше след - тёмная полоса.
## Только вид: на проходимость влияет Ruts, глубину колеса задаёт SurfaceData.sink. Рисует видеокарта, в тестах без окна этого узла нет.

const SIZE := 512            # точек карты следов
const SPAN := 40.0           # м, столько она покрывает; SPAN, DEEP - те же числа в furrows.gdshaderinc
const DEEP := 0.32           # м, глубже канавка не бывает
const SLOT := 2.5            # м: карта следов едет за машиной такими шагами
const SLOTS := 16            # SPAN / SLOT
const NEAR := 24             # м, сторона мелкой сетки
const CELL := 0.1            # м, её клетка
const REACH := 0.2           # м: на столько насыпанный край шире колеса
const OVERLAP := 0.04        # м: полосы заходят друг на друга, чтобы в повороте не было щелей
const WARM_UP := 1.5         # с: сетка видна с начала, чтобы её шейдер собрался в гараже, а не рывком в песке

var ground := ShaderMaterial.new()   # материал всего рельефа
var _fine := ShaderMaterial.new()
var _tints: Image                    # цвет рельефа по клеткам
var _net := MeshInstance3D.new()
var _sheet := SubViewport.new()
var _eraser := Node2D.new()
var _stamp := Node2D.new()
var _slot := Vector2i(1 << 20, 0)    # где середина карты следов, в шагах SLOT
var _box := Vector2i(1 << 20, 0)     # где середина мелкой сетки, м
var _last := Vector2.INF             # последний отпечаток: далеко от него мелкая сетка не нужна
var _warm := WARM_UP
var _wipes: Array[Rect2] = []        # что стереть и нарисовать в этом кадре, в точках
var _points := PackedVector2Array()
var _uvs := PackedVector2Array()
var _marks := PackedColorArray()
var _indices := PackedInt32Array()

func _init(side: int) -> void:
	_tints = Image.create(side, side, false, Image.FORMAT_RGBA8)
	ground.shader = load("res://track/ground.gdshader")
	_fine.shader = load("res://track/near_ground.gdshader")

## Запомнить цвет куска рельефа.
func paint(from: Vector2i, width: int, depth: int, colors: PackedColorArray) -> void:
	var piece := Image.create_from_data(width, depth, false, Image.FORMAT_RGBAF, colors.to_byte_array())
	piece.convert(Image.FORMAT_RGBA8)
	_tints.blit_rect(piece, Rect2i(0, 0, width, depth), from)

## Рельеф готов: отдать его мелкой сетке.
func setup(heights: PackedFloat32Array) -> void:
	var side := _tints.get_width()
	_fine.set_shader_parameter("heights", ImageTexture.create_from_image(Image.create_from_data(side, side, false, Image.FORMAT_RF, heights.to_byte_array())))
	_fine.set_shader_parameter("tints", ImageTexture.create_from_image(_tints))
	_tints = null

	_sheet.size = Vector2i(SIZE, SIZE)
	_sheet.disable_3d = true
	_sheet.gui_disable_input = true
	_sheet.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	_sheet.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_sheet)
	_eraser.draw.connect(_draw_wipes)
	_sheet.add_child(_eraser)
	_stamp.material = ShaderMaterial.new()
	_stamp.material.shader = load("res://track/furrow_stamp.gdshader")
	_stamp.draw.connect(_draw_stamps)
	_sheet.add_child(_stamp)

	var plane := PlaneMesh.new()
	plane.size = Vector2(NEAR, NEAR)
	plane.subdivide_width = roundi(NEAR / CELL) - 1
	plane.subdivide_depth = plane.subdivide_width
	_net.mesh = plane
	_net.material_override = _fine
	_net.custom_aabb = AABB(Vector3(-side, -100, -side), Vector3(side * 2, 200, side * 2)) # на место сетку ставит шейдер
	_net.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_net)
	for material: ShaderMaterial in [ground, _fine]:
		material.set_shader_parameter("furrows", _sheet.get_texture())

## Машина здесь: карта следов и мелкая сетка едут за ней.
func follow(at: Vector3) -> void:
	var here := Vector2(at.x, at.z)
	var slot := Vector2i((here / SLOT).round())
	if slot != _slot:
		_clear_new(slot)
		_slot = slot
		for material: ShaderMaterial in [ground, _fine]:
			material.set_shader_parameter("furrow_window", Vector3(slot.x * SLOT, slot.y * SLOT, SPAN / 2.0))
	_net.visible = _warm > 0.0 or _last.distance_to(here) < NEAR
	var box := Vector2i(here.round())
	if not _net.visible:
		box = Vector2i(1 << 20, 0) # дыры в рельефе нет
	if box != _box:
		_box = box
		var corners := Vector4(box.x, box.y, box.x, box.y) + Vector4(-NEAR, -NEAR, NEAR, NEAR) / 2.0
		for material: ShaderMaterial in [ground, _fine]:
			material.set_shader_parameter("near_box", corners)

## Продавить канавку по прямой. wide - ширина колеса, глубина в начале и в конце, м.
func press(from: Vector3, to: Vector3, wide: float, deep_from: float, deep_to: float) -> void:
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	var way := (b - a).normalized()
	_last = b
	var scale_to := SIZE / SPAN
	var reach := wide / 2.0 + REACH
	var side := way.orthogonal() * reach
	a -= way * OVERLAP
	b += way * OVERLAP
	var corners: Array[Vector2] = [a + side, a - side, b + side, b - side]
	var low := corners[0].min(corners[1]).min(corners[2]).min(corners[3]) * scale_to
	var high := corners[0].max(corners[1]).max(corners[2]).max(corners[3]) * scale_to
	# След на краю плитки продолжается с другой её стороны.
	for x in range(floori(low.x / SIZE), floori(high.x / SIZE) + 1):
		for y in range(floori(low.y / SIZE), floori(high.y / SIZE) + 1):
			var first := _points.size()
			for i in 4:
				_points.append(corners[i] * scale_to - Vector2(x, y) * SIZE)
				_uvs.append(Vector2(reach if i % 2 == 0 else -reach, 0))
				_marks.append(Color((deep_from if i < 2 else deep_to) / DEEP, wide / 2.0, 0))
			_indices.append_array([first, first + 1, first + 2, first + 1, first + 3, first + 2])

## Стереть то, что въехало в карту с другого края: там следы, оставленные 40 м назад.
func _clear_new(slot: Vector2i) -> void:
	var shift := slot - _slot
	var step := SIZE / float(SLOTS)
	if maxi(absi(shift.x), absi(shift.y)) >= SLOTS:
		_wipes = [Rect2(0, 0, SIZE, SIZE)]
		_points.clear()
		_uvs.clear()
		_marks.clear()
		_indices.clear()
		press(Vector3.ZERO, Vector3.RIGHT * 0.1, 0.1, 0.0, 0.0) # пустой: шейдер отпечатка собирается сейчас, а не на первом песке
		_last = Vector2.INF
		return
	for i in absi(shift.x):
		var column := slot.x + SLOTS / 2 - 1 - i if shift.x > 0 else slot.x - SLOTS / 2 + i
		_wipes.append(Rect2(posmod(column, SLOTS) * step, 0, step, SIZE))
	for i in absi(shift.y):
		var row := slot.y + SLOTS / 2 - 1 - i if shift.y > 0 else slot.y - SLOTS / 2 + i
		_wipes.append(Rect2(0, posmod(row, SLOTS) * step, SIZE, step))

func _process(delta: float) -> void:
	_warm -= delta
	if _wipes.is_empty() and _points.is_empty():
		return
	_eraser.queue_redraw()
	_stamp.queue_redraw()
	_sheet.render_target_update_mode = SubViewport.UPDATE_ONCE

func _draw_wipes() -> void:
	for wipe in _wipes:
		_eraser.draw_rect(wipe, Color.BLACK)
	_wipes.clear()

func _draw_stamps() -> void:
	if _points.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(_stamp.get_canvas_item(), _indices, _points, _marks, _uvs)
	_points.clear()
	_uvs.clear()
	_marks.clear()
	_indices.clear()
