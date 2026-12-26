extends "res://tests/delivery.gd"
## Прогресс на карте доставки: оплата, магазин, гараж в посёлке, кривая цен.
## godot --headless --path . --fixed-fps 60 --script res://tests/career.gd -- 0
## Часть 0 - проверки, часть 1 - кривая: сколько заказов и минут нужно на каждое
## улучшение трём игрокам: один покупает по цене, другой сначала рамы, третий сначала моторы.

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.DELIVERY)
	await physics_frame
	if args and int(args[0]) > 0:
		_curve()
	else:
		_check_pay()
		await _check_shop()
		await _check_town_garage()
		_check_store()
	quit(failed)

func _order(boxes: int, to := 1) -> Order:
	var order := Order.new()
	order.goods = "Вода"
	order.boxes = boxes
	order.from = main.dispatcher.towns[0]
	order.to = main.dispatcher.towns[to]
	return order

func _check_pay() -> void:
	print("== Оплата")
	var order := _order(4)
	var row := range(5).map(func(n): return order.pay(n))
	print("       4 ящика, %d м, довезено 0-4: %s" % [order.distance(), row])
	check(row[0] == 0 and row[1] < row[2] and row[2] < row[3] and row[3] < row[4], "чем больше довёз, тем больше платят")
	check(row[4] - row[3] > row[3] - row[2], "за целый заказ премия")
	check(Career.amount(1) == "1 жетон" and Career.amount(22) == "22 жетона" and Career.amount(11) == "11 жетонов" and Career.amount(112) == "112 жетонов", "склонение")

