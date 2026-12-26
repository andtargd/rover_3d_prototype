extends "res://tests/stage1.gd"
## Этап 2: каждая разрешённая сборка стоит, едет и рулит, не ломая физику.
## godot --headless --path . --fixed-fps 60 --script res://tests/stage2.gd -- 0 8
## Аргументы: номер части и число частей. Части независимы, запускать их одновременно.

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var part := int(args[0]) if args else 0
	var parts := int(args[1]) if args.size() > 1 else 1
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.TEST_GROUND)
	await physics_frame
	if part == 0:
		_check_store()
	var number := 0
	var allowed := 0
	var stuck := 0
	for build in all_builds():
		number += 1
		if number % parts != part or not build.problem().is_empty():
			continue
		allowed += 1
		var bad := await _try_build(build)
		if bad:
			failed += 1
			print("  FAIL %s: %s" % [describe(build), bad])
	print("часть %d: сборок %d, ошибок %d" % [part, allowed, failed])
	quit(mini(failed, 100))

func all_builds() -> Array[BuildData]:
	var list: Array[BuildData] = []
	for frame in Garage.FRAMES:
		for engine in Garage.ENGINES:
			for count in [3, 4, 6]:
				for wheels in 27 if count == 6 else 9: # свой класс на каждой оси
					for i in 48:
						var build := BuildData.new()
						build.frame = frame
						build.front_wheel = Garage.WHEELS[wheels % 3]
						build.rear_wheel = Garage.WHEELS[wheels / 3 % 3]
						build.middle_wheel = Garage.WHEELS[wheels / 9]
						build.engine = engine
						build.wheel_count = count
						build.drive = i % 3
						build.steering = i / 3 % 2
						# Место груза есть только у куба и горы.
						var cargo := i / 6
						build.layout = Garage.LAYOUTS[[1, 1, 1, 2, 2, 2, 0, 3][cargo]]
						build.cargo_place = cargo % 3 if cargo < 6 else BuildData.CargoPlace.CENTER
						list.append(build)
	# Всех сочетаний около двадцати тысяч: проверяется каждое пятнадцатое, порядок перемешан с постоянным зерном.
	seed(5)
	list.shuffle()
	return list.slice(0, list.size() / 15)

func describe(b: BuildData) -> String:
	return "%s, %d x %s, %s мотор, привод %d, руль %d, груз %d %s" % [b.frame.title, b.wheel_count,
		"/".join(b.axle_wheels().map(func(w): return w.title)), b.engine.title, b.drive, b.steering, b.cargo_place, b.layout.title]

## Пустая строка - сборка в порядке.
func _try_build(build: BuildData) -> String:
	main._rebuild(build)
	car = main.vehicle
	car.handbrake = true
	await drive(2.0, 0, 0)
	if car.cargo.count() < 4:
		return "на стоянке осталось ящиков: %d" % car.cargo.count()
	if car.global_basis.y.y < 0.97:
		return "на стоянке наклон %.0f°" % rad_to_deg(acos(car.global_basis.y.y))
	if car.linear_velocity.length() > 0.05 or car.angular_velocity.length() > 0.05:
		return "на стоянке не успокоилась: %.2f м/с" % car.linear_velocity.length()
	for wheel in car.wheels:
		if not wheel.grounded or wheel.load_force < 50.0:
			return "колесо не держит вес: %s" % str(car.wheels.map(func(w): return roundi(w.load_force / 9.8)))
		# Перегруженная подвеска может лечь на отбойник, но не продавить его.
		if wheel.compression > wheel.data.travel + 0.03:
			return "подвеска пробита: %.2f м" % wheel.compression

	# Прямо две секунды, затем полный руль; следим за скоростью, вращением и перевёрнутостью.
	car.handbrake = false
	var from := car.global_position
	var state := [0.0, 0.0, 1.0]
	var watch := func():
		state[0] = maxf(state[0], car.linear_velocity.length())
		state[1] = maxf(state[1], car.angular_velocity.length())
		state[2] = minf(state[2], car.global_basis.y.y)
		return false
	await drive(2.0, 1, 0, watch)
	var way := car.global_position.distance_to(from)
	# Тяжёлая рама на одном ведущем мотоколесе трогается вяло (около 2 м) - это цена сборки, а не ошибка.
	if not way > 1.5:
		return "за 2 с проехала %.1f м" % way
	if state[2] < 0.7:
		return "на прямой встала на дыбы: %.0f°" % rad_to_deg(acos(state[2]))
	await drive(1.0, 1, 1, watch)
	if not (state[0] < 30.0 and state[1] < 15.0) or not car.global_position.is_finite():
		return "взрыв физики: %.0f м/с, %.0f рад/с" % [state[0], state[1]]
	if car.global_position.y < main.track.ground(car.global_position.x, car.global_position.z) - 0.3:
		return "провалилась под землю"
	return ""

func _check_store() -> void:
	var fallback: BuildData = main.BUILDS[0]
	var lost := 0
	for build in all_builds():
		if build.problem().is_empty() and randi() % 10 == 0:
			BuildStore.save_build(build)
			lost += int(not BuildStore.load_build(fallback).same_as(build))
	check(lost == 0, "сохранение и загрузка сборок")
	var file := FileAccess.open(BuildStore.path, FileAccess.WRITE)
	file.store_string("[build]\nframe=\"res://main.tscn\"\nwheel_count=\"6\"\n")
	file.close()
	check(BuildStore.load_build(fallback) == fallback, "испорченное сохранение заменяется готовой сборкой")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BuildStore.path))
	check(BuildStore.load_build(fallback) == fallback, "без сохранения берётся готовая сборка")
	var garage: Garage = main.garage
	garage.choose(main.BUILDS[2])
	garage.set_option("wheel_count", 4)
	check(main.BUILDS[2].wheel_count == 6 and garage.build.title == "Своя сборка", "правка не портит готовую сборку")
	garage.choose(main.BUILDS[1])
	check(garage.build.title == "Багги" and main.vehicle.build == garage.build, "готовая сборка узнаётся, машина обновлена")
