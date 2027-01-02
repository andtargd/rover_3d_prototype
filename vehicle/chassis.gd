class_name Chassis
## Внешний вид машины и её столкновения: рама с подвеской, мотор, корпус с водителем, отсек.
## Высоты во всех размерах - от земли, как в docs/frames.svg. _shift поднимает кабину, под которую не влез мотор.

const RAIL := Color("a8481f")   # рама и мосты: видны и под корпусом
const STEEL := Color("5d5a55")
const DARK := Color("2b2623")
const RUST := Color("6b3a22")
const LAMP := Color("ffe9a8")
const STRAP := Color("d9902f")  # стяжные ремни: ими держится всё чужое
const GLASS := Color("20262a")
const WOOD := Color("9a7146")   # козлы
const TAIL_LAMP := Color("9c2f22")
const DRIVER := preload("res://vehicle/driver.gd")

static var _car: Vehicle
static var _plan: Blueprint
static var _frame: FrameData
static var _paint: Color
static var _shift := Vector3.ZERO

static func build(car: Vehicle) -> void:
	_car = car
	_plan = car.plan
	_frame = car.build.frame
	_paint = _frame.color
	match _name(_frame):
		"tuktuk": _tuktuk()
		"kei": _kei()
		"sedan": _sedan()
		"muscle": _muscle()
		"jeep": _jeep()
		"buggy": _buggy()
		"pickup": _pickup()
		"bus": _bus()
		"apc": _apc()
	_cab()
	_bay()
	if _plan.bay.rack:
		_rack()
	if _plan.bay.shell:
		_saloon()
	_posts()
	_hitch()
	_suspension()
	if "engine" not in _plan.empty:
		_shafts()
		_engine()
	if _car.on_stands():
		_stands()
	_car = null
	_plan = null

static func _name(part: Resource) -> String:
	return part.resource_path.get_file().get_basename()

# Примитивы. Точки: x, высота от земли, z.

static func _at(point: Vector3) -> Vector3:
	return Vector3(point.x, _frame.level(point.y), point.z) + _shift

## y в координатах машины -> высота от земли.
static func _height(y: float) -> float:
	return y - _frame.level(0.0)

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
	for i in _plan.axles.size():
		var axle := _plan.axles[i]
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
					var inner := Vector3(-signf(wheel.position.x) * (_plan.tread(i) / 2.0 + 0.16), 0, 0)
					for end in [-0.42, 0.42]:
						_car.link(_at(Vector3(wheel.position.x + inner.x, _frame.design_radius + 0.11, z + end)), wheel, 0.05, STEEL, inner)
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
	for i in _plan.axles.size():
		var wheels := _wheels_of(i)
		if build.foreign("drive") & _plan.axle_bit(i):
			var low := _plan.engine_point + Vector3(0.12, -build.engine.size() * 0.4, 0)
			var hub: Wheel = wheels[-1]
			_car.link(low, hub, 0.06, STEEL, Vector3(0.12 - hub.position.x, 0, 0))
		if build.foreign("steering") & _plan.axle_bit(i) and wheels.size() == 2:
			_car.link(wheels[0], wheels[1], 0.035, STEEL, Vector3(0, 0.05, -0.3))

## Козлы под голой рамой: перекладина и четыре ноги враспор, сразу за передней осью и перед задней.
static func _stands() -> void:
	var top := _frame.level(_frame.clearance) - 0.04
	var floor_y := _plan.ground - Vehicle.ON_STANDS
	var half := _frame.width * 0.36
	for z: float in [_plan.axle_z[0] + _frame.design_radius + 0.1, _plan.axle_z[-1] - _frame.design_radius - 0.1]:
		Look.beam(_car, Vector3(-half - 0.12, top, z), Vector3(half + 0.12, top, z), 0.09, WOOD)
		for x: float in [-half, half]:
			for lean: float in [-0.24, 0.24]:
				Look.beam(_car, Vector3(x, top - 0.02, z), Vector3(x * 1.12, floor_y, z + lean), 0.06, WOOD)
			Look.beam(_car, Vector3(x * 1.06, (top + floor_y) / 2.0, z - 0.13), Vector3(x * 1.06, (top + floor_y) / 2.0, z + 0.13), 0.04, WOOD)

static func _engine() -> void:
	var at := _plan.engine_point
	var size := _car.build.engine.size()
	Look.box(_car, Vector3.ONE * size, at, Color("55504a"))
	Look.box(_car, Vector3(size * 0.7, 0.1, size * 0.8), at + Vector3.UP * (size / 2.0 + 0.04), DARK)
	if _plan.engine_loose(): # лежит на двух поперечинах, притянут ремнями
		for side in [-1.0, 1.0]:
			var z: float = at.z + side * size * 0.3
			var y := at.y - size / 2.0 - 0.03
			Look.beam(_car, Vector3(-0.42, y, z), Vector3(0.42, y, z), 0.06, RUST)
			Look.box(_car, Vector3(size + 0.03, size + 0.03, 0.05), Vector3(at.x, at.y, z), STRAP)
			for end in [-1.0, 1.0]:
				Look.beam(_car, Vector3(end * size / 2.0, at.y + size * 0.45, z), Vector3(end * 0.42, y, z), 0.025, STRAP)
	elif _plan.engine_excess() > 0.02 and not (_frame.engine_below or _frame.engine_under_cab): # торчит: патрубки вверх, рваный край капота
		for side in [-1.0, 1.0]:
			var pipe := at + Vector3(side * size * 0.3, size / 2.0, size * 0.25)
			Look.beam(_car, pipe, pipe + Vector3(side * 0.12, 0.34, 0.1), 0.08, RUST)

