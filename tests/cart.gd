extends "res://tests/stage1.gd"
## Телега: прицепить и отцепить, разворот, задний ход, подъём 15°, падение и подъём, R, помехи, мосты.
## godot --headless --path . --fixed-fps 60 --script res://tests/cart.gd -- 0
## Аргумент: 0-8 - готовая машина с обеими телегами, 9 - правила, 10 - мосты «Пустоши», 11 - зомби, 12 - вид и советы, без него - всё.

const LIGHT := 0
const HEAVY := 1
const BUS := 7
const TITLES := ["лёгкая", "тяжёлая"]
const GAP := 0.10            # м, больше шар и дышло не расходятся

var cart: Node3D
var gap := 0.0
var top_lean := 0.0
var top_bend := 0.0

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	var args := OS.get_cmdline_user_args()
	for part in ([int(args[0])] if args else range(13)):
		main.select_route(main.WASTELAND if part == 10 else main.TEST_GROUND)
		await physics_frame
		if part == 9:
			await _rules()
		elif part == 10:
			await _bridges()
		elif part == 11:
			await _zombies()
		elif part == 12:
			await _finish()
		else:
			print("== ", main.BUILDS[part].title)
			for kind: int in [LIGHT, HEAVY]:
				await _tow(part, kind)
	print("\nОшибок: ", failed)
	quit(failed)

## Поставить машину, а за ней телегу: aside - вбок от шара, back - назад от него, м; turn - её поворот, градусы.
func _behind(index: int, kind: int, x := 0.0, z := 0.0, yaw := 0.0, aside := 0.0, back := 0.3, turn := 0.0) -> void:
	await spawn(index, x, z, yaw)
	main._clear_carts()
	var heading := Basis(Vector3.UP, deg_to_rad(yaw + turn))
	var tip := car.ball() + Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3(aside, 0, back)
	var at := tip + heading.z * 2.4
	cart = main.add_cart(kind, Vector3(at.x, main.track.ground(at.x, at.z), at.z), deg_to_rad(yaw + turn))
	car.handbrake = true
	await drive(1.0, 0, 0)

func _press() -> void:
	main._use_cart()
	await drive(1.3, 0, 0)
	car.handbrake = false

func _hooked(index: int, kind: int, x := 0.0, z := 0.0, yaw := 0.0) -> void:
	await _behind(index, kind, x, z, yaw)
	await _press()
	top_lean = 0.0
	top_bend = 0.0

func _watch() -> void:
	if car.cart:
		gap = maxf(gap, cart.tip().distance_to(car.ball()))
		top_bend = maxf(top_bend, absf(rad_to_deg(cart.bend())))
	top_lean = maxf(top_lean, cart.lean())

