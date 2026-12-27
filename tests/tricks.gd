extends "res://tests/stage1.gd"
## Встать с бока и с крыши рулём и газом, наклон и поворот в полёте.
## godot --headless --path . --fixed-fps 60 --script res://tests/tricks.gd -- 0
## Аргумент: сборка 0-8, без него - все.

const FLAT := Vector2(28, 21)  # ровное место полигона
const SLOPE := Vector2(41, 0)  # косогор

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
		await _flight(index)
	print("\nОшибок: ", failed)
	quit(failed)

## Уронить машину: roll > 0 - на правый бок.
func _drop(index: int, roll: float, place: Vector2) -> void:
	await spawn(index, place.x, place.y)
	var up := car.full_width() / 2.0 + 0.6 if absf(roll) < 100.0 else 2.6
	car.global_transform = Transform3D(Basis(Vector3.FORWARD, deg_to_rad(roll)), car.global_position + Vector3.UP * up)
	await drive(2.0, 0, 0)
	await drive(8.0, 0, 0, func(): return car.linear_velocity.length() < 0.1 and car.angular_velocity.length() < 0.1)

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

## Руль в другую сторону катит через крышу, но тоже ставит на колёса.
func _wrong_side(index: int) -> void:
	await _drop(index, 90.0, FLAT)
	if not car.is_lying():
		return
	var time := await drive(8.0, 1, -car.righting_side(), func(): return car._tilt() < 15.0 and not car._righting)
	await drive(2.0, 0, 0)
	check(time < 7.0 and car._tilt() < 15.0, "руль не туда: через крышу за %.1f с, наклон %.0f°" % [time, car._tilt()])

func _need_both(index: int) -> void:
	for keys: Array in [[1.0, 0.0], [0.0, 1.0]]:
		await _drop(index, 180.0, FLAT)
		var before := car._tilt()
		if not car.is_lying():
			continue
		await drive(2.0, keys[0], keys[1])
		check(absf(car._tilt() - before) < 10.0, "только %s: лежит, %.0f°" % ["газ" if keys[0] else "руль", car._tilt()])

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
