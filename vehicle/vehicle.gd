class_name Vehicle
extends RigidBody3D
## Машина собирается из BuildData: физика здесь, места деталей в blueprint.gd, внешний вид в chassis.gd.
## Нос смотрит в -Z, начало координат - середина базы чуть выше ступиц.

const GAS_RATE := 2.5        # 1/с, клавиша газа нажимается плавно
const MAX_STEER := 0.6       # рад
const TYRE_SLIP := 0.1      # рад, такой увод у шин и без заноса
const SLIDE_STEER := 0.4     # рад, столько руля доступно, когда зад сорван газом или ручником
const STEER_RATE := 3.0      # рад/с
const REVERSE_FORCE := 0.6
const REVERSE_SPEED := 6.0
const COAST_BRAKE := 0.04    # торможение мотором без газа
const SMOKE_BELOW := 50.0
const WEAK_BELOW := 25.0     # ниже этой прочности мотор тянет слабее
const WEAK_POWER := 0.75
const ON_STANDS := 0.3       # м, на столько козлы поднимают голую раму
const LYING := 55.0          # градусы к земле: с такого наклона машина считается упавшей
const ON_ROOF := 135.0       # с такого наклона машина лежит на крыше и встаёт в любую сторону
const RIGHTED := 20.0        # при таком наклоне дальше справятся рессоры
const PROPPED := 35.0        # градусы: застряла полулёжа, привалившись к ящикам или скале
const PROPPED_SPEED := 0.3   # м/с, медленнее машина именно застряла, а не ползёт по камням
const LYING_SPEED := 4.0     # м/с, на склоне упавшая машина сползает
const LYING_SPIN := 1.0      # рад/с, быстрее она ещё кувыркается
const LYING_TIME := 0.5      # с, столько она должна пролежать спокойно
const RIGHTING_RATE := 2.0   # рад/с, с такой скоростью она перекатывается на колёса
const RIGHTING_FORCE := 0.9  # наибольший момент, в долях веса × ширину
const BALANCE_LOST := Vector2(45.0, 60.0) # градусы крена: с первого водитель удерживает машину всё слабее, со второго она падает сама
const STUCK_SPEED := 1.0     # м/с: на газу в песке медленнее - значит, завязла
const STUCK_TIME := 3.0      # с буксования, потом подсказка
const RUT_SPEED := 2.5       # м/с: медленнее по своей колее машину подталкивает
const RUT_FORCE := 1.2       # не сильнее этой доли веса: задом на откос дороги мотор сам не вытянет
const FLIGHT_DELAY := 0.15   # с без опоры, чтобы кочки не считались полётом
const FLIGHT_ACCEL := Vector2(1.5, 1.5) # рад/с²: наклон носа (газ) и поворот (руль) в воздухе
const FLIGHT_RATE := 1.2     # рад/с, быстрее в воздухе не раскрутить
const PICK_REACH := 3.0      # м от борта, ближе упавший ящик можно подобрать
const PICK_TILT := 40.0      # градусы, на боку грузить некуда
const RACE_BOXES := Blueprint.RACE_BOXES # груз на маршрутах и в песочнице; в доставке его берут в посёлках

signal broken

# Управление: выставляет main.gd (или тест).
var throttle := 0.0          # -1..1
var steer_input := 0.0       # 1 - вправо
var handbrake := false

