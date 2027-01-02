extends Node3D
## Крюк-кошка: турель на машине, прицел, полёт крюка, трос и лебёдка. Концепт: docs/tz_6_grapple.md.
## Без class_name: новое имя класса не видно игре, пока редактор не пересмотрит проект. Как его загружать - сказано в vehicle.gd.

signal box_caught(box: RigidBody3D) # ящик подъехал, и в кузове есть место: грузит main.gd

enum State { READY, FLY, HOLD, BACK }

const REACH := 30.0          # м от турели, дальше крюк не долетит
const TOO_FAR := 35.0        # м: трос размотан весь, крюк отцепляется
const FLY_SPEED := 60.0      # м/с
const RELOAD := 1.0          # с после промаха
const HELP := 0.5            # м от линии прицела: предмет ближе засчитывается, хотя прицел чуть мимо
const WINCH_SPEED := 2.5     # м/с: к этой скорости тяга падает до нуля, на деле выходит около 2
const WINCH_FORCE := 0.7     # тяга в долях веса машины с грузом и телегой
const BOX_SPEED := 6.0       # м/с, ящик догоняет машину с такой скоростью, даже если она едет
const BOX_ACCEL := 40.0      # м/с², сильнее трос ящик не дёргает
const BOX_STEP := 0.6        # м: на столько вперёд смотрим, не поднимается ли земля перед ящиком
const BOX_RISE := 0.3        # м, на столько ящик приподнят над этой землёй
const BOX_STUCK := 3.0       # с без движения к машине: ящик застрял, крюк его отпускает
const KNOCK := Vector2(3.0, 2.0) # м/с: сбитый зомби отлетает по ходу крюка и вверх
const NEAR := 3.0            # м до зацепа: ближе лебёдка не тянет
const UNDER := 2.0           # м по горизонтали: под высоким зацепом тоже, иначе машину потянуло бы вверх
const PIVOT := 0.3           # м от крыши до ствола
const BARREL := 0.5
const TURN := 14.0           # 1/с, турель догоняет прицел
const ROPE_PARTS := 12
const SLACK := 0.05          # провис ненатянутого троса, доля его длины
const STEEL := Color("5d5a55")
const DARK := Color("2b2623")
const RUST := Color("7a4326")
const ROPE := Color("cbb48a")

static var enabled := false          # крюк включают в читах (F1), до перезапуска игры: без него игра идёт так, будто его нет
static var winch_force := WINCH_FORCE # их крутят в читах (F1), до перезапуска игры
static var winch_speed := WINCH_SPEED

var car: Vehicle
var horde: Horde             # кого можно сбить, ставит сама орда
var state := State.READY
var winding := false         # игрок держит кнопку лебёдки: выставляет main.gd (или тест)
var idle := false            # открыто окно: ящик на тросе ждёт. Выставляет main.gd
var pulling := false         # лебёдка сейчас тянет машину
var target := {}             # за что зацепится выстрел: {at, body}; пусто - не за что
var hook_at := Vector3.ZERO  # где сейчас крюк

var _goal := Vector3.ZERO    # куда смотрит прицел, а после выстрела - куда летит крюк
var _aimed := false          # прицел хоть раз наводили: в гараже турель смотрит вперёд
var _body: Node3D            # за что держится
var _local := Vector3.ZERO   # и где, в координатах этого предмета
var _reload := 0.0
var _sag := 0.0
var _closest := INF          # м: ближе ящик на этом тросе ещё не подъезжал
var _stuck := 0.0            # сколько секунд он не приближается
var _turret := Node3D.new()
var _barrel := Node3D.new()
var _hook := Node3D.new()
var _rope := Node3D.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _ball := PhysicsShapeQueryParameters3D.new()

func setup(vehicle: Vehicle) -> void:
	car = vehicle
	position = car.plan.hook_base()
	_ray.collision_mask = 1 | 4 # карта и ящики
	var shape := SphereShape3D.new()
	shape.radius = HELP
	_ball.shape = shape
	_ball.collision_mask = 1 | 4
	_make_view()
	visible = enabled

## Включить или убрать крюк: и на этой машине, и на всех следующих.
func turn(on: bool) -> void:
	enabled = on
	visible = on
	reset()

## Расстояние от турели до зацепа под прицелом, м; -1 - зацепиться не за что.
func gap() -> float:
	return target.at.distance_to(_muzzle()) if target else -1.0

func holding() -> bool:
	return state == State.HOLD

func holds_box() -> bool:
	return state == State.HOLD and _body is RigidBody3D

## Что под прицелом, если это не опора: для подписи рядом с ним.
func prey() -> String:
	if target.is_empty() or not is_instance_valid(target.body):
		return ""
	return "ящик" if target.body is RigidBody3D else "зомби" if target.body is Zombie else ""

