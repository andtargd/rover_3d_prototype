extends "res://tests/career.gd"
## Гараж-свалка: голая рама, места на машине, полки, память по рамам, свои сборки с именами.
## godot --headless --path . --fixed-fps 60 --script res://tests/garage.gd -- 0
## Части независимы, запускать одновременно: 0 - свободные карты, 1 - доставка, 2 - места всех рам и мышь.

var garage: Garage

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var part := int(args[0]) if args else 0
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	garage = main.garage
	match part:
		0: await _check_bare()
		1: await _check_career()
		2: await _check_places()
	quit(failed)

func _check_bare() -> void:
	print("== Голая рама")
	var jeep := Garage.FRAMES[JEEP]
	garage.pick_frame(jeep)
	check(garage.build.empty_slots() == ["front_wheel", "rear_wheel", "engine"] and garage.build.bay == jeep.own_bay, "новая рама: без колёс и мотора, отсек свой")
	check(main.vehicle.on_stands() and main.vehicle.freeze and main.vehicle.cargo.count() == 0, "стоит на козлах, без груза")
	var height: float = main.vehicle.global_position.y
	for i in 60:
		await physics_frame
	check(is_equal_approx(main.vehicle.global_position.y, height), "и не падает")
	check(not garage.can_drive() and garage._drive.disabled, "ехать нельзя: «%s»" % garage._drive.text)
	main._leave_garage()
	check(garage.visible, "Tab тоже не выпускает")
	check(BuildStore.load_build(main.BUILDS[1]).same_as(main.BUILDS[0]), "в сохранении осталась прошлая машина")
	garage.save_as("Голая")
	check(BuildStore.book().named.is_empty(), "голую раму под именем не сохранить")
	garage.set_option("engine", Garage.ENGINES[1])
	check(main.vehicle.on_stands() and garage._drive.text == "Не хватает: колёс", "мотор стоит: «%s»" % garage._drive.text)
	garage.fit_out()
	check(garage.can_drive() and garage.build.engine == Garage.ENGINES[1] and garage.build.rear_wheel == Garage.WHEELS[0], "колёса сняты с тук-тука, мотор остался новый")
	check(not main.vehicle.on_stands() and not main.vehicle.freeze and main.vehicle.cargo.count() == 4, "машина на своих колёсах, груз в кузове")
	for frame in Garage.FRAMES: # каждая рама встаёт на козлы и собирается
		var book := BuildStore.book()
		book.forget_frames()
		garage.choose(main.BUILDS[0] if frame != Garage.FRAMES[0] else main.BUILDS[1])
		garage.pick_frame(frame)
		var bare: bool = main.vehicle.on_stands() and garage.build.empty_slots().size() == frame.axles.size() + 1
		await physics_frame
		garage.fit_out()
		check(bare and garage.can_drive() and garage.build.axles_of("drive") == frame.own_drive, "%s: голая рама и сборка" % frame.title)

	print("== Память по рамам")
	garage.choose(main.BUILDS[JEEP])
	garage.set_option("engine", Garage.ENGINES[3])
	garage.pick_frame(Garage.FRAMES[0])
	garage.pick_frame(jeep)
	check(garage.build.engine == Garage.ENGINES[3] and garage.can_drive(), "джип вернулся с дизелем")
	garage.choose_preset(main.BUILDS[JEEP])
	garage.pick_frame(Garage.FRAMES[0])
	garage.pick_frame(jeep)
	check(garage.build.engine == Garage.ENGINES[3], "готовая сборка свою не вытесняет")

	print("== Свои сборки")
	garage.save_as("Дизельный зверь")
	garage.set_option("bay", Garage.BAYS[APC])
	check(garage.build.title == "Своя сборка", "изменённая машина имя теряет")
	garage.save_as("Второй")
	garage.choose(BuildStore.book().named[0])
	check(garage.build.title == "Дизельный зверь" and garage.build.bay == Garage.BAYS[JEEP] and garage.can_drive(), "своя сборка возвращается целиком")
	garage.set_option("plough", Garage.PLOUGHS[0])
	garage.save_as("Дизельный зверь")
	check(BuildStore.book().named.size() == 2 and BuildStore.book().named[0].plough == Garage.PLOUGHS[0], "то же имя перезаписывает")
	var copy := BuildBook.new()
	var file := ConfigFile.new()
	file.load(BuildStore.path)
	copy.read(file)
	check(copy.named.map(func(b): return b.title) == ["Дизельный зверь", "Второй"] and copy.named[1].bay == Garage.BAYS[APC], "имена и детали читаются из файла")
	check(copy.of(jeep) != null and copy.of(jeep).engine == Garage.ENGINES[3], "и машины по рамам тоже")
	garage.erase(BuildStore.book().named[1])
	check(BuildStore.book().named.size() == 1, "стёрта")

