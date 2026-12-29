extends "res://tests/stage1.gd"
## Этап 3: автопилот проезжает маршруты готовыми сборками по обеим веткам развилок.
## godot --headless --path . --fixed-fps 60 --script res://tests/stage3.gd -- 0 6
## Аргументы: номер части и число частей. Части независимы, запускать их одновременно.
## Автопилот ездит ровно и осторожно: он показывает, что маршрут проходим, а не лучшее время.

const PATHS := [
	["Слалом", 0, "соль", ["SlalomA", "SlalomSalt", "SlalomB"]],
	["Слалом", 0, "дорога", ["SlalomA", "SlalomRoad", "SlalomB"]],
	["Холм", 1, "круто", ["HillA", "HillSteep", "HillB", "HillSide", "HillC"]],
	["Холм", 1, "песок", ["HillA", "HillSand", "HillB", "HillSide", "HillC"]],
	["Холм", 1, "объезд", ["HillA", "HillRoad", "HillB", "HillSide", "HillC"]],
	["Камни", 2, "проезд", ["RocksA", "RocksNarrow", "RocksB", "RocksC"]],
	["Камни", 2, "камни", ["RocksA", "RocksField", "RocksB", "RocksC"]],
]
const TIME_LIMIT := 150.0
# Кто здесь не проедет готовой сборкой и так и задумано. Седан и автобус не берут 30°, в гору по песку не тянет задний привод,
# а в щели 1,7 м пролезают только тук-тук, кей-трак и седан.
const STUCK := {
	"круто": ["Седан", "Автобус"],
	"песок": ["Тук-тук", "Кей-трак", "Седан", "Маслкар", "Автобус"],
	"проезд": ["Маслкар", "Джип", "Багги", "Пикап", "Автобус", "БТР"],
}
# Кто может зацепиться и вернуться к точке, но доезжает: тук-тук на кочках валится на бок, кей в воротах впритык, низкие седан, маслкар и багги и длинный пикап садятся на камни.
const SNAGS := {"проезд": ["Тук-тук", "Кей-трак"], "камни": ["Тук-тук", "Седан", "Маслкар", "Багги", "Пикап"]}

var path := PackedVector3Array()
var speeds := PackedFloat32Array()
var at := 0
var braking := false

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var part := int(args[0]) if args else 0
	var parts := int(args[1]) if args.size() > 1 else 1
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	if part == 0:
		await _check_flow()
	for number in PATHS.size() * main.BUILDS.size():
		if number % parts == part:
			await _race(PATHS[number % PATHS.size()], main.BUILDS[number / PATHS.size()])
	# Рама, которой крутой подъём не по силам, заезжает с другими деталями: тупиков нет.
	for index: int in [2, 7]:
		if index % parts == part:
			var build: BuildData = main.BUILDS[index].duplicate()
			build.title += " 4×4"
			build.drive = BuildData.Axle.FRONT | BuildData.Axle.REAR
			build.engine = Garage.ENGINES[2 if index == 2 else 3]
			await _race(PATHS[2], build)
	quit(failed)

func _race(plan: Array, build: BuildData) -> void:
	if main.route_index != plan[1]:
		main.select_route(plan[1])
	_plan_path(plan[3])
	main.restart(build)
	car = main.vehicle
	at = 0
	var time := 0.0
	var still := 0.0
	var returns := 0
	var fell := ""
	while not main.finished and time < TIME_LIMIT and returns < 4:
		await physics_frame
		time += 1.0 / 60.0
		main.time = time
		_steer_along()
		still = still + 1.0 / 60.0 if car.linear_velocity.length() < 0.7 or car.global_basis.y.y < 0.3 else 0.0
		if still > 4.0:
			returns += 1
			fell += " (%.0f, %.0f)" % [car.global_position.x, car.global_position.z]
			still = 0.0
			main._return_to_checkpoint()
			at = _closest(car.global_position)
	print("%-7s %-7s %-9s %s, ящики %d, возвратов %d%s" % [plan[0], plan[2], main.build.title,
		"%5.1f с" % time if main.finished else "НЕ ДОЕХАЛ до точки %d" % main.next_point, car.cargo.count(), returns, fell])
	var stuck: bool = build.title in STUCK.get(plan[2], [])
	var snags := 2 if build.title in SNAGS.get(plan[2], []) else 0
	check(main.finished != stuck and (stuck or returns <= snags), "не проезжает, как и задумано" if stuck else "доехал, возвратов не больше %d" % snags)

