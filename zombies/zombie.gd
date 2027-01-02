class_name Zombie
extends Node3D
## Зомби без физического тела: сам держится на рельефе и обходит скалы, а машину толкает импульсами.
## Начало узла - ступни, лицо в -Z.

enum State { STAND, NOTICE, RUN, HANG, FALL, DEAD, CARRIED }

const RADIUS := 0.35
const CHEST := Vector3(0, 0.9, 0)
const EYES := Vector3(0, 1.6, 0)
const FAR := 90.0            # м, дальше от машины стоящий зомби не считается
const CHASE_RANGE := 70.0    # м, дальше погоня прекращается
const HOP_TIME := 0.25       # с, прыжок на борт
const FALL_GRACE := 0.7      # с, только что сбитого машина не давит
const DRAG_SPEED := 3.0      # м/с, с этой скорости ноги тормозят в полную силу
const SPILL_SPEED := 1.0     # м/с назад: из ковша вываливаются
const UNSTICK_SPEED := 2.5   # м/с назад: тела слетают с шипов
const CLIMB_TIME := 3.0      # с, за столько вылезает из ковша, если машина стоит
const THINK := 0.1           # с между решениями
const STEP := 0.29           # с между шагами на бегу: столько же, сколько у ног в _pose
const NEAR_EAR := 14.0       # м, дальше шагов не слышно
const IDLE_EAR := 35.0       # м, дальше не слышно хрипа стоящих
const CART_NEAR := 2.5       # м от оси телеги, дальше она зомби не достанет
const WAYS := [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.2, -2.2] # рад, куда свернуть перед скалой

var state := State.STAND
var data: ZombieData
var crumbled := false
var velocity := Vector3.ZERO

var _horde: Horde
var _clock := 0.0            # с в текущем состоянии
var _phase := 0.0
var _think := 0.0
var _unseen := 0.0
var _way := Vector3.ZERO
var _side := 1.0             # в какую сторону обходит
var _slot := -1
var _hop_from := Vector3.ZERO
var _strike := 0.0
var _grip := 1.0
var _shake := 0.0
var _impaled := false        # мёртвое тело на шипах
var _climb := 0.0
var _last_pull := Vector3.ZERO
var _voice := 0.0            # с до следующего рыка
var _step := 0.0
var _grounded := true
var _ray := PhysicsRayQueryParameters3D.new()

var _body: Node3D
var _head: Node3D
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _eyes: MeshInstance3D

static var _boxes := {}      # общие меши: цвет и размер -> BoxMesh

func setup(horde: Horde, zombie_data: ZombieData, number: int) -> void:
	_horde = horde
	data = zombie_data
	_phase = number * 1.7
	_voice = randf_range(1.0, 8.0)
	_think = THINK * (number % 5) / 5.0 # думают не все в один кадр
	_side = 1.0 if number % 2 else -1.0
	_make_body(number)

func tick(delta: float) -> void:
	_clock += delta
	_think -= delta
	_voice -= delta
	var car := _horde.vehicle
	var far := global_position.distance_to(car.global_position)
	match state:
		State.STAND:
			if far > FAR:
				return
			if _voice <= 0.0:
				_voice = randf_range(5.0, 11.0)
				if far < IDLE_EAR:
					Sound.at("zombie/idle", self)
			if _think <= 0.0:
				_think = THINK * 2.0
				if _hears(far) or (far < data.sight and _in_front() and _clear_view()):
					notice()
					_horde.wake_around(self)
			_touch()
		State.NOTICE:
			_turn_to(car.global_position - global_position, delta * 5.0)
			if _clock > data.notice_time:
				_enter(State.RUN)
				_unseen = 0.0
			_touch()
		State.RUN:
			_growl(far, delta)
			_run(far, delta)
			_touch()
		State.HANG:
			_hang(delta)
		State.FALL:
			_tumble(delta)
			if _clock > FALL_GRACE:
				_touch()
			if state == State.FALL and _clock > data.down_time and _grounded:
				_enter(State.RUN)
				_unseen = 0.0
		State.CARRIED:
			_ride(delta)
		State.DEAD:
			_tumble(delta)
			if _clock >= 1.6 and _clock - delta < 1.6:
				Sound.at("zombie/crumble", self)
			crumbled = _clock > 3.0
	_pose(delta)

