extends RigidBody3D
## Телега: одна ось, жёсткое дышло, шар у машины. Концепт: docs/tz_7_cart.md.
## Без class_name: новое имя класса не видно игре, пока редактор не пересмотрит проект. Загружать через load(), как grapple.gd.
## Нос смотрит в -Z, начало координат - середина оси на высоте ступиц.

signal fallen                # пролежала на боку или на крыше LYING_TIME

enum Kind { LIGHT, HEAVY }
enum State { PARKED, MOVING, TOWED } # стоит на опорах, встаёт на шар или на колёса, едет за машиной

## Центр масс - высота над землёй: от неё зависит, насколько телега валкая. load - высота груза над полом.
const KINDS := [
	{"title": "Лёгкая телега", "mass": 250.0, "center": 0.57, "load": 0.3},
	{"title": "Тяжёлая телега", "mass": 500.0, "center": 0.82, "load": 0.95},
]
const WHEEL := "res://data/wheels/car.tres" # легковые: глубокий песок и осыпь с телегой почти закрыты
const LONG := 2.2            # м, кузов
const WIDE := 1.5            # м: проходит в щели 1,7 м
const BAR := 1.3             # м, дышло
const BED := 0.57            # м от земли до пола
const TALL := 0.6            # м, кузов для столкновений
const RADIUS := 0.42         # м, колесо
const HITCH := Vector3(0, 0.5 - RADIUS, -LONG / 2.0 - BAR) # конец дышла; шар у машины на той же высоте
const TONGUE := 0.06         # на столько длины дышла груз сдвинут вперёд: иначе телега виляет
const SAG := 0.1             # м, просадка рессор под полным весом
const TRAVEL := 0.25
const SINK_ROOM := 0.37      # м, глубже в песок колесо не уйдёт
const ASSIST := 0.3          # помощь задним ходом, доля веса x длину кузова: с повёрнутым рулём телега всё равно складывается
const ASSIST_STRAIGHT := 0.8 # то же с отпущенным рулём: прямо назад едут все, даже автобус с лёгкой
const REACH := 2.5           # м от шара до дышла: ближе можно прицепить
const LIFT_NEAR := 3.0       # м от борта до упавшей телеги: ближе её можно поднять
const LIFT_HITCH := 5.0      # м от шара до оси: ближе поднятая телега сразу встаёт на сцепку
const STOP_SPEED := 5.0      # км/ч: машина стоит
const MOVE_TIME := 1.0       # с, столько дышло подтягивается к шару
const LIFT_TIME := 1.5       # с, столько держат T
const MAX_BEND := 0.95       # рад: круче к машине не прицепить, углы кузова упёрлись бы в корму
const LYING := 55.0          # градусы
const LYING_TIME := 1.0      # с на боку, потом сцепка отпускает
const GROUND := 1
const BOARD := Color("8a5f3a")
const IRON := Color("6b3a22")
const TARP := [Color("7d7558"), Color("5f5a4a")]
const ROPE := Color("cbb48a")
const CRATE := Color("a9743c")

var kind := Kind.LIGHT
var state := State.PARKED
var car: Vehicle             # за кем едет или к кому подтягивается
var held := false            # игрок держит T: выставляет main.gd (или тест)
var wheels: Array[Wheel] = []
var lifting := false         # поднимают упавшую, а не просто цепляют
var _bands: Array[MeshInstance3D] = [] # полоса цвета города поперёк груза
var _toppled := false        # уже прозвучало, что упала
var _track: Node
var _joint := RID()
var _lying := 0.0
var _progress := 0.0
var _from := Transform3D()
var _bend := 0.0             # под таким углом к машине телега встанет на шар
var _to_ball := false        # встанет на шар; иначе просто на колёса там же
var _in_place := Transform3D()
var _legs: Array[Vector3] = [Vector3(0, 0, HITCH.z + 0.35), Vector3(0, 0, LONG / 2.0 - 0.1)]
var _leg_views: Array[Node3D] = []

