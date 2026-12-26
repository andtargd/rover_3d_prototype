extends "res://tests/stage1.gd"
## Зомби: чувства, погоня, удар, вис, прочность, расстановка в песочнице.
## godot --headless --path . --fixed-fps 60 --script res://tests/zombies.gd -- 0 6
## Аргументы: номер части и число частей. Проверки независимы, части запускать одновременно.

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
	var checks := [_senses, _chase, _ram, _hang, _health, _sandbox]
	for i in checks.size():
		if i % parts == part:
			await checks[i].call()
	quit(failed)

## Зомби в точке, лицом к машине или спиной.
func put(x: float, z: float, facing := true) -> Zombie:
	var way := car.global_position - Vector3(x, 0, z)
	return main.horde.add(Vector3(x, 0, z), atan2(-way.x, -way.z) + (0.0 if facing else PI))

## Разогнать машину сразу вместе с ящиками.
func push(speed: float) -> void:
	car.linear_velocity = -car.global_basis.z * speed
	for box in car.cargo.boxes:
		box.linear_velocity = car.linear_velocity

func wait(seconds: float) -> void:
	for i in int(seconds * 60):
		await physics_frame

func _senses() -> void:
	print("== Чувства")
	for plan in [["видит перед собой за 25 м", 25.0, true, 0.0, true], ["не видит за 40 м", 40.0, true, 0.0, false],
			["спиной не замечает за 15 м", 15.0, false, 0.0, false], ["спиной слышит вблизи 7 м", 7.0, false, 0.0, true],
			["спиной слышит полный газ за 15 м", 15.0, false, 1.0, true]]:
		await spawn(0, 0, 0)
		car.handbrake = true
		var zombie := put(0, plan[1], plan[2])
		if plan[3] > 0.0:
			car._gas = 1.0
			car.throttle = 1.0
		await wait(0.5)
		check((zombie.state != Zombie.State.STAND) == plan[4], plan[0])
	# Стена WallB стоит на x=-34, z=-4.7.
	await spawn(0, -46.0 + 5.0, -4.7)
	car.handbrake = true
	var hidden := put(-24, -4.7)
	await wait(0.5)
	check(hidden.state == Zombie.State.STAND, "за скалой не видит")
	await spawn(0, 0, 0)
	var first := put(0, 25)
	var second := put(3, 26, false)
	await wait(0.5)
	check(first.state != Zombie.State.STAND and second.state != Zombie.State.STAND, "будит соседа, стоящего спиной")

func _chase() -> void:
	print("== Погоня")
	await spawn(0, 0, 0)
	car.handbrake = true
	var zombie := put(0, 25)
	var time := 0.0
	while zombie.state != Zombie.State.HANG and time < 12.0:
		await physics_frame
		time += 1.0 / 60.0
	check(time > 4.0 and time < 8.0, "25 м до стоящей машины: %.1f с" % time)
	# Через проезды: между ними и машиной сплошные стены.
	await spawn(0, -40, -4.7)
	car.handbrake = true
	zombie = put(-26, -4.7)
	zombie.notice()
	time = 0.0
	while zombie.state != Zombie.State.HANG and time < 20.0:
		await physics_frame
		time += 1.0 / 60.0
	check(zombie.state == Zombie.State.HANG, "обошёл скалу: %.1f с, (%.0f, %.0f)" % [time, zombie.position.x, zombie.position.z])
	await spawn(JEEP, 0, 0)
	zombie = put(0, 12)
	zombie.notice()
	await drive(5.0, 1.0, 0.0)
	check(zombie.state == Zombie.State.RUN and zombie.position.distance_to(car.position) > 15.0, "по ровному от него уезжают")
	car.place(Vector3(70, main.track.ground(70, 70), 70), Basis.IDENTITY)
	await wait(9.5)
	check(zombie.state == Zombie.State.STAND, "потерял машину и встал")

func _ram() -> void:
	print("== Удар")
	for index in main.BUILDS.size():
		await spawn(index, 0, 12)
		var zombie := put(0, 5)
		push(11.0)
		var before := 0.0
		for i in 120:
			before = car.linear_velocity.length()
			await physics_frame
			if zombie.state == Zombie.State.DEAD:
				break
		var after := car.linear_velocity.length()
		check(zombie.state == Zombie.State.DEAD and car.health == 98.0, "%s, 40 км/ч: погиб, скорость -%.0f%%, прочность %.0f" % [
			main.build.title, (1.0 - after / before) * 100.0, car.health])
	await spawn(JEEP, 0, 6)
	var tough := put(0, 0)
	push(5.0)
	for i in 120:
		await physics_frame
		if tough.state == Zombie.State.FALL:
			break
	check(tough.state == Zombie.State.FALL and car.health == 100.0, "18 км/ч: упал, машина цела")
	car.handbrake = true
	await wait(2.6)
	check(tough.state in [Zombie.State.RUN, Zombie.State.HANG], "встал и снова нападает")
	check(absf(tough.global_basis.y.y - 1.0) < 0.01 or tough.state == Zombie.State.HANG, "стоит ровно")

