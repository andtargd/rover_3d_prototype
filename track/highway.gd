@tool
class_name Highway
extends Node3D
## Разрушенный хайвей: прямое полотно на опорах с провалами. Начало узла - начало полотна на его высоте, дальше вдоль -Z.
## У каждого провала края вздыблены одинаково, поэтому прыгать можно в обе стороны. Кто не разогнался, падает на землю под полотном.

@export var length := 400.0
@export var width := 10.0
## Провалы: x - середина, м от начала; y - ширина, м.
@export var gaps := PackedVector2Array()

const SLAB := 0.6            # м, толщина полотна
const KICK := [3.0, 6.0, 9.0, 10.0] # градусы: полотно поднимается к провалу ступенями, чтобы днище не билось
const KICK_STEP := 3.5       # м на каждую ступень
const PILLAR_STEP := 18.0
const PILLAR_REACH := 6.0    # м: ближе к чужой дороге опору не ставят
const PLATE := 12.0          # м, длина плиты: по стыкам видно скорость
const ASPHALT := Color("565049")
const CONCRETE := Color("8d8375")
const RUST := Color("6b3a22")

static func kick_length() -> float:
	return KICK.size() * KICK_STEP

## Высота края над полотном.
static func lip() -> float:
	return KICK.reduce(func(sum, angle): return sum + sin(deg_to_rad(angle)) * KICK_STEP, 0.0)

## С какой скорости (м/с) машина перелетает провал: края на одной высоте.
static func jump_speed(gap: float) -> float:
	return sqrt(gap * 9.8 / sin(2.0 * deg_to_rad(KICK[-1])))

## Точка полотна в метрах от начала; вблизи провалов оно выше.
func point(along: float) -> Vector3:
	return global_position - global_basis.z * along

func end() -> Vector3:
	return point(length)

func build(track: RouteMap) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 4
	var from := 0.0
	for i in gaps.size() + 1:
		var to := gaps[i].x - gaps[i].y / 2.0 if i < gaps.size() else length
		var flat_from := from
		var flat_to := to
		if i > 0:
			flat_from = _kick(from, 1.0, random)
		if i < gaps.size():
			flat_to = _kick(to, -1.0, random)
		_deck(flat_from, flat_to, random)
		if i < gaps.size():
			from = gaps[i].x + gaps[i].y / 2.0
	_pillars(track)

## Вздыбленный край: from - кромка провала, way - в какую сторону от неё полотно. Возвращает, где начинается ровное.
func _kick(from: float, way: float, random: RandomNumberGenerator) -> float:
	var height := lip()
	var at := from
	for i in range(KICK.size() - 1, -1, -1):
		var angle := deg_to_rad(KICK[i])
		var next := at + way * cos(angle) * KICK_STEP
		var low := height - sin(angle) * KICK_STEP
		var a := Vector3(0, height, -at)
		var b := Vector3(0, low, -next)
		var piece := Node3D.new()
		add_child(piece)
		piece.transform = Transform3D(Basis.looking_at(b - a, Vector3.UP), (a + b) / 2.0)
		var body := StaticBody3D.new()
		piece.add_child(body)
		var size := Vector3(width, SLAB, KICK_STEP + 0.02)
		Look.collider(body, size, Vector3.DOWN * SLAB / 2.0)
		Look.box(body, size, Vector3.DOWN * SLAB / 2.0, ASPHALT.lightened(0.05 * i))
		if i == KICK.size() - 1: # кромка: полоса видна издалека, из бетона торчит арматура
			Look.box(body, Vector3(width, 0.03, 0.5), Vector3(0, 0.01, KICK_STEP / 2.0 - 0.3), Color("e0a030"))
			for bar in 9:
				var x := -width / 2.0 + 0.5 + bar * (width - 1.0) / 8.0
				Look.box(body, Vector3(0.06, 0.06, random.randf_range(0.5, 1.6)), Vector3(x, -0.35, KICK_STEP / 2.0 + 0.3), RUST).rotation.x = random.randf_range(0.1, 0.6)
		height = low
		at = next
	return at

func _deck(from: float, to: float, random: RandomNumberGenerator) -> void:
	var body := StaticBody3D.new()
	add_child(body)
	var long := to - from
	Look.collider(body, Vector3(width, SLAB, long), Vector3(0, -SLAB / 2.0, -(from + to) / 2.0))
	var plates := maxi(int(long / PLATE), 1)
	var step := long / plates
	for i in plates:
		var z := -(from + step * (i + 0.5))
		Look.box(body, Vector3(width, SLAB, step - 0.12), Vector3(0, -SLAB / 2.0, z), ASPHALT.darkened(random.randf_range(0.0, 0.12)))
		Look.box(body, Vector3(0.22, 0.02, step * 0.45), Vector3(0, 0.01, z), Color("d8c9a8"))
		for side: float in [-1.0, 1.0]:
			if random.randf() < 0.65: # местами отбойник обвалился
				var rail := Vector3(0.25, 0.55, step - 0.4)
				var at := Vector3(side * (width / 2.0 - 0.15), 0.25, z)
				Look.box(body, rail, at, CONCRETE.darkened(random.randf_range(0.0, 0.2)))
				Look.collider(body, rail, at)

func _pillars(track: RouteMap) -> void:
	var at := PILLAR_STEP / 2.0
	while at < length:
		var near := func(gap): return absf(at - gap.x) < gap.y / 2.0 + 1.0
		var top := point(at)
		var side := global_basis.x
		if not Array(gaps).any(near) and not track.crossed(self, top, PILLAR_REACH):
			for way: float in [-1.0, 1.0]:
				var foot := top + side * way * (width / 2.0 - 0.7)
				var tall := top.y - track.ground(foot.x, foot.z)
				if tall > 1.5: # у насыпи опоры не нужны
					var body := StaticBody3D.new()
					add_child(body)
					body.global_position = foot
					var size := Vector3(0.9, tall + 1.0, 1.1)
					var down := Vector3.DOWN * (tall + 1.0 + SLAB) / 2.0
					Look.box(body, size, down, CONCRETE)
					Look.collider(body, size, down)
			if top.y - track.ground(top.x, top.z) > 3.0:
				Look.box(self, Vector3(width - 0.4, 0.5, 1.3), to_local(top) + Vector3.DOWN * (SLAB + 0.25), CONCRETE.darkened(0.1))
		at += PILLAR_STEP
