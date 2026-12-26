extends "res://tests/fullload.gd"
## Отсеки на чужих рамах: все 81 сочетание стоят, едут и возят груз.
## godot --headless --path . --fixed-fps 60 --script res://tests/bays.gd -- 0 9
## Аргументы: номер части, число частей. Часть 0 проверяет ещё магазин и сохранение.
## Колёса, мотор и привод у каждой рамы - из её готовой сборки.

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var part := int(args[0]) if args else 0
	var parts := int(args[1]) if args.size() > 1 else 1
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.DELIVERY)
	await physics_frame
	if part == 0:
		_check_garage()
		_check_store()
		_check_third_axle()
		_check_shapes()
	var number := 0
	for preset: BuildData in main.BUILDS:
		for bay in Garage.BAYS:
			if number % parts == part:
				var build: BuildData = preset.duplicate()
				build.bay = bay
				build.title = "%s, отсек %s" % [preset.frame.title, bay.title]
				await _check(build)
			number += 1
	quit(failed)

func _put(build: BuildData, boxes: int) -> void:
	main.restart(build)
	main.horde.clear()
	car = main.vehicle
	car.place(_on_ground(Vector3(68, 0, 77)), Basis(Vector3.UP, -PI / 2.0))
	var order := Order.new()
	order.from = main.dispatcher.towns[0]
	order.to = main.dispatcher.towns[1]
	car.cargo.load_boxes(boxes, order)
	await drive(3.0, 0, 0) # высокая стопка на мягком хвосте успокаивается не сразу

## Доля веса на передней оси.
func _front() -> float:
	var loads := car.wheels.map(func(w): return w.load_force)
	return loads.slice(0, car.build.frame.axles[0].wheel_count()).reduce(func(a, b): return a + b) / loads.reduce(func(a, b): return a + b)

func _check(build: BuildData) -> void:
	print("== ", build.title)
	var plan := Blueprint.new(build)
	var master := Master.new(plan, 4)
	var most := master.most_boxes()
	print("       %d кг, ширина %.2f, свисает %.2f м. Мастер: %s" % [plan.mass, plan.width, plan.overhang(), master.verdict()])
	check(plan.cab.z + build.frame.body.length < plan.bed_z - build.bay.outside().y / 2.0, "кабина не входит в отсек")
	await _put(build, build.capacity())
	check(is_equal_approx(car.mass, build.dry_mass()) and car.cargo.capacity == build.bay.capacity(), "масса и места - от этого отсека")
	var slots: Array = main.horde.slots
	var apart := true
	for i in slots.size():
		for j in i:
			apart = apart and slots[i][0].distance_to(slots[j][0]) > 0.5
	check(slots.size() >= 2 and apart, "мест для зомби: %d" % slots.size())
	# Сколько разрешил мастер, столько машина и везёт; больше - задирает нос.
	if most < build.capacity():
		await drive(1.5, 1, 0)
		# Длинный хвост может и лечь на землю: тогда часть веса держит он, а не колёса.
		var on_wheels: float = car.wheels.reduce(func(sum, w): return sum + w.load_force, 0.0) / 9.8 / (car.mass + car.cargo.load_mass())
		check(_front() <= Master.LIGHT_NOSE or on_wheels < 0.9, "с полным кузовом (%d) на носу мало: %d%% веса, колёса держат %d%%" % [build.capacity(), roundi(_front() * 100.0), roundi(on_wheels * 100.0)])
		if most == 0: # салон автобуса на малой раме: ехать нельзя, и мастер говорит об этом прямо
			check("Хвост перевешивает" in master.verdict() and car.global_position.is_finite() and car.linear_velocity.length() < 15.0, "не возит ничего, мастер предупредил")
			return
		await _put(build, most)
	check(car.cargo.held() == most and car.global_basis.y.y > 0.97 and car.linear_velocity.length() < 0.1, "стоит: на ремнях %d из %d, наклон %.0f°" % [car.cargo.held(), most, rad_to_deg(acos(minf(car.global_basis.y.y, 1.0)))])
	check(car.wheels.all(func(w): return w.grounded and w.load_force > 50.0), "все колёса на земле, кг: %s" % [car.wheels.map(func(w): return roundi(w.load_force / 9.8))])
	await drive(3.0, 1, 0)
	var top := car.speed_kmh()
	await drive(2.0, -1, 0)
	check(top > 10.0 and car.cargo.held() == most, "разгон до %d км/ч и торможение: на ремнях %d" % [top, car.cargo.held()])
	# Кордон - Верхний с этим грузом, не быстрее, чем мастер разрешил в повороте.
	_join(["NorthWest", "NorthEast"])
	var safe := Master.new(plan, most).tips_at() / 3.6
	for i in speeds.size():
		speeds[i] = minf(speeds[i], safe)
	main.restart(build)
	main.horde.clear()
	car = main.vehicle
	car.place(_on_ground(path[1]), Basis(Vector3.UP, atan2(path[0].x - path[2].x, path[0].z - path[2].z)))
	var order := Order.new()
	order.from = main.dispatcher.towns[0]
	order.to = main.dispatcher.towns[1]
	car.cargo.load_boxes(most, order)
	at = 0
	var time := 0.0
	while at < path.size() - 3 and time < 120.0:
		await physics_frame
		time += 1.0 / 60.0
		_steer_along()
	check(at >= path.size() - 3 and car.cargo.count() >= most * 0.7, "до Верхнего за %d с, ящиков %d из %d" % [time, car.cargo.count(), most])

