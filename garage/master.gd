class_name Master
extends RefCounted
## Мастер в гараже: по чертежу говорит, как машина поедет. Формулы те же, что в wheel.gd и vehicle.gd,
## сверяет их с физикой tests/master.gd.

const PACKED := preload("res://data/surfaces/packed.tres")
const SHALLOW := preload("res://data/surfaces/shallow_sand.tres")
const DEEP := preload("res://data/surfaces/deep_sand.tres")
const SWAMP := preload("res://data/surfaces/swamp.tres")
const CART_WHEEL := preload("res://data/wheels/car.tres") # как у телеги в vehicle/cart.gd
const STEP := 0.05           # с, шаг прикидки разгона
const STEEP := 30.0          # самый крутой подъём на маршрутах
const SLOW := 7.0            # с до 30 км/ч: дольше - мастер ворчит
const CRAWL := 10.0          # с: дальше машина почти на пределе, и точное число уже не угадать
const GRAVITY := 9.8
const BOX_DRAG := 0.1        # 1/с: каждый ящик - своё тело, его тормозит обычное для Godot затухание, а машину он держит
const PASSES := ": пройдёт"
const SINKS := ": завязнет"
const LIGHT_NOSE := 0.1      # меньше этой доли веса на передней оси - первая же кочка поставит на хвост: снято с tests/bays.gd

var plan: Blueprint
var boxes := 4
var mass := 0.0
var height := 0.0            # центр масс над землёй с грузом
var center_z := 0.0
var nose := 0.0              # какая доля веса осталась на передней оси при последнем расчёте тяги
var _wheels := 0             # ведущих колёс

func _init(blueprint: Blueprint, load_boxes: int) -> void:
	plan = blueprint
	boxes = load_boxes
	mass = plan.mass + boxes * Blueprint.BOX_MASS
	var center := plan.loaded_center(boxes)
	center_z = center.z
	height = center.y - plan.ground - plan.droop(center.z)
	for i in plan.wheels.size():
		if plan.driven(i):
			_wheels += plan.axles[i].wheel_count()

## Ускорение на полном газу, м/с². slope - подъём, рад.
func pull(speed: float, slope := 0.0, ground: SurfaceData = PACKED, gas := 1.0) -> float:
	var engine := plan.build.engine
	var weight := mass * GRAVITY * cos(slope)
	var share := gas * minf(engine.max_force, engine.power / maxf(speed, 0.1)) / _wheels
	var rolling := clampf(speed / 0.5, 0.0, 1.0)
	var push := 0.0
	for turn in 3: # тяга прижимает зад, а от этого зависит сама тяга
		var loads := plan.axle_loads(weight, center_z + push * height * (1.0 - Wheel.ANTI_PITCH) / weight)
		nose = loads[0] / weight
		push = 0.0
		for i in plan.wheels.size():
			var count := plan.axles[i].wheel_count()
			var on_wheel := loads[i] / count
			var force := minf(share, plan.max_drive(i)) if plan.driven(i) else 0.0
			force -= ground.rolling_for(plan.wheels[i], plan.driven(i)) * on_wheel * rolling
			var limit := ground.grip * on_wheel
			var digs := ground.is_soft() and not plan.driven(i) # зарывается: сцепление его не ограничивает
			if absf(force) > limit and not digs:
				force = signf(force) * limit * (Wheel.SPIN_GRIP if plan.driven(i) else 1.0)
			push += force * count
	return (push - plan.frame.air_drag * speed * speed) / mass - GRAVITY * sin(slope)

## Секунд до скорости (км/ч) на ровном; INF - не наберёт.
func sprint(kmh: float) -> float:
	var speed := 0.0
	var time := 0.0
	while speed < kmh / 3.6:
		speed += pull(speed, 0.0, PACKED, minf(time * Vehicle.GAS_RATE, 1.0)) * STEP
		time += STEP
		if time > 25.0 or time > 1.0 and pull(speed) < 0.03:
			return INF
	return time

## Максимальная скорость на ровной дороге, км/ч: на ней тяга мотора равна сопротивлению. 0 - не едет.
func top_speed() -> float:
	var low := 0.0
	var high := 60.0
	while high - low > 0.02:
		var speed := (low + high) / 2.0
		if pull(speed) > BOX_DRAG * speed * boxes * Blueprint.BOX_MASS / mass:
			low = speed
		else:
			high = speed
	return low * 3.6 if low > 0.1 else 0.0

