extends "res://tests/zombies.gd"
## Звуки: каждый файл используется, и каждое событие звучит.
## godot --headless --path . --fixed-fps 60 --script res://tests/sounds.gd -- 0 9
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
	var checks := [_files, _ride, _crashes, _undead, _ploughs, _delivery, _shop, _hook, _cart]
	for i in checks.size():
		if i % parts == part:
			await checks[i].call()
	quit(failed)

## Прозвучало ли с прошлого вызова всё перечисленное.
func heard(names: Array, text: String) -> void:
	var missing := names.filter(func(n): return not Sound.heard.has(n))
	check(missing.is_empty(), text + ("" if missing.is_empty() else ": нет %s, было %s" % [missing, Sound.heard]))
	Sound.heard.clear()

func level(title: String) -> float:
	return main.ride._loops[title].level if main.ride._loops.has(title) else 0.0

func levels(names: Array, text: String) -> void:
	var line := ", ".join(names.map(func(n): return "%s %.2f" % [n, level(n)]))
	check(names.all(func(n): return level(n) > 0.05), "%s: %s" % [text, line])

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	main._unhandled_key_input(event)

func _files() -> void:
	print("== Файлы")
	var code := ""
	for folder in ["", "audio", "delivery", "garage", "track", "ui", "vehicle", "zombies"]:
		for file in DirAccess.get_files_at("res://" + folder):
			if file.ends_with(".gd"):
				code += FileAccess.get_file_as_string("res://".path_join(folder).path_join(file))
	# Эти имена код складывает из частей.
	for engine in Garage.ENGINES:
		for tail in ["_idle", "_run", "_start"]:
			code += "\"engine/%s%s\"" % [engine.voice, tail]
	for ground in RideSound.GROUNDS.values() + ["bridge"]:
		code += "\"wheels/roll_%s\"" % ground
	var names: Array = main.sound._files.keys()
	var idle := names.filter(func(n): return not code.contains("\"%s\"" % n))
	check(names.size() == 95 and idle.is_empty(), "звуков %d, не используются: %s" % [names.size(), idle])
	var pattern := RegEx.create_from_string("\"((?:engine|wheels|crash|cargo|zombie|plough|garage|delivery|route|ambience|ui|hook|cart)/[a-z_]+[a-z])\"")
	var wrong := pattern.search_all(code).map(func(m): return m.get_string(1)).filter(func(n): return n not in names)
	check(wrong.is_empty(), "в коде нет имён без файла: %s" % [wrong])
	await wait(3.0)
	check(main.sound._queue.is_empty() and main.sound._streams.size() == 154, "загружено файлов: %d" % main.sound._streams.size())
	var loops: Array = main.sound._streams.keys().filter(func(p): return main.sound._streams[p].loop)
	check(loops.size() == 23, "петель: %d" % loops.size())
	# В браузере петли узнаются по длительности: у разовых звуков она не должна совпасть.
	var spans := loops.map(func(p): return roundi(main.sound._streams[p].get_length() * 1000.0))
	var same: Array = main.sound._streams.keys().filter(func(p): return p not in loops and roundi(main.sound._streams[p].get_length() * 1000.0) in spans)
	check(same.is_empty(), "разовых звуков длиной с петлю нет: %s" % [same])