func _tow(index: int, kind: int) -> void:
	var name := "%s: " % TITLES[kind]
	gap = 0.0
	# Подъехал криво: шар в полутора метрах сбоку, телега под углом.
	await _behind(index, kind, 0, 0, 0, 1.3, 0.9, 25.0)
	check(cart.state == cart.State.PARKED and cart.lean() < 6.0, name + "стоит на опорах, наклон %.1f°" % cart.lean())
	check(main._cart_hint().begins_with("T: прицепить"), "подсказка «%s»" % main._cart_hint())
	await _press()
	check(car.cart == cart and cart.tip().distance_to(car.ball()) < GAP, "прицеплена, зазор %.2f м" % cart.tip().distance_to(car.ball()))
	check(is_equal_approx(car.train_mass(), car.total_mass() + cart.mass), "вместе %.0f кг" % car.train_mass())

	# Разгон, потом тормоз
	await _hooked(index, kind, 28, 21, 90)
	var t30 := await drive(12.0, 1, 0, func(): hold_line(false, 21, 90); _watch(); return car.speed_kmh() > 30.0)
	var from := car.global_position
	await drive(6.0, -1, 0, func(): _watch(); return car.linear_velocity.dot(-car.global_basis.z) < 0.5)
	print("       0-30 км/ч за %.1f с, тормоз %.1f м, излом до %.0f°" % [t30, car.global_position.distance_to(from), top_bend])

	# Разворот: 180° на малой скорости
	await _hooked(index, kind, -20, 21, -90)
	var turned := [0.0, car.global_rotation.y]
	var t180 := await drive(20.0, 1, 1, func():
		_watch()
		car.throttle = 1.0 if car.speed_kmh() < 12.0 else 0.0
		turned[0] += wrapf(car.global_rotation.y - turned[1], -PI, PI)
		turned[1] = car.global_rotation.y
		return absf(turned[0]) >= PI)
	check(t180 < 20.0 and car.cart == cart and top_lean < 30.0, "разворот за %.1f с, крен телеги %.0f°, излом %.0f°" % [t180, top_lean, top_bend])

	# Задний ход с прямым рулём
	await _hooked(index, kind, -35, 21, 90)
	from = car.global_position
	await drive(12.0, -1, 0, func(): _watch(); return top_bend > 45.0 or car.global_position.distance_to(from) > 15.0)
	check(car.global_position.distance_to(from) > 15.0 and car.cart == cart, "назад %.0f м, излом %.0f°" % [car.global_position.distance_to(from), top_bend])
	# С повёрнутым рулём помощь не спасает: это только измерение
	await _hooked(index, kind, -35, 21, 90)
	var folded := await drive(6.0, -1, 1.0, func(): _watch(); return top_bend > 60.0)
	print("       назад с рулём: %s" % ("сложилась за %.1f с" % folded if folded < 6.0 else "не сложилась, излом %.0f°" % top_bend))

	# Подъёмы
	for lane: Array in [[-13.0, 15], [0.0, 22], [13.0, 30]]:
		await _hooked(index, kind, lane[0], -14)
		var up := await drive(20.0, 1, 0, func(): hold_line(true, lane[0], 0); _watch(); return car.global_position.z < -49.0)
		var text := "подъём %d°: %s" % [lane[1], "%.1f с" % up if up < 20.0 else "не заехал"]
		if lane[1] == 15:
			check(up < 20.0 and car.cart == cart, text)
		else:
			print("       ", text)

	# Полный руль на скорости: лёгкая не падает, тяжёлая может
	await _hooked(index, kind, 28, 21, 90)
	await drive(8.0, 1, 0, func(): hold_line(false, 21, 90); return car.speed_kmh() > 35.0)
	top_lean = 0.0
	await drive(3.0, 0.4, 1, func(): _watch(); return false)
	await drive(2.0, 0, 0)
	var fell: bool = cart.is_lying()
	if kind == LIGHT:
		check(not fell, "полный руль на 35 км/ч: крен телеги %.0f°" % top_lean)
	else:
		print("       полный руль на 35 км/ч: крен телеги %.0f°%s" % [top_lean, ", упала" if fell else ""])

	# Упала на бок: отцепляется сама, T ставит на колёса и на сцепку
	await _hooked(index, kind)
	_tip_over()
	await drive(2.5, 0, 0)
	check(car.cart == null and cart.is_lying() and car.global_basis.y.y > 0.9, "упала: отцепилась, машина стоит")
	check(main._cart_hint() == "Держите T: поднять телегу", "подсказка «%s»" % main._cart_hint())
	await _hold(1.8)
	check(car.cart == cart and cart.lean() < 8.0, "поднята и снова на сцепке, наклон %.0f°" % cart.lean())
	check(gap > 0.0 and gap < GAP, "шар и дышло расходились до %.3f м" % gap)

func _tip_over() -> void:
	var side := cart.global_basis.z
	cart.global_transform = Transform3D(Basis(side, PI / 2.0) * cart.global_basis, cart.global_position + Vector3.UP * 0.5)

func _hold(seconds: float) -> void:
	await drive(seconds, 0, 0, func(): main._lift_cart(1.0 / 60.0, true))
	main._lift_cart(0.0, false)

func _key(seconds: float) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = KEY_T
		event.pressed = down
		Input.parse_input_event(event)
		await drive(seconds if down else 0.1, 0, 0)

