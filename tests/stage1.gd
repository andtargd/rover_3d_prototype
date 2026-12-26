extends SceneTree
## Проверка этапа 1 без окна:
## godot --headless --path . --fixed-fps 60 --script res://tests/stage1.gd -- 0
## Гоняет сборку с этим номером (0-8, без номера - все) по площадке и печатает измерения.
## Сборки независимы: быстрее запускать их отдельными процессами одновременно.

const JEEP := 4             # номера готовых сборок и рам, на которых проверяется всё, что от машины не зависит
const APC := 8

var main: Node
var car: Vehicle
var failed := 0
var plough: PloughData # навеска для spawn, обычно пусто

func _initialize() -> void:
	BuildStore.path = "user://test_%d.cfg" % OS.get_process_id()
	Career.path = "user://test_career_%d.cfg" % OS.get_process_id()
	_run()

func _finalize() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BuildStore.path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Career.path))

func check(ok: bool, text: String) -> void:
	print("  %s %s" % ["OK  " if ok else "FAIL", text])
	failed += int(not ok)

func spawn(index: int, x := 0.0, z := 0.0, yaw := 0.0) -> void:
	main.restart(main.BUILDS[index].with_plough(plough) if plough else main.BUILDS[index])
	car = main.vehicle
	# Ставим по нормали склона, чтобы машина не падала на него боком.
	var t: Track = main.track
	var normal := Vector3(t.ground(x - 1, z) - t.ground(x + 1, z), 2.0, t.ground(x, z - 1) - t.ground(x, z + 1)).normalized()
	var heading := Basis(Vector3.UP, deg_to_rad(yaw))
	car.place(Vector3(x, t.ground(x, z), z), Basis(Quaternion(Vector3.UP, normal)) * heading)
	# Дать осесть на рессорах, как у игрока перед стартом.
	car.handbrake = true
	await drive(0.7, 0, 0)
	car.handbrake = false

## Ведёт машину seconds секунд; tick вызывается каждый шаг, true - остановиться.
func drive(seconds: float, throttle: float, steer: float, tick := Callable()) -> float:
	for i in int(seconds * 60):
		car.throttle = throttle
		car.steer_input = steer
		if tick.is_valid() and tick.call():
			return i / 60.0
		await physics_frame
	return seconds

