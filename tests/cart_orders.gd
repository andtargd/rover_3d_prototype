extends "res://tests/purpose.gd"
## Заказы на телегу: доска, двор, сдача, отказ, гараж, R, карта; потом рейсы автопилота во все шесть городов «Пустоши».
## godot --headless --path . --fixed-fps 60 --script res://tests/cart_orders.gd -- 0
## Части: 0 - правила, 1 и 2 - дворы «Доставки» и «Пустоши», 3 - дороги и подъёмы,
## 4-21 - рейсы: шесть городов по очереди, в каждый тук-тук с лёгкой, седан с тяжёлой, автобус с тяжёлой.

const LIGHT_CART := 0
const HEAVY_CART := 1
const RIDES := [[TUKTUK, LIGHT_CART], [SEDAN, HEAVY_CART], [BUS, HEAVY_CART]]
const RIDE_TIME := 300.0     # с

var d: Dispatcher
var net: RoadNet

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	d = main.dispatcher
	var args := OS.get_cmdline_user_args()
	for part in ([int(args[0])] if args else range(22)):
		main.select_route(main.DELIVERY if part == 1 else main.WASTELAND)
		await physics_frame
		match part:
			0: await _rules()
			1, 2: await _yards()
			3: await _reach()
			_: await _ride((part - 4) / 3, RIDES[(part - 4) % 3])
	print("\nОшибок: ", failed)
	quit(failed)

func _start(index: int) -> void:
	main.career.unlock_all()
	main.restart(main.BUILDS[index])
	main.horde.clear()
	car = main.vehicle
	await _stand(1.0)

func _stand(seconds: float) -> void:
	car = main.vehicle
	car.handbrake = true
	await drive(seconds, 0, 0)

## Заказ на телегу с доски этого города, нужного вида и в нужный город.
func _cart_order(from: Settlement, to: Settlement, kind: int) -> Order:
	var order: Order = d.offers(from).filter(func(o): return o.is_cart())[0]
	order.to = to
	order.cart = kind
	order.goods = load(Order.CART).KINDS[kind].title
	return order

func _put_car(at: Vector3, yaw: float) -> void:
	car.place(_on_ground(at), Basis(Vector3.UP, yaw))

## Подъехать к телеге: шар в полуметре от дышла, нос от неё.
func _back_up(cart: Node3D) -> void:
	var way: Vector3 = -cart.global_basis.z
	way.y = 0.0
	way = way.normalized()
	_put_car(cart.tip() + way * (0.5 + car.plan.back + 0.1), cart.global_rotation.y)
	await _stand(0.7)

func _hook(cart: Node3D) -> void:
	await _back_up(cart)
	main._use_cart()
	await _stand(1.3)

func _tick() -> void:
	main._physics_process(1.0 / 60.0)