var build: BuildData
var plan: Blueprint
var cargo: Cargo
var wheels: Array[Wheel] = []
var track: Node
var health := 100.0
var immortal := false        # чит: удары не отнимают прочность
var _race := false           # маршруты и песочница: четыре ящика без ремней
var _steer := 0.0
var _gas := 0.0
var _righting := false       # игрок ставит упавшую машину на колёса
var _lying := 0.0            # сколько секунд машина спокойно лежит
var _let_go := false         # руль или газ отпускали, когда она уже лежала: зажатые с поворота её не поднимают
var ruts := Ruts.new()
## Крюк-кошка. Не preload: при загрузке игры он потянул бы за собой карту раньше, чем готов скрипт поверхностей, и земля осталась бы без них.
var grapple: Node3D = load("res://vehicle/grapple.gd").new()
var cart: RigidBody3D        # cart.gd на сцепке, ставит она сама
var driver: Node3D           # driver.gd, сажает его chassis.gd
var _rut_turn := 0.0         # куда колея поворачивает отпущенный руль
var _stuck := Vector2.ZERO   # сколько секунд буксует в песке: x - газом вперёд, y - назад
var _flight := 0.0           # сколько секунд машина ничего не касается
var _ground_gas := 0.0       # газ, зажатый ещё на земле: в полёте он нос не опускает
var _links: Array = []       # [балка, откуда, куда]: рычаги, мосты и вилка ходят вместе с колёсами
var _smoke: CPUParticles3D
var _parts: Array = []       # [масса, позиция, размер] для центра масс и инерции

func setup(build_data: BuildData, track_node: Node) -> void:
	plan = Blueprint.new(build_data)
	build = plan.build
	track = track_node
	health = build.frame.body.health
	_race = track.settlements().is_empty()
	_apply_mass()
	_make_wheels()
	if track is Track and track.furrows:
		track.furrows.forget() # колея своя у каждой машины
	Chassis.build(self)
	if build.plough:
		Plough.attach(self)
	add_child(grapple)
	grapple.setup(self)

func _ready() -> void:
	# Ящики не дети машины, иначе они двигались бы вместе с ней.
	cargo = Cargo.new()
	cargo.top_level = true
	add_child(cargo)
	cargo.setup(self, plan, RACE_BOXES if _race else build.capacity(), not _race)
	if _race and not on_stands():
		cargo.load_boxes(RACE_BOXES)

## Не хватает колёс или мотора: стоит на козлах.
func on_stands() -> bool:
	return not plan.empty.is_empty()

func total_mass() -> float:
	return mass + cargo.load_mass()

## Вместе с телегой на сцепке: столько держит мост.
func train_mass() -> float:
	return total_mass() + (cart.mass if cart else 0.0)

## Шар сцепки на карте.
func ball() -> Vector3:
	return to_global(plan.hitch())

func speed_kmh() -> float:
	return linear_velocity.length() * 3.6

## Общий центр масс машины с оставшимся грузом, в координатах машины.
func loaded_center() -> Vector3:
	var sum := center_of_mass * mass
	for box in cargo.boxes:
		if not cargo.is_lost(box):
			sum += to_local(box.global_position) * box.mass
	return sum / total_mass()

## Высота точки машины над землёй на ровном месте, если подвеска в покое.
func rest_height(local: Vector3) -> float:
	return local.y - ground_y() - plan.droop(local.z)

## Земля в координатах машины на ровном месте.
func ground_y() -> float:
	return plan.ground

## Габаритная ширина. Родные колёса стоят под кузовом, на проставках - торчат.
func full_width() -> float:
	return plan.width

## Габарит с колёсами в координатах машины.
func hull() -> AABB:
	var nose := plan.reach + (build.plough.depth if build.plough else 0.0)
	return AABB(Vector3(-full_width() / 2.0, -0.5, -nose), Vector3(full_width(), 1.3, nose + plan.back))

## Насколько громко работает мотор, 0..1.
func noise() -> float:
	return absf(_gas)

func hurt(damage: float) -> void:
	if health <= 0.0 or immortal:
		return
	health = maxf(health - damage, 0.0)
	if health < SMOKE_BELOW and not _smoke and DisplayServer.get_name() != "headless":
		_smoke = Dust.smoke()
		_smoke.position = plan.engine_point + Vector3.UP * 0.4
		add_child(_smoke)
	if _smoke:
		_smoke.color = Color("4a4440").lerp(Color("15110f"), 1.0 - health / SMOKE_BELOW)
	if health <= 0.0:
		broken.emit()

## Чит: вернуть полную прочность. Заглохшую насовсем машину не оживляет: заезд уже окончен.
func repair() -> void:
	if health <= 0.0:
		return
	health = build.frame.body.health
	if _smoke:
		_smoke.queue_free()
		_smoke = null

