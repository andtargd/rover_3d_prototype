@tool
class_name Track
extends Node3D
## Основа карты: сетка высот 1 м, меш, столкновения. Рельеф задают наследники.

const PACKED := preload("res://data/surfaces/packed.tres")
const ROADSIDE := preload("res://data/surfaces/roadside.tres")
const SHALLOW_SAND := preload("res://data/surfaces/shallow_sand.tres")
const DEEP_SAND := preload("res://data/surfaces/deep_sand.tres")
const LAND: Array[SurfaceData] = [PACKED, ROADSIDE, SHALLOW_SAND, DEEP_SAND] # от мелкого к глубокому: цвет темнеет, соседние переходят друг в друга
const CHUNK := 70             # сторона куска меша, м
const HARD := 0.5             # прозрачность цвета у твёрдой земли; у мокрой 0, у песка 1: по ней шейдер рисует рябь или лужи
const SAND_RISE := 0.12       # м на метр: так полого песок поднимается от твёрдой земли к своей полной глубине
const SOIL := &"soil"         # группа рельефа: в мосты, скалы и обломки колёса не проваливаются

var half := 90               # полуразмер карты, м
var furrows: Furrows         # вид колеи; в редакторе и без окна его нет
var _noise := FastNoiseLite.new()
var _heights := PackedFloat32Array()
var _sand := PackedFloat32Array() # м: на сколько песок в клетке лежит выше твёрдой земли; в _heights он уже вошёл
var _zones: Array[SurfaceZone] = []

func _ready() -> void:
	_noise.seed = 7
	_noise.frequency = 0.035
	for node in find_children("*", "SurfaceZone"):
		_zones.append(node)
	_prepare()
	_make_heights()
	_make_terrain()
	# Всё, что стоит на карте, опускается на рельеф. В редакторе не трогаем, чтобы сдвиг не сохранился в сцену.
	if Engine.is_editor_hint():
		return
	for node in find_children("*", "Node3D"):
		if node is Rock or node is Debris or node is Checkpoint or node is Label3D or node is Signpost:
			node.global_position.y += ground(node.global_position.x, node.global_position.z)
	_decorate()

## Подготовка до расчёта высот.
func _prepare() -> void:
	pass

## Трава на мокрых участках.
func _decorate() -> void:
	for zone in _zones:
		if zone.surface.wet:
			var spots := PackedVector2Array()
			for x in range(int(-zone.size.x / 2.0), int(zone.size.x / 2.0)):
				for z in range(int(-zone.size.y / 2.0), int(zone.size.y / 2.0)):
					var at := zone.to_global(Vector3(x, 0, z))
					spots.append(Vector2(at.x, at.z))
			add_child(Reeds.new(self, spots, PackedVector2Array()))

func _shape(_x: float, _z: float) -> float:
	return 0.0

## Мелкие неровности: добавляются после сглаживания.
func _detail(_x: int, _z: int) -> float:
	return 0.0

func routes() -> Array[Route]:
	var list: Array[Route] = []
	for node in find_children("*", "Route"):
		list.append(node)
	return list

## Где в начале заезда стоят телеги: [вид из cart.gd, x, z, поворот в градусах].
func carts() -> Array:
	return []

## Посёлки с заказами; есть только на карте доставки.
func settlements() -> Array[Settlement]:
	var list: Array[Settlement] = []
	for node in find_children("*", "Settlement"):
		list.append(node)
	return list

func surface_at(point: Vector3) -> SurfaceData:
	for zone in _zones:
		if zone.contains(point):
			return zone.surface
	return PACKED

## Высота земли в точке, вместе с песком.
func ground(x: float, z: float) -> float:
	return _sample(_heights, x, z)

## На сколько здесь проваливается колесо этого размера, м. В песке - пока под ним есть песок: у края его меньше, и дно выходит вровень с дорогой.
func sink_at(point: Vector3, surface: SurfaceData, size: int) -> float:
	if surface.pile() <= 0.0:
		return surface.sink[size]
	return _sample(_sand, point.x, point.z) * surface.sink[size] / surface.pile()

## Значение сетки в точке, с интерполяцией.
func _sample(list: PackedFloat32Array, x: float, z: float) -> float:
	var side := half * 2 + 1
	var fx := clampf(x + half, 0.0, side - 1.001)
	var fz := clampf(z + half, 0.0, side - 1.001)
	var i := int(fz) * side + int(fx)
	var tx := fx - int(fx)
	return lerpf(lerpf(list[i], list[i + 1], tx), lerpf(list[i + side], list[i + side + 1], tx), fz - int(fz))

func _dunes(x: float, z: float) -> float:
	return _noise.get_noise_2d(x, z)

func _rim(x: float, z: float) -> float:
	var out := maxf(absf(x), absf(z)) - (half - 12.0)
	return 0.0 if out <= 0.0 else out * out * 0.09

func _make_heights() -> void:
	var side := half * 2 + 1
	var raw := PackedFloat32Array()
	raw.resize(side * side)
	for j in side:
		for i in side:
			raw[j * side + i] = _shape(i - half, j - half)
	# Один проход сглаживания скругляет переломы склонов.
	_heights = raw.duplicate()
	for j in range(1, side - 1):
		for i in range(1, side - 1):
			var c := j * side + i
			_heights[c] = raw[c] * 0.4 + (raw[c - 1] + raw[c + 1] + raw[c - side] + raw[c + side]) * 0.15 + _detail(i - half, j - half)
	_pour_sand()

