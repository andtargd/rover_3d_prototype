extends "res://tests/sandbox.gd"
## Доставка: автопилот по новым дорогам, заказы, ремни.
## godot --headless --path . --fixed-fps 60 --script res://tests/delivery.gd -- 0 7
## Часть 0 проверяет ещё карту и менеджер заказов, части 1-9 - ремни готовых сборок.

const OUTER_TRIPS := [
	["NorthWest", "NorthEast"],                 # Кордон - Верхний
	["EastNorth", "EastSouth"],                 # Верхний - Солёный Брод
	["SouthEast", "SouthWest"],                 # Солёный Брод - Ржавка
	["WestSouth", "WestNorth"],                 # Ржавка - Кордон
	["LinkKordon"], ["LinkVerhniy"], ["LinkBrod"], ["LinkRzhavka"],
	["-LinkWest"], ["LinkEast"],
	["LinkNorth"], ["LinkSouth"],
	["-CanyonNorth", "Canyon", "CanyonSouth"],  # всё ущелье насквозь
]

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var part := int(args[0]) if args else 0
	var parts := int(args[1]) if args.size() > 1 else 1
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	var before := Time.get_ticks_msec()
	main.select_route(main.DELIVERY)
	await physics_frame
	if part == 0:
		print("Загрузка карты: %d мс" % (Time.get_ticks_msec() - before))
		await _check_towns()
		await _check_orders()
	elif part <= main.BUILDS.size():
		await _check_straps(part - 1)
	for number in OUTER_TRIPS.size() * main.BUILDS.size():
		if number % parts == part:
			await _trip(OUTER_TRIPS[number % OUTER_TRIPS.size()], number / OUTER_TRIPS.size())
	quit(failed)

## Полный кузов в чужой посёлок.
func _load_car() -> void:
	var order := Order.new()
	order.from = main.dispatcher.towns[0]
	order.to = main.dispatcher.towns[1]
	car.cargo.load_boxes(car.cargo.capacity, order)

func _check_towns() -> void:
	main.restart(main.BUILDS[0])
	var towns: Array = main.track.settlements()
	check(main.track.half * 2 == 600 and towns.size() == 4, "карта 600 м, посёлков %d" % towns.size())
	for town: Settlement in towns:
		var low := INF
		var high := -INF
		for i in 16:
			var at := town.position + Vector3(sin(i * TAU / 16), 0, cos(i * TAU / 16)) * 13.0
			low = minf(low, main.track.ground(at.x, at.z))
			high = maxf(high, main.track.ground(at.x, at.z))
		var houses := town.find_children("*", "StaticBody3D", false, false).size()
		check(high - low < 1.0 and houses >= 5, "%s: перепад двора %.2f м, построек %d" % [town.title, high - low, houses])
	check(main.dispatcher.town_at(main.vehicle.global_position) == towns[0], "старт во дворе посёлка")

