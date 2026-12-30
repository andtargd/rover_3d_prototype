extends "res://tests/sandbox.gd"
## Вид колеи: карта следов рисуется там, где прошли колёса, при возвращении восстанавливается, за Ruts.keep забывается вместе с физикой, на дороге следов нет.
## Нужна видеокарта, поэтому запускать с окном, без --headless:
## godot --path . --script res://tests/furrows.gd

const EMPTY := 3             # из 255: меньше - следа нет

var view: Furrows
var image: Image

func _run() -> void:
	DisplayServer.window_set_size(Vector2i(640, 360))
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.TEST_GROUND)
	await physics_frame
	await _check_depths()
	await _check_crumble()
	await _check_heal()
	await _check_window()
	await _check_keep()
	main.select_route(main.SANDBOX)
	await physics_frame
	await _check_road()
	quit(failed)

## Глубина канавки на карте - та, на которую провалилось колесо, рядом земля не тронута.
func _check_depths() -> void:
	for spot: Array in [["неглубокий песок", -46.0, 0.14, 32], ["глубокий песок", 0.0, 0.28, 32], ["болото", 42.0, 0.2, 53]]:
		await _ride(Vector3(spot[1], 0, spot[3]), 180.0, 2.5)
		var rear := car.wheels.filter(func(wheel): return wheel.is_rear)
		var behind := car.global_basis.z * 1.5
		var deep: Array = rear.map(func(wheel): return _depth(wheel.global_position + behind))
		check(deep.all(func(real): return absf(real - spot[2]) < 0.015), "%s: канавки %s м, колесо проваливается на %.2f" % [spot[0], deep.map(func(d): return snappedf(d, 0.01)), spot[2]])
		check(_depth(car.global_position + behind) == 0.0, "%s: между колёсами ровно" % spot[0])
		check(_depth(car.global_position - car.global_basis.z * 5.0) == 0.0, "%s: впереди машины следа нет" % spot[0])
		check(view._net.visible, "%s: мелкая сетка видна" % spot[0])

## Песок осыпается: за секунду след мельчает, но остаётся, и стенка у него не круче, чем лежит сухой песок. Глубина у колеса прежняя.
func _check_crumble() -> void:
	await _ride(Vector3(0, 0, 32), 180.0, 2.5)
	car.freeze = true
	car.set_physics_process(false)
	var wheel: Wheel = car.wheels.filter(func(one): return one.is_rear)[0]
	var spot := wheel.global_position + car.global_basis.z * 1.5
	var sunk := wheel.sunk
	var surface: SurfaceData = main.track.surface_at(spot)
	await create_timer(surface.heal + 0.7).timeout
	await _read()
	var left := _depth(spot)
	check(absf(left - sunk * surface.heal_left) < 0.02, "песок осыпался: %.2f м вместо %.2f" % [left, sunk])
	var steep := 0.0
	var step := Furrows.SPAN / Furrows.SIZE
	for i in range(-12, 12):
		var across := spot + car.global_basis.x * i * step
		steep = maxf(steep, absf(_depth(across + car.global_basis.x * step) - _depth(across)) / step)
	check(steep > 0.1 and steep < tan(deg_to_rad(40.0)), "стенка колеи не круче 40°: %.0f°" % rad_to_deg(atan(steep)))
	await create_timer(2.0).timeout
	await _read()
	check(absf(_depth(spot) - left) < 0.01, "дальше след в песке не мельчает: %.2f м" % _depth(spot))

## В болоте след затягивается сам: сперва мельчает, потом пропадает.
func _check_heal() -> void:
	await _ride(Vector3(42, 0, 53), 180.0, 2.5)
	car.freeze = true
	car.set_physics_process(false)
	var spot: Vector3 = car.wheels.filter(func(wheel): return wheel.is_rear)[0].global_position + car.global_basis.z * 1.5
	var was := _depth(spot)
	var heal: float = main.track.surface_at(spot).heal
	Engine.time_scale = 6.0
	await create_timer(heal * 0.5).timeout
	await _read()
	var half := _depth(spot)
	await create_timer(heal * 0.7).timeout
	await _read()
	Engine.time_scale = 1.0
	check(was > 0.15 and half < was * 0.75 and half > 0.02 and _depth(spot) < 0.01, "след в болоте затягивается: %.2f, через %.0f с %.2f, потом %.2f м" % [was, heal * 0.5, half, _depth(spot)])

