extends "res://tests/stage1.gd"
## Этап 2: любая сборка стоит, едет и рулит, не ломая физику.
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
	var tried := 0
	var lost := 0
	for build in all_builds():
		number += 1
		if number % parts != part:
			continue
		tried += 1
		BuildStore.save_build(build)
		lost += int(not BuildStore.load_build(main.BUILDS[0]).same_as(build))
		var bad := await _try_build(build)
		if bad:
			failed += 1
			print("  FAIL %s: %s" % [describe(build), bad])
	check(lost == 0, "сохранение и загрузка этих сборок")
	print("часть %d: сборок %d, ошибок %d" % [part, tried, failed])
	quit(mini(failed, 100))

## Все сочетания колёс по осям, моторов и ведущих осей, у пикапа ещё и с третьей осью: 2376. Рулевые оси, ковш, отсек - выборочно: их перебор по кругу
## сдвинут относительно остальных, поэтому каждый вариант встречается с разными деталями.
func all_builds() -> Array[BuildData]:
	var list: Array[BuildData] = []
	var bases: Array[BuildData] = []
	for frame in Garage.FRAMES:
		for third in [false, true] if frame.spare_axle else [false]:
			var base := BuildData.new()
			base.move_to(frame)
			base.set_third_axle(third)
			bases.append(base)
	for first in bases:
		var options: Array[BuildData] = [first]
		var masks := range(1, 8).filter(func(mask): return mask & first.axle_mask() == mask)
		for property: String in Array(first.axle_slots()) + ["engine", "drive"]:
			var next: Array[BuildData] = []
			for build in options:
				for part in masks if property == "drive" else (Garage.ENGINES if property == "engine" else Garage.WHEELS):
					var copy: BuildData = build.duplicate()
					copy.set(property, part)
					next.append(copy)
			options = next
		for i in options.size():
			if i % 3 == 1:
				options[i].steering = masks[i / 3 % masks.size()]
			if i % 7 == 3:
				options[i].plough = Garage.PLOUGHS[2]
			if i % 2: # половина сборок - с чужим отсеком; все сочетания отдельно гоняет tests/bays.gd
				options[i].bay = Garage.BAYS[i / 2 % 9]
		list.append_array(options)
	return list

func describe(b: BuildData) -> String:
	return "%s, отсек %s, %s, %s мотор, привод %d, руль %d, %s" % [b.frame.title, b.bay.title,
		"/".join(b.axle_wheels().map(func(w): return w.title)), b.engine.title, b.drive, b.steering, b.plough.title if b.plough else "без навески"]

## Пустая строка - сборка в порядке.
func _try_build(build: BuildData) -> String:
	main._rebuild(build)
	car = main.vehicle
	car.handbrake = true
	# Мастер предупредил, что с четырьмя ящиками нос задерёт: такой можно осесть на хвост и буксовать, но не ломать физику.
	var master := Master.new(car.plan, 4)
	var heavy_tail := master.most_boxes() < 4
	await drive(2.0, 0, 0)
	# Длинный салон автобуса на малой раме качается дольше, но тоже должен замереть.
	await drive(2.0, 0, 0, func(): return car.linear_velocity.length() < 0.05 and car.angular_velocity.length() < 0.05)
	if car.cargo.count() < 4:
		return "на стоянке осталось ящиков: %d" % car.cargo.count()
	if car.global_basis.y.y < 0.97 and not heavy_tail:
		return "на стоянке наклон %.0f°" % rad_to_deg(acos(car.global_basis.y.y))
	if not heavy_tail and (car.linear_velocity.length() > 0.05 or car.angular_velocity.length() > 0.05):
		return "на стоянке не успокоилась: %.2f м/с" % car.linear_velocity.length()
	for wheel in car.wheels:
		if not heavy_tail and (not wheel.grounded or wheel.load_force < 50.0):
			return "колесо не держит вес: %s" % str(car.wheels.map(func(w): return roundi(w.load_force / 9.8)))
		# Перегруженная подвеска может лечь на отбойник, но не продавить его.
		if wheel.compression > wheel.travel + 0.03:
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
	# Передний привод под чужим тяжёлым хвостом трогается вяло, и мастер это говорит. Чем дольше обещанный разгон, тем короче путь.
	var sprint := master.sprint(30.0)
	var least := 1.5 if sprint <= Master.SLOW else (1.0 if sprint <= Master.CRAWL else 0.3)
	if not way > (0.0 if heavy_tail else least):
		return "за 2 с проехала %.1f м" % way
	if state[2] < 0.7 and not heavy_tail:
		return "на прямой встала на дыбы: %.0f°" % rad_to_deg(acos(state[2]))
	await drive(1.0, 1, 1, watch)
	if not (state[0] < 30.0 and state[1] < 15.0) or not car.global_position.is_finite():
		return "взрыв физики: %.0f м/с, %.0f рад/с" % [state[0], state[1]]
	if car.global_position.y < main.track.ground(car.global_position.x, car.global_position.z) - 0.3:
		return "провалилась под землю"
	return ""

