class_name Blueprint
extends RefCounted
## Чертёж сборки: где стоит каждая деталь, сколько машина весит, где у неё центр масс и как она поворачивает.
## По нему собирается машина (vehicle.gd) и судит мастер в гараже (garage/master.gd), поэтому они не расходятся.
## Координаты машины: нос в минус z, y считается от середины базы чуть выше ступиц.

const BELLY := 0.05          # м, столько остаётся между днищем и песком, когда колёса провалились
const SPACER := 0.04         # м от борта до колеса, которое не вошло в арку
const ELBOW := 0.5           # м, ближе друг к другу зомби не повиснут
const LOOSE := 0.7           # мотор меньше такой доли своего места болтается в нём
const TWIN_GAP := 0.03       # м между спаренными колёсами
const RACK_GAP := 0.06       # м от крыши кабины до решётки с грузом
const RACE_BOXES := 4        # с таким грузом рама с родными деталями стоит ровно
const BOX_MASS := 37.5

var build: BuildData         # у голой рамы пустые места заняты родными деталями: по ним видно, где что встанет
var empty: Array[String] = [] # эти места
var frame: FrameData
var body: BodyData
var bay: BayData
var wheels: Array[WheelData] # по осям спереди назад
var axles: Array[AxleData]   # вместе с добавленной третьей
var axle_z: Array[float] = []
var ride := 0.0              # средний радиус колёс: от него высота машины; маленькие колёса опущены ниже
var ground := 0.0            # y земли на ровном месте
var width := 0.0
var reach := 0.0             # насколько машина без навески выступает вперёд и назад от начала координат
var back := 0.0
var engine_point := Vector3.ZERO
var lift := 0.0              # на сколько мотор поднял платформу с грузом
var cab_lift := 0.0          # или кабину, если стоит под ней
var bed := 0.0               # y пола отсека
var bed_z := 0.0             # его середина
var rack := 0.0              # y пола решётки над кабиной, если она есть
var rack_at := 0.0           # и её середина, z
var cab := Vector3.ZERO      # передний край кабины на её полу
var side := 0.0              # x борта: самое широкое из рамы, кабины и отсека, без колёс
var steer_shares: Array[float] = [] # доля поворота руля: 1 - целиком, -1 - в обратную сторону, 0 - не рулит
var turn_z := 0.0            # вокруг этой точки машина поворачивает
var turn_base := 1.0         # от неё до самой дальней рулевой оси
var parts: Array = []        # [масса, позиция, размер]
var mass := 0.0
var center := Vector3.ZERO
var _slots: Array[Vector2] = []
var _rack_slots: Array[Vector2] = []
var _tuned := Vector2.ZERO   # просадка с родными деталями: под неё сделаны рессоры, с третьей осью их перенастраивают
var _droop := Vector2.ZERO

func _init(data: BuildData) -> void:
	build = data.filled()
	empty = data.empty_slots()
	frame = build.frame
	body = frame.body
	bay = build.bay
	axles = build.axles()
	wheels = build.axle_wheels()
	ride = wheels.reduce(func(sum, wheel): return sum + wheel.radius, 0.0) / wheels.size()
	ground = FrameData.HUB_Y - ride
	side = maxf(frame.width, maxf(body.width, bay.outside().x)) / 2.0
	width = side * 2.0
	for i in wheels.size():
		var axle := axles[i]
		# Вилке под большое колесо удлиняют перья вперёд, иначе оно упрётся в передок.
		axle_z.append(axle.z - (maxf(wheels[i].radius - axle.arch, 0.0) if axle.kind == AxleData.Kind.FORK else 0.0))
		width = maxf(width, (wheel_x(i) + tread(i) / 2.0) * 2.0)
	reach = maxf(-frame.nose, wheels[0].radius - axle_z[0])
	_place_engine()
	_place_cab()
	back = maxf(maxf(frame.tail, bay_back()), wheels[-1].radius + axle_z[-1])
	for at in bay.slots():
		_slots.append(at + Vector2(0, bed_z))
	for at in bay.rack_slots():
		_rack_slots.append(at + Vector2(0, rack_at))
	_plan_steering()
	_list_parts()
	for part in parts:
		mass += part[0]
	for part in parts:
		center += part[1] * part[0] / mass
	var own_bed := frame.bed_front + frame.own_bay.size().y / 2.0
	var dry := mass
	var turn := mass * center.z
	for swap in [ # [стоит, z, родное, его z]
		[build.engine.mass, engine_point.z, frame.own_engine.mass, engine_point.z],
		[bay.mass, bed_z + _bay_center(bay), frame.own_bay.mass, own_bed + _bay_center(frame.own_bay)],
	]:
		dry += swap[2] - swap[0]
		turn += swap[2] * swap[3] - swap[0] * swap[1]
	_tuned = _press(dry, turn / dry, own_bed + frame.own_bay.load_z(RACE_BOXES))
	_droop = _press(mass, center.z, bed_z + bay.load_z(RACE_BOXES)) - _tuned

