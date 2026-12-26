class_name Chassis
## Внешний вид машины и её столкновения: рама с подвеской, мотор, базовый корпус, отсек, водитель.
## Высоты во всех размерах - от земли, как в docs/frames.svg.

const RAIL := Color("a8481f")   # рама и мосты: видны и под корпусом
const STEEL := Color("5d5a55")
const DARK := Color("2b2623")
const RUST := Color("6b3a22")
const LAMP := Color("ffe9a8")
const STRAP := Color("d9902f")  # стяжные ремни: ими держится всё чужое
const LOOSE := 0.7              # мотор меньше такой доли своего места болтается в нём

static var _car: Vehicle
static var _plan: Blueprint
static var _frame: FrameData
static var _paint: Color

static func build(car: Vehicle) -> void:
	_car = car
	_plan = car.plan
	_frame = car.build.frame
	_paint = _frame.body.color
	match _frame.resource_path.get_file().get_basename():
		"tuktuk": _tuktuk()
		"jeep": _jeep()
		"apc": _apc()
	_suspension()
	_shafts()
	_engine()
	_car = null
	_plan = null

# Примитивы. Точки: x, высота от земли, z.

static func _at(point: Vector3) -> Vector3:
	return Vector3(point.x, _frame.level(point.y), point.z)

static func _box(size: Vector3, at: Vector3, color: Color, tilt := 0.0) -> void:
	Look.box(_car, size, _at(at), color).rotation.x = tilt

## То же, но в деталь можно врезаться.
static func _solid(size: Vector3, at: Vector3, color: Color, tilt := 0.0) -> void:
	_box(size, at, color, tilt)
	_wall(size, at, tilt)

static func _wall(size: Vector3, at: Vector3, tilt := 0.0) -> void:
	Look.collider(_car, size, _at(at))
	(_car.get_child(-1) as Node3D).rotation.x = tilt

static func _beam(from: Vector3, to: Vector3, thick: float, color: Color) -> void:
	Look.beam(_car, _at(from), _at(to), thick, color)

## Такая же балка с каждой стороны.
static func _pair(from: Vector3, to: Vector3, thick: float, color: Color) -> void:
	for side in [-1.0, 1.0]:
		var flip := Vector3(side, 1, 1)
		_beam(from * flip, to * flip, thick, color)

static func _both(size: Vector3, at: Vector3, color: Color) -> void:
	for side in [-1.0, 1.0]:
		_box(size, at * Vector3(side, 1, 1), color)

## Решётка вместо стекла между двумя стойками.
static func _grille(bottom: Vector3, top: Vector3, bars: int) -> void:
	for i in bars:
		var x := lerpf(-1.0, 1.0, (i + 1.0) / (bars + 1.0))
		_beam(Vector3(bottom.x * x, bottom.y, bottom.z), Vector3(top.x * x, top.y, top.z), 0.02, DARK)
	var middle := bottom.lerp(top, 0.5)
	_beam(middle * Vector3(-1, 1, 1), middle, 0.02, DARK)

# Общие части

static func _wheels_of(axle: int) -> Array:
	return _car.wheels.filter(func(w): return is_equal_approx(w.position.z, _plan.axle_z[axle]))

static func _suspension() -> void:
	for i in _frame.axles.size():
		var axle := _frame.axles[i]
		var z := _plan.axle_z[i]
		var wheels := _wheels_of(i)
		match axle.kind:
			AxleData.Kind.FORK: # перья от рулевой колонки: под большое колесо они длиннее, как у чоппера
				var x: float = wheels[0].data.width / 2.0 + 0.05
				for side in [-x, x]:
					_car.link(_at(Vector3(side, 0.98, axle.z + 0.2)), wheels[0], 0.05, STEEL, Vector3(side, 0, 0))
			AxleData.Kind.BEAM:
				_car.link(wheels[0], wheels[1], 0.11, RAIL)
				for wheel: Wheel in wheels: # рессора: от моста к раме вперёд и назад
					var inner := Vector3(-signf(wheel.position.x) * 0.33, 0, 0)
					for end in [-0.42, 0.42]:
						_car.link(_at(Vector3(wheel.position.x + inner.x, 0.66, z + end)), wheel, 0.05, STEEL, inner)
			AxleData.Kind.ARMS:
				for wheel: Wheel in wheels:
					var root: float = signf(wheel.position.x) * (_frame.width - wheel.data.width) * 0.225
					for end in [-0.2, 0.2]:
						_car.link(_at(Vector3(root, _frame.design_radius + 0.06, z + end)), wheel, 0.06, RAIL)
		if _plan.sticks_out(i) and axle.kind != AxleData.Kind.FORK:
			for wheel: Wheel in wheels:
				wheel.add_spacer(0.16, RUST, STEEL)

