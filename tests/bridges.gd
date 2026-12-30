extends "res://tests/purpose.gd"
## Пределы мостов на «Пустоши»: кто проходит, скрип, обрушение, предупреждение, карта, починка и выезд со дна каньона.
## godot --headless --path . --fixed-fps 60 --script res://tests/bridges.gd -- 0 12
## Аргументы: номер части и число частей. Всего 12 проверок.

const LIMITS := {"BridgeNorth": 2500.0, "BridgeMiddle": 0.0, "BridgeSouth": 2000.0, "Overpass": 1200.0}

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var part := int(args[0]) if args else 0
	var parts := int(args[1]) if args.size() > 1 else 1
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.WASTELAND)
	await physics_frame
	var jobs := [
		_check_limits,
		_check_cross.bind("BridgeSouth", BUS, [0, 2, 3, 32]),       # полный автобус ломает, пустой проезжает
		_check_cross.bind("BridgeNorth", BUS, [16, 17]),
		_check_cross.bind("BridgeNorth", APC, [8, 9]),             # 8 ящиков - ровно 2,5 т
		_check_cross.bind("Overpass", JEEP, [6, 7]),
		_check_cross.bind("BridgeMiddle", BUS, [32]),
		_check_creak,
		_check_fast,
		_check_repair,
		_check_hint,
		_check_exit,
		_check_box,
	]
	for i in jobs.size():
		if i % parts == part:
			await jobs[i].call()
	quit(failed)

func _bridge(title: String) -> Bridge:
	return main.track.get_node("Bridges/" + title)

## Машина с ящиками в away метрах перед мостом, носом на него.
func _before(title: String, index: int, boxes: int, away: float) -> Bridge:
	main.restart(main.BUILDS[index])
	main.horde.clear()
	car = main.vehicle
	if boxes:
		amount = boxes
		_load_car()
	var bridge := _bridge(title)
	var side := bridge.global_basis.z
	car.place(_on_ground(bridge.global_position + side * (bridge.length / 2.0 + away)), Basis(Vector3.UP, atan2(side.x, side.z)))
	return bridge

## Проехать по мосту насквозь с заданной скоростью, м/с. true - колёса на той стороне, машина не внизу.
func _cross(bridge: Bridge, speed: float) -> bool:
	var axis := -bridge.global_basis.z
	var right := bridge.global_basis.x
	var far := bridge.length / 2.0 + car.plan.reach + car.plan.back
	await drive(20.0, 1, 0, func():
		var from := car.global_position - bridge.global_position
		var nose := -car.global_basis.z
		car.throttle = clampf((speed - car.linear_velocity.dot(nose)) * 0.6, -1.0, 1.0)
		car.steer_input = clampf(-from.dot(right) * 0.15 - nose.dot(right) * 1.6, -1.0, 1.0)
		return from.dot(axis) > far or from.y < -3.0)
	return (car.global_position - bridge.global_position).dot(axis) > far and car.global_position.y > bridge.global_position.y - 2.0

func _check_limits() -> void:
	for title: String in LIMITS:
		check(_bridge(title).limit == LIMITS[title], "%s: предел %s" % [title, Bridge.tons(LIMITS[title]) if LIMITS[title] else "нет"])
	check(Bridge.tons(2030.0, true) == "2,1 т" and Bridge.tons(2000.0) == "2,0 т", "перегруз на 30 кг виден в цифрах")
	for index: int in [main.SANDBOX, main.DELIVERY]:
		main.select_route(index)
		await physics_frame
		check(main.track.find_children("*", "Bridge").all(func(bridge): return bridge.limit == 0.0), "%s: мосты без предела" % main.ROUTES[index])
	main.select_route(main.WASTELAND)
	await physics_frame
	# Срок заказа: сеть дорог не ведёт тяжёлую машину через слабый мост.
	var net := RoadNet.new(main.track)
	var decks := net.edges.filter(func(edge): return edge[3] == "bridge")
	check(decks.size() == 4, "мостов в сети дорог %d" % decks.size())
	for edge: Array in decks:
		for index in main.BUILDS.size():
			for boxes: int in [0, main.BUILDS[index].capacity()]:
				var skill := RoadNet.Skill.new(main.BUILDS[index], boxes)
				if (net.cost(edge, skill) < INF) != (edge[4] == 0.0 or skill.mass <= edge[4] + Bridge.SPARE):
					check(false, "%s, ящиков %d, %.0f кг, мост %.0f" % [main.BUILDS[index].title, boxes, skill.mass, edge[4]])
	main.restart(main.BUILDS[BUS])
	car = main.vehicle
	amount = 32
	_load_car()
	check(absf(car.total_mass() - RoadNet.Skill.new(main.BUILDS[BUS], 32).mass) < 1.0, "сеть дорог и мост считают одну массу: %.0f кг" % car.total_mass())

