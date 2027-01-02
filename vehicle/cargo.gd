class_name Cargo
extends Node3D
## Ящики - отдельные тела в кузове, стоят ярусами. Ящик потерян, когда покинул зону кузова; его можно подобрать.
## Привязанный груз (доставка) держат ремни: их силы хватает на разгон, поворот и кочки, но не на удар.

signal box_lost(box: RigidBody3D)

const BOX := preload("res://vehicle/cargo_box.tscn")
const BOX_SIZE := 0.45
const BOX_HEIGHT := 0.34
const LOST_DELAY := 0.4      # с, чтобы подпрыгнувший ящик не считался потерянным

const STRAP_ACCEL := 30.0    # м/с², сильнее ремень ящик не удержит
const STRAP_REACH := 0.25    # м, сдвинулся дальше - ремень соскочил
const STRAP_DAMPING := 0.3   # какую долю разницы скоростей ремень гасит за шаг
const STRAP_PULL := 0.1      # какую долю сдвига возвращает за шаг
const TIPPED := 0.2          # вертикаль машины: лежит на боку, ремни не держат

var boxes: Array[RigidBody3D] = [] # снизу вверх; потерянные остаются в списке
var capacity := 4
var strapped := false        # доставка: ящики ставятся на ремни
var _held := {}              # ящик на ремне -> номер места
var _orders := {}            # ящик -> заказ
var _outside := {}           # ящик -> сколько секунд он вне зоны
var _lost := {}
var _zone: Area3D
var _vehicle: RigidBody3D
var _plan: Blueprint         # где стоит каждый ящик

func setup(vehicle: RigidBody3D, plan: Blueprint, places: int, on_straps: bool) -> void:
	_vehicle = vehicle
	_plan = plan
	capacity = places
	strapped = on_straps
	_zone = Area3D.new()
	_zone.collision_layer = 0
	_zone.collision_mask = 4
	var tall := maxf(1.1, minf(ceilf(float(places) / plan.bay.tier()), plan.bay.grid.z) * BOX_HEIGHT + 0.4)
	var bed := plan.bay.size()
	Look.collider(_zone, Vector3(bed.x + 0.2, tall, bed.y + 0.2), Vector3(0, plan.bed + tall / 2.0 - 0.05, plan.bed_z))
	if plan.bay.rack: # решётка над кабиной
		bed = plan.bay.rack_size()
		Look.collider(_zone, Vector3(bed.x + 0.2, 1.1, bed.y + 0.2), Vector3(0, plan.rack + 0.5, plan.rack_at))
	vehicle.add_child(_zone)

## Положить ящики. Заказ нужен доставке: по нему ящики красятся и сдаются.
func load_boxes(amount: int, order: Order = null) -> void:
	for i in amount:
		var box: RigidBody3D = BOX.instantiate()
		if order:
			_orders[box] = order
			(box.get_node("Strap") as MeshInstance3D).material_override = Look.flat(order.to.color)
		boxes.append(box)
		_outside[box] = 0.0
		add_child(box)
	place()

## Выгрузить уцелевшие ящики заказа. Возвращает их число.
func unload(order: Order) -> int:
	var amount := 0
	for box: RigidBody3D in boxes.duplicate():
		if _orders.get(box) == order and not _lost.has(box):
			boxes.erase(box)
			_held.erase(box)
			_orders.erase(box)
			_outside.erase(box)
			box.queue_free()
			amount += 1
	place()
	return amount

func count() -> int:
	return boxes.size() - _lost.size()

## Сколько ящиков заказа ещё в кузове.
func count_of(order: Order) -> int:
	return boxes.filter(func(box): return _orders.get(box) == order and not _lost.has(box)).size()

func order_of(box: RigidBody3D) -> Order:
	return _orders.get(box)

## Сколько ящиков держат ремни.
func held() -> int:
	return _held.size()

## Какой подъём машина с этим грузом возьмёт с места, если тащит за собой ещё столько кг.
func climb(towed: float) -> int:
	return Master.new(_plan, count()).climb(towed)

func load_mass() -> float:
	var sum := 0.0
	for box in boxes:
		if not _lost.has(box):
			sum += box.mass
	return sum

func is_lost(box: RigidBody3D) -> bool:
	return _lost.has(box)

## Ящики на земле. Ящики уже сданного заказа никому не нужны.
func fallen() -> Array[RigidBody3D]:
	return boxes.filter(func(box): return _lost.has(box) and not (_orders.has(box) and _orders[box].closed))