## Рык и топот погони.
func _growl(far: float, delta: float) -> void:
	if _voice <= 0.0:
		_voice = randf_range(1.0, 3.0)
		Sound.at("zombie/chase", self)
	_step -= delta
	if _step <= 0.0 and far < NEAR_EAR and _grounded:
		_step = STEP
		Sound.at("zombie/step", self)

func notice() -> void:
	Sound.at("zombie/notice", self)
	_voice = 1.2
	_enter(State.NOTICE)
	_eyes.mesh = _box(_eyes.mesh.size, Color("ffb03a"), true)

func _enter(next: State) -> void:
	state = next
	_clock = 0.0

# Чувства

func _hears(far: float) -> bool:
	return far < lerpf(data.hearing_quiet, data.hearing_loud, _horde.vehicle.noise())

func _in_front() -> bool:
	var way := _horde.vehicle.global_position - global_position
	return rad_to_deg((-global_basis.z).angle_to(Vector3(way.x, 0, way.z))) < data.sight_angle / 2.0

func _clear_view() -> bool:
	return _cast(global_position + EYES, _horde.vehicle.global_position + Vector3.UP * 0.5).is_empty()

func _cast(from: Vector3, to: Vector3, mask := 1) -> Dictionary:
	_ray.collision_mask = mask
	_ray.from = from
	_ray.to = to
	return get_world_3d().direct_space_state.intersect_ray(_ray)

# Погоня

func _run(far: float, delta: float) -> void:
	if _think <= 0.0:
		_think = THINK
		_unseen = 0.0 if far < CHASE_RANGE and (_hears(far) or _clear_view()) else _unseen + THINK
		if _unseen > data.give_up:
			_enter(State.STAND)
			_eyes.mesh = _box(_eyes.mesh.size, Color("1a1210"))
			velocity = Vector3.ZERO
			return
		_way = _choose_way()
	var flat := Vector3(velocity.x, 0, velocity.z).move_toward(_way * data.speed, 12.0 * delta)
	velocity = Vector3(flat.x, velocity.y, flat.z)
	_turn_to(_way, delta * 8.0)
	_move(delta)

func _choose_way() -> Vector3:
	var way := _horde.vehicle.global_position - global_position
	way.y = 0.0
	var reach := minf(way.length(), 2.4)
	way = way.normalized()
	for angle: float in WAYS:
		var trial := way.rotated(Vector3.UP, angle * _side)
		if _is_open(trial, reach):
			if angle < 0.0:
				_side = -_side # дальше обходить с этой же стороны
			return _spread(trial)
	return -way

func _is_open(way: Vector3, reach: float) -> bool:
	var edge := way.cross(Vector3.UP) * RADIUS
	for shift: Vector3 in [edge, -edge]:
		var from := global_position + Vector3.UP * 0.7 + shift
		var hit := _cast(from, from + way * reach, 1 | 8) # 8 - телега: её обходят, как скалу
		if hit and hit.normal.y < 0.5: # пологий склон - не преграда
			return false
	return true

## Не слипаться с соседями.
func _spread(way: Vector3) -> Vector3:
	for other in _horde.zombies:
		if other != self and other.state == State.RUN:
			var gap := global_position - other.global_position
			gap.y = 0.0
			if gap.length() < 1.0:
				way += gap.normalized() * (1.0 - gap.length())
	return way.normalized()

func _move(delta: float) -> void:
	var before := global_position
	velocity.y -= 9.8 * delta
	var next := before + velocity * delta
	var hit := _cast(Vector3(next.x, before.y + 1.0, next.z), Vector3(next.x, minf(next.y, before.y) - 0.3, next.z))
	_grounded = not hit.is_empty() and (velocity.y <= 0.0 or hit.position.y > next.y)
	if _grounded:
		if hit.position.y - before.y > 0.7 and hit.normal.y < 0.5:
			next = before
		else:
			next.y = hit.position.y
		velocity.y = 0.0
	var floor_y := _horde.track.ground(next.x, next.z)
	if next.y < floor_y - 0.5:
		next.y = floor_y # страховка: под рельеф не проваливаться
		velocity.y = 0.0
		_grounded = true
	global_position = next