## Чужой мотор не влез под платформу или кабину: она поднята на стойки, стойки стянуты ремнями. Длинный отсек сзади подпёрт укосинами.
static func _posts() -> void:
	var half := _plan.bay.size().y / 2.0 - 0.03
	var floor_y := _frame.bed_height + _plan.lift - 0.08
	if _plan.lift > 0.02:
		var x := maxf(0.3, _car.build.engine.size() / 2.0 + 0.05)
		var from := _plan.bed_z - half
		var to := minf(_plan.bed_z + half, _frame.tail - 0.1)
		var low := _frame.engine_at.y + 0.12
		for z: float in [from, to]:
			_beam(Vector3(-x, low, z), Vector3(x, low, z), 0.07, RUST)
			_pair(Vector3(x, low, z), Vector3(x, floor_y, z), 0.07, RUST)
		_pair(Vector3(x, low + 0.02, from), Vector3(x, floor_y, to), 0.03, STRAP)
	if _plan.cab_lift > 0.02:
		var x := _plan.body.width / 2.0 - 0.08
		var top := _frame.cab_height + _plan.cab_lift - 0.03
		for part: float in [0.06, 0.94]:
			var z := _frame.cab_front + _plan.body.length * part
			_beam(Vector3(-x, _frame.cab_height - 0.05, z), Vector3(x, _frame.cab_height - 0.05, z), 0.07, RUST)
			_pair(Vector3(x, _frame.cab_height - 0.05, z), Vector3(x, top, z), 0.07, RUST)
		_pair(Vector3(x, _frame.cab_height - 0.03, _frame.cab_front + 0.1), Vector3(x, top, _frame.cab_front + _plan.body.length - 0.1), 0.03, STRAP)
	if _plan.overhang() > 0.1:
		var low := _frame.bed_height - 0.3
		_pair(Vector3(0.3, low, _frame.tail - 0.15), Vector3(0.42, floor_y, _plan.bay_back() - 0.12), 0.07, RUST)
		_beam(Vector3(-0.42, floor_y, _plan.bay_back() - 0.12), Vector3(0.42, floor_y, _plan.bay_back() - 0.12), 0.07, RUST)

## Шар сцепки на балке под кормой.
static func _hitch() -> void:
	var ball := _plan.hitch()
	Look.beam(_car, Vector3(0, ball.y - 0.05, _frame.tail - 0.4), ball + Vector3.DOWN * 0.05, 0.07, STEEL)
	Look.box(_car, Vector3.ONE * 0.09, ball, LAMP.darkened(0.35))

## Отсек: пол и борта по размеру сетки ящиков.
static func _bay() -> void:
	var bed := _plan.bay.size()
	var wall := _plan.bay.wall
	var thick := BayData.THICK
	var color := _plan.bay.color
	var at := Vector3(0, _frame.bed_height + _plan.lift, _plan.bed_z)
	_solid(Vector3(_plan.bay.outside().x, 0.1, bed.y + thick * 2.0), at + Vector3.DOWN * 0.05, color.darkened(0.25))
	for side in [-1.0, 1.0]:
		_solid(Vector3(thick, wall, bed.y + thick * 2.0), at + Vector3(side * (bed.x + thick) / 2.0, wall / 2.0, 0), color)
		_solid(Vector3(bed.x, wall, thick), at + Vector3(0, wall / 2.0, side * (bed.y + thick) / 2.0), color)
	if _plan.bay != _frame.own_bay: # чужой притянут ремнями через борта
		for z: float in [-bed.y * 0.3, bed.y * 0.3]:
			for side in [-1.0, 1.0]:
				_box(Vector3(0.02, wall + 0.12, 0.06), at + Vector3(side * (_plan.bay.outside().x / 2.0 + 0.01), wall / 2.0 - 0.05, z), STRAP)

## Решётка с грузом над кабиной: на родной крыше стоит на коротких ножках, над чужой - на высоких стойках от рамы.
static func _rack() -> void:
	var size := _plan.bay.rack_size() + Vector2.ONE * 0.08
	var at := Vector3(0, _height(_plan.rack), _plan.rack_at)
	var color := _plan.bay.color.darkened(0.3)
	_wall(Vector3(size.x, 0.05, size.y), at + Vector3.DOWN * 0.025)
	for i in 7:
		_box(Vector3(size.x, 0.04, 0.09), at + Vector3(0, -0.02, (i / 6.0 - 0.5) * (size.y - 0.09)), color)
	for side in [-1.0, 1.0]: # бортик по кругу
		_solid(Vector3(0.05, 0.14, size.y), at + Vector3(side * size.x / 2.0, 0.05, 0), color)
		_solid(Vector3(size.x, 0.14, 0.05), at + Vector3(0, 0.05, side * size.y / 2.0), color)
	var home := _plan.bay == _frame.own_bay
	var x := size.x / 2.0 - 0.06 if home else maxf(_plan.body.width, size.x) / 2.0 + 0.06
	var low := at.y - Blueprint.RACK_GAP - 0.02 if home else _frame.cab_height - 0.05
	for z: float in [-0.42, 0.42]:
		var foot := Vector3(x, low, at.z + z * size.y)
		_pair(foot, Vector3(x, at.y - 0.02, foot.z), 0.06, DARK if home else RUST)
		if not home:
			_beam(foot * Vector3(-1, 1, 1), foot, 0.06, RUST)
			_beam(Vector3(-x, at.y - 0.05, foot.z), Vector3(x, at.y - 0.05, foot.z), 0.06, RUST)