func surface_name() -> String:
	for wheel in wheels:
		if wheel.grounded:
			return wheel.surface.title
	return "в воздухе"

## Поставить на колёса: ground - точка на земле, basis_y - только поворот по курсу.
func place(ground: Vector3, heading: Basis) -> void:
	freeze = on_stands()
	global_transform = Transform3D(heading, ground + Vector3.UP * ((ON_STANDS if freeze else 0.1) - ground_y()))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_steer = 0.0
	_gas = 0.0
	_righting = false
	_lying = 0.0
	_let_go = false
	_stuck = Vector2.ZERO
	_flight = 0.0
	_ground_gas = 0.0
	for wheel in wheels:
		wheel.reset()
	reset_physics_interpolation()
	cargo.place()
	grapple.reset()
	if cart:
		cart.follow()

func _physics_process(delta: float) -> void:
	if health <= 0.0:
		throttle = 0.0 # мотор заглох, руль и ручник работают
	grapple.tick(delta)
	var speed := linear_velocity.dot(-global_basis.z)
	# Предел руля отсчитывается от направления движения: в заносе можно и доворачивать, и ловить машину.
	# Мерится в точке поворота: там в обычном повороте бокового движения нет.
	var pivot := Vector3(0, 0, plan.turn_z) - center_of_mass
	var sideways := linear_velocity.dot(global_basis.x) + (angular_velocity.cross(global_basis * pivot)).dot(global_basis.x)
	var slip := maxf(atan2(absf(sideways), absf(speed)) - TYRE_SLIP, 0.0) if absf(speed) > 3.0 else 0.0
	var limit := minf(MAX_STEER, atan(plan.turn_base * build.frame.turn_accel / maxf(speed * speed, 0.1)) + 0.02 + slip)
	if _rear_loose():
		limit = maxf(limit, SLIDE_STEER)
	var turn := steer_input if steer_input != 0.0 else _rut_turn
	_steer = move_toward(_steer, -turn * limit, STEER_RATE * delta)
	driver.steer(_steer / MAX_STEER, delta)

	# Газ против движения - это тормоз.
	_gas = move_toward(_gas, throttle, GAS_RATE * delta) if throttle * _gas >= 0.0 else 0.0
	var braking := throttle != 0.0 and speed * throttle < -0.7
	var brake := absf(throttle) if braking else (COAST_BRAKE if throttle == 0.0 else 0.0)
	var force := 0.0
	if not braking and not _righting: # пока машина встаёт, она не уезжает
		force = _gas * minf(build.engine.max_force, build.engine.power / maxf(absf(speed), 0.1))
		if health < WEAK_BELOW:
			force *= WEAK_POWER
		if throttle < 0.0:
			force *= REVERSE_FORCE * clampf(REVERSE_SPEED + speed, 0.0, 1.0)
	ruts.follow(global_position, delta if linear_velocity.length() > STUCK_SPEED else 0.0)
	_press_ruts()
	var driven := 0
	for wheel in wheels:
		driven += int(wheel.driven)
	for wheel in wheels:
		var share := clampf(force / driven, -wheel.max_drive, wheel.max_drive) if wheel.driven else 0.0
		wheel.simulate(self, track, delta, share, brake, handbrake and wheel.is_rear, _steer)
	_press_bridge()

	if track is Track and track.furrows:
		track.furrows.follow(global_position)

	apply_central_force(-linear_velocity * linear_velocity.length() * build.frame.air_drag)
	_hold_balance()
	_right_itself(delta)
	_steer_flight(delta)
	_follow_rut()
	_count_stuck(delta)
	_move_links()

## Мост держит машину с телегой целиком, даже если на нём пока одна ось.
func _press_bridge() -> void:
	var decks := {}
	for wheel: Wheel in wheels + (cart.wheels if cart else []):
		if wheel.deck and wheel.grounded:
			decks[wheel.deck] = true
	for deck: Bridge in decks:
		deck.carry(train_mass())