## Держит курс yaw и линию: простейший автопилот.
func hold_line(axis_x: bool, line: float, yaw: float) -> void:
	var heading := car.global_rotation.y
	var offset := (car.global_position.x if axis_x else car.global_position.z) - line
	var right := car.global_basis.x.x if axis_x else car.global_basis.x.z
	var error := wrapf(heading - deg_to_rad(yaw), -PI, PI)
	car.steer_input = clampf(error * 2.5 - offset * signf(right) * 0.25, -1.0, 1.0)

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false) # управление за тестом
	main.select_route(main.TEST_GROUND)
	await physics_frame

	var args := OS.get_cmdline_user_args()
	for index in ([int(args[0])] if args else range(main.BUILDS.size())):
		print("\n== ", main.BUILDS[index].title)
		# Ящики на стоянке
		await spawn(index)
		await drive(2.0, 0, 0)
		var shake := 0.0
		var settle := car.global_position
		for i in 180:
			await physics_frame
			for box in car.cargo.boxes:
				shake = maxf(shake, (box.linear_velocity - car.linear_velocity).length())
		check(car.cargo.count() == 4 and shake < 0.05, "стоянка: ящики 4, дрожание %.3f м/с" % shake)
		var drift := car.global_position.distance_to(settle)
		check(drift < 0.1, "стоянка: сползание %.3f м за 3 с" % drift)
		var loads := car.wheels.map(func(w): return roundi(w.load_force / 9.8))
		print("       нагрузка на колёса, кг: ", loads, " центр масс ", car.loaded_center())

		# Разгон на север-запад по ровному, пустой коридор вдоль z = 21
		await spawn(index, 28, 21, 90)
		var top := [0.0]
		var t30 := await drive(6.0, 1, 0, func(): hold_line(false, 21, 90); return car.speed_kmh() > 30.0)
		await drive(5.0, 1, 0, func():
			hold_line(false, 21, 90)
			top[0] = maxf(top[0], car.speed_kmh())
			return car.global_position.x < -50.0)
		print("       0-30 км/ч за %.1f с, набрано %.0f км/ч, ящики %d" % [t30, top[0], car.cargo.count()])
		var from := car.global_position
		var stop := await drive(6.0, -1, 0, func(): return car.linear_velocity.dot(-car.global_basis.z) < 0.5)
		print("       торможение %.1f с, %.1f м, ящики %d" % [stop, car.global_position.distance_to(from), car.cargo.count()])

		# Полный руль на разных скоростях
		for mode in [[20.0, 0.4], [35.0, 0.4], [20.0, 1.0], [35.0, 1.0], [45.0, 1.0], [35.0, 0.0]]:
			var kmh: float = mode[0]
			await spawn(index, 28, 21, 90)
			await drive(6.0, 1, 0, func(): hold_line(false, 21, 90); return car.speed_kmh() > kmh)
			var state := [0.0, 0.0]
			car.handbrake = mode[1] == 0.0 # последний режим: поворот на ручнике
			await drive(3.0, mode[1], 1, func():
				state[0] = maxf(state[0], rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)))
				var v := car.linear_velocity.slide(car.global_basis.y)
				if v.length() > 2.0:
					state[1] = maxf(state[1], rad_to_deg(v.angle_to(-car.global_basis.z)))
				return false)
			print("       полный руль с %d км/ч, газ %.1f: крен %.0f°, занос %.0f°, ящики %d" % [kmh, mode[1], state[0], state[1], car.cargo.count()])

		# Подъёмы
		for lane in [[-13.0, 15], [0.0, 22], [13.0, 30]]:
			await spawn(index, lane[0], -16)
			var t := await drive(15.0, 1, 0, func(): hold_line(true, lane[0], 0); return car.global_position.z < -47.0)
			print("       подъём %d°: %s, ящики %d" % [lane[1], "%.1f с" % t if t < 15.0 else "НЕ ЗАЕХАЛ (z=%.0f)" % car.global_position.z, car.cargo.count()])

		# Полный газ через вершину холма: прыжок и приземление
		await spawn(index, 0, -10)
		var jump := [0.0]
		await drive(12.0, 1, 0, func():
			hold_line(true, 0, 0)
			jump[0] = maxf(jump[0], rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)))
			return car.global_position.z < -72.0)
		print("       холм насквозь на полном газу: z=%.0f, наклон до %.0f°, ящики %d" % [car.global_position.z, jump[0], car.cargo.count()])

		# Змейка на полном газу по дюнам: удержит ли кузов ящики
		await spawn(index, 28, 21, 90)
		var step := [0]
		await drive(7.0, 1, 0, func():
			step[0] += 1
			hold_line(false, 21.0 + (4.0 if step[0] / 50 % 2 else -4.0), 90)
			return car.global_position.x < -55.0)
		print("       резкая змейка: %.0f км/ч, наклон кузова %.0f°, ящики %d" % [car.speed_kmh(), rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)), car.cargo.count()])

		# С места посреди подъёма 30°: без разгона
		await spawn(index, 13, -39)
		var t0 := await drive(12.0, 1, 0, func(): hold_line(true, 13, 0); return car.global_position.z < -47.0)
		print("       30° с места: %s, ящики %d" % ["%.1f с" % t0 if t0 < 12.0 else "НЕ ЗАЕХАЛ (z=%.0f)" % car.global_position.z, car.cargo.count()])

		# Косогор: 25 км/ч
		await spawn(index, 41, 42)
		var lean := [0.0]
		var ts := await drive(25.0, 1, 0, func():
			hold_line(true, 41, 0)
			car.throttle = 1.0 if car.speed_kmh() < 25.0 else 0.0
			lean[0] = maxf(lean[0], rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)))
			return car.global_position.z < -38.0)
		print("       косогор: %s, крен до %.0f°, ящики %d" % ["%.1f с" % ts if ts < 25.0 else "не прошёл", lean[0], car.cargo.count()])
		# Стоянка на косогоре под ручником
		await spawn(index, 41, 0)
		car.handbrake = true
		await drive(2.0, 0, 0)
		settle = car.global_position
		await drive(3.0, 0, 0)
		print("       ручник на косогоре: сползание %.2f м, крен %.0f°, сдвиг %s, нагрузка %s" % [
			car.global_position.distance_to(settle), rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)),
			car.global_position - settle, car.wheels.map(func(w): return roundi(w.load_force / 9.8))])
		car.handbrake = false

		# Песок
		await spawn(index, 0, 25, 180)
		var tsand := await drive(20.0, 1, 0, func(): hold_line(true, 0, 180); return car.global_position.z > 57.0)
		print("       песок 32 м: %s" % ("%.1f с" % tsand if tsand < 20.0 else "застрял z=%.0f" % car.global_position.z))

		# Проезды
		for gap in [[-9.0, "2,3"], [0.0, "3,2"], [9.0, "4,5"]]:
			await spawn(index, -26, gap[0], 90)
			var tg := await drive(8.0, 1, 0, func():
				hold_line(false, gap[0], 90)
				car.throttle = 1.0 if car.speed_kmh() < 12.0 else 0.0
				return car.global_position.x < -38.0)
			var passed := tg < 8.0
			check(passed == (car.full_width() < 2.2 or gap[0] > -5.0), "проезд %s м: %s" % [gap[1], "прошёл" if passed else "не пролез"])

		# Возврат на колёса: потерянные ящики не возвращаются
		await spawn(index)
		await drive(0.5, 0, 0)
		car.cargo.boxes[0].global_position += Vector3(5, 1, 0)
		await drive(1.0, 0, 0)
		car.global_transform = Transform3D(Basis(Vector3.BACK, PI), car.global_position + Vector3.UP * 0.3)
		await physics_frame
		main._return_to_checkpoint()
		await drive(1.5, 0, 0)
		check(car.cargo.count() == 3 and car.global_basis.y.y > 0.95, "R: на колёсах, ящики %d из 4 (один был потерян)" % car.cargo.count())

	print("\nОшибок: ", failed)
	quit(failed)
