extends Node3D
## Переключает гараж и заезд, создаёт машину из сборки, читает управление, возвращает к контрольной точке.

const VEHICLE := preload("res://vehicle/vehicle.tscn")
const BUILDS: Array[BuildData] = [
	preload("res://data/builds/tuktuk.tres"),
	preload("res://data/builds/kei.tres"),
	preload("res://data/builds/sedan.tres"),
	preload("res://data/builds/muscle.tres"),
	preload("res://data/builds/jeep.tres"),
	preload("res://data/builds/buggy.tres"),
	preload("res://data/builds/pickup.tres"),
	preload("res://data/builds/bus.tres"),
	preload("res://data/builds/apc.tres"),
]

const ROUTES := ["Слалом", "Холм", "Камни", "Полигон", "Песочница", "Доставка"] # первые три - маршруты, дальше свободная езда
const MAPS := [ # карта для каждого пункта ROUTES
	"res://track/track.tscn", "res://track/track.tscn", "res://track/track.tscn",
	"res://track/test_ground.tscn", "res://track/sandbox.tscn",
	"res://track/delivery.tscn",
]
const TEST_GROUND := 3
const SANDBOX := 4
const DELIVERY := 5
const STOP_SPEED := 5.0 # км/ч, быстрее заказы не открыть
const GUARD := 34.0     # м, ближе к посёлку зомби не подпускает охрана

@onready var track: Track = $Track
@onready var camera: FollowCamera = $Camera
@onready var hud: Hud = $Hud
@onready var garage: Garage = $Garage
@onready var result: ResultPanel = $Result
@onready var orders: OrdersPanel = $Orders

var vehicle: Vehicle
var horde := Horde.new()
var sound := Sound.new()
var ride := RideSound.new()        # мотор, колёса, удары, ветер
var dispatcher := Dispatcher.new() # заказы; работает на карте с посёлками
var career := Career.new()         # жетоны и купленные детали на карте доставки
var checkpoint: Checkpoint
var last_stop := Transform3D()     # куда ставит R: флажки или место остановки в посёлке
var parked := false                # гараж открыт во дворе посёлка: заказы и место сохраняются
var build: BuildData
var time := 0.0
var route_index := 0
var route: Array[Checkpoint] = []  # точки по порядку; в свободной езде - только старт
var next_point := 1                # какую точку надо пройти следующей
var started := false               # часы идут с первого нажатия газа
var finished := false

func _enter_tree() -> void:
	add_child(sound) # раньше окон: он озвучивает их кнопки

func _ready() -> void:
	add_child(horde)
	add_child(ride)
	_connect_track()
	garage.changed.connect(_rebuild)
	garage.drive_pressed.connect(_leave_garage)
	dispatcher.paid.connect(career.earn)
	garage.route_chosen.connect(select_route)
	garage.reset_pressed.connect(_reset_career)
	result.again_pressed.connect(func(): restart(build))
	result.garage_pressed.connect(open_garage)
	orders.closed.connect(func(): camera.mouse_look = true)
	orders.garage_pressed.connect(open_garage)
	garage.set_routes(ROUTES, route_index)
	garage.open(BuildStore.load_build(BUILDS[0]), BUILDS)
	_warm_up_dust()

## Показать пыль под землёй у старта, чтобы шейдер собрался в гараже, а не рывком на первом разгоне.
func _warm_up_dust() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var dust := Dust.make(build.front_wheel)
	add_child(dust)
	dust.global_position = vehicle.global_position + Vector3.DOWN * 2.5
	dust.emitting = true
	get_tree().create_timer(1.5).timeout.connect(dust.queue_free)

func select_route(index: int) -> void:
	if parked and index == route_index:
		garage.set_routes(ROUTES, route_index)
		return
	parked = false
	var next := build
	if (index == DELIVERY) != (route_index == DELIVERY):
		next = career.build if index == DELIVERY else BuildStore.load_build(BUILDS[0])
	if MAPS[index] != MAPS[route_index]:
		remove_child(track)
		track.queue_free()
		track = load(MAPS[index]).instantiate()
		add_child(track)
		move_child(track, 0)
		_connect_track()
	route_index = index
	_pick_route()
	garage.set_routes(ROUTES, route_index)
	garage.career = career if index == DELIVERY else null
	garage.aboard = 0
	garage.choose(next)