func _check_shop() -> void:
	print("== Магазин")
	var garage: Garage = main.garage
	var career: Career = main.career
	check(career.money == 0 and career.build.same_as(main.BUILDS[0]) and main.vehicle.build.same_as(main.BUILDS[0]), "старт: 0 жетонов, тук-тук")
	check(garage.can_drive() and not garage._drive.disabled, "на тук-туке можно ехать")
	garage.set_option("frame", Garage.FRAMES[JEEP])
	check(not garage.can_drive() and garage._drive.disabled and main.vehicle.wheels.size() == 4, "некупленное видно на машине, но ехать нельзя: «%s»" % garage._drive.text)
	check(garage.build.engine == Garage.ENGINES[0] and garage.build.rear_wheel == Garage.WHEELS[0], "на раму джипа переехали свои колёса и мотор")
	print("       ", garage._note.text)
	main._leave_garage()
	check(garage.visible, "Tab тоже не выпускает")
	check(career.build.frame == Garage.FRAMES[0], "примерка не сохраняется")
	garage._revert.pressed.emit()
	check(garage.build.same_as(main.BUILDS[0]) and garage.can_drive(), "вернуть свою машину")
	# Купленная рама едет сразу на том, что уже есть.
	garage.set_option("frame", Garage.FRAMES[JEEP])
	check(career.cost(garage.build) == 600, "джип на своих колёсах и моторе: %d" % career.cost(garage.build))
	career.money = 700
	garage._apply()
	garage._drive.pressed.emit()
	check(career.money == 100 and garage.can_drive() and career.build.frame == Garage.FRAMES[JEEP] and garage.build.engine == Garage.ENGINES[0], "куплена одна рама, и джип уже едет на мотомоторе")
	check(Career.new().price("frame", Garage.FRAMES[JEEP]) == 0 and Career.new().build.frame == Garage.FRAMES[JEEP], "и сохранён")
	garage.set_option("rear_wheel", Garage.WHEELS[2])
	check(not career.buy(garage.build) and career.money == 100, "без денег не продаёт")
	garage.set_option("engine", Garage.ENGINES[1])
	career.money = 950
	garage._apply()
	check(garage._drive.text == "Купить: легковой мотор, 900", "на колёса не хватает - предложен мотор")
	garage._drive.pressed.emit()
	check(career.money == 50 and not garage.can_drive(), "мотор куплен, колёса ещё нет")
	# Колёса покупаются классом, а ставятся на любую ось.
	check(career.cost(garage.build) == 1700, "колёса джипа сзади: 1700")
	garage.set_option("front_wheel", Garage.WHEELS[2])
	check(career.cost(garage.build) == 1700, "спереди тоже: цена та же")
	garage.set_option("front_wheel", Garage.WHEELS[0])
	career.money = 1700
	garage._apply()
	garage._drive.pressed.emit()
	check(garage.can_drive() and main.vehicle.wheels[0].data == Garage.WHEELS[0] and main.vehicle.wheels[-1].data == Garage.WHEELS[2], "спереди мото, сзади джиповые")
	# Привод: родной бесплатный, любая другая ось - одна покупка на все рамы.
	garage.toggle_axle("drive", BuildData.Axle.FRONT)
	check(career.cost(garage.build) == 2000 and career.price("drive", Career.EXTRA) == 2000, "полный привод: 2000")
	garage.toggle_axle("drive", BuildData.Axle.REAR)
	check(career.cost(garage.build) == 2000, "только передний: столько же")
	garage.toggle_axle("drive", BuildData.Axle.REAR)
	garage.toggle_axle("drive", BuildData.Axle.FRONT)
	check(career.cost(garage.build) == 0, "задний у джипа свой")
	check(not garage._row_nodes["middle_wheel"][1].visible, "у джипа средней оси нет")
	garage.choose_preset(main.BUILDS[APC])
	check(career.cost(garage.build) == 3500 + 4000 + 2000 and garage._row_nodes["middle_wheel"][1].visible, "БТР без колёс, они уже есть: %d" % career.cost(garage.build))
	garage._revert.pressed.emit()
	garage.set_option("frame", Garage.FRAMES[0])
	check(garage.can_drive() and garage.build.rear_wheel == Garage.WHEELS[2] and main.vehicle.full_width() > 2.0, "тук-тук на купленных колёсах джипа и легковом моторе")
	garage.set_option("frame", Garage.FRAMES[JEEP])
	check(garage.can_drive(), "и обратно на джип")
	# На других картах всё открыто, своя машина не смешивается.
	main.select_route(main.TEST_GROUND)
	await physics_frame
	garage.choose_preset(main.BUILDS[APC])
	check(garage.can_drive() and not garage._money.is_visible_in_tree(), "на полигоне всё бесплатно")
	main.select_route(main.DELIVERY)
	await physics_frame
	check(main.vehicle.build.frame == Garage.FRAMES[JEEP] and garage.can_drive(), "вернулись на карту: снова своя машина")
	main.select_route(main.TEST_GROUND)
	await physics_frame
	check(main.vehicle.build.same_as(main.BUILDS[APC]), "и на полигоне прежняя сборка")
	main.select_route(main.DELIVERY)
	await physics_frame