## Привод и рулевые тяги к осям, которые рама сама не вела: проложены на виду.
static func _shafts() -> void:
	var build := _car.build
	for i in _frame.axles.size():
		var wheels := _wheels_of(i)
		if build.foreign("drive") & _plan.axle_bit(i):
			var low := _plan.engine_point + Vector3(0.12, -build.engine.size() * 0.4, 0)
			var hub: Wheel = wheels[-1]
			_car.link(low, hub, 0.06, STEEL, Vector3(0.12 - hub.position.x, 0, 0))
		if build.foreign("steering") & _plan.axle_bit(i) and wheels.size() == 2:
			_car.link(wheels[0], wheels[1], 0.035, STEEL, Vector3(0, 0.05, -0.3))

static func _loose_engine() -> bool:
	return _car.build.engine.size() < _frame.own_engine.size() * LOOSE

static func _engine() -> void:
	var at := _plan.engine_point
	var size := _car.build.engine.size()
	Look.box(_car, Vector3.ONE * size, at, Color("55504a"))
	Look.box(_car, Vector3(size * 0.7, 0.1, size * 0.8), at + Vector3.UP * (size / 2.0 + 0.04), DARK)
	if _loose_engine(): # лежит на двух поперечинах, притянут ремнями
		for side in [-1.0, 1.0]:
			var z: float = at.z + side * size * 0.3
			var y := at.y - size / 2.0 - 0.03
			Look.beam(_car, Vector3(-0.42, y, z), Vector3(0.42, y, z), 0.06, RUST)
			Look.box(_car, Vector3(size + 0.03, size + 0.03, 0.05), Vector3(at.x, at.y, z), STRAP)
			for end in [-1.0, 1.0]:
				Look.beam(_car, Vector3(end * size / 2.0, at.y + size * 0.45, z), Vector3(end * 0.42, y, z), 0.025, STRAP)
	elif _plan.engine_excess() > 0.02 and not _frame.engine_below: # торчит: патрубки вверх, рваный край капота
		for side in [-1.0, 1.0]:
			var pipe := at + Vector3(side * size * 0.3, size / 2.0, size * 0.25)
			Look.beam(_car, pipe, pipe + Vector3(side * 0.12, 0.34, 0.1), 0.08, RUST)

## Чужой мотор не влез под платформу: она поднята на стойки, стойки стянуты ремнями.
static func _posts() -> void:
	if _plan.lift < 0.02:
		return
	var x := maxf(0.3, _car.build.engine.size() / 2.0 + 0.05)
	var half := _frame.bed_size().y / 2.0 - 0.03
	var top := _frame.bed_height + _plan.lift - 0.08
	for z: float in [_frame.bed_z - half, _frame.bed_z + half]:
		_beam(Vector3(-x, 0.56, z), Vector3(x, 0.56, z), 0.07, RUST)
		_pair(Vector3(x, 0.56, z), Vector3(x, top, z), 0.07, RUST)
	_pair(Vector3(x, 0.58, _frame.bed_z - half), Vector3(x, top, _frame.bed_z + half), 0.03, STRAP)

## Пол и борта по размеру сетки ящиков.
static func _bay(color: Color, thick := 0.08) -> void:
	var bed := _frame.bed_size()
	var wall := _frame.bay.wall
	var at := Vector3(0, _frame.bed_height + _plan.lift, _frame.bed_z)
	_solid(Vector3(bed.x + thick * 2.0, 0.1, bed.y + thick * 2.0), at + Vector3.DOWN * 0.05, color.darkened(0.25))
	for side in [-1.0, 1.0]:
		_solid(Vector3(thick, wall, bed.y + thick * 2.0), at + Vector3(side * (bed.x + thick) / 2.0, wall / 2.0, 0), color)
		_solid(Vector3(bed.x, wall, thick), at + Vector3(0, wall / 2.0, side * (bed.y + thick) / 2.0), color)