func _connect_track() -> void:
	for point in track.find_children("*", "Checkpoint"):
		point.reached.connect(_on_checkpoint)
	_pick_route()

func _pick_route() -> void:
	route.clear()
	var routes := track.routes()
	if routes.is_empty():
		route.append(track.get_node("Start"))
		return
	for i in routes.size():
		# Флажки чужих маршрутов не путают.
		routes[i].visible = i == route_index
	if route_index < routes.size():
		route = routes[route_index].checkpoints()

func _on_checkpoint(point: Checkpoint) -> void:
	if track.routes().is_empty():
		checkpoint = point
		last_stop = point.global_transform
		return
	if finished or garage.visible or next_point >= route.size() or point != route[next_point]:
		return
	checkpoint = point
	last_stop = point.global_transform
	next_point += 1
	if next_point == route.size():
		finished = true
		camera.mouse_look = false
		Sound.play("route/finish" if vehicle.cargo.count() > 0 else "route/fail")
		result.open(ROUTES[route_index], build, time, vehicle.cargo.count())
	else:
		Sound.play("route/checkpoint")

## Прочность кончилась: заезд окончен.
func _on_broken() -> void:
	if finished:
		return
	finished = true
	camera.mouse_look = false
	Sound.play("engine/died")
	Sound.play("route/fail")
	orders.hide()
	result.open(ROUTES[route_index], build, time, vehicle.cargo.count(), true, dispatcher.summary() if dispatcher.towns else "")

## Открыть заказы посёлка, если машина стоит во дворе.
func open_orders() -> void:
	var town := dispatcher.town_at(vehicle.global_position)
	if finished or not town or vehicle.speed_kmh() > STOP_SPEED:
		return
	camera.mouse_look = false
	Sound.play("delivery/orders_open")
	orders.open(dispatcher, town, career)

func _on_box_lost(box: RigidBody3D) -> void:
	Sound.at("cargo/drop", box)
	Sound.play("cargo/lost")
	var order := dispatcher.on_box_lost(box)
	if order:
		Sound.play("delivery/order_lost")
		hud.notice("Заказ потерян: %s, %s" % [order.to.title, order.goods.to_lower()])

func next_checkpoint() -> Checkpoint:
	return route[next_point] if next_point < route.size() else null

## Начать заезд с этой сборкой.
func restart(new_build: BuildData) -> void:
	parked = false
	_enter(new_build)
	if route_index != DELIVERY: # там машину помнит career
		BuildStore.save_build(build)

## Начать прогресс сначала: взятые заказы тоже сбрасываются, иначе они могли бы не влезть в тук-тук.
func _reset_career() -> void:
	career.reset()
	parked = false
	garage.aboard = 0
	garage.choose(career.build)

## Выехать из гаража: из посёлка - с теми же заказами, иначе новый заезд.
func _leave_garage() -> void:
	if not garage.can_drive():
		Sound.play("garage/denied")
		return
	if parked:
		_enter(garage.build)
		parked = false
	else:
		restart(garage.build)

func _enter(new_build: BuildData) -> void:
	garage.close()
	result.hide()
	orders.hide()
	hud.show()
	camera.current = true
	camera.mouse_look = true
	_rebuild(new_build)
	horde.populate()
	ride.start()

func open_garage() -> void:
	Sound.play("garage/open")
	ride.garage = true
	camera.mouse_look = false
	hud.hide()
	result.hide()
	orders.hide()
	parked = not finished and dispatcher.town_at(vehicle.global_position) != null
	if parked:
		_note_stop()
	garage.aboard = dispatcher.aboard() if parked else 0
	garage.open(career.build if route_index == DELIVERY else build, BUILDS)

