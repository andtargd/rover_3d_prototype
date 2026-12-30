extends "res://tests/stage1.gd"
## Крюк-кошка: за что цепляется, когда отцепляется, вытаскивает ли завязшую машину. Правила - docs/tz_6_grapple.md.
## godot --headless --path . --fixed-fps 60 --script res://tests/grapple.gd -- 0
## Аргумент: 0-8 - готовая машина в песке и болоте, 9 - правила, 10 - прицел и кнопки, 11 - полный кузов, без него - всё.

const Grapple := preload("res://vehicle/grapple.gd")
const PULL := 25.0           # с на лебёдке: столько до столба хватает любой
const LEAN := 20.0           # градусы: больше на ровном месте машина крениться не должна
## Где завязла: земля, место, столб.
const TRAPS := [["глубокий песок", Vector2(0, 33), "HookSand"], ["болото", Vector2(42, 54), "HookSwamp"]]

var hook: Grapple

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.TEST_GROUND)
	await physics_frame
	var args := OS.get_cmdline_user_args()
	for part in ([int(args[0])] if args else range(12)):
		match part:
			9: await _rules()
			10: await _buttons()
			11: await _full()
			_: await _pull_out(part)
	quit(failed)

func _stand(index: int, x: float, z: float, yaw: float) -> void:
	await spawn(index, x, z, yaw)
	hook = car.grapple

func _muzzle() -> Vector3:
	return hook.to_global(Vector3.UP * Grapple.PIVOT)

## Навести на точку, как это делает камера, выстрелить и дождаться, пока крюк долетит.
func _shoot(at: Vector3) -> void:
	var eye := car.global_position + car.global_position.direction_to(at) * Vector3(-6, 0, -6) + Vector3.UP * 3.5
	hook.aim(eye, eye.direction_to(at))
	hook.fire()
	await drive(0.8, 0, 0)

func _post(title: String, height := 2.0) -> Vector3:
	return main.track.get_node(title).global_position + Vector3.UP * height

## Машина стоит на полной глубине. С крюком она выходит к столбу: носом, боком и задом, с газом и без.
func _pull_out(index: int) -> void:
	print("== ", main.BUILDS[index].title)
	for trap: Array in TRAPS:
		for yaw: float in [180.0, 90.0, 0.0]:
			for gas: float in ([0.0, 1.0] if yaw == 180.0 else [0.0]):
				await _stand(index, trap[1].x, trap[1].y, yaw)
				for wheel in car.wheels:
					wheel.sunk = minf(wheel.surface.sink[wheel.data.size_class()], wheel.room)
				var post := _post(trap[2])
				var far := car.global_position.distance_to(post)
				await _shoot(post)
				if hook.state != Grapple.State.HOLD:
					check(false, "%s, курс %d: не зацепился с %.0f м" % [trap[0], yaw, far])
					continue
				var lean := [0.0]
				hook.winding = true
				var time := await drive(PULL, gas, 0, func():
					lean[0] = maxf(lean[0], rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)))
					return car.wheels.all(func(wheel): return wheel.grounded and not main.track.surface_at(wheel.global_position).is_soft()) \
						or Vector2(hook.hook_at.x - car.global_position.x, hook.hook_at.z - car.global_position.z).length() < 4.5)
				check(time < PULL and lean[0] < LEAN and car.cargo.count() == 4, "%s, курс %d%s: %.0f м за %.0f с, крен %.0f°, ящики %d" % [
					trap[0], yaw, ", газ" if gas else "", far, time, lean[0], car.cargo.count()])

