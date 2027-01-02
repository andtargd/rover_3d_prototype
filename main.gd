extends Node3D
## Переключает гараж и заезд, создаёт машину из сборки, читает управление, возвращает к контрольной точке.

const VEHICLE := preload("res://vehicle/vehicle.tscn")
const CHEATS := preload("res://ui/cheats.gd")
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

const ROUTES := ["Слалом", "Холм", "Камни", "Полигон", "Песочница", "Доставка", "Пустошь"] # первые три - маршруты, дальше свободная езда
const MAPS := [ # карта для каждого пункта ROUTES
	"res://track/track.tscn", "res://track/track.tscn", "res://track/track.tscn",
	"res://track/test_ground.tscn", "res://track/sandbox.tscn",
	"res://track/delivery.tscn", "res://track/wasteland.tscn",
]
const TEST_GROUND := 3
const SANDBOX := 4
const DELIVERY := 5
const WASTELAND := 6    # от DELIVERY и дальше - карты с заказами, прогресс у них общий
const STOP_SPEED := 5.0 # км/ч, быстрее заказы не открыть
const CHEAT_KEYS := [KEY_F1, KEY_QUOTELEFT] # вторая (Ё, под Esc) - если F1 забрал себе браузер или ноутбук
const PICK_TIME := 0.6    # с, столько держать G на каждый ящик
const BRIDGE_NEAR := 60.0 # м до слабого моста, с которых о нём предупреждают
const BRIDGE_UNDER := 4.5 # м: ниже настила на столько - машина едет под мостом
const CART := "res://vehicle/cart.gd" # не preload: причина та же, что у крюка в vehicle.gd
const CART_NOTE := 3.0    # с, столько висит ответ, почему телега не цепляется
const CART_TIP := 6.0     # с после T, столько висит совет про тяжёлую
const CART_FAR := [10.0, 8.0, 12.0] # м от середины двора до оси телеги, которую выдали
const CART_ROOM := 1.5    # м от неё до машины: можно отъехать и сдать назад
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
var map := MapPanel.new()          # карта по M
var cheats := CHEATS.new()         # читы по F1 или Ё: в отладочном запуске и в браузере
var dispatcher := Dispatcher.new() # заказы; работает на карте с посёлками
var career := Career.new()         # жетоны и купленные детали на карте доставки
var checkpoint: Checkpoint
var last_stop := Transform3D()     # куда ставит R: флажки или место остановки в посёлке
var last_bend := 0.0               # под каким углом там стояла телега на сцепке, рад
var parked := false                # гараж открыт во дворе посёлка: заказы и место сохраняются
var build: BuildData
var time := 0.0
var route_index := 0
var route: Array[Checkpoint] = []  # точки по порядку; в свободной езде - только старт
var next_point := 1                # какую точку надо пройти следующей
var started := false               # часы идут с первого нажатия газа
var finished := false
var _weak_bridges: Array = []      # мосты карты, у которых есть предел
var _winch := false                # левая кнопка мыши нажата в заезде и ещё не отпущена
var carts: Array = []              # телеги на карте, cart.gd
var _waiting: Node3D               # телега, которую отцепили на время гаража в посёлке
var _cart_note := 0.0              # сколько секунд ещё показывать, что телеге мешает скала
var _cart_tip := 0.0               # сколько секунд ещё показывать совет про тяжёлую телегу
var picking := 0.0                 # сколько секунд игрок держит G у ящика

func _enter_tree() -> void:
	add_child(sound) # раньше окон: он озвучивает их кнопки

func _ready() -> void:
	horde.carts = carts
	add_child(horde)
	add_child(ride)
	add_child(map)
	add_child(cheats)
	_connect_cheats()
	_connect_track()
	garage.changed.connect(_rebuild)
	garage.drive_pressed.connect(_leave_garage)
	dispatcher.paid.connect(career.earn)
	dispatcher.expired.connect(_on_expired)
	dispatcher.cart_taken.connect(_give_cart)
	dispatcher.cart_gone.connect(_take_cart_away)
	garage.route_chosen.connect(select_route)
	garage.reset_pressed.connect(_reset_career)
	camera.clicked.connect(_on_click)
	result.again_pressed.connect(func(): restart(build))
	result.garage_pressed.connect(open_garage)
	orders.closed.connect(func(): camera.mouse_look = true)
	orders.garage_pressed.connect(open_garage)
	orders.map_pressed.connect(toggle_map)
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