## Собрать ось маршрута из дорог и посчитать допустимую скорость в каждой точке.
func _plan_path(roads: Array) -> void:
	path.clear()
	var slick := []
	for title in roads:
		var road: Road = main.track.get_node("Roads/" + title)
		for point in road.points():
			if path.is_empty() or path[-1].distance_to(point) > 0.5:
				path.append(point)
				slick.append(road.surface.grip * (0.7 if road.bumps > 0.5 else 1.0))
	_set_speeds(slick)

func _set_speeds(slick: Array) -> void:
	_limit_speeds(slick, 16.0)

func _limit_speeds(slick: Array, top_speed: float) -> void:
	speeds.resize(path.size())
	for i in path.size():
		var a := path[maxi(i - 2, 0)]
		var b := path[mini(i + 2, path.size() - 1)]
		var turn := absf(Vector2(path[i].x - a.x, path[i].z - a.z).angle_to(Vector2(b.x - path[i].x, b.z - path[i].z)))
		var radius := a.distance_to(b) / 2.0 / maxf(turn, 0.01)
		speeds[i] = minf(sqrt(3.6 * slick[i] * radius), top_speed)
	speeds[-1] = 8.0
	for i in range(path.size() - 2, -1, -1):
		speeds[i] = minf(speeds[i], sqrt(speeds[i + 1] ** 2 + 2.0 * 2.5 * slick[i] * path[i].distance_to(path[i + 1])))

func _closest(point: Vector3) -> int:
	var best := 0
	for i in path.size():
		if Vector2(path[i].x - point.x, path[i].z - point.z).length() < Vector2(path[best].x - point.x, path[best].z - point.z).length():
			best = i
	return best

func _steer_along() -> void:
	var here := car.global_position
	for i in range(at, mini(at + 6, path.size())):
		if path[i].distance_to(here) < path[at].distance_to(here):
			at = i
	var speed := car.linear_velocity.length()
	var reach := 3.5 + speed * 0.35
	var goal := at
	while goal < path.size() - 1 and Vector2(path[goal].x - here.x, path[goal].z - here.z).length() < reach:
		goal += 1
	var way := path[goal] - here
	if goal == path.size() - 1 and at >= path.size() - 2:
		way = path[-1] - path[-2] # за концом дороги - прямо через финиш
	var ahead := -car.global_basis.z
	car.steer_input = clampf(Vector2(ahead.x, ahead.z).angle_to(Vector2(way.x, way.z)) * 3.0, -1.0, 1.0)
	var wanted := speeds[at]
	braking = speed > wanted + (0.5 if braking else 1.8)
	car.throttle = -0.4 if braking else (1.0 if speed < wanted else 0.0)

func _check_flow() -> void:
	main.restart(main.BUILDS[0])
	check(main.next_point == 1 and not main.finished, "старт: следующая точка первая")
	main._on_checkpoint(main.route[2])
	check(main.next_point == 1, "точку нельзя пропустить")
	for i in range(1, main.route.size()):
		main._on_checkpoint(main.route[i])
	check(main.finished and main.result.visible, "после последней точки открыт результат")
	main.restart(main.build)
	check(not main.result.visible and main.next_point == 1 and main.time == 0.0, "ещё раз: всё сброшено")
	main.open_garage()
	check(main.garage.visible and not main.hud.visible, "в гараж из заезда")
	for index in [3, 0]:
		main.select_route(index)
		await physics_frame
	check(main.route.size() == main.track.routes()[0].checkpoints().size(), "полигон и обратно")