func _check_town_garage() -> void:
	print("== Гараж в посёлке")
	var career: Career = main.career
	var d: Dispatcher = main.dispatcher
	main._leave_garage()
	check(not main.garage.visible, "выехали")
	await drive_now(1.0)
	var home: Settlement = d.towns[0]
	var far := _order(4, 1)
	var other := _order(3, 2)
	d.offers(home).append_array([far, other])
	d.take(far)
	d.take(other)
	await drive_now(0.5)
	# Потерять один ящик из четырёх.
	for box in main.vehicle.cargo.boxes:
		if main.vehicle.cargo.order_of(box) == far:
			box.global_position += Vector3(6, 1, 0)
			break
	await drive_now(1.0)
	check(far.left == 3 and d.active.size() == 2, "потерян один ящик, заказ жив")
	main.vehicle.place(_on_ground(far.to.position + Vector3(4, 0, 3)), Basis(Vector3.UP, 1.0))
	await drive_now(1.0)
	var before := career.money
	main.open_orders()
	main.orders.deliver()
	check(career.money - before == far.pay(3) and far.pay(3) < far.pay(4), "за три из четырёх заплатили %d вместо %d" % [far.pay(3), far.pay(4)])
	check(d.earned == far.pay(3) and career.orders == 1, "счёт заезда")
	var spot: Vector3 = main.vehicle.global_position
	main.open_garage()
	check(main.parked and main.garage.visible and not main.orders.visible, "гараж открыт из окна заказов")
	career.money = 20000
	main.garage.choose(main.BUILDS[APC])
	for i in 3:
		main.garage._drive.pressed.emit() # рама, дизель, полный привод
	check(main.garage.can_drive() and main.vehicle.cargo.count() == 3 and d.active == [other], "ящики переехали в новый кузов")
	main.garage.aboard = 17
	main.garage._apply()
	check(not main.garage.can_drive() and main.garage._drive.disabled, "тесный кузов не выпускают: «%s»" % main.garage._drive.text)
	main.garage.aboard = d.aboard()
	main.garage._apply()
	main._leave_garage()
	await drive_now(1.0)
	var moved: float = Vector2(main.vehicle.global_position.x - spot.x, main.vehicle.global_position.z - spot.z).length()
	check(not main.garage.visible and not main.parked and moved < 0.6, "выехали там же, сдвиг %.2f м" % moved)
	check(main.vehicle.cargo.held() == 3 and other.left == 3 and d.delivered == 1, "заказ и счёт на месте")
	# R больше не переносит груз в Кордон.
	main.vehicle.place(_on_ground(Vector3(0, 0, -220)), Basis.IDENTITY)
	main._return_to_checkpoint()
	check(d.town_at(main.vehicle.global_position) == far.to, "R возвращает в последний посёлок")
	main.vehicle.place(_on_ground(Vector3(0, 0, -220)), Basis.IDENTITY)
	main.open_garage()
	check(not main.parked and d.active.is_empty() and d.town_at(main.vehicle.global_position) == home, "Tab в дороге: новый заезд из Кордона")
	main._leave_garage()

func _check_store() -> void:
	print("== Сохранение")
	var career: Career = main.career
	career.money = 777
	career.save()
	var copy := Career.new()
	check(copy.money == 777 and copy.orders == 1 and copy.build.same_as(career.build) and copy.price("frame", Garage.FRAMES[JEEP]) == 0
		and copy.price("plough", Garage.PLOUGHS[2]) > 0, "прогресс читается из файла")
	var file := FileAccess.open(Career.path, FileAccess.WRITE)
	file.store_string("[career]\nmoney=-5\nowned=[\"x\", 3]\n[build]\nframe=\"res://main.tscn\"\n")
	file.close()
	copy = Career.new()
	check(copy.money == 0 and copy.build.same_as(main.BUILDS[0]), "испорченный файл не ломает игру")
	main.garage.reset_pressed.emit()
	check(career.money == 0 and career.price("frame", Garage.FRAMES[JEEP]) > 0 and main.vehicle.build.same_as(main.BUILDS[0]), "начать сначала")
	_check_old_saves()
	_check_old_axles()
	var last := 0
	var sorted := true
	for row in Career.UPGRADES:
		sorted = sorted and row[2] > last
		last = row[2]
	check(sorted, "цены по возрастанию")