func setup(which: int, track: Node) -> void:
	kind = which as Kind
	_track = track
	var data: Dictionary = KINDS[kind]
	collision_layer = 8          # свой слой: флажки и крюк телегу не замечают
	collision_mask = GROUND | 2 | 4 | 8
	mass = data.mass
	can_sleep = false
	angular_damp = 0.3
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.3
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, data.center - RADIUS, HITCH.z * TONGUE)
	inertia = mass / 12.0 * Vector3(TALL * TALL + LONG * LONG, WIDE * WIDE + LONG * LONG, WIDE * WIDE + TALL * TALL)
	Look.collider(self, Vector3(WIDE, TALL, LONG), Vector3(0, BED - RADIUS + TALL / 2.0, 0))
	_make_wheels()
	_make_view(data.load)

func title() -> String:
	return KINDS[kind].title

## Полоса цвета города, куда её везти: как на ящиках. Без заказа полосы нет.
func mark(color: Color) -> void:
	for band in _bands:
		band.material_override = Look.flat(color)
		band.show()

## Конец дышла.
func tip() -> Vector3:
	return to_global(HITCH)

## Место, которое занимает телега от земли до верха бортов, в её координатах: им она сбивает зомби.
func hull() -> AABB:
	return AABB(Vector3(-WIDE / 2.0, -RADIUS, -LONG / 2.0), Vector3(WIDE, BED + TALL, LONG))

## Скорость точки телеги.
func speed_at(at: Vector3) -> Vector3:
	return linear_velocity + angular_velocity.cross(at - to_global(center_of_mass))

## Крен и наклон вместе, градусы.
func lean() -> float:
	return rad_to_deg(global_basis.y.angle_to(Vector3.UP))

## Угол между машиной и телегой, рад; плюс - корма телеги ушла вправо от машины.
func bend() -> float:
	return _flat(car.global_basis.z).signed_angle_to(_flat(global_basis.z), Vector3.UP) if car else 0.0

func is_lying() -> bool:
	return state == State.PARKED and lean() > LYING

## Лежит, или её как раз поднимают.
func is_down() -> bool:
	return lean() > LYING or state == State.MOVING and lifting

func can_hitch(to: Vehicle) -> bool:
	return state == State.PARKED and not is_lying() and _able(to) and tip().distance_to(to.ball()) < REACH

func can_lift(by: Vehicle) -> bool:
	if not is_lying() or not _able(by):
		return false
	var at := by.to_local(global_position)
	var hull := by.hull()
	return at.distance_to(at.clamp(hull.position, hull.end)) < LIFT_NEAR

func _able(to: Vehicle) -> bool:
	return to.cart == null and to.health > 0.0 and not to.is_lying() and not to.on_stands()

## Начать подтягивать дышло к шару. false - у машины нет места для телеги.
func hitch(to: Vehicle) -> bool:
	if not can_hitch(to):
		return false
	_aim(to)
	if not _is_free(_behind()):
		car = null
		return false
	_start(false)
	return true

## Поднять упавшую на колёса; рядом с шаром она сразу встаёт на сцепку. Идёт, пока held.
func lift(by: Vehicle) -> void:
	if not can_lift(by):
		return
	_aim(by)
	_to_ball = global_position.distance_to(by.ball()) < LIFT_HITCH and _is_free(_behind())
	_in_place = _upright()
	_start(true)

func unhitch() -> void:
	if state == State.TOWED:
		_cut()
		_park()

## Поставить отдельно от машины: at - точка на земле.
func place(at: Vector3, heading: Basis) -> void:
	_cut()
	_park()
	global_transform = _standing(at, heading)
	_calm()

## Машину переставили: телега встаёт за ней на ту же сцепку.
func follow(turn := 0.0) -> void:
	_cut()
	_bend = turn
	global_transform = _behind()
	_calm()
	_couple()