## Самый крутой подъём с места, градусов (до 40). towed - сколько кг на сцепке: телега только тянет назад.
func climb(towed := 0.0) -> int:
	for angle in range(40, 0, -1):
		var slope := deg_to_rad(angle)
		var drag := towed * GRAVITY * (sin(slope) + PACKED.rolling_for(CART_WHEEL, false) * cos(slope))
		if (pull(0.5, slope) * mass - drag) / (mass + towed) > 0.1 and nose > 0.0: # с пустым носом опрокинется назад
			return angle
	return 0

## Какой подъём берёт с места с телегой. Массы те же, что в vehicle/cart.gd.
func towing() -> String:
	var light := climb(250.0)
	var heavy := climb(500.0)
	if heavy >= STEEP:
		return "С любой телегой берёт %d° с места" % STEEP
	var last := "%d°" % heavy if heavy > 0 else "не тронется"
	if light >= STEEP:
		return "С тяжёлой телегой с места " + last
	return "С лёгкой телегой с места %d°, с тяжёлой %s" % [light, last]

## Въедет ли на длину way после разгона на runway метров по ровному. С запасом: у подножия подъёма машину подбрасывает.
func climbs_with_run(angle: float, runway := 15.0, way := 11.0) -> bool:
	angle += 4.0
	var speed := 0.0
	var at := 0.0
	var time := 0.0
	while at < runway + way:
		speed += pull(speed, 0.0 if at < runway else deg_to_rad(angle), PACKED, minf(time * Vehicle.GAS_RATE, 1.0)) * STEP
		at += speed * STEP
		time += STEP
		if speed <= 0.0 and time > 1.0 or time > 30.0:
			return false
	return true

## Трогается ли с места на этой поверхности.
func crosses(ground: SurfaceData) -> bool:
	return pull(0.5, 0.0, ground) > 0.1

## Где завязнет: про каждую глубину отдельно.
func soft_ground() -> String:
	match [SHALLOW, DEEP, SWAMP].map(crosses):
		[true, true, true]: return "Пройдёт любой песок и болото"
		[true, true, false]: return "Пройдёт любой песок, в болоте завязнет"
		[true, false, false]: return "Неглубокий песок пройдёт, в глубоком завязнет"
		[true, false, true]: return "Завязнет только в глубоком песке" # разные колёса: болото скользкое и маленькое ведущее колесо держит слабее
		[false, true, _]: return "Глубокий песок пройдёт, в неглубоком завязнет"
	return "Завязнет в любом песке"

## Сколько ящиков можно взять, чтобы нос не задрался на полном газу: длинный отсек свисает за заднюю ось.
func most_boxes() -> int:
	for count in range(plan.bay.capacity(), 0, -1):
		var full := Master.new(plan, count)
		full.pull(0.5)
		if full.nose > LIGHT_NOSE:
			return count
	return 0

## С какой скорости (км/ч, по 5) машина ложится в повороте на кочках; INF - не ляжет.
## Решает отношение плеча опоры к высоте центра масс, скорости сняты с физики: у трёх колёс опора к носу сужается.
func tips_at() -> float:
	var arm := INF
	for i in plan.wheels.size():
		arm = minf(arm, plan.wheel_x(i) if plan.wheel_x(i) > 0.0 else INF)
	if plan.wheel_x(0) == 0.0:
		arm *= (center_z - plan.axle_z[0]) / (plan.axle_z[-1] - plan.axle_z[0])
	var speed := 33.0 + (arm / height - 0.52) * 61.0
	return snappedf(maxf(speed, 20.0), 5.0) if speed < 47.5 else INF

## Чем кончится выезд: сначала плохое, а если жаловаться не на что - похвала.
func verdict() -> String:
	var lines: Array[String] = []
	var time := sprint(30.0)
	if time == INF:
		lines.append("До 30 км/ч не разгонится" if pull(0.5) > 0.1 else "Не тронется с места")
	elif time > SLOW:
		lines.append("Разгон вялый: до 30 км/ч %s" % ("дольше %d с" % CRAWL if time > CRAWL else "%d с" % roundi(time)))
	var angle := climb()
	if angle < STEEP:
		lines.append("На %d° заедет только с разгона" % STEEP if climbs_with_run(STEEP) else "Не заедет на %d°, с места берёт %d°" % [STEEP, angle])
	if tips_at() < INF:
		lines.append("Ляжет в повороте с %d км/ч" % tips_at())
	if most_boxes() < plan.bay.capacity():
		lines.append("Больше %d ящиков не бери: нос задерёт" % most_boxes() if most_boxes() else "Хвост перевешивает: нос задерёт даже без груза")
	if plan.build.axles_of("steering") == BuildData.Axle.MIDDLE:
		lines.append("Рулит одна середина: почти не повернёт")
	if lines.is_empty():
		lines.append("Хорошая машина: %d° с места, в повороте не ляжет" % STEEP)
	lines.append(soft_ground())
	return ". ".join(lines) + "."

