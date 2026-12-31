extends "res://tests/stage1.gd"
## Крюк-кошка: за что цепляется, когда отцепляется, вытаскивает ли завязшую машину, возит ли ящики, сбивает ли зомби. Правила - docs/tz_6_grapple.md.
## godot --headless --path . --fixed-fps 60 --script res://tests/grapple.gd -- 0
## Аргумент: 0-8 - готовая машина в песке и болоте, 9 - правила, 10 - прицел и кнопки, 11 - полный кузов,
## 12 - ящики, 13 - ящик со дна каньона, 14 - зомби, 15 - сила из читов, 16 - опоры на картах, 17-19 - болото на одной лебёдке: седан, автобус, тук-тук, без него - всё.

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
	main.vehicle.grapple.turn(true) # по умолчанию крюка нет, его включают в читах
	main.select_route(main.TEST_GROUND)
	await physics_frame
	var args := OS.get_cmdline_user_args()
	for part in ([int(args[0])] if args else range(20)):
		match part:
			9: await _rules()
			10: await _buttons()
			11: await _full()
			12: await _boxes()
			13: await _canyon()
			14: await _zombies()
			15: await _tuning()
			16: await _anchors()
			17: await _cross(2)
			18: await _cross(7)
			19: await _cross(0)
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
	for index: int in main.BUILDS.size():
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

## Уронить ящик на землю в стороне от машины.
func _drop(box: RigidBody3D, x: float, z: float) -> void:
	box.global_transform = Transform3D(Basis.IDENTITY, Vector3(x, main.track.ground(x, z) + 0.3, z))
	box.linear_velocity = Vector3.ZERO

func _hook_box(box: RigidBody3D) -> void:
	hook.aim(_muzzle(), _muzzle().direction_to(box.global_position))
	hook.fire()

