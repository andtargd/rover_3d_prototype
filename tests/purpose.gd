extends "res://tests/delivery.gd"
## Своё дело у каждой рамы: в чём готовая машина лучше остальных восьми. Сравнение по измерениям, а не по таблицам.
## godot --headless --path . --fixed-fps 60 --script res://tests/purpose.gd -- 0
## Аргумент: номер дела 0-5, без него - все по очереди. Дела независимы, запускать их одновременно.

const TUKTUK := 0
const KEI := 1
const SEDAN := 2
const MUSCLE := 3
const BUGGY := 5
const PICKUP := 6
const BUS := 7
const SLIT := 1.7            # м, узкий проезд из docs/tz_3_frames.md
const FAST := 25.0           # м/с: маслкару мало обычных 16 у автопилота

const LONGEST := 110.0       # с: дольше машина не едет, а кружит

var top := 16.0
var amount := 4              # ящиков в рейс, 0 - полный кузов

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.DELIVERY)
	await physics_frame
	var jobs := [_slit, _theft, _road, _bumps, _bulk, _bulk_in_sand]
	var args := OS.get_cmdline_user_args()
	for i in ([int(args[0])] if args else range(jobs.size())):
		await jobs[i].call()
	quit(failed)

func _set_speeds(slick: Array) -> void:
	_limit_speeds(slick, top)

func _load_car() -> void:
	var order := Order.new()
	order.from = main.dispatcher.towns[0]
	order.to = main.dispatcher.towns[1]
	car.cargo.load_boxes(mini(amount, car.cargo.capacity) if amount else car.cargo.capacity, order)

## Секунд на дорогу; INF - не доехала или растеряла груз.
func _time(roads: Array, build: BuildData) -> float:
	_join(roads)
	main.restart(build)
	main.horde.clear()
	car = main.vehicle
	_load_car()
	var boxes := car.cargo.count()
	var way := path[2] - path[0]
	car.place(_on_ground(path[1]), Basis(Vector3.UP, atan2(-way.x, -way.z)))
	at = 0
	var time := 0.0
	var still := 0.0
	while at < path.size() - 3 and still < 4.0 and time < LONGEST:
		await physics_frame
		time += 1.0 / 60.0
		_steer_along()
		still = still + 1.0 / 60.0 if car.linear_velocity.length() < 0.7 or car.global_basis.y.y < 0.3 else 0.0
	return time if at >= path.size() - 3 and car.cargo.count() >= boxes * 0.7 else INF

## Номера машин от лучшей к худшей.
func _ranked(scores: Array, more_is_better: bool) -> Array:
	var order := range(scores.size())
	order.sort_custom(func(a, b): return scores[a] > scores[b] if more_is_better else scores[a] < scores[b])
	return order

func _show(scores: Array, format: String) -> void:
	for i in scores.size():
		print("       %-9s %s" % [main.BUILDS[i].title, "не доехал" if scores[i] == INF else format % scores[i]])

## Кей-трак и седан: много ящиков через узкую щель.
func _slit() -> void:
	print("== Щель %.1f м с полным кузовом: сколько ящиков за рейс" % SLIT)
	amount = 0
	var scores := []
	for build: BuildData in main.BUILDS:
		main.restart(build)
		main.horde.clear()
		car = main.vehicle
		car.place(_on_ground(Vector3(68, 0, 77)), Basis(Vector3.UP, -PI / 2.0))
		_load_car()
		var walls := []
		for side in [-1.0, 1.0]:
			var wall := Rock.new()
			wall.size = Vector3(4, 3, 6)
			main.track.add_child(wall)
			wall.position = _on_ground(Vector3(86, 0, 77)) + Vector3(0, 0, side * (SLIT / 2.0 + 3.0))
			walls.append(wall)
		await drive(1.0, 0, 0)
		await drive(14.0, 1, 0, func():
			hold_line(false, 77, -90)
			car.throttle = 1.0 if car.speed_kmh() < 12.0 else 0.0
			return car.global_position.x > 94.0)
		scores.append(car.cargo.count() if car.global_position.x > 94.0 else 0)
		walls.map(func(wall): wall.queue_free())
	_show(scores, "%d")
	check(_ranked(scores, true).slice(0, 3) == [KEI, SEDAN, TUKTUK], "кей-трак везёт больше всех, за ним седан и тук-тук")
	check(scores.count(0) == 6, "остальные шесть не пролезают")