func _tumble(delta: float) -> void:
	_move(delta)
	if _grounded:
		velocity = velocity.move_toward(Vector3.ZERO, 9.0 * delta)

func _turn_to(way: Vector3, weight: float) -> void:
	if Vector2(way.x, way.z).length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-way.x, -way.z), minf(weight, 1.0))

# Столкновение

## Скорость точки машины.
func _pull(car: Vehicle, at: Vector3) -> Vector3:
	return car.linear_velocity + car.angular_velocity.cross(at - car.to_global(car.center_of_mass))

func _touch() -> void:
	_touch_car()
	for cart in _horde.carts:
		if not (upright() or state == State.FALL):
			return # уцепился за машину, в навеске или погиб
		if cart.visible and global_position.distance_to(cart.global_position) < CART_NEAR:
			_touch_cart(cart)

## Телега сбивает так же, как машина, но прочности это не стоит, и уцепиться за неё нельзя.
func _touch_cart(cart: Node3D) -> void:
	var at := global_position + CHEST
	var box: AABB = cart.hull()
	var local := cart.to_local(at)
	var out := local - local.clamp(box.position, box.end)
	var depth := RADIUS - out.length()
	if depth <= 0.0:
		return
	var pull: Vector3 = cart.speed_at(at)
	var flat := Vector3(pull.x, 0, pull.z)
	var normal := cart.global_basis * out
	if out.length() < 0.001: # уже внутри: телега наехала быстрее, чем за шаг, или её сюда поставили
		normal = flat if flat.length() > data.grab_speed else global_position - cart.global_position
		depth = 0.3
	normal.y = 0.0
	if normal.length() < 0.001:
		return
	normal = normal.normalized()
	if state == State.FALL:
		if pull.length() > data.grab_speed:
			die(pull * 0.3)
		return
	var closing := pull.dot(normal)
	if closing <= data.grab_speed:
		global_position += normal * depth
		return
	var arm := at - cart.global_position
	arm.y = (cart.to_global(cart.center_of_mass) - cart.global_position).y # толчок не опрокидывает
	cart.apply_impulse(-normal * data.mass * cart.mass / (data.mass + cart.mass) * closing, arm)
	var aside := cart.global_basis.x * signf(local.x) * 2.0
	var flight := pull + normal * 1.5 + aside + Vector3.UP * 2.5
	if closing >= data.kill_speed:
		die(flight)
	else:
		hooked(flight)

func _touch_car() -> void:
	var car := _horde.vehicle
	var local := car.to_local(global_position + CHEST)
	var hull := _horde.hull
	if local.y < -1.2 or local.y > 1.7:
		return
	var out := Vector2(local.x - clampf(local.x, hull.position.x, hull.end.x), local.z - clampf(local.z, hull.position.z, hull.end.z))
	var depth := RADIUS - out.length()
	if depth <= 0.0:
		return
	if out.length() < 0.001: # уже внутри габарита: наружу через ближайший борт
		var gaps := [local.x - hull.position.x, hull.end.x - local.x, local.z - hull.position.z, hull.end.z - local.z]
		var nearest: int = gaps.find(gaps.min())
		out = [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][nearest]
		depth += gaps[nearest]
	var blade := local.z < _horde.front + 0.1 and absf(local.x) < hull.end.x + 0.1 # удар пришёлся в навеску
	if blade:
		out = Vector2.UP
		depth = local.z - hull.position.z + RADIUS
	var normal := car.global_basis * Vector3(out.x, 0, out.y)
	normal.y = 0.0
	normal = normal.normalized()
	var pull := _pull(car, global_position + CHEST)
	if blade and pull.dot(normal) > data.grab_speed and _bladed(car, normal, pull):
		return
	if state == State.FALL:
		if pull.length() > data.grab_speed:
			die(pull * 0.3)
		return
	var closing := pull.dot(normal) # считается только ход машины: сам об неё зомби не разбивается
	if closing > data.grab_speed:
		_rammed(car, normal, closing, pull)
	elif minf(pull.length(), (pull - velocity).length()) < data.grab_speed and car.global_basis.y.y > 0.5 and _grab():
		return
	else:
		global_position += normal * depth