## Не вошло в арку: стоит снаружи на проставках или в удлинённой вилке.
func sticks_out(axle: int) -> bool:
	return wheels[axle].radius > axles[axle].arch + 0.001

## Ширина колеса; у спаренных - обоих вместе.
func tread(axle: int) -> float:
	return wheels[axle].width * axles[axle].tyres() + TWIN_GAP * (axles[axle].tyres() - 1)

## Расстояние от середины машины до колеса; у вилки колесо одно.
func wheel_x(axle: int) -> float:
	if axles[axle].kind == AxleData.Kind.FORK:
		return 0.0
	return frame.width / 2.0 + (SPACER + tread(axle) / 2.0 if sticks_out(axle) else -tread(axle) / 2.0)

## Заходит ли колесо под ящики.
func under_bay(axle: int) -> bool:
	var inside := Vector2(bay.grid.x, bay.grid.y) * BayData.STEP / 2.0 - Vector2.ONE * (BayData.STEP - Cargo.BOX_SIZE) / 2.0
	return wheel_x(axle) - tread(axle) / 2.0 < inside.x and absf(axle_z[axle] - bed_z) < inside.y + wheels[axle].radius * 0.8

func wheel_places(axle: int) -> Array:
	return [0.0] if axles[axle].kind == AxleData.Kind.FORK else [-wheel_x(axle), wheel_x(axle)]

## Задний край отсека снаружи.
func bay_back() -> float:
	return bed_z + bay.outside().y / 2.0

## На сколько отсек свисает за раму, м.
func overhang() -> float:
	return maxf(bay_back() - frame.tail, 0.0)

## Где висят зомби: [x и z у борта, наружу]. Места - у кабины и отсека, стоят зомби у борта машины.
func grips() -> Array:
	var list: Array = []
	for out in [-1.0, 1.0]:
		for z in body.side_grips:
			list.append([Vector2(out * side, cab.z + z), Vector2(out, 0)])
		for z in bay.side_grips:
			if body.side_grips.all(func(taken): return absf(cab.z + taken - bed_z - z) > ELBOW):
				list.append([Vector2(out * side, bed_z + z), Vector2(out, 0)])
	for x in bay.rear_grips:
		if absf(x) < side - 0.2: # на узкой корме крайним не за что держаться
			list.append([Vector2(x, back), Vector2(0, 1)])
	return list

## На сколько мотор больше своего места (плюс) или меньше (минус), м.
func engine_excess() -> float:
	return build.engine.size() - frame.own_engine.size()

## Мотор мал для своего места: притянут ремнями. Без мотора капот тоже снят.
func engine_loose() -> bool:
	if "engine" in empty:
		return true
	if frame.least_engine:
		return build.engine.size() < frame.least_engine.size() - 0.001
	return build.engine.size() < frame.own_engine.size() * LOOSE

## Больше этой тяги ось через одну ступицу не передаёт, Н.
func max_drive(axle: int) -> float:
	return wheels[axle].max_drive * axles[axle].drive_factor()

