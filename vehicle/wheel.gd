class_name Wheel
extends Node3D
## Колесо на луче: подвеска, сцепление, тяга. Начало узла - ступица при полном сжатии.

const CORNER_STIFFNESS := 8.0 # боковая сила на радиан увода, в долях нагрузки
const RELAXATION := 0.4       # м, на этом пути шина набирает боковую силу
const RAY_LIFT := 0.5         # запас луча вверх, чтобы не провалиться сквозь рельеф
const LOCKED_GRIP := 0.45     # сцепление заблокированного колеса
const SPIN_GRIP := 0.75       # сцепление ведущего колеса, пока мотор его срывает
const DRIVE_SIDE_LOSS := 0.4  # сколько бокового сцепления съедает тяга на пределе: заносит ведущую ось
const ANTI_PITCH := 0.5       # 0 - честные клевки и вставание на дыбы, 1 - без них
const ANTI_ROLL := 0.5        # то же для боковой силы: крен и опрокидывание в повороте
const BRAKE_GRIP := 0.85      # сила тормоза в долях нагрузки
const SINK_RATE := 0.3        # м на метр пути: так быстро колесо проваливается в песок и выбирается из него
const SINK_STILL := 0.03      # м/с: стоячее оседает медленно
const BED_STEP := 0.5         # м: на таком расстоянии меряем наклон дна под песком
const FURROW_STEP := 0.08     # м: чаще след не рисуем
const GRIT_TONE := Color(1.0, 0.8, 0.6) # песчинки темнее и рыжее пыли

var data: WheelData
var travel := 0.25            # подвеска: из крепления оси
var stiffness := 18000.0
var damping := 1700.0
var anti_roll := 0.0
var max_drive := 2100.0      # больше этой тяги колесо не передаёт; у спаренных вдвое
var pair: Wheel             # второе колесо оси, у вилки его нет
var driven := false
var steer_share := 0.0 # доля поворота руля: 1 - целиком, -1 - в обратную сторону, 0 - не рулит
var is_rear := false
var ruts: Ruts              # колея машины, одна на все колёса
var trail := 0              # добавка к номеру следа: у телеги свои
var room := INF             # м, глубже не провалится: машина села бы днищем и повисла на нём

var grounded := false
var load_force := 0.0
var compression := 0.0
var sliding := false
var surface: SurfaceData
var earth: SurfaceData      # что под колесом на самом деле: в своей колее surface - уже колея, а летит и чавкает по-прежнему болото
var deck: Bridge            # мост под колесом
var on_bridge: bool:        # для звука: под колесом железный настил
	get: return deck != null
var sunk := 0.0             # м, на столько колесо сейчас провалилось

var _bristle := Vector2.ZERO # деформация шины в пятне контакта: x - вбок, y - вдоль
var _spin: Node3D
var _wide := 0.2            # ширина всех колёс на ступице
var _dust: CPUParticles3D
var _splash: CPUParticles3D # вместо пыли там, где мокро
var _grit: CPUParticles3D   # к пыли там, где колесо проваливается в песок
var _query := PhysicsRayQueryParameters3D.new()
var _furrow := Vector4(INF, 0, 0, 0) # докуда нарисован след, w - его глубина там
var _before := Vector4(INF, 0, 0, 0) # где колесо было шаг назад: на экране оно едет с опозданием, и след не должен его обгонять

## bare - колеса нет, на оси голая ступица.
func setup(wheel_data: WheelData, axle: AxleData, bare := false) -> void:
	data = wheel_data
	travel = axle.travel
	stiffness = axle.stiffness
	damping = axle.damping
	anti_roll = axle.anti_roll
	max_drive = data.max_drive * axle.drive_factor()
	_query.collision_mask = 1
	_spin = Node3D.new()
	add_child(_spin)
	_wide = data.width * axle.tyres() + Blueprint.TWIN_GAP * (axle.tyres() - 1)
	if bare:
		_add_cylinder(0.11, 0.08, Color("5d5a55"))
		_add_cylinder(0.05, 0.16, Color("8f5a35"))
		return
	for i in axle.tyres(): # спаренные стоят рядом
		_add_cylinder(data.radius, data.width, Color("1d1a18"), (i * 2 - axle.tyres() + 1) * (_wide - data.width) / 2.0)
	_add_cylinder(data.radius * 0.55, _wide + 0.02, Color("8f5a35"))
	# Планка на диске: по ней видно вращение.
	var bar := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(_wide + 0.05, data.radius * 1.5, 0.07)
	box.material = Look.flat(Color("3a2a20"))
	bar.mesh = box
	_spin.add_child(bar)
	if DisplayServer.get_name() != "headless":
		_dust = Dust.make(data)
		add_child(_dust)
		_splash = Dust.splash(data)
		add_child(_splash)
		_grit = Dust.grit(data)
		add_child(_grit)