func _boxes() -> void:
	print("== Ящики")
	for index: int in main.BUILDS.size():
		await _stand(index, 0, 0, 0)
		var one := car.cargo.boxes[0]
		_drop(one, 15, -12)
		await drive(1.5, 0, 0)
		_hook_box(one)
		var word: String = hook.prey()
		var stood := car.global_position
		var time := await drive(8.0, 0, 0, func(): return car.cargo.count() == 4)
		await drive(1.5, 0, 0)
		check(word == "ящик" and time < 5.0 and car.cargo.count() == 4 and hook.state == Grapple.State.READY and car.global_position.distance_to(stood) < 0.3,
			"%s: с 19 м в кузове за %.1f с, машина на месте, ящиков %d" % [main.BUILDS[index].title, time, car.cargo.count()])
	# Свой груз
	await _stand(JEEP, 0, 0, 0)
	var box := car.cargo.boxes[3]
	hook.aim(box.global_position + Vector3(0, 3, 0.5), (Vector3(0, -3, -0.5)).normalized())
	check(hook.target.is_empty(), "ящик в кузове крюк не замечает")
	# На ходу
	_drop(box, 5, -10)
	await drive(1.0, 0, 0)
	_hook_box(box)
	var top := [0.0]
	var time := await drive(8.0, 1.0, 0, func():
		top[0] = maxf(top[0], car.speed_kmh())
		return car.cargo.count() == 4)
	check(time < 8.0 and top[0] > 10.0, "на ходу, до %d км/ч: в кузове за %.1f с" % [top[0], time])
	await drive(1.0, 0, 0)
	check(car.cargo.count() == 4, "и не выпал")
	# Окно
	await _stand(JEEP, 0, 0, 0)
	box = car.cargo.boxes[0]
	_drop(box, 15, -12)
	await drive(1.0, 0, 0)
	_hook_box(box)
	hook.idle = true
	await drive(4.0, 0, 0)
	check(hook.holds_box() and car.cargo.count() == 3, "открыто окно: ящик ждёт")
	hook.idle = false
	main.hud.show_state(car, 0.0, null, main.camera, main.horde)
	check("Ящик едет в кузов" in main.hud._prompt.text, "подсказка: %s" % main.hud._prompt.text)
	hook.release()
	await drive(1.0, 0, 0)
	check(car.cargo.is_lost(box) and hook.state == Grapple.State.READY, "отцепил: ящик остался на земле")
	# Нет места
	_hook_box(box)
	car.cargo.capacity = 3
	await drive(6.0, 0, 0)
	check(car.cargo.count() == 3 and hook.state == Grapple.State.READY and car.box_near(box) and car.health == car.build.frame.body.health,
		"места нет: ящик лежит рядом, %.1f м до борта" % car._reach_to(box))
	# Скала на пути: стена WallB
	await _stand(JEEP, -40, 14, 90)
	box = car.cargo.boxes[0]
	var wall: Rock = main.track.get_node("ChicaneD")
	_drop(box, wall.global_position.x - 4.0, wall.global_position.z)
	await drive(1.0, 0, 0)
	hook.aim(_muzzle(), _muzzle().direction_to(box.global_position))
	check(hook.target and hook.target.body is Rock, "ящик за скалой: крюк возьмёт скалу")
	hook._body = box # зацепили раньше, чем машина отъехала за скалу
	hook._local = Vector3.ZERO
	hook.hook_at = box.global_position
	hook._closest = INF
	hook._stuck = 0.0
	hook.state = Grapple.State.HOLD
	time = await drive(12.0, 0, 0, func(): return hook.state != Grapple.State.HOLD)
	check(time < 12.0, "упёрся в скалу: %s через %.1f с" % ["объехал" if car.cargo.count() == 4 else "отпустил", time])
	# Заказ
	main.select_route(main.DELIVERY)
	await physics_frame
	main.restart(main.BUILDS[JEEP])
	main.horde.clear()
	car = main.vehicle
	hook = car.grapple
	car.handbrake = true
	await drive(1.0, 0, 0)
	var d: Dispatcher = main.dispatcher
	var order: Order = d.offers(d.towns[0])[0]
	order.boxes = 1
	d.take(order)
	await drive(0.5, 0, 0)
	box = car.cargo.boxes[0]
	var at := car.to_global(Vector3(0, 0, -10))
	_drop(box, at.x, at.z)
	await drive(1.0, 0, 0)
	check(d.active.is_empty() and order.left == 0, "ящик выпал: заказ потерян")
	_hook_box(box)
	await drive(4.0, 0, 0)
	check(d.active == [order] and order.left == 1 and car.cargo.held() == 1, "крюк вернул: заказ в силе, ящик на ремнях")
	_drop(box, at.x, at.z)
	await drive(1.0, 0, 0)
	order.closed = true
	hook.aim(_muzzle(), _muzzle().direction_to(box.global_position))
	check(hook.target.is_empty() or hook.target.body != box, "заказ сдан: его ящик не цепляется")
	main.select_route(main.TEST_GROUND)
	await physics_frame