func _ride() -> void:
	print("== Езда")
	await wait(1.0)
	levels(["ambience/desert"], "в гараже ветер")
	check(level("engine/moto_idle") == 0.0, "в гараже мотор молчит")
	for index: int in [0, JEEP, APC]:
		var engine: String = "engine/" + main.BUILDS[index].engine.voice
		Sound.heard.clear()
		await spawn(index, 28, 21, 90)
		await wait(1.0)
		heard([engine + "_start"], "%s заводится" % main.BUILDS[index].title)
		levels([engine + "_idle"], "холостой ход")
		await drive(3.0, 1, 0)
		levels([engine + "_run", "wheels/roll_packed"], "разгон, %d км/ч" % roundi(car.speed_kmh()))
		if car.speed_kmh() > 40.0:
			levels(["ambience/speed_wind"], "встречный ветер")
		check(level(engine + "_idle") < level(engine + "_run"), "под газом нагрузка громче холостого")
	car.handbrake = true
	await drive(0.6, 0, 1)
	heard(["wheels/handbrake_on"], "ручник затянут")
	levels(["wheels/skid_dirt"], "занос")
	car.handbrake = false
	await wait(0.2)
	heard(["wheels/handbrake_off"], "ручник отпущен")
	await spawn(JEEP, 0, 35, 180)
	await drive(3.0, 1, 0)
	levels(["wheels/roll_sand"], "песок")
	car.linear_velocity = Vector3.ZERO
	await spawn(APC, 0, 40, 180)
	await drive(0.4, 1, 0)
	print("       трогается в песке: буксование %.2f" % level("wheels/spin_sand"))
	await spawn(APC, 42, 56, 180)
	await drive(2.5, 1, 0)
	levels(["wheels/roll_swamp"], "болото")
	await spawn(0, 42, 56, 180)
	await drive(2.5, 1, 0)
	levels(["wheels/spin_swamp"], "буксует в болоте")
	check(car.wheels.any(func(wheel): return wheel.earth.wet), "под колёсами болото")
	await spawn(0, 0, 0)
	car.global_position.y += 2.5
	Sound.heard.clear()
	await wait(1.5)
	heard(["wheels/suspension"], "приземление с 2,5 м")
	await spawn(0, 0, 0)
	car.hurt(60.0)
	await wait(1.0)
	levels(["engine/damaged"], "прочность 40")
	Sound.heard.clear()
	car.hurt(20.0)
	await wait(0.1)
	heard(["ui/warning"], "прочность 20")
	car.hurt(50.0)
	await wait(1.0)
	heard(["engine/died", "route/fail"], "машина сломана")
	check(level("engine/moto_idle") < 0.05, "мотор заглох")
	main.open_garage()
	heard(["garage/open"], "гараж открыт")

func _crashes() -> void:
	print("== Удары")
	for plan in [[10.0, "crash/light"], [25.0, "crash/medium"], [45.0, "crash/heavy"]]:
		await _hit(Rock.new(), plan[0])
		heard([plan[1]], "скала, %d км/ч" % plan[0])
	await _hit(Debris.new(), 30.0)
	heard(["crash/debris"], "остов машины, 30 км/ч")
	await spawn(JEEP, 0, 0)
	Sound.heard.clear()
	await drive(3.0, 0.5, 0.3)
	check(not Sound.heard.keys().any(func(n): return n.begins_with("crash/")), "на ровном ударов нет: %s" % Sound.heard)
	# Вдоль скалы, борт прижат к ней.
	await spawn(JEEP, 0, 0)
	var rock := Rock.new()
	rock.size = Vector3(2, 3, 30)
	main.track.add_child(rock)
	rock.position = Vector3(car.full_width() / 2.0 + 1.05, 0, -10)
	push(8.0)
	var loudest := [0.0]
	await drive(1.0, 0.5, 0.6, func():
		loudest[0] = maxf(loudest[0], level("crash/scrape"))
		return false)
	rock.queue_free()
	check(loudest[0] > 0.2, "скрежет вдоль скалы: %.2f" % loudest[0])
	await spawn(0, 0, 0)
	Sound.heard.clear()
	# Сразу на боку в полуметре над землёй: сам тук-тук от толчка встаёт обратно на колёса.
	car.global_transform = Transform3D(Basis(Vector3.BACK, PI / 2.0), car.global_position + Vector3.UP)
	await wait(1.5)
	heard(["crash/rollover"], "опрокинулась")
	plough = Garage.PLOUGHS[2]
	await spawn(APC, 0, 10)
	Sound.heard.clear()
	push(9.0)
	car.angular_velocity = -car.global_basis.x * 2.5
	await wait(1.5)
	heard(["crash/plough_dig"], "ковш цепляет землю")
	plough = null

## Въехать носом в препятствие.
func _hit(wall: Node3D, kmh: float) -> void:
	await spawn(JEEP, 0, 6)
	if wall is Rock:
		wall.size = Vector3(8, 3, 2)
	main.track.add_child(wall)
	wall.position = Vector3(0, main.track.ground(0, 0), 0)
	Sound.heard.clear()
	push(kmh / 3.6)
	await wait(2.5)
	wall.queue_free()

