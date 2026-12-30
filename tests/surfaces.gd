extends "res://tests/master.gd"
## Песок и болото: кто проходит и кто вязнет. Решают размер колёс и привод, мастер в гараже говорит то же самое.
## godot --headless --path . --fixed-fps 60 --script res://tests/surfaces.gd -- 0 28
## Аргументы: номер части и число частей. Всего 28 проверок: девять рам на трёх поверхностях и обочина.
## Каждая сборка с 4 ящиками трогается с места дважды: на ровной плите и на площадке полигона.

const GROUNDS := [Master.SHALLOW, Master.DEEP, Master.SWAMP]
const SPOTS_ON_MAP := [Vector2(-46, 32), Vector2(0, 32), Vector2(42, 53)] # откуда трогается на полигоне, дальше на юг
const TIME := 8.0            # с: по такому заезду составлена таблица
const START := 5.0           # с: вязнущая машина за это время уже встала
const MOVING := 1.0          # м/с в конце: медленнее - завязла
const CLEAR := 18.0          # м: столько проехала - прошла
## Готовые сборки: км/ч через 8 секунд газа по неглубокому, глубокому и болоту, 0 - вязнет. Таблица из docs/tz_5_sand_swamp_bridges.md.
## Маслкар на неглубоком на самой грани срыва колёс: пока колёса не проваливались, он ехал 55, теперь буксует.
const READY := [[0, 0, 0], [31, 0, 0], [36, 0, 0], [48, 0, 0], [53, 46, 40], [56, 44, 0], [48, 41, 36], [36, 20, 0], [44, 38, 34]]
const CLOSE := 2.0           # км/ч, настолько замер может отличаться от таблицы
const FULL := 7              # привод на все оси
## Одинаковые колёса на всех осях: с каким приводом проходит неглубокий, глубокий, болото. 0 - ни с каким, 1 - с полным, 2 - с любым.
const RULE := [[1, 0, 0], [2, 1, 0], [2, 2, 1]]
## На сколько проваливаются мото, легковое и джип-колесо, м: неглубокий, глубокий, болото.
const SINK := [[0.20, 0.17, 0.14], [0.40, 0.34, 0.28], [0.28, 0.25, 0.20]]
## Рама, размер колёс, полный ли привод, поверхность: проходит вопреки правилу, почти весь вес на задней оси.
const LUCKY := [[0, 1, false, 1]]

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var part := int(args[0]) if args else 0
	var parts := int(args[1]) if args.size() > 1 else 1
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.TEST_GROUND)
	root.add_child(pad)
	Look.collider(slab, Vector3(2000, 2, 2000), Vector3(0, -1, 0))
	slab.add_to_group(Track.SOIL)
	root.add_child(slab)
	slab.position = Vector3(3000, 50, 0)
	await physics_frame
	var total: int = main.BUILDS.size() * GROUNDS.size()
	for number in total:
		if number % parts == part:
			@warning_ignore("integer_division")
			await _check_ready(number / GROUNDS.size(), number % GROUNDS.size())
			@warning_ignore("integer_division")
			await _check_rule(number / GROUNDS.size(), number % GROUNDS.size())
	if total % parts == part:
		await _check_roadside()
	quit(failed)

func _check_ready(index: int, ground: int) -> void:
	var build: BuildData = main.BUILDS[index]
	print("== %s, готовая сборка. Мастер: %s" % [build.title, Master.new(Blueprint.new(build), 4).verdict()])
	var kmh := await _pace(build, GROUNDS[ground], TIME)
	var wanted: float = READY[index][ground]
	check(absf(maxf(kmh, 0.0) - wanted) <= CLOSE, "%s: %.0f км/ч, в таблице %s" % [GROUNDS[ground].title, kmh, wanted if wanted else "вязнет"])
	await _same_everywhere(build, ground, kmh, wanted > 0.0, "")

func _check_rule(index: int, ground: int) -> void:
	print("== %s, колесо × привод" % main.BUILDS[index].title)
	for size in 3:
		for full: bool in [false, true]:
			var build: BuildData = main.BUILDS[index].duplicate()
			for slot in BuildData.AXLES_3:
				build.set(slot, Garage.WHEELS[size])
			if full:
				build.drive = FULL
			elif build.frame.own_drive & build.axle_mask() == build.axle_mask(): # родной привод и так полный
				build.drive = BuildData.Axle.REAR
			else:
				build.drive = build.frame.own_drive
			var pass_with: int = RULE[size][ground]
			var wanted: bool = pass_with == 2 or pass_with == 1 and full or [index, size, full, ground] in LUCKY
			var kmh := await _pace(build, GROUNDS[ground], START)
			await _same_everywhere(build, ground, kmh, wanted, "%s, %s, " % [Garage.WHEELS[size].title, "полный" if full else "задний"])

## Плита, полигон и мастер отвечают одинаково - и так, как задумано.
func _same_everywhere(build: BuildData, ground: int, kmh: float, wanted: bool, title: String) -> void:
	var here := await _crosses_on_map(build, ground)
	var says := Master.new(Blueprint.new(build), 4).crosses(GROUNDS[ground])
	var real := kmh / 3.6 > MOVING
	check(real == wanted and here == wanted and says == wanted, "%s%s: %s (плита %.0f км/ч, полигон %s, мастер %s)" % [
		title, GROUNDS[ground].title, "проходит" if wanted else "вязнет", kmh, "да" if here else "нет", "да" if says else "нет"])

## Скорость после полного газа с места на ровной плите, км/ч.
func _pace(build: BuildData, ground: SurfaceData, seconds: float) -> float:
	await _put(build, 0.0, ground)
	await drive(seconds, 1, 0)
	return _forward() * 3.6