## Карта с заказами и прогрессом.
func delivers(index: int) -> bool:
	return index >= DELIVERY

func select_route(index: int) -> void:
	if parked and index == route_index:
		garage.set_routes(ROUTES, route_index)
		return
	parked = false
	var next := build
	if delivers(index) != delivers(route_index):
		next = career.build if delivers(index) else BuildStore.load_build(BUILDS[0])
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
	garage.career = career if delivers(index) else null
	garage.tows = delivers(index) or index == TEST_GROUND
	garage.aboard = 0
	garage.choose(next)

func _connect_track() -> void:
	for point in track.find_children("*", "Checkpoint"):
		point.reached.connect(_on_checkpoint)
	_weak_bridges = track.find_children("*", "Bridge").filter(func(bridge): return bridge.limit > 0.0)
	dispatcher.net = RoadNet.new(track) if track.settlements() else null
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
	last_bend = 0.0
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
	map.hide()
	result.open(ROUTES[route_index], build, time, vehicle.cargo.count(), true, dispatcher.summary() if dispatcher.towns else "")

## Открыть заказы посёлка, если машина стоит во дворе.
func open_orders() -> void:
	var town := dispatcher.town_at(vehicle.global_position)
	if finished or not town or vehicle.speed_kmh() > STOP_SPEED:
		return
	camera.mouse_look = false
	Sound.play("delivery/orders_open")
	orders.open(dispatcher, town, career)

## Карта открывается и поверх заказов: рейс планируют до того, как взять груз.
func toggle_map() -> void:
	if map.visible:
		map.hide()
		Sound.play("ui/back")
	elif not finished:
		map.open(track, vehicle, dispatcher)
		Sound.play("ui/click")
	_aim()

## Мышь крутит камеру, пока не открыто ни одно окно.
func _aim() -> void:
	camera.mouse_look = not (garage.visible or cheats.visible or map.visible or orders.visible or finished)

# Читы

func _connect_cheats() -> void:
	cheats.closed.connect(_aim)
	cheats.money_pressed.connect(func(amount: int):
		career.gift(amount)
		_show_wallet())
	cheats.parts_pressed.connect(func():
		career.unlock_all()
		_show_wallet())
	cheats.repair_pressed.connect(func(): vehicle.repair())
	cheats.immortal_toggled.connect(func(on: bool): vehicle.immortal = on)
	cheats.zombies_pressed.connect(horde.kill_all)
	cheats.ruts_chosen.connect(_keep_ruts)
	cheats.hook_toggled.connect(func(on: bool):
		vehicle.grapple.turn(on)
		_set_camera())
	cheats.winch_changed.connect(func(force: float, speed: float):
		vehicle.grapple.winch_force = force
		vehicle.grapple.winch_speed = speed)
	cheats.town_pressed.connect(_jump_to)

## Сколько метров вокруг машины хранить колею: и вид, и то, как она тянет.
func _keep_ruts(keep: int) -> void:
	Ruts.keep = keep
	if vehicle:
		vehicle.ruts.trim(Vector2(vehicle.global_position.x, vehicle.global_position.z))
	if track.furrows:
		track.furrows.resize()

func toggle_cheats() -> void:
	if cheats.visible:
		cheats.close()
		return
	cheats.open(career, dispatcher.towns, not (garage.visible or finished))
	cheats.show_winch(vehicle.grapple)
	_aim()

## Жетоны и детали поменялись: обновить окна, где они видны.
func _show_wallet() -> void:
	cheats.refresh(career)
	if garage.visible and garage.career:
		garage.refresh()
	elif orders.visible:
		orders.refresh()

## Поставить машину с грузом посреди посёлка.
func _jump_to(town: Settlement) -> void:
	if finished:
		return
	var at := town.global_position
	orders.hide()
	map.hide()
	last_stop = Transform3D(Basis.IDENTITY, Vector3(at.x, track.ground(at.x, at.z), at.z))
	last_bend = 0.0
	_return_to_checkpoint()
	cheats.close()