func can_shoot() -> bool:
	return enabled and state == State.READY and _reload <= 0.0 and car.health > 0.0 and not car.is_lying() and not car.on_stands()

## Навести: from и way - откуда и куда смотрит прицел. Крюк летит из турели, поэтому найденное проверяем ещё и оттуда.
func aim(from: Vector3, way: Vector3) -> void:
	target = {}
	if not enabled or state != State.READY:
		return
	_ray.exclude = _own_boxes()
	var muzzle := _muzzle()
	from += way * maxf((muzzle - from).dot(way), 0.0) # то, что между камерой и машиной, не мешает
	var hit := _cast(from, from + way * REACH)
	_goal = hit.position if hit else from + way * REACH
	_aimed = true
	var found := _find_zombie(from, _goal, Zombie.RADIUS)
	if found.is_empty():
		found = {"at": hit.position, "body": hit.collider} if hit and _holds(hit.collider) else _find_near(from, way)
	if found:
		found = _check_line(muzzle, found)
	if found and muzzle.distance_to(found.at) <= REACH:
		target = found
		_goal = found.at

func fire() -> void:
	if not can_shoot():
		return
	hook_at = _muzzle()
	_body = null
	Sound.play("hook/shot")
	if target:
		_body = target.body
		_local = _body.to_local(target.at)
	else:
		if not _aimed:
			_goal = hook_at - car.global_basis.z * REACH
		_goal = hook_at + (_goal - hook_at).limit_length(REACH)
	state = State.FLY
	_show(0.0)
	_rope.reset_physics_interpolation()

## Отцепить: крюк возвращается в турель.
func release() -> void:
	if state == State.HOLD:
		Sound.play("hook/release")
	_wind_back()

func _wind_back() -> void:
	if state == State.FLY or state == State.HOLD:
		state = State.BACK
		_body = null

## Крюк никого не удержал: следующий выстрел не сразу.
func _miss() -> void:
	_wind_back()
	_reload = RELOAD

## Тащит ли лебёдка ящик.
func towing() -> bool:
	return holds_box() and not idle

## Звук попадания: по тому, из чего цель.
func _clang() -> String:
	if _body is RigidBody3D or _body is Debris and _body.is_wooden() or _body.get_parent() is Signpost:
		return "hook/wood"
	return "hook/metal" if _body is Debris or _body is Bridge else "hook/stone"

## Машину переставили: крюк сразу в турели.
func reset() -> void:
	state = State.READY
	pulling = false
	car.ruts.towed = false
	target = {}
	_body = null
	_reload = 0.0
	_show(0.0)
	reset_physics_interpolation()

## Шаг физики: вызывает машина раньше, чем считает колёса.
func tick(delta: float) -> void:
	if not enabled:
		return
	_reload = maxf(_reload - delta, 0.0)
	pulling = false
	if state == State.HOLD and (not _still_there() or car.health <= 0.0 or hook_at.distance_to(_muzzle()) > TOO_FAR):
		release()
	match state:
		State.FLY:
			if _body and not _still_there():
				release()
			else:
				_fly(delta)
		State.HOLD:
			hook_at = _body.to_global(_local)
			if _body is RigidBody3D:
				_drag(_body, delta)
			else:
				pulling = winding and _pull()
		State.BACK:
			hook_at = hook_at.move_toward(_muzzle(), FLY_SPEED * delta + car.linear_velocity.length() * delta)
			if hook_at.distance_to(_muzzle()) < 0.5:
				state = State.READY
	car.ruts.towed = pulling
	_show(delta)

func _fly(delta: float) -> void:
	if _body:
		_goal = _body.to_global(_local)
	var before := hook_at
	hook_at = hook_at.move_toward(_goal, FLY_SPEED * delta)
	var met := _find_zombie(before, hook_at, Zombie.RADIUS) # и того, кто выбежал под трос сам
	if met:
		var way := before.direction_to(_goal)
		met.body.hooked(Vector3(way.x, 0, way.z).normalized() * KNOCK.x + Vector3.UP * KNOCK.y)
		_miss()
	elif hook_at.distance_to(_goal) <= 0.01:
		if _body and not _body is Zombie:
			state = State.HOLD
			_closest = INF
			_stuck = 0.0
			Sound.at(_clang(), _hook)
		else:
			Sound.play("hook/miss")
			_miss()

## Тянуть машину к зацепу. Сила приложена на высоте центра масс, а не к турели: за крышу любая машина легла бы набок.
func _pull() -> bool:
	var at := car.to_global(Vector3(0, car.loaded_center().y, car.plan.cab.z))
	var way := hook_at - at
	if way.length() < NEAR or Vector2(way.x, way.z).length() < UNDER or car.is_lying():
		return false
	if not car.wheels.any(func(wheel): return wheel.grounded): # висеть и летать на тросе нельзя
		return false
	way = way.normalized()
	var share := clampf(winch_speed - car.linear_velocity.dot(way), 0.0, 1.0)
	car.apply_force(way * share * winch_force * car.train_mass() * 9.8, at - car.global_position)
	return true