## Новой машине из гаража - та же телега. На шар её ставит fit, когда машина уже на месте.
func join(to: Vehicle) -> void:
	_cut()
	car = to
	car.cart = self

## Встать за машиной под углом turn, а если там стена - под другим. false - места нет ни под каким.
func fit(turn: float) -> bool:
	for way: float in [turn, 0.0, 0.4, -0.4, 0.8, -0.8]:
		_bend = way
		var spot := _behind()
		if _is_free(spot) and _on_soil(spot):
			follow(way)
			return true
	return false

## Убрать из мира, пока открыт гараж: на свалке она заслоняла бы машину и толкала её.
func set_aside(on: bool) -> void:
	visible = not on
	process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT

## Свободно ли место на земле: ни стен, ни другой телеги, ни машины ближе gap.
func has_room(at: Vector3, heading: Basis, by: Vehicle, gap: float) -> bool:
	var spot := _standing(at, heading)
	return _is_free(spot) and _on_soil(spot) and not _overlaps(spot, by, gap)

## Машина стоит на телеге или ближе gap к ней.
func blocks(by: Vehicle, gap := 0.05) -> bool:
	return _overlaps(global_transform, by, gap)

## Вид сверху: пятно телеги с дышлом и пятно машины.
func _overlaps(at: Transform3D, by: Vehicle, gap: float) -> bool:
	var hull := by.hull()
	var own := Rect2(-WIDE / 2.0, HITCH.z, WIDE, -HITCH.z + LONG / 2.0)
	var its := Rect2(hull.position.x, hull.position.z, hull.size.x, hull.size.z).grow(gap)
	return not Geometry2D.intersect_polygons(_outline(at, own), _outline(by.global_transform, its)).is_empty()

static func _outline(at: Transform3D, box: Rect2) -> PackedVector2Array:
	var list := PackedVector2Array()
	for corner: Vector2 in [box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]:
		var point := at * Vector3(corner.x, 0, corner.y)
		list.append(Vector2(point.x, point.z))
	return list

## Бросить на полпути: машина уехала, игрок отпустил T или нажал R.
func stop() -> void:
	if state == State.MOVING:
		_park()

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_track) or not _track.is_inside_tree():
		return
	if state == State.MOVING:
		_glide(delta)
		return
	var before := _lying
	if not _toppled and lean() > LYING:
		_toppled = true
		Sound.at("cart/fall", self, 0.0, _pitch())
	elif _toppled and lean() < LYING / 2.0:
		_toppled = false
	_lying = _lying + delta if lean() > LYING else 0.0
	if before <= LYING_TIME and _lying > LYING_TIME:
		unhitch()
		_lying = INF # сказано один раз, пока не встанет
		fallen.emit()
	var towed := state == State.TOWED
	if towed:
		_help_reverse()
	for wheel in wheels:
		wheel.simulate(self, _track, delta, 0.0, 0.0, not towed or car.handbrake, 0.0)
	if not towed:
		for leg in _legs:
			_prop(leg)

## Слабый момент держит телегу ровно, пока машина сдаёт назад. Машина получает такой же в ответ.
func _help_reverse() -> void:
	if car.linear_velocity.dot(-car.global_basis.z) > -0.2:
		return
	var most := mass * 9.8 * LONG * (ASSIST if car.steer_input != 0.0 else ASSIST_STRAIGHT)
	var spin := car.angular_velocity.y - angular_velocity.y
	var torque := Vector3.UP * clampf((-bend() * 4.0 + spin * 1.5) * most, -most, most)
	apply_torque(torque)
	car.apply_torque(-torque)

