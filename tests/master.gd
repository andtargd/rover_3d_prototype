extends "res://tests/stage2.gd"
## Приговор мастера против физики: гараж не должен врать о том, как поедет машина.
## godot --headless --path . --fixed-fps 60 --script res://tests/master.gd -- 0 12 7
## Аргументы: номер части, число частей, шаг выборки (1 - все сборки).
## Подъём, разгон и песок меряются на идеальной плите далеко от карты, поворот - на кочках полигона.

const SPOTS := [[28, 21, 90], [10, 21, 90], [-10, 25, 90], [-20, 21, -90], [0, 21, -90], [20, 24, 180], [-25, 30, 0], [25, 30, 0]]

class Pad extends Node:
	var surface: SurfaceData
	func surface_at(_point: Vector3) -> SurfaceData:
		return surface

var pad := Pad.new()
var slab := StaticBody3D.new()
var tried := {}
var wrong := {}

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var part := int(args[0]) if args else 0
	var parts := int(args[1]) if args.size() > 1 else 1
	var stride := int(args[2]) if args.size() > 2 else 7
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.TEST_GROUND)
	root.add_child(pad)
	Look.collider(slab, Vector3(2000, 2, 2000), Vector3(0, -1, 0))
	slab.add_to_group(Track.SOIL)
	root.add_child(slab)
	slab.position = Vector3(3000, 50, 0)
	await physics_frame
	var list := all_builds()
	for i in range(part * stride, list.size(), parts * stride):
		await _judge(list[i])
	for index in main.BUILDS.size():
		if index % parts == part:
			print("       %s: %s" % [main.BUILDS[index].title, Master.new(Blueprint.new(main.BUILDS[index]), 4).verdict()])
			await _judge(main.BUILDS[index])
	if part == 0:
		await _check_steering()
	for topic in tried: # мастер прикидывает на глаз: промах в одной сверке из десяти простителен
		check(wrong.get(topic, 0) <= maxf(tried[topic] * 0.1, 1.0), "%s: сверено %d, расходится %d" % [topic, tried[topic], wrong.get(topic, 0)])
	quit(failed)

func _agree(topic: String, ok: bool, build: BuildData, text: String) -> void:
	tried[topic] = tried.get(topic, 0) + 1
	if not ok:
		wrong[topic] = wrong.get(topic, 0) + 1
		print("       расходится: %s: %s" % [describe(build), text])

