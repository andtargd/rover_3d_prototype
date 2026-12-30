class_name RoadNet
extends RefCounted
## Сеть дорог карты: какой машине какая дорога по силам и за сколько секунд она доедет из города в город.
## По ней ставят срок срочным заказам и проверяют карты. Скорости и проходимость сверены с автопилотом в tests/approaches.gd.

const JOIN := 9.0            # м: дороги ближе друг к другу соединены
const FLOOR := 2.5           # м: мост и дорога под ним - нет
const CRUISE := 14.5         # м/с: быстрее автопилот по извилистой дороге не едет
const RUNWAY := 40.0         # м: какую скорость машина набирает на такой длине, с такой в среднем и едет (замеры с 4 ящиками и полным кузовом)
const COURIERS: Array[BuildData] = [ # по самой быстрой из них ставится срок
	preload("res://data/builds/muscle.tres"), preload("res://data/builds/jeep.tres"), preload("res://data/builds/buggy.tres"),
]
const LOW := 0.3             # м просвета: с меньшим машина бьётся носом о подножие осыпи

var nodes := PackedVector3Array()
var edges: Array = []        # [откуда, куда, длина, вид, предел, имя дороги]
var towns: Array[Settlement] = []
var _town_nodes: Array[int] = []
var _near: Array = []        # по узлам: номера рёбер
var _couriers: Array = []    # Skill для COURIERS
var _cache := {}
var _paths := {}             # тот же ключ -> по городам: номера рёбер самого быстрого пути

## Что умеет сборка с грузом.
class Skill:
	var boxes := 0           # с каким грузом посчитано
	var width := 0.0
	var speed := 0.0
	var shallow := 0.0       # скорость на вязких дорогах; 0 - завязнет
	var deep := 0.0
	var swamp := 0.0
	var heavy := false
	var mass := 0.0          # кг с грузом: мосты держат не всякую
	var scree := false       # заезжает на осыпь
	var dunes := false       # переваливает барханы
	var jump := 0.0          # какую скорость наберёт перед провалом

	func _init(build: BuildData, boxes: int) -> void:
		self.boxes = boxes
		var plan := Blueprint.new(build)
		var master := Master.new(plan, boxes)
		width = plan.width
		mass = master.mass
		heavy = master.mass > 1300.0
		speed = snappedf(minf(_reach(master, Master.PACKED, 0.0, 0.0, RUNWAY) * 0.98, CRUISE), 0.1)
		shallow = _through(master, Master.SHALLOW)
		deep = _through(master, Master.DEEP)
		swamp = _through(master, Master.SWAMP)
		jump = _reach(master, Master.PACKED, 0.0, 0.0, 140.0)
		scree = plan.clearance() >= LOW and _reach(master, preload("res://data/surfaces/scree.tres"), deg_to_rad(33.0), minf(speed, 11.0), 31.0) > 0.0
		dunes = deep > 0.0 and _reach(master, Master.DEEP, deg_to_rad(17.0), deep * 0.6, 30.0) > 0.0

	## Средняя скорость на ровной вязкой дороге, если въехать с места.
	func _through(master: Master, ground: SurfaceData) -> float:
		return minf(snappedf(_reach(master, ground, 0.0, 0.0, 60.0) * 0.8, 0.5), CRUISE)

	## Скорость в конце участка; 0 - остановилась.
	func _reach(master: Master, ground: SurfaceData, slope: float, from: float, way: float) -> float:
		var now := maxf(from, 0.3)
		var at := 0.0
		var time := 0.0
		while at < way and time < 60.0:
			var gain := master.pull(now, slope, ground)
			now += gain * 0.1
			if now <= 0.2:
				return 0.0
			if absf(gain) < 0.01: # дальше скорость не изменится
				return now
			at += now * 0.1
			time += 0.1
		return now if at >= way else 0.0

	## Машина, которой открыты все дороги: быстрее никто не доедет.
	static func ideal() -> Skill:
		var skill := Skill.new(preload("res://data/builds/tuktuk.tres"), 0)
		skill.speed = CRUISE
		skill.mass = 0.0
		skill.shallow = CRUISE
		skill.deep = CRUISE
		skill.swamp = CRUISE
		skill.heavy = true
		skill.scree = true
		skill.dunes = true
		skill.jump = 40.0
		return skill

	func key() -> String:
		return " ".join([width <= 1.7, width <= 2.1, speed, shallow, deep, swamp, heavy, scree, dunes, jump > 20.6, roundi(mass)])