## Карта едет за машиной: оставшееся в ней не сдвигается, въехавшее с другого края - чистое.
func _check_window() -> void:
	view.set_physics_process(false)
	car.set_physics_process(false)
	var at := Vector3(3.0, 0, 7.0)
	view.follow(Vector3(500, 0, 500)) # далеко: карта чистая
	view.follow(at)
	view.press(at, at + Vector3(4, 0, 0), 0.3, 0.2, 0.2)
	view.press(at + Vector3(10, 0, -8), at + Vector3(10, 0, 8), 0.3, 0.2, 0.2) # через край плитки
	await _read()
	check(_painted() > 0 and absf(_depth(at + Vector3(2, 0, 0)) - 0.2) < 0.01, "след на месте")
	for z in [-7.0, 0.0, 7.0]:
		check(absf(_depth(at + Vector3(10, 0, z)) - 0.2) < 0.01, "след через край плитки цел, z %+.0f" % z)
	for step in 10: # на 10 м дальше: оба следа ещё в карте
		view.follow(at + Vector3(step + 1, 0, 0))
	await _read()
	check(absf(_depth(at + Vector3(2, 0, 0)) - 0.2) < 0.01, "машина отъехала на 10 м, след остался")
	for step in 50:
		view.follow(at + Vector3(step + 11, 0, 0))
	await _read()
	check(_painted() == 0, "машина отъехала на 60 м, ближняя карта чистая: %d точек" % _painted())
	check(not view._net.visible, "мелкая сетка вдали от следов спрятана")
	check(absf(_far_depth(at + Vector3(2, 0, 0)) - 0.2) < 0.02, "на дальней карте след остался: %.2f м" % _far_depth(at + Vector3(2, 0, 0)))
	for step in 60:
		view.follow(at + Vector3(60 - step, 0, 0))
	await _read()
	check(absf(_depth(at + Vector3(2, 0, 0)) - 0.2) < 0.01 and absf(_depth(at + Vector3(10, 0, 0)) - 0.2) < 0.01, "вернулась: ближняя карта нарисована заново")
	check(view._net.visible, "и мелкая сетка снова видна")

## Дальше Ruts.keep колея забывается, и вид, и физика. Радиус меняется на ходу.
func _check_keep() -> void:
	check(Ruts.keep == 160, "обычно колея хранится в %d м" % Ruts.keep)
	await _ride(Vector3(0, 0, 32), 180.0, 2.5)
	car.freeze = true
	car.set_physics_process(false)
	var home := car.global_position
	var spot: Vector3 = car.wheels.filter(func(wheel): return wheel.is_rear)[0].global_position + car.global_basis.z * 1.5
	await create_timer(2.0).timeout # песок осыпался
	for keep: int in [320, 40, 160]:
		main._keep_ruts(keep)
		_visit(home)
		await _read()
		check(absf(_far_depth(spot) - _depth(spot)) < 0.06 and _far_depth(spot) > 0.1, "%d м: след на дальней карте %.2f м, на ближней %.2f" % [keep, _far_depth(spot), _depth(spot)])
		check(car.ruts.leads(home + Vector3.BACK * -2.0, Vector2(0, -1)), "%d м: колея тянет" % keep)
	_visit(home + Vector3(140, 0, 0))
	_visit(home)
	await _read()
	check(_depth(spot) > 0.1 and car.ruts.leads(home + Vector3.BACK * -2.0, Vector2(0, -1)), "отъехала на 140 м и вернулась: колея видна и тянет")
	_visit(home + Vector3(180, 0, 0))
	_visit(home)
	await _read()
	check(_depth(spot) == 0.0 and _far_depth(spot) == 0.0 and view._strokes.is_empty(), "отъехала на 180 м: колея забыта")
	check(car.ruts._chunks.is_empty(), "и машину больше не тянет")

func _visit(at: Vector3) -> void:
	view.follow(at)
	car.ruts.follow(at, 0.0)

## По твёрдой дороге и мосту следов нет.
func _check_road() -> void:
	var points: PackedVector3Array = main.track.find_children("*", "Road").filter(func(road): return road.surface == Track.PACKED)[0].points()
	var way := points[3] - points[0]
	await _ride(points[0], rad_to_deg(atan2(-way.x, -way.z)), 1.5)
	check(car.wheels.all(func(wheel): return wheel.sunk == 0.0) and _painted() == 0, "дорога: колёса не проваливаются, следов нет")

func _ride(from: Vector3, yaw: float, seconds: float) -> void:
	main.restart(main.BUILDS[JEEP])
	car = main.vehicle
	view = main.track.furrows
	car.place(Vector3(from.x, main.track.ground(from.x, from.z), from.z), Basis(Vector3.UP, deg_to_rad(yaw)))
	await drive(seconds, 1, 0)
	await _read()

func _read() -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	image = view._near.get_texture().get_image()

func _far_depth(at: Vector3) -> float:
	var far := view._far.get_texture().get_image()
	var scale_to := Furrows.FAR_SIZE / view._far.span
	return far.get_pixel(posmod(floori(at.x * scale_to), Furrows.FAR_SIZE), posmod(floori(at.z * scale_to), Furrows.FAR_SIZE)).r * Furrows.DEEP

## Глубина следа в этой точке мира, м.
func _depth(at: Vector3) -> float:
	var x := posmod(floori(at.x * Furrows.SIZE / Furrows.SPAN), Furrows.SIZE)
	var y := posmod(floori(at.z * Furrows.SIZE / Furrows.SPAN), Furrows.SIZE)
	var mark := image.get_pixel(x, y).r8
	return mark / 255.0 * Furrows.DEEP if mark > EMPTY else 0.0

func _painted() -> int:
	var count := 0
	for y in range(0, Furrows.SIZE, 2):
		for x in range(0, Furrows.SIZE, 2):
			count += int(image.get_pixel(x, y).r8 > EMPTY)
	return count