## Машина стоит носом к краю каньона, ящик на дне. Целится камера, как у игрока.
func _canyon() -> void:
	print("== Каньон")
	main.select_route(main.SANDBOX)
	await physics_frame
	var points: PackedVector3Array = main.track.get_node("Roads/Canyon").points()
	var i := 68 # место без моста и скал у края
	for index: int in main.BUILDS.size():
		var side := (points[i + 1] - points[i - 1]).normalized().cross(Vector3.UP)
		var rim: float = main.track.ground(points[i].x - side.x * 9.0, points[i].z - side.z * 9.0)
		var edge := 9.0
		while main.track.ground(points[i].x - side.x * edge, points[i].z - side.z * edge) > rim - 0.6:
			edge -= 0.1
		main.restart(main.BUILDS[index])
		main.horde.clear()
		car = main.vehicle
		hook = car.grapple
		var at: Vector3 = points[i] - side * (edge + 1.0 - car.plan.axle_z[0])
		car.place(Vector3(at.x, main.track.ground(at.x, at.z), at.z), Basis(Vector3.UP, atan2(-side.x, -side.z)))
		car.handbrake = true
		var box := car.cargo.boxes[0]
		_drop(box, points[i].x + side.x * 2.0, points[i].z + side.z * 2.0)
		await drive(1.5, 0, 0)
		var camera: FollowCamera = main.camera
		camera.snap()
		for k in 90:
			var way := camera.aim_way()
			var need := camera.global_position.direction_to(box.global_position)
			camera.look(Vector2(wrapf(atan2(-way.x, -way.z) - atan2(-need.x, -need.z), -PI, PI), asin(way.y) - asin(need.y)) / camera.look_speed)
			await physics_frame
		hook.aim(camera.global_position, camera.aim_way())
		var word: String = hook.prey()
		var deep := car.global_position.y - box.global_position.y
		hook.fire()
		var time := await drive(12.0, 0, 0, func(): return car.cargo.count() == 4)
		await drive(1.0, 0, 0)
		check(word == "ящик" and car.cargo.count() == 4 and car.global_position.y > rim - 1.0, "%s: прицел «%s», глубина %.1f м, в кузове за %.1f с, ящиков %d" % [
			main.BUILDS[index].title, word, deep, time, car.cargo.count()])
	main.select_route(main.TEST_GROUND)
	await physics_frame

func _zombies() -> void:
	print("== Зомби")
	await _stand(JEEP, 0, 0, 0)
	car.handbrake = true
	var zombie: Zombie = main.horde.add(Vector3(0, 0, -20), PI)
	zombie.notice()
	await drive(1.0, 0, 0)
	check(zombie.state == Zombie.State.RUN, "бежит к машине")
	hook.aim(_muzzle(), _muzzle().direction_to(zombie.global_position + Zombie.CHEST))
	check(hook.prey() == "зомби", "прицел: зомби, %.0f м" % hook.gap())
	hook.fire()
	await drive(0.5, 0, 0)
	check(zombie.state == Zombie.State.FALL and main.horde.killed == 0 and not hook.holding(), "сбит с ног, жив, крюк не держит")
	hook.aim(_muzzle(), _muzzle().direction_to(zombie.global_position + Vector3.UP * 0.3))
	check(hook.prey() == "", "лежачего не цепляет")
	check(not hook.can_shoot(), "сразу второй раз не выстрелить")
	await drive(1.0, 0, 0)
	check(hook.can_shoot(), "через секунду готов")
	await drive(1.0, 0, 0)
	check(zombie.state == Zombie.State.RUN, "через 2 с встал и бежит")
	# Выбежал под трос, летящий к мачте
	await _stand(JEEP, 0, 40, 180)
	var post := _post("HookSand")
	hook.aim(_muzzle(), _muzzle().direction_to(post))
	check(hook.target and hook.prey() == "", "прицел на мачте")
	hook.fire()
	zombie = main.horde.add(car.global_position.lerp(post, 0.6), 0.0)
	await drive(0.6, 0, 0)
	check(zombie.state == Zombie.State.FALL and not hook.holding(), "выбежал под трос: сбит вместо мачты")
	# Висит на борту
	await _stand(JEEP, 0, 0, 0)
	car.handbrake = true
	zombie = main.horde.add(car.global_position + Vector3(0, 0, -car.plan.reach - 0.5), PI)
	await drive(1.0, 0, 0)
	hook.aim(_muzzle() + Vector3(0, 1, 1), Vector3(0, -0.4, -1).normalized())
	check(zombie.state == Zombie.State.HANG and hook.prey() == "", "висящего на машине не замечает")

## Опора не дальше 28 м, которую турель видит. way - куда едет машина: тогда опора должна быть впереди; ноль - любая.
func _anchor(eye: Vector3, way: Vector3) -> bool:
	for body: StaticBody3D in solids:
		if body.global_position.distance_to(eye) > 40.0:
			continue
		for up: float in [0.8, 1.6, 2.4]:
			var at := body.global_position + Vector3.UP * up
			var hit := hook._cast(eye, at + eye.direction_to(at) * 0.5) # щит таблички чуть дальше её середины
			if hit and hook._holds(hit.collider) and eye.distance_to(hit.position) < 28.0 and (not way or (hit.position - eye).dot(way) > 5.0):
				return true
	return false