## Стены вокруг отсека, если они дальше сетки ящиков: салон автобуса с открытыми окнами.
static func _saloon() -> void:
	var out := _plan.bay.outside()
	var at := Vector3(0, _frame.bed_height + _plan.lift, _plan.bed_z)
	var back := out.y / 2.0
	var color := _plan.bay.color
	# Борта до окон, стойки между окнами и крыша.
	var paint := color.lightened(0.11)
	for side in [-1.0, 1.0]:
		var x: float = side * (out.x / 2.0 - 0.03)
		_solid(Vector3(0.06, 0.62, out.y), at + Vector3(x, 0.19, 0), paint)
		_box(Vector3(0.07, 0.05, out.y), at + Vector3(x, 0.24, 0), DARK) # чёрная полоса школьного автобуса
		_box(Vector3(0.06, 0.18, out.y), at + Vector3(x, 1.64, 0), paint)
		var windows := maxi(roundi(out.y / 0.85), 1)
		for i in windows + 1:
			_box(Vector3(0.07, 1.1, 0.08), at + Vector3(x, 1.03, lerpf(0.04 - back, back - 0.04, float(i) / windows)), paint)
	_solid(Vector3(out.x - 0.1, 0.06, out.y), at + Vector3.UP * 1.76, paint.lightened(0.12))
	_solid(Vector3(out.x, 0.5, 0.05), at + Vector3(0, 0.25, back - 0.03), color)
	_beam(Vector3(-out.x / 2.0, at.y + 1.72, at.z + back - 0.04), Vector3(out.x / 2.0, at.y + 1.72, at.z + back - 0.04), 0.08, color)
	_both(Vector3(0.14, 0.1, 0.04), at + Vector3(out.x / 2.0 - 0.14, 0.34, back + 0.01), TAIL_LAMP)

## Кабина рамы.
static func _cab() -> void:
	_paint = _plan.body.color
	_shift = Vector3.UP * _plan.cab_lift
	match _name(_frame):
		"tuktuk": _tuktuk_cab()
		"kei": _kei_cab()
		"sedan": _sedan_cab()
		"muscle": _muscle_cab()
		"jeep": _jeep_cab()
		"buggy": _buggy_cab()
		"pickup": _pickup_cab()
		"bus": _bus_cab()
		"apc": _apc_cab()
	_shift = Vector3.ZERO

## Водитель с сиденьем и рулём. seat - верх сиденья, hands - высота и z середины руля, mount - где колонка руля уходит в панель, feet - высота пола и z щиколоток,
## lean - наклон спины назад, tilt - наклон руля от вертикали; bars - руль как у мотоцикла.
static func _driver(seat: Vector3, hands: Vector2, mount: Vector2, feet: Vector2, lean: float, tilt: float, bars := false) -> void:
	var driver := DRIVER.new()
	_box(Vector3(0.46, 0.08, 0.44), seat + Vector3(0, -0.04, -0.02), DARK)
	var back := Basis(Vector3.RIGHT, lean) * Vector3(0, 0.27, DRIVER.SEAT_BACK + 0.03)
	_box(Vector3(0.46, 0.56, 0.06), seat + Vector3(0, DRIVER.HIPS_UP, 0) + back, DARK, lean)
	driver.sit(_at(seat), _at(Vector3(seat.x, hands.x, hands.y)), _at(Vector3(seat.x, mount.x, mount.y)), _at(Vector3(seat.x, feet.x, feet.y)), lean, tilt, bars)
	_car.add_child(driver)
	_car.driver = driver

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
	if not _plan.sticks_out(0): # под большое колесо крыло снято
		_box(Vector3(0.3, 0.05, 0.62), Vector3(0, 0.74, -1.02), _paint.darkened(0.15))
	_box(Vector3(0.18, 0.18, 0.1), Vector3(0, 1.02, -0.78), LAMP)
	_both(Vector3(0.24, 0.04, 0.62), Vector3(0.53, 0.7 + _plan.lift, 1.0), _paint.darkened(0.15))
	_beam(Vector3(0.24, 0.42, 0.95), Vector3(0.24, 0.42, 1.4), 0.06, DARK) # выхлоп

## Передок, пол, дуги с крышей.
static func _tuktuk_cab() -> void:
	_box(Vector3(1.0, 0.05, 0.9), Vector3(0, 0.42, -0.2), DARK)
	_box(Vector3(0.96, 0.56, 0.05), Vector3(0, 0.74, -0.68), _paint, -0.16)
	_pair(Vector3(0.48, 0.98, -0.66), Vector3(0.46, 1.7, -0.42), 0.05, _paint.darkened(0.2))
	_pair(Vector3(0.48, 0.42, 0.1), Vector3(0.46, 1.7, 0.1), 0.05, _paint.darkened(0.2))
	_beam(Vector3(-0.48, 1.0, -0.65), Vector3(0.48, 1.0, -0.65), 0.05, _paint.darkened(0.2))
	_grille(Vector3(0.48, 1.0, -0.65), Vector3(0.46, 1.7, -0.42), 5)
	_box(Vector3(1.06, 0.05, 0.8), Vector3(0, 1.73, -0.14), _paint)
	_box(Vector3(0.36, 0.06, 0.4), Vector3(0.2, 1.78, -0.1), RUST)
	_wall(Vector3(1.0, 1.32, 0.78), Vector3(0, 1.08, -0.3))
	_driver(Vector3(0, 0.7, -0.08), Vector2(1.1, -0.48), Vector2(0.72, -0.66), Vector2(0.45, -0.42), 0.06, 1.1, true)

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
	if _plan.engine_loose(): # капот снят: в отсеке пусто, виден маленький мотор
		_pair(Vector3(0.5, 1.28, -1.72), Vector3(0.5, 1.3, -0.6), 0.05, _paint.darkened(0.2))
	else:
		_box(Vector3(1.04, 0.05, 1.12), Vector3(0, 1.3, -1.18), _paint.lightened(0.06), 0.02)
		if _plan.engine_excess() > 0.02: # в капоте прорублена дыра
			var hole := _car.build.engine.size() + 0.05
			_box(Vector3(hole, 0.03, hole), Vector3(0, 1.335, _plan.engine_point.z), DARK, 0.02)
	_both(Vector3(0.36, 0.05, 1.1), Vector3(0.7, 1.34, -1.2), _paint.darkened(0.12))
	_wall(Vector3(1.04, 0.52, 1.2), Vector3(0, 1.05, -1.2))
	# Задние крылья и фонари.
	_both(Vector3(0.3, 0.05, 1.16), Vector3(0.75, 1.36, 1.24), _paint.darkened(0.12))
	_both(Vector3(0.04, 0.24, 1.16), Vector3(0.62, 1.25, 1.24), _paint.darkened(0.12))
	_both(Vector3(0.12, 0.1, 0.04), Vector3(0.62, 0.8, 1.99), TAIL_LAMP)