func _rules() -> void:
	print("== Правила")
	await spawn(JEEP)
	check(main.carts.size() == 2 and main.carts.map(func(c): return c.mass) == [250.0, 500.0], "на полигоне обе телеги")
	check(car.cart == null and main._cart_hint() == "", "вдали от них подсказки нет: «%s»" % main._cart_hint())
	for index: int in [0, main.SANDBOX, main.DELIVERY]:
		main.select_route(index)
		await physics_frame
		check(main.carts.is_empty(), "%s: телег нет" % main.ROUTES[index])
	main.select_route(main.TEST_GROUND)
	await physics_frame

	# Стоит там, где бросили: на подъёмах и на косогоре, дышлом в любую сторону
	await spawn(JEEP)
	for spot: Array in [[-13.0, -36.0, "15°"], [0.0, -38.0, "22°"], [41.0, 20.0, "косогор 15°"], [41.0, 0.0, "косогор 22°"]]:
		for yaw: float in [0.0, 90.0, 180.0]:
			for kind: int in [LIGHT, HEAVY]:
				main._clear_carts()
				cart = main.add_cart(kind, Vector3(spot[0], main.track.ground(spot[0], spot[1]), spot[1]), deg_to_rad(yaw))
				await drive(2.0, 0, 0)
				var place := cart.global_position
				await drive(5.0, 0, 0)
				check(cart.global_position.distance_to(place) < 0.1 and not cart.is_lying(), "%s, %s, поворот %.0f: сползла на %.2f м, наклон %.0f°" % [
					spot[2], TITLES[kind], yaw, cart.global_position.distance_to(place), cart.lean()])

	# Далеко, на ходу
	await _behind(JEEP, LIGHT, 0, 0, 0, 0.0, 3.0)
	main._use_cart()
	check(cart.state == cart.State.PARKED and main._cart_hint() == "", "дальше 2,5 м не цепляется")
	await _behind(JEEP, LIGHT, 0, 0, 0, 0.0, 1.0)
	car.linear_velocity = Vector3(0, 0, -4)
	main._use_cart()
	check(cart.state == cart.State.PARKED and main._cart_hint().begins_with("Остановитесь"), "на ходу не цепляется: «%s»" % main._cart_hint())
	# Уехал, пока подтягивалась
	await _behind(JEEP, LIGHT)
	main._use_cart()
	await drive(0.3, 0, 0)
	car.handbrake = false
	car.linear_velocity = Vector3(0, 0, -6)
	await drive(1.0, 1, 0)
	check(cart.state == cart.State.PARKED and car.cart == null and cart.lean() < 10.0, "машина уехала: телега осталась стоять")

	# Отцепить и уехать
	await _hooked(JEEP, HEAVY)
	main._cart_tip = 0.0 # совет про тяжёлую проверяет _finish
	check(main._cart_hint() == "T: отцепить телегу", "подсказка «%s»" % main._cart_hint())
	main._use_cart()
	check(car.cart == null, "отцеплена")
	var left := cart.global_position
	await drive(2.0, 1, 0)
	check(cart.global_position.distance_to(left) < 0.15 and car.global_position.distance_to(left) > 6.0, "машина уехала, телега на месте: %.2f м" % cart.global_position.distance_to(left))
	# R без неё
	main._return_to_checkpoint()
	await drive(1.0, 0, 0)
	check(car.cart == null and cart.global_position.distance_to(left) < 0.2, "R туда, откуда уехал: телега за машиной не мешает и стоит, где стояла")
	cart.place(car.global_position + Vector3(0.5, 0, 0), Basis.IDENTITY)
	main._return_to_checkpoint()
	await drive(1.0, 0, 0)
	check(car.cart == null and not cart.is_lying() and not cart.blocks(car) and car.global_basis.y.y > 0.95, "R туда, где она стоит: отодвинута вбок на %.1f м" % absf(car.to_local(cart.global_position).x))
	await _hooked(JEEP, HEAVY, -40, 0, 0)
	main._use_cart()
	left = cart.global_position
	main._return_to_checkpoint()
	await drive(1.0, 0, 0)
	check(car.cart == null and cart.global_position.distance_to(left) < 0.2, "R: брошенная остаётся")
	# R с ней, в каждой точке возврата
	for point: Checkpoint in main.track.find_children("*", "Checkpoint"):
		await spawn(BUS, 28, 21, 90) # на склоне автобус съезжает и без телеги
		var alone := await _return_to(point)
		await _hooked(BUS, HEAVY, 28, 21, 90)
		var away := await _return_to(point)
		check(car.cart == cart and cart.lean() < 25.0 and cart.tip().distance_to(car.ball()) < GAP and away < alone + 0.5,
			"R к %s: вместе, наклон телеги %.0f°, зазор %.2f м, от точки %.1f м, без телеги %.1f" % [point.name, cart.lean(), cart.tip().distance_to(car.ball()), away, alone])

	# Флажок задевает только машина
	await _hooked(JEEP, LIGHT, 0, -24)
	main.checkpoint = null
	cart.unhitch()
	cart.place(main.track.get_node("SandNorth").global_position, Basis.IDENTITY)
	await drive(0.5, 0, 0)
	check(main.checkpoint == null, "телега флажки не проходит")

	# Скала за машиной
	await _behind(JEEP, LIGHT, 0, 0, 0, 0.0, 1.0)
	var rock := StaticBody3D.new()
	Look.collider(rock, Vector3(1, 2, 1), Vector3.ZERO)
	main.add_child(rock)
	rock.global_position = car.ball() + Vector3(0, 0, 2.0)
	cart.place(Vector3(1.6, main.track.ground(1.6, car.ball().z + 2.4), car.ball().z + 2.4), Basis(Vector3.UP, 0.1))
	await drive(0.2, 0, 0)
	main._use_cart()
	check(cart.state == cart.State.PARKED and "мешает" in main._cart_hint(), "мешает скала: «%s»" % main._cart_hint())
	rock.free()

	# Отпустил T на полпути
	await _hooked(JEEP, HEAVY)
	_tip_over()
	await drive(2.5, 0, 0)
	await _hold(0.5)
	await drive(2.0, 0, 0)
	check(car.cart == null and cart.state == cart.State.PARKED, "отпустил T раньше времени: не прицеплена")
	# Поднять далеко от шара: встаёт на месте
	cart.place(Vector3(car.global_position.x, main.track.ground(0, car.global_position.z - 5.0), car.global_position.z - car.plan.reach - 2.0), Basis(Vector3.UP, 1.5))
	_tip_over()
	await drive(2.0, 0, 0)
	check(cart.is_lying(), "лежит перед носом машины")
	left = cart.global_position
	await _hold(1.8)
	await drive(1.0, 0, 0)
	check(car.cart == null and cart.lean() < 10.0 and cart.global_position.distance_to(left) < 1.0, "поднята на месте, наклон %.0f°" % cart.lean())

	# Упала машина: сцепка держит
	await _hooked(0, LIGHT)
	car.global_transform = Transform3D(Basis(car.global_basis.z, PI / 2.0) * car.global_basis, car.global_position + Vector3.UP * 0.6)
	await drive(3.0, 0, 0)
	check(car.is_lying() and car.cart == cart and not cart.lean() > 30.0, "машина упала, телега на сцепке")
	var side := car.righting_side()
	await drive(5.0, 1, side, func(): return car.global_basis.y.y > 0.95)
	check(car.global_basis.y.y > 0.9 and car.cart == cart, "машина встала рулём и газом, телега с ней")

	# Настоящей клавишей: прицепить, отцепить, поднять
	await _behind(JEEP, HEAVY)
	main.set_physics_process(true)
	await _key(0.1)
	await drive(1.5, 0, 0)
	check(car.cart == cart and main.camera.towing, "клавиша T: прицеплена, камера отъехала")
	await _key(0.1)
	check(car.cart == null, "ещё раз T: отцеплена")
	_tip_over()
	await drive(2.0, 0, 0)
	await _key(2.0)
	check(car.cart == cart, "держать T: поднята и на сцепке")
	main.set_physics_process(false)

	# Новый заезд и смена машины
	main.restart(main.BUILDS[BUS])
	check(main.carts.size() == 2 and main.vehicle.cart == null, "новый заезд: телеги на своих местах")
	await _hooked(JEEP, LIGHT)
	main.open_garage()
	await physics_frame
	check(main.vehicle.cart == null and main.carts.all(func(c): return not c.visible), "гараж: телега не мешает")
	main._leave_garage()
	await physics_frame
	check(main.carts.size() == 2 and main.carts.all(func(c): return c.visible), "после гаража обе на месте")

