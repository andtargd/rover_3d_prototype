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
	Chassis.build(self)
	if build.plough:
		Plough.attach(self)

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
	for wheel in wheels:
		wheel.reset()
	reset_physics_interpolation()
	cargo.place()

func _physics_process(delta: float) -> void:
	if health <= 0.0:
		throttle = 0.0 # мотор заглох, руль и ручник работают
	var speed := linear_velocity.dot(-global_basis.z)
	# Предел руля отсчитывается от направления движения: в заносе можно и доворачивать, и ловить машину.
	# Мерится в точке поворота: там в обычном повороте бокового движения нет.
	var pivot := Vector3(0, 0, plan.turn_z) - center_of_mass
	var sideways := linear_velocity.dot(global_basis.x) + (angular_velocity.cross(global_basis * pivot)).dot(global_basis.x)
	var slip := maxf(atan2(absf(sideways), absf(speed)) - TYRE_SLIP, 0.0) if absf(speed) > 3.0 else 0.0
	var limit := minf(MAX_STEER, atan(plan.turn_base * build.frame.turn_accel / maxf(speed * speed, 0.1)) + 0.02 + slip)
	if _rear_loose():
		limit = maxf(limit, SLIDE_STEER)
	_steer = move_toward(_steer, -steer_input * limit, STEER_RATE * delta)

	# Газ против движения - это тормоз.
	_gas = move_toward(_gas, throttle, GAS_RATE * delta) if throttle * _gas >= 0.0 else 0.0
	var braking := throttle != 0.0 and speed * throttle < -0.7
	var brake := absf(throttle) if braking else (COAST_BRAKE if throttle == 0.0 else 0.0)
	var force := 0.0
	if not braking:
		force = _gas * minf(build.engine.max_force, build.engine.power / maxf(absf(speed), 0.1))
		if health < WEAK_BELOW:
			force *= WEAK_POWER
		if throttle < 0.0:
			force *= REVERSE_FORCE * clampf(REVERSE_SPEED + speed, 0.0, 1.0)
	var driven := 0
	for wheel in wheels:
		driven += int(wheel.driven)
	for wheel in wheels:
		var share := clampf(force / driven, -wheel.max_drive, wheel.max_drive) if wheel.driven else 0.0
		wheel.simulate(self, track, delta, share, brake, handbrake and wheel.is_rear, _steer)

	apply_central_force(-linear_velocity * linear_velocity.length() * build.frame.air_drag)
	apply_torque(-global_basis.z * clampf(global_basis.x.y * 4.0, -1.0, 1.0) * build.frame.balance)
	_move_links()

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