## Щиток, пороги, низкие борта, дуги.
static func _jeep_cab() -> void:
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
	_driver(Vector3(-0.36, 1.0, 0.14), Vector2(1.4, -0.3), Vector2(1.28, -0.54), Vector2(0.8, -0.42), 0.14, 0.45)
	_box(Vector3(0.36, 0.42, 0.3), Vector3(0.4, 1.02, 0.3), RUST)

## Капот на высоте y от from до to. Мал мотор - капот снят, велик - в капоте дыра.
static func _hood(wide: float, y: float, from: float, to: float, color: Color, tilt := 0.02) -> void:
	var middle := (from + to) / 2.0
	if _plan.engine_loose():
		_pair(Vector3(wide / 2.0 - 0.03, y - 0.02, from), Vector3(wide / 2.0 - 0.03, y, to), 0.05, color.darkened(0.2))
		return
	_box(Vector3(wide, 0.05, to - from), Vector3(0, y, middle), color, tilt)
	if _plan.engine_excess() > 0.02:
		var hole := _car.build.engine.size() + 0.05
		_box(Vector3(hole, 0.03, hole), Vector3(0, y + 0.035, _plan.engine_point.z), DARK, tilt)

static func _kei() -> void:
	# Короткая лестница под плоским кузовом.
	_pair(Vector3(0.3, 0.46, -1.5), Vector3(0.3, 0.46, 0.2), 0.08, RAIL)
	_pair(Vector3(0.3, 0.46, 0.2), Vector3(0.3, 0.62, 0.45), 0.08, RAIL)
	_pair(Vector3(0.3, 0.62, 0.45), Vector3(0.3, 0.62, 1.58), 0.08, RAIL)
	for z in [-1.45, -0.7, 0.1]:
		_beam(Vector3(-0.3, 0.46, z), Vector3(0.3, 0.46, z), 0.07, RAIL)
	_wall(Vector3(0.8, 0.16, 3.0), Vector3(0, 0.48, 0))
	_solid(Vector3(1.4, 0.12, 0.08), Vector3(0, 0.44, -1.54), STEEL)
	# Откидные борта кузова лежат полками до полной ширины, под ними брызговики.
	_both(Vector3(0.13, 0.04, 1.6), Vector3(0.67, 0.74, 0.76), _paint.darkened(0.15))
	_both(Vector3(0.2, 0.22, 0.03), Vector3(0.63, 0.5, 1.38), DARK)
	_both(Vector3(0.12, 0.09, 0.04), Vector3(0.5, 0.6, 1.6), TAIL_LAMP)
	_solid(Vector3(1.2, 0.08, 0.06), Vector3(0, 0.46, 1.58), STEEL)

## Плоская морда, водитель сидит на ящике над мотором.
static func _kei_cab() -> void:
	_box(Vector3(1.36, 0.06, 1.36), Vector3(0, 0.5, -0.87), DARK)
	_box(Vector3(1.4, 0.62, 0.05), Vector3(0, 0.8, -1.55), _paint)
	_box(Vector3(1.0, 0.12, 0.03), Vector3(0, 0.66, -1.585), DARK)
	_both(Vector3(0.17, 0.17, 0.05), Vector3(0.52, 0.86, -1.58), LAMP)
	_both(Vector3(0.05, 0.6, 0.12), Vector3(0.68, 0.8, -1.5), _paint)
	_both(Vector3(0.05, 0.26, 1.3), Vector3(0.68, 0.76, -0.86), _paint)
	_pair(Vector3(0.67, 1.1, -1.54), Vector3(0.61, 1.82, -1.28), 0.06, _paint.darkened(0.15))
	_grille(Vector3(0.67, 1.12, -1.54), Vector3(0.61, 1.82, -1.28), 7)
	_pair(Vector3(0.67, 0.5, -0.22), Vector3(0.61, 1.82, -0.24), 0.06, _paint.darkened(0.15))
	_box(Vector3(1.34, 0.6, 0.05), Vector3(0, 0.82, -0.2), _paint)
	_box(Vector3(1.3, 0.06, 1.14), Vector3(0, 1.85, -0.75), _paint.lightened(0.1))
	_box(Vector3(1.24, 0.3, 0.56), Vector3(0, 0.67, -0.5), DARK) # ящик над мотором
	_wall(Vector3(1.36, 1.34, 1.36), Vector3(0, 1.18, -0.87))
	_driver(Vector3(-0.32, 0.82, -0.5), Vector2(1.21, -0.9), Vector2(0.6, -1.53), Vector2(0.53, -1.1), 0.08, 0.8)
	_box(Vector3(0.4, 0.26, 0.4), Vector3(0.34, 0.95, -0.5), RUST)

