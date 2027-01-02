class_name Horde
extends Node3D
## Все зомби заезда: расставляет группы, раздаёт места на машине, ведёт счёт.

const DATA := preload("res://data/zombies/dry.tres")
const CRUSH_SPEED := 2.5     # м/с, с такого удара о скалу ковш давит
const ROOM := 3.5            # м, ближе к скалам и обломкам не ставить

var track: Track
var vehicle: Vehicle
var zombies: Array[Zombie] = []
var carts: Array = []        # телеги на карте, cart.gd: тот же список, что у main.gd
var killed := 0
var hull := AABB()           # габарит машины с колёсами в её координатах
var slots: Array = []        # [место у борта, наружу] в координатах машины
var carried: Array[Zombie] = [] # в ковше или на шипах
var front := 0.0             # z, впереди которого начинается навеска
var _ram_speed := 0.0        # недавняя скорость вперёд: в момент удара о скалу она уже погашена
var _taken := {}             # номер места -> зомби

func clear() -> void:
	for zombie in zombies:
		zombie.queue_free()
	zombies.clear()
	_taken.clear()
	carried.clear()
	_ram_speed = 0.0
	killed = 0

func setup(new_track: Track, new_vehicle: Vehicle) -> void:
	clear()
	track = new_track
	vehicle = new_vehicle
	vehicle.grapple.horde = self
	hull = vehicle.hull()
	front = hull.position.z + (vehicle.build.plough.depth if vehicle.build.plough else -INF)
	_make_slots()

## Расставить группы карты. Зерно постоянное: в каждом заезде всё на тех же местах.
func populate() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 21
	var solid := track.find_children("*", "StaticBody3D", true, false).filter(func(n): return n is Rock or n is Debris)
	for group: ZombieGroup in track.find_children("*", "ZombieGroup"):
		var placed: Array[Vector3] = []
		for attempt in group.count * 12:
			if placed.size() == group.count:
				break
			var shift := Vector2.from_angle(random.randf_range(-PI, PI)) * sqrt(random.randf()) * group.radius
			var at := group.global_position + Vector3(shift.x, 0, shift.y)
			var near := func(p: Vector3, gap: float) -> bool: return Vector2(p.x - at.x, p.z - at.z).length() < gap
			if placed.any(func(p): return near.call(p, 1.2)) or solid.any(func(n): return near.call(n.global_position, ROOM)):
				continue
			placed.append(at)
			add(at, random.randf_range(-PI, PI))

func add(at: Vector3, yaw: float) -> Zombie:
	var zombie := Zombie.new()
	zombie.setup(self, DATA, zombies.size())
	add_child(zombie)
	zombie.position = Vector3(at.x, track.ground(at.x, at.z), at.z)
	zombie.rotation.y = yaw
	zombie.reset_physics_interpolation()
	zombies.append(zombie)
	return zombie

func _physics_process(delta: float) -> void:
	if not is_instance_valid(vehicle) or zombies.is_empty():
		return
	_crush(delta)
	for zombie in zombies:
		zombie.tick(delta)
	for i in range(zombies.size() - 1, -1, -1):
		if zombies[i].crumbled:
			zombies[i].queue_free()
			zombies.remove_at(i)

## Заметивший будит соседей.
func wake_around(source: Zombie) -> void:
	for zombie in zombies:
		if zombie.state == Zombie.State.STAND and zombie.position.distance_to(source.position) < source.data.wake_radius:
			zombie.notice()

## Охрана посёлка убивает всех, кого привезли или привели к нему.
func guard(at: Vector3, reach: float) -> void:
	for zombie in zombies:
		if zombie.state != Zombie.State.DEAD and zombie.global_position.distance_to(at) < reach:
			Sound.at("delivery/guard_shot", zombie)
			zombie.die(Vector3.UP * 2.0)

## Чит: убить всех на карте.
func kill_all() -> void:
	for zombie in zombies:
		if zombie.state != Zombie.State.DEAD:
			zombie.die(Vector3.UP * 2.0)

func hanging() -> int:
	return _taken.size()

## Ближайшее свободное место у борта или -1.
func take_slot(zombie: Zombie) -> int:
	var here := vehicle.to_local(zombie.global_position)
	var best := -1
	for i in slots.size():
		if not _taken.has(i) and (best < 0 or here.distance_to(slots[i][0]) < here.distance_to(slots[best][0])):
			best = i
	if best >= 0:
		_taken[best] = zombie
	return best

func free_slot(index: int) -> void:
	_taken.erase(index)

## Есть ли на навеске место для ещё одного.
func has_room() -> bool:
	return carried.size() < vehicle.build.plough.capacity

## Место в навеске по порядку: посередине, слева, справа.
func carry_place(index: int) -> Vector3:
	var plough := vehicle.build.plough
	var x: float = [0.0, -0.6, 0.6][index % 3]
	var low := vehicle.ground_y() + vehicle.plan.plough_clearance()
	var scoop := plough.kind == PloughData.Kind.SCOOP
	return Vector3(x, low + (0.1 if scoop else -0.25), front - plough.depth * (0.55 if scoop else 0.7))

## Ковш упёрся в скалу на ходу: все, кто в нём, раздавлены.
func _crush(delta: float) -> void:
	var speed := vehicle.linear_velocity.dot(-vehicle.global_basis.z)
	_ram_speed = maxf(speed, _ram_speed - 15.0 * delta)
	if carried.is_empty() or vehicle.build.plough.kind != PloughData.Kind.SCOOP or _ram_speed < CRUSH_SPEED:
		return
	var box := BoxShape3D.new()
	box.size = Vector3(hull.size.x * 0.9, 0.4, 0.4)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = 1
	query.transform = vehicle.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.2, hull.position.z - 0.1))
	for hit in vehicle.get_world_3d().direct_space_state.intersect_shape(query, 8):
		if hit.collider is Rock or hit.collider is Debris:
			Sound.play("plough/scoop_crush")
			for zombie: Zombie in carried.duplicate():
				zombie.die(Vector3.UP)
			return

## Все висящие падают на месте: машину переставляют по R.
func release_all() -> void:
	for zombie: Zombie in _taken.values():
		zombie.fall(Vector3.ZERO)
	for zombie: Zombie in carried.duplicate():
		zombie.drop(Vector3.ZERO)

func _make_slots() -> void:
	slots.clear()
	var feet := vehicle.ground_y() + 0.25
	for grip in vehicle.plan.grips():
		var at: Vector2 = grip[0] + grip[1] * 0.2
		slots.append([Vector3(at.x, feet, at.y), Vector3(grip[1].x, 0, grip[1].y)])