## Крюк-кошка, если включена в читах: левая кнопка стреляет, а если крюк держится - тянет, пока нажата. Правая отцепляет.
func _on_click(button: int) -> void:
	if not ride.driving:
		return
	if button == MOUSE_BUTTON_LEFT:
		_winch = true
		vehicle.grapple.fire()
	elif button == MOUSE_BUTTON_RIGHT:
		vehicle.grapple.release()

func _on_box_lost(box: RigidBody3D) -> void:
	Sound.at("cargo/drop", box)
	Sound.play("cargo/lost")
	var order := dispatcher.on_box_lost(box)
	if order:
		Sound.play("delivery/order_lost")
		hud.notice("Заказ потерян: %s, %s. Ящики ещё можно подобрать" % [order.to.title, order.goods.to_lower()])

## Стоя рядом с упавшим ящиком, держать G: ящики по одному возвращаются в кузов.
func _pick_up(delta: float, held: bool) -> void:
	var near: Array[RigidBody3D] = []
	if held and vehicle.speed_kmh() <= STOP_SPEED:
		near = vehicle.boxes_nearby()
	if near.is_empty():
		picking = 0.0
		return
	picking += delta
	if picking < PICK_TIME:
		return
	picking = 0.0
	_load_box(near[0])

## Упавший ящик снова в кузове: подобран с G или приехал на крюке.
func _load_box(box: RigidBody3D) -> void:
	vehicle.cargo.pick_up(box)
	Sound.play("cargo/load")
	var order := dispatcher.on_box_picked(box)
	if order:
		hud.notice("Заказ снова в силе: %s, %s" % [order.to.title, order.goods.to_lower()])

func _pick_hint() -> String:
	var near := vehicle.boxes_nearby().size()
	if near == 0 or finished:
		return ""
	if vehicle.speed_kmh() > STOP_SPEED:
		return "Остановитесь, чтобы подобрать ящик"
	return "Подбираю: %d%%" % roundi(picking / PICK_TIME * 100.0) if picking > 0.0 else "Держите G: подобрать ящик, рядом %d" % near

## Телега, с которой сейчас можно что-то сделать: упавшую поднять, стоящую прицепить. Ближняя к шару.
func _near_cart() -> Node3D:
	var found: Node3D = null
	for cart in carts:
		if (cart.can_hitch(vehicle) or cart.can_lift(vehicle)) and (not found
				or cart.global_position.distance_to(vehicle.ball()) < found.global_position.distance_to(vehicle.ball())):
			found = cart
	return found

## T: прицепить или отцепить. Упавшую поднимает _lift_cart, пока T держат.
func _use_cart() -> void:
	if finished or vehicle.speed_kmh() > STOP_SPEED:
		return
	if vehicle.cart:
		Sound.at("cart/unhitch", vehicle.cart)
		vehicle.cart.unhitch()
		return
	var cart := _near_cart()
	if cart and not cart.is_lying():
		if cart.hitch(vehicle):
			_cart_note = 0.0
			_cart_tip = CART_TIP if cart.kind == cart.Kind.HEAVY else 0.0
		else:
			_cart_note = CART_NOTE
			Sound.play("garage/denied")

func _lift_cart(delta: float, held: bool) -> void:
	_cart_note = maxf(_cart_note - delta, 0.0)
	_cart_tip = maxf(_cart_tip - delta, 0.0)
	for cart in carts:
		cart.held = held
	var near := _near_cart() if held and vehicle.speed_kmh() <= STOP_SPEED else null
	if near and near.is_lying():
		near.lift(vehicle)