static func _sedan() -> void:
	# Несущее днище с лонжеронами, видными спереди и сзади.
	_pair(Vector3(0.36, 0.42, -1.88), Vector3(0.36, 0.36, -0.7), 0.09, RAIL)
	_pair(Vector3(0.36, 0.36, -0.7), Vector3(0.36, 0.36, 0.7), 0.09, RAIL)
	_pair(Vector3(0.36, 0.36, 0.7), Vector3(0.36, 0.56, 1.15), 0.09, RAIL)
	_pair(Vector3(0.36, 0.56, 1.15), Vector3(0.36, 0.56, 2.12), 0.09, RAIL)
	_wall(Vector3(1.0, 0.16, 3.9), Vector3(0, 0.42, 0.1))
	_solid(Vector3(1.58, 0.13, 0.1), Vector3(0, 0.5, -1.88), STEEL)
	_solid(Vector3(1.58, 0.13, 0.08), Vector3(0, 0.52, 2.13), STEEL)
	# Передок: решётка с круглыми фарами, плоский капот, крылья заподлицо.
	_box(Vector3(1.56, 0.3, 0.05), Vector3(0, 0.79, -1.84), _paint)
	_box(Vector3(0.8, 0.2, 0.03), Vector3(0, 0.79, -1.875), DARK)
	_both(Vector3(0.2, 0.2, 0.04), Vector3(0.58, 0.79, -1.88), LAMP)
	_hood(1.1, 0.98, -1.84, -0.74, _paint.lightened(0.05))
	_both(Vector3(0.26, 0.05, 1.12), Vector3(0.68, 0.97, -1.29), _paint)
	_both(Vector3(0.04, 0.14, 1.12), Vector3(0.79, 0.9, -1.29), _paint.darkened(0.1))
	_wall(Vector3(1.5, 0.4, 1.12), Vector3(0, 0.78, -1.29))
	# Задние крылья: между ними багажник без крышки.
	_both(Vector3(0.21, 0.05, 1.2), Vector3(0.7, 0.96, 1.55), _paint)
	_both(Vector3(0.04, 0.14, 1.2), Vector3(0.79, 0.9, 1.55), _paint.darkened(0.1))
	_both(Vector3(0.2, 0.36, 0.05), Vector3(0.7, 0.77, 2.13), _paint.darkened(0.1))
	_both(Vector3(0.14, 0.12, 0.03), Vector3(0.7, 0.8, 2.165), TAIL_LAMP)

## Двери сняты, вместо стёкол решётки, крыша держит груз.
static func _sedan_cab() -> void:
	_box(Vector3(1.46, 0.06, 1.62), Vector3(0, 0.36, 0.08), DARK)
	_both(Vector3(0.06, 0.24, 1.5), Vector3(0.72, 0.5, 0.08), _paint)
	_box(Vector3(1.46, 0.14, 0.16), Vector3(0, 0.9, -0.68), _paint.darkened(0.1))
	_pair(Vector3(0.71, 0.94, -0.72), Vector3(0.59, 1.47, -0.26), 0.05, _paint.darkened(0.15))
	_grille(Vector3(0.7, 0.96, -0.72), Vector3(0.59, 1.47, -0.26), 7)
	_pair(Vector3(0.72, 0.6, 0.36), Vector3(0.6, 1.47, 0.36), 0.06, _paint.darkened(0.15))
	_pair(Vector3(0.7, 0.92, 0.88), Vector3(0.59, 1.47, 0.66), 0.05, _paint.darkened(0.15))
	_box(Vector3(1.24, 0.05, 1.0), Vector3(0, 1.5, 0.22), _paint.lightened(0.08))
	_both(Vector3(0.05, 0.42, 0.5), Vector3(0.72, 0.74, 0.62), _paint)
	_box(Vector3(1.3, 0.5, 0.06), Vector3(0, 0.72, 0.86), DARK, 0.12)
	_wall(Vector3(1.44, 0.6, 1.62), Vector3(0, 0.66, 0.08))
	_wall(Vector3(1.24, 0.58, 1.1), Vector3(0, 1.23, 0.2))
	_driver(Vector3(-0.34, 0.5, 0.16), Vector2(0.94, -0.23), Vector2(0.86, -0.64), Vector2(0.39, -0.52), 0.24, 0.4)
	_box(Vector3(0.34, 0.3, 0.34), Vector3(0.36, 0.56, 0.2), RUST)

static func _muscle() -> void:
	# Низкое днище, тяжёлые лонжероны.
	_pair(Vector3(0.42, 0.42, -2.25), Vector3(0.42, 0.33, -0.8), 0.1, RAIL)
	_pair(Vector3(0.42, 0.33, -0.8), Vector3(0.42, 0.33, 0.9), 0.1, RAIL)
	_pair(Vector3(0.42, 0.33, 0.9), Vector3(0.42, 0.46, 1.3), 0.1, RAIL)
	_pair(Vector3(0.42, 0.46, 1.3), Vector3(0.42, 0.46, 2.44), 0.1, RAIL)
	_wall(Vector3(1.1, 0.16, 4.6), Vector3(0, 0.38, 0.1))
	_solid(Vector3(1.8, 0.12, 0.1), Vector3(0, 0.44, -2.26), STEEL)
	_solid(Vector3(1.8, 0.12, 0.08), Vector3(0, 0.5, 2.45), STEEL)
	# Длинный капот клином, широкие крылья.
	_box(Vector3(1.8, 0.3, 0.05), Vector3(0, 0.72, -2.24), _paint)
	_box(Vector3(1.3, 0.18, 0.03), Vector3(0, 0.73, -2.275), Color("0f0e10"))
	_both(Vector3(0.2, 0.15, 0.03), Vector3(0.74, 0.74, -2.275), LAMP)
	_hood(1.36, 0.9, -2.24, -0.64, _paint.lightened(0.05), 0.03)
	_both(Vector3(0.28, 0.05, 1.62), Vector3(0.81, 0.89, -1.45), _paint)
	_both(Vector3(0.04, 0.13, 1.62), Vector3(0.93, 0.83, -1.45), _paint.darkened(0.15))
	_wall(Vector3(1.8, 0.36, 1.62), Vector3(0, 0.72, -1.45))
	if not _plan.engine_loose(): # нагнетатель над капотом
		var top := _height(_plan.engine_point.y + _car.build.engine.size() / 2.0) + 0.09
		_box(Vector3(0.34, 0.16, 0.46), Vector3(0, top + 0.08, _plan.engine_point.z), STEEL)
		_box(Vector3(0.42, 0.14, 0.3), Vector3(0, top + 0.22, _plan.engine_point.z - 0.02), RUST)
		_box(Vector3(0.36, 0.09, 0.02), Vector3(0, top + 0.22, _plan.engine_point.z - 0.18), Color("0f0e10"))
	for i in 3: # трубы вдоль борта
		_pair(Vector3(0.96, 0.42 + i * 0.05, -0.75), Vector3(0.96, 0.36 + i * 0.04, 0.75), 0.05, STEEL)
	# Широкие бёдра, между ними груз.
	_both(Vector3(0.34, 0.05, 2.2), Vector3(0.78, 0.92, 1.36), _paint)
	_both(Vector3(0.04, 0.16, 2.2), Vector3(0.93, 0.85, 1.36), _paint.darkened(0.15))
	_both(Vector3(0.05, 0.42, 0.5), Vector3(0.9, 0.62, 0.52), _paint.darkened(0.1))
	_both(Vector3(0.32, 0.4, 0.05), Vector3(0.78, 0.72, 2.45), _paint.darkened(0.1))
	_both(Vector3(0.24, 0.09, 0.03), Vector3(0.78, 0.8, 2.485), TAIL_LAMP)
	if _plan.bay == _frame.own_bay: # покатая корма: от крыши остались рёбра
		_pair(Vector3(0.66, 1.37, 0.26), Vector3(0.7, 0.95, 1.75), 0.07, _paint)
		_beam(Vector3(-0.7, 0.98, 1.72), Vector3(0.7, 0.98, 1.72), 0.05, _paint)

