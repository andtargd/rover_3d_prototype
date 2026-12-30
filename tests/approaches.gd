extends "res://tests/purpose.gd"
## Подъезды к городам: каждая готовая машина пробует каждую дорогу, итог сверяется с задумкой.
## godot --headless --path . --fixed-fps 60 --script res://tests/approaches.gd -- 0 14
## Аргументы: номер части и число частей, третий - часть имени дороги (без него все).

const ALL := [0, 1, 2, 3, 4, 5, 6, 7, 8]
const NARROW := [0, 1, 2]                   # уже 1,7 м
const MIDDLE := [0, 1, 2, 3, 4, 5, 6]       # уже 2,1 м
const STRONG := [4, 5, 6, 8]                # осыпь 33°: маслкар с мощным мотором бьётся носом о подножие
const PASS := [3, 4, 5, 6, 8]               # на перевале маслкару хватает разгона, но впритык: раньше у развилки был глубокий песок, и он не заезжал
const DUNES := [4, 5, 6, 8]
const SHALLOW := [1, 2, 3, 4, 5, 6, 7, 8]  # неглубокий песок: все, кроме тук-тука
const DEEP := [4, 5, 6, 7, 8]              # глубокий песок: большие колёса
## Карта, дороги, кто проедет с четырьмя ящиками. Минус - дорога в обратную сторону.
const WAYS := [
	[6, ["KordonTrunk", "KordonRoad"], ALL],
	[6, ["KordonTrunk", "KordonSlit"], NARROW],
	[6, ["KordonPass"], PASS],
	[6, ["WestSand"], SHALLOW],
	[6, ["VerhniyRoad"], ALL],
	[6, ["VerhniySteep"], STRONG],
	[6, ["VerhniySlit"], NARROW],
	[6, ["EstakadaRoad"], ALL],
	[6, ["EstakadaSlit"], MIDDLE],
	[6, ["ServiceRoad"], MIDDLE],
	[6, ["HighwayWest", "Highway", "HighwayEast"], [3]],
	[6, ["-HighwayEast", "-Highway", "-HighwayWest"], [3]],
	[6, ["BrodRoad"], ALL],
	[6, ["BrodSalt"], ALL],
	[6, ["BrodSlit"], MIDDLE],
	[6, ["BarhanyEast"], SHALLOW],
	[6, ["CanyonSouth", "BarhanySand"], DUNES],
	[6, ["BarhanyRound"], ALL],
	[6, ["BarhanySlit"], NARROW],
	[6, ["Swamp"], [4, 6, 8]],                # полный привод на больших колёсах, кузов не полный
	[6, ["-Swamp"], [4, 6, 8]],
	[6, ["RzhavkaRoad"], ALL],
	[6, ["BarhanyRound:2", "RzhavkaRound"], ALL],
	[6, ["RzhavkaSlit"], NARROW],
	[5, ["KordonSlit"], NARROW],
	[5, ["VerhniySteep"], STRONG],
	[5, ["BrodSand"], SHALLOW],
	[5, ["RzhavkaSlit"], NARROW],
	[5, ["RzhavkaSand"], DEEP],
]

const TRIES := 3             # на перевале машина порой бьётся носом о подножие осыпи и встаёт: доедет ли, решают сантиметры на старте
const SHIFT := 0.2           # м, на столько сдвинут старт в следующей попытке

var shift := 0.0

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var part := int(args[0]) if args else 0
	var parts := int(args[1]) if args.size() > 1 else 1
	var only := args[2] if args.size() > 2 else ""
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	amount = 4
	var tried := 0
	for number in WAYS.size() * main.BUILDS.size():
		var way: Array = WAYS[number / main.BUILDS.size()]
		if number % parts != part or only and only not in "+".join(way[1]):
			continue
		if main.route_index != way[0]:
			main.select_route(way[0])
			await physics_frame
		tried += 1
		var index: int = number % main.BUILDS.size()
		top = FAST if way[1].has("Highway") or way[1].has("-Highway") else 16.0
		var time := await _time(way[1], main.BUILDS[index])
		while time == INF and index in way[2] and shift < SHIFT * (TRIES - 1.5):
			shift += SHIFT
			time = await _time(way[1], main.BUILDS[index])
			print("       %s | %s: ещё раз, старт дальше на %.1f м" % ["+".join(way[1]), main.BUILDS[index].title, shift])
		shift = 0.0
		var at := car.global_position
		check(path.size() > 3 and (time < INF) == (index in way[2]), "%s | %s | %s | ящики %d%s" % ["+".join(way[1]), main.BUILDS[index].title,
			"%.0f с" % time if time < INF else "не доехал", car.cargo.count(), "" if time < INF else " (%.0f, %.1f, %.0f)" % [at.x, at.y, at.z]])
	check(tried > 0, "проверено подъездов: %d" % tried)
	quit(failed)

func _on_ground(point: Vector3) -> Vector3:
	return super(point + (path[2] - path[0]).normalized() * shift)

## Хайвей - не дорога, а узел: его ось складывается из точек полотна. «Имя:2» - только первые точки дороги, до развилки.
func _join(roads: Array) -> void:
	path.clear()
	var slick := []
	for title: String in roads:
		var points := PackedVector3Array()
		var grip := 1.2
		if title.trim_prefix("-") == "Highway":
			var highway: Highway = main.track.get_node("Highway")
			for i in int(highway.length / 2.5) + 1:
				points.append(highway.point(i * 2.5))
		else:
			var road: Road = main.track.get_node("Roads/" + title.trim_prefix("-").get_slice(":", 0))
			points = road.points()
			if ":" in title:
				var stop := road.curve.get_closest_offset(road.curve.get_point_position(int(title.get_slice(":", 1)) - 1))
				points.resize(int(stop / Road.STEP) + 1)
			grip = road.surface.grip * (0.7 if road.bumps > 0.3 else 1.0)
		if title.begins_with("-"):
			points.reverse()
		for point in points:
			if path.is_empty() or path[-1].distance_to(point) > 0.5:
				path.append(point)
				slick.append(grip)
	_set_speeds(slick)

func _steer_along() -> void:
	super()
	# Свалился с полотна: дальше едет по земле, это уже не прыжок.
	if main.track.has_node("Highway") and top == FAST and car.global_position.y < path[at].y - 2.5:
		at = 0
		path = PackedVector3Array([car.global_position, car.global_position, car.global_position, car.global_position, car.global_position])
		speeds = PackedFloat32Array([0, 0, 0, 0, 0])
		car.cargo.boxes.map(func(box): car.cargo._lost[box] = true)
