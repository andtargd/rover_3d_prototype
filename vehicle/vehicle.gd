class_name Vehicle
extends RigidBody3D
## Машина собирается из BuildData. Нос смотрит в -Z, начало координат - центр рамы.

const FRAME_HEIGHT := 0.2
const HUB_Y := -0.08         # высота ступицы относительно рамы на ровном месте
const WHEEL_GAP := 0.03
const WALL := LayoutData.WALL
const GAS_RATE := 2.5        # 1/с, клавиша газа нажимается плавно
const MAX_STEER := 0.6       # рад
const SLIDE_STEER := 0.4     # рад, столько руля доступно, когда зад сорван газом или ручником
const STEER_RATE := 3.0      # рад/с
const TURN_ACCEL := 9.0      # м/с², на скорости руль ограничен таким боковым ускорением
const REVERSE_FORCE := 0.6
const REVERSE_SPEED := 6.0
const COAST_BRAKE := 0.04    # торможение мотором без газа
const HEALTH := 100.0        # прочность у всех сборок одна: масса и тяга их уже различают
const SMOKE_BELOW := 50.0
const WEAK_BELOW := 25.0     # ниже этой прочности мотор тянет слабее
const WEAK_POWER := 0.75
const RACE_BOXES := 4         # груз на маршрутах и в песочнице; в доставке его берут в посёлках

signal broken

# Управление: выставляет main.gd (или тест).
var throttle := 0.0          # -1..1
var steer_input := 0.0       # 1 - вправо
var handbrake := false

var build: BuildData
var cargo: Cargo
var wheels: Array[Wheel] = []
var track: Node
var health := HEALTH
var _race := false           # маршруты и песочница: четыре ящика без ремней
var _steer := 0.0
var _gas := 0.0
var _wheelbase := 1.0
var _engine_at := Vector3.ZERO
var _smoke: CPUParticles3D
var _parts: Array = []       # [масса, позиция, размер] для центра масс и инерции

func setup(build_data: BuildData, track_node: Node) -> void:
	build = build_data
	track = track_node
	_race = track.settlements().is_empty()
	_make_wheels()
	_make_body()
	if build.plough:
		_mount_plough()
	_apply_mass()

func _ready() -> void:
	# Ящики не дети машины, иначе они двигались бы вместе с ней.
	cargo = Cargo.new()
	cargo.top_level = true
	add_child(cargo)
	cargo.setup(self, build, FRAME_HEIGHT / 2.0, RACE_BOXES if _race else build.capacity(), not _race)
	if _race:
		cargo.load_boxes(RACE_BOXES)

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
func rest_height(local_y: float) -> float:
	return local_y - ground_y()

## Земля в координатах машины на ровном месте.
func ground_y() -> float:
	return HUB_Y - build.ride_radius()

## Ширина по внешним краям колёс: от неё зависит, где машина пролезет.
func full_width() -> float:
	var widest := 0.0
	for wheel in build.axle_wheels().slice(1 if build.wheel_count == 3 else 0): # одиночное переднее не в счёт
		widest = maxf(widest, wheel.width)
	return build.frame.width + 2.0 * (widest + WHEEL_GAP)

## Габарит с колёсами в координатах машины.
func hull() -> AABB:
	var x := full_width() / 2.0
	var half := build.frame.length / 2.0
	if _engine_spot().z > half: # мотор висит за рамой
		half = _engine_spot().z + _engine_size() / 2.0
	var nose := front_reach() + (build.plough.depth if build.plough else 0.0)
	return AABB(Vector3(-x, -0.5, -nose), Vector3(x * 2.0, 1.3, nose + half))

## Насколько машина без навески выступает вперёд от центра рамы: рама, колёса или мотор.
func front_reach() -> float:
	var half := build.frame.length / 2.0
	if build.wheel_count == 3:
		return half + build.front_wheel.radius * 2.0 + WHEEL_GAP # переднее колесо вынесено за раму
	var wheels_end := half - build.axle_inset() + build.front_wheel.radius
	return maxf(wheels_end, half + (0.0 if build.drive == BuildData.Axles.REAR else maxf(0.2, _engine_size() / 2.0 - _engine_spot().z - half)))

## Насколько громко работает мотор, 0..1.
func noise() -> float:
	return absf(_gas)

