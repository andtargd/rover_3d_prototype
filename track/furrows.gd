class_name Furrows
extends Node3D
## Вид земли и колеи. Колёса рисуют следы на двух картах вокруг машины (RutSheet): ближняя подробная, дальняя грубая.
## Рядом с машиной вместо рельефа лежит мелкая сетка, и шейдер опускает её по ближней карте; дальше след - только свет и тень.
## Все следы в радиусе Ruts.keep записаны отрезками: по записи карта рисуется заново, когда машина возвращается. Дальше их стирают вместе с колеёй Ruts.
## Только вид: на проходимость влияет Ruts, глубину колеса задаёт SurfaceData.sink. В тестах без окна этого узла нет.

const RutSheet := preload("res://track/rut_sheet.gd") # не class_name: иначе игра без запуска редактора его не найдёт
const SIZE := 512            # точек ближней карты
const SPAN := 40.0           # м, столько она покрывает; SPAN, DEEP - те же числа в furrows.gdshaderinc, DEEP ещё в furrow_stamp.gdshader
const DEEP := 0.5            # м, глубже канавка не бывает
const SLOT := 2.5            # м: ближняя карта едет за машиной такими шагами
const FAR_SIZE := 2048       # точек дальней карты, она покрывает весь радиус Ruts.keep
const NEAR := 24             # м, сторона мелкой сетки
const CELL := 0.1            # м, её клетка
const HEAL_STEP := 1.0       # с: затягивающийся след перерисовывают чуть мельче раз в столько
const DRY_STEP := 0.3        # с: то же в песке, он осыпается за секунду
const FRESH_CELL := 0.3125   # м: клетка, в которой новый след не даёт старому рисоваться поверх себя
const FRESH_SIDE := 128      # SPAN / FRESH_CELL: клетки повторяются вместе с картой следов, иначе их копилось бы всё больше
const FRESH_LAG := 1.5       # с: передние и задние колёса одной машины - ещё один след
const WARM_UP := 1.5         # с: сетка видна с начала, чтобы её шейдер собрался в гараже, а не рывком в песке
const STROKE := 1.0          # м: прямые отпечатки одного колеса записываются отрезками до такой длины
const STRAIGHT := 0.9995     # косинус 1,8 градуса: сильнее повернул - новый отрезок
const FIELDS := 8            # чисел на отрезок: x и z начала, x и z конца, ширина, глубина в начале и в конце, во сколько раз она была больше сначала
const CROWD := 800           # отрезков в квадрате Ruts.CHUNK: дальше забываются самые старые, их всё равно перекрыли

var ground := ShaderMaterial.new()   # материал всего рельефа
var _fine := ShaderMaterial.new()
var _tints: Image                    # свой цвет рельефа по клеткам
var _net := MeshInstance3D.new()
var _near := RutSheet.new(SIZE, SPAN, SLOT)
var _far := RutSheet.new(FAR_SIZE, Ruts.keep * 2.0, Ruts.CHUNK)
var _strokes := {}                   # квадрат Ruts.CHUNK -> Strokes
var _open := {}                      # номер колеса -> отрезок, который ещё растёт
var _old_near := false               # записанные следы под мелкой сеткой
var _box := RutSheet.NOWHERE         # где середина мелкой сетки, м
var _last := Vector2.INF             # последний отпечаток: далеко от следов мелкая сетка не нужна
var _warm := WARM_UP
var _soft: Array[Mark] = []          # следы в болоте по порядку: когда их перерисовать
var _loose: Array[Mark] = []         # то же в песке
var _fresh := {}                     # клетка FRESH_CELL -> когда здесь проехали в последний раз и какое колесо
var _clock := 0.0

## След, который затягивается.
class Mark:
	var next: float                  # когда перерисовать
	var born: float
	var heal: float                  # за сколько затянется, с
	var left: float                  # какая доля глубины останется
	var from: Vector3
	var to: Vector3
	var wide: float
	var deep: Vector2                # глубина в начале и в конце, м
	var dry: bool                    # песок, а не болото
	var who: int                     # чьё колесо

class Strokes:
	var list := PackedFloat32Array()

func _init(side: int) -> void:
	_tints = Image.create(side, side, false, Image.FORMAT_RGBA8)
	ground.shader = load("res://track/ground.gdshader")
	_fine.shader = load("res://track/near_ground.gdshader")

## Запомнить свой цвет куска рельефа.
func paint(from: Vector2i, width: int, depth: int, colors: PackedColorArray) -> void:
	var piece := Image.create_from_data(width, depth, false, Image.FORMAT_RGBAF, colors.to_byte_array())
	piece.convert(Image.FORMAT_RGBA8)
	_tints.blit_rect(piece, Rect2i(0, 0, width, depth), from)