## Седан: груз, до которого зомби тянутся дольше, задолго до автобуса и БТРа.
func _theft() -> void:
	print("== Двое зомби на борту стоящей машины, 6 ящиков, 10 с: сколько осталось")
	amount = 6
	var scores := []
	for build: BuildData in main.BUILDS:
		main.restart(build)
		main.horde.clear()
		car = main.vehicle
		car.place(_on_ground(Vector3(68, 0, 77)), Basis(Vector3.UP, -PI / 2.0))
		_load_car()
		car.handbrake = true
		await drive(1.0, 0, 0)
		for side in [-1.5, 1.5]:
			main.horde.add(car.position + Vector3(0, 0, side), 0.0)._grab()
		await drive(10.0, 0, 0)
		scores.append(car.cargo.count())
	_show(scores, "%d")
	check([TUKTUK, KEI, MUSCLE, JEEP, BUGGY, PICKUP].all(func(i): return scores[i] < scores[SEDAN]), "у седана цело больше, чем у любого открытого кузова")
	check(scores[APC] == 6 and scores[BUS] > scores[PICKUP], "из БТРа не достают, из автобуса достают реже")

## Маслкар: дорога.
func _road() -> void:
	print("== Кордон - Верхний по дороге, 4 ящика, с")
	top = FAST
	amount = 4
	var scores := []
	for build in main.BUILDS:
		scores.append(await _time(["NorthWest", "NorthEast"], build))
	_show(scores, "%.1f")
	check(_ranked(scores, false)[0] == MUSCLE, "маслкар быстрее всех")

## Багги: кочки и песок.
func _bumps() -> void:
	print("== Тропа, ущелье и просёлок: кочки и песок, 4 ящика, с")
	top = FAST
	amount = 4
	var scores := []
	for build in main.BUILDS:
		var sum := 0.0
		for roads in [["TrailWest"], ["Canyon"], ["LinkNorth"]]:
			sum += await _time(roads, build)
		scores.append(sum)
	_show(scores, "%.1f")
	check(_ranked(scores, false)[0] == BUGGY, "багги быстрее всех")

## Автобус и пикап: груз.
func _bulk() -> void:
	print("== Полный кузов по дороге, ящиков в минуту пути")
	var scores := await _boxes_per_minute(["NorthWest", "NorthEast"], main.BUILDS)
	check(_ranked(scores, true).slice(0, 2) == [BUS, PICKUP], "автобус возит больше всех, за ним пикап")

func _bulk_in_sand() -> void:
	print("== Полный кузов по глубокому песку к Ржавке, ящиков в минуту пути")
	var diesel: BuildData = main.BUILDS[PICKUP].duplicate()
	diesel.engine = Garage.ENGINES[3]
	var third: BuildData = diesel.duplicate()
	third.set_third_axle(true)
	third.drive = third.axle_mask()
	var scores := await _boxes_per_minute(["RzhavkaSand"], main.BUILDS + [diesel, third])
	check(_ranked(scores.slice(0, 9), true)[0] == PICKUP, "по глубокому песку больше всех возит пикап")
	# V8 хватает и двух осей: его тяги на третью уже нет. Дизель на двух осях буксует.
	check(scores[10] > scores[9], "третья ось нужна дизелю: %.0f вместо %.0f" % [scores[10], scores[9]])
	check(Master.new(Blueprint.new(third), 20).climb() >= Master.STEEP and Master.new(Blueprint.new(diesel), 20).climb() < Master.STEEP, "и с полным кузовом берёт с места 30°")

func _boxes_per_minute(roads: Array, builds: Array) -> Array:
	top = 16.0
	amount = 0
	var scores := []
	for build in builds:
		scores.append(60.0 * build.capacity() / await _time(roads, build))
	_show(scores.slice(0, 9), "%.0f")
	return scores
