extends "res://tests/delivery.gd"
## Прогресс на карте доставки: оплата, магазин, гараж в посёлке, кривая цен.
## godot --headless --path . --fixed-fps 60 --script res://tests/career.gd -- 0
## Часть 0 - проверки, часть 1 - кривая: сколько заказов нужно на каждое улучшение.

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.DELIVERY)
	await physics_frame
	if args and args[0] == "1":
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
	check(career.money == 0 and career.build.same_as(main.BUILDS[0]) and main.vehicle.build.same_as(main.BUILDS[0]), "старт: 0 жетонов, трицикл")
	check(garage.can_drive() and not garage._drive.disabled, "на трицикле можно ехать")
	garage.set_option("wheel_count", 4)
	check(not garage.can_drive() and garage._drive.disabled and main.vehicle.wheels.size() == 4, "некупленное видно на машине, но ехать нельзя: «%s»" % garage._drive.text)
	main._leave_garage()
	check(garage.visible, "Tab тоже не выпускает")
	check(career.build.wheel_count == 3, "примерка не сохраняется")
	garage._revert.pressed.emit()
	check(garage.build.same_as(main.BUILDS[0]) and garage.can_drive(), "вернуть свою машину")
	garage.set_option("cargo_place", BuildData.CargoPlace.REAR)
	garage.set_option("drive", BuildData.Axles.FRONT)
	check(garage.can_drive(), "место груза и передний привод бесплатны")
	career.money = 600
	garage.set_option("wheel_count", 4)
	garage._drive.pressed.emit()
	check(career.money == 200 and garage.can_drive() and garage.visible and career.build.wheel_count == 4, "покупка: осталось %d" % career.money)
	career.money = 100
	garage.choose_preset(main.BUILDS[2])
	var sum := career.cost(garage.build)
	check(sum == 3500 + 2000 + 2300 + 2650 + 4000, "грузовик целиком: %d" % sum)
	check(not career.buy(garage.build) and career.money == 100, "без денег не продаёт")
	garage.choose_preset(main.BUILDS[0])
	garage.set_option("wheel_count", 4)
	# Колёса покупаются классом, а ставятся на любую ось.
	career.money = 850
	garage.set_option("rear_wheel", Garage.WHEELS[1])
	check(career.cost(garage.build) == 850, "легковые сзади: 850")
	garage.set_option("front_wheel", Garage.WHEELS[1])
	check(career.cost(garage.build) == 850, "спереди тоже: цена та же")
	garage._drive.pressed.emit()
	garage.set_option("front_wheel", Garage.WHEELS[0])
	check(garage.can_drive() and main.vehicle.wheels[0].data == Garage.WHEELS[0] and main.vehicle.wheels[-1].data == Garage.WHEELS[1], "спереди мото, сзади легковые")
	check(not garage._row_nodes["middle_wheel"][1].visible, "у четырёх колёс средней оси нет")
	garage.set_option("layout", Garage.LAYOUTS[0])
	check(garage.can_drive() and garage.build.capacity() == 6, "плоская укладка бесплатна, мест %d" % garage.build.capacity())
	garage.choose_preset(main.BUILDS[0])
	garage.set_option("wheel_count", 4)
	# На других картах всё открыто, своя машина не смешивается.
	main.select_route(main.TEST_GROUND)
	await physics_frame
	garage.choose_preset(main.BUILDS[0])
	garage.set_option("front_wheel", Garage.WHEELS[2])
	garage.set_option("middle_wheel", Garage.WHEELS[2])
	garage.set_option("rear_wheel", Garage.WHEELS[2])
	garage.set_option("wheel_count", 6)
	check(garage.build.problem().is_empty() and garage.build.middle_wheel == Garage.WHEELS[1] and garage._row_nodes["middle_wheel"][1].visible,
		"шесть колёс на короткой раме: между джиповыми встали легковые")
	garage.choose_preset(main.BUILDS[2])
	check(garage.can_drive() and not garage._money.is_visible_in_tree(), "на полигоне всё бесплатно")
	main.select_route(main.DELIVERY)
	await physics_frame
	check(main.vehicle.build.wheel_count == 4 and garage.can_drive(), "вернулись на карту: снова своя машина")
	main.select_route(main.TEST_GROUND)
	await physics_frame
	check(main.vehicle.build.same_as(main.BUILDS[2]), "и на полигоне прежняя сборка")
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
	main.garage.set_option("frame", Garage.FRAMES[1])
	main.garage._drive.pressed.emit()
	check(main.vehicle.cargo.count() == 3 and d.active == [other], "ящики переехали в новый кузов")
	main.garage.aboard = 13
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
	check(copy.money == 777 and copy.orders == 1 and copy.build.same_as(career.build) and copy.price("frame", Garage.FRAMES[1]) == 0
		and copy.price("frame", Garage.FRAMES[2]) > 0, "прогресс читается из файла")
	var file := FileAccess.open(Career.path, FileAccess.WRITE)
	file.store_string("[career]\nmoney=-5\nowned=[\"x\", 3]\n[build]\nframe=\"res://main.tscn\"\n")
	file.close()
	copy = Career.new()
	check(copy.money == 0 and copy.build.same_as(main.BUILDS[0]), "испорченный файл не ломает игру")
	main.garage.reset_pressed.emit()
	check(career.money == 0 and career.price("frame", Garage.FRAMES[1]) > 0 and main.vehicle.build.same_as(main.BUILDS[0]), "начать сначала")
	_check_old_saves()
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
	check(old.money == 300 and old.build.wheel_count == 4 and old.build.rear_wheel == Garage.WHEELS[2] and old.build.engine == Garage.ENGINES[1]
		and old.build.layout == Garage.LAYOUTS[1], "старое сохранение читается")
	check(old.price("front_wheel", Garage.WHEELS[1]) == 0 and old.price("engine", Garage.ENGINES[1]) == 0 and old.price("engine", Garage.ENGINES[2]) > 0,
		"прежние бесплатные детали остались у игрока")