## Полный кузов на глубоком песке к Ржавке: столб ставим сами, по дороге в 24 м впереди.
func _full() -> void:
	print("== Полный кузов")
	main.select_route(main.DELIVERY)
	await physics_frame
	var points: PackedVector3Array = main.track.get_node("Roads/RzhavkaSand").points()
	var i := points.size() / 3
	var j := i
	while points[j].distance_to(points[i]) < 24.0:
		j += 1
	var post := Debris.new()
	post.kind = Debris.Kind.MAST
	main.track.add_child(post)
	post.global_position = Vector3(points[j].x, main.track.ground(points[j].x, points[j].z), points[j].z)
	for index in main.BUILDS.size():
		main.restart(main.BUILDS[index])
		main.horde.clear()
		car = main.vehicle
		hook = car.grapple
		var way := points[i + 1] - points[i]
		car.place(Vector3(points[i].x, main.track.ground(points[i].x, points[i].z), points[i].z), Basis(Vector3.UP, atan2(-way.x, -way.z)))
		var order := Order.new()
		order.from = main.dispatcher.towns[0]
		order.to = main.dispatcher.towns[1]
		car.cargo.load_boxes(car.cargo.capacity, order)
		await drive(1.0, 0, 0)
		await _shoot(post.global_position + Vector3.UP * 2.0)
		hook.winding = true
		var time := await drive(PULL, 0, 0, func(): return car.global_position.distance_to(hook.hook_at) < 6.0)
		check(time < PULL and car.cargo.count() == car.cargo.capacity, "%s, %d кг: за %.0f с, ящики %d из %d" % [
			main.BUILDS[index].title, car.total_mass(), time, car.cargo.count(), car.cargo.capacity])
	main.select_route(main.TEST_GROUND)
	await physics_frame

func _rules() -> void:
	print("== Правила")
	await _stand(JEEP, 0, 40, 180)
	var mass_before := car.mass
	check(is_equal_approx(car.mass, car.plan.mass), "крюк ничего не весит: %d кг" % mass_before)
	var post := _post("HookSand")
	# За землю
	var dirt := Vector3(0, main.track.ground(0, 52), 52)
	hook.aim(car.global_position + Vector3(0, 3.5, -6), (dirt - car.global_position - Vector3(0, 3.5, -6)).normalized())
	check(hook.target.is_empty() and hook.gap() < 0.0, "земля: зацепиться не за что")
	hook.fire()
	check(hook.state == Grapple.State.FLY, "выстрелить в землю можно")
	await drive(0.6, 0, 0)
	check(hook.state == Grapple.State.READY and not hook.can_shoot(), "крюк вернулся, но ещё не готов")
	await drive(1.0, 0, 0)
	check(hook.can_shoot(), "через секунду готов")
	# Чуть мимо столба
	await _shoot(post + Vector3(0.45, 0, 0))
	check(hook.state == Grapple.State.HOLD, "прицел в 0,45 м от столба: зацепился")
	var stood := car.global_position
	await drive(2.0, 0, 0)
	check(car.global_position.distance_to(stood) < 0.3 and not hook.pulling, "кнопка отпущена: машину не тянет")
	hook.winding = true
	await drive(1.0, 0, 0)
	check(hook.pulling and car.ruts.towed, "кнопка нажата: тянет, колёса не зарываются")
	hook.release()
	await drive(1.0, 0, 0)
	check(hook.state == Grapple.State.READY and not car.ruts.towed, "отцепил: колёса снова зарываются")
	# Трос кончился
	await _stand(JEEP, 0, 40, 180)
	await _shoot(post)
	car.global_position = Vector3(0, main.track.ground(0, 25) + 1.0, 25)
	await drive(0.5, 0, 0)
	check(hook.state != Grapple.State.HOLD, "до столба больше 35 м: отцепился")
	# Далеко
	await _stand(JEEP, 0, 26, 180)
	hook.aim(_muzzle(), _muzzle().direction_to(post))
	check(hook.target.is_empty(), "%.0f м до столба: не достать" % _muzzle().distance_to(post))
	# R
	await _stand(JEEP, 0, 40, 180)
	await _shoot(post)
	hook.winding = true
	await drive(0.5, 0, 0)
	main._return_to_checkpoint()
	check(hook.state == Grapple.State.READY and not car.ruts.towed, "R: крюк в турели")
	# На боку
	await _stand(JEEP, 0, 40, 180)
	car.global_transform = Transform3D(Basis(Vector3.FORWARD, PI / 2.0), car.global_position + Vector3.UP)
	await drive(3.0, 0, 0)
	hook.aim(_muzzle(), _muzzle().direction_to(post))
	hook.fire()
	check(car.is_lying() and hook.state == Grapple.State.READY, "лежит на боку: не стреляет")
	# В воздухе лебёдка не поднимает
	await _stand(JEEP, 0, 40, 180)
	await _shoot(post)
	hook.winding = true
	car.global_position.y += 6.0
	await drive(0.3, 0, 0)
	check(hook.state == Grapple.State.HOLD and not hook.pulling, "в воздухе лебёдка не тянет")
	# Скала загораживает
	await _stand(JEEP, -40, 14, 90)
	var wall: Rock = main.track.get_node("ChicaneD")
	var behind := wall.global_position + Vector3(-6, 1, 0)
	hook.aim(_muzzle(), _muzzle().direction_to(behind))
	check(hook.target and hook.target.body is Rock, "до скалы %.0f м: зацепится за неё" % hook.gap())
	# Прочность кончилась
	await _stand(JEEP, 0, 40, 180)
	await _shoot(post)
	car.hurt(1000.0)
	await drive(0.6, 0, 0)
	check(hook.state == Grapple.State.READY and not hook.can_shoot(), "машина разбита: крюк отцепился")