func hurt(damage: float) -> void:
	if health <= 0.0:
		return
	health = maxf(health - damage, 0.0)
	if health < SMOKE_BELOW and not _smoke and DisplayServer.get_name() != "headless":
		_smoke = Dust.smoke()
		_smoke.position = _engine_at + Vector3.UP * 0.4
		add_child(_smoke)
	if _smoke:
		_smoke.color = Color("4a4440").lerp(Color("15110f"), 1.0 - health / SMOKE_BELOW)
	if health <= 0.0:
		broken.emit()

func surface_name() -> String:
	for wheel in wheels:
		if wheel.grounded:
			return wheel.surface.title
	return "в воздухе"

## Поставить на колёса: ground - точка на земле, basis_y - только поворот по курсу.
func place(ground: Vector3, heading: Basis) -> void:
	global_transform = Transform3D(heading, ground + Vector3.UP * (0.1 - ground_y()))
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
	var slip := atan2(absf(linear_velocity.dot(global_basis.x)), absf(speed)) if absf(speed) > 3.0 else 0.0
	var limit := minf(MAX_STEER, atan(_wheelbase * TURN_ACCEL / maxf(speed * speed, 0.1)) + 0.04 + slip)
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
		var share := clampf(force / driven, -wheel.data.max_drive, wheel.data.max_drive) if wheel.driven else 0.0
		wheel.simulate(self, track, delta, share, brake, handbrake and wheel.is_rear, _steer)

	apply_central_force(-linear_velocity * linear_velocity.length() * build.frame.air_drag)

func _rear_loose() -> bool:
	for wheel in wheels:
		if wheel.is_rear and not (wheel.grounded and wheel.sliding):
			return false
	return true

func _make_wheels() -> void:
	var half := build.frame.length / 2.0
	var edge := half - build.axle_inset()
	var types := build.axle_wheels()
	var axles := [-edge, 0.0, edge] if build.wheel_count == 6 else [-edge, edge] # z осей, спереди назад
	if build.wheel_count == 3:
		axles[0] = -half - types[0].radius - WHEEL_GAP
	_wheelbase = axles[-1] - axles[0]

	for i in axles.size():
		var data := types[i]
		# Разные колёса стоят на одной земле, рама при этом ровная.
		var rest_y := ground_y() + data.radius
		var sag := (build.dry_mass() + 150.0) * 9.8 / build.wheel_count / data.stiffness
		var hub_y := rest_y - sag + data.travel
		var x := build.frame.width / 2.0 + data.width / 2.0 + WHEEL_GAP
		var front: bool = i == 0
		var rear: bool = i == axles.size() - 1
		for side in ([0] if front and build.wheel_count == 3 else [-1, 1]):
			var wheel := Wheel.new()
			wheel.position = Vector3(side * x, hub_y, axles[i])
			wheel.is_rear = rear
			wheel.driven = build.drive == BuildData.Axles.ALL or (front if build.drive == BuildData.Axles.FRONT else rear)
			if front:
				wheel.steer_sign = 1.0
			elif rear and build.steering == BuildData.Steering.FRONT_AND_REAR:
				wheel.steer_sign = -1.0
			add_child(wheel)
			wheel.setup(data)
			wheels.append(wheel)
			_parts.append([data.mass, Vector3(wheel.position.x, rest_y, wheel.position.z), Vector3.ONE * data.radius])
			# Верхняя половина колеса упирается в скалы: от неё зависит, где машина пролезет.
			Look.collider(self, Vector3(data.width, data.radius, data.radius * 1.6), wheel.position + Vector3.UP * data.radius / 2.0)
			if front and side == 0:
				Look.box(self, Vector3(0.1, 0.12, data.radius * 2.0 + 0.2), Vector3(0, hub_y + data.radius + 0.06, wheel.position.z + data.radius * 0.6), Color("4a3326"))

func _engine_size() -> float:
	return 0.32 + build.engine.mass / 600.0

## Мотор стоит у ведущей оси, при полном приводе - спереди. Если кузов занял конец рамы, мотор висит за ним.
func _engine_spot() -> Vector3:
	var side := 1.0 if build.drive == BuildData.Axles.REAR else -1.0
	var half := build.frame.length / 2.0
	var size := _engine_size()
	var at := Vector3(0, 0.05, side * (half - 0.1))
	var on_wheel := side < 0.0 and build.wheel_count == 3 # спереди стоит колесо
	if on_wheel:
		at.z += size / 2.0
	if build.layout.movable:
		return at
	var bed := build.layout.bed_length(build.frame, _race) / 2.0 + WALL
	for z in build.layout.beds(build.frame, build.cargo_place, _race):
		if absf(at.z - z) < bed + size / 2.0 - 0.1:
			return Vector3(0, 0.05, 0.0 if on_wheel else side * (half + size / 2.0))
	return at