func drive_now(seconds: float) -> void:
	car = main.vehicle
	car.handbrake = true
	await drive(seconds, 0, 0)

## Игрок берёт всё, что влезает, едет в ближайший нужный посёлок и покупает самое дешёвое. Время - по автопилоту.
func _curve() -> void:
	print("== Кривая: улучшение, цена, заказов на него, минут всего (целый груз / треть заказов с потерей)")
	for careful in [true, false]:
		main.career.reset()
		main.restart(main.BUILDS[0])
		main.parked = true # машина меняется, заказы остаются
		var d: Dispatcher = main.dispatcher
		var career: Career = main.career
		var town: Settlement = d.towns[0]
		var bought := 0
		var orders := 0
		var minutes := 0.0
		var steps: Array[int] = []
		var trips := 0
		while bought < Career.UPGRADES.size() and trips < 2000:
			trips += 1
			d.visit(town)
			for order in d.offers(town).duplicate():
				d.take(order)
			var next: Settlement = null
			for place in d.destinations():
				if not next or place.global_position.distance_to(town.global_position) < next.global_position.distance_to(town.global_position):
					next = place
			minutes += (next.global_position.distance_to(town.global_position) / 10.0 + 20.0) / 60.0
			town = next
			if not careful and trips % 3 == 0:
				var hurt: Order = d.for_town(town)[0]
				if hurt.left > 1:
					main.vehicle.cargo._lost[main.vehicle.cargo.boxes.filter(func(b): return main.vehicle.cargo.order_of(b) == hurt)[0]] = true
					hurt.left -= 1
			d.deliver(town)
			var row: Array = Career.UPGRADES[bought]
			if career.money >= row[2]:
				career.money -= row[2]
				career._owned[bought] = true
				if row[0] == "frame" or str(row[1]) == "high": # остальное на число мест не влияет
					var wider: BuildData = main.build.duplicate()
					wider.set(row[0], load("res://data/%ss/%s.tres" % [row[0], row[1]]))
					main._rebuild(wider)
				print("       %-22s %5d %4d %6.0f" % [row[3], row[2], career.orders - orders, minutes])
				steps.append(career.orders - orders)
				orders = career.orders
				bought += 1
		check(steps.size() == Career.UPGRADES.size() and steps[0] >= 2 and steps[-1] > steps[0] * 3, "заказов на первое улучшение %d, на последнее %d, всего %d" % [steps[0], steps[-1], orders])