## Свойство сборки с колёсами этой оси.
func wheel_slot(axle: int) -> String:
	return build.axle_slots()[axle]

func driven(axle: int) -> bool:
	return build.axles_of("drive") & axle_bit(axle) != 0

func axle_bit(axle: int) -> int:
	return BuildData.Axle.FRONT if axle == 0 else (BuildData.Axle.REAR if axle == wheels.size() - 1 else BuildData.Axle.MIDDLE)

## Просвет под навеской. Чем дальше она от передних колёс, тем выше поднята, иначе нос утыкается в подножие склона.
func plough_clearance() -> float:
	return maxf(build.plough.clearance, (axle_z[0] - plough_z() + build.plough.depth) * 0.3)

func plough_z() -> float:
	return -reach - 0.06

## Куда встаёт крюк-кошка: на крышу, а если там решётка с грузом - на капот или на стойку перед решёткой.
func hook_base() -> Vector3:
	if not bay.rack:
		return Vector3(0, cab.y + body.height, cab.z + body.length * 0.6)
	if hook_on_stand():
		return Vector3(0, rack + 0.1, rack_at - bay.rack_size().y / 2.0 - 0.3)
	return Vector3(0, frame.level(frame.hood.x), frame.hood.y)

## Шар сцепки: есть у всех рам, на одной высоте от земли, чтобы к телеге подходил любой.
func hitch() -> Vector3:
	return Vector3(0, ground + 0.5, back + 0.1)

## Капота нет, он снят или из него торчит мотор.
func hook_on_stand() -> bool:
	return bay.rack != Vector2i.ZERO and (frame.hood == Vector2.ZERO or engine_loose() or engine_excess() > 0.02)

## Место ящика по порядку: снизу вверх, от середины отсека к краям, последними - на решётку над кабиной.
func slot(index: int) -> Vector3:
	var on_rack := index - bay.grid.z * bay.tier()
	if on_rack >= 0 and _rack_slots:
		var place := _rack_slots[on_rack % _rack_slots.size()]
		return Vector3(place.x, rack + Cargo.BOX_HEIGHT / 2.0 + 0.005, place.y)
	var at := _slots[index % _slots.size()]
	@warning_ignore("integer_division")
	var tier := index / _slots.size()
	return Vector3(at.x, bed + Cargo.BOX_HEIGHT / 2.0 + 0.005 + (Cargo.BOX_HEIGHT + 0.005) * tier, at.y)

## Номер ящика, на котором стоит этот; -1 - он стоит на полу.
func below(index: int) -> int:
	return -1 if _rack_slots and index >= bay.grid.z * bay.tier() else index - bay.tier()

## Лежит ли точка машины на решётке над кабиной.
func on_rack(point: Vector3) -> bool:
	return not _rack_slots.is_empty() and point.y > rack

## Центр масс с этим числом ящиков.
func loaded_center(boxes: int) -> Vector3:
	var sum := center * mass
	for i in boxes:
		sum += slot(i) * BOX_MASS
	return sum / (mass + BOX_MASS * boxes)

## Насколько машина просела в этом месте от чужих деталей, м; минус - приподнялась. Подвеска настроена под родные.
func droop(z: float) -> float:
	return _droop.x + _droop.y * z

## Просвет под рамой.
func clearance() -> float:
	return frame.clearance + ride - frame.design_radius - maxf(droop(axle_z[0]), droop(axle_z[-1]))

## На сколько колёса могут уйти в песок: дальше машина села бы днищем.
func sink_room() -> float:
	return maxf(clearance() - BELLY, 0.0)

## Крепление рессор каждой оси выше ступицы: родная сборка с RACE_BOXES ящиками стоит ровно.
func tuned_sag(axle: int) -> float:
	return _tuned.x + _tuned.y * axle_z[axle]