## Сохранения до трёх классов: одно колесо на все оси, малые и большие детали.
func _check_old_saves() -> void:
	var file := FileAccess.open(Career.path, FileAccess.WRITE)
	file.store_string("""[career]
money=300
orders=9
owned=["wheel_count:4", "wheel:big"]
[build]
frame="res://data/frames/short.tres"
wheel="res://data/wheels/big.tres"
engine="res://data/engines/small.tres"
wheel_count=4
drive=1
steering=0
cargo_place=2
cargo_high=true
""")
	file.close()
	var old := Career.new()
	check(old.money == 700 and old.build.frame == Garage.FRAMES[0] and old.build.rear_wheel == Garage.WHEELS[2] and old.build.steering == 1, "старое сохранение читается с деталями, за четыре колеса вернулись 400 жетонов")
	check(Career.new().money == 700, "и только один раз")
	check(old.price("front_wheel", Garage.WHEELS[1]) == 0 and old.price("engine", Garage.ENGINES[1]) == 0 and old.price("engine", Garage.ENGINES[2]) > 0,
		"прежние бесплатные детали остались у игрока")
	# Версия 2: рамы-плиты.
	file = FileAccess.open(Career.path, FileAccess.WRITE)
	file.store_string("""[career]
version=2
money=50
orders=30
owned=["wheel_count:4", "frame:wide_light", "wheel:car", "engine:car", "layout:high"]
[build]
frame="res://data/frames/wide_light.tres"
front_wheel="res://data/wheels/car.tres"
middle_wheel="res://data/wheels/car.tres"
rear_wheel="res://data/wheels/car.tres"
engine="res://data/engines/car.tres"
layout="res://data/layouts/high.tres"
wheel_count=4
drive=1
steering=0
cargo_place=2
""")
	file.close()
	old = Career.new()
	check(old.money == 50 + 400 + 1750 and old.build.frame == Garage.FRAMES[JEEP] and old.build.engine == Garage.ENGINES[1] and old.cost(old.build) == 0,
		"широкая рама стала джипом, за укладку и колёса вернулись жетоны")

## Версия 3: полный привод и рулевые перед и зад покупались как вариант, а не как ось.
func _check_old_axles() -> void:
	var file := FileAccess.open(Career.path, FileAccess.WRITE)
	file.store_string("""[career]
version=3
money=10
orders=60
owned=["frame:jeep", "wheel:jeep", "engine:jeep", "drive:2", "steering:1"]
[build]
frame="res://data/frames/jeep.tres"
front_wheel="res://data/wheels/jeep.tres"
middle_wheel="res://data/wheels/jeep.tres"
rear_wheel="res://data/wheels/jeep.tres"
engine="res://data/engines/jeep.tres"
drive=2
steering=1
""")
	file.close()
	var old := Career.new()
	check(old.money == 10 and old.build.drive == 5 and old.build.steering == 5 and old.cost(old.build) == 0, "купленные полный привод и рулевые остались")
	check(Career.new().price("drive", Career.EXTRA) == 0, "и после пересохранения")

func drive_now(seconds: float) -> void:
	car = main.vehicle
	car.handbrake = true
	await drive(seconds, 0, 0)

var _scores := {} # сборка -> доход: одни и те же машины считаются много раз

const PLAYERS := [ # кто покупает и что берёт первым; внутри - по цене
	["сначала дешёвое", []], ["сначала рамы", ["frame"]], ["сначала моторы", ["engine"]],
]

## Три игрока: берут всё, что влезает, едут в ближайший нужный посёлок на лучшей машине из купленного.
## Скорость рейса сверена с автопилотом: 0,78 предельной с полным кузовом, но не больше 13,5 м/с.
func _curve() -> void:
	print("== Кривая: улучшение, цена, заказов на него, минут с начала, на чём ездит")
	var ends: Array[float] = []
	var halves: Array[float] = []
	for player: Array in PLAYERS:
		var times := _play(player[0], player[1], true)
		ends.append(times[0])
		halves.append(times[1])
	check(ends.max() < ends.min() * 2.0 and halves.max() < halves.min() * 2.0, "ни один порядок не вдвое быстрее: всё куплено за %s мин, половина за %s" % [ends.map(roundi), halves.map(roundi)])
	_play("сначала дешёвое, с потерями", [], false)

