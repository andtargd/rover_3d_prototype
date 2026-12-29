extends "res://tests/stage1.gd"
## Упасть, встать с бока и с крыши рулём и газом, наклон и поворот в полёте.
## godot --headless --path . --fixed-fps 60 --script res://tests/tricks.gd -- 0
## Аргумент: сборка 0-8, без него - все.

const FLAT := Vector2(28, 21)  # ровное место полигона
const SLOPE := Vector2(41, 0)  # косогор
const TUKTUK := 0

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.TEST_GROUND)
	await physics_frame
	var args := OS.get_cmdline_user_args()
	for index in ([int(args[0])] if args else range(main.BUILDS.size())):
		print("\n== ", main.BUILDS[index].title)
		for roll: float in [90.0, -90.0, 180.0]:
			for place: Vector2 in [FLAT, SLOPE]:
				await _fallen(index, roll, place)
		await _wrong_side(index)
		await _need_both(index)
		await _held(index)
		await _flight(index)
		if index == TUKTUK:
			await _tips(index)
	print("\nОшибок: ", failed)
	quit(failed)

## Уронить машину: roll > 0 - на правый бок.
func _drop(index: int, roll: float, place: Vector2) -> void:
	await spawn(index, place.x, place.y)
	var up := car.full_width() / 2.0 + 0.6 if absf(roll) < 100.0 else 2.6
	car.global_transform = Transform3D(Basis(Vector3.FORWARD, deg_to_rad(roll)), car.global_position + Vector3.UP * up)
	await drive(2.0, 0, 0)
	await drive(8.0, 0, 0, func(): return car.linear_velocity.length() < 0.1 and car.angular_velocity.length() < 0.1)
	await _settle()

## Машина ещё покачивается: подождать, пока ляжет или встанет.
func _settle() -> void:
	await drive(5.0, 0, 0, func(): return car.is_lying() or car._tilt() < 30.0)

func _fallen(index: int, roll: float, place: Vector2) -> void:
	await _drop(index, roll, place)
	var name := "%s, %s" % ["крыша" if roll == 180.0 else ("правый бок" if roll > 0.0 else "левый бок"), "ровно" if place == FLAT else "косогор"]
	if not car.is_lying():
		check(car._tilt() < 30.0, "%s: сама встала, наклон %.0f°" % [name, car._tilt()])
		return
	var from := car._tilt()
	var time := await drive(6.0, 1, car.righting_side(), func(): return car._tilt() < 15.0 and not car._righting)
	await drive(2.0, 0, 0) # не перекатилась ли дальше
	check(time < 5.0 and car._tilt() < 15.0, "%s: с %.0f° встала за %.1f с, потом наклон %.0f°" % [name, from, time, car._tilt()])

## На правом боку помогает только руль вправо, на левом - только влево.
func _wrong_side(index: int) -> void:
	for roll: float in [90.0, -90.0]:
		await _drop(index, roll, FLAT)
		if not car.is_lying() or car._tilt() > car.ON_ROOF:
			continue
		check(car.righting_side() == signf(roll), "%s бок: руль %s" % ["правый" if roll > 0.0 else "левый", "вправо" if car.righting_side() > 0.0 else "влево"])
		var before := car._tilt()
		var place := car.global_position
		await drive(3.0, 1, -car.righting_side())
		check(absf(car._tilt() - before) < 12.0 and car.global_position.distance_to(place) < 0.5,
			"руль не туда: лежит, наклон %.0f° и %.0f°, сдвиг %.2f м" % [before, car._tilt(), car.global_position.distance_to(place)])

func _need_both(index: int) -> void:
	for keys: Array in [[1.0, 0.0], [0.0, 1.0]]:
		await _drop(index, 180.0, FLAT)
		var before := car._tilt()
		if not car.is_lying():
			continue
		await drive(2.0, keys[0], keys[1])
		check(absf(car._tilt() - before) < 10.0, "только %s: лежит, %.0f°" % ["газ" if keys[0] else "руль", car._tilt()])

## Руль и газ, зажатые ещё в повороте, упавшую машину не поднимают. Отпустил, нажал снова - встаёт.
func _held(index: int) -> void:
	for side: float in [1.0, -1.0]:
		await spawn(index, FLAT.x, FLAT.y)
		car.global_transform = Transform3D(Basis(Vector3.FORWARD, deg_to_rad(-90.0 * side)), car.global_position + Vector3.UP * (car.full_width() / 2.0 + 0.6))
		var helped := [false]
		await drive(5.0, 1, side, func(): helped[0] = helped[0] or car._righting; return false)
		check(not helped[0], "руль %s и газ зажаты с падения: помощи нет, наклон %.0f°" % ["вправо" if side > 0.0 else "влево", car._tilt()])
		await drive(0.3, 0, 0)
		await _settle()
		if car.is_lying():
			var time := await drive(6.0, 1, car.righting_side(), func(): return car._tilt() < 15.0 and not car._righting)
			check(time < 5.0, "нажаты заново: встала за %.1f с" % time)

## Тук-тук валкий: в повороте на газу ложится и чаще остаётся лежать.
func _tips(index: int) -> void:
	var falls := 0
	var stayed := 0
	for turn in 48:
		await spawn(index, FLAT.x, FLAT.y, 90)
		var kmh := 30.0 + turn / 4.0
		await drive(8.0, 1, 0, func(): hold_line(false, FLAT.y, 90); return car.speed_kmh() > kmh)
		await drive(5.0, 1, 1.0 if turn % 2 else -1.0, func(): return car._tilt() > 65.0)
		if car._tilt() > 65.0:
			falls += 1
			await drive(3.0, 1, car.steer_input)
			stayed += int(car._tilt() > 55.0)
	check(falls >= 4 and stayed * 2 > falls, "48 поворотов на газу: упал %d раз, остался лежать %d" % [falls, stayed])

func _flight(index: int) -> void:
	var turns := {}
	for keys: Array in [[0.0, 0.0], [1.0, 0.0], [-1.0, 0.0], [0.0, 1.0], [0.0, -1.0]]:
		await spawn(index, FLAT.x, FLAT.y)
		car.global_position += Vector3.UP * 8.0
		for box in car.cargo.boxes:
			box.global_position += Vector3.UP * 8.0
		await drive(0.2, 0, 0)
		await drive(1.0, keys[0], keys[1])
		var nose := -car.global_basis.z
		turns[keys] = Vector2(rad_to_deg(asin(nose.y)), rad_to_deg(atan2(nose.x, -nose.z)))
	var calm: Vector2 = turns[[0.0, 0.0]]
	print("       секунда в воздухе, нос вверх и вправо: ", turns)
	check(calm.length() < 7.0, "без клавиш летит ровно")
	check(turns[[1.0, 0.0]].x < -15.0 and turns[[-1.0, 0.0]].x > 15.0, "газ опускает нос, задний ход поднимает")
	check(turns[[0.0, 1.0]].y > 12.0 and turns[[0.0, -1.0]].y < -12.0, "руль поворачивает")
	await spawn(index, FLAT.x, FLAT.y)
	await drive(0.1, 1, 0) # газ зажат ещё на земле
	car.global_position += Vector3.UP * 8.0
	await drive(1.0, 1, 0)
	check(absf(rad_to_deg(asin(-car.global_basis.z.y)) - calm.x) < 8.0, "газ, зажатый с земли, нос не опускает")
	check(turns.values().all(func(turn): return turn.length() < 60.0), "но не больше 60° за секунду")