## Низкая крыша-козырёк, водитель сидит почти на полу.
static func _muscle_cab() -> void:
	_box(Vector3(1.66, 0.06, 0.92), Vector3(0, 0.32, -0.2), DARK)
	_both(Vector3(0.06, 0.4, 0.9), Vector3(0.82, 0.58, -0.2), _paint)
	_box(Vector3(1.6, 0.12, 0.14), Vector3(0, 0.86, -0.58), _paint.darkened(0.1))
	_pair(Vector3(0.79, 0.9, -0.62), Vector3(0.66, 1.37, -0.14), 0.05, _paint)
	_grille(Vector3(0.78, 0.92, -0.62), Vector3(0.66, 1.37, -0.14), 9)
	_pair(Vector3(0.78, 0.78, 0.22), Vector3(0.66, 1.37, 0.24), 0.07, _paint)
	_box(Vector3(1.38, 0.05, 0.46), Vector3(0, 1.4, 0.05), _paint.lightened(0.06))
	_wall(Vector3(1.64, 0.6, 0.92), Vector3(0, 0.62, -0.2))
	_wall(Vector3(1.38, 0.5, 0.6), Vector3(0, 1.17, -0.02))
	_driver(Vector3(-0.4, 0.42, 0.0), Vector2(0.86, -0.37), Vector2(0.83, -0.55), Vector2(0.35, -0.7), 0.3, 0.35)
	_box(Vector3(0.34, 0.24, 0.34), Vector3(0.4, 0.47, 0.0), RUST)

static func _buggy() -> void:
	# Каркас из труб: низ, нос вверх, сзади площадка над мотором.
	_pair(Vector3(0.44, 0.46, -0.8), Vector3(0.44, 0.46, 0.8), 0.07, RAIL)
	_pair(Vector3(0.44, 0.46, -0.8), Vector3(0.3, 0.62, -1.66), 0.07, RAIL)
	_pair(Vector3(0.44, 0.46, 0.8), Vector3(0.44, 0.56, 1.84), 0.07, RAIL)
	_pair(Vector3(0.5, 0.98 + _plan.lift, 0.3), Vector3(0.5, 0.98 + _plan.lift, 1.84), 0.06, _paint)
	_pair(Vector3(0.44, 0.56, 1.84), Vector3(0.5, 0.98 + _plan.lift, 1.84), 0.06, _paint)
	_pair(Vector3(0.44, 0.48, 0.3), Vector3(0.5, 0.98 + _plan.lift, 0.3), 0.06, _paint)
	_pair(Vector3(0.44, 0.5, 0.35), Vector3(0.5, 0.96 + _plan.lift, 1.0), 0.05, _paint)
	for at in [Vector3(0.44, 0.46, 0.7), Vector3(0.44, 0.46, -0.7), Vector3(0.44, 0.56, 1.84), Vector3(0.5, 0.98 + _plan.lift, 1.84)]:
		_beam(at * Vector3(-1, 1, 1), at, 0.06, RAIL)
	_wall(Vector3(0.95, 0.16, 3.3), Vector3(0, 0.5, 0.05))
	_wall(Vector3(1.0, 0.4, 0.1), Vector3(0, 0.72, 1.82))
	# Короткий клюв от «Жука» и лампы над ним.
	_box(Vector3(0.76, 0.06, 0.95), Vector3(0, 0.84, -1.2), _paint, -0.22)
	_both(Vector3(0.05, 0.24, 0.9), Vector3(0.37, 0.7, -1.18), _paint.darkened(0.12))
	_wall(Vector3(0.76, 0.4, 0.95), Vector3(0, 0.7, -1.2))
	_beam(Vector3(-0.5, 0.62, -1.69), Vector3(0.5, 0.62, -1.69), 0.07, STEEL)
	_both(Vector3(0.16, 0.16, 0.08), Vector3(0.24, 0.84, -1.62), LAMP)
	for side in [-1.0, 1.0]: # патрубки торчат назад и вверх
		_beam(Vector3(side * 0.2, 0.6, 1.7), Vector3(side * 0.34, 0.82, 1.98), 0.07, RUST)