## Прицел камеры и кнопки мыши, как у игрока.
func _buttons() -> void:
	print("== Прицел и кнопки")
	await _stand(JEEP, 0, 40, 180)
	var camera: FollowCamera = main.camera
	main.set_physics_process(true)
	camera.snap()
	var post := _post("HookSand")
	for i in 90: # довернуть взгляд, пока прицел не ляжет на столб
		var way := camera.aim_way()
		var need := camera.global_position.direction_to(post)
		camera.look(Vector2(wrapf(atan2(-way.x, -way.z) - atan2(-need.x, -need.z), -PI, PI), asin(way.y) - asin(need.y)) / camera.look_speed)
		await physics_frame
	check(hook.target and hook.target.body.name == "HookSand", "прицел на столбе: %.0f м" % hook.gap())
	await process_frame
	await process_frame
	check(main.hud._crosshair.visible and main.hud._crosshair.gap > 0.0, "прицел зелёный")
	camera.capture_mouse(false)
	_click(MOUSE_BUTTON_LEFT, true)
	check(hook.state == Grapple.State.READY, "щелчок после Esc не стреляет")
	_click(MOUSE_BUTTON_LEFT, false)
	_click(MOUSE_BUTTON_LEFT, true)
	check(hook.state == Grapple.State.FLY, "левая кнопка стреляет")
	for i in 60:
		await physics_frame
	check(hook.state == Grapple.State.HOLD and hook.pulling, "кнопку не отпускал: сразу тянет")
	await process_frame
	await process_frame
	check(not main.hud._crosshair.visible and "Правая: отцепить" in main.hud._prompt.text, "подсказка: %s" % main.hud._prompt.text)
	_click(MOUSE_BUTTON_LEFT, false)
	for i in 3:
		await physics_frame
	check(hook.state == Grapple.State.HOLD and not hook.pulling, "отпустил: держится, не тянет")
	_click(MOUSE_BUTTON_LEFT, true)
	for i in 3:
		await physics_frame
	check(hook.pulling, "нажал снова: тянет")
	main.toggle_map()
	for i in 3:
		await physics_frame
	check(not hook.pulling and hook.state == Grapple.State.HOLD, "карта открыта: лебёдка стоит")
	main.toggle_map()
	_click(MOUSE_BUTTON_LEFT, false)
	for i in 3:
		await physics_frame
	_click(MOUSE_BUTTON_RIGHT, true)
	check(hook.state == Grapple.State.BACK, "правая кнопка отцепляет")
	_click(MOUSE_BUTTON_RIGHT, false)
	main.set_physics_process(false)

func _click(button: int, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