func _cart_hint() -> String:
	if finished:
		return ""
	var stopped := vehicle.speed_kmh() <= STOP_SPEED
	if vehicle.cart:
		var order := dispatcher.cart_order()
		if stopped and order and order.cart_body == vehicle.cart and order.to.has_point(vehicle.global_position) and not order.cart_arrived(order.to):
			return "Телега ещё не во дворе, заезжайте глубже · T: отцепить телегу"
		if _cart_tip > 0.0:
			return "Груз высокий: быстрее 30 км/ч рулите плавно, иначе телега ляжет"
		return "T: отцепить телегу" if stopped else ""
	for cart in carts:
		if cart.state == cart.State.MOVING:
			return "Поднимаю телегу, не отпускайте T" if cart.lifting else "Прицепляю телегу"
	var near := _near_cart()
	if not near:
		return ""
	if not stopped:
		return "Остановитесь, чтобы %s телегу" % ("поднять" if near.is_lying() else "прицепить")
	if near.is_lying():
		return "Держите T: поднять телегу"
	if _cart_note > 0.0:
		return "За машиной телеге не встать, что-то мешает. Подъедьте иначе"
	return "T: прицепить, %s %d кг" % [near.title().to_lower(), roundi(near.mass)]

## Новый заезд: телеги снова на своих местах.
func _set_carts() -> void:
	for spot: Array in track.carts():
		add_cart(spot[0], Vector3(spot[1], track.ground(spot[1], spot[2]), spot[2]), deg_to_rad(spot[3]))

## Поставить на карту телегу: вид из cart.gd, точка на земле, поворот.
func add_cart(kind: int, at: Vector3, yaw: float) -> Node3D:
	var cart: Node3D = load(CART).new()
	cart.setup(kind, track)
	add_child(cart)
	cart.place(at, Basis(Vector3.UP, yaw))
	cart.set_aside(garage.visible)
	carts.append(cart)
	return cart

func _clear_carts() -> void:
	for cart in carts.duplicate():
		_remove_cart(cart)

func _remove_cart(cart: Node3D) -> void:
	carts.erase(cart)
	remove_child(cart)
	cart.queue_free()

## Взят заказ на телегу: она уже стоит во дворе.
func _give_cart(order: Order) -> void:
	var cart := add_cart(order.cart, order.from.global_position, 0.0)
	_put_in_yard(cart, order.from)
	order.cart_body = cart
	cart.mark(order.to.color)
	cart.fallen.connect(_on_cart_fallen.bind(order))

## Телега сдана, или от неё отказались.
func _take_cart_away(order: Order) -> void:
	if is_instance_valid(order.cart_body):
		_remove_cart(order.cart_body)
	order.cart_body = null

func _on_cart_fallen(order: Order) -> void:
	if order.fell:
		return
	order.fell = true
	Sound.play("ui/warning")
	hud.notice("Телега упала: %s, теперь заплатят %s" % [order.to.title, Career.amount(order.pay(0))])

## Поставить телегу во дворе дышлом к его середине: подальше от дорог, стен и песка, поближе к шару машины.
func _put_in_yard(cart: Node3D, town: Settlement) -> void:
	var middle := town.global_position
	var axes := PackedVector2Array()
	for road: Road in track.find_children("*", "Road"):
		for point in road.points():
			if Vector2(point.x - middle.x, point.z - middle.z).length() < Settlement.YARD + 3.0:
				axes.append(Vector2(point.x, point.z))
	var best := INF
	var place := Transform3D(Basis.IDENTITY, middle)
	for far: float in CART_FAR:
		for i in 24:
			var heading := Basis(Vector3.UP, i * TAU / 24.0)
			var at := middle + heading.z * far
			at.y = track.ground(at.x, at.z)
			if not cart.has_room(at, heading, vehicle, CART_ROOM):
				continue
			# Дышлом туда же, куда смотрит машина: тогда к ней остаётся только сдать назад.
			var cost := (at - heading.z * 2.4).distance_to(vehicle.ball()) + 3.0 * heading.z.angle_to(vehicle.global_basis.z)
			if track.surface_at(at).pile() > 0.0:
				cost += 20.0
			for axis in axes:
				if axis.distance_to(Vector2(at.x, at.z)) < 3.0:
					cost += 20.0
					break
			if cost < best:
				best = cost
				place = Transform3D(heading, at)
	cart.place(place.origin, place.basis)

## Машина вернулась туда, где стоит брошенная телега: отодвинуть её вбок.
func _clear_way() -> void:
	var side := 1.0
	for cart in carts:
		cart.stop()
		if cart == vehicle.cart or not cart.blocks(vehicle):
			continue
		var town := dispatcher.town_at(vehicle.global_position)
		if town:
			_put_in_yard(cart, town)
			continue
		var at := vehicle.global_position + last_stop.basis.x * side * (vehicle.plan.width / 2.0 + 2.5)
		side = -side
		cart.place(Vector3(at.x, track.ground(at.x, at.z), at.z), last_stop.basis)

