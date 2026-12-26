extends "res://tests/zombies.gd"
## Навески: гараж и сохранение, подъёмы, удар по зомби, шипы, ковш, дороги песочницы.
## godot --headless --path . --fixed-fps 60 --script res://tests/ploughs.gd -- 0 9
## Аргументы: номер части и число частей. Проверки независимы, части запускать одновременно.

const NAMES := ["без", "клин", "шипы", "ковш"]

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
	var checks: Array[Callable] = [_garage, _spikes, _wedge, _scoop_rules]
	for build in main.BUILDS.size():
		checks.append_array([_hills.bind(build), _ram_table.bind(build), _scoop.bind(build), _stand.bind(build)])
	for i in checks.size():
		if i % parts == part:
			await checks[i].call()
	quit(failed)

## Готовая сборка с навеской: 0 - без неё, дальше клин, шипы, ковш.
func fit(build: int, kind: int, x := 0.0, z := 0.0, yaw := 0.0) -> void:
	plough = Garage.PLOUGHS[kind - 1] if kind else null
	await spawn(build, x, z, yaw)

func _garage() -> void:
	print("== Гараж")
	var garage: Garage = main.garage
	garage.choose(main.BUILDS[JEEP])
	garage.set_option("plough", Garage.PLOUGHS[2])
	check(main.vehicle.build.plough == Garage.PLOUGHS[2] and garage.build.title == "Джип", "ковш ставится, сборка узнаётся")
	check(is_equal_approx(main.vehicle.mass, main.BUILDS[JEEP].dry_mass() + 120.0), "масса выросла на 120 кг")
	check(main.BUILDS[JEEP].plough == null, "готовая сборка не испорчена")
	garage.choose_preset(main.BUILDS[APC])
	check(garage.build.plough == Garage.PLOUGHS[2], "смена сборки сохраняет навеску")
	check(BuildStore.load_build(main.BUILDS[0]).plough == Garage.PLOUGHS[2], "навеска сохраняется в файл")
	garage.set_option("plough", null)
	check(BuildStore.load_build(main.BUILDS[0]).plough == null, "снятая навеска тоже")
	var file := ConfigFile.new()
	file.load(BuildStore.path)
	file.erase_section_key("build", "plough")
	file.save(BuildStore.path)
	var old := BuildStore.load_build(main.BUILDS[0])
	check(old.same_as(main.BUILDS[APC]) and old.plough == null, "старое сохранение без навески читается")

## Стоит на колёсах и не роняет груз с любой навеской.
func _stand(build: int) -> void:
	print("== Стоянка")
	for kind in [1, 2, 3]:
		await fit(build, kind)
		car.handbrake = true
		await wait(1.5)
		var low := INF
		for wheel in car.wheels:
			low = minf(low, wheel.load_force / 9.8)
		var tilt := rad_to_deg(car.global_basis.y.angle_to(Vector3.UP))
		check(low > 5.0 and tilt < 6.0 and car.cargo.count() == 4 and car.linear_velocity.length() < 0.05,
			"%s + %s: наклон %.1f°, на колесе от %d кг, центр масс z %.2f" % [main.build.title, NAMES[kind], tilt, low, car.loaded_center().z])

func _hills(build: int) -> void:
	print("== Подъёмы, ", main.BUILDS[build].title)
	for kind in 4:
		var line := ""
		for lane in [[-13.0, 15], [0.0, 22], [13.0, 30]]:
			await fit(build, kind, lane[0], -13)
			var time := await drive(12.0, 1, 0, func(): hold_line(true, lane[0], 0); return car.global_position.z < -47.0)
			line += "  %d°: %s" % [lane[1], "%.1f с" % time if time < 12.0 else "нет (z=%.0f)" % car.global_position.z]
			if lane[1] == 15:
				check(time < 12.0, "%s: пологий подъём берёт" % NAMES[kind])
		print("       %s%s" % [NAMES[kind], line])

