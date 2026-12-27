class_name Dispatcher
extends RefCounted
## Менеджер заказов: доски посёлков, взятые заказы, счёт сданного. Ящики заказа едут в кузове.

signal paid(amount: int)     # за каждый сданный заказ
signal expired(order: Order) # срок срочного вышел

const GOODS := ["Вода", "Запчасти", "Лекарства", "Топливо", "Инструменты", "Консервы", "Почта", "Семена", "Батареи", "Ткань"]
const BOARD := 6             # заказов на доске посёлка
const BOXES := Vector2i(1, 5) # ящиков в обычном заказе
const BIG := 2               # крупных заказов на доске: под пикап, автобус и БТР
const BIG_BOXES := Vector2i(6, 10)
const RUSH := 1              # срочных на доске: под джип, багги и маслкар
const RUSH_BOXES := Vector2i(1, 3)
const RUSH_GOODS := ["Лекарства", "Сыворотка", "Почта", "Батареи"]
const SLACK := 1.2           # срок во столько раз больше, чем едет быстрый курьер

var net: RoadNet             # дороги карты; без них срочных заказов нет
var towns: Array[Settlement] = []
var active: Array[Order] = []
var target: Settlement       # куда показывает стрелка
var delivered := 0           # сдано заказов
var delivered_boxes := 0
var lost_orders := 0
var earned := 0              # жетонов за заезд
var _scattered: Array[Order] = [] # все ящики выпали; подобрать хоть один - заказ вернётся
var _boards := {}            # посёлок -> Array[Order]
var _last_town: Settlement
var _cargo: Cargo
var _random := RandomNumberGenerator.new()

## Новый заезд: свежие доски, пустой кузов.
func setup(settlements: Array[Settlement], cargo: Cargo) -> void:
	towns = settlements
	_cargo = cargo
	active.clear()
	_scattered.clear()
	_boards.clear()
	target = null
	_last_town = null
	delivered = 0
	delivered_boxes = 0
	lost_orders = 0
	earned = 0
	for town in towns:
		_fill_board(town)

## Машину сменили в гараже посёлка: взятые заказы переезжают в новый кузов.
## Что не влезло, остаётся в order.left: уехать с тесным кузовом гараж не даст.
func attach(cargo: Cargo) -> void:
	_cargo = cargo
	_scattered.clear() # упавшие ящики остались от прежней машины
	for order in active:
		_cargo.load_boxes(mini(order.left, free_places()), order)

## Сколько ящиков взято и не потеряно.
func aboard() -> int:
	return active.reduce(func(sum, order): return sum + order.left, 0)

## Посёлок, во дворе которого стоит машина, или null.
func town_at(point: Vector3) -> Settlement:
	for town in towns:
		if town.has_point(point):
			return town
	return null

## Приехали: если прошлая остановка была в другом посёлке, разобранные заказы сменились новыми.
func visit(town: Settlement) -> void:
	if town != _last_town:
		_last_town = town
		_fill_board(town)

func offers(town: Settlement) -> Array:
	return _boards[town]

func free_places() -> int:
	return _cargo.capacity - _cargo.count()

func places() -> int:
	return _cargo.capacity

func can_take(order: Order) -> bool:
	return order.boxes <= free_places()

func take(order: Order) -> void:
	if not can_take(order) or not _boards[order.from].has(order):
		return
	_boards[order.from].erase(order)
	active.append(order)
	order.left = order.boxes
	_cargo.load_boxes(order.boxes, order)
	if not target or order.urgent():
		target = order.to

## Время в дороге: пока открыто окно или гараж, срок не идёт.
func tick(delta: float) -> void:
	for order in active:
		var before := order.rest()
		order.spent += delta
		if order.urgent() and before > 0.0 and order.rest() <= 0.0:
			expired.emit(order)
	for order in _scattered: # пока ящики лежат на дороге, срок не ждёт
		order.spent += delta

func for_town(town: Settlement) -> Array[Order]:
	return active.filter(func(order): return order.to == town)

## Сдать всё, что адресовано этому посёлку. Возвращает число сданных ящиков.
func deliver(town: Settlement) -> int:
	var sum := 0
	for order in for_town(town):
		var whole := _cargo.unload(order)
		sum += whole
		active.erase(order)
		order.closed = true
		delivered += 1
		earned += order.pay(whole)
		paid.emit(order.pay(whole))
	delivered_boxes += sum
	_retarget()
	return sum

## Ящик выпал. Возвращает заказ, если в нём не осталось ни одного ящика: он потерян, пока ящики не подберут.
func on_box_lost(box: RigidBody3D) -> Order:
	var order := _cargo.order_of(box)
	if not order or not active.has(order):
		return null
	order.left -= 1
	if order.left > 0:
		return null
	active.erase(order)
	_scattered.append(order)
	lost_orders += 1
	_retarget()
	return order

## Ящик подобран. Возвращает заказ, если он считался потерянным и теперь снова в силе.
func on_box_picked(box: RigidBody3D) -> Order:
	var order := _cargo.order_of(box)
	if not order:
		return null
	order.left += 1
	if not _scattered.has(order):
		return null
	_scattered.erase(order)
	active.append(order)
	lost_orders -= 1
	_retarget()
	return order

## Куда надо заехать, без повторов.
func destinations() -> Array[Settlement]:
	return towns.filter(func(town): return not for_town(town).is_empty())

## Стрелка на следующий посёлок из заказов.
func next_target() -> void:
	var list := destinations()
	target = list[(list.find(target) + 1) % list.size()] if list else null

func summary() -> String:
	return "Сдано заказов: %d, ящиков: %d, заработано %s" % [delivered, delivered_boxes, Career.amount(earned)]

func _retarget() -> void:
	if not destinations().has(target):
		target = null
		next_target()

## Пустые места на доске занимают новые заказы, сначала в те посёлки, куда ещё ничего нет.
func _fill_board(town: Settlement) -> void:
	var board: Array = _boards.get_or_add(town, [])
	while board.size() < BOARD:
		var others := towns.filter(func(other): return other != town)
		if others.is_empty():
			return
		var fresh := others.filter(func(other): return not board.any(func(order): return order.to == other))
		var choice := fresh if fresh else others
		var rush: bool = net != null and board.filter(func(other): return other.urgent()).size() < RUSH
		var big: bool = not rush and board.filter(func(other): return other.boxes > BOXES.y).size() < BIG and board.size() >= BOARD - BIG
		var goods := RUSH_GOODS if rush else GOODS
		var size := RUSH_BOXES if rush else BIG_BOXES if big else BOXES
		var order := Order.new()
		order.goods = goods[_random.randi() % goods.size()]
		order.boxes = _random.randi_range(size.x, size.y)
		order.from = town
		order.to = choice[_random.randi() % choice.size()]
		if rush:
			order.limit = snappedf(net.par(order.from, order.to) * SLACK, 5.0)
			board.push_front(order)
		else:
			board.append(order)