func _rules() -> void:
	print("== Доска")
	await _start(JEEP)
	var home: Settlement = d.towns[0]
	for town in d.towns:
		var list: Array = d.offers(town)
		var towed: Array = list.filter(func(o): return o.is_cart())
		check(list.size() == Dispatcher.BOARD and towed.size() == 1 and not towed[0].urgent() and towed[0].to != town and towed[0].boxes == 0,
			"%s: заказов %d, на телегу один, не срочный: %s, %s" % [town.title, list.size(), towed[0].goods, towed[0].to.title])
	var kinds := {}
	for i in 40:
		d._boards.clear()
		for town in d.towns:
			d._fill_board(town)
			kinds[d.offers(town).filter(func(o): return o.is_cart())[0].cart] = true
	check(kinds.size() == 2, "бывают обе телеги")
	var sample := Order.new()
	sample.from = home
	sample.to = d.towns[1]
	sample.cart = HEAVY_CART
	var plain := Order.new()
	plain.from = home
	plain.to = d.towns[1]
	plain.boxes = 6
	check(sample.pay(0) == plain.pay(6), "тяжёлая стоит как 6 ящиков: %d" % sample.pay(0))
	sample.cart = LIGHT_CART
	plain.boxes = 3
	check(sample.pay(0) == plain.pay(3), "лёгкая как 3: %d" % sample.pay(0))

	print("== Взять")
	var full: Order = d.offers(home).filter(func(o): return not o.is_cart())[0]
	full.boxes = car.cargo.capacity
	d.take(full)
	check(d.free_places() == 0, "кузов полон")
	var order := _cart_order(home, d.towns[1], HEAVY_CART)
	var second := Order.new()
	second.from = home
	second.to = d.towns[2]
	second.cart = LIGHT_CART
	second.goods = "Лёгкая телега"
	d.offers(home).append(second)
	main.open_orders()
	print("       ", _texts(main.orders._offers))
	check(_texts(main.orders._offers).any(func(text): return "500 кг" in text or "250 кг" in text), "на доске видна масса")
	main.orders._take(order)
	check(d.active.has(order) and main.carts.size() == 1 and order.cart_body == main.carts[0] and d.cart_order() == order, "взята с полным кузовом, телега во дворе")
	check(not d.can_take(second) and _texts(main.orders._offers).any(func(text): return "одна уже взята" in text), "вторую не взять")
	d.take(second)
	check(main.carts.size() == 1 and not d.active.has(second), "и в обход кнопки тоже")
	d.offers(home).erase(second)
	main.orders.close()
	await _stand(2.0)
	var cart: Node3D = order.cart_body
	check(home.has_point(cart.global_position) and cart.lean() < 6.0 and not cart.blocks(car, 1.0), "стоит во дворе, до машины %.1f м" % cart.global_position.distance_to(car.global_position))
	check(d.deliver(home) == 0 and d.active.size() == 2, "в своём городе её не принимают")
	main._process(0.0)
	check("стоит " in main.hud._orders.text and " м, " in main.hud._orders.text, "в списке: «%s»" % _line(main.hud._orders.text, "телега"))

	print("== Отвезти и сдать")
	await _hook(cart)
	check(car.cart == cart, "прицеплена")
	main._process(0.0)
	check("на сцепке" in main.hud._orders.text, "в списке: «%s»" % _line(main.hud._orders.text, "телега"))
	var goal: Settlement = order.to
	# Машина во дворе, телега ещё за чертой.
	_put_car(goal.global_position + Vector3(0, 0, 12.5), 0.0)
	await _stand(1.0)
	check(d.town_at(car.global_position) == goal and not order.cart_arrived(goal), "машина уже во дворе, телега ещё нет")
	check(main._cart_hint().begins_with("Телега ещё не во дворе"), "подсказка «%s»" % main._cart_hint())
	main.open_orders()
	check("не во дворе" in main.orders._deliver.text, "в окне: «%s»" % main.orders._deliver.text)
	main.orders.deliver()
	check(d.active.has(order), "не сдана")
	main.orders.close()
	_put_car(goal.global_position, 0.0)
	await _stand(1.0)
	var money: int = main.career.money
	var price := order.pay(0)
	main._use_cart() # отцеплена, но стоит во дворе
	main.open_orders()
	check("тяжёлая телега" in main.orders._deliver.text, "в окне: «%s»" % main.orders._deliver.text.replace("\n", " "))
	main.orders.deliver()
	check(not d.active.has(order) and main.carts.is_empty() and order.cart_body == null and d.delivered >= 1, "сдана отцепленной, с карты исчезла")
	check(main.career.money - money >= price and price > 100, "заплатили %d" % price)
	main.orders.close()
	await _stand(0.5)

	print("== Упала")
	await _start(JEEP)
	order = _cart_order(home, goal, LIGHT_CART)
	d.take(order)
	cart = order.cart_body
	price = order.pay(0)
	await _hook(cart)
	_put_car(goal.global_position, 0.0)
	await _stand(0.5)
	_tip(cart)
	await _stand(2.5)
	check(car.cart == null and order.fell and absf(order.pay(0) - price * Order.DAMAGED) <= 5.0, "плата %d вместо %d, «%s»" % [order.pay(0), price, main.hud._notice])
	check(d.active.has(order) and not order.cart_arrived(goal), "заказ в силе, лежащую не принимают")
	main.open_orders()
	check("лежит" in main.orders._deliver.text and main.orders._deliver.disabled, "в окне: «%s»" % main.orders._deliver.text)
	main.orders.close()
	await drive(1.8, 0, 0, func(): main._lift_cart(1.0 / 60.0, true))
	main._lift_cart(0.0, false)
	check(car.cart == cart and order.cart_arrived(goal), "поднята: можно сдать")
	money = main.career.money
	d.deliver(goal)
	check(main.career.money - money == order.pay(0) and main.vehicle.cart == null and main.carts.is_empty(), "сдана прямо со сцепки за %d" % order.pay(0))
	await _stand(0.5)

	print("== Отказаться")
	await _start(JEEP)
	order = _cart_order(home, goal, LIGHT_CART)
	d.take(order)
	check(d.target == goal, "стрелка на её город")
	order.cart_body.place(_on_ground(Vector3(0, 0, 0)), Basis.IDENTITY)
	_put_car(d.towns[2].global_position, 0.0)
	await _stand(1.0)
	money = main.career.money
	main.open_orders()
	var button: Button = main.orders._active.find_children("*", "Button", true, false)[0]
	check(button.text == "Отказаться от телеги", "в любом городе есть кнопка «%s»" % button.text)
	button.pressed.emit()
	check(d.active.is_empty() and main.carts.is_empty() and d.target == null and main.career.money == money, "заказ пропал, штрафа нет")
	check(d.can_take(_cart_order(d.towns[2], home, HEAVY_CART)), "можно взять следующую")
	main.orders.close()

	print("== R")
	await _start(JEEP)
	order = _cart_order(home, goal, HEAVY_CART)
	d.take(order)
	cart = order.cart_body
	await _hook(cart)
	# Встать с изломом и запомнить.
	cart.follow(0.5)
	await _stand(1.0)
	_tick()
	var bend: float = cart.bend()
	var spot := car.global_position
	_put_car(Vector3(0, 0, 0), 0.0)
	await _stand(0.5)
	main._return_to_checkpoint()
	await _stand(1.0)
	check(car.cart == cart and absf(cart.bend() - bend) < 0.1 and car.global_position.distance_to(spot) < 0.5, "обе вернулись, как стояли: угол %.0f° вместо %.0f°" % [rad_to_deg(cart.bend()), rad_to_deg(bend)])
	_put_car(Vector3(0, 0, 0), 0.0)
	await _stand(0.5)
	main._use_cart()
	await _stand(0.5)
	var left := cart.global_position
	main._return_to_checkpoint()
	await _stand(1.0)
	check(car.cart == null and cart.global_position.distance_to(left) < 0.3 and d.active.has(order), "брошенная в дороге осталась там, заказ в силе")

	print("== Карта")
	main.toggle_map()
	check(main.map.visible, "открыта")
	main.toggle_map()

	print("== Гараж")
	await _start(JEEP)
	order = _cart_order(home, goal, HEAVY_CART)
	d.take(order)
	cart = order.cart_body
	await _hook(cart)
	for index: int in [BUS, TUKTUK, APC]:
		main.open_garage()
		await _stand(0.5)
		check(main.parked and main.carts == [cart] and not cart.visible and main.vehicle.cart == null, "гараж открыт: телега ждёт")
		for other: int in [MUSCLE, index]: # примерить одну, уехать на другой
			main.garage.choose(main.BUILDS[other])
			await physics_frame
		main._leave_garage()
		await _stand(1.5)
		check(main.build.same_as(main.BUILDS[index]) and car.cart == cart and cart.visible and cart.lean() < 8.0 and cart.tip().distance_to(car.ball()) < 0.1 and d.active == [order],
			"%s: телега снова на сцепке, наклон %.0f°" % [main.build.title, cart.lean()])
	main._use_cart()
	left = cart.global_position
	main.open_garage()
	await physics_frame
	main._leave_garage()
	await _stand(1.0)
	check(car.cart == null and cart.visible and not cart.blocks(car), "отцепленная так и ждёт отдельно, сдвиг %.1f м" % cart.global_position.distance_to(left))

	print("== Конец заезда")
	main.restart(main.build)
	check(main.carts.is_empty() and d.active.is_empty(), "новый заезд: телеги нет")
	await _start(JEEP)
	order = _cart_order(home, goal, LIGHT_CART)
	d.take(order)
	await _hook(order.cart_body)
	_put_car(Vector3(0, 0, 0), 0.0)
	car.hurt(10000.0)
	await drive(0.5, 0, 0)
	check(main.finished, "прочность кончилась")
	main.restart(main.build)
	check(main.carts.is_empty() and d.active.is_empty(), "и телега пропала вместе с заказом")
	d.take(_cart_order(home, goal, LIGHT_CART))
	await _stand(0.5)
	_put_car(Vector3(0, 0, 0), 0.0)
	main.open_garage()
	check(not main.parked and main.carts.is_empty() and d.active.is_empty(), "гараж в дороге: новый заезд, телеги нет")
	main._leave_garage()
	d.take(_cart_order(home, goal, LIGHT_CART))
	main.select_route(main.TEST_GROUND)
	await physics_frame
	check(main.carts.size() == 2, "на полигоне свои две")
	main.select_route(main.WASTELAND)
	await physics_frame
	check(main.carts.is_empty(), "обратно: пусто")
	# Чит: прыжок в город с телегой
	await _start(JEEP)
	home = d.towns[0]
	goal = d.towns[1]
	order = _cart_order(home, goal, LIGHT_CART)
	d.take(order)
	await _hook(order.cart_body)
	main._jump_to(goal)
	await _stand(1.0)
	check(car.cart == order.cart_body and order.cart_arrived(goal), "прыжок из читов: телега с машиной")