## R и гараж ставят машину туда, где она остановилась в посёлке.
func _note_stop() -> void:
	var at := vehicle.global_position
	var back := vehicle.global_basis.z
	last_stop = Transform3D(Basis(Vector3.UP, atan2(back.x, back.z)), Vector3(at.x, track.ground(at.x, at.z), at.z))

## Поставить на старт новую машину; в гараже посёлка - на то же место с тем же грузом.
func _rebuild(new_build: BuildData) -> void:
	build = new_build
	if vehicle:
		remove_child(vehicle)
		vehicle.queue_free()
	vehicle = VEHICLE.instantiate()
	vehicle.setup(build, track)
	add_child(vehicle)
	vehicle.broken.connect(_on_broken)
	vehicle.cargo.box_lost.connect(_on_box_lost)
	horde.setup(track, vehicle)
	if parked:
		dispatcher.attach(vehicle.cargo)
	else:
		dispatcher.setup(track.settlements(), vehicle.cargo)
		checkpoint = route[0]
		last_stop = checkpoint.global_transform
		next_point = 1
		time = 0.0
		started = false
		finished = false
	ride.setup(vehicle, dispatcher.towns)
	_return_to_checkpoint()
	garage.show_vehicle(vehicle)

func _return_to_checkpoint() -> void:
	horde.release_all()
	vehicle.place(last_stop.origin, last_stop.basis)
	camera.target = vehicle
	camera.keep_off(vehicle.plan.reach + vehicle.plan.back)
	camera.snap()

func _physics_process(delta: float) -> void:
	var town := dispatcher.town_at(vehicle.global_position)
	if town:
		horde.guard(town.global_position, GUARD)
		if not garage.visible and vehicle.speed_kmh() <= STOP_SPEED:
			_note_stop()
	ride.driving = not (garage.visible or finished or orders.visible)
	if not ride.driving:
		vehicle.throttle = 0.0
		vehicle.steer_input = 0.0
		vehicle.handbrake = true
		return
	vehicle.throttle = _axis(KEY_W, KEY_UP, KEY_S, KEY_DOWN)
	started = started or vehicle.throttle != 0.0
	if started:
		time += delta
	vehicle.steer_input = _axis(KEY_D, KEY_RIGHT, KEY_A, KEY_LEFT)
	vehicle.handbrake = Input.is_physical_key_pressed(KEY_SPACE)

func _process(_delta: float) -> void:
	if hud.visible:
		hud.show_state(vehicle, time, next_checkpoint(), camera, horde)
		if dispatcher.towns:
			hud.show_delivery(vehicle, dispatcher, camera, STOP_SPEED, orders.visible, career)

func _axis(plus: Key, plus_alt: Key, minus: Key, minus_alt: Key) -> float:
	return float(Input.is_physical_key_pressed(plus) or Input.is_physical_key_pressed(plus_alt)) \
		- float(Input.is_physical_key_pressed(minus) or Input.is_physical_key_pressed(minus_alt))

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo:
		return
	var preset: int = event.physical_keycode - KEY_1 # 1-9: готовые сборки
	if garage.visible:
		if preset in range(BUILDS.size()):
			garage.choose_preset(BUILDS[preset])
		elif event.physical_keycode == KEY_TAB:
			_leave_garage()
		return
	if orders.visible:
		match event.physical_keycode:
			KEY_E, KEY_ESCAPE: orders.close()
			KEY_F: orders.deliver()
			KEY_TAB: open_garage()
		return
	if preset in range(BUILDS.size()):
		if not dispatcher.towns: # в доставке случайное нажатие сбросило бы все заказы
			restart(BUILDS[preset].with_plough(build.plough))
		return
	if dispatcher.towns:
		match event.physical_keycode:
			KEY_E: open_orders()
			KEY_Q:
				dispatcher.next_target()
				if dispatcher.target:
					Sound.play("delivery/target")
	match event.physical_keycode:
		KEY_TAB: open_garage()
		KEY_BACKSPACE: restart(build)
		KEY_R:
			if not finished:
				Sound.play("route/respawn")
				_return_to_checkpoint()