## Неупругий удар: машина теряет столько же импульса, сколько получает зомби.
func _rammed(car: Vehicle, normal: Vector3, closing: float, pull: Vector3) -> void:
	_push_back(car, normal, closing)
	var aside := car.global_basis.x * signf(car.to_local(global_position).x) * 2.0 # с дороги, а не под колёса
	var flight := pull + normal * 1.5 + aside + Vector3.UP * 2.5
	if closing >= data.kill_speed:
		car.hurt(data.ram_damage)
		die(flight)
	else:
		Sound.at("zombie/hit", self)
		fall(flight)

func _push_back(car: Vehicle, normal: Vector3, closing: float) -> void:
	var weight := car.total_mass()
	var impulse := data.mass * weight / (data.mass + weight) * closing
	var arm := global_position - car.global_position
	arm.y = (car.to_global(car.center_of_mass) - car.global_position).y # без клевка носом
	car.apply_impulse(-normal * impulse, arm)

## Удар навеской. false - она не сработала, считать обычным тараном.
func _bladed(car: Vehicle, normal: Vector3, pull: Vector3) -> bool:
	var plough := car.build.plough
	var closing := pull.dot(normal)
	match plough.kind:
		PloughData.Kind.WEDGE:
			var x := car.to_local(global_position).x
			var side := signf(x) if absf(x) > 0.05 else _side
			_push_back(car, normal, closing * plough.shock)
			Sound.at("plough/wedge", self)
			var flight := pull * 0.4 + car.global_basis.x * side * (4.0 + closing * 0.4) + Vector3.UP * 2.5
			if closing >= plough.kill_speed:
				die(flight)
			else:
				fall(flight)
			return true
		PloughData.Kind.SPIKES:
			if closing < plough.kill_speed or not _horde.has_room():
				return false
			_push_back(car, normal, closing * plough.shock)
			Sound.at("plough/spikes", self)
			_board(true)
			_horde.killed += 1
			return true
		PloughData.Kind.SCOOP:
			_push_back(car, normal, closing * plough.shock)
			if _horde.has_room():
				Sound.at("plough/scoop", self)
				_board(false)
			elif closing >= plough.kill_speed:
				die(pull + normal * 1.5 + Vector3.UP * 2.5)
			else:
				Sound.at("zombie/hit", self)
				fall(pull + normal * 1.5 + Vector3.UP * 2.5)
			return true
	return false

# В навеске

func _board(impaled: bool) -> void:
	_let_go()
	_impaled = impaled
	_climb = 0.0
	_eyes.mesh = _box(_eyes.mesh.size, Color("1a1210") if impaled else Color("ffb03a"), not impaled)
	_horde.carried.append(self)
	_hop_from = _horde.vehicle.to_local(global_position)
	_enter(State.CARRIED)

func _ride(delta: float) -> void:
	var car := _horde.vehicle
	var place := _hop_from.lerp(_horde.carry_place(_horde.carried.find(self)), minf(_clock / 0.12, 1.0))
	global_transform = car.global_transform.orthonormalized() * Transform3D(Basis(Vector3.UP, PI), place)
	car.apply_force(Vector3.DOWN * data.mass * 9.8, global_position - car.global_position)
	var pull := _pull(car, global_position)
	var ahead := car.linear_velocity.dot(-car.global_basis.z)
	_climb = _climb + delta if absf(ahead) < 1.0 else 0.0
	if ahead < -(UNSTICK_SPEED if _impaled else SPILL_SPEED) or car.global_basis.y.y < 0.3 or (not _impaled and _climb > CLIMB_TIME):
		if _impaled:
			Sound.at("plough/spikes_clear", self)
		drop(pull * 0.5 - car.global_basis.z * 1.5 + Vector3.UP * 1.5)

