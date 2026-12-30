@tool
class_name RouteMap
extends Track
## Карта с дорогами. Дороги (Road) лепят рельеф под собой, вдоль твёрдых - обочина, дальше дюны глубокого песка.

const DEEP_SAND := preload("res://data/surfaces/deep_sand.tres")
const ROADSIDE_WIDTH := 4.0  # м от края твёрдой дороги: здесь медленно, но никто не вязнет
const DUNES := 2.2           # размах дюн, м
const ROAD_NOISE := 0.35     # плавная волна на дороге, м
const BUMP_FREQUENCY := 0.32
const SWAMP_RANK := 1.16     # болото считается чуть дальше края любой дороги, поэтому её полотно и обочина ложатся поверх
const SWAMP_SHARE := 0.05    # и высоту дороги рядом почти не меняет

# Наследники меняют это в _init().
var map_half := 105
## Холмы: центр x, z, радиус вершины, радиус подошвы, высота.
var hills := [[52.0, -48.0, 16.0, 34.0, 9.0]]
var scatter_rocks := 75
var scatter_debris := 26
var scatter_view := 0.0      # м, дальше россыпь не рисуется; 0 - видна всегда

var _bump_noise := FastNoiseLite.new()
var _hills := PackedFloat32Array()   # высота холмов в клетке
var _mass := PackedFloat32Array()    # сумма весов дорог в клетке
var _level := PackedFloat32Array()   # взвешенная высота
var _cover := PackedFloat32Array()   # насколько клетка принадлежит дороге, 0..1
var _near := PackedFloat32Array()    # расстояние до ближайшей дороги в долях её полуширины
var _bumps := PackedFloat32Array()
var _surface := PackedByteArray()    # номер в _surfaces
var _surfaces: Array[SurfaceData] = [DEEP_SAND, ROADSIDE]
var _looks: Array[String] = ["deep_sand", "roadside"] # имена поверхностей для покраски

func _prepare() -> void:
	half = map_half
	_bump_noise.seed = 3
	_bump_noise.frequency = BUMP_FREQUENCY
	var total := (half * 2 + 1) * (half * 2 + 1)
	_mass = _filled(total, 0.0)
	_level = _filled(total, 0.0)
	_cover = _filled(total, 0.0)
	_near = _filled(total, 99.0)
	_bumps = _filled(total, 0.0)
	_surface.resize(total)
	_surface.fill(0)
	_hills = _filled(total, 0.0)
	for hill in hills:
		_raise_hill(hill)
	# Болото первым: дороги, которые к нему подходят, лежат на насыпи во всю ширину.
	var roads := find_children("*", "Road")
	for road in roads.filter(func(road): return road.surface.wet) + roads.filter(func(road): return not road.surface.wet):
		_lay_road(road)

func _filled(size: int, value: float) -> PackedFloat32Array:
	var list := PackedFloat32Array()
	list.resize(size)
	list.fill(value)
	return list

func _raise_hill(hill: Array) -> void:
	var reach := int(hill[3]) + 1
	for z in range(maxi(int(hill[1]) - reach, -half), mini(int(hill[1]) + reach, half) + 1):
		for x in range(maxi(int(hill[0]) - reach, -half), mini(int(hill[0]) + reach, half) + 1):
			_hills[_cell(x, z)] += hill[4] * smoothstep(hill[3], hill[2], Vector2(x - hill[0], z - hill[1]).length())