func _make_body() -> void:
	var frame := build.frame
	var size := Vector3(frame.width, FRAME_HEIGHT, frame.length)
	Look.box(self, size, Vector3.ZERO, frame.color)
	Look.collider(self, size, Vector3.ZERO)
	_parts.append([frame.mass, Vector3(0, 0.1, 0), Vector3(size.x, 0.6, size.z)])

	# Кузов: четыре борта, пол - сама рама.
	var rust := Color("6b3a22")
	var inner := Vector2(Cargo.BED_WIDTH, build.layout.bed_length(frame, _race))
	var beds := build.layout.beds(frame, build.cargo_place, _race)
	var wall := build.layout.wall
	for z in beds:
		var bed := Vector3(0, FRAME_HEIGHT / 2.0, z)
		for side in [-1, 1]:
			_solid(Vector3(WALL, wall, inner.y + WALL * 2), bed + Vector3(side * (inner.x + WALL) / 2.0, wall / 2.0, 0), rust)
			_solid(Vector3(inner.x, wall, WALL), bed + Vector3(0, wall / 2.0, side * (inner.y + WALL) / 2.0), rust)

	# Кабина занимает свободный конец рамы, между двумя кузовами - середину.
	var at_back := build.layout.movable and build.cargo_place == BuildData.CargoPlace.FRONT
	var free := frame.length / 2.0 + (-beds[0] if at_back else beds[0]) - inner.y / 2.0 - WALL
	if build.layout.split:
		free = (beds[1] - inner.y / 2.0 - WALL) * 2.0
	var cab := Vector3(frame.width * 0.75, 0.45, minf(free, 1.0))
	var cab_z := 0.0 if build.layout.split else (frame.length - cab.z) / 2.0 * (1.0 if at_back else -1.0)
	_solid(cab, Vector3(0, 0.1 + cab.y / 2.0, cab_z), frame.color.lightened(0.12))
	Look.box(self, Vector3(cab.x * 0.8, 0.18, cab.z + 0.02), Vector3(0, 0.38, cab_z), Color("20262a"))
	for side in [-1, 1]:
		Look.box(self, Vector3(0.14, 0.12, 0.05), Vector3(side * frame.width * 0.36, 0.05, -frame.length / 2.0 - 0.02), Color("ffe9a8"))

	var engine_side := 1.0 if build.drive == BuildData.Axles.REAR else -1.0
	var engine_size := Vector3.ONE * _engine_size()
	var engine_at := _engine_spot()
	Look.box(self, engine_size, engine_at, Color("55504a"))
	for side in [-1, 1]:
		Look.box(self, Vector3(0.07, 0.4, 0.07), engine_at + Vector3(side * engine_size.x * 0.65, 0.2, engine_side * 0.15), Color("2b2623"))
	_engine_at = engine_at
	_parts.append([build.engine.mass, engine_at, engine_size])
	if build.drive == BuildData.Axles.ALL:
		_parts.append([BuildData.AWD_MASS, Vector3(0, -0.1, 0), Vector3(0.3, 0.2, frame.length)])

func _mount_plough() -> void:
	var nose := -front_reach() - 0.06
	Plough.attach(self, build.plough, nose, ground_y())
	var size := Vector3(full_width(), 0.4, build.plough.depth)
	_parts.append([build.plough.mass, Vector3(0, ground_y() + build.plough.clearance + 0.25, nose - size.z / 2.0), size])

func _solid(size: Vector3, at: Vector3, color: Color) -> void:
	Look.box(self, size, at, color)
	Look.collider(self, size, at)

func _apply_mass() -> void:
	mass = build.dry_mass()
	var center := Vector3.ZERO
	for part in _parts:
		center += part[1] * part[0] / mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = center
	var total := Vector3.ZERO
	for part in _parts:
		var m: float = part[0]
		var s: Vector3 = part[2] * part[2] / 12.0
		var d: Vector3 = (part[1] - center) * (part[1] - center)
		total += m * Vector3(s.y + s.z + d.y + d.z, s.x + s.z + d.x + d.z, s.x + s.y + d.x + d.y)
	inertia = total