## Слететь с навески: живой встанет, тело рассыплется.
func drop(flight: Vector3) -> void:
	_let_go()
	velocity = flight
	_enter(State.DEAD if _impaled else State.FALL)

func fall(flight: Vector3) -> void:
	_let_go()
	if state == State.STAND:
		_eyes.mesh = _box(_eyes.mesh.size, Color("ffb03a"), true)
	velocity = flight
	_enter(State.FALL)

## На ногах и не на машине: таких сбивает крюк.
func upright() -> bool:
	return state in [State.STAND, State.NOTICE, State.RUN]

## Сбит крюком или телегой: через down_time встанет.
func hooked(flight: Vector3) -> void:
	Sound.at("zombie/hit", self)
	fall(flight)

func die(flight: Vector3) -> void:
	Sound.at("zombie/kill", self)
	_let_go()
	velocity = flight
	_eyes.mesh = _box(_eyes.mesh.size, Color("1a1210"))
	_enter(State.DEAD)
	_horde.killed += 1

# На машине

func _grab() -> bool:
	_slot = _horde.take_slot(self)
	if _slot < 0:
		return false
	if state == State.STAND:
		notice()
		_horde.wake_around(self)
	Sound.at("zombie/grab", self)
	_enter(State.HANG)
	_hop_from = _horde.vehicle.to_local(global_position)
	_strike = 0.0
	_grip = 1.0
	_shake = 0.0
	_last_pull = _pull(_horde.vehicle, global_position)
	return true

func _let_go() -> void:
	if _slot >= 0 or state == State.CARRIED:
		_horde.free_slot(_slot)
		_horde.carried.erase(self)
		_slot = -1
		var ahead := -global_basis.z
		global_basis = Basis(Vector3.UP, atan2(-ahead.x, -ahead.z)) # наклон был от машины

func _hang(delta: float) -> void:
	var car := _horde.vehicle
	var out: Vector3 = _horde.slots[_slot][1]
	var local := _hop_from.lerp(_horde.slots[_slot][0], minf(_clock / HOP_TIME, 1.0))
	var facing := Basis(Vector3.UP, atan2(out.x, out.z))
	global_transform = car.global_transform.orthonormalized() * Transform3D(facing, local)

	var pull := _pull(car, global_position)
	var flat := Vector3(pull.x, 0, pull.z)
	car.apply_force(Vector3.DOWN * data.mass * 9.8, global_position - car.global_position)
	car.apply_central_force(-flat.limit_length(DRAG_SPEED) / DRAG_SPEED * data.drag)

	# Стряхивают рывки вбок, вдоль - вдвое слабее, кочки не в счёт.
	var jerk := (flat - Vector3(_last_pull.x, 0, _last_pull.z)) / delta
	_last_pull = pull
	var ahead := Vector3(-car.global_basis.z.x, 0, -car.global_basis.z.z).normalized()
	jerk -= ahead * jerk.dot(ahead) * 0.5
	_shake = lerpf(_shake, jerk.length(), 0.15)
	_grip = minf(_grip + delta * 0.3, 1.0) if _shake < data.shake_accel else _grip - (_shake - data.shake_accel) / 4.0 * delta
	if _grip <= 0.0 or car.global_basis.y.y < 0.3:
		_thrown(pull)
		return
	if _think <= 0.0:
		_think = THINK
		if _squeezed():
			if flat.length() > 2.0:
				die(pull * 0.3)
			else:
				_thrown(pull)
			return
	_strike += delta * (0.5 if car.build.bay.open and car.cargo.count() > 0 and car.cargo.hard_to_reach() else 1.0)
	if _strike > data.strike_time:
		_strike = 0.0
		if car.build.bay.open and car.cargo.throw_out(global_position, car.global_basis * out):
			Sound.at("zombie/throw_box", self)
		else:
			Sound.at("zombie/strike", self)
			car.hurt(data.strike_damage)

func _thrown(pull: Vector3) -> void:
	var out: Vector3 = _horde.vehicle.global_basis * _horde.slots[_slot][1]
	var flight := pull + out * 1.5 + Vector3.UP
	Sound.at("zombie/shake_off", self)
	if pull.length() > data.kill_speed:
		die(flight)
	else:
		fall(flight)

