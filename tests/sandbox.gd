extends "res://tests/stage3.gd"
## Песочница: автопилот проезжает дороги и мосты готовыми сборками, часть 0 проверяет камеру и смену карт.
## godot --headless --path . --fixed-fps 60 --script res://tests/sandbox.gd -- 0 7
## Аргументы: номер части и число частей. Минус перед дорогой - ехать в обратную сторону.

const TRIPS := [
	["RingWest", "-RingEast"],       # кольцо, северный и южный мосты
	["CrossWest", "CrossEast"],      # средний мост и проезд под эстакадой
	["OverNorth", "OverSouth"],      # эстакада
	["HillClimb", "HillDrop"],
	["TrailWest"],
	["Canyon"],                      # под тремя мостами
	["LakeRoad", "SaltLake"],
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
	main.select_route(main.SANDBOX)
	await physics_frame
	if part == 0:
		print("Загрузка карты: %d мс" % (Time.get_ticks_msec() - before))
		await _check_map()
	for number in TRIPS.size() * main.BUILDS.size():
		if number % parts == part:
			await _trip(TRIPS[number % TRIPS.size()], number / TRIPS.size())
	quit(failed)

func _trip(roads: Array, index: int) -> void:
	_join(roads)
	main.restart(main.BUILDS[index])
	main.horde.clear()
	car = main.vehicle
	_load_car()
	var loaded := car.cargo.count()
	var way := path[2] - path[0]
	car.place(_on_ground(path[1]), Basis(Vector3.UP, atan2(-way.x, -way.z)))
	at = 0
	var time := 0.0
	var still := 0.0
	var returns := 0
	while at < path.size() - 3 and time < 200.0 and still < 5.0:
		await physics_frame
		time += 1.0 / 60.0
		_steer_along()
		still = still + 1.0 / 60.0 if car.linear_velocity.length() < 0.7 or car.global_basis.y.y < 0.3 else 0.0
		if still >= 4.0 and returns == 0 and car.global_basis.y.y < 0.3:
			# Опрокинуться валкая машина может, один раз её ставят на колёса. Застрявшую не спасают.
			returns = 1
			still = 0.0
			way = path[mini(at + 2, path.size() - 1)] - path[at]
			car.place(_on_ground(path[at]), Basis(Vector3.UP, atan2(-way.x, -way.z)))
	var where := car.global_position
	# О машине, которой не хватает тяги на песок, гараж предупредил: она и должна завязнуть.
	var sand := roads.any(func(title): return main.track.get_node("Roads/" + title.trim_prefix("-")).surface == Master.SAND)
	var warned := sand and not Master.new(car.plan, loaded).crosses_sand()
	check((at >= path.size() - 3) != warned, ("завязла, как и обещал мастер: " if warned else "") + "%s %s: %.0f с, ящики %d, конец (%.0f, %.1f, %.0f)%s" % [
		main.build.title, " + ".join(roads), time, car.cargo.count(), where.x, where.y, where.z, ", опрокидывалась" if returns else ""])

## Груз перед поездкой: в песочнице он уже в кузове.
func _load_car() -> void:
	pass

func _on_ground(point: Vector3) -> Vector3:
	return Vector3(point.x, main.track.ground(point.x, point.z), point.z)

func _join(roads: Array) -> void:
	path.clear()
	var slick := []
	for title: String in roads:
		var road: Road = main.track.get_node("Roads/" + title.trim_prefix("-"))
		var points := road.points()
		if title.begins_with("-"):
			points.reverse()
		for point in points:
			if path.is_empty() or path[-1].distance_to(point) > 0.5:
				path.append(point)
				slick.append(road.surface.grip * (0.7 if road.bumps > 0.3 else 1.0))
	_set_speeds(slick)

func _check_map() -> void:
	check(main.track.half * 2 == 420, "карта 420 м")
	main.restart(main.BUILDS[0])
	for bridge in main.track.find_children("*", "Bridge"):
		var slope := rad_to_deg(asin(absf(bridge.global_basis.z.y)))
		var gap: float = bridge.global_position.y - main.track.ground(bridge.global_position.x, bridge.global_position.z)
		check(slope < 8.0 and gap > 3.5, "%s: уклон %.1f°, просвет %.1f м" % [bridge.name, slope, gap])
	var camera: FollowCamera = main.camera
	check(camera.mouse_look, "в заезде мышь управляет камерой")
	camera.look(Vector2(200, 50))
	check(camera._look.x < -0.5 and camera._look.y > 0.1, "движение мыши поворачивает взгляд")
	main.vehicle.linear_velocity = Vector3.ZERO
	for i in 20:
		await physics_frame
	check(camera._look.x < -0.5, "взгляд держится сразу после движения")
	main.open_garage()
	check(not camera.mouse_look, "в гараже курсор свободен")
	for index in [0, main.TEST_GROUND, main.SANDBOX]:
		main.select_route(index)
		await physics_frame
	check(main.track is RouteMap and main.track.half == 210, "смена карт")