## Рельеф готов: отдать его мелкой сетке. lands - что за земля в клетках, Track._lands().
func setup(heights: PackedFloat32Array, lands: PackedByteArray) -> void:
	var side := _tints.get_width()
	_fine.set_shader_parameter("heights", ImageTexture.create_from_image(Image.create_from_data(side, side, false, Image.FORMAT_RF, heights.to_byte_array())))
	_fine.set_shader_parameter("tints", ImageTexture.create_from_image(_tints))
	_tints = null
	var land := Image.create_from_data(side, side, false, Image.FORMAT_RGB8, lands)
	var even := ceili(side / 4.0) * 4
	land.crop(even, even) # иначе уменьшенные копии сдвинулись бы относительно клеток
	land.generate_mipmaps()

	add_child(_near)
	add_child(_far)
	var plane := PlaneMesh.new()
	plane.size = Vector2(NEAR, NEAR)
	plane.subdivide_width = roundi(NEAR / CELL) - 1
	plane.subdivide_depth = plane.subdivide_width
	_net.mesh = plane
	_net.material_override = _fine
	_net.custom_aabb = AABB(Vector3(-side, -100, -side), Vector3(side * 2, 200, side * 2)) # на место сетку ставит шейдер
	_net.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_net)
	_set_all({
		"furrows": _near.get_texture(), "far_furrows": _far.get_texture(),
		"grains": load("res://track/sand_grains.res"), "ripples": load("res://track/sand_ripples.res"),
		"cracks": load("res://track/road_cracks.res"), "patches": load("res://track/land_patches.res"),
		"land": ImageTexture.create_from_image(land), "land_half": (side - 1) / 2.0,
		"packed_tint": Track.LAND[0].tint, "roadside_tint": Track.LAND[1].tint, "shallow_tint": Track.LAND[2].tint, "deep_tint": Track.LAND[3].tint,
	})

func _set_all(values: Dictionary) -> void:
	for material: ShaderMaterial in [ground, _fine]:
		for key: String in values:
			material.set_shader_parameter(key, values[key])

## Забыть все следы: приехала новая машина, прежней колеи у неё нет.
func forget() -> void:
	_strokes.clear()
	_open.clear()
	_soft.clear()
	_loose.clear()
	_fresh.clear()
	_last = Vector2.INF
	_old_near = false
	_near.cover(SPAN, SLOT)
	_far.cover(Ruts.keep * 2.0, Ruts.CHUNK)

## Радиус Ruts.keep поменяли: дальняя карта рисуется заново.
func resize() -> void:
	_far.cover(Ruts.keep * 2.0, Ruts.CHUNK)

## Машина здесь: карты следов и мелкая сетка едут за ней.
func follow(at: Vector3) -> void:
	var here := Vector2(at.x, at.z)
	var far_was := _far.middle
	for strip in _far.follow(here):
		_redraw(_far, strip)
	if _far.middle != far_was:
		var window := Ruts.window(here)
		for chunk: Vector2i in _strokes.keys():
			if not window.has_point(chunk):
				_strokes.erase(chunk)
		_set_all({"far_window": Vector3(_far.center().x, _far.center().y, _far.span / 2.0)})
	var near_was := _near.middle
	if Vector2i((here / SLOT).round()) != near_was:
		for who: int in _open.keys():
			_close(who)
	for strip in _near.follow(here):
		_redraw(_near, strip)
	if _near.middle != near_was:
		_old_near = _any_near(here)
		_set_all({"furrow_window": Vector3(_near.center().x, _near.center().y, SPAN / 2.0)})
	_net.visible = _warm > 0.0 or _old_near or not _soft.is_empty() or _last.distance_to(here) < NEAR
	var box := Vector2i(here.round())
	if not _net.visible:
		box = RutSheet.NOWHERE # дыры в рельефе нет
	if box != _box:
		_box = box
		_set_all({"near_box": Vector4(box.x, box.y, box.x, box.y) + Vector4(-NEAR, -NEAR, NEAR, NEAR) / 2.0})

func _any_near(here: Vector2) -> bool:
	var box := Rect2(here, Vector2.ZERO).grow(NEAR / 2.0 + SLOT)
	for chunk: Vector2i in _strokes:
		if box.intersects(Rect2(chunk * Ruts.CHUNK, Vector2.ONE * Ruts.CHUNK)):
			return true
	return false

## Продавить канавку по прямой. wide - ширина колеса, глубина в начале и в конце, м; earth - что за земля, без неё след остаётся как есть; who - номер колеса.
func press(from: Vector3, to: Vector3, wide: float, deep_from: float, deep_to: float, earth: SurfaceData = null, who := 0) -> void:
	_last = Vector2(to.x, to.z)
	var dry := earth != null and not earth.wet
	var deep := Vector2(deep_from, deep_to)
	_near.stamp(from, to, wide, deep, deep if dry else Vector2.ZERO)
	if earth and earth.wet and earth.heal > 0.0:
		_close(who)
		_far.stamp(from, to, wide, deep, Vector2.ZERO)
	else:
		_record(from, to, wide, deep, earth, who)
	if earth == null or earth.heal <= 0.0:
		return
	var mark := Mark.new()
	mark.next = _clock + (DRY_STEP if dry else HEAL_STEP)
	mark.born = _clock
	mark.heal = earth.heal
	mark.left = earth.heal_left
	mark.from = from
	mark.to = to
	mark.wide = wide
	mark.deep = deep
	mark.dry = dry
	mark.who = who
	(_loose if dry else _soft).append(mark)
	for x in [-1, 0, 1]:
		for z in [-1, 0, 1]:
			_fresh[_fresh_cell(to, x, z)] = Vector2(_clock, who)