var solids: Array = []

func _anchors() -> void:
	print("== Опоры на «Пустоши»")
	main.select_route(main.WASTELAND)
	await physics_frame
	await physics_frame
	main.restart(main.BUILDS[JEEP])
	main.horde.clear()
	hook = main.vehicle.grapple
	solids = main.track.find_children("*", "StaticBody3D", true, false).filter(func(body): return not body.is_in_group(Track.SOIL))
	# Любая опора - на всю ширину дороги; опора впереди - на полосе посередине, с обоих концов.
	for plan: Array in [["Swamp", 24.0, false], ["HillSand", 4.0, false], ["Swamp", 10.0, true], ["HillSand", 4.0, true]]:
		var points: PackedVector3Array = main.track.get_node("Roads/" + plan[0]).points()
		for back in [false, true]:
			var bad := []
			var total := 0
			for i in range(1, points.size() - 1, 2):
				var way := (points[i + 1] - points[i - 1]).normalized()
				var side := way.cross(Vector3.UP)
				for shift: float in [-plan[1], -plan[1] / 2.0, 0.0, plan[1] / 2.0, plan[1]]:
					var at := points[i] + side * shift
					var surface: String = main.track.surface_at(Vector3(at.x, -1000, at.z)).key()
					var last := points[0] if back else points[-1]
					if surface != ("swamp" if plan[0] == "Swamp" else "deep_sand") or plan[2] and at.distance_to(last) < 20.0: # выезд рядом
						continue
					if plan[2] and solids.any(func(body): return Vector2(body.global_position.x - at.x, body.global_position.z - at.z).length() < 6.0):
						continue # вплотную к опоре: она сама закрывает следующую, на шаг в сторону уже видно
					total += 1
					if not _anchor(Vector3(at.x, main.track.ground(at.x, at.z) + 1.8, at.z), (-way if back else way) if plan[2] else Vector3.ZERO):
						bad.append(at.round())
			check(bad.is_empty() and total > 50, "%s%s: %s видна из %d мест, нет в %d %s" % [plan[0], " обратно" if back else "", "опора впереди" if plan[2] else "любая опора", total, bad.size(), bad.slice(0, 5)])
	for map: int in range(main.ROUTES.size()):
		main.select_route(map)
		await physics_frame
		var signs: Array = main.track.find_children("*", "Signpost", true, false)
		check(signs.all(func(post): return post.find_children("*", "StaticBody3D", true, false).size() == 1), "%s: твёрдых табличек %d" % [main.ROUTES[map], signs.size()])
		var wrong := signs.filter(_on_road).map(func(post): return post.name)
		check(wrong.is_empty(), "%s: на полотне не стоит ни одна %s" % [main.ROUTES[map], wrong])
	main.select_route(main.TEST_GROUND)
	await physics_frame

## Заходит ли щит таблички на дорогу. Болото шириной 50 м не в счёт: там едут посередине.
func _on_road(post: Signpost) -> bool:
	var half := 0.0
	for shape: CollisionShape3D in post.find_children("*", "CollisionShape3D", true, false):
		half = maxf(half, (shape.shape as BoxShape3D).size.x / 2.0)
	for road: Road in main.track.find_children("*", "Road"):
		if road.surface.wet:
			continue
		var points := road.points()
		for k in 5:
			var spot := post.to_global(Vector3(lerpf(-half, half, k / 4.0), 0, 0))
			for i in points.size() - 1:
				var near := Geometry2D.get_closest_point_to_segment(Vector2(spot.x, spot.z), Vector2(points[i].x, points[i].z), Vector2(points[i + 1].x, points[i + 1].z))
				if near.distance_to(Vector2(spot.x, spot.z)) < road.width / 2.0 - 0.1:
					return true
	return false

