class_name OrdersPanel
extends CanvasLayer
## Окно посёлка: сдать привезённое, взять новое. Машина в это время стоит на ручнике.

signal closed
signal garage_pressed
signal map_pressed

@onready var _title: Label = %Title
@onready var _bed: Label = %Bed
@onready var _deliver: Button = %Deliver
@onready var _offers: VBoxContainer = %Offers
@onready var _active_title: Label = %ActiveTitle
@onready var _active: VBoxContainer = %Active
@onready var _score: Label = %Score
@onready var _money: Label = %Money

const RUSH := Color("ff9d3c")
const CartIcon := preload("res://ui/cart_icon.gd")

var _dispatcher: Dispatcher
var _town: Settlement
var _career: Career

func _ready() -> void:
	%Close.pressed.connect(close)
	_deliver.pressed.connect(deliver)
	%ToGarage.pressed.connect(func(): garage_pressed.emit())

	%ToMap.pressed.connect(func(): map_pressed.emit())

func open(dispatcher: Dispatcher, town: Settlement, career: Career) -> void:
	_career = career
	_dispatcher = dispatcher
	_town = town
	dispatcher.visit(town)
	_title.text = town.title
	_title.add_theme_color_override("font_color", town.color.lightened(0.3))
	refresh()
	show()

func close() -> void:
	Sound.play("delivery/orders_close")
	hide()
	closed.emit()

func deliver() -> void:
	if _dispatcher.ready_for(_town).is_empty():
		return
	Sound.play("cargo/unload")
	Sound.play("delivery/pay")
	_dispatcher.deliver(_town)
	refresh()

func _take(order: Order) -> void:
	Sound.play("delivery/order_take")
	if not order.is_cart(): # телега уже стоит во дворе
		Sound.play("cargo/load")
	_dispatcher.take(order)
	refresh()

func _refuse(order: Order) -> void:
	Sound.play("ui/back")
	_dispatcher.refuse(order)
	refresh()

func refresh() -> void:
	var free := _dispatcher.free_places()
	_bed.text = "Кузов: свободно мест %d из %d" % [free, _dispatcher.places()]
	_money.text = "Жетоны: %d\n%s" % [_career.money, _career.goal()]
	var arrived := _dispatcher.ready_for(_town)
	var late := _dispatcher.for_town(_town).filter(func(o): return o.is_cart() and not o in arrived)
	_deliver.disabled = arrived.is_empty()
	_deliver.text = "Сюда пока ничего не везёте" if arrived.is_empty() else \
		"Сдать за %s (F): %s" % [Career.amount(arrived.reduce(func(sum, o): return sum + o.pay(o.left), 0)),
			", ".join(arrived.map(_what))]
	if late:
		var why := "Телега лежит: подъезжайте и держите T" if late[0].cart_body.is_down() else "Телега ещё не во дворе"
		_deliver.text = why if arrived.is_empty() else _deliver.text + "\n" + why
	_clear(_offers)
	for order: Order in _dispatcher.offers(_town):
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 36
		button.text = "%s: %s, %d м, %s" % [order.to.title, _offer(order), roundi(order.distance()), Career.amount(order.pay(order.boxes))]
		if order.urgent():
			button.text = "Срочно за %s · %s" % [Order.clock(order.limit), button.text]
			for state in ["font_color", "font_hover_color", "font_pressed_color"]:
				button.add_theme_color_override(state, RUSH)
		if order.hardship() > 0.0:
			button.text += ", трудный подъезд +%d%%" % roundi(order.hardship() * 100.0)
		button.tooltip_text = order.to.approach
		if order.urgent():
			button.tooltip_text += "\nПосле срока премия тает и за %d с пропадает.\nЧасы идут только в дороге." % Order.LATE
		if order.is_cart():
			var angle := _dispatcher.climb_with(order)
			if angle < Master.STEEP:
				button.text += ", подъём до %d°" % angle
			button.tooltip_text += "\nТелега стоит во дворе: подъезжайте к ней задом, остановитесь, T.\nМеста в кузове не занимает. С ней эта машина берёт с места %s°.\nУпадёт по дороге - заплатят %d%%." % [
				angle if angle < 40 else "40", roundi(Order.DAMAGED * 100.0)]
		button.disabled = not _dispatcher.can_take(order)
		if button.disabled:
			button.text += " (одна уже взята)" if order.is_cart() else " (не влезет)"
		button.pressed.connect(_take.bind(order))
		_offers.add_child(_row(order, button))
	_clear(_active)
	_active_title.visible = not _dispatcher.active.is_empty()
	for order in _dispatcher.active:
		var label := Label.new()
		label.text = "%s: %s, %s" % [order.to.title, _what(order), Career.amount(order.pay(order.left))]
		if order.urgent():
			label.text += ", " + order.hurry()
			label.add_theme_color_override("font_color", RUSH)
		var row := _row(order, label)
		if order.is_cart():
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var button := Button.new()
			button.focus_mode = Control.FOCUS_NONE
			button.text = "Отказаться от телеги"
			button.tooltip_text = "Заказ пропадёт, штрафа нет. Телегу заберут, где бы она ни стояла."
			button.pressed.connect(_refuse.bind(order))
			row.add_child(button)
		_active.add_child(row)
	_score.text = _dispatcher.summary()

## На доске: «вода ×3» или «тяжёлая телега 500 кг».
func _offer(order: Order) -> String:
	return order.goods.to_lower() + (" %d кг" % roundi(order.cart_mass()) if order.is_cart() else " ×%d" % order.boxes)

## Взятое: «вода 2 из 3» или «тяжёлая телега».
func _what(order: Order) -> String:
	return order.goods.to_lower() + ((", падала" if order.fell else "") if order.is_cart() else " " + _boxes(order))

## «×3» или «2 из 3», если часть потеряна.
func _boxes(order: Order) -> String:
	return "×%d" % order.boxes if order.left == order.boxes else "%d из %d" % [order.left, order.boxes]

## Строка с меткой цвета посёлка: такие же полосы на ящиках. У телеги рядом её значок.
func _row(order: Order, content: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var mark := ColorRect.new()
	mark.color = order.to.color
	mark.custom_minimum_size = Vector2(10, 22)
	row.add_child(mark)
	if order.is_cart():
		row.add_child(CartIcon.new(order.to.color.lightened(0.45)))
	row.add_child(content)
	return row

func _clear(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