## Дуги безопасности вместо кузова.
static func _buggy_cab() -> void:
	_box(Vector3(1.1, 0.05, 0.82), Vector3(0, 0.42, -0.29), DARK)
	_pair(Vector3(0.55, 0.42, -0.68), Vector3(0.6, 0.92, -0.66), 0.06, _paint)
	_pair(Vector3(0.6, 0.92, -0.66), Vector3(0.48, 1.5, -0.24), 0.06, _paint)
	_pair(Vector3(0.48, 1.5, -0.24), Vector3(0.48, 1.5, 0.08), 0.06, _paint)
	_pair(Vector3(0.48, 1.5, 0.08), Vector3(0.58, 0.42, 0.1), 0.06, _paint)
	_pair(Vector3(0.6, 0.92, -0.66), Vector3(0.58, 0.72, 0.08), 0.05, _paint)
	for at in [Vector3(0.6, 0.92, -0.66), Vector3(0.48, 1.5, -0.24), Vector3(0.48, 1.5, 0.08)]:
		_beam(at * Vector3(-1, 1, 1), at, 0.06, _paint)
	_beam(Vector3(-0.48, 1.48, 0.08), Vector3(0.56, 0.6, 0.1), 0.05, _paint)
	_grille(Vector3(0.58, 0.94, -0.65), Vector3(0.48, 1.5, -0.24), 4)
	_box(Vector3(0.96, 0.2, 0.05), Vector3(0, 0.82, -0.66), _paint.darkened(0.12))
	_wall(Vector3(1.16, 0.5, 0.82), Vector3(0, 0.68, -0.29))
	_wall(Vector3(1.0, 0.6, 0.6), Vector3(0, 1.22, -0.18))
	_driver(Vector3(0, 0.5, -0.14), Vector2(0.95, -0.54), Vector2(0.88, -0.65), Vector2(0.45, -0.78), 0.2, 0.4)

static func _pickup() -> void:
	# Длинная лестница; под третью ось в ней есть подушки.
	_pair(Vector3(0.38, 0.6, -2.3), Vector3(0.38, 0.6, 2.5), 0.11, RAIL)
	for z in [-2.2, -1.0, 0.41, 1.0, 2.4]:
		_beam(Vector3(-0.38, 0.6, z), Vector3(0.38, 0.6, z), 0.08, RAIL)
	if not _car.build.has_extra():
		_both(Vector3(0.14, 0.16, 0.34), Vector3(0.38, 0.54, _frame.spare_axle.z), STEEL)
	_wall(Vector3(0.95, 0.2, 4.7), Vector3(0, 0.62, 0.1))
	_solid(Vector3(1.74, 0.15, 0.1), Vector3(0, 0.62, -2.29), STEEL)
	# Высокий плоский передок.
	_box(Vector3(1.7, 0.46, 0.05), Vector3(0, 0.98, -2.24), _paint)
	_box(Vector3(1.0, 0.26, 0.03), Vector3(0, 1.0, -2.275), DARK)
	_both(Vector3(0.22, 0.2, 0.04), Vector3(0.68, 1.0, -2.28), LAMP)
	_hood(1.2, 1.24, -2.24, -1.12, _paint.lightened(0.06))
	_both(Vector3(0.3, 0.05, 1.14), Vector3(0.73, 1.22, -1.68), _paint)
	_both(Vector3(0.04, 0.2, 1.14), Vector3(0.87, 1.12, -1.68), _paint.darkened(0.1))
	_wall(Vector3(1.7, 0.5, 1.14), Vector3(0, 0.98, -1.68))
	# Борта кузова на всю ширину: полка над колёсами и лист снаружи.
	_both(Vector3(0.29, 0.05, 2.5), Vector3(0.745, 1.28, 1.26), _paint.darkened(0.08))
	_both(Vector3(0.04, 0.28, 2.5), Vector3(0.87, 1.16, 1.26), _paint)
	_both(Vector3(0.28, 0.5, 0.05), Vector3(0.745, 1.04, 2.52), _paint.darkened(0.1))
	_both(Vector3(0.14, 0.2, 0.03), Vector3(0.76, 1.06, 2.555), TAIL_LAMP)
	_solid(Vector3(1.6, 0.13, 0.08), Vector3(0, 0.64, 2.52), STEEL)

## Одинарная кабина с задней стенкой.
static func _pickup_cab() -> void:
	_box(Vector3(1.6, 0.06, 1.0), Vector3(0, 0.55, -0.64), DARK)
	_box(Vector3(1.62, 0.26, 0.1), Vector3(0, 1.12, -1.08), _paint)
	_both(Vector3(0.05, 0.4, 0.98), Vector3(0.8, 0.76, -0.64), _paint)
	_pair(Vector3(0.78, 1.24, -1.08), Vector3(0.67, 1.82, -0.68), 0.06, _paint.darkened(0.12))
	_grille(Vector3(0.77, 1.26, -1.08), Vector3(0.67, 1.82, -0.68), 7)
	_pair(Vector3(0.78, 0.9, -0.16), Vector3(0.67, 1.82, -0.2), 0.07, _paint.darkened(0.12))
	_box(Vector3(1.6, 0.7, 0.05), Vector3(0, 0.92, -0.15), _paint)
	_box(Vector3(1.46, 0.06, 0.64), Vector3(0, 1.85, -0.43), _paint.lightened(0.08))
	_wall(Vector3(1.6, 0.74, 1.0), Vector3(0, 0.92, -0.64))
	_wall(Vector3(1.46, 0.6, 0.78), Vector3(0, 1.58, -0.52))
	_driver(Vector3(-0.36, 0.81, -0.4), Vector2(1.21, -0.84), Vector2(1.12, -1.06), Vector2(0.58, -0.95), 0.12, 0.45)
	_box(Vector3(0.36, 0.4, 0.34), Vector3(0.4, 0.82, -0.4), RUST)

