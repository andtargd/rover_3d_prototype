extends "res://tests/sandbox.gd"
## Глубины песка на картах, таблички у въезда, подсказка завязшей машине и выезд по своей колее.
## godot --headless --path . --fixed-fps 60 --script res://tests/stuck.gd -- 0
## Аргумент: 0-8 - готовая машина вязнет и выезжает, 9 - карты и таблички.

## Глубины из docs/tz_5_sand_swamp_bridges.md: номер карты в main.MAPS -> дорога -> поверхность.
const DEPTHS := {
	2: {"HillSand": "deep_sand", "Ravine": "deep_sand"},
	4: {"Canyon": "shallow_sand", "HillSand": "deep_sand"},
	5: {"Canyon": "shallow_sand", "HillSand": "deep_sand", "BrodSand": "shallow_sand", "RzhavkaSand": "deep_sand"},
	6: {"Canyon": "shallow_sand", "HillSand": "deep_sand", "WestSand": "shallow_sand", "BarhanyEast": "shallow_sand", "BarhanySand": "deep_sand", "Swamp": "swamp"},
}
const SIGN_NEAR := 35.0      # м от начала песка до таблички: у городов она стоит за домами
const SANDS := ["-HillSand", "BarhanySand", "WestSand", "-BarhanyEast"] # «Пустошь», минус - с другого конца
const STEEP := ["-HillSand", "BarhanySand"] # здесь вязнут и те, кто глубокий песок на ровном проходит
const SIDES := [["RingEast", 0.5], ["KordonRoad", 0.5], ["BrodRoad", 0.4], ["RzhavkaRoad", 0.7]] # где съезжают с дороги в дюны
const BOXES := 4
const GAS := 16.0            # с на газу: за это время вязнущая машина уже стоит
const BACK := 40.0           # с задним ходом
const LEAVE := 5.0           # м/с, с такой скоростью съезжают с дороги

var tried := 0
var freed := 0

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	for part in ([int(args[0])] if args else range(10)):
		if part == 9:
			await _check_signs()
			continue
		if main.route_index != main.WASTELAND:
			main.select_route(main.WASTELAND)
			await physics_frame
		await _check_build(part)
	quit(failed)

func _check_build(index: int) -> void:
	var build: BuildData = main.BUILDS[index]
	var master := Master.new(Blueprint.new(build), BOXES)
	print("== ", build.title)
	tried = 0
	freed = 0
	for title: String in SANDS:
		_join([title])
		var ground: SurfaceData = main.track.get_node("Roads/" + title.trim_prefix("-")).surface
		var way := (path[2] - path[0]).normalized()
		await _enter(build, path[0], way, 11.0, true)
		if car.is_stuck():
			check(not master.crosses(ground) or title in STEEP, "%s: завяз, мастер %s" % [title, "обещал" if not master.crosses(ground) else "считал ровное место, а здесь подъём"])
			await _leave(title, path[0], true)
		else:
			check(master.crosses(ground), "%s: прошёл %d м, подсказки нет" % [title, at * Road.STEP])
	if master.crosses(Master.DEEP):
		return
	for side: Array in SIDES:
		var points: PackedVector3Array = main.track.get_node("Roads/" + side[0]).points()
		var i := int(points.size() * side[1])
		var way := (points[i + 1] - points[i - 1]).normalized()
		for turn in [-1.0, 1.0]:
			await _enter(build, points[i], Vector3(-way.z, 0, way.x) * turn, LEAVE, false)
			await _leave("%s, съезд %s" % [side[0], "вправо" if turn > 0.0 else "влево"], points[i], false)
	check(freed >= tried * 0.7, "выехали задом %d из %d" % [freed, tried])