func _undead() -> void:
	print("== Зомби")
	await spawn(JEEP, 0, 0)
	car.handbrake = true
	var sleeper := put(0, 12, false)
	sleeper._voice = 0.0
	Sound.heard.clear()
	await wait(0.3)
	heard(["zombie/idle"], "стоящий хрипит")
	sleeper.notice()
	await wait(7.0)
	heard(["zombie/notice", "zombie/chase", "zombie/step", "zombie/grab"], "заметил, бежит, уцепился")
	await wait(3.5)
	heard(["zombie/throw_box", "cargo/drop", "cargo/lost"], "выкинул ящик")
	await wait(16.0)
	heard(["zombie/strike"], "бьёт машину")
	car.handbrake = false
	push(8.0)
	await drive(6.0, 0.7, 1.0, func(): return main.horde.hanging() == 0)
	heard(["zombie/shake_off"], "стряхнули")
	await spawn(JEEP, 0, 6)
	put(0, 0)
	Sound.heard.clear()
	push(5.0)
	await wait(1.0)
	heard(["zombie/hit"], "сбит на 18 км/ч")
	await spawn(JEEP, 0, 12)
	put(0, 5)
	push(11.0)
	await wait(3.0)
	heard(["zombie/kill", "zombie/crumble"], "сбит насмерть и рассыпался")

func _ploughs() -> void:
	print("== Навеска")
	for plan in [[0, "plough/wedge"], [1, "plough/spikes"], [2, "plough/scoop"]]:
		plough = Garage.PLOUGHS[plan[0]]
		await spawn(JEEP, 0, 8)
		put(0, 1.5)
		Sound.heard.clear()
		push(9.0)
		await wait(1.0)
		heard([plan[1]], plough.title)
		if plan[0] == 1:
			await drive(3.0, -1, 0)
			heard(["plough/spikes_clear"], "шипы очищены задним ходом")
		elif plan[0] == 2:
			var rock := Rock.new()
			rock.size = Vector3(8, 3, 2)
			main.track.add_child(rock)
			rock.position = Vector3(0, 0, car.position.z - 9.0)
			push(8.0)
			await wait(1.5)
			heard(["plough/scoop_crush"], "раздавил ковшом")
			rock.queue_free()
	plough = null