## Зажат между бортом и скалой.
func _squeezed() -> bool:
	var ball := SphereShape3D.new()
	ball.radius = 0.2
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = ball
	query.collision_mask = 1
	query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3.UP * 1.1)
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 4):
		if hit.collider is Rock or hit.collider is Debris:
			return true
	return false

# Вид

func _pose(delta: float) -> void:
	_phase += delta
	var lying := state == State.FALL or state == State.DEAD
	if lying and state == State.FALL and _clock > data.down_time - 0.4:
		lying = false # встаёт
	var lean := PI / 2.0 if lying else (-0.5 if state == State.CARRIED else 0.0) # в навеске повис грудью вперёд
	_body.rotation.x = lerpf(_body.rotation.x, lean, 1.0 - exp(-9.0 * delta))
	_body.position.y = 0.18 * maxf(sin(_body.rotation.x), 0.0)
	var swing := 0.0
	var reach := 0.0
	match state:
		State.STAND:
			_body.rotation.z = sin(_phase * 1.1) * 0.05
			_head.rotation.x = -0.45 # голова опущена
		State.NOTICE:
			_head.rotation.x = 0.1
		State.RUN:
			swing = sin(_phase * 11.0) * 0.8
			reach = 1.4
			_body.rotation.z = sin(_phase * 11.0) * 0.06
		State.HANG:
			reach = 1.9 + sin(_phase * 9.0) * 0.3
			swing = sin(_phase * 5.0) * 0.25
		State.CARRIED:
			reach = 0.6 if _impaled else 2.0 + sin(_phase * 12.0) * 0.6
			swing = 0.0 if _impaled else sin(_phase * 8.0) * 0.4
	for i in 2:
		var side := 1.0 if i else -1.0
		_legs[i].rotation.x = swing * side
		_arms[i].rotation.x = lerpf(_arms[i].rotation.x, reach + swing * side * 0.15, 0.2)
	if state == State.DEAD and _clock > 1.6:
		_body.scale = Vector3.ONE * maxf(0.02, 1.0 - (_clock - 1.6) / 1.2) # рассыпается в песок

func _make_body(number: int) -> void:
	var skin := [Color("7f7350"), Color("8a6f52"), Color("6d6a4c")][number % 3] as Color
	var rags := [Color("4a3a30"), Color("5b3b2a"), Color("3d3a35")][number / 3 % 3] as Color
	_body = Node3D.new()
	add_child(_body)
	_part(_body, Vector3(0.42, 0.62, 0.24), Vector3(0, 1.12, 0), rags)
	_head = Node3D.new()
	_head.position = Vector3(0, 1.45, 0)
	_body.add_child(_head)
	_part(_head, Vector3(0.24, 0.3, 0.26), Vector3(0, 0.17, 0), skin)
	_eyes = _part(_head, Vector3(0.18, 0.05, 0.02), Vector3(0, 0.2, -0.135), Color("1a1210"))
	for side in [-1.0, 1.0]:
		_legs.append(_limb(Vector3(side * 0.12, 0.82, 0), Vector3(0.15, 0.82, 0.17), rags.darkened(0.2)))
		_arms.append(_limb(Vector3(side * 0.27, 1.38, 0), Vector3(0.1, 0.72, 0.11), skin))

func _limb(at: Vector3, size: Vector3, color: Color) -> Node3D:
	var joint := Node3D.new()
	joint.position = at
	_body.add_child(joint)
	_part(joint, size, Vector3(0, -size.y / 2.0, 0), color)
	return joint

func _part(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var view := MeshInstance3D.new()
	view.mesh = _box(size, color)
	view.position = at
	view.visibility_range_end = 130.0
	parent.add_child(view)
	return view

static func _box(size: Vector3, color: Color, lit := false) -> BoxMesh:
	var key := [size, color, lit]
	if not _boxes.has(key):
		var mesh := BoxMesh.new()
		mesh.size = size
		var material := Look.flat(color)
		if lit:
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.material = material
		_boxes[key] = mesh
	return _boxes[key]