## R к этой точке. Возвращает, на сколько метров машина потом съехала.
func _return_to(point: Checkpoint) -> float:
	main._on_checkpoint(point)
	main._return_to_checkpoint()
	car.handbrake = true
	await drive(1.5, 0, 0)
	return Vector2(car.global_position.x - point.global_position.x, car.global_position.z - point.global_position.z).length()

## Мост считает машину с телегой.
func _bridges() -> void:
	print("== Мосты")
	for job: Array in [["BridgeNorth", APC, LIGHT, true], ["BridgeNorth", APC, HEAVY, false], ["BridgeSouth", JEEP, HEAVY, true], ["Overpass", JEEP, HEAVY, false]]:
		var bridge: Bridge = main.track.get_node("Bridges/" + job[0])
		main.restart(main.BUILDS[job[1]])
		main.horde.clear()
		car = main.vehicle
		var side := bridge.global_basis.z
		var at := bridge.global_position + side * (bridge.length / 2.0 + 12.0)
		car.place(Vector3(at.x, main.track.ground(at.x, at.z), at.z), Basis(Vector3.UP, atan2(side.x, side.z)))
		await drive(0.5, 0, 0)
		cart = main.add_cart(job[2], car.ball() + side * 3.0, atan2(side.x, side.z))
		cart.car = car
		cart.follow()
		var mass := car.train_mass()
		check(bridge.holds(mass) == job[3] and (main._bridge_hint() == "") == job[3], "%s, %s, %.0f кг: «%s»" % [job[0], TITLES[job[2]], mass, main._bridge_hint()])
		check(bridge.holds(car.total_mass()), "без телеги держит")
		var axis := -side
		var far := bridge.length / 2.0 + car.plan.reach + car.plan.back + 4.0
		await drive(20.0, 1, 0, func():
			var from := car.global_position - bridge.global_position
			var nose := -car.global_basis.z
			car.throttle = clampf((6.0 - car.linear_velocity.dot(nose)) * 0.6, -1.0, 1.0)
			car.steer_input = clampf(-from.dot(bridge.global_basis.x) * 0.15 - nose.dot(bridge.global_basis.x) * 1.6, -1.0, 1.0)
			return from.dot(axis) > far or from.y < -3.0)
		check((bridge.state != Bridge.State.FALLEN) == job[3], "мост %s" % ("выдержал" if bridge.state != Bridge.State.FALLEN else "упал"))
		check(car.cart == cart, "телега на сцепке")

