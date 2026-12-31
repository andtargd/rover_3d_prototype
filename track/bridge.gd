@tool
class_name Bridge
extends StaticBody3D
## Мост из ржавых листов без перил. Концы опускаются на рельеф, длина - вдоль Z узла.
## У слабого моста есть предел: почти под пределом он скрипит, сверх предела проседает и рушится. Чинит main.gd через repair().

@export var length := 16.0
@export var width := 3.2
## Опоры посередине; под мостом с проездом они не нужны.
@export var pillars := true
## Сколько держит, кг: машина с навеской и ящиками. 0 - любую.
@export var limit := 0.0

enum State {WHOLE, SAGGING, FALLEN}

const THICKNESS := 0.35
const SECTION := 3.0         # м настила в одном обломке
const CREAK := 0.9           # с такой доли предела скрипит
const CREAK_EVERY := 1.1     # с
const SPARE := 1.0           # кг, чтобы машина ровно на пределе проходила
const HOLD := 1.5            # с от перегрузки до обрушения
const SAG := 0.5             # м, на столько прогнётся середина
const FALL := 9.8            # м/с²
const RED := Color("b3261e")
const WHITE := Color("efe6d6")

var state := State.WHOLE
var _sections: Array[Node3D] = []
var _whole: CollisionShape3D
var _halves: Array[CollisionShape3D] = [] # прогнутый настил: две половины, сломанные посередине
var _aside: Array[Node3D] = []            # таблички у въездов
var _dust: CPUParticles3D
var _time := 0.0             # с, сколько проседает или падает
var _hush := 0.0             # с до следующего скрипа
var _track: Track

func _ready() -> void:
	_whole = _slab(length)
	for side in [-1.0, 1.0]:
		var half := _slab(length / 2.0)
		half.disabled = true
		_halves.append(half)
	var count := maxi(roundi(length / SECTION), 2)
	var planks := int(length / 1.0)
	for i in count:
		var section := Node3D.new()
		section.position.z = _rest(i, count)
		add_child(section)
		_sections.append(section)
		for side in [-1, 1]:
			Look.box(section, Vector3(0.18, 0.3, length / count), Vector3(side * width / 2.0 * 0.8, -THICKNESS - 0.15, 0), Color("3b2a22"))
	for i in planks:
		var z := -length / 2.0 + (i + 0.5) * length / planks
		var section := _sections[clampi(int((z + length / 2.0) / length * count), 0, count - 1)]
		Look.box(section, Vector3(width, THICKNESS, length / planks - 0.05), Vector3(0, -THICKNESS / 2.0, z - section.position.z),
			Color("7a4326").darkened(0.12 * (i % 3)))
	if pillars:
		for side in [-1, 1]:
			Look.box(self, Vector3(0.2, 6.0, 0.2), Vector3(side * width / 2.0 * 0.8, -3.2, 0), Color("3b2a22"))
	if limit > 0.0:
		for i in 2:
			_aside.append(_make_sign())
		if DisplayServer.get_name() != "headless":
			_dust = Dust.crumbs(Vector2(width, length))
			_dust.position.y = -THICKNESS - 0.3
			add_child(_dust)
	set_physics_process(false)

func fit(track: Track) -> void:
	_track = track
	var ahead := -global_basis.z * length / 2.0
	var a := global_position + ahead
	var b := global_position - ahead
	a.y = track.ground(a.x, a.z) + 0.04
	b.y = track.ground(b.x, b.z) + 0.04
	look_at_from_position((a + b) / 2.0, a)
	for i in _aside.size():
		# Справа от въезжающего, перед настилом, лицом к нему.
		var side: float = [-1.0, 1.0][i]
		var at := global_position + global_basis.z * side * (length / 2.0 + 2.5) + global_basis.x * side * (width / 2.0 + 1.3)
		at.y = track.ground(at.x, at.z)
		var out := global_basis.z * side
		_aside[i].global_transform = Transform3D(Basis(Vector3.UP, atan2(out.x, out.z)), at)

## Въезды: точки на концах настила.
func ends() -> Array[Vector3]:
	return [global_position - global_basis.z * length / 2.0, global_position + global_basis.z * length / 2.0]

## Выдержит ли машину такой массы, кг.
func holds(mass: float) -> bool:
	return limit <= 0.0 or mass <= limit + SPARE

## «2,0 т». Массу машины округляют вверх, чтобы у перегруженной не вышла та же цифра, что у предела.
static func tons(mass: float, up := false) -> String:
	return ("%.1f т" % (ceilf(mass / 100.0 - 0.001) / 10.0 if up else mass / 1000.0)).replace(".", ",")

