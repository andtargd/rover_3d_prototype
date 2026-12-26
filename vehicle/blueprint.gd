class_name Blueprint
extends RefCounted
## Чертёж сборки: где стоит каждая деталь, сколько машина весит, где у неё центр масс и как она поворачивает.
## По нему собирается машина (vehicle.gd) и судит мастер в гараже (garage/master.gd), поэтому они не расходятся.
## Координаты машины: нос в минус z, y считается от середины базы чуть выше ступиц.

const SPACER := 0.04         # м от борта до колеса, которое не вошло в арку
const RACE_BOXES := 4        # с таким грузом рама с родным мотором стоит ровно
const BOX_MASS := 37.5

var build: BuildData
var frame: FrameData
var wheels: Array[WheelData] # по осям спереди назад
var axle_z: Array[float] = []
var ride := 0.0              # средний радиус колёс: от него высота машины; маленькие колёса опущены ниже
var ground := 0.0            # y земли на ровном месте
var width := 0.0
var reach := 0.0             # насколько машина без навески выступает вперёд и назад от начала координат
var back := 0.0
var engine_point := Vector3.ZERO
var lift := 0.0              # на сколько мотор поднял платформу с грузом
var bed := 0.0               # y пола отсека
var steer_shares: Array[float] = [] # доля поворота руля: 1 - целиком, -1 - в обратную сторону, 0 - не рулит
var turn_z := 0.0            # вокруг этой точки машина поворачивает
var turn_base := 1.0         # от неё до самой дальней рулевой оси
var parts: Array = []        # [масса, позиция, размер]
var mass := 0.0
var center := Vector3.ZERO
var _slots: Array[Vector2] = []
var _droop := Vector2.ZERO

func _init(data: BuildData) -> void:
	build = data
	frame = data.frame
	wheels = data.axle_wheels()
	ride = wheels.reduce(func(sum, wheel): return sum + wheel.radius, 0.0) / wheels.size()
	ground = FrameData.HUB_Y - ride
	width = frame.width
	for i in wheels.size():
		var axle := frame.axles[i]
		# Вилке под большое колесо удлиняют перья вперёд, иначе оно упрётся в передок.
		axle_z.append(axle.z - (maxf(wheels[i].radius - axle.arch, 0.0) if axle.kind == AxleData.Kind.FORK else 0.0))
		width = maxf(width, (wheel_x(i) + wheels[i].width / 2.0) * 2.0)
	reach = maxf(-frame.nose, wheels[0].radius - axle_z[0])
	back = maxf(frame.tail, wheels[-1].radius + axle_z[-1])
	_slots = frame.slots()
	_place_engine()
	_plan_steering()
	_list_parts()
	for part in parts:
		mass += part[0]
	for part in parts:
		center += part[1] * part[0] / mass
	_droop = _press(mass, center.z) - _press(mass - build.engine.mass + frame.own_engine.mass,
		(mass * center.z + (frame.own_engine.mass - build.engine.mass) * engine_point.z) / (mass - build.engine.mass + frame.own_engine.mass))

## Не вошло в арку: стоит снаружи на проставках или в удлинённой вилке.
func sticks_out(axle: int) -> bool:
	return wheels[axle].radius > frame.axles[axle].arch + 0.001

## Расстояние от середины машины до колеса; у вилки колесо одно.
func wheel_x(axle: int) -> float:
	if frame.axles[axle].kind == AxleData.Kind.FORK:
		return 0.0
	return frame.width / 2.0 + (SPACER + wheels[axle].width / 2.0 if sticks_out(axle) else -wheels[axle].width / 2.0)

func wheel_places(axle: int) -> Array:
	return [0.0] if frame.axles[axle].kind == AxleData.Kind.FORK else [-wheel_x(axle), wheel_x(axle)]

## На сколько мотор больше своего места (плюс) или меньше (минус), м.
func engine_excess() -> float:
	return build.engine.size() - frame.own_engine.size()

func driven(axle: int) -> bool:
	return build.axles_of("drive") & axle_bit(axle) != 0

func axle_bit(axle: int) -> int:
	return BuildData.Axle.FRONT if axle == 0 else (BuildData.Axle.REAR if axle == wheels.size() - 1 else BuildData.Axle.MIDDLE)

## Просвет под навеской. Чем дальше она от передних колёс, тем выше поднята, иначе нос утыкается в подножие склона.
func plough_clearance() -> float:
	return maxf(build.plough.clearance, (axle_z[0] - plough_z() + build.plough.depth) * 0.3)

func plough_z() -> float:
	return -reach - 0.06

## Место ящика по порядку: снизу вверх, от середины отсека к краям.
func slot(index: int) -> Vector3:
	var at := _slots[index % _slots.size()]
	@warning_ignore("integer_division")
	var tier := index / _slots.size()
	return Vector3(at.x, bed + Cargo.BOX_HEIGHT / 2.0 + 0.005 + (Cargo.BOX_HEIGHT + 0.005) * tier, at.y)