func _check_orders() -> void:
	main.restart(main.BUILDS[APC])
	car = main.vehicle
	car.handbrake = true
	await drive(1.0, 0, 0)
	var d: Dispatcher = main.dispatcher
	var home: Settlement = d.towns[0]
	check(car.cargo.count() == 0 and car.cargo.capacity == 16, "кузов пуст, мест %d" % car.cargo.capacity)
	main.open_orders()
	check(main.orders.visible and d.offers(home).size() == 4, "во дворе открываются заказы: %d" % d.offers(home).size())
	check(d.offers(home).all(func(o): return o.to != home), "заказы только в другие посёлки")
	var first: Order = d.offers(home)[0]
	d.take(first)
	check(d.active == [first] and car.cargo.count() == first.boxes and d.target == first.to, "взят заказ: ящиков %d" % first.boxes)
	var big := Order.new()
	big.from = home
	big.to = first.to
	big.boxes = 17 - first.boxes
	d.offers(home).append(big)
	d.take(big)
	check(not d.active.has(big), "лишнее в кузов не взять")
	d.offers(home).erase(big)
	var second: Order = d.offers(home).filter(func(o): return o.to != first.to)[0]
	d.take(second)
	await drive(1.0, 0, 0)
	check(car.cargo.held() == first.boxes + second.boxes, "все ящики на ремнях: %d" % car.cargo.held())
	main.orders.close()
	# Чужой посёлок ничего не принимает.
	check(d.deliver(home) == 0 and d.active.size() == 2, "в своём посёлке сдавать нечего")
	car.place(_on_ground(first.to.position), Basis.IDENTITY)
	await drive(1.0, 0, 0)
	main.open_orders()
	main.orders.deliver()
	check(d.delivered == 1 and d.delivered_boxes == first.boxes and car.cargo.count() == second.boxes and d.target == second.to,
		"сдан первый, второй едет дальше, стрелка на него")
	check(d.offers(first.to).size() == 4, "в новом посёлке полная доска")
	main.orders.close()
	# Потерять все ящики - заказ провален.
	for box in car.cargo.boxes.duplicate():
		box.global_position += Vector3(6, 1, 0)
	await drive(1.0, 0, 0)
	check(d.active.is_empty() and d.lost_orders == 1 and d.target == null, "заказ без ящиков провален")
	car.place(_on_ground(Vector3(0, 0, -220)), Basis.IDENTITY)
	main.open_orders()
	check(not main.orders.visible, "вне посёлка заказы не открыть")
	main.restart(main.BUILDS[APC])
	check(d.delivered == 0 and d.active.is_empty(), "новый заезд: всё сброшено")

## Полный кузов: стоянка, разгон, торможение, поворот; потом удар в стену.
func _check_straps(index: int) -> void:
	print("Ремни: ", main.BUILDS[index].title)
	var full := 0
	for run in ["stand", "gas", "turn", "hit10", "hit25", "hit40"]:
		main.restart(main.BUILDS[index])
		main.horde.clear()
		car = main.vehicle
		full = car.cargo.capacity
		# Ровная соль озера: чистая прямая.
		car.place(_on_ground(Vector3(68, 0, 77)), Basis(Vector3.UP, -PI / 2.0))
		_load_car()
		await drive(1.0, 0, 0)
		match run:
			"stand":
				# Высокая стопка успокаивается не сразу: в зависимости от места бывает до 0,2 м/с, потом ноль.
				var shake := 0.0
				for i in 120:
					await physics_frame
					for box in car.cargo.boxes:
						shake = maxf(shake, (box.linear_velocity - car.linear_velocity).length())
				check(car.cargo.held() == full and shake < 0.25, "стоянка: на ремнях %d из %d, дрожание %.3f м/с" % [car.cargo.held(), full, shake])
			"gas":
				await drive(3.0, 1, 0)
				var top := car.speed_kmh()
				await drive(2.0, -1, 0)
				check(car.cargo.held() == full, "разгон до %.0f км/ч и торможение: %d из %d" % [top, car.cargo.held(), full])
			"turn":
				await drive(2.0, 1, 0)
				await drive(2.0, 0.6, 1)
				var lean := rad_to_deg(car.global_basis.y.angle_to(Vector3.UP))
				print("       полный руль: на ремнях %d из %d, крен %.0f°" % [car.cargo.held(), full, lean])
			_:
				var speed := float(run.trim_prefix("hit"))
				var wall := Rock.new()
				wall.size = Vector3(2, 3, 12)
				main.track.add_child(wall)
				wall.position = _on_ground(Vector3(68.0 + 9.0, 0, 77))
				car.linear_velocity = -car.global_basis.z * speed / 3.6
				for box in car.cargo.boxes:
					box.linear_velocity = car.linear_velocity
				await drive(3.0, 0, 0)
				wall.queue_free()
				var left := car.cargo.count()
				# Кабина и борта держат часть ящиков, но с ремней сильный удар срывает.
				check(left == full if speed < 15.0 else car.cargo.held() < full if speed > 30.0 else true, "удар %d км/ч: осталось %d из %d, на ремнях %d" % [speed, left, full, car.cargo.held()])