## Предупредить о мосте впереди, который машину не выдержит или уже обрушен.
func _bridge_hint() -> String:
	if finished:
		return ""
	var nose := -vehicle.global_basis.z
	for bridge: Bridge in _weak_bridges:
		if bridge.state != Bridge.State.FALLEN and bridge.holds(vehicle.train_mass()):
			continue
		for end: Vector3 in bridge.ends():
			var way := end - vehicle.global_position
			var across := bridge.global_position - end
			if Vector2(way.x, way.z).length() > BRIDGE_NEAR or absf(way.y) > BRIDGE_UNDER or nose.dot(way.normalized()) < 0.5 or nose.dot(across.normalized()) < 0.5:
				continue
			if bridge.state == Bridge.State.FALLEN:
				return "Мост обрушен, ищите объезд. Его починят, когда вы остановитесь в посёлке"
			return "Мост держит %s, у вас %s" % [Bridge.tons(bridge.limit), Bridge.tons(vehicle.train_mass(), true)]
	return ""

## Пока игрок стоит в посёлке, обрушенные мосты чинят.
func _repair_bridges(aloud: bool) -> void:
	var broken := _weak_bridges.filter(func(bridge): return bridge.state == Bridge.State.FALLEN)
	for bridge: Bridge in broken:
		bridge.repair()
	if broken and aloud:
		Sound.play("garage/plough")
		hud.notice("Мост починили" if broken.size() == 1 else "Мосты починили")

func _on_expired(order: Order) -> void:
	Sound.play("ui/warning")
	hud.notice("Срок вышел: %s, %s. Премия тает" % [order.to.title, order.goods.to_lower()])

func next_checkpoint() -> Checkpoint:
	return route[next_point] if next_point < route.size() else null

## Начать заезд с этой сборкой.
func restart(new_build: BuildData) -> void:
	parked = false
	_enter(new_build)
	if not delivers(route_index): # там машину помнит career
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
	map.hide()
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
	map.hide()
	parked = not finished and dispatcher.town_at(vehicle.global_position) != null
	if parked:
		_note_stop()
		_waiting = vehicle.cart
	garage.aboard = dispatcher.aboard() if parked else 0
	garage.open(career.build if delivers(route_index) else build, BUILDS)

## R и гараж ставят машину туда, где она остановилась в посёлке.
func _note_stop() -> void:
	var at := vehicle.global_position
	var back := vehicle.global_basis.z
	last_stop = Transform3D(Basis(Vector3.UP, atan2(back.x, back.z)), Vector3(at.x, track.ground(at.x, at.z), at.z))
	last_bend = vehicle.cart.bend() if vehicle.cart else 0.0

## Поставить на старт новую машину; в гараже посёлка - на то же место с тем же грузом.
func _rebuild(new_build: BuildData) -> void:
	build = new_build
	if not parked:
		_clear_carts()
		_waiting = null
	elif vehicle.cart: # телега ждёт во дворе
		vehicle.cart.unhitch()
	if vehicle:
		remove_child(vehicle)
		vehicle.queue_free()
	vehicle = VEHICLE.instantiate()
	vehicle.setup(build, track)
	vehicle.immortal = cheats.immortal
	add_child(vehicle)
	vehicle.broken.connect(_on_broken)
	vehicle.cargo.box_lost.connect(_on_box_lost)
	vehicle.grapple.box_caught.connect(_load_box)
	horde.setup(track, vehicle)
	if parked:
		dispatcher.attach(vehicle.cargo)
	else:
		dispatcher.setup(track.settlements(), vehicle.cargo)
		_repair_bridges(false)
		checkpoint = route[0]
		last_stop = checkpoint.global_transform
		last_bend = 0.0
		next_point = 1
		time = 0.0
		started = false
		finished = false
		_set_carts()
	for cart in carts:
		cart.set_aside(garage.visible)
	if _waiting and not garage.visible: # машина готова: телега снова на сцепке
		_waiting.join(vehicle)
		_waiting = null
	ride.setup(vehicle, dispatcher.towns)
	_return_to_checkpoint()
	garage.show_vehicle(vehicle)