## Сколько давит на землю каждая ось, Н: сила weight приложена в точке z. Оторванная ось не держит ничего.
func axle_loads(weight: float, z: float) -> Array[float]:
	var list: Array[float] = []
	var line := _solve(weight, z)
	for i in wheels.size():
		list.append(maxf((line.x + line.y * axle_z[i]) * axles[i].stiffness * axles[i].wheel_count(), 0.0))
	return list

func _press(dry: float, z: float, load_z: float) -> Vector2:
	var cargo := BOX_MASS * RACE_BOXES
	return _solve((dry + cargo) * 9.8, (dry * z + cargo * load_z) / (dry + cargo))

## Просадка вдоль машины - прямая a + b * z; силы осей уравновешивают вес и его момент.
func _solve(weight: float, z: float) -> Vector2:
	var sum := Vector3.ZERO
	for i in wheels.size():
		sum += axles[i].stiffness * axles[i].wheel_count() * Vector3(1.0, axle_z[i], axle_z[i] * axle_z[i])
	var b := weight * (z * sum.x - sum.y) / (sum.x * sum.z - sum.y * sum.y)
	return Vector2((weight - b * sum.y) / sum.x, b)

## Кабина и отсек - на местах, которые им отвела рама. Длинный отсек свисает сзади.
func _place_cab() -> void:
	cab = Vector3(0, frame.level(frame.cab_height) + cab_lift, frame.cab_front)
	bed_z = frame.bed_front + bay.size().y / 2.0
	rack_at = bed_z + bay.rack_z
	rack = maxf(cab.y + body.height + RACK_GAP, bed + bay.wall + Cargo.BOX_HEIGHT)

## Мотор стоит на дне своего места. Большой торчит вверх, а если сверху платформа или кабина - поднимает её.
func _place_engine() -> void:
	var at := frame.engine_at
	engine_point = Vector3(at.x, frame.level(at.y) + engine_excess() / 2.0, at.z)
	lift = maxf(engine_excess(), 0.0) if frame.engine_below else 0.0
	cab_lift = maxf(engine_excess(), 0.0) if frame.engine_under_cab else 0.0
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

## Насколько центр масс пустого отсека сдвинут от середины его пола: на решётку приходится половина массы.
func _bay_center(which: BayData) -> float:
	return which.rack_z / 2.0 if which.rack else 0.0

func _list_parts() -> void:
	var at := func(point: Vector3) -> Vector3: return Vector3(point.x, frame.level(point.y), point.z)
	var size := bay.size()
	parts = [
		[frame.mass, at.call(frame.center), Vector3(frame.width * 0.8, 0.4, frame.length() * 0.9)],
		[body.mass, cab + body.center, Vector3(body.width * 0.9, 0.8, body.length)],
		[bay.mass * (0.5 if bay.rack else 1.0), Vector3(0, bed + bay.center, bed_z), Vector3(maxf(size.x, bay.shell), maxf(bay.wall, bay.center * 2.0), size.y)],
		[build.engine.mass, engine_point, Vector3.ONE * build.engine.size()],
	]
	if bay.rack:
		parts.append([bay.mass * 0.5, Vector3(0, rack, rack_at), Vector3(bay.rack_size().x, 0.1, bay.rack_size().y)])
	var shafts := BuildData.count(build.foreign("drive"))
	if shafts:
		parts.append([BuildData.SHAFT_MASS * shafts, Vector3(0, FrameData.HUB_Y, 0), Vector3(0.3, 0.2, axle_z[-1] - axle_z[0])])
	for i in wheels.size():
		for x in wheel_places(i):
			parts.append([wheels[i].mass * axles[i].tyres(), Vector3(x, ground + wheels[i].radius, axle_z[i]), Vector3.ONE * wheels[i].radius])
		if axles[i].mass:
			parts.append([axles[i].mass, Vector3(0, ground + wheels[i].radius, axle_z[i]), Vector3(frame.width * 0.8, 0.15, 0.15)])
	if build.plough:
		parts.append([build.plough.mass, Vector3(0, ground + plough_clearance() + 0.25, plough_z() - build.plough.depth / 2.0),
			Vector3(width, 0.4, build.plough.depth)])