static func _bus() -> void:
	# Грузовая лестница, длинный нос.
	_pair(Vector3(0.42, 0.76, -2.8), Vector3(0.42, 0.76, 4.1), 0.13, RAIL)
	for z in [-2.7, -1.2, 0.2, 1.2, 2.7, 4.0]:
		_beam(Vector3(-0.42, 0.76, z), Vector3(0.42, 0.76, z), 0.1, RAIL)
	_wall(Vector3(1.05, 0.24, 6.8), Vector3(0, 0.78, 0.65))
	_solid(Vector3(2.3, 0.2, 0.1), Vector3(0, 0.74, -2.8), DARK)
	_solid(Vector3(2.3, 0.18, 0.08), Vector3(0, 0.78, 4.11), DARK)
	_box(Vector3(1.56, 0.62, 0.05), Vector3(0, 1.18, -2.76), _paint)
	_box(Vector3(1.0, 0.42, 0.03), Vector3(0, 1.18, -2.795), DARK)
	_both(Vector3(0.24, 0.22, 0.06), Vector3(0.94, 1.1, -2.7), LAMP)
	_hood(1.56, 1.52, -2.76, -1.33, _paint.lightened(0.05))
	_both(Vector3(0.05, 0.5, 1.4), Vector3(0.76, 1.25, -2.05), _paint)
	_both(Vector3(0.42, 0.06, 1.42), Vector3(0.98, 1.2, -2.02), DARK)
	_wall(Vector3(1.56, 0.64, 1.42), Vector3(0, 1.2, -2.05))
	# За кабиной у рамы только настил: весь салон - это отсек.
	var from := _frame.cab_front + _plan.body.length
	_box(Vector3(2.2, 0.06, _frame.tail - from - 0.05), Vector3(0, 0.98, (from + _frame.tail) / 2.0), DARK)
	_both(Vector3(0.05, 0.16, 1.5), Vector3(1.12, 0.85, 0.5), _paint.darkened(0.15))
	_pair(Vector3(0.5, 0.62, 2.8), Vector3(0.5, 0.62, 4.2), 0.08, RUST) # выхлоп

## Нос салона: рабочее место водителя под высокой крышей.
static func _bus_cab() -> void:
	_box(Vector3(2.2, 0.06, 1.38), Vector3(0, 0.95, -0.65), DARK)
	_box(Vector3(2.3, 0.66, 0.06), Vector3(0, 1.3, -1.32), _paint)
	_both(Vector3(0.06, 0.62, 0.7), Vector3(1.12, 1.31, -0.97), _paint)
	_box(Vector3(0.06, 0.62, 0.66), Vector3(-1.12, 1.31, -0.29), _paint) # справа дверь снята
	_both(Vector3(0.07, 1.2, 0.08), Vector3(1.12, 2.2, 0.0), _paint)
	_both(Vector3(0.06, 0.18, 1.2), Vector3(1.12, 2.76, -0.56), _paint)
	_pair(Vector3(1.11, 1.62, -1.32), Vector3(1.06, 2.84, -1.14), 0.08, _paint)
	_grille(Vector3(1.09, 1.64, -1.32), Vector3(1.05, 2.66, -1.17), 9)
	_box(Vector3(2.2, 0.06, 1.3), Vector3(0, 2.88, -0.6), _paint.lightened(0.12))
	_box(Vector3(1.5, 0.2, 0.06), Vector3(0, 2.74, -1.2), DARK) # табличка с маршрутом
	_wall(Vector3(2.24, 1.96, 1.36), Vector3(0, 1.94, -0.66))
	_driver(Vector3(-0.6, 1.38, -0.36), Vector2(1.76, -0.75), Vector2(1.05, -1.3), Vector2(0.98, -0.92), 0.06, 0.95)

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
	_both(Vector3(0.2, 0.16, 0.08), Vector3(0.85, 1.22, -2.4), LAMP)
	_pair(Vector3(1.0, 1.72, 0.0), Vector3(1.0, 2.2, 0.1), 0.09, DARK) # выхлоп
	_box(Vector3(2.3, 0.06, 0.2), Vector3(0, 1.72, 0.22), deck) # палуба за кабиной
	# Корма. Если отсек её перерос, листа нет: наружу торчит сам отсек.
	var stern := 2.5
	var wide := 1.9
	if _plan.bay_back() > 2.48:
		stern = _plan.bay_back() - 0.04
		wide = _plan.bay.outside().x
	else:
		_solid(Vector3(2.3, 1.06, 0.08), Vector3(0, 1.22, stern), side_color, -0.12)
	for i in 3: # скобы, за них цепляются
		_box(Vector3(wide, 0.05, 0.06), Vector3(0, 0.95 + i * 0.27, stern + 0.1), DARK)
	_both(Vector3(0.16, 0.12, 0.05), Vector3(0.95, 1.55, 2.56 if stern == 2.5 else 2.33), TAIL_LAMP)

## Бронированное корыто, щиток с прорезями, стойки и лёгкий навес, за спиной открыто.
static func _apc_cab() -> void:
	_box(Vector3(1.56, 0.06, 0.96), Vector3(0, 0.86, -0.2), DARK)
	_box(Vector3(1.56, 0.8, 0.05), Vector3(0, 1.28, -0.67), _paint.darkened(0.08))
	_both(Vector3(0.05, 0.84, 0.96), Vector3(0.775, 1.28, -0.2), _paint.darkened(0.08))
	_box(Vector3(1.6, 0.3, 0.06), Vector3(0, 1.79, -0.66), _paint, 0.3)
	_pair(Vector3(0.78, 1.7, -0.68), Vector3(0.72, 2.08, -0.5), 0.07, DARK)
	_pair(Vector3(0.78, 1.7, 0.2), Vector3(0.72, 2.08, 0.16), 0.07, DARK)
	_grille(Vector3(0.76, 1.9, -0.6), Vector3(0.72, 2.08, -0.5), 9)
	_box(Vector3(1.56, 0.05, 0.8), Vector3(0, 2.1, -0.16), _paint.darkened(0.1))
	_wall(Vector3(1.6, 1.26, 0.94), Vector3(0, 1.49, -0.2))
	_driver(Vector3(-0.38, 1.09, 0.0), Vector2(1.5, -0.43), Vector2(1.38, -0.66), Vector2(0.89, -0.5), 0.1, 0.5)