## Тащить ящик к машине. Он лёгкий: кнопку держать не нужно, машину он не дёргает.
func _drag(box: RigidBody3D, delta: float) -> void:
	if idle:
		return
	box.sleeping = false
	if car.box_near(box):
		if car.can_load():
			_wind_back()
			box_caught.emit(box)
		else: # места нет или машина лежит: ящик остаётся рядом, а не влетает в борт
			box.linear_velocity = box.linear_velocity.limit_length(1.0)
			release()
		return
	var way := _muzzle() - box.global_position
	var far := way.length()
	if far < _closest - 0.2:
		_closest = far
		_stuck = 0.0
	_stuck += delta
	if _stuck > BOX_STUCK:
		release()
		return
	way /= far
	var flat := Vector2(way.x, way.z)
	if car.track is Track and flat.length() > 0.05: # перед ящиком откос: тянуть вдоль него, а не в него
		var ahead := Vector2(box.global_position.x, box.global_position.z) + flat.normalized() * BOX_STEP
		var rise: float = car.track.ground(ahead.x, ahead.y) + BOX_RISE - box.global_position.y
		way.y = maxf(way.y, rise / BOX_STEP * flat.length())
		way = way.normalized()
	var wanted := way * (BOX_SPEED + maxf(car.linear_velocity.dot(way), 0.0))
	box.linear_velocity = box.linear_velocity.move_toward(wanted, BOX_ACCEL * delta)

func _still_there() -> bool:
	if not is_instance_valid(_body) or not _body.is_inside_tree():
		return false
	if _body is RigidBody3D: # подобрали с G или заказ уже сдан
		return _body in car.cargo.fallen()
	if _body is Zombie:
		return _body.upright()
	return not (_body is Bridge and _body.state == Bridge.State.FALLEN)

func _muzzle() -> Vector3:
	return to_global(Vector3.UP * PIVOT)

# Поиск зацепа

## Держит всё твёрдое, что стоит на карте, кроме самой земли, и упавшие ящики. Остальные ящики поиск не видит: _own_boxes().
func _holds(body: Object) -> bool:
	return body is RigidBody3D or body is StaticBody3D and not body.is_in_group(Track.SOIL) and not (body is Bridge and body.state == Bridge.State.FALLEN)

## Ящики, которых крюк не замечает: те, что в кузове, и те, чей заказ уже сдан.
func _own_boxes() -> Array[RID]:
	var fallen := car.cargo.fallen()
	var list: Array[RID] = []
	for box in car.cargo.boxes:
		if not box in fallen:
			list.append(box.get_rid())
	return list

## Первый зомби на ногах не дальше reach от отрезка. Тела у зомби нет, поэтому лучом его не найти.
func _find_zombie(from: Vector3, to: Vector3, reach: float) -> Dictionary:
	var found := {}
	if not is_instance_valid(horde):
		return found
	var nearest := INF
	for zombie in horde.zombies:
		if not zombie.upright():
			continue
		var feet := zombie.global_position
		var pair := Geometry3D.get_closest_points_between_segments(from, to, feet + Vector3.UP * Zombie.RADIUS, feet + Zombie.EYES)
		var far := from.distance_to(pair[0])
		if pair[0].distance_to(pair[1]) < reach and far < nearest:
			nearest = far
			found = {"at": feet + Zombie.CHEST, "body": zombie}
	return found

func _cast(from: Vector3, to: Vector3) -> Dictionary:
	_ray.from = from
	_ray.to = to
	return get_world_3d().direct_space_state.intersect_ray(_ray)

## Прицел чуть мимо: ближайший предмет не дальше HELP от его линии, до того места, где она уходит в землю.
func _find_near(from: Vector3, way: Vector3) -> Dictionary:
	var zombie := _find_zombie(from, _goal, Zombie.RADIUS + HELP)
	var skip := _own_boxes()
	for soil: StaticBody3D in get_tree().get_nodes_in_group(Track.SOIL):
		skip.append(soil.get_rid())
	_ball.exclude = skip
	_ball.transform.origin = from
	_ball.motion = _goal - from
	var space := get_world_3d().direct_space_state
	var part := space.cast_motion(_ball)[1]
	if part >= 1.0 or zombie and from.distance_to(zombie.at) < _ball.motion.length() * part:
		return zombie
	_ball.transform.origin = from + _ball.motion * part + way * 0.02
	_ball.motion = Vector3.ZERO
	var touch := space.get_rest_info(_ball)
	if touch.is_empty():
		return zombie
	var body := instance_from_id(touch.collider_id)
	return {"at": touch.point, "body": body} if _holds(body) else zombie