## Опора под дышлом или под кормой: одна ось сама не стоит.
func _prop(leg: Vector3) -> void:
	var from := to_global(leg)
	var down := -global_basis.y
	var hit := _ray(from, from + down * RADIUS)
	if hit.is_empty() or down.dot(hit.normal) > -0.2:
		return
	var sunk := (wheels[0].sunk + wheels[1].sunk) / 2.0
	var depth := RADIUS - from.distance_to(hit.position) - sunk
	if depth <= 0.0:
		return
	var arm: Vector3 = hit.position - global_position
	var velocity := linear_velocity + angular_velocity.cross(hit.position - to_global(center_of_mass))
	var weight := mass * 9.8
	var push := clampf(weight * depth / 0.05 - velocity.dot(hit.normal) * mass * 4.0, 0.0, weight * 2.0)
	var slide := velocity.slide(hit.normal)
	apply_force(hit.normal * push - (slide * mass * 8.0).limit_length(push * 0.6), arm)

# Сцепка

## Запомнить машину и угол, под которым телега к ней встанет: как можно ближе к тому, как она стоит сейчас.
func _aim(to: Vehicle) -> void:
	car = to
	var away := _flat(global_position - car.ball())
	_bend = clampf(_flat(car.global_basis.z).signed_angle_to(away, Vector3.UP), -MAX_BEND, MAX_BEND)

func _start(from_side: bool) -> void:
	lifting = from_side
	_to_ball = _to_ball or not from_side
	_from = global_transform
	_progress = 0.0
	state = State.MOVING
	freeze = true
	collision_layer = 0
	collision_mask = 0

## Телега плавно едет на своё место; шар может чуть качнуться, поэтому место считается заново.
func _glide(delta: float) -> void:
	if not is_instance_valid(car) or car.health <= 0.0 or car.speed_kmh() > STOP_SPEED or lifting and not held:
		stop()
		return
	_progress = minf(_progress + delta / (LIFT_TIME if lifting else MOVE_TIME), 1.0)
	var goal := _behind() if _to_ball else _in_place
	var share := smoothstep(0.0, 1.0, _progress)
	var at := _from.origin.lerp(goal.origin, share) + Vector3.UP * sin(share * PI) * (0.4 if lifting else 0.08)
	global_transform = Transform3D(Basis(_from.basis.get_rotation_quaternion().slerp(goal.basis.get_rotation_quaternion(), share)), at)
	if _progress < 1.0:
		return
	if _to_ball:
		_calm()
		_couple()
		Sound.at("cart/hitch", self, 0.0, _pitch())
	else:
		_park()
		Sound.at("cart/bump", self)

func _couple() -> void:
	_solid()
	linear_velocity = car.linear_velocity
	state = State.TOWED
	car.cart = self
	for wheel in wheels:
		wheel.ruts = car.ruts # колея у машины и телеги общая
	# Не узел PinJoint3D: он запомнил бы зазор, с которым его поставили, а здесь точки сцепки заданы точно.
	_joint = PhysicsServer3D.joint_create()
	PhysicsServer3D.joint_make_pin(_joint, car.get_rid(), car.plan.hitch(), get_rid(), HITCH)
	PhysicsServer3D.joint_disable_collisions_between_bodies(_joint, false)
	physics_material_override.friction = 0.3
	_show_legs(false)

func _cut() -> void:
	if _joint.is_valid():
		PhysicsServer3D.free_rid(_joint)
		_joint = RID()
	if is_instance_valid(car) and car.cart == self:
		car.cart = null

func _park() -> void:
	_solid()
	state = State.PARKED
	car = null
	physics_material_override.friction = 0.9 # упавшая не сползает
	for wheel in wheels:
		wheel.ruts = Ruts.new()
	_show_legs(true)

func _solid() -> void:
	freeze = false
	collision_layer = 8
	collision_mask = GROUND | 2 | 4 | 8
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_lying = 0.0
	_to_ball = false
	lifting = false

func _calm() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	for wheel in wheels:
		wheel.reset()
	reset_physics_interpolation()

## Тяжёлая гремит ниже.
func _pitch() -> float:
	return 1.0 if kind == Kind.LIGHT else 0.85

func _exit_tree() -> void:
	_cut()

# Где встать