func _init(track: Track) -> void:
	towns = track.settlements()
	var lines: Array = []    # [точки, дорога или мост]
	for road: Road in track.find_children("*", "Road"):
		if not road.wild:
			lines.append([road.points(), road])
	for bridge: Bridge in track.find_children("*", "Bridge"):
		var reach := bridge.global_basis.z * bridge.length / 2.0
		lines.append([PackedVector3Array([bridge.global_position - reach, bridge.global_position + reach]), bridge])
	var hard := track.find_children("*", "Ridge")
	var hordes := track.find_children("*", "ZombieGroup").filter(func(group): return group.count >= 8)
	# Узлы - концы дорог и места, где к дороге подходит конец другой.
	var cuts: Array = []
	for line in lines:
		cuts.append([0, line[0].size() - 1])
	for i in lines.size():
		for tip: Vector3 in [lines[i][0][0], lines[i][0][-1]]:
			for j in lines.size():
				if i == j:
					continue
				var best := -1
				var gap := JOIN
				for k in lines[j][0].size():
					var point: Vector3 = lines[j][0][k]
					var far := Vector2(point.x - tip.x, point.z - tip.z).length()
					if far < gap and absf(point.y - tip.y) < FLOOR:
						best = k
						gap = far
				if best >= 0 and best not in cuts[j]:
					cuts[j].append(best)
	for i in lines.size():
		var points: PackedVector3Array = lines[i][0]
		cuts[i].sort()
		for c in cuts[i].size() - 1:
			_add_edge(points.slice(cuts[i][c], cuts[i][c + 1] + 1), lines[i][1], hard, hordes)
	for highway: Highway in track.find_children("*", "Highway"):
		var worst := 0.0
		for gap in highway.gaps:
			worst = maxf(worst, gap.y)
		_link(highway.point(0), highway.end(), highway.length, "jump", Highway.jump_speed(worst), "Highway")
	for town in towns:
		_town_nodes.append(_node(town.global_position))

func _add_edge(points: PackedVector3Array, line: Node3D, hard: Array, hordes: Array) -> void:
	if points.size() < 2:
		return
	var length := 0.0
	var kind := "road"
	var limit := 0.0
	for i in points.size() - 1:
		length += points[i].distance_to(points[i + 1])
	var road := line as Road
	if line is Bridge:
		kind = "bridge"
		limit = line.limit
	else:
		var face := 0.0
		for i in points.size() - 1:
			var way := points[i + 1] - points[i]
			face = maxf(face, absf(way.y) / maxf(Vector2(way.x, way.z).length(), 0.1))
		var ground := road.surface.key()
		kind = {"shallow_sand": "shallow", "deep_sand": "dunes" if face > tan(deg_to_rad(14.0)) else "deep", "swamp": "swamp", "salt": "salt", "scree": "scree"}.get(ground, "bumps" if road.bumps > 0.3 else "road")
		for ridge: Ridge in hard:
			for point in points:
				if Vector2(point.x - ridge.global_position.x, point.z - ridge.global_position.z).length() < 3.0:
					limit = ridge.gap
		for horde in hordes:
			for point in points:
				if Vector2(point.x - horde.global_position.x, point.z - horde.global_position.z).length() < horde.radius + 4.0:
					kind = "zombies"
	_link(points[0], points[-1], length, kind, limit, String(road.name) if road else "")