## Проставка между колесом и бортом: труба с фланцем.
func add_spacer(length: float, color: Color, flange: Color) -> void:
	var inner := -signf(position.x)
	_add_cylinder(0.08, length, color, inner * (_wide + length) / 2.0)
	_add_cylinder(0.15, 0.03, flange, inner * (_wide / 2.0 + 0.025))

func _add_cylinder(radius: float, width: float, color: Color, x := 0.0) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = width
	mesh.radial_segments = 16
	mesh.rings = 1
	mesh.material = Look.flat(color)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.rotation.z = PI / 2
	node.position.x = x
	_spin.add_child(node)

## Где сейчас ступица, в координатах машины.
func hub_point() -> Vector3:
	return position + Vector3.UP * _spin.position.y

## Опустить колесо на землю на этой высоте, в координатах машины.
func rest(ground: float) -> void:
	_spin.position.y = ground + data.radius - position.y

func reset() -> void:
	_bristle = Vector2.ZERO
	sunk = 0.0
	_lift_furrow()

func simulate(body: RigidBody3D, track: Node, dt: float, drive_force: float, brake: float, locked: bool, steer: float) -> void:
	rotation.y = steer * steer_share
	var basis_now := body.global_basis
	var up := basis_now.y
	var hub := body.global_transform * position
	_query.from = hub + up * RAY_LIFT
	_query.to = hub - up * (travel + data.radius)
	var hit := body.get_world_3d().direct_space_state.intersect_ray(_query)

	grounded = not hit.is_empty() and up.dot(hit.normal) > 0.2
	if not grounded:
		compression = move_toward(compression, 0.0, 3.0 * dt)
		load_force = 0.0
		sliding = false
		_bristle = Vector2.ZERO
		sunk = move_toward(sunk, 0.0, dt)
		_lift_furrow()
		_place_visual(drive_force * 0.01 * dt)
		_update_dust(0.0)
		return

	var contact: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	surface = track.surface_at(contact)
	earth = surface
	var soil: bool = hit.collider.is_in_group(Track.SOIL)
	var depth := _depth_at(track, contact) if soil else 0.0
	if depth > 0.0: # стоит на дне, а не на откосе песка: иначе у дороги откос выталкивал бы колесо назад
		var slope := Vector3(_depth_at(track, contact + Vector3.RIGHT * BED_STEP) - _depth_at(track, contact + Vector3.LEFT * BED_STEP), 0.0,
			_depth_at(track, contact + Vector3.BACK * BED_STEP) - _depth_at(track, contact + Vector3.FORWARD * BED_STEP)) / (2.0 * BED_STEP)
		normal = (normal / normal.y + slope).normalized()
	sunk = move_toward(sunk, depth, (body.linear_velocity.length() * SINK_RATE + SINK_STILL) * dt)
	compression = travel + data.radius - (contact - hub).dot(-up) - sunk
	if Ruts.fits(surface) and (ruts.towed or ruts.leads(contact, ruts.way)):
		surface = ruts.ground
	deck = hit.collider as Bridge

	var com := body.global_transform * body.center_of_mass
	var velocity := body.linear_velocity + body.angular_velocity.cross(contact - com)

	# Подвеска: жёсткость × сжатие - демпфер × скорость; за пределом хода - жёсткий отбойник.
	load_force = stiffness * compression - damping * velocity.dot(normal)
	load_force += stiffness * 4.0 * maxf(0.0, compression - travel)
	if pair:
		load_force += anti_roll * (compression - pair.compression)
	load_force = clampf(load_force, 0.0, stiffness * travel * 4.0)

	var forward := (-(basis_now * basis).z).slide(normal).normalized()
	var side := forward.cross(normal)
	var v_long := velocity.dot(forward)
	var v_side := velocity.dot(side)

	var limit := surface.grip * load_force
	if locked:
		limit *= LOCKED_GRIP
	elif sliding and absf(drive_force) > limit * 0.5:
		limit *= SPIN_GRIP
	var force := Vector2.ZERO
	if load_force > 1.0:
		var k := CORNER_STIFFNESS * load_force / RELAXATION
		var c := 1.2 * sqrt(k * load_force / 9.8)
		_bristle.x += v_side * dt
		if not locked:
			_bristle.x /= 1.0 + absf(v_long) / RELAXATION * dt
		var usage := clampf(absf(drive_force) / limit, 0.0, 1.0)
		var side_limit := limit * (1.0 - DRIVE_SIDE_LOSS * usage * usage)
		_bristle.x = clampf(_bristle.x, -side_limit / k, side_limit / k)
		force.x = clampf(-(k * _bristle.x + c * v_side), -side_limit, side_limit)

		var brake_limit := limit if locked else brake * BRAKE_GRIP * load_force
		if brake_limit > 0.0:
			_bristle.y = clampf(_bristle.y + v_long * dt, -brake_limit / k, brake_limit / k)
			force.y = clampf(-(k * _bristle.y + c * v_long), -brake_limit, brake_limit)
		else:
			_bristle.y = 0.0
		if not locked:
			force.y += drive_force
		var drag := surface.rolling_for(data, driven) * load_force * clampf(v_long / 0.5, -1.0, 1.0)
		var digs := surface.is_soft() and not driven
		if not digs:
			force.y -= drag

		# Продольная и боковая силы вместе не превышают μ × нагрузка.
		sliding = force.length() > limit
		if sliding:
			force = force.limit_length(limit)
		if digs: # неведущее колесо толкает песок перед собой: сцепление его не ограничивает
			force.y -= drag

	var arm := contact - body.global_position
	var lift := normal * (com - contact).dot(normal)
	body.apply_force(normal * load_force, arm)
	# Продольная и боковая силы приложены выше пятна контакта, ближе к центру масс.
	body.apply_force(side * force.x, arm + lift * ANTI_ROLL)
	body.apply_force(forward * force.y, arm + lift * ANTI_PITCH)
	if track is Track and track.furrows and soil and sunk > 0.005:
		_draw_furrow(track.furrows, contact, forward)
	else:
		_lift_furrow()
	_place_visual(0.0 if locked else v_long * dt)
	_update_dust(velocity.length() + (4.0 if sliding and velocity.length() > 1.0 else 0.0))

