extends "res://tests/delivery.gd"
## Упавшие ящики: подобрать в кузов, вернуть в заказ, когда нельзя.
## godot --headless --path . --fixed-fps 60 --script res://tests/pickup.gd -- 0
## Аргумент: сборка 0-8, 9 - заказы, без него - всё.

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	var args := OS.get_cmdline_user_args()
	for part in ([int(args[0])] if args else range(main.BUILDS.size() + 1)):
		if part < main.BUILDS.size():
			main.select_route(main.TEST_GROUND)
			await physics_frame
			await _one(part)
		main.select_route(main.DELIVERY)
		await physics_frame
		if part < main.BUILDS.size():
			await _full(part)
		else:
			await _orders()
	quit(failed)

## Положить ящик на землю сбоку от машины, на таком расстоянии от борта.
func _throw(box: RigidBody3D, gap: float) -> void:
	var at := car.global_position + car.global_basis.x * (car.full_width() / 2.0 + gap)
	box.global_position = Vector3(at.x, main.track.ground(at.x, at.z) + 0.3, at.z)
	box.linear_velocity = Vector3.ZERO

func _hold(seconds: float) -> void:
	for i in int(seconds * 60.0):
		main._pick_up(1.0 / 60.0, true)
		await physics_frame

func _one(index: int) -> void:
	print("== ", main.BUILDS[index].title)
	await spawn(index)
	_throw(car.cargo.boxes[0], 1.5)
	_throw(car.cargo.boxes[1], 8.0)
	await drive(1.0, 0, 0)
	check(car.cargo.count() == 2 and car.boxes_nearby().size() == 1, "упали два, рядом один")
	await _hold(0.3)
	main._pick_up(0.0, false)
	await _hold(0.4)
	check(car.cargo.count() == 2, "отпустил раньше времени - не подобран")
	await _hold(1.0)
	await drive(1.5, 0, 0)
	check(car.cargo.count() == 3 and car.global_basis.y.y > 0.95, "подобран и лежит в кузове: %d" % car.cargo.count())

func _full(index: int) -> void:
	main.restart(main.BUILDS[index])
	main.horde.clear()
	car = main.vehicle
	car.handbrake = true
	_load_car()
	await drive(1.0, 0, 0)
	var full := car.cargo.capacity
	for i in 3:
		_throw(car.cargo.boxes[i * 2], 1.0 + i * 0.6)
	await drive(1.0, 0, 0)
	var left := car.cargo.count()
	var near := car.boxes_nearby().size()
	await _hold(0.62 * near + 0.1)
	await drive(1.5, 0, 0)
	check(left < full and car.cargo.count() == full and car.cargo.held() == full, "%s: было %d из %d, рядом %d, стало %d, на ремнях %d" % [
		main.BUILDS[index].title, left, full, near, car.cargo.count(), car.cargo.held()])

func _orders() -> void:
	print("== Заказы")
	main.restart(main.BUILDS[JEEP])
	main.horde.clear()
	car = main.vehicle
	car.handbrake = true
	await drive(1.0, 0, 0)
	var d: Dispatcher = main.dispatcher
	var order: Order = d.offers(d.towns[0])[0] # срочный
	order.boxes = 3
	d.take(order)
	await drive(0.5, 0, 0)
	for box in car.cargo.boxes:
		_throw(box, 1.5)
	await drive(1.0, 0, 0)
	check(d.active.is_empty() and d.lost_orders == 1 and order.left == 0, "выпали все: заказ потерян")
	d.tick(5.0)
	check(order.spent == 5.0, "срок идёт и у рассыпанного")
	await _hold(0.7)
	check(d.active == [order] and order.left == 1 and d.lost_orders == 0 and d.target == order.to, "подобран один: заказ снова в силе, стрелка на него")
	await _hold(1.4)
	check(order.left == 3 and car.cargo.count() == 3 and order.pay(order.left) == order.pay(3), "подобраны все: %d из 3" % order.left)
	_throw(car.cargo.boxes[0], 1.5)
	await drive(1.0, 0, 0)
	check(order.left == 2 and car.boxes_nearby().size() == 1, "один снова выпал")
	car.global_transform = Transform3D(Basis(Vector3.FORWARD, PI / 2.0), car.global_position + Vector3.UP)
	await physics_frame
	check(car.boxes_nearby().is_empty(), "на боку не подобрать")
	main._return_to_checkpoint()
	car.linear_velocity = Vector3(0, 0, -5)
	main._pick_up(1.0, true)
	check(car.cargo.count() == 2, "на ходу не подобрать")
	d.deliver(order.to)
	check(d.delivered == 1 and car.cargo.fallen().is_empty() and car.boxes_nearby().is_empty(), "заказ сдан: его ящик на дороге больше не нужен")