# Зомби

## Зомби в точке из координат этого тела.
func _undead(from: Node3D, at: Vector3) -> Zombie:
	var point := from.to_global(at)
	return main.horde.add(Vector3(point.x, 0, point.z), car.global_rotation.y)

func _rush(speed: float) -> void:
	car.handbrake = false
	for body: RigidBody3D in [car, cart] + car.cargo.boxes:
		body.linear_velocity = -car.global_basis.z * speed

func _zombies() -> void:
	print("== Зомби")
	for kind: int in [LIGHT, HEAVY]:
		for plan: Array in [[40.0, Zombie.State.DEAD, "погиб"], [18.0, Zombie.State.FALL, "упал"]]:
			# Между машиной и телегой: сбить его может только телега.
			await _hooked(4, kind, 28, 21, 90)
			_rush(plan[0] / 3.6)
			var zombie := _undead(cart, Vector3(0.2, 0, -cart.LONG / 2.0 - 0.9))
			var before := car.speed_kmh()
			for i in 30:
				await physics_frame
				if zombie.state in [Zombie.State.DEAD, Zombie.State.FALL]:
					break
			check(zombie.state == plan[1], "%s, %d км/ч: %s, скорость %.0f → %.0f" % [TITLES[kind], plan[0], plan[2], before, car.speed_kmh()])
			await drive(1.5, 0, 0, func(): _watch())
			check(car.cart == cart and top_lean < 30.0 and car.health == 100.0, "сцепка цела, крен %.0f°, прочность %.0f" % [top_lean, car.health])
			check(main.horde.killed == int(plan[1] == Zombie.State.DEAD) or zombie.state == Zombie.State.DEAD, "сбито: %d" % main.horde.killed)
		# Задом: корма телеги
		await _hooked(4, kind, 28, 21, 90)
		var behind := _undead(cart, Vector3(0.2, 0, cart.LONG / 2.0 + 1.5))
		_rush(-5.0)
		await drive(0.8, -1, 0, func(): return not behind.upright())
		check(behind.state == Zombie.State.FALL, "%s, задом 18 км/ч: упал" % TITLES[kind])
	# Хвост телеги в заносе: зомби стоит сбоку, машина его не задевает
	await _hooked(4, HEAVY, 28, 21, 90)
	var aside := _undead(cart, Vector3(cart.WIDE / 2.0 + 0.9, 0, 0.8))
	cart.angular_velocity = Vector3.UP * 5.0
	cart.linear_velocity = cart.global_basis.x * 7.0
	await drive(0.5, 0, 0, func(): return not aside.upright())
	check(not aside.upright(), "сбит боком телеги")
	# Тихий ход: толкает, но не калечит
	await _hooked(4, LIGHT, 28, 21, 90)
	var slow := _undead(cart, Vector3(0.0, 0, cart.LONG / 2.0 + 0.6))
	_rush(-1.5)
	await drive(0.6, 0, 0, func(): _rush(-1.5))
	check(slow.state != Zombie.State.FALL and slow.state != Zombie.State.DEAD, "задом 5 км/ч: на ногах")
	# Погоня сзади: телегу обходят, сквозь неё не идут и на ней не висят
	for turn: float in [0.0, 0.5]:
		await _hooked(4, HEAVY, 0, 0, 0)
		car.handbrake = true
		var chaser := _undead(cart, Vector3(0.0, 0, 9.0))
		chaser.global_position += cart.global_basis.x * turn
		chaser.notice()
		var inside := [0]
		var time := await drive(12.0, 0, 0, func():
			car.handbrake = true
			var local := cart.to_local(chaser.global_position + Zombie.CHEST)
			inside[0] += int(chaser.state == Zombie.State.RUN and cart.hull().grow(-0.05).has_point(local))
			return chaser.state == Zombie.State.HANG)
		check(time < 6.0 and inside[0] == 0, "обошёл телегу и уцепился за машину за %.1f с, внутри телеги %d шагов" % [time, inside[0]])
	# Отцепленная и стоящая никого не сбивает
	await _behind(4, LIGHT, 0, 0, 0, 0.0, 6.0)
	var near := _undead(cart, Vector3(1.0, 0, 0))
	near.notice()
	await drive(1.0, 0, 0)
	check(near.state != Zombie.State.FALL and near.state != Zombie.State.DEAD, "о стоящую телегу не убиваются")
	main.horde.clear()