## Вернуть упавший ящик в кузов. Остальные при этом укладываются и привязываются заново.
func pick_up(box: RigidBody3D) -> void:
	_lost.erase(box)
	box.can_sleep = false
	box.sleeping = false
	place()

## Поставить оставшиеся ящики на свои места в кузове.
func place() -> void:
	_held.clear()
	var free := 0
	for i in boxes.size():
		var box := boxes[i]
		if _lost.has(box):
			continue
		# Привязанный груз укладывается заново без дыр, иначе верхним ящикам не на чем стоять.
		var index := free if strapped else i
		free += 1
		box.global_transform = _vehicle.global_transform * Transform3D(Basis.IDENTITY, _plan.slot(index))
		box.linear_velocity = _vehicle.linear_velocity
		box.angular_velocity = Vector3.ZERO
		box.reset_physics_interpolation()
		_outside[box] = 0.0
		if strapped:
			_held[box] = index

## Дотянуться ли до груза с одного раза: в окна салона и на крышу - только со второго.
func hard_to_reach() -> bool:
	return _plan.bay.windows or (_plan.bay.rack != Vector2i.ZERO and boxes.all(func(box):
		return _lost.has(box) or _plan.on_rack(_vehicle.to_local(box.global_position))))

## Выкинуть ближайший к точке ящик в её сторону. false - в кузове пусто.
func throw_out(from: Vector3, out: Vector3) -> bool:
	var best: RigidBody3D
	var best_cost := INF
	for box in boxes:
		if _lost.has(box) or _outside[box] > 0.0:
			continue
		# Верхний ярус раньше нижнего: из-под другого ящика не вытащить. За ящиком на крыше тянутся в последнюю очередь.
		var place := _vehicle.to_local(box.global_position)
		var cost := box.global_position.distance_to(from) + (1000.0 if _plan.on_rack(place) else -place.y * 20.0)
		if cost < best_cost:
			best = box
			best_cost = cost
	if not best:
		return count() > 0 # последний ещё в воздухе
	_held.erase(best)
	# В основном наружу: зомби у кабины иначе бросал бы ящик в её заднюю стенку.
	var way := from - best.global_position
	way = (out + way.slide(_vehicle.global_basis.y).normalized() * 0.3).normalized()
	# Сначала поднять над бортом: сквозь него ящик не пройдёт.
	best.global_position += _vehicle.global_basis.y * 0.3
	best.linear_velocity = _vehicle.linear_velocity + way * 3.0 + _vehicle.global_basis.y * 3.5
	return true

func _physics_process(delta: float) -> void:
	_strap(delta)
	for box in boxes:
		if _lost.has(box):
			continue
		_outside[box] = 0.0 if _zone.overlaps_body(box) else _outside[box] + delta
		if _outside[box] > LOST_DELAY:
			_lost[box] = true
			_held.erase(box)
			box.can_sleep = true
			box_lost.emit(box)

## Ремни тянут каждый ящик к его месту с ограниченной силой, машина получает такую же силу в ответ.
func _strap(delta: float) -> void:
	if _held.is_empty():
		return
	var base := _vehicle.global_transform
	var center := base * _vehicle.center_of_mass
	var filled := {} # места, на которых ящик ещё стоит
	for box in boxes: # снизу вверх, поэтому опора проверена раньше
		if not _held.has(box):
			continue
		var index: int = _held[box]
		var at := base * _plan.slot(index)
		var shift := at - box.global_position
		var below := _plan.below(index)
		if shift.length() > STRAP_REACH or base.basis.y.y < TIPPED or (below >= 0 and not filled.has(below)):
			_held.erase(box)
			continue
		filled[index] = true
		# Вверх ремень не тянет: вес держат пол и нижний ящик.
		shift -= base.basis.y * maxf(shift.dot(base.basis.y), 0.0)
		var wanted := _vehicle.linear_velocity + _vehicle.angular_velocity.cross(at - center)
		var change := (wanted - box.linear_velocity) * STRAP_DAMPING + shift * STRAP_PULL / delta
		change = change.limit_length(STRAP_ACCEL * delta)
		box.apply_central_impulse(change * box.mass)
		_vehicle.apply_impulse(-change * box.mass, box.global_position - base.origin)
		var turn := (base.basis * box.global_basis.inverse()).get_rotation_quaternion()
		var twist := turn.get_axis() * wrapf(turn.get_angle(), -PI, PI) if absf(turn.w) < 0.99999 else Vector3.ZERO
		box.angular_velocity = box.angular_velocity.lerp(_vehicle.angular_velocity + twist * 6.0, STRAP_DAMPING)