## Куда машина едет, а стоячая - куда пробует тронуться.
func _heading() -> Vector2:
	var moving := Vector2(linear_velocity.x, linear_velocity.z)
	return moving.normalized() if moving.length() > STUCK_SPEED / 2.0 else _nose() * signf(throttle)

func _nose() -> Vector2:
	return Vector2(-global_basis.z.x, -global_basis.z.z).normalized()

## Колея остаётся под всей машиной, даже если с откоса она слетела по воздуху.
func _press_ruts() -> void:
	ruts.way = _heading()
	for axle: int in [0, plan.axle_z.size() - 1]:
		var at := to_global(Vector3(0, 0, plan.axle_z[axle]))
		var earth: SurfaceData = track.surface_at(Vector3(at.x, -1000.0, at.z)) # что внизу, под мостом и прыжком
		if Ruts.fits(earth):
			ruts.press(axle, at, plan.width, earth.heal if earth.wet else 0.0)

## Своя колея тянет завязшую машину обратно за ту ось, которой она едет вперёд: так её ещё и разворачивает вдоль колеи.
## Отпущенный руль поворачивается туда же, поэтому игроку хватает газа.
func _follow_rut() -> void:
	_rut_turn = 0.0
	if throttle == 0.0 or _righting or not wheels.any(func(wheel): return wheel.grounded and Ruts.fits(track.surface_at(wheel.global_position + Vector3.DOWN * 9.0))):
		return
	var side := signf(throttle)
	var toward := _nose() * side
	var ends: Array[Vector3] = [to_global(Vector3(0, 0, plan.axle_z[0])), to_global(Vector3(0, 0, plan.axle_z[-1]))]
	if side < 0.0:
		ends.reverse()
	for from: Vector3 in [ends[0], global_position, ends[1]]: # сползла с колеи - ищем её под серединой и другим концом
		if not ruts.leads(from, toward):
			continue
		var way := ruts.goal(from, from.distance_to(ends[0])) - Vector2(ends[0].x, ends[0].z)
		_rut_turn = clampf(toward.angle_to(way) * side * 3.0, -1.0, 1.0)
		var out := Vector3(way.x, 0, way.y).slide(global_basis.y).normalized()
		var weight := total_mass() * 9.8
		apply_force(out * clampf((RUT_SPEED - linear_velocity.dot(out)) * weight, 0.0, weight * RUT_FORCE), ends[0] - global_position)
		return

## Без газа счёт стоит: подсказка не пропадает, пока игрок её читает.
func _count_stuck(delta: float) -> void:
	var in_sand := wheels.any(func(wheel): return wheel.grounded and (wheel.surface.is_soft() or wheel.surface == ruts.ground))
	if not in_sand or linear_velocity.length() > STUCK_SPEED:
		_stuck = Vector2.ZERO
	elif throttle != 0.0:
		var side := Vector2.AXIS_X if throttle > 0.0 else Vector2.AXIS_Y
		_stuck[side] += delta
		if _stuck[side] >= STUCK_TIME: # сюда не едет - пусть снова попробует в другую сторону
			_stuck[1 - side] = 0.0

## Завязла в песке или болоте и сама не едет.
func is_stuck() -> bool:
	return maxf(_stuck.x, _stuck.y) >= STUCK_TIME

## Куда завязшая машина может выехать по своей колее: -1 - назад, 1 - вперёд (если въехала задом), 0 - некуда.
func way_out() -> int:
	for side: int in [-1, 1]:
		var tried := _stuck.x if side > 0 else _stuck.y
		var toward := _nose() * side
		var beyond := (plan.reach if side > 0 else plan.back) + 1.0
		var at := global_position + Vector3(toward.x, 0, toward.y) * beyond
		at.y = track.ground(at.x, at.z)
		if tried < STUCK_TIME and (ruts.leads(at, toward) or not track.surface_at(at).is_soft()):
			return side
	return 0