## Место за машиной: дышло точно на шаре, колёса на земле.
func _behind() -> Transform3D:
	var ball := car.ball()
	var axle := ball + _flat(car.global_basis.z).rotated(Vector3.UP, _bend) * -HITCH.z
	var floor_at := _floor(axle, ball.y)
	var nose: Vector3 = (ball - floor_at[0] - floor_at[1] * (RADIUS + HITCH.y)).normalized()
	var turn := _turn(nose, floor_at[1])
	return Transform3D(turn, ball - turn * HITCH)

## На колёсах в этой точке земли.
func _standing(at: Vector3, heading: Basis) -> Transform3D:
	var floor_at := _floor(at, at.y)
	return Transform3D(_turn((-heading.z).slide(floor_at[1]).normalized(), floor_at[1]), floor_at[0] + floor_at[1] * RADIUS)

## На колёсах там же, где лежит.
func _upright() -> Transform3D:
	var nose := -global_basis.z
	if absf(nose.y) > 0.9: # стоит на носу или на корме
		nose = global_basis.y * signf(nose.y)
	var floor_at := _floor(global_position, global_position.y)
	return Transform3D(_turn(_flat(nose).slide(floor_at[1]).normalized(), floor_at[1]), floor_at[0] + floor_at[1] * RADIUS)

func _turn(nose: Vector3, up: Vector3) -> Basis:
	var side := nose.cross(up).normalized()
	return Basis(side, side.cross(nose), -nose)

## Точка на земле или мосту и нормаль там.
func _floor(at: Vector3, height: float) -> Array:
	var hit := _ray(Vector3(at.x, height + 2.0, at.z), Vector3(at.x, height - 6.0, at.z))
	if hit:
		return [hit.position, hit.normal]
	return [Vector3(at.x, _track.ground(at.x, at.z), at.z), Vector3.UP]

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, GROUND))

## Не стоят ли там скала, дом или другая телега. Сама земля не в счёт.
func _is_free(at: Transform3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(WIDE, TALL, LONG) * 0.95
	query.shape = box
	query.transform = at * Transform3D(Basis.IDENTITY, Vector3(0, BED - RADIUS + TALL / 2.0, 0))
	query.collision_mask = GROUND | 8
	query.exclude = [get_rid()]
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 8):
		if not hit.collider.is_in_group(Track.SOIL):
			return false
	return true

## Под осью и под кормой земля, а не мешки и ящики у стены.
func _on_soil(at: Transform3D) -> bool:
	for side: float in [-WIDE / 2.0, 0.0, WIDE / 2.0]:
		for z: float in [0.0, LONG / 2.0]:
			var point := at * Vector3(side, 0, z)
			var hit := _ray(point + Vector3.UP * 2.0, point + Vector3.DOWN * 2.0)
			if hit.is_empty() or not hit.collider.is_in_group(Track.SOIL) or point.distance_to(hit.position) > RADIUS + 0.3:
				return false # ящик или яма: одно колесо повисло бы
	return true

static func _flat(way: Vector3) -> Vector3:
	return Vector3(way.x, 0, way.z).normalized()

# Вид

func _make_wheels() -> void:
	var data: WheelData = load(WHEEL)
	var axle := AxleData.new()
	axle.travel = TRAVEL
	axle.stiffness = mass * 9.8 / 2.0 / SAG
	axle.damping = 0.7 * sqrt(axle.stiffness * mass / 2.0)
	axle.anti_roll = axle.stiffness * 0.3
	for side: float in [-1.0, 1.0]:
		var wheel := Wheel.new()
		wheel.position = Vector3(side * (WIDE - data.width) / 2.0, TRAVEL - SAG, 0)
		wheel.is_rear = true
		wheel.ruts = Ruts.new()
		wheel.room = SINK_ROOM
		wheel.trail = 1000 * (kind + 1) # следы не путаются со следами машины
		add_child(wheel)
		wheel.setup(data, axle)
		wheels.append(wheel)
	wheels[0].pair = wheels[1]
	wheels[1].pair = wheels[0]

