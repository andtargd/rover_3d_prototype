extends Node3D
## Крюк-кошка: турель на машине, прицел, полёт крюка, трос и лебёдка. Концепт: docs/tz_6_grapple.md.
## Без class_name: новое имя класса не видно игре, пока редактор не пересмотрит проект. Как его загружать - сказано в vehicle.gd.

enum State { READY, FLY, HOLD, BACK }

const REACH := 30.0          # м от турели, дальше крюк не долетит
const TOO_FAR := 35.0        # м: трос размотан весь, крюк отцепляется
const FLY_SPEED := 60.0      # м/с
const RELOAD := 1.0          # с после промаха
const HELP := 0.5            # м от линии прицела: предмет ближе засчитывается, хотя прицел чуть мимо
const WINCH_SPEED := 2.5     # м/с: к этой скорости тяга падает до нуля, на деле выходит около 2
const WINCH_FORCE := 0.7     # тяга в долях веса машины с грузом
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

var car: Vehicle
var state := State.READY
var winding := false         # игрок держит кнопку лебёдки: выставляет main.gd (или тест)
var pulling := false         # лебёдка сейчас тянет
var target := {}             # за что зацепится выстрел: {at, body}; пусто - не за что
var hook_at := Vector3.ZERO  # где сейчас крюк

var _goal := Vector3.ZERO    # куда смотрит прицел, а после выстрела - куда летит крюк
var _aimed := false          # прицел хоть раз наводили: в гараже турель смотрит вперёд
var _body: Node3D            # за что держится
var _local := Vector3.ZERO   # и где, в координатах этого предмета
var _reload := 0.0
var _sag := 0.0
var _turret := Node3D.new()
var _barrel := Node3D.new()
var _hook := Node3D.new()
var _rope := Node3D.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _ball := PhysicsShapeQueryParameters3D.new()

func setup(vehicle: Vehicle) -> void:
	car = vehicle
	position = car.plan.hook_base()
	_ray.collision_mask = 1
	var shape := SphereShape3D.new()
	shape.radius = HELP
	_ball.shape = shape
	_ball.collision_mask = 1
	_make_view()

## Расстояние от турели до зацепа под прицелом, м; -1 - зацепиться не за что.
func gap() -> float:
	return target.at.distance_to(_muzzle()) if target else -1.0

func holding() -> bool:
	return state == State.HOLD

func can_shoot() -> bool:
	return state == State.READY and _reload <= 0.0 and car.health > 0.0 and not car.is_lying() and not car.on_stands()

## Навести: from и way - откуда и куда смотрит прицел. Крюк летит из турели, поэтому найденное проверяем ещё и оттуда.
func aim(from: Vector3, way: Vector3) -> void:
	target = {}
	if state != State.READY:
		return
	var muzzle := _muzzle()
	from += way * maxf((muzzle - from).dot(way), 0.0) # то, что между камерой и машиной, не мешает
	var hit := _cast(from, from + way * REACH)
	_goal = hit.position if hit else from + way * REACH
	_aimed = true
	var found := {"at": hit.position, "body": hit.collider} if hit and _holds(hit.collider) else _find_near(from, way)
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
	if state == State.FLY or state == State.HOLD:
		state = State.BACK
		_body = null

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
	hook_at = hook_at.move_toward(_goal, FLY_SPEED * delta)
	if hook_at.distance_to(_goal) > 0.01:
		return
	if _body:
		state = State.HOLD
	else:
		state = State.BACK
		_reload = RELOAD

## Тянуть машину к зацепу. Сила приложена на высоте центра масс, а не к турели: за крышу любая машина легла бы набок.
func _pull() -> bool:
	var at := car.to_global(Vector3(0, car.loaded_center().y, car.plan.cab.z))
	var way := hook_at - at
	if way.length() < NEAR or Vector2(way.x, way.z).length() < UNDER or car.is_lying():
		return false
	if not car.wheels.any(func(wheel): return wheel.grounded): # висеть и летать на тросе нельзя
		return false
	way = way.normalized()
	var share := clampf(WINCH_SPEED - car.linear_velocity.dot(way), 0.0, 1.0)
	car.apply_force(way * share * WINCH_FORCE * car.total_mass() * 9.8, at - car.global_position)
	return true

func _still_there() -> bool:
	return is_instance_valid(_body) and _body.is_inside_tree() and not (_body is Bridge and _body.state == Bridge.State.FALLEN)

func _muzzle() -> Vector3:
	return to_global(Vector3.UP * PIVOT)

# Поиск зацепа

## Держит всё твёрдое, что стоит на карте, кроме самой земли.
func _holds(body: Object) -> bool:
	return body is StaticBody3D and not body.is_in_group(Track.SOIL) and not (body is Bridge and body.state == Bridge.State.FALLEN)

func _cast(from: Vector3, to: Vector3) -> Dictionary:
	_ray.from = from
	_ray.to = to
	return get_world_3d().direct_space_state.intersect_ray(_ray)

## Прицел чуть мимо: ближайший предмет не дальше HELP от его линии, до того места, где она уходит в землю.
func _find_near(from: Vector3, way: Vector3) -> Dictionary:
	var skip: Array[RID] = []
	for soil: StaticBody3D in get_tree().get_nodes_in_group(Track.SOIL):
		skip.append(soil.get_rid())
	_ball.exclude = skip
	_ball.transform.origin = from
	_ball.motion = _goal - from
	var space := get_world_3d().direct_space_state
	var part := space.cast_motion(_ball)[1]
	if part >= 1.0:
		return {}
	_ball.transform.origin = from + _ball.motion * part + way * 0.02
	_ball.motion = Vector3.ZERO
	var touch := space.get_rest_info(_ball)
	if touch.is_empty():
		return {}
	var body := instance_from_id(touch.collider_id)
	return {"at": touch.point, "body": body} if _holds(body) else {}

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
	var slack := tip.distance_to(hook_at) * SLACK if state == State.HOLD and not pulling else 0.0
	_sag = lerpf(_sag, slack, 1.0 - exp(-8.0 * delta))
	var from := tip
	for i in ROPE_PARTS:
		var share := (i + 1.0) / ROPE_PARTS
		var to := tip.lerp(hook_at, share) + Vector3.DOWN * _sag * 4.0 * share * (1.0 - share)
		if _sag > 0.01 and i < ROPE_PARTS - 1 and car.track is Track: # слабый трос ложится на землю
			to.y = maxf(to.y, minf(car.track.ground(to.x, to.z) + 0.03, tip.lerp(hook_at, share).y))
		Look.stretch(_rope.get_child(i), from, to)
		from = to