## Что на пути от турели к зацепу: другой предмет перехватит крюк, холм закроет.
func _check_line(muzzle: Vector3, found: Dictionary) -> Dictionary:
	var hit := _cast(muzzle, found.at + muzzle.direction_to(found.at) * 0.2)
	if hit.is_empty() or hit.position.distance_to(found.at) < HELP:
		return found
	return {"at": hit.position, "body": hit.collider} if _holds(hit.collider) else {}

# Вид

func _make_view() -> void:
	# Крепление: поперечины на крыше, на капоте или стойка перед решёткой с грузом.
	var wide := car.plan.body.width * 0.42
	if car.plan.bay.rack:
		wide = 0.3
	for z: float in [-0.14, 0.14]:
		Look.beam(self, Vector3(-wide, 0.02, z), Vector3(wide, 0.02, z), 0.05, RUST)
	if car.plan.hook_on_stand():
		for x: float in [-0.25, 0.25]:
			Look.beam(self, Vector3(x, 0.02, 0.1), Vector3(x, -0.1, 0.4), 0.05, RUST)
	Look.box(self, Vector3(0.34, 0.06, 0.34), Vector3(0, 0.07, 0), STEEL)
	add_child(_turret)
	_turret.position.y = PIVOT
	Look.box(_turret, Vector3(0.12, 0.2, 0.12), Vector3(0, -0.12, 0), DARK)
	for side: float in [-0.13, 0.13]:
		Look.box(_turret, Vector3(0.04, 0.2, 0.24), Vector3(side, 0, 0.02), STEEL)
	Look.box(_turret, Vector3(0.22, 0.17, 0.17), Vector3(0, 0, 0.12), ROPE.darkened(0.25)) # катушка
	_turret.add_child(_barrel)
	Look.box(_barrel, Vector3(0.09, 0.09, BARREL), Vector3(0, 0, -BARREL / 2.0), STEEL)
	Look.box(_barrel, Vector3(0.13, 0.13, 0.08), Vector3(0, 0, -BARREL + 0.06), RUST)
	for part: Node3D in [_hook, _rope]: # крюк и трос живут в координатах карты
		part.top_level = true
		add_child(part)
	Look.box(_hook, Vector3(0.06, 0.06, 0.26), Vector3(0, 0, 0.1), DARK)
	for i in 3:
		var turn := Vector3.UP.rotated(Vector3.BACK, i * TAU / 3.0)
		Look.beam(_hook, Vector3(0, 0, -0.06), turn * 0.17 + Vector3(0, 0, -0.02), 0.045, STEEL)
		Look.beam(_hook, turn * 0.17 + Vector3(0, 0, -0.02), turn * 0.2 + Vector3(0, 0, 0.12), 0.04, STEEL)
	for i in ROPE_PARTS:
		Look.beam(_rope, Vector3.ZERO, Vector3.BACK, 0.035, ROPE)
	_rope.hide()

## Поставить турель, крюк и трос по местам.
func _show(delta: float) -> void:
	if not is_inside_tree():
		return
	var away := state != State.READY
	if away or _aimed:
		var look := car.global_basis.inverse() * ((hook_at if away else _goal) - _muzzle())
		if look.length() > 0.3:
			var weight := 1.0 - exp(-TURN * delta)
			_turret.rotation.y = lerp_angle(_turret.rotation.y, atan2(-look.x, -look.z), weight)
			_barrel.rotation.x = lerp_angle(_barrel.rotation.x, clampf(atan2(look.y, Vector2(look.x, look.z).length()), -0.6, 1.2), weight)
	var tip := _barrel.global_transform * Vector3(0, 0, -BARREL - 0.06)
	_rope.visible = away
	if not away:
		_hook.global_transform = Transform3D(_barrel.global_basis.orthonormalized(), tip)
		_sag = 0.0
		return
	var way := hook_at - tip
	if way.length() > 0.05:
		way = way.normalized()
		_hook.global_transform = Transform3D(Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.95 else Vector3.BACK), hook_at)
	var slack := tip.distance_to(hook_at) * SLACK if state == State.HOLD and not pulling and not holds_box() else 0.0
	_sag = lerpf(_sag, slack, 1.0 - exp(-8.0 * delta))
	var from := tip
	for i in ROPE_PARTS:
		var share := (i + 1.0) / ROPE_PARTS
		var to := tip.lerp(hook_at, share) + Vector3.DOWN * _sag * 4.0 * share * (1.0 - share)
		if _sag > 0.01 and i < ROPE_PARTS - 1 and car.track is Track: # слабый трос ложится на землю
			to.y = maxf(to.y, minf(car.track.ground(to.x, to.z) + 0.03, tip.lerp(hook_at, share).y))
		Look.stretch(_rope.get_child(i), from, to)
		from = to