## Минуты до последней покупки и до половины потраченного.
func _play(title: String, first: Array, careful: bool) -> Array[float]:
	print("     ", title)
	seed(21)
	main.career.reset()
	main.restart(main.BUILDS[0])
	main.parked = true # машина меняется, заказы остаются
	var d: Dispatcher = main.dispatcher
	var career: Career = main.career
	var town: Settlement = d.towns[0]
	var queue := range(Career.UPGRADES.size())
	queue.sort_custom(func(a, b):
		var early_a: bool = Career.UPGRADES[a][0] in first
		var early_b: bool = Career.UPGRADES[b][0] in first
		return a < b if early_a == early_b else early_a)
	var total: int = Career.UPGRADES.reduce(func(sum, row): return sum + row[2], 0)
	var spent := 0
	var orders := 0
	var minutes := 0.0
	var half := 0.0
	var steps: Array[int] = []
	var trips := 0
	var speed := _cruise(main.build)
	while queue and trips < 2000:
		trips += 1
		d.visit(town)
		for order in d.offers(town).duplicate():
			d.take(order)
		var next: Settlement = null
		for place in d.destinations():
			if not next or place.global_position.distance_to(town.global_position) < next.global_position.distance_to(town.global_position):
				next = place
		minutes += (next.global_position.distance_to(town.global_position) * 1.05 / speed + 20.0) / 60.0
		town = next
		if not careful and trips % 3 == 0:
			var hurt: Order = d.for_town(town)[0]
			if hurt.left > 1:
				main.vehicle.cargo._lost[main.vehicle.cargo.boxes.filter(func(b): return main.vehicle.cargo.order_of(b) == hurt)[0]] = true
				hurt.left -= 1
		d.deliver(town)
		var row: Array = Career.UPGRADES[queue[0]]
		if career.money >= row[2]:
			career.money -= row[2]
			career._owned[queue.pop_front()] = true
			spent += row[2]
			if half == 0.0 and spent * 2 >= total:
				half = minutes
			var best := _best_build(career)
			if best.capacity() >= d.aboard():
				main._rebuild(best)
				speed = _cruise(best)
			print("       %-22s %5d %4d %6.0f   %s" % [row[3], row[2], career.orders - orders, minutes, "%s, отсек %s, %s, %s, %.0f м/с" % [main.build.frame.title, main.build.bay.title, main.build.rear_wheel.title, main.build.engine.title, speed]])
			steps.append(career.orders - orders)
			orders = career.orders
	check(queue.is_empty() and steps[0] >= 2, "заказов на первое улучшение %d, на последнее %d, всего %d, минут %d" % [steps[0], steps[-1], orders, minutes])
	return [minutes, half]

func _cruise(build: BuildData) -> float:
	return minf(Master.new(Blueprint.new(build), build.capacity()).top_speed() * 0.78, 13.5)

## Самая доходная машина из купленных деталей: ящики в минуту на рейсе 440 м. Больше 12 ящиков за раз посёлки не дают.
func _best_build(career: Career) -> BuildData:
	var best: BuildData = main.BUILDS[0]
	var best_score := 0.0
	var bought := func(property: String, list: Array) -> Array:
		return list.filter(func(part): return career.price(property, part) == 0)
	for frame in bought.call("frame", Garage.FRAMES):
		for bay in bought.call("bay", Garage.BAYS):
			for wheel in bought.call("rear_wheel", Garage.WHEELS):
				for engine in bought.call("engine", Garage.ENGINES):
					for kind in 4: # родной привод или полный, без третьей оси или с ней
						var build := BuildData.new()
						build.move_to(frame)
						build.bay = bay
						build.front_wheel = wheel
						build.middle_wheel = wheel
						build.rear_wheel = wheel
						build.engine = engine
						build.set_third_axle(kind > 1)
						if kind % 2:
							build.drive = build.axle_mask()
						if kind > 1 and not frame.spare_axle or career.cost(build) > 0:
							continue
						var key := [frame, bay, wheel, engine, kind]
						if not _scores.has(key):
							_scores[key] = _score(build)
						if _scores[key] > best_score:
							best = build
							best_score = _scores[key]
	return best

func _score(build: BuildData) -> float:
	var plan := Blueprint.new(build)
	var master := Master.new(plan, build.capacity())
	# На дорогах есть горки в 8 градусов, поднятая платформа узкой машины теряет груз, а с пустым носом не доехать.
	if master.climb() < 7 or (plan.lift > 0.1 and master.tips_at() < INF) or master.most_boxes() < build.capacity():
		return 0.0
	return minf(build.capacity(), 12.0) / (440.0 / _cruise(build) + 20.0)