func _check_cross(title: String, index: int, loads: Array) -> void:
	for boxes: int in loads:
		var bridge := _before(title, index, boxes, 12.0)
		await drive(0.8, 0, 0)
		var mass := car.total_mass()
		var holds := bridge.holds(mass)
		var over := await _cross(bridge, 6.0)
		var fallen := bridge.state == Bridge.State.FALLEN
		check(over == holds and fallen != holds, "%s, %s, ящиков %d, %.0f кг: %s" % [title, main.BUILDS[index].title, boxes, mass, "проехал" if over else "мост упал"])
		if not holds:
			await drive(4.0, 0, 0)
			var deep := bridge.global_position.y - car.global_position.y
			check(deep > 3.0, "машина внизу, %.1f м под мостом, прочность %.0f из %.0f, ящиков %d" % [deep, car.health, car.build.frame.body.health, car.cargo.count()])
			check(not main.finished or car.health <= 0.0, "заезд продолжается: %s" % (not main.finished))

## От 90% предела скрипит, но держит, сколько ни стой. Легче - молчит.
func _check_creak() -> void:
	for boxes: int in [0, 9, 10, 16]:
		var bridge := _before("BridgeNorth", BUS, boxes, -12.0)
		car.place(bridge.global_position + Vector3.UP * 0.1, car.global_basis)
		Sound.heard.erase("crash/bridge_creak")
		await drive(6.0, 0, 0, func(): car.handbrake = true)
		car.handbrake = false
		var share := car.total_mass() / bridge.limit
		var heard: int = Sound.heard.get("crash/bridge_creak", 0)
		check(bridge.state == Bridge.State.WHOLE and (heard > 2) == (share >= 0.9), "нагрузка %.0f%%: скрипнул %d раз, стоит" % [share * 100.0, heard])

## Быстрая машина успевает проскочить, но моста за ней уже нет. Тихая - нет.
func _check_fast() -> void:
	for speed: float in [17.0, 8.0]:
		var bridge := _before("BridgeSouth", BUS, 8, 6.0)
		await drive(0.5, 0, 0)
		var push := -car.global_basis.z * speed
		car.linear_velocity = push
		for box in car.cargo.boxes:
			box.linear_velocity = push
		Sound.heard.erase("crash/bridge_fall")
		var over := await _cross(bridge, speed)
		await drive(2.0, 0, 0)
		check(over == (speed > 12.0) and bridge.state == Bridge.State.FALLEN and Sound.heard.get("crash/bridge_fall", 0) == 1,
			"%.0f км/ч: %s, мост упал" % [speed * 3.6, "проскочил" if over else "не успел"])

func _check_repair() -> void:
	var bridge := _before("BridgeSouth", BUS, 8, 10.0)
	await drive(0.5, 0, 0)
	await _cross(bridge, 6.0)
	await drive(3.0, 0, 0)
	check(bridge.state == Bridge.State.FALLEN, "мост упал")
	var from := bridge.global_position + Vector3.UP * 3.0
	var ray := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 6.0)
	check(bridge.get_world_3d().direct_space_state.intersect_ray(ray).get("collider") != bridge, "настила больше нет")
	main.map.open(main.track, car, main.dispatcher)
	await process_frame
	main.map.hide()
	main._physics_process(0.02)
	check(bridge.state == Bridge.State.FALLEN, "вдали от посёлка он не чинится")
	var town: Settlement = main.dispatcher.towns[1]
	car.place(_on_ground(town.global_position), Basis.IDENTITY)
	car.linear_velocity = Vector3(8, 0, 0)
	main._physics_process(0.02)
	check(bridge.state == Bridge.State.FALLEN, "проездом через посёлок - тоже")
	car.linear_velocity = Vector3.ZERO
	main._physics_process(0.02)
	await physics_frame
	await physics_frame
	check(bridge.state == Bridge.State.WHOLE and bridge.get_world_3d().direct_space_state.intersect_ray(ray).get("collider") == bridge, "остановились в посёлке: мост цел, «%s»" % main.hud._notice)
	main.hud._notice = ""
	main._physics_process(0.02)
	check(main.hud._notice == "", "второй раз не сообщает")
	bridge.carry(9999.0)
	await drive(3.0, 0, 0)
	check(bridge.state == Bridge.State.FALLEN, "снова упал")
	main.restart(main.BUILDS[BUS])
	check(bridge.state == Bridge.State.WHOLE, "новый заезд: мосты целы")