func _crosses_on_map(build: BuildData, ground: int) -> bool:
	main._rebuild(build)
	car = main.vehicle
	var at: Vector2 = SPOTS_ON_MAP[ground]
	car.place(Vector3(at.x, main.track.ground(at.x, at.y), at.y), Basis(Vector3.UP, PI))
	car.handbrake = true
	await drive(0.7, 0, 0)
	car.handbrake = false
	if car.wheels.any(func(wheel): return wheel.surface != GROUNDS[ground]):
		check(false, "%s стоит мимо площадки «%s»" % [build.title, GROUNDS[ground].title])
	await drive(START + 1.0, 1, 0, func(): # секунда сверх плиты: стоит у откоса песка, перегруженный автобус трогается еле-еле
		hold_line(true, at.x, 180)
		return car.global_position.z > at.y + CLEAR)
	for wheel in car.wheels:
		var due: float = minf(SINK[ground][wheel.data.size_class()], car.plan.sink_room()) # низкая машина глубже просвета не уходит
		if wheel.grounded and wheel.surface == GROUNDS[ground] and car.global_position.z > at.y + 2.0 and absf(wheel.sunk - due) > 0.01:
			check(false, "%s, %s: колесо «%s» провалилось на %.2f м, надо %.2f" % [build.title, GROUNDS[ground].title, wheel.data.title, wheel.sunk, due])
	return _forward() > MOVING

## Вдоль твёрдой дороги 4 м обочины, где не вязнет никто, дальше глубокий песок. Вдоль песчаной дороги обочины нет.
func _check_roadside() -> void:
	print("== Обочина")
	for build: BuildData in main.BUILDS:
		var kmh := await _pace(build, RouteMap.ROADSIDE, TIME)
		check(kmh / 3.6 > MOVING and Master.new(Blueprint.new(build), 4).crosses(RouteMap.ROADSIDE), "%s едет по обочине: %.0f км/ч" % [build.title, kmh])
	main.select_route(main.WASTELAND)
	await physics_frame
	var seen := {}
	var wrong := []
	var lines := {}          # дорога -> её точки
	for road: Road in main.track.find_children("*", "Road"):
		lines[road] = road.points()
	for road: Road in lines:
		if road.surface.wet: # болото шире дороги, обочины у него нет
			continue
		var points: PackedVector3Array = lines[road]
		for i in range(4, points.size() - 5, 4):
			var way := (points[i + 1] - points[i - 1]).normalized()
			for side in [-1.0, 1.0]:
				for beyond in [2.0, 6.0]:
					var at: Vector3 = points[i] + Vector3(-way.z, 0, way.x) * side * (road.width / 2.0 + beyond)
					if _by_town(at) or _nearest_other(lines, road, at) < 7.0:
						continue
					at.y = main.track.ground(at.x, at.z)
					var found: SurfaceData = main.track.surface_at(at)
					var due: SurfaceData = RouteMap.ROADSIDE if beyond < 4.0 and not road.surface.is_soft() else Master.DEEP
					seen[due.title] = seen.get(due.title, 0) + 1
					if found != due:
						wrong.append("%s %s: %s" % [road.name, at, found.title])
	check(seen.size() == 2 and wrong.is_empty(), "у дорог проверено %s, не на месте %d %s" % [seen, wrong.size(), wrong.slice(0, 5)])
	_check_rise()
	for surface: SurfaceData in GROUNDS + [RouteMap.ROADSIDE, Ruts.new().ground]:
		check(RideSound.GROUNDS.has(surface.key()), "звук качения: %s" % surface.title)
		check(surface in [RouteMap.ROADSIDE, Ruts.new().ground] or MapPanel.LINES.has(surface.key()), "цвет на карте: %s" % surface.title)

## Песок насыпан поверх дороги: на твёрдой земле и в болоте его нет, вдали он полной глубины, между ними пологий откос. Ниже дороги не уходит ни одно колесо.
func _check_rise() -> void:
	var track: RouteMap = main.track
	var side := track.half * 2 + 1
	var spilled := 0
	var full := 0
	var steep := 0.0
	var below := 0.0
	for i in range(side, side * (side - 2)): # крайний ряд клеток не насыпают, он за бортом карты
		var x := i % side
		if x == 0 or x >= side - 2:
			continue
		var surface: SurfaceData = track._surfaces[track._surface[i]]
		var sand := track._sand[i]
		spilled += int(surface.pile() == 0.0 and sand != 0.0)
		full += int(surface == Master.DEEP and is_equal_approx(sand, 0.4))
		steep = maxf(steep, maxf(absf(track._sand[i + 1] - sand), absf(track._sand[i + side] - sand)))
		if surface.pile() > 0.0:
			@warning_ignore("integer_division")
			var at := Vector3(x - track.half, 0, i / side - track.half)
			for size in 3:
				below = maxf(below, track.sink_at(at, surface, size) - sand)
	check(spilled == 0 and full > 10000, "песок насыпан рядом с дорогой, а не на неё: лишних клеток %d, полной глубины %d" % [spilled, full])
	check(steep > 0.05 and steep < 0.15, "откос песка пологий: круче всего %.0f см на метр" % (steep * 100.0))
	check(below < 0.001, "колёса не уходят ниже дороги")

## Сколько метров до края ближайшей другой дороги.
func _nearest_other(lines: Dictionary, road: Road, at: Vector3) -> float:
	var best := INF
	for other: Road in lines:
		if other != road:
			for point: Vector3 in lines[other]:
				best = minf(best, Vector2(point.x - at.x, point.z - at.z).length() - other.width / 2.0)
	return best

func _by_town(at: Vector3) -> bool:
	return main.track.settlements().any(func(town): return town.global_position.distance_to(at) < 40.0)