## Водитель ростом 1,8 м, сидит: seat - высота и z сиденья, wheel - где руки.
static func _driver(seat: Vector3, hands: Vector3) -> void:
	var coat := Color("8a7350")
	var skin := Color("c08a62")
	_box(Vector3(0.5, 0.08, 0.46), seat + Vector3(0, -0.05, 0), DARK)
	_box(Vector3(0.48, 0.6, 0.08), seat + Vector3(0, 0.26, 0.24), DARK, 0.12)
	_box(Vector3(0.4, 0.56, 0.24), seat + Vector3(0, 0.3, 0.06), coat)
	_box(Vector3(0.24, 0.28, 0.25), seat + Vector3(0, 0.75, 0.04), skin)
	_box(Vector3(0.27, 0.13, 0.28), seat + Vector3(0, 0.88, 0.05), Color("5a3b28"))
	_box(Vector3(0.22, 0.07, 0.04), seat + Vector3(0, 0.78, -0.1), Color("20262a")) # очки
	for side in [-1.0, 1.0]:
		var shoulder := seat + Vector3(side * 0.24, 0.5, 0.02)
		_beam(shoulder, Vector3(seat.x + side * 0.16, hands.y, hands.z), 0.1, coat.darkened(0.1))
		var knee := seat + Vector3(side * 0.13, 0.1, -0.44)
		_beam(seat + Vector3(side * 0.11, 0.06, 0.0), knee, 0.15, Color("4a4334"))
		_beam(knee, knee + Vector3(0, -0.42, -0.1), 0.12, Color("4a4334"))
	_beam(Vector3(seat.x - 0.2, hands.y, hands.z), Vector3(seat.x + 0.2, hands.y, hands.z), 0.04, DARK) # руль

# Рамы

static func _tuktuk() -> void:
	# Рама: два лонжерона, спереди сходятся к рулевой колонке, сзади поднимаются под платформу.
	_pair(Vector3(0.3, 0.36, -0.55), Vector3(0.3, 0.36, 0.5), 0.07, RAIL)
	_pair(Vector3(0.3, 0.36, 0.5), Vector3(0.3, 0.6, 0.72), 0.07, RAIL)
	_pair(Vector3(0.3, 0.6, 0.72), Vector3(0.3, 0.6, 1.3), 0.07, RAIL)
	_pair(Vector3(0.3, 0.36, -0.55), Vector3(0.05, 0.98, -0.8), 0.07, RAIL)
	for z in [-0.5, 0.3]:
		_beam(Vector3(-0.3, 0.36, z), Vector3(0.3, 0.36, z), 0.06, RAIL)
	_wall(Vector3(0.7, 0.16, 1.7), Vector3(0, 0.38, 0.2))
	# Корпус: передок, пол, дуги с крышей.
	_box(Vector3(1.0, 0.05, 0.9), Vector3(0, 0.42, -0.2), DARK)
	_box(Vector3(0.96, 0.56, 0.05), Vector3(0, 0.74, -0.68), _paint, -0.16)
	if not _plan.sticks_out(0): # под большое колесо крыло снято
		_box(Vector3(0.3, 0.05, 0.62), Vector3(0, 0.74, -1.02), _paint.darkened(0.15))
	_box(Vector3(0.18, 0.18, 0.1), Vector3(0, 1.02, -0.78), LAMP)
	_pair(Vector3(0.48, 0.98, -0.66), Vector3(0.46, 1.7, -0.42), 0.05, _paint.darkened(0.2))
	_pair(Vector3(0.48, 0.42, 0.1), Vector3(0.46, 1.7, 0.1), 0.05, _paint.darkened(0.2))
	_beam(Vector3(-0.48, 1.0, -0.65), Vector3(0.48, 1.0, -0.65), 0.05, _paint.darkened(0.2))
	_grille(Vector3(0.48, 1.0, -0.65), Vector3(0.46, 1.7, -0.42), 5)
	_box(Vector3(1.06, 0.05, 0.8), Vector3(0, 1.73, -0.14), _paint)
	_box(Vector3(0.36, 0.06, 0.4), Vector3(0.2, 1.78, -0.1), RUST)
	_wall(Vector3(1.0, 1.32, 0.78), Vector3(0, 1.08, -0.3))
	_driver(Vector3(0, 0.7, -0.14), Vector3(0, 1.08, -0.52))
	# Отсек: платформа над мотором.
	_bay(RUST)
	_posts()
	_both(Vector3(0.24, 0.04, 0.62), Vector3(0.53, 0.7 + _plan.lift, 1.0), _paint.darkened(0.15))
	_beam(Vector3(0.24, 0.42, 0.95), Vector3(0.24, 0.42, 1.4), 0.06, DARK) # выхлоп