func _judge(build: BuildData) -> void:
	var master := Master.new(Blueprint.new(build), 4)
	# Разгон
	await _put(build, 0.0, Master.PACKED)
	var guess := master.sprint(30.0)
	var time := await drive(20.0, 1, 0, func(): return car.speed_kmh() > 30.0)
	_agree("разгон", time > 9.0 if guess > Master.CRAWL else absf(time - guess) < 0.5 + guess * 0.2, build, "разгон %.1f с, мастер %.1f" % [time, guess])
	# Максимальная скорость: разгон с уже близкой, иначе тяжёлая машина набирает её минуту
	var top := master.top_speed()
	if master.most_boxes() >= 4:
		var tops: Array[float] = []
		for from in [0.85, 1.15]:
			await _put(build, 0.0, Master.PACKED)
			car.linear_velocity = -car.global_basis.z * top / 3.6 * from
			for box in car.cargo.boxes:
				box.linear_velocity = car.linear_velocity
			await drive(12.0, 1, 0)
			tops.append(_forward() * 3.6)
		_agree("скорость", tops.all(func(real): return absf(real - top) < 2.0 + top * 0.03), build, "максимум %.0f и %.0f км/ч, мастер %.0f" % (tops + [top]))
	# Подъём с места: на 3° положе едет, на 3° круче нет
	var angle := master.climb()
	for shift in [-3, 3]:
		if angle + shift > 0 and angle < 40:
			await _put(build, angle + shift, Master.PACKED)
			await drive(3.5, 1, 0)
			_agree("подъём", (_forward() > 0.6) == (shift < 0), build, "подъём %d°: %.1f м/с, мастер %d°" % [angle + shift, _forward(), angle])
	# Песок
	for ground: SurfaceData in [Master.SHALLOW, Master.DEEP, Master.SWAMP]:
		await _put(build, 0.0, ground)
		await drive(4.0, 1, 0)
		_agree(ground.title, (_forward() > 0.8) == master.crosses(ground), build, "%s: %.1f м/с, мастер %s" % [ground.title, _forward(), master.crosses(ground)])
	# С разгона на 30° по дорожке полигона
	main._rebuild(build)
	car = main.vehicle
	car.place(Vector3(13, main.track.ground(13, -16), -16), Basis.IDENTITY)
	await drive(0.7, 0, 0)
	time = await drive(15.0, 1, 0, func(): hold_line(true, 13, 0); return car.global_position.z < -46.0)
	if build.steering == build.frame.own_steering and not build.plough: # навеска цепляет подножие
		_agree("30° с разгона", (time < 15.0) == (master.climbs_with_run(30.0) or angle >= 30), build, "30° с разгона: %s" % (time < 15.0))
	# Поворот: на 10 км/ч медленнее названного не ложится, на 10 быстрее ложится хоть раз
	var edge := master.tips_at()
	if edge == INF:
		_agree("поворот", await _tips(build, 40.0) == 0, build, "лёг на 40 км/ч, мастер обещал, что не ляжет")
	else:
		_agree("поворот", await _tips(build, edge - 10.0) == 0, build, "лёг на %d км/ч, мастер %d" % [edge - 10.0, edge])
		_agree("поворот", await _tips(build, edge + 10.0) > 0, build, "не лёг на %d км/ч, мастер %d" % [edge + 10.0, edge])

## Рулит одна средняя ось: мастер говорит, что машина почти не поворачивает.
func _check_steering() -> void:
	var turned: Array[float] = []
	for mask in [3, BuildData.Axle.MIDDLE, BuildData.Axle.REAR]:
		var build: BuildData = main.BUILDS[APC].duplicate()
		build.steering = mask
		await _put(build, 0.0, Master.PACKED)
		await drive(3.0, 0.5, 1)
		turned.append(rad_to_deg(car.global_rotation.y))
	print("       БТР за 3 с повернул: родные рулевые %.0f°, одна середина %.0f°, один зад %.0f°" % turned)
	check(turned[0] < -40.0 and absf(turned[1]) < 15.0 and turned[2] < -20.0, "руль вправо поворачивает вправо, одна середина - почти никуда")

func _forward() -> float:
	return car.linear_velocity.dot(-car.global_basis.z)

func _put(build: BuildData, angle: float, surface: SurfaceData) -> void:
	pad.surface = surface
	slab.rotation.x = deg_to_rad(angle)
	main._rebuild(build)
	car = main.vehicle
	car.track = pad
	car.place(slab.position, slab.basis)
	car.handbrake = true
	await drive(1.0, 0, 0)
	car.handbrake = false

## Сколько раз из восьми машина ложится, если держать скорость и вывернуть руль.
func _tips(build: BuildData, kmh: float) -> int:
	var tips := 0
	for spot in SPOTS:
		main._rebuild(build)
		car = main.vehicle
		car.place(Vector3(spot[0], main.track.ground(spot[0], spot[1]), spot[1]), Basis(Vector3.UP, deg_to_rad(spot[2])))
		await drive(0.6, 0, 0)
		car.linear_velocity = -car.global_basis.z * kmh / 3.6
		for box in car.cargo.boxes:
			box.linear_velocity = car.linear_velocity
		var low := [1.0]
		await drive(2.5, 1, 1, func():
			car.throttle = 1.0 if car.speed_kmh() < kmh else 0.0
			low[0] = minf(low[0], car.global_basis.y.y)
			return low[0] < 0.4)
		tips += int(low[0] < 0.4)
	return tips
