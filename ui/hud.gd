class_name Hud
extends CanvasLayer

@onready var _build: Label = %Build
@onready var _drive: Label = %Drive
@onready var _cargo: Label = %Cargo
@onready var _fps: Label = %Fps
@onready var _guide: Control = %Guide
@onready var _arrow: Polygon2D = %Arrow
@onready var _distance: Label = %Distance
@onready var _orders: Label = %Orders
@onready var _prompt: Label = %Prompt
@onready var _keys: Label = %Keys

const Crosshair := preload("res://ui/crosshair.gd")
const NOTICE_TIME := 4.0
const HURRY := 15.0          # с до конца срока: часы краснеют
const CALM := Color("ffc266")
const LATE := Color("ff6a4d")
const KEYS := "WASD или стрелки: езда · Пробел: ручник · %s · M: карта\nR: %s · Backspace: заново · %s"
var pick_hint := ""          # про упавшие ящики рядом, пишет main.gd
var cart_hint := ""          # про телегу рядом или на сцепке, пишет main.gd
var bridge_hint := ""        # про мост впереди, который машину не держит, пишет main.gd
var _notice := ""
var _crosshair := Crosshair.new()
var _notice_until := 0

func _ready() -> void:
	$Root.add_child(_crosshair)
	$Root.move_child(_crosshair, 0)

## Прицел крюка. Пока крюк держится, целиться нечем.
func show_aim(grapple: Node3D, driving: bool) -> void:
	_crosshair.visible = driving and grapple.can_shoot()
	_crosshair.gap = grapple.gap()
	_crosshair.word = grapple.prey()

func show_state(vehicle: Vehicle, time: float, target: Checkpoint, camera: Camera3D, horde: Horde) -> void:
	var build := vehicle.build
	_build.text = "%s: %s\nМасса с %s %d кг, центр масс %.2f м над землёй" % [
		build.title + (" + " + build.plough.title.to_lower() if build.plough else ""), build.character,
		"телегой" if vehicle.cart else "грузом", roundi(vehicle.train_mass()),
		vehicle.rest_height(vehicle.loaded_center())]
	_build.text = _build.text.replace(".", ",")
	_drive.text = "%d км/ч" % roundi(vehicle.speed_kmh())
	_cargo.text = "Ящики %d из %d\n%02d:%04.1f\n%s" % [
		vehicle.cargo.count(), vehicle.cargo.capacity, int(time) / 60, fmod(time, 60.0), vehicle.surface_name()]
	_orders.hide()
	_prompt.text = _hint(vehicle, "к последним флажкам")
	_prompt.visible = _prompt.text != ""
	_keys.text = KEYS % [_mouse(vehicle), "на колёса у последних флажков", "1–9: машина · Tab: гараж"]
	if vehicle.cargo.count() == 0 and not vehicle.cargo.strapped:
		_cargo.text = "Груз потерян. Подберите ящики или Backspace: заново\n" + _cargo.text
	if vehicle.health < vehicle.build.frame.body.health or horde.killed > 0 or not horde.zombies.is_empty():
		_cargo.text = "Прочность %d\nЗомби сбито: %d\n" % [ceili(vehicle.health), horde.killed] + _cargo.text
		if horde.carried.size() > 0:
			_cargo.text = ("В ковше: %d. Раздавите о скалу\n" if build.plough.kind == PloughData.Kind.SCOOP
				else "На шипах: %d. Сбросьте быстрым задним ходом\n") % horde.carried.size() + _cargo.text
		if horde.hanging() > 0:
			_cargo.text = "Висят: %d. Стряхните резким поворотом\n" % horde.hanging() + _cargo.text
	_guide.visible = target != null
	if target:
		_point_to(target, "Финиш" if target.finish else "Точка", vehicle, camera)
	_fps.text = "%d кадров/с" % Engine.get_frames_per_second()