func _tip(cart: Node3D) -> void:
	cart.global_transform = Transform3D(Basis(cart.global_basis.z, PI / 2.0) * cart.global_basis, cart.global_position + Vector3.UP * 0.5)

func _texts(box: Container) -> Array:
	return box.find_children("*", "Button", true, false).map(func(button): return button.text)

func _line(text: String, word: String) -> String:
	for line in text.split("\n"):
		if word in line:
			return line
	return ""

## В каждом городе телеге есть место, к ней можно подъехать, а от стены R ставит обеих туда, где просторно.
func _yards() -> void:
	for town: Settlement in d.towns:
		print("== ", town.title)
		for index: int in [TUKTUK, BUS]:
			for corner in 4:
				await _start(index)
				var way := Vector3(sin(corner * TAU / 4.0), 0, cos(corner * TAU / 4.0))
				_put_car(town.global_position + way * (corner % 3) * 4.0, corner * TAU / 4.0 + 0.6)
				await _stand(0.7)
				var order := _cart_order(town, d.towns[0] if town != d.towns[0] else d.towns[1], corner % 2)
				d.take(order)
				var cart: Node3D = order.cart_body
				await _stand(1.5)
				var middle := town.global_position
				var far := Vector2(cart.global_position.x - middle.x, cart.global_position.z - middle.z).length()
				var ok: bool = far < 12.5 and far > 7.5 and cart.lean() < 8.0 and not cart.blocks(car, 1.0) and cart._is_free(cart.global_transform)
				await _hook(cart)
				ok = ok and car.cart == cart and cart.lean() < 8.0
				# Развернуться и выехать к середине
				car.handbrake = false
				var gone := await drive(8.0, 0.6, 0, func(): return Vector2(car.global_position.x - middle.x, car.global_position.z - middle.z).length() < 1.5)
				check(ok and car.cart == cart and gone < 8.0, "%s, %d: телега в %.1f м от середины, прицепил и вывез к ней за %.1f с" % [main.build.title, corner, far, gone])
		# Кормой к домам: за машиной телеге не встать
		await _start(BUS)
		var order := _cart_order(town, d.towns[0] if town != d.towns[0] else d.towns[1], HEAVY_CART)
		d.take(order)
		var cart: Node3D = order.cart_body
		await _hook(cart)
		var moved := 0
		var bad := 0
		for i in 12:
			var out := Vector3(sin(i * TAU / 12.0), 0, cos(i * TAU / 12.0))
			var at := _on_ground(town.global_position + out * 12.0)
			main.last_stop = Transform3D(Basis(Vector3.UP, i * TAU / 12.0), at)
			main.last_bend = 0.0
			main._return_to_checkpoint()
			await _stand(1.0)
			moved += int(Vector2(car.global_position.x - at.x, car.global_position.z - at.z).length() > 3.0)
			if car.cart != cart or not cart._is_free(cart.global_transform) or cart.lean() > 15.0:
				bad += 1
				print("       сторона %d: на сцепке %s, свободно %s, наклон %.0f°, угол %.0f°, машина ушла на %.1f м" % [i, car.cart == cart, cart._is_free(cart.global_transform), cart.lean(), rad_to_deg(cart.bend()) if car.cart else 0.0, car.global_position.distance_to(at)])
		check(bad == 0, "R кормой к домам, 12 сторон: телега нигде не в стене, на середину двора пришлось встать %d раз" % moved)