# Вид и советы

func _finish() -> void:
	print("== Вид и советы")
	await _behind(4, HEAVY)
	check(not cart._bands.any(func(band): return band.visible), "без заказа полосы города нет")
	cart.mark(Color.RED)
	check(cart._bands.size() == 2 and cart._bands.all(func(band): return band.visible), "по заказу полоса есть")
	await _press()
	check("плавно" in main._cart_hint(), "совет про тяжёлую: «%s»" % main._cart_hint())
	for i in 60 * 7:
		main._lift_cart(1.0 / 60.0, false)
	check(main._cart_hint() == "T: отцепить телегу", "через 6 с совет уходит")
	await _behind(4, LIGHT)
	await _press()
	check(main._cart_hint() == "T: отцепить телегу", "про лёгкую совета нет")
	for index in main.BUILDS.size():
		var master := Master.new(Blueprint.new(main.BUILDS[index]), 4)
		print("       %s: %s" % [main.BUILDS[index].title, master.towing()])
	check("не тронется" not in Master.new(Blueprint.new(main.BUILDS[0]), 4).towing(), "тук-тук тяжёлую с места берёт")
	main.select_route(main.TEST_GROUND)
	check("телегой" in main.garage._verdict.text, "в гараже полигона: «%s»" % main.garage._verdict.text)
	main.select_route(0)
	check("телегой" not in main.garage._verdict.text, "на слаломе телег нет, и мастер о них молчит")