## Подсказка с обеих сторон каждого слабого моста, если ехать к нему, и не показывается легкой машине и под мостом.
func _check_hint() -> void:
	for title: String in LIMITS:
		var bridge := _bridge(title)
		for turn: float in [1.0, -1.0]:
			for boxes: int in [0, 32]:
				_before(title, BUS, boxes, 0.0)
				var side := bridge.global_basis.z * turn
				var end := bridge.global_position + side * bridge.length / 2.0
				for away: float in [50.0, 20.0, 3.0]:
					var at := end + Vector3(side.x, 0, side.z).normalized() * away
					at.y = main.track.ground(at.x, at.z)
					if absf(at.y - end.y) > 4.0:
						continue # здесь дороги уже нет, она свернула
					car.place(at, Basis(Vector3.UP, atan2(side.x, side.z)))
					var hint: String = main._bridge_hint()
					var due := bridge.limit > 0.0 and not bridge.holds(car.total_mass())
					if due != (hint != "") or due and hint != "Мост держит %s, у вас %s" % [Bridge.tons(bridge.limit), Bridge.tons(car.total_mass(), true)]:
						check(false, "%s, %s м, ящиков %d: «%s»" % [title, away, boxes, hint])
	var bridge := _before("BridgeSouth", BUS, 32, 20.0)
	check(main._bridge_hint() == "Мост держит 2,0 т, у вас 3,1 т", "подсказка: «%s»" % main._bridge_hint())
	Sound.heard.erase("ui/warning")
	main._process(0.02)
	main._process(0.02)
	check(Sound.heard.get("ui/warning", 0) == 1 and "Мост держит" in main.hud._prompt.text, "на экране, звук один раз: «%s»" % main.hud._prompt.text.get_slice("\n", 0))
	car.place(car.global_position, car.global_basis.rotated(Vector3.UP, PI))
	check(main._bridge_hint() == "", "едет от моста - молчит")
	car.place(_on_ground(bridge.global_position + bridge.global_basis.x * 15.0), Basis(Vector3.UP, atan2(bridge.global_basis.z.x, bridge.global_basis.z.z)))
	check(main._bridge_hint() == "", "по дну каньона - молчит")
	bridge.carry(9999.0)
	await drive(3.0, 0, 0)
	_before("BridgeSouth", 0, 0, 20.0)
	bridge.carry(9999.0) # новый заезд его починил
	for i in 200:
		bridge._physics_process(1.0 / 60.0)
	check(main._bridge_hint().begins_with("Мост обрушен"), "у обрушенного: «%s»" % main._bridge_hint())

## Со дна каньона под каждым мостом выезжают на дорогу сами, даже гружёные автобус и БТР.
func _check_exit() -> void:
	for way: Array in [["BridgeNorth", ["CanyonNorth"]], ["BridgeSouth", ["CanyonSouth"]], ["BridgeSouth", ["-Canyon", "CanyonNorth"]]]:
		for index: int in [BUS, APC]:
			var bridge := _before(way[0], index, main.BUILDS[index].capacity(), 12.0)
			await drive(0.8, 0, 0)
			await _cross(bridge, 6.0)
			await drive(3.0, 0, 0)
			check(car.global_basis.y.y > 0.5, "%s, %s: упал на колёса, прочность %.0f" % [way[0], main.BUILDS[index].title, car.health])
			_join(way[1])
			at = 0
			await _turn_to(path[8])
			var time := await drive(90.0, 0, 0, func():
				_steer_along()
				return at >= path.size() - 3)
			var end := path[-1]
			check(time < 90.0 and car.global_position.y > bridge.global_position.y - 2.5, "выехал по %s за %.0f с, ящиков %d" % ["+".join(way[1]), time, car.cargo.count()])
			check(end.y > -1.0, "дорога кончается наверху, %.1f м" % end.y)

## Развернуться в несколько приёмов носом к точке, как это делает игрок.
func _turn_to(point: Vector3) -> void:
	for step in 14:
		var way := car.to_local(point)
		var angle := atan2(way.x, -way.z)
		if absf(angle) < 0.5:
			return
		var ahead := step % 2 == 0
		await drive(1.8, 1.0 if ahead else -1.0, signf(angle) * (1.0 if ahead else -1.0))

## Ящик, забытый на настиле, падает вместе с мостом, а не висит в воздухе.
func _check_box() -> void:
	var bridge := _before("BridgeSouth", BUS, 2, 12.0)
	await drive(0.5, 0, 0)
	var box: RigidBody3D = car.cargo.boxes[0]
	box.global_position = bridge.global_position + Vector3.UP * 0.6
	box.linear_velocity = Vector3.ZERO
	await drive(4.0, 0, 0, func(): car.handbrake = true)
	var slept := box.sleeping
	var high := box.global_position.y
	bridge.carry(9999.0)
	await drive(4.0, 0, 0, func(): car.handbrake = true)
	check(high > bridge.global_position.y and box.global_position.y < high - 3.0, "ящик на мосту %s, упал с %.1f до %.1f м" % ["спал" if slept else "не спал", high, box.global_position.y])