## Тупиков нет: с любой телегой любая машина доезжает по твёрдым дорогам. И подъём, обещанный доской, настоящий.
func _reach() -> void:
	print("== Дороги")
	for map: int in [main.WASTELAND, main.DELIVERY]:
		main.select_route(map)
		await physics_frame
		net = RoadNet.new(main.track)
		for build: BuildData in main.BUILDS:
			var skill := _tow_skill(build, 500.0)
			var ok := range(net.towns.size()).all(func(i): return net.times(i, skill).all(func(time): return time < INF))
			check(ok, "%s, %s: с 500 кг из любого города в любой" % [main.ROUTES[map], build.title])
	print("== Подъём с места")
	main.select_route(main.TEST_GROUND)
	await physics_frame
	for index in main.BUILDS.size():
		for kind: int in [LIGHT_CART, HEAVY_CART]:
			var angle := 0
			var took := ""
			for lane: Array in [[-13.0, 15, -35.0], [0.0, 22, -38.5], [13.0, 30, -41.5]]:
				await spawn(index, lane[0], lane[2])
				main._clear_carts()
				var cart: Node3D = main.add_cart(kind, car.ball() + Vector3(0, 0, 3), 0.0)
				cart.join(car)
				cart.follow(0.0)
				car.handbrake = true
				await drive(0.7, 0, 0)
				angle = Master.new(car.plan, car.cargo.count()).climb(cart.mass)
				car.handbrake = false
				var from := car.global_position
				await drive(4.0, 1, 0, func(): hold_line(true, lane[0], 0); return false)
				var climbed: bool = car.global_position.z < from.z - 2.0
				took += " %d° %s" % [lane[1], "да" if climbed else "нет"]
				if absi(angle - lane[1]) > 3: # на самой границе решают сантиметры
					check(climbed == (angle > lane[1]), "%s, %s: обещано %d°, %d° %s" % [main.build.title, cart.title().to_lower(), angle, lane[1], "взял" if climbed else "не взял"])
			print("       %s, %s: обещано %d°,%s" % [main.build.title, "500" if kind else "250", angle, took])

