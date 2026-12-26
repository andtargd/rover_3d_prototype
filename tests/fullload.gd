extends "res://tests/delivery.gd"
## Машины с полным кузовом на карте доставки: чем они отличаются на деле.
## godot --headless --path . --fixed-fps 60 --script res://tests/fullload.gd -- 0
## Аргумент: номер готовой машины 0-8; 9 - джип на мотоколёсах с легковым мотором, 10 - БТР на легковых с V8.

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var index := int(args[0]) if args else 0
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.DELIVERY)
	await physics_frame
	var cheap: int = index - main.BUILDS.size()
	var build: BuildData = main.BUILDS[index if cheap < 0 else [JEEP, APC][cheap]]
	if cheap >= 0:
		build = build.duplicate()
		for slot in ["front_wheel", "middle_wheel", "rear_wheel"]:
			build.set(slot, Garage.WHEELS[cheap])
		build.engine = Garage.ENGINES[cheap + 1]
		build.drive = build.frame.own_drive
		build.title = build.frame.title + " дешёвый"
	await _measure(build)
	quit(failed)

func _start(build: BuildData, at: Vector3, yaw: float, kmh: float) -> void:
	main.restart(build)
	main.horde.clear()
	car = main.vehicle
	car.place(_on_ground(at), Basis(Vector3.UP, yaw))
	_load_car()
	await drive(1.0, 0, 0)
	car.linear_velocity = -car.global_basis.z * kmh / 3.6
	for box in car.cargo.boxes:
		box.linear_velocity = car.linear_velocity

func _measure(build: BuildData) -> void:
	var title := build.title
	await _start(build, Vector3(68, 0, 77), -PI / 2.0, 0.0)
	var full := car.cargo.capacity
	var shake := 0.0
	for i in 60:
		await physics_frame
		for box in car.cargo.boxes:
			shake = maxf(shake, (box.linear_velocity - car.linear_velocity).length())
	check(car.cargo.held() == full and shake < 0.2, "%s: на стоянке держится %d из %d, дрожание %.2f м/с" % [title, car.cargo.held(), full, shake])
	var loads := car.wheels.map(func(w): return w.load_force / 9.8)
	var front: float = loads.slice(0, build.frame.axles[0].wheel_count()).reduce(func(a, b): return a + b) / loads.reduce(func(a, b): return a + b)
	var height := car.rest_height(car.loaded_center())
	var text := ""
	for speed in [20.0, 30.0]:
		await _start(build, Vector3(68, 0, 77), -PI / 2.0, speed)
		var wall := Rock.new()
		wall.size = Vector3(2, 3, 12)
		main.track.add_child(wall)
		wall.position = _on_ground(Vector3(77.0, 0, 77))
		await drive(3.0, 0, 0)
		wall.queue_free()
		text += ", удар %d км/ч: осталось %d%%" % [speed, roundi(100.0 * car.cargo.count() / full)]
	# Полный руль во дворе Кордона, на твёрдом.
	for speed in [20.0, 32.0]:
		await _start(build, main.dispatcher.towns[0].position + Vector3(0, 0, 8), 0.0, speed)
		var lean := [0.0, 9.9]
		var step := [0]
		await drive(2.5, 0.4, 1, func():
			step[0] += 1
			lean[0] = maxf(lean[0], rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)))
			if lean[1] > 9.0 and absf(wrapf(car.global_rotation.y, -PI, PI)) > PI / 3.0:
				lean[1] = step[0] / 60.0
			return false)
		text += ", руль с %d: крен %d°, 60° за %.1f с, ящиков %d%%" % [speed, lean[0], lean[1], roundi(100.0 * car.cargo.count() / full)]
	# Кордон - Верхний с полным кузовом: каждая машина должна доезжать.
	_join(["NorthWest", "NorthEast"])
	await _start(build, path[1], atan2(path[0].x - path[2].x, path[0].z - path[2].z), 0.0)
	at = 0
	var time := 0.0
	while at < path.size() - 3 and time < 90.0:
		await physics_frame
		time += 1.0 / 60.0
		_steer_along()
	check(at >= path.size() - 3 and car.cargo.count() >= full * 0.7, "%s: до Верхнего за %d с, ящиков %d из %d" % [title, time, car.cargo.count(), full])
	print("       центр масс %.2f м, на передней оси %d%%%s" % [height, roundi(front * 100.0), text])