## Запомнить след, который останется. Пока колесо едет прямо, отрезок растёт.
func _record(from: Vector3, to: Vector3, wide: float, deep: Vector2, earth: SurfaceData, who: int) -> void:
	var open: Mark = _open.get(who)
	if open:
		if open.to == from and open.from.distance_to(to) <= STROKE and absf(open.wide - wide) < 0.03 and open.dry == (earth != null) \
				and open.from.direction_to(open.to).dot(from.direction_to(to)) > STRAIGHT:
			open.to = to
			open.deep.y = deep.y
			return
		_close(who)
	open = Mark.new()
	open.from = from
	open.to = to
	open.wide = wide
	open.deep = deep
	open.dry = earth != null
	open.left = earth.heal_left if earth and earth.heal > 0.0 else 1.0
	_open[who] = open

func _close(who: int) -> void:
	var open: Mark = _open.get(who)
	if not open:
		return
	_open.erase(who)
	var deep := open.deep * open.left
	_far.stamp(open.from, open.to, open.wide, deep, open.deep if open.dry else Vector2.ZERO)
	var chunk := Ruts.chunk_of((open.from + open.to) / 2.0)
	if not _strokes.has(chunk):
		_strokes[chunk] = Strokes.new()
	var strokes: Strokes = _strokes[chunk]
	strokes.list.append_array([open.from.x, open.from.z, open.to.x, open.to.z, open.wide, deep.x, deep.y, 1.0 / open.left if open.dry else 0.0])
	if strokes.list.size() > CROWD * FIELDS:
		@warning_ignore("integer_division")
		strokes.list = strokes.list.slice(CROWD / 4 * FIELDS)

## Нарисовать записанные следы, которые задевают эту полосу, м. Что вылезет за край карты, отрежет шейдер.
func _redraw(sheet: RutSheet, strip: Rect2) -> void:
	var wanted := strip.grow(RutSheet.DRY_REACH + 0.3)
	var around := wanted.grow(STROKE) # отрезок лежит в квадрате своей середины и может из него торчать
	for chunk: Vector2i in _strokes:
		if not around.intersects(Rect2(chunk * Ruts.CHUNK, Vector2.ONE * Ruts.CHUNK)):
			continue
		var list: PackedFloat32Array = _strokes[chunk].list
		for i in range(0, list.size(), FIELDS):
			var a := Vector2(list[i], list[i + 1])
			var b := Vector2(list[i + 2], list[i + 3])
			if wanted.has_point(a) or wanted.has_point(b):
				var deep := Vector2(list[i + 5], list[i + 6])
				sheet.stamp(Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y), list[i + 4], deep, deep * list[i + 7])

func _fresh_cell(at: Vector3, x := 0, z := 0) -> int:
	return posmod(roundi(at.x / FRESH_CELL) + x, FRESH_SIDE) * FRESH_SIDE + posmod(roundi(at.z / FRESH_CELL) + z, FRESH_SIDE)

## След затягивается: его рисуют поверх себя всё мельче. Перерисованный уходит в конец очереди, поэтому она всегда по времени,
## а очередей две: песок осыпается быстро, болото смыкается долго.
func _heal(marks: Array[Mark], step: float) -> void:
	while not marks.is_empty() and marks[0].next <= _clock:
		var mark: Mark = marks.pop_front()
		# Уехал за край карты: там уже лежат чужие следы. Метр запаса - на ширину колеса.
		var near := _near.has(mark.to, 1.0)
		if not near and (mark.dry or not _far.has(mark.to, 1.0)):
			continue
		var newest: Vector2 = _fresh.get(_fresh_cell(mark.to), Vector2.ZERO)
		if mark.dry:
			# Следом прошло другое колесо: дальше осыпается уже его след.
			if newest.x > mark.born and int(newest.y) != mark.who:
				continue
		elif newest.x > mark.born + FRESH_LAG and newest.x + mark.heal > _clock:
			# Старый след под новым ждёт, пока затянется новый: иначе он раз в секунду проступал бы поверх.
			mark.next = _clock + step
			marks.append(mark)
			continue
		var part := clampf((_clock - mark.born) / mark.heal, 0.0, 1.0)
		var deep := mark.deep * lerpf(1.0, mark.left, part)
		if near:
			_near.stamp(mark.from, mark.to, mark.wide, deep, mark.deep if mark.dry else Vector2.ZERO)
		if not mark.dry:
			_far.stamp(mark.from, mark.to, mark.wide, deep, Vector2.ZERO)
		if part < 1.0:
			mark.next = _clock + step
			marks.append(mark)

func _process(delta: float) -> void:
	_warm -= delta
	_clock += delta
	_heal(_soft, HEAL_STEP)
	_heal(_loose, DRY_STEP)