func _check_store() -> void:
	var fallback: BuildData = main.BUILDS[0]
	var file := FileAccess.open(BuildStore.path, FileAccess.WRITE)
	file.store_string("[build]\nframe=\"res://main.tscn\"\nengine=\"6\"\n")
	file.close()
	check(BuildStore.load_build(fallback) == fallback, "испорченное сохранение заменяется готовой сборкой")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BuildStore.path))
	check(BuildStore.load_build(fallback) == fallback, "без сохранения берётся готовая сборка")
	var garage: Garage = main.garage
	garage.choose(main.BUILDS[APC])
	garage.toggle_axle("drive", BuildData.Axle.FRONT)
	check(main.BUILDS[APC].drive == 7 and garage.build.drive == 6 and garage.build.title == "Своя сборка", "правка не портит готовую сборку")
	# На новую раму переезжает всё, что стояло: гараж ничего не меняет и не гасит.
	garage.set_option("frame", Garage.FRAMES[0])
	check(garage.build.engine == Garage.ENGINES[3] and garage.build.rear_wheel == Garage.WHEELS[2] and garage.build.drive == BuildData.Axle.REAR,
		"тук-тук после БТРа: дизель и джиповые колёса остались, привод родной")
	var cards := 0
	var silent := 0
	for place: String in garage.places():
		garage.open_place(place)
		for item in garage.shelf.items:
			item.button.mouse_entered.emit()
			cards += 1
			silent += int(item.button.disabled or not garage._preview.visible or garage._changes.text.length() < 2)
	garage.open_place("")
	check(cards == 27 and silent == 0, "серых карточек нет, у каждой подсказка: %d" % cards)
	garage.toggle_axle("drive", BuildData.Axle.REAR)
	check(garage.build.axles_of("drive") == BuildData.Axle.REAR, "последнюю ведущую ось не отключить")
	garage.toggle_axle("drive", BuildData.Axle.FRONT)
	garage.toggle_axle("drive", BuildData.Axle.REAR)
	check(garage.build.axles_of("drive") == BuildData.Axle.FRONT and main.vehicle.wheels[0].driven and not main.vehicle.wheels[1].driven, "передний привод")
	_check_old_options(fallback)
	garage.choose(main.BUILDS[JEEP])
	check(garage.build.title == "Джип" and main.vehicle.build == garage.build, "готовая сборка узнаётся, машина обновлена")

## До масок привод был 1 (зад) или 2 (все), рулевые 0 (перед) или 1 (перед и зад).
func _check_old_options(fallback: BuildData) -> void:
	for plan in [["tuktuk", 1, 0, 4, 1], ["jeep", 2, 1, 5, 5], ["apc", 1, 0, 6, 3], ["apc", 2, 1, 7, 5]]:
		var file := FileAccess.open(BuildStore.path, FileAccess.WRITE)
		file.store_string("[build]\nframe=\"res://data/frames/%s.tres\"\nwheel=\"res://data/wheels/jeep.tres\"\nengine=\"res://data/engines/jeep.tres\"\ndrive=%d\nsteering=%d\n" % plan.slice(0, 3))
		file.close()
		var old := BuildStore.load_build(fallback)
		check(old.drive == plan[3] and old.steering == plan[4] and old.engine == Garage.ENGINES[2], "старый привод и руль, %s: %d и %d" % [plan[0], old.drive, old.steering])