## На сколько колесо провалилось бы в этой точке, если земля там та же, м.
func _depth_at(track: Node, at: Vector3) -> float:
	var size := data.size_class()
	return minf(track.sink_at(at, surface, size) if track is Track else surface.sink[size], room)

## Продолжить след до того места, где колесо было шаг назад.
func _draw_furrow(furrows: Furrows, contact: Vector3, forward: Vector3) -> void:
	var to := _before
	_before = Vector4(contact.x, contact.y, contact.z, sunk)
	if to.x == INF:
		return
	if _furrow.x == INF:
		_furrow = to
		return
	var a := Vector3(_furrow.x, _furrow.y, _furrow.z)
	var b := Vector3(to.x, to.y, to.z)
	if a.distance_to(b) < FURROW_STEP:
		return
	# Боком колесо пашет полосу шире: на длину той части, что в песке.
	var along := absf(a.direction_to(b).dot(forward))
	var length := 2.0 * sqrt(maxf(sunk * (2.0 * data.radius - sunk), 0.0))
	furrows.press(a, b, _wide * along + length * sqrt(maxf(1.0 - along * along, 0.0)), _furrow.w, to.w, earth, get_index() + trail)
	_furrow = to

func _lift_furrow() -> void:
	_furrow.x = INF
	_before.x = INF

func _place_visual(distance: float) -> void:
	_spin.position.y = -travel + minf(compression, travel + 0.05)
	_spin.rotate_x(-distance / data.radius)

func _update_dust(speed: float) -> void:
	if not _dust:
		return
	var wet := earth != null and earth.wet
	_dust.emitting = speed > 2.5 and not wet
	_splash.emitting = speed > 2.0 and wet
	_grit.emitting = speed > 2.0 and sunk > 0.02 and not wet
	for spray: CPUParticles3D in [_dust, _splash, _grit]:
		if spray.emitting:
			spray.position.y = _spin.position.y - data.radius * 0.8
			spray.speed_scale = clampf(speed / 8.0, 0.6, 1.4)
			spray.color = earth.dust * GRIT_TONE if spray == _grit else earth.dust
