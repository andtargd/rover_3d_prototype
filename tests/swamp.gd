extends "res://tests/purpose.gd"
## Болото на «Пустоши»: кому из Эстакады в Солёный Брод быстрее напрямик, а кому в объезд, и нельзя ли обойти его по песку.
## godot --headless --path . --fixed-fps 60 --script res://tests/swamp.gd -- 0 11
## Аргументы: номер части и число частей. Всего 11 проверок: девять готовых машин, полные кузова и карта.

const CROSSES := [4, 6, 8]   # джип, пикап, БТР
## Куски дорог: имя, откуда и куда по ней ехать.
const FORK := Vector3(368, 0, 2)
const EXIT := Vector3(355, 0, 170)
const THROUGH := [["EstakadaRoad", Vector3(350, 0, -110), FORK], ["Swamp", FORK, EXIT], ["BrodRoad", EXIT, Vector3(320, 0, 270)]]
const ROUND := [["EstakadaRoad", Vector3(350, 0, -110), Vector3(165, 0, 10)], ["RingEast", Vector3(165, 0, 10), Vector3(155, 0, 70)],
	["BrodRoad", Vector3(155, 0, 70), Vector3(320, 0, 270)]]
const BESIDE := 172          # м: западнее уже дорога кольца, это и есть объезд
const CELL := 1

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var part := int(args[0]) if args else 0
	var parts := int(args[1]) if args.size() > 1 else 1
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.WASTELAND)
	await physics_frame
	for index in main.BUILDS.size():
		if index % parts == part:
			await _compare(index, 4)
	if 9 % parts == part:
		_check_net()
	if 10 % parts == part:
		_check_map()
	quit(failed)

func _join(pieces: Array) -> void:
	path.clear()
	var slick := []
	for piece: Array in pieces:
		var road: Road = main.track.get_node("Roads/" + piece[0])
		var points := road.points()
		var from := _index(points, piece[1])
		var to := _index(points, piece[2])
		for i in range(from, to, signi(to - from)):
			if path.is_empty() or path[-1].distance_to(points[i]) > 0.5:
				path.append(points[i])
				slick.append(road.surface.grip * (0.7 if road.bumps > 0.3 else 1.0))
	_set_speeds(slick)

func _index(points: PackedVector3Array, to: Vector3) -> int:
	var best := 0
	for i in points.size():
		if Vector2(points[i].x - to.x, points[i].z - to.z).length() < Vector2(points[best].x - to.x, points[best].z - to.z).length():
			best = i
	return best

func _compare(index: int, boxes: int) -> void:
	amount = boxes
	var build: BuildData = main.BUILDS[index]
	var straight := await _time(THROUGH, build)
	var stuck := car.is_stuck()
	var around := await _time(ROUND, build)
	if index in CROSSES:
		check(straight < around - 5.0, "%s: болотом %.0f с, в объезд %.0f с" % [build.title, straight, around])
	else:
		check(straight == INF and stuck and around < INF, "%s: в болоте вязнет, в объезд %.0f с" % [build.title, around])

## Срок заказа и путь на карте считает сеть дорог: она должна знать то же самое, и с полным кузовом.
func _check_net() -> void:
	var net := RoadNet.new(main.track)
	var from := 0
	for i in net.towns.size():
		if net.towns[i].title == "Эстакада":
			from = i
	var to := 0
	for i in net.towns.size():
		if net.towns[i].title == "Солёный Брод":
			to = i
	for index in main.BUILDS.size():
		var build: BuildData = main.BUILDS[index]
		for boxes: int in [4, build.capacity()]:
			var names := net.names(net.path(from, to, RoadNet.Skill.new(build, boxes)))
			check(names.has("Swamp") == (index in CROSSES), "%s, ящиков %d: %s" % [build.title, boxes, names])

## Из Эстакады в Брод мимо кольца не проехать, не попав в болото. И по самому болоту нигде нет сухого коридора.
func _check_map() -> void:
	var track: Track = main.track
	var start := Vector2i(300, -60)
	var seen := {start: true}
	var queue := [start]
	while not queue.is_empty():
		var at: Vector2i = queue.pop_back()
		for step: Vector2i in [Vector2i(CELL, 0), Vector2i(-CELL, 0), Vector2i(0, CELL), Vector2i(0, -CELL)]:
			var next := at + step
			if seen.has(next) or next.x < BESIDE or next.x > track.half or absi(next.y) > track.half:
				continue
			if track.surface_at(Vector3(next.x, track.ground(next.x, next.y), next.y)).key() != "swamp":
				seen[next] = true
				queue.append(next)
	check(seen.has(Vector2i(350, -110)) and not seen.has(Vector2i(320, 200)) and not seen.has(Vector2i(320, 270)), "по песку болото не обойти, клеток %d" % seen.size())
	var road: Road = track.get_node("Roads/Swamp")
	var length := road.curve.get_baked_length()
	check(length > 150.0 and length < 200.0 and road.width >= 30.0, "болота на дороге %.0f м, ширина %.0f м" % [length, road.width])