## Всё болото на лебёдке, без газа: от опоры к опоре.
func _cross(index: int) -> void:
	print("== Болото на лебёдке: ", main.BUILDS[index].title)
	main.select_route(main.WASTELAND)
	await physics_frame
	main.restart(main.BUILDS[index])
	main.horde.clear()
	car = main.vehicle
	hook = car.grapple
	var points: PackedVector3Array = main.track.get_node("Roads/Swamp").points()
	var way := points[4] - points[2]
	car.place(Vector3(points[3].x, main.track.ground(points[3].x, points[3].z), points[3].z), Basis(Vector3.UP, atan2(-way.x, -way.z)))
	await drive(1.0, 0, 0)
	var props: Array = main.track.get_node("Anchors").get_children().filter(func(node): return node.name.begins_with("Swamp"))
	props.append(main.track.get_node("Signs/ToSwampBack"))
	props.sort_custom(func(a, b): return a.global_position.z < b.global_position.z)
	var time := 1.0
	var jumps := 0
	var lean := [0.0]
	for prop: Node3D in props:
		if prop.global_position.z < car.global_position.z + 6.0:
			continue
		await _shoot(prop.global_position + Vector3.UP * 1.9)
		if hook.state != Grapple.State.HOLD:
			continue # дерево загораживает: следующее
		hook.winding = true
		time += 0.8 + await drive(25.0, 0, 0, func():
			lean[0] = maxf(lean[0], rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)))
			return Vector2(hook.hook_at.x - car.global_position.x, hook.hook_at.z - car.global_position.z).length() < 5.0)
		hook.release()
		jumps += 1
		time += await drive(0.6, 0, 0)
	check(car.global_position.z > 150.0 and lean[0] < 35.0 and car.cargo.count() == car.cargo.capacity or car.cargo.capacity > 4 and car.global_position.z > 150.0,
		"до z=%.0f за %.0f с, зацепов %d, крен %.0f°, земля: %s" % [car.global_position.z, time, jumps, lean[0], car.surface_name()])
	main.select_route(main.TEST_GROUND)
	await physics_frame

## Ползунки в читах: чем больше сила и скорость, тем быстрее машина у столба.
func _tuning() -> void:
	print("== Сила из читов")
	var times := []
	for pull: Vector2 in [Vector2(0.3, 2.5), Vector2(0.7, 2.5), Vector2(1.5, 2.5), Vector2(1.5, 8.0), Vector2(3.0, 15.0)]:
		await _stand(JEEP, 0, 33, 180)
		main.cheats.show_winch(hook)
		main.cheats._force.value = pull.x
		main.cheats._speed.value = pull.y
		check(is_equal_approx(hook.winch_force, pull.x) and is_equal_approx(hook.winch_speed, pull.y), main.cheats._force_title.text + ", " + main.cheats._speed_title.text.to_lower())
		await _shoot(_post("HookSand"))
		hook.winding = true
		var stats := [0.0, 0.0]
		var time := await drive(20.0, 0, 0, func():
			stats[0] = maxf(stats[0], car.linear_velocity.length())
			stats[1] = maxf(stats[1], rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)))
			return Vector2(hook.hook_at.x - car.global_position.x, hook.hook_at.z - car.global_position.z).length() < 6.0)
		times.append(time)
		print("       до столба %.1f с, быстрее всего %.1f м/с, крен %.0f°" % [time, stats[0], stats[1]])
	check(times[0] > times[1] and times[1] > times[3] and times[3] > times[4], "сильнее и быстрее - раньше у столба")
	await _stand(JEEP, 0, 33, 180)
	check(is_equal_approx(hook.winch_force, 3.0), "новая машина помнит настройку")
	main.cheats._usual.pressed.emit()
	check(is_equal_approx(hook.winch_force, Grapple.WINCH_FORCE) and is_equal_approx(hook.winch_speed, Grapple.WINCH_SPEED) and main.cheats._usual.disabled, "кнопка вернула обычную тягу")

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