## Водитель валкой машины перевешивается против крена. Легла - уже не удержать.
func _hold_balance() -> void:
	var lean := rad_to_deg(asin(clampf(global_basis.x.y, -1.0, 1.0)))
	var hold := 1.0 - smoothstep(BALANCE_LOST.x, BALANCE_LOST.y, absf(lean)) if global_basis.y.y > 0.0 else 0.0
	apply_torque(-global_basis.z * clampf(global_basis.x.y * 4.0, -1.0, 1.0) * build.frame.balance * hold)

## Упала на бок или на крышу и успокоилась: можно встать рулём и газом.
func is_lying() -> bool:
	return _lying >= LYING_TIME

func _count_lying(delta: float) -> void:
	var tilt := _tilt()
	var down := health > 0.0 and tilt > PROPPED
	var slow := LYING_SPEED if tilt > LYING else PROPPED_SPEED
	if down and linear_velocity.length() < slow and angular_velocity.length() < LYING_SPIN and _touches(1 | 4):
		_lying += delta
	else:
		_lying = 0.0
	_let_go = down and _let_go

## Куда крутить руль, чтобы встать: в сторону бока, на котором лежит машина. 1 - вправо, -1 - влево.
func righting_side() -> float:
	return 1.0 if global_basis.x.y < 0.0 else -1.0

## Руль до упора в сторону упавшего бока и газ ставят машину на колёса. Руль в другую сторону её не двигает.
## Нажать их нужно заново, когда она уже лежит: иначе машина вставала бы сама, едва упав в повороте.
func _right_itself(delta: float) -> void:
	_count_lying(delta)
	if throttle <= 0.0 or absf(steer_input) < 0.9:
		_righting = false
		_let_go = _let_go or is_lying() or _lying > 0.0 and throttle <= 0.0 # руль во время падения просто перекладывают
		return
	var tilt := _tilt()
	var right_way := signf(steer_input) == righting_side() or tilt > ON_ROOF
	_righting = right_way and (tilt > RIGHTED if _righting else is_lying() and _let_go)
	if not _righting:
		return
	var ahead := -global_basis.z
	var arm := total_mass() * build.frame.width
	var push := (-signf(steer_input) * RIGHTING_RATE - angular_velocity.dot(ahead)) * arm * 9.8
	apply_torque(ahead * clampf(push, -arm * 9.8 * RIGHTING_FORCE, arm * 9.8 * RIGHTING_FORCE))

## В полёте газ опускает нос, задний ход поднимает, руль поворачивает машину. Сил мало: прыжок можно поправить, но не переделать.
## Газ, зажатый с разгона, не считается: иначе на каждом трамплине машина клевала бы носом. Его нажимают заново.
func _steer_flight(delta: float) -> void:
	_flight = 0.0 if wheels.any(func(wheel): return wheel.grounded) or _touches(1) else _flight + delta
	if _flight < FLIGHT_DELAY or health <= 0.0:
		_ground_gas = throttle
		return
	if throttle != _ground_gas:
		_ground_gas = 0.0
	var nose := throttle if _ground_gas == 0.0 else 0.0
	var spin := angular_velocity * global_basis
	var push := Vector3(-nose * FLIGHT_ACCEL.x, -steer_input * FLIGHT_ACCEL.y, 0.0)
	for axis in 2:
		if spin[axis] * signf(push[axis]) > FLIGHT_RATE:
			push[axis] = 0.0
	# Груз крутится вместе с машиной, поэтому с ним нужно больше силы.
	apply_torque(global_basis * (inertia * push) * total_mass() / mass)

## Упавшие ящики, до которых можно дотянуться, ближний первым. На боку и в полном кузове подбирать некуда.
func boxes_nearby() -> Array[RigidBody3D]:
	var found: Array[RigidBody3D] = cargo.fallen().filter(box_near)
	if found.is_empty() or not can_load():
		return []
	found.sort_custom(func(a, b): return _reach_to(a) < _reach_to(b))
	return found

## Есть ли куда положить ящик: в кузове свободно, машина стоит на колёсах.
func can_load() -> bool:
	return health > 0.0 and cargo.count() < cargo.capacity and _tilt() <= PICK_TILT