## Въехать на песок с разгона и жать газ, пока не покажется подсказка.
func _enter(build: BuildData, from: Vector3, way: Vector3, speed: float, by_road: bool) -> void:
	main.restart(build)
	main.horde.clear()
	car = main.vehicle
	car.place(_on_ground(from), Basis(Vector3.UP, atan2(-way.x, -way.z)))
	_load_car()
	await drive(0.7, 0, 0)
	car.linear_velocity = -car.global_basis.z * speed
	for box in car.cargo.boxes:
		box.linear_velocity = car.linear_velocity
	at = 0
	await drive(GAS, 1, 0, func():
		if by_road:
			_steer_along()
			car.throttle = 1.0
		return car.is_stuck() or by_road and at >= path.size() - 8)

## Держать S с отпущенным рулём, пока под всеми колёсами не окажется твёрдое.
## С высокой насыпи (sure = false) машину может развернуть или положить: тогда колея не поможет, и подсказка должна перестать её обещать.
func _leave(title: String, from: Vector3, sure: bool) -> void:
	var hint: String = main.hud._hint(car, "в посёлок")
	var deep := _far(from)
	var loaded := car.cargo.count()
	var promised := hint.begins_with("Завязли. S - назад по своей колее, мышь и левая кнопка - крюк, R - в посёлок")
	var time := await drive(BACK, -1, 0, func(): return car.wheels.all(func(wheel):
		return wheel.grounded and not wheel.surface.is_soft() and wheel.surface != car.ruts.ground))
	tried += 1
	freed += int(time < BACK)
	var gave_up: bool = "S - назад" not in main.hud._hint(car, "в посёлок")
	check(promised and time < BACK or not sure and (time < BACK or gave_up),
		"%s: завяз в %.0f м, %s, ящики %d из %d | %s" % [title, deep, "выехал за %.0f с" % time if time < BACK else "не выехал, осталось %.0f м" % _far(from), car.cargo.count(), loaded, hint])

## Четыре ящика, как в таблицах.
func _load_car() -> void:
	var order := Order.new()
	order.from = main.dispatcher.towns[0]
	order.to = main.dispatcher.towns[1]
	car.cargo.load_boxes(BOXES, order)

func _far(from: Vector3) -> float:
	return Vector2(car.global_position.x - from.x, car.global_position.z - from.z).length()

func _check_signs() -> void:
	# Поверхность колеи однажды загрузилась без скрипта, раньше него: числа пропали, и выезд не работал.
	check(main.vehicle.ruts.ground.get("rolling") == Track.ROADSIDE.rolling, "в колее числа обочины")
	for index: int in DEPTHS:
		main.select_route(index)
		await physics_frame
		var found := {}
		for road: Road in main.track.find_children("*", "Road"):
			if road.surface.is_soft() and not road.wild:
				found[String(road.name)] = road.surface.key()
		check(found == DEPTHS[index], "%s: глубины %s" % [main.ROUTES[index], found])
		if index == 2: # у маршрутов свои надписи и одно направление
			check(main.track.get_node("Signs/Sand").text == "Глубокий песок", "«Холм»: у короткой дороги написано про глубокий песок")
			continue
		for title: String in found:
			var road: Road = main.track.get_node("Roads/" + title)
			for back in [false, true]:
				var points := road.points()
				if back:
					points.reverse()
				check(_has_sign(points, road.surface), "%s, %s с %s: табличка «%s»" % [main.ROUTES[index], title, "конца" if back else "начала", road.surface.title])

## Стоит ли у начала дороги указатель с глубиной, лицом к тому, кто въезжает.
func _has_sign(points: PackedVector3Array, ground: SurfaceData) -> bool:
	for post: Signpost in main.track.find_children("*", "Signpost"):
		var near := points.slice(0, int(SIGN_NEAR / Road.STEP))
		var i := 0
		for k in near.size():
			if post.global_position.distance_to(near[k]) < post.global_position.distance_to(near[i]):
				i = k
		var way := (points[i + 1] - points[i]).normalized()
		if ground.title.to_lower() in post.text.split("\n") and post.global_position.distance_to(near[i]) < 14.0 and -post.global_basis.z.dot(way) > 0.8:
			return true
	return false