func _lay_road(road: Road) -> void:
	if not _surfaces.has(road.surface):
		_surfaces.append(road.surface)
		_looks.append(road.surface.key())
	var kind := _surfaces.find(road.surface)
	var wet := road.surface.wet
	var side := half * 2 + 1
	var radius := road.width / 2.0
	var reach := radius + road.shoulder
	var side_reach := 0.0 if road.surface.is_soft() else radius + ROADSIDE_WIDTH
	var search := maxf(reach, side_reach)
	var points := road.points()
	var distance := {} # клетка -> расстояние до оси
	var height := {}
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var from := Vector2(a.x, a.z)
		var way := Vector2(b.x - a.x, b.z - a.z)
		var length := way.length()
		if length < 0.01:
			continue
		var right := Vector2(-way.y, way.x) / length
		# Поперечный уклон плавно сходит на нет к концам дороги.
		var bank := tan(deg_to_rad(road.bank)) * minf(1.0, minf(i, points.size() - 2 - i) * Road.STEP / 10.0)
		var square := length * length
		for z in range(maxi(int(minf(a.z, b.z) - search), -half), mini(int(maxf(a.z, b.z) + search) + 1, half) + 1):
			for x in range(maxi(int(minf(a.x, b.x) - search), -half), mini(int(maxf(a.x, b.x) + search) + 1, half) + 1):
				var offset := Vector2(x, z) - from
				var t := clampf(offset.dot(way) / square, 0.0, 1.0)
				var gap := (offset - way * t).length()
				if gap >= search:
					continue
				var cell := (z + half) * side + x + half
				if gap < distance.get(cell, 1e9):
					distance[cell] = gap
					height[cell] = lerpf(a.y, b.y, t) + clampf(offset.dot(right), -radius, radius) * bank
	for cell in distance:
		var weight := smoothstep(reach, radius, distance[cell])
		var share := weight * weight * weight * (SWAMP_SHARE if wet else 1.0)
		_mass[cell] += share
		_level[cell] += share * height[cell]
		_cover[cell] = maxf(_cover[cell], weight)
		var relative: float = distance[cell] / radius
		var rank := SWAMP_RANK + (relative if relative > 1.0 else 0.0) if wet else relative
		if rank < _near[cell]:
			_near[cell] = rank
			_bumps[cell] = road.bumps * smoothstep(1.3, 0.9, relative)
			if relative <= 1.0:
				_surface[cell] = kind
		if _near[cell] > 1.0 and distance[cell] < side_reach:
			_surface[cell] = _surfaces.find(ROADSIDE)

func _cell(x: float, z: float) -> int:
	return clampi(roundi(z) + half, 0, half * 2) * (half * 2 + 1) + clampi(roundi(x) + half, 0, half * 2)

func surface_at(point: Vector3) -> SurfaceData:
	if point.y > ground(point.x, point.z) + 0.4:
		return PACKED # мост или обломок
	return _surfaces[_surface[_cell(point.x, point.z)]]

func _shape(x: float, z: float) -> float:
	var cell := _cell(x, z)
	var wave := _noise.get_noise_2d(x, z)
	var wild := _hills[cell] + wave * DUNES
	if _mass[cell] <= 0.0:
		return wild + _rim(x, z)
	var road := _level[cell] / _mass[cell] + wave * ROAD_NOISE
	return lerpf(wild, road, _cover[cell]) + _rim(x, z)

func _detail(x: int, z: int) -> float:
	var bump := _bumps[(z + half) * (half * 2 + 1) + x + half]
	return _bump_noise.get_noise_2d(x, z) * bump if bump > 0.0 else 0.0

func _color(point: Vector3, normal: Vector3) -> Color:
	var cell := _cell(point.x, point.z)
	var tone := _noise.get_noise_2d(point.x * 3.0, point.z * 3.0) + 0.5
	match _looks[_surface[cell]]:
		"salt":
			return Color(Color("d9d2c8").lerp(Color("bfb3a8"), tone), HARD)
		"scree":
			return Color(Color("7f7468").lerp(Color("978a7b"), clampf(tone + _bump_noise.get_noise_2d(point.x * 4.0, point.z * 4.0), 0.0, 1.0)), HARD)
		"packed":
			var road := Color("7d5b45").lerp(Color("8c6850"), tone)
			return Color(road.lerp(Color("5f4a40"), clampf(_bumps[cell] * 1.6, 0.0, 0.7)), HARD)
		"shallow_sand":
			# Светлее дюн, но не до белого, как соль; рябь мелкая, через метр.
			return Color("cdb07c").lerp(Color("d8bd8b"), tone).darkened(0.09 if int(point.z + point.x * 0.4) % 2 else 0.0)
		"swamp":
			# Нулевая прозрачность - знак шейдеру: мокро. Склон на краю карты сухой: вода на нём не стоит.
			var dry := smoothstep(0.97, 0.88, normal.y)
			return Color(Color("33352a").lerp(Color("4a4a35"), tone).lerp(Color("c27a45"), dry), dry)
		"roadside":
			return Color("b98a5c").lerp(Color("c89a6a"), tone).lerp(Color("8f5c3c"), smoothstep(0.95, 0.8, normal.y))
	var ripple := 0.1 if int(floorf((point.z + point.x * 0.4) / 2.0)) % 2 else 0.0
	if _near[cell] <= 1.0: # дорога по глубокому песку: рыжее дюн вокруг
		return Color("d79a55").lerp(Color("e2a964"), tone).darkened(ripple)
	return Color("c4925f").lerp(Color("d4a571"), tone).darkened(ripple).lerp(Color("8f5c3c"), smoothstep(0.95, 0.8, normal.y))