func _make_view(load_height: float) -> void:
	var bed := BED - RADIUS
	var half := LONG / 2.0
	for i in 5: # доски пола
		Look.box(self, Vector3(WIDE / 5.0 - 0.02, 0.05, LONG), Vector3((i - 2) * WIDE / 5.0, bed + 0.025, 0), BOARD.darkened(0.1 * (i % 2)))
	for side: float in [-1.0, 1.0]:
		Look.box(self, Vector3(0.07, 0.09, LONG), Vector3(side * 0.45, bed - 0.045, 0), IRON)
		Look.beam(self, Vector3(side * 0.45, bed - 0.05, -half), HITCH + Vector3(side * 0.03, 0, 0.12), 0.07, IRON) # дышло - треугольник
		for row in 2:
			Look.box(self, Vector3(0.04, 0.14, LONG), Vector3(side * (WIDE / 2.0 + 0.025), bed + 0.13 + row * 0.16, 0), BOARD.darkened(0.15 * row))
			Look.box(self, Vector3(WIDE, 0.14, 0.04), Vector3(0, bed + 0.13 + row * 0.16, side * (half - 0.02)), BOARD.darkened(0.15 * row))
		for z: float in [-half + 0.1, 0.0, half - 0.1]:
			Look.box(self, Vector3(0.05, 0.4, 0.07), Vector3(side * (WIDE / 2.0 + 0.04), bed + 0.17, z), IRON)
	Look.beam(self, Vector3(-WIDE / 2.0 + 0.2, 0, 0), Vector3(WIDE / 2.0 - 0.2, 0, 0), 0.08, IRON)
	Look.box(self, Vector3(0.14, 0.1, 0.2), HITCH + Vector3(0, 0.03, 0.02), IRON)
	if kind == Kind.LIGHT:
		_cover(Vector3(WIDE - 0.16, load_height, LONG - 0.2), Vector3(0, bed + 0.05, 0), [-0.6, 0.6])
	else: # гора вдвое выше бортов: видно, что в повороте её потянет набок
		var low := load_height * 0.55
		_cover(Vector3(WIDE - 0.16, low, LONG - 0.2), Vector3(0, bed + 0.05, 0), [-0.8, 0.8])
		_cover(Vector3(WIDE - 0.36, load_height - low, LONG - 0.9), Vector3(0, bed + 0.05 + low, 0), [-0.45, 0.45])
		for side: float in [-1.0, 1.0]: # стойки держат груз с боков
			for z: float in [-half + 0.1, half - 0.1]:
				Look.box(self, Vector3(0.05, load_height * 0.8, 0.07), Vector3(side * (WIDE / 2.0 + 0.04), bed + load_height * 0.4, z), IRON)
		Look.box(self, Vector3(0.5, 0.3, 0.4), Vector3(-0.3, bed + 0.2 + low, half - 0.27), CRATE) # ящики, которым не хватило брезента
		Look.box(self, Vector3(0.4, 0.24, 0.34), Vector3(0.32, bed + 0.17 + low, half - 0.29), CRATE.darkened(0.2))
	for leg in _legs:
		var view := Look.beam(self, Vector3(leg.x, bed - 0.05, leg.z), Vector3(leg.x, -RADIUS, leg.z), 0.06, IRON)
		_leg_views.append(view)

## Груз под брезентом: верёвки в точках ropes по длине и полоса города посередине. at - середина дна.
func _cover(size: Vector3, at: Vector3, ropes: Array) -> void:
	var middle := at + Vector3.UP * size.y / 2.0
	Look.box(self, size, middle, TARP[kind])
	for z: float in ropes:
		Look.box(self, Vector3(size.x + 0.03, size.y + 0.02, 0.04), middle + Vector3(0, 0, z), ROPE)
	var band := Look.box(self, Vector3(size.x + 0.02, size.y + 0.015, 0.3), middle, TARP[kind])
	band.hide()
	_bands.append(band)

func _show_legs(down: bool) -> void:
	for view in _leg_views:
		view.visible = down