func box_near(box: RigidBody3D) -> bool:
	return _reach_to(box) < PICK_REACH

## Расстояние от борта до ящика.
func _reach_to(box: RigidBody3D) -> float:
	var at := to_local(box.global_position)
	var body := hull()
	return at.distance_to(at.clamp(body.position, body.end))

## Наклон к земле под машиной в градусах: на склоне стоящая машина не считается упавшей.
func _tilt() -> float:
	var ray := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP, global_position + Vector3.DOWN * 4.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var ground: Vector3 = hit.normal if hit and hit.normal.y > 0.7 else Vector3.UP
	return rad_to_deg(global_basis.y.angle_to(ground))

## Касается ли сам кузов земли и скал (слой 1) или ящиков (слой 4): упавшая машина может лежать на своём грузе.
func _touches(layers: int) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = layers
	query.margin = 0.05
	for owner_id in get_shape_owners():
		query.shape = shape_owner_get_shape(owner_id, 0)
		query.transform = global_transform * shape_owner_get_transform(owner_id)
		if get_world_3d().direct_space_state.intersect_shape(query, 1):
			return true
	return false

func _rear_loose() -> bool:
	for wheel in wheels:
		if wheel.is_rear and not (wheel.grounded and wheel.sliding):
			return false
	return true

func _make_wheels() -> void:
	for i in plan.wheels.size():
		var data := plan.wheels[i]
		var axle := plan.axles[i]
		# Разные колёса стоят на одной земле: разницу радиусов берёт на себя высота крепления.
		var hub_y := ground_y() + data.radius - plan.tuned_sag(i) + axle.travel
		for x: float in plan.wheel_places(i):
			var wheel := Wheel.new()
			wheel.position = Vector3(x, hub_y, plan.axle_z[i])
			wheel.is_rear = i == plan.wheels.size() - 1
			wheel.driven = plan.driven(i)
			wheel.steer_share = plan.steer_shares[i]
			wheel.ruts = ruts
			wheel.room = plan.sink_room()
			add_child(wheel)
			wheel.setup(data, axle, plan.wheel_slot(i) in plan.empty)
			wheels.append(wheel)
			if x > 0.0:
				wheel.pair = wheels[-2]
				wheel.pair.pair = wheel
			# Верхняя половина колеса упирается в скалы: от неё зависит, где машина пролезет.
			# Под отсеком - только до его пола, иначе крайние ящики стояли бы на колёсах.
			var tall := data.radius
			if plan.under_bay(i):
				tall = clampf(plan.bed - hub_y, 0.1, tall)
			Look.collider(self, Vector3(plan.tread(i), tall, data.radius * 1.6), wheel.position + Vector3.UP * tall / 2.0)

## Балка, которая тянется между двумя точками: Vector3 стоит на месте, Wheel ходит по подвеске.
func link(from: Variant, to: Variant, thick: float, color: Color, shift := Vector3.ZERO) -> void:
	_links.append([Look.beam(self, Vector3.ZERO, Vector3.BACK, thick, color), from, to, shift])

## Поставить колёса и балки так, как они стоят в покое: для снимка без физики.
func pose() -> void:
	for wheel in wheels:
		wheel.rest(ground_y())
	_move_links()

func _move_links() -> void:
	for item in _links:
		var a: Vector3 = item[1].hub_point() if item[1] is Wheel else item[1]
		var b: Vector3 = item[2].hub_point() if item[2] is Wheel else item[2]
		Look.stretch(item[0], a + (item[3] if item[1] is Wheel else Vector3.ZERO), b + item[3])

func _apply_mass() -> void:
	mass = plan.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = plan.center
	var total := Vector3.ZERO
	for part in plan.parts:
		var m: float = part[0]
		var s: Vector3 = part[2] * part[2] / 12.0
		var d: Vector3 = (part[1] - plan.center) * (part[1] - plan.center)
		total += m * Vector3(s.y + s.z + d.y + d.z, s.x + s.z + d.x + d.z, s.x + s.y + d.x + d.y)
	inertia = total