## С телегой остаются твёрдые дороги, а мосты держат обеих.
func _tow_skill(build: BuildData, towed: float) -> RoadNet.Skill:
	var skill := RoadNet.Skill.new(build, 4)
	skill.mass += towed
	skill.shallow = 0.0
	skill.deep = 0.0
	skill.swamp = 0.0
	skill.scree = false
	skill.dunes = false
	skill.jump = 0.0
	return skill

## Взять заказ на доске, прицепить, довезти автопилотом, сдать.
func _ride(number: int, pair: Array) -> void:
	net = RoadNet.new(main.track)
	var to: Settlement = d.towns[number]
	var from: Settlement = d.towns[(number + 5) % 6]
	if pair[0] == BUS: # из соседнего города на развилке разворот почти назад: автопилот на автобусе не вписывается в него и без телеги
		from = d.towns[{1: 2, 5: 0}.get(number, (number + 5) % 6)]
	await _start(pair[0])
	_put_car(from.global_position, 0.0)
	await _stand(0.7)
	main.open_orders()
	var order := _cart_order(from, to, pair[1])
	main.orders._take(order)
	main.orders.close()
	_load_car()
	var cart: Node3D = order.cart_body
	await _hook(cart)
	print("== %s, %s: %s - %s" % [main.build.title, cart.title().to_lower(), from.title, to.title])
	check(car.cart == cart, "прицеплена во дворе")
	_plan_ride(net.path(net.towns.find(from), net.towns.find(to), _tow_skill(main.build, cart.mass)), from)
	car.handbrake = false
	at = 0
	var time := 0.0
	var still := 0.0
	var lean := 0.0
	var backs := ""
	while at < path.size() - 2 and still < 6.0 and time < RIDE_TIME and car.cart:
		await physics_frame
		time += 1.0 / 60.0
		_steer_along()
		lean = maxf(lean, cart.lean())
		still = still + 1.0 / 60.0 if car.linear_velocity.length() < 0.7 else 0.0
		if still > 2.0 and backs.count("(") < 3: # упёрся: сдать назад, как игрок
			backs += " (%.0f, %.0f; излом %.0f°)" % [car.global_position.x, car.global_position.z, rad_to_deg(cart.bend())]
			await drive(2.5, -0.7, 0)
			still = 0.0
	var here := car.global_position
	check(at >= path.size() - 2 and car.cart == cart, "доехал за %.0f с, крен телеги до %.0f°, конец (%.0f, %.1f, %.0f), точка %d из %d%s" % [time, lean, here.x, here.y, here.z, at, path.size(), ", сдавал назад" + backs if backs else ""])
	await drive(3.0, 0, 0, func(): car.handbrake = true; return car.speed_kmh() < 2.0)
	await _stand(0.5)
	var money: int = main.career.money
	main.open_orders()
	main.orders.deliver()
	check(main.career.money - money == order.pay(0) and main.carts.is_empty() and not d.active.has(order), "сдана, заплатили %d" % (main.career.money - money))