func _link(a: Vector3, b: Vector3, length: float, kind: String, limit: float, title := "") -> void:
	var from := _node(a)
	var to := _node(b)
	for end in [from, to]:
		_near[end].append(edges.size())
	edges.append([from, to, length, kind, limit, title])

func _node(at: Vector3) -> int:
	for i in nodes.size():
		if Vector2(nodes[i].x - at.x, nodes[i].z - at.z).length() < JOIN and absf(nodes[i].y - at.y) < FLOOR:
			return i
	nodes.append(at)
	_near.append([])
	return nodes.size() - 1

## Секунд на ребро; INF - этой машине не проехать.
func cost(edge: Array, skill: Skill) -> float:
	var length: float = edge[2]
	if edge[3] not in ["jump", "bridge"] and edge[4] > 0.0 and skill.width > edge[4]:
		return INF
	match edge[3]:
		"bridge": return length / skill.speed if edge[4] <= 0.0 or skill.mass <= edge[4] + Bridge.SPARE else INF
		"jump": return length / 16.0 if skill.jump > edge[4] * 1.01 else INF
		"shallow": return length / skill.shallow if skill.shallow > 0.5 else INF
		"deep": return length / skill.deep if skill.deep > 0.5 else INF
		"swamp": return length / skill.swamp if skill.swamp > 0.5 else INF
		"dunes": return length / minf(skill.deep, 9.0) if skill.dunes else INF
		"scree": return length / minf(skill.speed, 9.0) if skill.scree else INF
		"salt": return length / minf(skill.speed, 11.0)
		"bumps": return length / (skill.speed * 0.8)
		"zombies": return length / skill.speed + (4.0 if skill.heavy else 14.0) # лёгкая машина вязнет в толпе
	return length / skill.speed

## Секунды от города до каждого города.
func times(from: int, skill: Skill) -> Array:
	var key := "%d %s" % [from, skill.key()]
	if _cache.has(key):
		return _cache[key]
	var best := []
	best.resize(nodes.size())
	best.fill(INF)
	best[_town_nodes[from]] = 0.0
	var back := {}           # узел -> ребро, по которому в него приехали
	var open := {_town_nodes[from]: true}
	while not open.is_empty():
		var here := -1
		for node: int in open:
			if here < 0 or best[node] < best[here]:
				here = node
		open.erase(here)
		for index: int in _near[here]:
			var edge: Array = edges[index]
			var price := cost(edge, skill)
			var to: int = edge[1] if edge[0] == here else edge[0]
			if best[here] + price < best[to]:
				best[to] = best[here] + price
				back[to] = index
				open[to] = true
	_cache[key] = _town_nodes.map(func(node): return best[node])
	_paths[key] = _town_nodes.map(func(node):
		var way: Array[int] = []
		var at: int = node
		while back.has(at) and at != _town_nodes[from]:
			var edge: Array = edges[back[at]]
			way.append(back[at])
			at = edge[1] if edge[0] == at else edge[0]
		way.reverse()
		return way)
	return _cache[key]

## За сколько секунд между городами доедет самая быстрая из машин-курьеров с тремя ящиками.
func par(from: Settlement, to: Settlement) -> float:
	if _couriers.is_empty():
		_couriers = COURIERS.map(func(build): return Skill.new(build, 3))
	return _couriers.map(func(skill): return times(towns.find(from), skill)[towns.find(to)]).min()

## Рёбра самого быстрого пути.
func path(from: int, to: int, skill: Skill) -> Array:
	times(from, skill)
	return _paths["%d %s" % [from, skill.key()]][to]

## Проходит ли путь через город.
func passes(way: Array, town: int) -> bool:
	return way.any(func(index): return edges[index][0] == _town_nodes[town] or edges[index][1] == _town_nodes[town])

## Имена дорог пути без повторов.
func names(way: Array) -> Array:
	var list := []
	for index in way:
		if edges[index][5] and edges[index][5] not in list:
			list.append(edges[index][5])
	return list