## На настиле стоит колесо машины такой массы. Машина зовёт это каждый шаг физики.
func carry(mass: float) -> void:
	if limit <= 0.0 or state == State.FALLEN:
		return
	if state == State.WHOLE and not holds(mass):
		state = State.SAGGING
		_time = 0.0
		_whole.disabled = true
		for half in _halves:
			half.disabled = false
		_bend(0.0)
		set_physics_process(true)
	if mass < limit * CREAK:
		return
	_hush -= get_physics_process_delta_time()
	if _hush <= 0.0:
		_hush = CREAK_EVERY * (0.45 if state == State.SAGGING else 1.0)
		Sound.at("crash/bridge_creak", self, 3.0 if state == State.SAGGING else 0.0)
		if _dust:
			_dust.restart()

func repair() -> void:
	state = State.WHOLE
	_whole.disabled = false
	for half in _halves:
		half.disabled = true
	for i in _sections.size():
		_sections[i].transform = Transform3D(Basis.IDENTITY, Vector3(0, 0, _rest(i, _sections.size())))
	set_physics_process(false)

func _physics_process(delta: float) -> void:
	_time += delta
	if state == State.SAGGING:
		_bend(SAG * pow(minf(_time / HOLD, 1.0), 2.0))
		if _time >= HOLD:
			_collapse()
	elif _drop():
		set_physics_process(false)

func _collapse() -> void:
	state = State.FALLEN
	_time = 0.0
	for half in _halves:
		half.disabled = true
	Sound.at("crash/bridge_fall", self, 4.0)
	if _dust:
		_dust.restart()

## Опустить середину на drop метров: концы на месте, настил ломается пополам.
func _bend(drop: float) -> void:
	var tilt := atan2(drop, length / 2.0)
	for i in 2:
		var side: float = [-1.0, 1.0][i]
		var turn := Basis(Vector3.RIGHT, -side * tilt)
		_halves[i].transform = Transform3D(turn, Vector3(0, -drop / 2.0, side * length / 4.0) + turn * Vector3(0, -THICKNESS / 2.0, 0))
	for i in _sections.size():
		var z := _rest(i, _sections.size())
		_sections[i].transform = Transform3D(Basis(Vector3.RIGHT, -signf(z) * tilt), Vector3(0, -drop * (1.0 - absf(z) / (length / 2.0)), z))

## Обломки летят вниз и ложатся на землю. Проезду они не мешают: только вид. true - все легли.
func _drop() -> bool:
	var down := 0
	for i in _sections.size():
		var z := _rest(i, _sections.size())
		var from := to_global(Vector3(0, -SAG * (1.0 - absf(z) / (length / 2.0)), z))
		var ground := _track.ground(from.x, from.z) + THICKNESS * 0.6 if _track else from.y - 5.0
		var fallen := FALL * _time * _time / 2.0
		var share := clampf(fallen / maxf(from.y - ground, 0.01), 0.0, 1.0)
		# Каждый лёг по-своему, но круто не торчит ни один: по обломкам ездят.
		var tilt := Vector3(sin(i * 2.7) * 0.13, sin(i * 4.1) * 0.35, cos(i * 3.3) * 0.12) * share
		_sections[i].global_transform = Transform3D(global_basis * Basis.from_euler(tilt), Vector3(from.x, lerpf(from.y, minf(from.y, ground), share), from.z))
		down += int(share >= 1.0)
	return down == _sections.size()

func _rest(i: int, count: int) -> float:
	return -length / 2.0 + (i + 0.5) * length / count

func _slab(long: float) -> CollisionShape3D:
	Look.collider(self, Vector3(width, THICKNESS, long), Vector3.DOWN * THICKNESS / 2.0)
	return get_child(-1)

## Круглый знак с пределом на столбе.
func _make_sign() -> Node3D:
	var post := Node3D.new()
	post.top_level = true
	add_child(post)
	Look.box(post, Vector3(0.12, 3.0, 0.12), Vector3(0, 1.2, 0), Color("4a3326"))
	var body := StaticBody3D.new() # твёрдая, как указатели; отдельно от моста, чтобы не падала вместе с ним
	post.add_child(body)
	Look.collider(body, Vector3(0.12, 3.0, 0.12), Vector3(0, 1.2, 0))
	Look.collider(body, Vector3(1.3, 1.3, 0.12), Vector3(0, 2.6, 0.1))
	for ring: Array in [[0.8, 0.08, RED], [0.64, 0.12, WHITE]]:
		var disc := CylinderMesh.new()
		disc.top_radius = ring[0]
		disc.bottom_radius = ring[0]
		disc.height = ring[1]
		disc.radial_segments = 28
		disc.rings = 0
		disc.material = Look.flat(ring[2])
		var plate := MeshInstance3D.new()
		plate.mesh = disc
		plate.position = Vector3(0, 2.6, 0.1)
		plate.rotation.x = PI / 2.0
		post.add_child(plate)
	var label := Label3D.new()
	label.text = tons(limit)
	label.position = Vector3(0, 2.6, 0.18)
	label.font_size = 64
	label.outline_size = 0
	label.pixel_size = 0.0078
	label.modulate = Color("1c1410")
	post.add_child(label)
	return post