## Насыпать песок на готовый рельеф: на твёрдой земле его нет, дальше он набирает глубину по SAND_RISE.
func _pour_sand() -> void:
	var side := half * 2 + 1
	var pile := _piles()
	# Два прохода туда и обратно: толщина не больше, чем у соседа плюс подъём на шаг.
	var slant := SAND_RISE * sqrt(2.0)
	for j in range(1, side - 1):
		for i in range(1, side - 1):
			var c := j * side + i
			if pile[c] > 0.0:
				pile[c] = minf(pile[c], minf(minf(pile[c - 1], pile[c - side]) + SAND_RISE, minf(pile[c - side - 1], pile[c - side + 1]) + slant))
	for j in range(side - 2, 0, -1):
		for i in range(side - 2, 0, -1):
			var c := j * side + i
			if pile[c] > 0.0:
				pile[c] = minf(pile[c], minf(minf(pile[c + 1], pile[c + side]) + SAND_RISE, minf(pile[c + side + 1], pile[c + side - 1]) + slant))
	# Сглаживание скругляет подошву и верх откоса, на твёрдую землю песок не заходит.
	_sand = pile.duplicate()
	for j in range(1, side - 1):
		for i in range(1, side - 1):
			var c := j * side + i
			if pile[c] > 0.0:
				_sand[c] = pile[c] * 0.4 + (pile[c - 1] + pile[c + 1] + pile[c - side] + pile[c + side]) * 0.15
	for c in side * side:
		_heights[c] += _sand[c]

## Полная толщина песка по клеткам, м.
func _piles() -> PackedFloat32Array:
	var side := half * 2 + 1
	var list := PackedFloat32Array()
	list.resize(side * side)
	for i in side * side:
		@warning_ignore("integer_division")
		list[i] = surface_at(to_global(Vector3(i % side - half, 0, i / side - half))).pile()
	return list

func _make_terrain() -> void:
	var side := half * 2 + 1
	var material: Material
	if Engine.is_editor_hint() or DisplayServer.get_name() == "headless":
		var plain := Look.flat(Color.WHITE)
		plain.vertex_color_use_as_albedo = true
		plain.vertex_color_is_srgb = true
		material = plain
	else:
		furrows = Furrows.new(side)
		material = furrows.ground
	# Меш нарезан на куски: то, что за спиной, не рисуется.
	for z in range(0, side - 1, CHUNK):
		for x in range(0, side - 1, CHUNK):
			_make_chunk(x, z, mini(CHUNK, side - 1 - x), mini(CHUNK, side - 1 - z), material)
	if furrows:
		furrows.setup(_heights, _lands())
		add_child(furrows)

	var map := HeightMapShape3D.new()
	map.map_width = side
	map.map_depth = side
	map.map_data = _heights
	var shape := CollisionShape3D.new()
	shape.shape = map
	var body := StaticBody3D.new()
	body.add_to_group(SOIL)
	body.add_child(shape)
	add_child(body)

func _make_chunk(from_x: int, from_z: int, width: int, depth: int, material: Material) -> void:
	var side := half * 2 + 1
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var total := (width + 1) * (depth + 1)
	points.resize(total)
	normals.resize(total)
	colors.resize(total)
	indices.resize(width * depth * 6)
	var at := 0
	for j in range(from_z, from_z + depth + 1):
		for i in range(from_x, from_x + width + 1):
			var x := i - half
			var z := j - half
			points[at] = Vector3(x, _heights[j * side + i], z)
			var dx := _heights[j * side + mini(i + 1, side - 1)] - _heights[j * side + maxi(i - 1, 0)]
			var dz := _heights[mini(j + 1, side - 1) * side + i] - _heights[maxi(j - 1, 0) * side + i]
			var normal := Vector3(-dx, 2.0, -dz).normalized()
			normals[at] = normal
			colors[at] = _color(Vector3(x, 0, z), normal)
			at += 1
	if furrows:
		furrows.paint(Vector2i(from_x, from_z), width + 1, depth + 1, colors)
	var row := width + 1
	at = 0
	for j in depth:
		for i in width:
			var a := j * row + i
			indices[at] = a
			indices[at + 1] = a + 1
			indices[at + 2] = a + row
			indices[at + 3] = a + 1
			indices[at + 4] = a + row + 1
			indices[at + 5] = a + row
			at += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var view := MeshInstance3D.new()
	view.mesh = mesh
	add_child(view)

## Что за земля в клетке, по три байта: место в LAND (0..255), цвет из LAND (255) или свой (0), кочки.
func _lands() -> PackedByteArray:
	var side := half * 2 + 1
	var list := PackedByteArray()
	list.resize(side * side * 3)
	for i in side * side:
		@warning_ignore("integer_division")
		_put_land(list, i, surface_at(to_global(Vector3(i % side - half, -100, i / side - half))))
	return list

func _put_land(list: PackedByteArray, cell: int, surface: SurfaceData) -> void:
	var place := LAND.find(surface)
	list[cell * 3] = maxi(place, 0) * 85
	list[cell * 3 + 1] = 255 if place >= 0 else 0

## Свой цвет клетки. У земли из LAND шейдер подмешивает к нему пятна и переходы, здесь она ровная.
func _color(point: Vector3, _normal: Vector3) -> Color:
	for zone in _zones:
		if zone.contains(to_global(point)):
			return _tint(zone.surface)
	return _tint(PACKED)

func _tint(surface: SurfaceData) -> Color:
	return Color(surface.tint, 0.0 if surface.wet else (HARD if surface == PACKED else 1.0))