func _return_to_checkpoint() -> void:
	horde.release_all()
	vehicle.place(last_stop.origin, last_stop.basis)
	if vehicle.cart and not vehicle.cart.fit(last_bend):
		# За машиной стена: во дворе просторно только посередине.
		var town := dispatcher.town_at(last_stop.origin)
		if town:
			var at := town.global_position
			vehicle.place(Vector3(at.x, track.ground(at.x, at.z), at.z), last_stop.basis)
			vehicle.cart.fit(0.0)
	_clear_way()
	camera.target = vehicle
	_set_camera()
	camera.towing = vehicle.cart != null
	camera.snap()

func _set_camera() -> void:
	camera.aiming = vehicle.grapple.enabled
	camera.keep_off(vehicle.plan.reach + vehicle.plan.back)

func _physics_process(delta: float) -> void:
	var town := dispatcher.town_at(vehicle.global_position)
	if town:
		horde.guard(town.global_position, GUARD)
		if not garage.visible and vehicle.speed_kmh() <= STOP_SPEED:
			_note_stop()
			_repair_bridges(true)
	camera.towing = vehicle.cart != null
	ride.driving = not (garage.visible or finished or orders.visible or map.visible or cheats.visible)
	vehicle.grapple.idle = not ride.driving
	if not ride.driving:
		vehicle.throttle = 0.0
		vehicle.steer_input = 0.0
		vehicle.handbrake = true
		vehicle.grapple.winding = false
		_winch = false
		picking = 0.0
		_lift_cart(delta, false)
		return
	_winch = _winch and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	vehicle.grapple.winding = _winch
	vehicle.grapple.aim(camera.global_position, camera.aim_way())
	vehicle.throttle = _axis(KEY_W, KEY_UP, KEY_S, KEY_DOWN)
	started = started or vehicle.throttle != 0.0
	if started:
		time += delta
	dispatcher.tick(delta)
	vehicle.steer_input = _axis(KEY_D, KEY_RIGHT, KEY_A, KEY_LEFT)
	vehicle.handbrake = Input.is_physical_key_pressed(KEY_SPACE)
	_pick_up(delta, Input.is_physical_key_pressed(KEY_G))
	_lift_cart(delta, Input.is_physical_key_pressed(KEY_T))

func _process(_delta: float) -> void:
	if hud.visible:
		hud.pick_hint = _pick_hint()
		hud.cart_hint = _cart_hint()
		var warning := _bridge_hint()
		if warning and not hud.bridge_hint:
			Sound.play("ui/warning")
		hud.bridge_hint = warning
		hud.show_state(vehicle, time, next_checkpoint(), camera, horde)
		hud.show_aim(vehicle.grapple, ride.driving)
		if dispatcher.towns:
			hud.show_delivery(vehicle, dispatcher, camera, STOP_SPEED, orders.visible, career)

func _axis(plus: Key, plus_alt: Key, minus: Key, minus_alt: Key) -> float:
	return float(Input.is_physical_key_pressed(plus) or Input.is_physical_key_pressed(plus_alt)) \
		- float(Input.is_physical_key_pressed(minus) or Input.is_physical_key_pressed(minus_alt))

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo:
		return
	if event.physical_keycode in CHEAT_KEYS and (OS.is_debug_build() or OS.has_feature("web")):
		toggle_cheats()
		return
	if cheats.visible:
		if event.physical_keycode == KEY_ESCAPE:
			cheats.close()
		return
	var preset: int = event.physical_keycode - KEY_1 # 1-9: готовые сборки
	if garage.visible:
		if preset in range(BUILDS.size()):
			garage.choose_preset(BUILDS[preset])
		elif event.physical_keycode == KEY_TAB:
			_leave_garage()
		return
	if map.visible:
		if event.physical_keycode in [KEY_M, KEY_ESCAPE]:
			toggle_map()
		return
	if event.physical_keycode == KEY_M:
		toggle_map()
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
		KEY_T: _use_cart()
		KEY_R:
			if not finished:
				Sound.play("route/respawn")
				_return_to_checkpoint()