func _delivery() -> void:
	print("== Маршруты и доставка")
	main.select_route(0)
	await physics_frame
	main.restart(main.BUILDS[JEEP])
	Sound.heard.clear()
	for i in range(1, main.route.size()):
		main._on_checkpoint(main.route[i])
	heard(["route/checkpoint", "route/finish"], "флажки и финиш")
	main.restart(main.BUILDS[JEEP])
	main.vehicle.cargo._lost = {1: true, 2: true, 3: true, 4: true}
	for i in range(1, main.route.size()):
		main._on_checkpoint(main.route[i])
	heard(["route/fail"], "финиш без груза")
	main.select_route(main.DELIVERY)
	await physics_frame
	main.restart(main.BUILDS[APC])
	car = main.vehicle
	car.handbrake = true
	await wait(1.5)
	var d: Dispatcher = main.dispatcher
	levels(["ambience/settlement"], "посёлок")
	check(not Sound.heard.has("delivery/arrive"), "на старте рында молчит")
	Sound.heard.clear()
	main.open_orders()
	await wait(0.2)
	main.orders._take(d.offers(d.towns[0])[0])
	var other: Order = d.offers(d.towns[0]).filter(func(o): return o.to != d.active[0].to and d.can_take(o))[0]
	await wait(0.2)
	main.orders._take(other)
	await wait(0.2)
	main.orders.close()
	heard(["delivery/orders_open", "delivery/order_take", "cargo/load", "delivery/orders_close"], "заказы взяты")
	key(KEY_Q)
	key(KEY_R)
	heard(["delivery/target", "route/respawn"], "Q и R")
	# Въезд во двор своим ходом.
	var town: Settlement = d.active[0].to
	car.place(town.position + Vector3(0, 0, Settlement.YARD + 3.0), Basis.IDENTITY)
	car.handbrake = false
	main.ride.driving = true
	push(6.0)
	await wait(1.5)
	heard(["delivery/arrive"], "въезд в посёлок")
	put(town.position.x + 8.0, town.position.z)
	main.horde.guard(town.global_position, main.GUARD)
	heard(["delivery/guard_shot", "zombie/kill"], "охрана стреляет")
	car.linear_velocity = Vector3.ZERO
	car.handbrake = true
	await wait(0.5)
	main.open_orders()
	main.orders.deliver()
	heard(["cargo/unload", "delivery/pay"], "заказ сдан")
	main.orders.deliver()
	check(not Sound.heard.has("delivery/pay"), "сдавать нечего - денег не слышно")
	main.orders.close()
	await wait(0.5)
	car.cargo.throw_out(car.global_position + Vector3(4, 0, 0), Vector3.RIGHT)
	await wait(0.1)
	heard(["cargo/strap_snap"], "ремень сорван")
	for box in car.cargo.boxes.duplicate():
		box.global_position += Vector3(6, 1, 0)
	await wait(1.0)
	heard(["cargo/lost", "delivery/order_lost"], "заказ потерян")
	var bridge: Bridge = main.track.find_children("*", "Bridge")[0]
	car.place(bridge.global_position + Vector3.UP * 0.3 + bridge.global_basis.z * 5.0, bridge.global_basis.orthonormalized())
	car.handbrake = false
	push(8.0)
	await wait(0.7)
	levels(["wheels/roll_bridge"], "мост")
	Sound.heard.clear()
	bridge.limit = 1000.0
	bridge.carry(950.0)
	heard(["crash/bridge_creak"], "мост скрипит под пределом")
	bridge.carry(1100.0)
	await wait(1.8)
	heard(["crash/bridge_fall"], "мост рухнул")
	car.place(Vector3(68, main.track.ground(68, 77), 77), Basis(Vector3.UP, -PI / 2.0))
	push(12.0)
	car.handbrake = true
	await drive(0.7, 0, 1)
	levels(["wheels/roll_salt", "wheels/skid_salt"], "соль")

func _cart() -> void:
	print("== Телега")
	for kind: int in [0, 1]:
		await spawn(JEEP, 28, 21, 90)
		main._clear_carts()
		car.handbrake = true
		await wait(0.5)
		var back := car.global_basis.z
		var at := car.ball() + back * 2.8
		var cart: Node3D = main.add_cart(kind, Vector3(at.x, main.track.ground(at.x, at.z), at.z), PI / 2.0)
		await wait(0.5)
		Sound.heard.clear()
		main._use_cart()
		await wait(1.3)
		heard(["cart/hitch"], cart.title() + ": прицеплена")
		await wait(0.5)
		check(level("cart/roll") < 0.01, "стоит - молчит")
		car.handbrake = false
		Sound.heard.clear()
		await drive(3.0, 1, 0)
		levels(["cart/roll"], "едет, %d км/ч" % roundi(car.speed_kmh()))
		print("       за 3 с разгона по кочкам грохнула %d раз" % Sound.heard.get("cart/bump", 0))
		cart.apply_central_impulse(Vector3.UP * cart.mass * 1.5)
		await wait(0.1)
		heard(["cart/bump"], "подскочила")
		car.linear_velocity = Vector3.ZERO
		cart.linear_velocity = Vector3.ZERO
		car.handbrake = true
		await wait(1.0)
		Sound.heard.clear()
		main._use_cart()
		await wait(0.5)
		heard(["cart/unhitch"], "отцеплена")
		var side := cart.global_basis.z
		cart.global_transform = Transform3D(Basis(side, PI / 2.0) * cart.global_basis, cart.global_position + Vector3.UP * 0.5)
		await wait(2.0)
		check(Sound.heard.get("cart/fall", 0) == 1, "упала: звук один, а не %d" % Sound.heard.get("cart/fall", 0))
	main._clear_carts()