func _check_career() -> void:
	print("== Доставка")
	main.select_route(main.DELIVERY)
	await physics_frame
	var career: Career = main.career
	var jeep := Garage.FRAMES[JEEP]
	garage.pick_frame(jeep)
	check(main.vehicle.on_stands() and career.cost(garage.build) == 600 and garage._drive.disabled, "некупленная рама голая: «%s»" % garage._drive.text)
	garage.fit_out()
	check(career.build.frame == Garage.FRAMES[0], "примерка не сохраняется")
	garage._revert.pressed.emit()
	garage.pick_frame(jeep)
	check(main.vehicle.on_stands(), "и не запоминается")
	career.money = 600
	garage._apply()
	garage._drive.pressed.emit()
	check(career.money == 0 and career.price("frame", jeep) == 0 and career.build.is_whole(), "куплена голой, своей машиной остаётся тук-тук")
	check(garage._drive.disabled and garage._fit.visible, "теперь нужны детали: «%s»" % garage._drive.text)
	garage._fit.pressed.emit()
	check(garage.can_drive() and career.build.frame == jeep, "одно нажатие - и джип едет на том, что есть")
	garage.pick_frame(Garage.FRAMES[0])
	garage.pick_frame(jeep)
	check(garage.can_drive() and Career.new().book.of(jeep).same_as(garage.build), "обе машины в гараже и в файле")
	garage.save_as("Нищий джип")
	check(BuildStore.book().named.size() == 1 and BuildStore.load_build(main.BUILDS[1]).same_as(main.BUILDS[0]), "имя общее для всех карт, машина свободных карт не тронута")
	for place: String in garage.places():
		garage.open_place(place)
		garage.shelf.items.map(func(item): garage.hint(item))
	garage.open_place("rear_wheel")
	check(garage.shelf.items.filter(func(item): return item.value is WheelData).map(func(item): return item.price) == [0, 700, 1700], "цены колёс на полке")
	check(garage.shelf.items.filter(func(item): return item.property == "steering")[0].price == 1400, "и рулевых тяг")
	garage.reset_pressed.emit()
	garage.pick_frame(jeep)
	check(main.vehicle.on_stands() and BuildStore.book().named.size() == 1, "начали сначала: джипа нет, имена остались")

## Места видны и нажимаются у каждой машины, с любой стороны.
func _check_places() -> void:
	print("== Места и мышь")
	for build: BuildData in main.BUILDS:
		garage.choose(build)
		await process_frame
		var want := ["front_wheel", "rear_wheel", "engine", "bay", "plough"] + (["middle_wheel"] if build.has_middle() or build.frame.spare_axle else [])
		var got: Array = garage._places._chips.keys()
		got.sort()
		want.sort()
		var seen := {}
		var apart := true
		for turn in 8:
			garage._angle.x = turn * PI / 4.0
			await process_frame
			var chips: Array = garage._places._chips.values()
			for a: Button in chips:
				for b: Button in chips:
					apart = apart and (a == b or not a.get_rect().intersects(b.get_rect()))
			for x in range(0, 900, 12):
				for y in range(170, 700, 12):
					seen[garage._places.at(Vector2(x, y))] = true
		check(got == want and want.all(func(slot): return seen.has(slot) or slot == "engine"), "%s: места на машине, мышью достаются %s" % [build.title, seen.keys().filter(func(s): return s != "")])
		check(apart, "%s: подписи не наезжают друг на друга" % build.title)
	# Во встроенном шрифте есть не всё, а в браузере недостающее подставить нечем: знаки в подсказках должны быть свои или картинкой.
	var strange := {}
	for frame in Garage.FRAMES:
		garage.pick_frame(frame)
		garage.fit_out()
		for place: String in garage.places():
			garage.open_place(place)
			for item in garage.shelf.items:
				for letter in Shelf.painted(garage.hint(item) + garage._verdict.text + garage._stats.text, Color.WHITE, 12):
					if letter != "\n" and not ThemeDB.fallback_font.has_char(letter.unicode_at(0)):
						strange[letter] = true
	check(strange.is_empty(), "все знаки есть в шрифте %s" % [strange.keys()])
	garage.open_place("")
	garage.choose(main.BUILDS[JEEP])
	garage._angle.x = -2.5
	await process_frame
	await process_frame
	var spot: Vector2 = garage._places._anchors["front_wheel"]
	_mouse(spot, spot)
	check(garage._place == "front_wheel" and garage.shelf.visible and not garage.saved.visible, "нажали на колесо - открылась полка")
	_mouse(spot, spot + Vector2(90, 0))
	check(garage._place == "front_wheel", "потянули мышь - машина повернулась, полка та же")
	garage.pick_frame(Garage.FRAMES[6])
	garage.fit_out()
	garage.open_place("middle_wheel")
	garage.set_option("middle_wheel", Garage.WHEELS[2])
	check(garage.shelf.items.any(func(item): return item.property == "drive"), "третья ось: появились «ведущая» и «рулевая»")
	garage.pick_frame(Garage.FRAMES[JEEP])
	check(garage._place == "", "у джипа средней оси нет - полка закрылась")
	var line: LineEdit = garage.saved.name_line
	line.grab_focus()
	for key in [KEY_5, KEY_TAB]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.unicode = 53 if key == KEY_5 else 0
		event.pressed = true
		root.push_input(event)
	check(garage.visible and garage.build.frame == Garage.FRAMES[JEEP] and line.text == "5" and not line.has_focus(), "цифра и Tab в строке имени игру не трогают")

## Нажать в одной точке, отпустить в другой.
func _mouse(from: Vector2, to: Vector2) -> void:
	_press(from, true)
	if to != from:
		var move := InputEventMouseMotion.new()
		move.position = to
		move.relative = to - from
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(move, true)
	_press(to, false)

func _press(at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	event.position = at
	event.pressed = down
	root.push_input(event, true)