static func _jeep() -> void:
	# Рама-лестница.
	_pair(Vector3(0.36, 0.68, -1.85), Vector3(0.36, 0.68, 1.98), 0.1, RAIL)
	for z in [-1.7, -0.6, 0.45, 1.9]:
		_beam(Vector3(-0.36, 0.68, z), Vector3(0.36, 0.68, z), 0.08, RAIL)
	_wall(Vector3(0.95, 0.2, 3.8), Vector3(0, 0.7, 0.05))
	_solid(Vector3(1.6, 0.14, 0.1), Vector3(0, 0.74, -1.84), STEEL)
	# Передок: решётка, капот, плоские крылья над колёсами.
	_box(Vector3(1.04, 0.5, 0.05), Vector3(0, 1.02, -1.74), _paint)
	for i in 6:
		_box(Vector3(0.05, 0.34, 0.03), Vector3((i - 2.5) * 0.09, 1.02, -1.78), DARK)
	_both(Vector3(0.17, 0.17, 0.06), Vector3(0.39, 1.06, -1.78), LAMP)
	if _loose_engine(): # капот снят: в отсеке пусто, виден маленький мотор
		_pair(Vector3(0.5, 1.28, -1.72), Vector3(0.5, 1.3, -0.6), 0.05, _paint.darkened(0.2))
	else:
		_box(Vector3(1.04, 0.05, 1.12), Vector3(0, 1.3, -1.18), _paint.lightened(0.06), 0.02)
		if _plan.engine_excess() > 0.02: # в капоте прорублена дыра
			var hole := _car.build.engine.size() + 0.05
			_box(Vector3(hole, 0.03, hole), Vector3(0, 1.335, _plan.engine_point.z), DARK, 0.02)
	_both(Vector3(0.36, 0.05, 1.1), Vector3(0.7, 1.34, -1.2), _paint.darkened(0.12))
	_wall(Vector3(1.04, 0.52, 1.2), Vector3(0, 1.05, -1.2))
	# Кузов: щиток, пороги, низкие борта, дуги.
	_box(Vector3(1.6, 0.34, 0.1), Vector3(0, 1.17, -0.56), _paint)
	_box(Vector3(1.56, 0.06, 1.2), Vector3(0, 0.77, 0.02), DARK)
	_both(Vector3(0.05, 0.3, 1.16), Vector3(0.79, 0.88, 0.05), _paint)
	_both(Vector3(0.05, 0.24, 0.3), Vector3(0.79, 1.14, 0.5), _paint)
	_pair(Vector3(0.74, 1.32, -0.54), Vector3(0.7, 1.94, -0.36), 0.06, DARK)
	_beam(Vector3(-0.7, 1.94, -0.36), Vector3(0.7, 1.94, -0.36), 0.06, DARK)
	_grille(Vector3(0.74, 1.34, -0.54), Vector3(0.7, 1.94, -0.36), 7)
	_pair(Vector3(0.74, 0.8, 0.6), Vector3(0.7, 1.97, 0.5), 0.07, DARK)
	_beam(Vector3(-0.7, 1.97, 0.5), Vector3(0.7, 1.97, 0.5), 0.07, DARK)
	_pair(Vector3(0.7, 1.95, -0.36), Vector3(0.7, 1.97, 0.5), 0.06, DARK)
	_wall(Vector3(1.56, 1.2, 1.14), Vector3(0, 1.38, 0.03))
	_driver(Vector3(-0.36, 1.0, 0.14), Vector3(0, 1.36, -0.32))
	_box(Vector3(0.36, 0.42, 0.3), Vector3(0.4, 1.02, 0.3), RUST)
	# Отсек: короткий кузов между крыльями.
	_bay(_paint.darkened(0.1))
	_both(Vector3(0.3, 0.05, 1.16), Vector3(0.75, 1.36, 1.24), _paint.darkened(0.12))
	_both(Vector3(0.04, 0.24, 1.16), Vector3(0.62, 1.25, 1.24), _paint.darkened(0.12))
	_both(Vector3(0.12, 0.1, 0.04), Vector3(0.62, 0.8, 1.99), Color("9c2f22"))