func _hook() -> void:
	print("== Крюк")
	main.vehicle.grapple.turn(true) # по умолчанию его нет
	main.select_route(main.TEST_GROUND)
	await physics_frame
	await spawn(JEEP, 0, 0)
	car.handbrake = true
	var props := [["hook/stone", Rock.new()], ["hook/metal", Debris.new()], ["hook/wood", Debris.new()], ["hook/wood", Signpost.new()]]
	props[2][1].kind = Debris.Kind.TREE
	props[3][1].text = "ПРОВЕРКА"
	for plan: Array in props:
		var prop: Node3D = plan[1]
		main.track.add_child(prop)
		prop.position = Vector3(0, main.track.ground(0, -15), -15)
		await wait(1.2)
		Sound.heard.clear()
		var high := 1.9 if prop is Signpost else 0.8
		_aim_at(prop.global_position + Vector3.UP * high)
		car.grapple.fire()
		await wait(0.6)
		heard(["hook/shot", plan[0]], "выстрел и попадание, %s" % plan[0])
		car.grapple.release()
		heard(["hook/release"], "отцепился")
		prop.queue_free()
	await wait(1.2)
	Sound.heard.clear()
	_aim_at(Vector3(0, main.track.ground(0, -15), -15))
	car.grapple.fire()
	await wait(0.8)
	heard(["hook/shot", "hook/miss"], "промах")
	check(not Sound.heard.has("hook/release"), "после промаха замок не щёлкает")
	await spawn(JEEP, 0, 40, 180)
	_aim_at(main.track.get_node("HookSand").global_position + Vector3.UP * 2.0)
	car.grapple.fire()
	await wait(0.6)
	check(level("hook/winch") < 0.05, "держится, не тянет: лебёдка молчит")
	car.grapple.winding = true
	await wait(0.6)
	levels(["hook/winch"], "тянет машину")
	car.grapple.winding = false
	await wait(0.8)
	check(level("hook/winch") < 0.05, "отпустил: замолчала")
	await spawn(JEEP, 0, 0)
	car.handbrake = true
	var box := car.cargo.boxes[0]
	box.global_position = Vector3(8, main.track.ground(8, -14) + 0.3, -14)
	await wait(1.0)
	Sound.heard.clear()
	_aim_at(box.global_position)
	car.grapple.fire()
	await wait(0.9)
	levels(["hook/winch"], "тянет ящик")
	await wait(2.5)
	heard(["hook/wood", "cargo/load"], "ящик пойман и лёг в кузов")

func _aim_at(at: Vector3) -> void:
	var from: Vector3 = car.grapple.to_global(Vector3.UP * 0.3)
	car.grapple.aim(from, from.direction_to(at))

func _shop() -> void:
	print("== Гараж")
	main.select_route(main.DELIVERY)
	await physics_frame
	var garage: Garage = main.garage
	garage.choose(main.BUILDS[JEEP])
	for plan in [["rear_wheel", Garage.WHEELS[1], "garage/wheel"], ["engine", Garage.ENGINES[1], "garage/engine"], ["frame", Garage.FRAMES[APC], "garage/frame"],
			["plough", Garage.PLOUGHS[0], "garage/plough"], ["steering", 5, "garage/part"]]:
		await wait(0.2)
		Sound.heard.clear()
		garage.set_option(plan[0], plan[1])
		heard([plan[2]], plan[0])
		await wait(0.2)
		garage.set_option(plan[0], plan[1])
		check(Sound.heard.is_empty(), "та же деталь ещё раз молчит")
	main._leave_garage()
	heard(["garage/denied"], "Tab с некупленной машиной")
	await wait(0.2)
	# Настоящая мышь по погасшей и по рабочей кнопке.
	check(garage._drive.disabled, "денег нет, кнопка погасла")
	click(garage._drive)
	heard(["garage/denied"], "клик по погасшей кнопке")
	main.career.money = 100000
	garage._apply()
	await wait(0.2)
	click(garage._drive)
	heard(["ui/click", "garage/buy"], "покупка")
	garage._revert.pressed.emit()
	heard(["ui/back"], "вернуть машину")
	garage._reset.pressed.emit()
	heard(["ui/warning"], "стереть всё?")
	garage._reset.pressed.emit()
	heard(["garage/reset"], "прогресс стёрт")
	garage._reset.mouse_entered.emit()
	heard(["ui/hover"], "курсор на кнопке")

func click(button: Button) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = button.get_global_rect().get_center()
		event.global_position = event.position
		root.push_input(event, true)
