extends "res://tests/delivery.gd"
## Укладки с полным кузовом на карте доставки: чем они отличаются на деле.
## godot --headless --path . --fixed-fps 60 --script res://tests/layouts.gd -- 0
## Аргумент: машина - 0 короткая рама, 1 широкая, 2 тяжёлая.

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var index := int(args[0]) if args else 0
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.DELIVERY)
	await physics_frame
	var part: int = [1, 1, 2][index]
	print("== ", Garage.FRAMES[index].title)
	var places := {}
	for layout in Garage.LAYOUTS:
		var build: BuildData = main.BUILDS[0].duplicate()
		build.frame = Garage.FRAMES[index]
		build.wheel_count = 6 if index == 2 else 4
		build.front_wheel = Garage.WHEELS[part]
		build.middle_wheel = Garage.WHEELS[part]
		build.rear_wheel = Garage.WHEELS[part]
		build.engine = Garage.ENGINES[part]
		build.layout = layout
		await _measure(build, places)
	check(places["Плоско"] < places["Кубом"] and places["Кубом"] < places["Горой"] and places["По краям"] == places["Кубом"], "мест: %s" % places)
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

func _measure(build: BuildData, places: Dictionary) -> void:
	var title := build.layout.title
	await _start(build, Vector3(68, 0, 77), -PI / 2.0, 0.0)
	var full := car.cargo.capacity
	places[title] = full
	var shake := 0.0
	for i in 60:
		await physics_frame
		for box in car.cargo.boxes:
			shake = maxf(shake, (box.linear_velocity - car.linear_velocity).length())
	check(car.cargo.held() == full and shake < 0.2, "%s: на стоянке держится %d из %d, дрожание %.2f м/с" % [title, car.cargo.held(), full, shake])
	var loads := car.wheels.map(func(w): return w.load_force / 9.8)
	var front: float = (loads[0] + loads[1]) / loads.reduce(func(a, b): return a + b)
	var height := car.rest_height(car.loaded_center().y)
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
	# Кордон - Верхний с полным кузовом: каждая укладка должна доезжать.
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