func _hang() -> void:
	print("== На машине")
	# Сколько тянут машины с зомби на борту: ровное место и глубокий песок.
	for index in main.BUILDS.size():
		for sand in [false, true]:
			var line := ""
			for riders in [0, 1, 4]:
				await spawn(index, 0, 52 if sand else 12)
				_load_up(riders)
				await drive(4.0, 1.0, 0.0)
				line += "  %d: %d км/ч%s" % [riders, roundi(car.speed_kmh()), "" if main.horde.hanging() == riders else " (осталось %d)" % main.horde.hanging()]
			print("       %s, %s, зомби на борту%s" % [main.build.title, "песок" if sand else "дорога", line])
	for index in main.BUILDS.size():
		await spawn(index, 0, 0)
		push(8.0)
		_load_up(2)
		var time := await drive(6.0, 0.7, 1.0, func(): return main.horde.hanging() == 0)
		check(main.horde.hanging() == 0, "%s: резкий поворот стряхнул двоих за %.1f с, %d км/ч, крен %d°" % [main.build.title, time, roundi(car.speed_kmh()), roundi(rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)))])
	await spawn(JEEP, 0, 10)
	_load_up(2)
	await drive(3.0, 1.0, 0.0)
	check(main.horde.hanging() == 2, "по прямой на полном газу держатся")
	main._return_to_checkpoint()
	check(main.horde.hanging() == 0, "R снимает висящих")

func _load_up(count: int) -> void:
	for i in count:
		var zombie := put(car.position.x + 1.5 - 3.0 * (i % 2), car.position.z)
		zombie.velocity = car.linear_velocity
		assert(zombie._grab())

func _health() -> void:
	print("== Груз и прочность")
	for index: int in [0, JEEP]:
		await spawn(index, 0, 0)
		car.handbrake = true
		_load_up(1)
		var counts := []
		for i in 5:
			await wait(3.2)
			counts.append(car.cargo.count())
		check(counts[-1] == 0, "%s: ящики каждые 3 с: %s" % [main.build.title, counts])
		check(car.health >= 98.0, "пока есть ящики, машину не бьёт: %.0f" % car.health)
		await wait(6.0)
		check(car.health < 99.5, "без ящиков бьёт машину: %.0f" % car.health)
	car.hurt(76.0)
	check(car.health < Vehicle.WEAK_BELOW and not main.finished, "мотор слабеет ниже 25")
	car.hurt(100.0)
	check(car.health == 0.0 and main.finished and main.result.visible, "ноль: заезд окончен")
	main.restart(main.build)
	check(main.vehicle.health == 100.0 and not main.finished and not main.result.visible, "заново: машина цела")

func _sandbox() -> void:
	print("== Песочница")
	main.select_route(main.SANDBOX)
	await physics_frame
	main.restart(main.BUILDS[JEEP])
	car = main.vehicle
	var total: int = main.horde.zombies.size()
	var nearest := INF
	for zombie: Zombie in main.horde.zombies:
		nearest = minf(nearest, zombie.position.distance_to(car.position))
	check(total == 47, "расставлено %d из 47" % total)
	check(nearest > 45.0, "до ближайшего от старта %.0f м" % nearest)
	car.handbrake = true
	await wait(3.0)
	var calm := main.horde.zombies.all(func(z): return z.state == Zombie.State.STAND) as bool
	check(calm, "на старте никто не нападает")
	# Худший случай: проснулись все сразу.
	for zombie: Zombie in main.horde.zombies:
		zombie.position = car.position + (zombie.position - car.position).limit_length(60.0)
		zombie.notice()
	await wait(1.0)
	var spent := 0
	for i in 120:
		var start := Time.get_ticks_usec()
		main.horde._physics_process(0.0001)
		spent += Time.get_ticks_usec() - start
		await physics_frame
	print("       все %d в погоне: %.2f мс на кадр" % [total, spent / 120000.0])
	await wait(20.0)
	check(main.horde.hanging() == main.horde.slots.size(), "толпа заняла все места: %d" % main.horde.hanging())
	main.restart(main.build)
	check(main.horde.zombies.size() == total and main.horde.killed == 0, "заново: все на местах")
	main.open_garage()
	check(main.horde.zombies.is_empty(), "в гараже зомби нет")