## Доставка: список заказов, стрелка на выбранный посёлок, подсказка во дворе.
func show_delivery(vehicle: Vehicle, dispatcher: Dispatcher, camera: Camera3D, stop_speed: float, trading: bool, career: Career) -> void:
	var lines: Array[String] = ["Жетоны: %d" % career.money]
	for order in dispatcher.active:
		if order.is_cart():
			lines.append("%s: %s, %s, %s" % [order.to.title, order.goods.to_lower(), _cart_place(order.cart_body, vehicle), Career.amount(order.pay(0))])
			continue
		lines.append("%s: %s, %d из %d, %s" % [order.to.title, order.goods.to_lower(), order.left, order.boxes, Career.amount(order.pay(order.left))])
		if order.urgent():
			lines[-1] += " · %s%s" % ["" if order.rest() > 0.0 else "−", Order.clock(absf(order.rest()))]
	if dispatcher.destinations().size() > 1:
		lines.append("Q: стрелка на другой посёлок")
	lines.append(dispatcher.summary())
	_orders.text = "\n".join(lines)
	_orders.show()
	_guide.visible = dispatcher.target != null
	if dispatcher.target:
		_point_to(dispatcher.target, dispatcher.target.title, vehicle, camera)
		var rush := dispatcher.for_town(dispatcher.target).filter(func(order): return order.urgent())
		if rush:
			rush.sort_custom(func(a, b): return a.rest() < b.rest())
			_distance.text += "\n" + rush[0].hurry()
			_distance.modulate = CALM if rush[0].rest() > HURRY else LATE
	var town := dispatcher.town_at(vehicle.global_position)
	_keys.text = KEYS % [_mouse(vehicle), "в последний посёлок", "Tab: гараж" if town else "Tab: гараж в Кордоне, заказы сбросятся"]
	var text := _hint(vehicle, "в посёлок")
	if Time.get_ticks_msec() < _notice_until:
		text = _notice
	elif town and not vehicle.is_lying():
		text += "\n" if text else ""
		text += "E: заказы, %s" % town.title if vehicle.speed_kmh() <= stop_speed else "Остановитесь, чтобы открыть заказы"
	_prompt.text = text
	_prompt.visible = text != "" and not trading

## Где телега из заказа: «на сцепке», «стоит сзади в 10 м», «лежит справа в 40 м».
func _cart_place(cart: Node3D, vehicle: Vehicle) -> String:
	if not is_instance_valid(cart) or cart == vehicle.cart:
		return "на сцепке"
	var way := vehicle.to_local(cart.global_position)
	var side := ("справа" if way.x > 0.0 else "слева") if absf(way.x) > absf(way.z) else ("сзади" if way.z > 0.0 else "впереди")
	return "%s %s в %d м" % ["лежит" if cart.is_down() else "стоит", side, roundi(way.length())]

func _mouse(vehicle: Vehicle) -> String:
	return "Левая кнопка мыши: крюк" if vehicle.grapple.enabled else "Мышь: осмотреться"

## home - куда вернёт R.
func _hint(vehicle: Vehicle, home: String) -> String:
	if not vehicle.is_lying():
		var way_out := _hook_hint(vehicle) if vehicle.grapple.holding() else _stuck_hint(vehicle, home)
		return "\n".join([bridge_hint, way_out, pick_hint, cart_hint].filter(func(line): return line != ""))
	return "Машина упала. Заново нажмите и держите руль %s и газ (%s + W)" % (["вправо", "D"] if vehicle.righting_side() > 0.0 else ["влево", "A"])

func _hook_hint(vehicle: Vehicle) -> String:
	if not vehicle.grapple.holds_box():
		return "Держите левую кнопку мыши: тянуть · Правая: отцепить"
	var full := vehicle.cargo.count() >= vehicle.cargo.capacity
	return ("Ящик едет к машине, но места в кузове нет" if full else "Ящик едет в кузов") + " · Правая кнопка мыши: отцепить"

func _stuck_hint(vehicle: Vehicle, home: String) -> String:
	if not vehicle.is_stuck():
		return ""
	var out: String = {-1: "S - назад по своей колее, ", 1: "W - вперёд по своей колее, "}.get(vehicle.way_out(), "")
	if not vehicle.grapple.enabled:
		return "Завязли. %sR - %s" % [out, home]
	return "Завязли. %s и левая кнопка - крюк, R - %s" % [out + "мышь" if out else "Мышь", home]

## Показать сообщение на несколько секунд.
func notice(text: String) -> void:
	_notice = text
	_notice_until = Time.get_ticks_msec() + int(NOTICE_TIME * 1000.0)

func _point_to(target: Node3D, title: String, vehicle: Vehicle, camera: Camera3D) -> void:
	var way := target.global_position - vehicle.global_position
	var ahead := -camera.global_basis.z
	_arrow.rotation = Vector2(ahead.x, ahead.z).angle_to(Vector2(way.x, way.z))
	_distance.modulate = Color.WHITE
	_distance.text = "%s %d м" % [title, roundi(Vector2(way.x, way.z).length())]
