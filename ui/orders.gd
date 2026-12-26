class_name OrdersPanel
extends CanvasLayer
## Окно посёлка: сдать привезённое, взять новое. Машина в это время стоит на ручнике.

signal closed
signal garage_pressed

@onready var _title: Label = %Title
@onready var _bed: Label = %Bed
@onready var _deliver: Button = %Deliver
@onready var _offers: VBoxContainer = %Offers
@onready var _active_title: Label = %ActiveTitle
@onready var _active: VBoxContainer = %Active
@onready var _score: Label = %Score
@onready var _money: Label = %Money

var _dispatcher: Dispatcher
var _town: Settlement
var _career: Career

func _ready() -> void:
	%Close.pressed.connect(close)
	_deliver.pressed.connect(deliver)
	%ToGarage.pressed.connect(func(): garage_pressed.emit())

func open(dispatcher: Dispatcher, town: Settlement, career: Career) -> void:
	_career = career
	_dispatcher = dispatcher
	_town = town
	dispatcher.visit(town)
	_title.text = town.title
	_title.add_theme_color_override("font_color", town.color.lightened(0.3))
	_refresh()
	show()

func close() -> void:
	Sound.play("delivery/orders_close")
	hide()
	closed.emit()

func deliver() -> void:
	if _dispatcher.for_town(_town).is_empty():
		return
	Sound.play("cargo/unload")
	Sound.play("delivery/pay")
	_dispatcher.deliver(_town)
	_refresh()

func _take(order: Order) -> void:
	Sound.play("delivery/order_take")
	Sound.play("cargo/load")
	_dispatcher.take(order)
	_refresh()

func _refresh() -> void:
	var free := _dispatcher.free_places()
	_bed.text = "Кузов: свободно мест %d из %d" % [free, _dispatcher.places()]
	_money.text = "Жетоны: %d\n%s" % [_career.money, _career.goal()]
	var arrived := _dispatcher.for_town(_town)
	_deliver.disabled = arrived.is_empty()
	_deliver.text = "Сюда пока ничего не везёте" if arrived.is_empty() else \
		"Сдать за %s (F): %s" % [Career.amount(arrived.reduce(func(sum, o): return sum + o.pay(o.left), 0)),
			", ".join(arrived.map(func(o): return "%s %s" % [o.goods.to_lower(), _boxes(o)]))]
	_clear(_offers)
	for order: Order in _dispatcher.offers(_town):
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 36
		button.text = "%s: %s ×%d, %d м, %s" % [order.to.title, order.goods.to_lower(), order.boxes, roundi(order.distance()), Career.amount(order.pay(order.boxes))]
		button.disabled = not _dispatcher.can_take(order)
		if button.disabled:
			button.text += " (не влезет)"
		button.pressed.connect(_take.bind(order))
		_offers.add_child(_row(order.to.color, button))
	_clear(_active)
	_active_title.visible = not _dispatcher.active.is_empty()
	for order in _dispatcher.active:
		var label := Label.new()
		label.text = "%s: %s %s, %s" % [order.to.title, order.goods.to_lower(), _boxes(order), Career.amount(order.pay(order.left))]
		_active.add_child(_row(order.to.color, label))
	_score.text = _dispatcher.summary()

## «×3» или «2 из 3», если часть потеряна.
func _boxes(order: Order) -> String:
	return "×%d" % order.boxes if order.left == order.boxes else "%d из %d" % [order.left, order.boxes]

## Строка с меткой цвета посёлка: такие же полосы на ящиках.
func _row(color: Color, content: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var mark := ColorRect.new()
	mark.color = color
	mark.custom_minimum_size = Vector2(10, 22)
	row.add_child(mark)
	row.add_child(content)
	return row

func _clear(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