## Центр масс с этим числом ящиков.
func loaded_center(boxes: int) -> Vector3:
	var sum := center * mass
	for i in boxes:
		sum += slot(i) * BOX_MASS
	return sum / (mass + BOX_MASS * boxes)

## Насколько машина просела в этом месте от чужого мотора, м; минус - приподнялась. Подвеска настроена под родной.
func droop(z: float) -> float:
	return _droop.x + _droop.y * z

## Просвет под рамой.
func clearance() -> float:
	return frame.clearance + ride - frame.design_radius - maxf(droop(axle_z[0]), droop(axle_z[-1]))

## Крепление рессор каждой оси выше ступицы: родная сборка с RACE_BOXES ящиками стоит ровно.
func tuned_sag(axle: int) -> float:
	var line := _press(mass, center.z) - _droop
	return line.x + line.y * axle_z[axle]

## Сколько давит на землю каждая ось, Н: сила weight приложена в точке z. Оторванная ось не держит ничего.
func axle_loads(weight: float, z: float) -> Array[float]:
	var list: Array[float] = []
	var line := _solve(weight, z)
	for i in wheels.size():
		list.append(maxf((line.x + line.y * axle_z[i]) * frame.axles[i].stiffness * frame.axles[i].wheel_count(), 0.0))
	return list

func _press(dry: float, z: float) -> Vector2:
	var cargo := BOX_MASS * RACE_BOXES
	return _solve((dry + cargo) * 9.8, (dry * z + cargo * frame.bed_z) / (dry + cargo))

## Просадка вдоль машины - прямая a + b * z; силы осей уравновешивают вес и его момент.
func _solve(weight: float, z: float) -> Vector2:
	var sum := Vector3.ZERO
	for i in wheels.size():
		sum += frame.axles[i].stiffness * frame.axles[i].wheel_count() * Vector3(1.0, axle_z[i], axle_z[i] * axle_z[i])
	var b := weight * (z * sum.x - sum.y) / (sum.x * sum.z - sum.y * sum.y)
	return Vector2((weight - b * sum.y) / sum.x, b)

## Мотор стоит на дне своего места. Большой торчит вверх, а если сверху платформа - поднимает её.
func _place_engine() -> void:
	var at := frame.engine_at
	engine_point = Vector3(at.x, frame.level(at.y) + engine_excess() / 2.0, at.z)
	lift = maxf(engine_excess(), 0.0) if frame.engine_below else 0.0
	bed = frame.level(frame.bed_height) + lift

## Поворот идёт вокруг середины нерулевых осей, а если рулят все - вокруг середины базы.
func _plan_steering() -> void:
	var steered := range(wheels.size()).filter(func(i): return build.axles_of("steering") & axle_bit(i))
	var fixed := range(wheels.size()).filter(func(i): return i not in steered)
	turn_z = (axle_z[0] + axle_z[-1]) / 2.0
	if fixed:
		turn_z = fixed.reduce(func(sum, i): return sum + axle_z[i], 0.0) / fixed.size()
	turn_base = steered.reduce(func(far, i): return maxf(far, absf(axle_z[i] - turn_z)), 0.0)
	if turn_base < 0.1: # рулит одна середина: повернуть ей нечего
		turn_base = axle_z[-1] - axle_z[0]
	for i in wheels.size():
		steer_shares.append((turn_z - axle_z[i]) / turn_base if i in steered else 0.0)

func _list_parts() -> void:
	var at := func(point: Vector3) -> Vector3: return Vector3(point.x, frame.level(point.y), point.z)
	var size := frame.bed_size()
	parts = [
		[frame.mass, at.call(frame.center), Vector3(frame.width * 0.8, 0.4, frame.length() * 0.9)],
		[frame.body.mass, at.call(frame.body.center), Vector3(frame.width * 0.8, 0.8, 1.4)],
		[frame.bay.mass, Vector3(0, bed, frame.bed_z), Vector3(size.x, frame.bay.wall, size.y)],
		[build.engine.mass, engine_point, Vector3.ONE * build.engine.size()],
	]
	var shafts := BuildData.count(build.foreign("drive"))
	if shafts:
		parts.append([BuildData.SHAFT_MASS * shafts, Vector3(0, FrameData.HUB_Y, 0), Vector3(0.3, 0.2, axle_z[-1] - axle_z[0])])
	for i in wheels.size():
		for x in wheel_places(i):
			parts.append([wheels[i].mass, Vector3(x, ground + wheels[i].radius, axle_z[i]), Vector3.ONE * wheels[i].radius])
	if build.plough:
		parts.append([build.plough.mass, Vector3(0, ground + plough_clearance() + 0.25, plough_z() - build.plough.depth / 2.0),
			Vector3(width, 0.4, build.plough.depth)])