## Скалы и обломки вне дорог. Зерно постоянное: карта одинакова в каждом заезде.
func _decorate() -> void:
	for bridge in find_children("*", "Bridge"):
		bridge.fit(self)
	_grow_reeds()
	var random := RandomNumberGenerator.new()
	random.seed = 11
	var placed: Array[Vector3] = []
	var tries := 0
	var edge := half - 11.0
	while placed.size() < scatter_rocks + scatter_debris and tries < maxi(4000, (scatter_rocks + scatter_debris) * 10):
		tries += 1
		var at := Vector3(random.randf_range(-edge, edge), 0, random.randf_range(-edge, edge))
		var rock := placed.size() < scatter_rocks
		if not _is_free(at, 4.0 if rock else 3.0) or placed.any(func(p): return p.distance_to(at) < 6.0):
			continue
		placed.append(at)
		var node: Node3D
		if rock:
			node = Rock.new()
			node.size = Vector3(random.randf_range(1.5, 4.5), random.randf_range(1.0, 4.5), random.randf_range(1.5, 5.0))
			node.color = Color("8c5536").lerp(Color("6f4a3a"), random.randf())
		else:
			node = Debris.new()
			node.kind = random.randi() % Debris.Kind.size()
		node.position = Vector3(at.x, ground(at.x, at.z) - 0.1, at.z)
		node.rotation = Vector3(random.randf_range(-0.1, 0.1), random.randf_range(-PI, PI), random.randf_range(-0.1, 0.1))
		if _surfaces[_surface[_cell(at.x, at.z)]].wet: # в болоте растёт трава, а камень отброшен только здесь, чтобы остальные не сдвинулись
			node.free()
			continue
		add_child(node)
		if scatter_view > 0.0:
			for view in node.find_children("*", "MeshInstance3D", true, false):
				view.visibility_range_end = scatter_view

## Трава в болоте. На середине дороги её меньше: видно, где ехать.
func _grow_reeds() -> void:
	for kind in _surfaces.size():
		if not _surfaces[kind].wet:
			continue
		var side := half * 2 + 1
		var spots := PackedVector2Array()
		var cell := _surface.find(kind)
		while cell >= 0:
			@warning_ignore("integer_division")
			spots.append(Vector2(cell % side - half, cell / side - half))
			cell = _surface.find(kind, cell + 1)
		add_child(Reeds.new(self, spots, _ways(_surfaces[kind])))

## Точки дорог с этой поверхностью, кроме простых низин.
func _ways(surface: SurfaceData) -> PackedVector2Array:
	var list := PackedVector2Array()
	for road: Road in find_children("*", "Road"):
		if road.surface == surface and not road.wild:
			for point in road.points():
				list.append(Vector2(point.x, point.z))
	return list

## Проходит ли рядом с точкой дорога поперёк хайвея: опору там ставить нельзя. Дорога вдоль полотна не мешает.
func crossed(highway: Node3D, at: Vector3, reach: float) -> bool:
	for road: Road in find_children("*", "Road"):
		var points := road.points()
		for i in points.size() - 1:
			if Vector2(points[i].x - at.x, points[i].z - at.z).length() < reach + road.width / 2.0:
				var way := (points[i + 1] - points[i]).normalized()
				if absf(way.dot(highway.global_basis.z)) < 0.94:
					return true
	return false

func _is_free(at: Vector3, margin: float) -> bool:
	return is_clear(at, margin)

## Нет ли здесь и в margin метрах вокруг дороги.
func is_clear(at: Vector3, margin: float) -> bool:
	for angle in 8:
		var probe := at + Vector3(margin, 0, 0).rotated(Vector3.UP, angle * PI / 4.0)
		if _near[_cell(probe.x, probe.z)] <= 1.15:
			return false
	return _near[_cell(at.x, at.z)] > 1.15