func _ram_table(build: int) -> void:
	print("== Удар: 18 и 40 км/ч")
	var names := {Zombie.State.DEAD: "погиб", Zombie.State.FALL: "отброшен", Zombie.State.CARRIED: "в навеске"}
	for kind in 4:
		var line := ""
		for speed in [5.0, 11.0]:
			await fit(build, kind, 0, 8)
			var zombie := put(0, 1.5)
			push(speed)
			car.throttle = 1.0
			var before: float = speed
			for i in 120:
				before = car.linear_velocity.length()
				await physics_frame
				if zombie.state not in [Zombie.State.STAND, Zombie.State.NOTICE, Zombie.State.RUN]:
					break
			line += "  %s, скорость -%d%%, прочность %d" % [names.get(zombie.state, "?%d" % zombie.state), roundi((1.0 - car.linear_velocity.length() / before) * 100.0), car.health]
			if kind > 0:
				check(car.health == 100.0 and zombie.state == [0, Zombie.State.FALL, Zombie.State.CARRIED, Zombie.State.CARRIED][kind],
					"%s + %s, %d км/ч" % [main.build.title, NAMES[kind], roundi(speed * 3.6)])
		print("       %s, %s:%s" % [main.build.title, NAMES[kind], line])

## Поставить зомби в ряд перед носом и проехать.
func _line_up(count: int, gap := 4.0) -> void:
	for i in count:
		put(0.3 * (i % 3 - 1), car.position.z - 6.0 - i * gap)
	push(9.0)

func _spikes() -> void:
	print("== Шипы")
	await fit(JEEP, 2, 0, 20)
	_line_up(5)
	await drive(4.0, 1.0, 0.0)
	check(main.horde.carried.size() == 3, "застряло тел: %d" % main.horde.carried.size())
	check(main.horde.killed >= 3 and car.health < 100.0, "забитые шипы не защищают: сбито %d, прочность %.0f" % [main.horde.killed, car.health])
	await drive(1.0, -1.0, 0.0)
	check(main.horde.carried.size() == 3, "на торможении держатся")
	var time := await drive(5.0, -1.0, 0.0, func(): return main.horde.carried.is_empty())
	check(main.horde.carried.is_empty(), "задний ход сбросил за %.1f с" % time)

func _scoop(build: int) -> void:
	print("== Ковш")
	# Стена WallB: x=-34, z=-4.7. Едем к ней с востока.
	await fit(build, 3, -14, -4.7, 90)
	for i in 3:
		put(-20 - i * 2.0, -4.7 + 0.4 * (i - 1))
	push(6.0)
	var most := [0]
	await drive(5.0, 1.0, 0.0, func(): hold_line(false, -4.7, 90); most[0] = maxi(most[0], main.horde.carried.size()); return main.horde.killed > 0)
	check(most[0] == 3 and main.horde.killed == 3 and car.health == 100.0, "%s: сгрёб %d, раздавил о скалу %d, прочность %.0f" % [main.build.title, most[0], main.horde.killed, car.health])

func _scoop_rules() -> void:
	await fit(JEEP, 3, 0, 20)
	_line_up(4)
	await drive(3.0, 1.0, 0.0)
	check(main.horde.carried.size() == 3 and car.health == 100.0, "больше трёх не входит, машина цела")
	car.handbrake = true
	await drive(3.0, 0.0, 0.0)
	await wait(3.5)
	check(main.horde.carried.is_empty(), "стоящая машина: вылезли")
	await wait(4.0)
	check(main.horde.hanging() > 0, "и снова напали: висят %d" % main.horde.hanging())
	await fit(JEEP, 3, 0, 20)
	_line_up(2)
	await drive(2.0, 1.0, 0.0)
	main._return_to_checkpoint()
	check(main.horde.carried.is_empty(), "R опустошает ковш")

func _wedge() -> void:
	print("== Клин")
	await fit(JEEP, 1, 0, 24)
	_line_up(5)
	await drive(4.0, 1.0, 0.0)
	var aside := 0
	for zombie: Zombie in main.horde.zombies:
		aside += int(absf(zombie.position.x) > 1.5)
	check(car.health == 100.0 and main.horde.hanging() == 0 and aside >= 4, "строй из пяти: в стороны %d, на %d км/ч" % [aside, roundi(car.speed_kmh())])