static func _apc() -> void:
	var side_color := _paint
	var deck := _paint.lightened(0.07)
	# Вместо рамы - корпус лодкой: днище между колёсами, выше колёс - борта на всю ширину.
	_solid(Vector3(1.6, 0.36, 4.3), Vector3(0, 0.64, 0.1), RAIL)
	_solid(Vector3(2.3, 0.08, 0.86), Vector3(0, 0.78, -2.28), side_color.darkened(0.15), 0.72)
	_solid(Vector3(2.3, 0.08, 1.38), Vector3(0, 1.33, -1.96), deck, -0.47)
	_solid(Vector3(2.3, 0.08, 0.74), Vector3(0, 1.66, -1.02), deck)
	for side in [-1.0, 1.0]:
		_solid(Vector3(0.1, 0.42, 3.7), Vector3(side * 1.2, 1.54, 0.45), side_color)
		_box(Vector3(0.08, 0.3, 1.34), Vector3(side * 1.12, 1.16, -1.87), side_color.darkened(0.08), -0.47)
		_box(Vector3(0.06, 0.56, 1.7), Vector3(side * 0.88, 1.1, -0.55), side_color.darkened(0.2))
		_box(Vector3(0.36, 0.05, 3.85), Vector3(side * 1.02, 1.36, 0.5), side_color.darkened(0.2))
		_solid(Vector3(0.58, 0.08, 2.2), Vector3(side * 0.88, 1.72, 1.4), deck)
		_box(Vector3(0.06, 0.6, 2.2), Vector3(side * 0.63, 1.42, 1.4), side_color.darkened(0.2))
		for z in [-0.7, 0.35, 1.4]: # рёбра бортов
			_box(Vector3(0.05, 0.4, 0.06), Vector3(side * 1.255, 1.54, z), side_color.darkened(0.25))
	_solid(Vector3(2.3, 1.06, 0.08), Vector3(0, 1.22, 2.5), side_color, -0.12)
	for i in 3: # скобы на корме, за них цепляются
		_box(Vector3(1.9, 0.05, 0.06), Vector3(0, 0.95 + i * 0.27, 2.6), DARK)
	_both(Vector3(0.2, 0.16, 0.08), Vector3(0.85, 1.22, -2.4), LAMP)
	_both(Vector3(0.16, 0.12, 0.05), Vector3(0.95, 1.55, 2.56), Color("9c2f22"))
	# Базовый корпус: щиток с прорезями, стойки и лёгкий навес, за спиной открыто.
	_box(Vector3(1.6, 0.3, 0.06), Vector3(0, 1.79, -0.66), side_color, 0.3)
	_pair(Vector3(0.78, 1.7, -0.68), Vector3(0.72, 2.08, -0.5), 0.07, DARK)
	_pair(Vector3(0.78, 1.7, 0.2), Vector3(0.72, 2.08, 0.16), 0.07, DARK)
	_grille(Vector3(0.76, 1.9, -0.6), Vector3(0.72, 2.08, -0.5), 9)
	_box(Vector3(1.56, 0.05, 0.8), Vector3(0, 2.1, -0.16), side_color.darkened(0.1))
	_wall(Vector3(1.6, 0.44, 0.9), Vector3(0, 1.9, -0.2))
	_box(Vector3(1.9, 0.06, 1.0), Vector3(0, 0.86, -0.15), DARK)
	_driver(Vector3(-0.38, 1.16, 0.0), Vector3(0, 1.52, -0.44))
	_box(Vector3(2.3, 0.06, 0.2), Vector3(0, 1.72, 0.22), deck)
	_pair(Vector3(1.0, 1.72, 0.0), Vector3(1.0, 2.2, 0.1), 0.09, DARK) # выхлоп
	# Отсек: колодец между бортами, груз ниже их края.
	_bay(side_color.darkened(0.15))