## Как встала деталь, если она не родная. was - машина до замены: видно, насколько стало шире.
func fitting(property: String, was: Master = null) -> Array[String]:
	var lines: Array[String] = []
	var axle := plan.build.axle_slots().find(property)
	if axle >= 0 and plan.sticks_out(axle):
		lines.append("Вилка узка: перья удлинены вперёд" if plan.wheel_x(axle) == 0.0 else "На проставках: ширина " + _shift(was.plan.width if was else plan.width, plan.width))
	elif property == "engine":
		if plan.lift > 0.02:
			lines.append("Не влезает: платформа с грузом поднята на %d см" % roundi(plan.lift * 100.0))
		elif plan.cab_lift > 0.02:
			lines.append("Не влезает: кабина поднята на %d см" % roundi(plan.cab_lift * 100.0))
		elif plan.engine_excess() > 0.02:
			lines.append("Не влезает: торчит из капота, нос тяжелее")
		elif plan.engine_loose():
			lines.append("Мал для этого места: притянут ремнями")
	elif property == "bay":
		if plan.overhang() > 0.02:
			lines.append("Свисает за раму на %d см" % roundi(plan.overhang() * 100.0))
		elif plan.bay.size().y < plan.frame.own_bay.size().y:
			lines.append("Короче места: сзади пусто")
	elif property == "drive" and plan.build.foreign("drive"):
		lines.append("Рама эту ось не вела: вал проложен на виду")
	elif property == "steering" and plan.build.foreign("steering"):
		lines.append("Рама эту ось не поворачивала: тяги самодельные")
	return lines

## «1,30 → 2,04 м» или просто «2,04 м», если размер тот же.
func _shift(from: float, to: float) -> String:
	return (("%.2f м" % to) if absf(from - to) < 0.01 else "%.2f → %.2f м" % [from, to]).replace(".", ",")

## К лучшему ли перемена из changes(): 1 - да, -1 - нет, 0 - как посмотреть.
static func tone(line: String) -> int:
	for good: String in ["↑ Ящиков", "↑ Просвет", "↑ Подъём", "↑ Макс. скорость", "↓ До 30", "↓ Масса", "↓ Ширина", "↓ Длина", "↓ Центр", "В повороте не"]:
		if line.begins_with(good):
			return 1
	if line.ends_with(PASSES):
		return 1
	return -1 if line[0] in "↑↓" or line.ends_with(SINKS) else 0

## Чем эта машина отличается от той: только то, что изменилось.
func changes(was: Master) -> Array[String]:
	var lines: Array[String] = []
	_change(lines, "Масса", was.mass, mass, "%.0f", " кг", 1.0)
	_change(lines, "Ящиков в доставке", was.plan.bay.capacity(), plan.bay.capacity(), "%.0f", "", 1.0)
	_change(lines, "Ширина", was.plan.width, plan.width, "%.2f", " м", 0.01)
	_change(lines, "Длина", was.plan.reach + was.plan.back, plan.reach + plan.back, "%.2f", " м", 0.01)
	_change(lines, "Просвет", was.plan.clearance(), plan.clearance(), "%.2f", " м", 0.01)
	_change(lines, "Центр масс", was.height, height, "%.2f", " м", 0.01)
	_change(lines, "Подъём с места", was.climb(), climb(), "%.0f", "°", 1.0)
	_change(lines, "До 30 км/ч", minf(was.sprint(30.0), CRAWL), minf(sprint(30.0), CRAWL), "%.1f", " с", 0.1, CRAWL)
	_change(lines, "Макс. скорость", was.top_speed(), top_speed(), "%.0f", " км/ч", 1.0)
	for ground: SurfaceData in [SHALLOW, DEEP, SWAMP]:
		if was.crosses(ground) != crosses(ground):
			lines.append(ground.title + (PASSES if crosses(ground) else SINKS))
	if was.tips_at() != tips_at():
		lines.append("В повороте не ляжет" if tips_at() == INF else "В повороте ляжет с %d км/ч" % tips_at())
	return lines

func _change(lines: Array[String], title: String, from: float, to: float, format: String, unit: String, least: float, most := INF) -> void:
	if from == to or absf(from - to) < least:
		return
	var show := func(value: float) -> String:
		return ("дольше " if value >= most else "") + (format % value).replace(".", ",")
	lines.append("%s %s: %s → %s%s" % ["↑" if to > from else "↓", title, show.call(from), show.call(to), unit])