## Отсек продаётся вместе с рамой и дальше ставится на любую. Корпус - часть рамы, его не выбирают.
func _check_garage() -> void:
	var garage: Garage = main.garage
	var career: Career = main.career
	garage.set_option("bay", Garage.BAYS[APC])
	check(career.cost(garage.build) == 3500 and not garage.can_drive() and main.vehicle.cargo.capacity == 16, "отсек БТРа на тук-туке: нужна рама БТРа, «%s»" % garage._drive.text)
	check(not garage._row_nodes.has("body") and main.vehicle.plan.body == Garage.FRAMES[0].body, "корпус не выбирают: он от рамы")
	career.money = 3500
	garage._apply()
	garage._drive.pressed.emit()
	garage._drive.pressed.emit()
	check(career.money == 0 and garage.can_drive() and career.build.same_as(garage.build), "куплена рама БТРа, тук-тук едет с её отсеком")
	garage.set_option("frame", Garage.FRAMES[JEEP])
	check(main.vehicle.plan.body == Garage.FRAMES[JEEP].body and garage.build.bay == Garage.BAYS[APC], "сменили раму: корпус её, чужой отсек переехал")
	garage.choose(main.BUILDS[JEEP])
	garage.set_option("frame", Garage.FRAMES[0])
	check(garage.build.bay == Garage.BAYS[0], "а родной сменился на родной")
	garage.aboard = 9
	garage._apply()
	check(not garage.can_drive(), "девять ящиков в отсек на восемь не влезут")
	garage.aboard = 0
	career.reset()
	garage.choose(career.build)

## Третья ось пикапа: ставится вместе с колёсами, продаётся один раз, сохраняется, на других рамах не мешает.
func _check_third_axle() -> void:
	var garage: Garage = main.garage
	var career: Career = main.career
	var pickup: BuildData = main.BUILDS[6]
	career.reset()
	garage.choose(pickup)
	check(not garage.build.has_middle() and garage._row_nodes["middle_wheel"][1].visible, "пикап без третьей оси, но место под неё показано")
	var before := career.cost(garage.build)
	var mass := garage.build.dry_mass()
	garage.set_option("middle_wheel", Garage.WHEELS[2])
	check(garage.build.has_extra() and main.vehicle.wheels.size() == 6 and career.cost(garage.build) == before + 1550, "третья ось: шесть колёс, +1550 жетонов")
	check(is_equal_approx(garage.build.dry_mass(), mass + 60.0 + 60.0) and is_equal_approx(main.vehicle.plan.mass, garage.build.dry_mass()), "и +120 кг: мост и два колеса")
	check(not garage.build.same_as(pickup), "это уже не готовая сборка")
	garage.toggle_axle("drive", BuildData.Axle.MIDDLE)
	check(main.vehicle.wheels.all(func(w): return w.driven), "третья ось бывает ведущей")
	BuildStore.save_build(garage.build)
	check(BuildStore.load_build(pickup).same_as(garage.build), "третья ось сохраняется")
	garage.set_option("frame", Garage.FRAMES[JEEP])
	check(not garage.build.has_middle() and main.vehicle.wheels.size() == 4, "на джип она не переезжает")
	garage.choose(pickup)
	garage.set_option("middle_wheel", Garage.WHEELS[2])
	garage.set_option("middle_wheel", null)
	check(garage.build.same_as(pickup) and main.vehicle.wheels.size() == 4, "сняли - снова готовый пикап")
	garage.choose(main.BUILDS[APC])
	check(garage.build.has_middle() and career.missing(garage.build).all(func(i): return Career.UPGRADES[i][0] != "axle"), "у БТРа три оси свои")
	garage.choose(career.build)

## Чем новые рамы отличаются устройством.
func _check_shapes() -> void:
	var grips: Array = main.BUILDS.map(func(b): return Blueprint.new(b).grips().size())
	check(grips == [4, 6, 6, 6, 6, 4, 8, 10, 4], "мест для зомби: %s" % [grips])
	var kei: BuildData = main.BUILDS[1].duplicate()
	var low := Blueprint.new(kei)
	kei.engine = Garage.ENGINES[3]
	var high := Blueprint.new(kei)
	check(low.cab_lift == 0.0 and high.cab_lift > 0.1 and is_equal_approx(high.cab.y - low.cab.y, high.cab_lift) and high.lift == 0.0, "дизель под кабиной кея поднимает её на %.2f м, а груз нет" % high.cab_lift)
	var bus := Blueprint.new(main.BUILDS[7])
	check(is_equal_approx(bus.max_drive(1), bus.max_drive(0) * 2.0) and bus.width <= main.BUILDS[7].frame.width, "спаренные колёса автобуса тянут вдвое и не торчат")
	var sedan := Blueprint.new(main.BUILDS[2])
	check(range(10).filter(func(i): return sedan.on_rack(sedan.slot(i))) == [4, 5, 6, 7, 8, 9], "у седана шесть последних ящиков на крыше")

func _check_store() -> void:
	var build: BuildData = main.BUILDS[JEEP].duplicate()
	build.bay = Garage.BAYS[APC]
	BuildStore.save_build(build)
	check(BuildStore.load_build(main.BUILDS[0]).same_as(build), "чужой отсек сохраняется")
	# Раньше в сохранении был и корпус: теперь он от рамы.
	var file := ConfigFile.new()
	file.load(BuildStore.path)
	file.set_value(BuildStore.SECTION, "body", "res://data/bodies/tuktuk.tres")
	file.save(BuildStore.path)
	check(BuildStore.load_build(main.BUILDS[0]).same_as(build), "сохранение с чужим корпусом читается")
	# А ещё раньше не записывался и отсек.
	file.erase_section_key(BuildStore.SECTION, "bay")
	file.save(BuildStore.path)
	check(BuildStore.load_build(main.BUILDS[0]).same_as(main.BUILDS[JEEP]), "без записи об отсеке у рамы её родной")