## Ось пути из рёбер сети: куски дорог между узлами, мосты - прямо.
func _plan_ride(way: Array, from: Settlement) -> void:
	path.clear()
	var slick := []
	var here: int = net._town_nodes[net.towns.find(from)]
	for index: int in way:
		var edge: Array = net.edges[index]
		var there: int = edge[1] if edge[0] == here else edge[0]
		var points := PackedVector3Array()
		var grip := 1.2
		if edge[5]:
			var road: Road = main.track.get_node("Roads/" + edge[5])
			var all := road.points()
			var a := _nearest(all, net.nodes[here])
			var b := _nearest(all, net.nodes[there])
			points = all.slice(mini(a, b), maxi(a, b) + 1)
			if a > b:
				points.reverse()
			grip = road.surface.grip * (0.7 if road.bumps > 0.3 else 1.0)
		else:
			for i in 9:
				points.append(net.nodes[here].lerp(net.nodes[there], i / 8.0))
		for point in points:
			if path.is_empty() or path[-1].distance_to(point) > 1.5:
				path.append(point)
				slick.append(grip * 0.8) # с телегой осторожнее
		here = there
	_set_speeds(slick)

func _nearest(points: PackedVector3Array, to: Vector3) -> int:
	var best := 0
	for i in points.size():
		if points[i].distance_to(to) < points[best].distance_to(to):
			best = i
	return best
