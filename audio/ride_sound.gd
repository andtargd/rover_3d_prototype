class_name RideSound
extends Node
## Звук машины и ветра: каждый кадр смотрит на машину и сводит петли, на резкие перемены играет разовые звуки.
## На езду не влияет, только читает.

const ENGINE := 0.55         # громкость мотора: он гудит всё время и не должен заглушать остальное
const FULL_SPEED := 17.0     # м/с, на этой скорости мотор и колёса звучат выше и громче всего
const CONTACTS := 8          # столько касаний кузова видно за шаг
const KMH := 3.6
const LIGHT := 5.0           # км/ч навстречу препятствию: тише не слышно
const MEDIUM := 15.0
const HEAVY := 35.0
const CRASH_GAP := 0.25      # с, повторный удар слабее прежнего не звучит
const BOTTOM := 0.9         # доля хода подвески, с которой слышен отбойник
const LANDING := 2.5         # м/с вниз, с такого приземления тоже
const JOLT := 0.2            # м/с за шаг физики: с такого толчка телега гремит, на ровном бывает до 0,15
const JOLT_GAP := 0.3        # с между ударами: не барабанит
const TOWN_REACH := 45.0     # м от границы двора, дальше посёлка не слышно
const GROUNDS := {"packed": "packed", "roadside": "sand", "rut": "sand", "shallow_sand": "sand", "deep_sand": "sand", "swamp": "swamp", "salt": "salt", "scree": "sand"} # файл поверхности -> петля качения

var driving := false         # идёт заезд: игрок управляет машиной
var garage := true           # в гараже мотор заглушен
var towns: Array[Settlement] = []

var _vehicle: Vehicle
var _engine := ""
var _tone := 1.0            # высота тона мотора
var _loops := {}             # имя -> Loop
var _ignition := 0.0         # 0 - стартер только закрутил, 1 - мотор схватил
var _velocity := Vector3.ZERO # скорость до шага физики: в момент касания удар её уже погасил
var _spin := Vector3.ZERO
var _crash := 0.0            # сила последнего удара, км/ч
var _since_crash := 0.0
var _digging := 0.0
var _on_side := false
var _handbrake := false
var _health := 0.0
var _in_town := true
var _bottomed: Array[bool] = []
var _flying: Array[bool] = []
var _held := 0
var _cart: Node3D            # телега, которую везли на прошлом шаге
var _cart_velocity := Vector3.ZERO
var _since_jolt := 0.0
var _boxes := {}             # ящик -> скорость относительно машины на прошлом шаге

class Loop:
	var voice := AudioStreamPlayer.new()
	var level := 0.0
	var target := 0.0
	var on := false

func setup(vehicle: Vehicle, settlements: Array[Settlement]) -> void:
	_vehicle = vehicle
	_vehicle.max_contacts_reported = CONTACTS
	towns = settlements
	_engine = "engine/" + vehicle.build.engine.voice
	_tone = vehicle.build.engine.pitch
	_velocity = Vector3.ZERO
	_spin = Vector3.ZERO
	_since_crash = 0.0
	_on_side = false
	_handbrake = false
	_health = vehicle.health
	_in_town = true
	_bottomed.clear()
	_flying.clear()
	for wheel in vehicle.wheels:
		_bottomed.append(true) # машина ставится чуть выше земли: первая посадка не в счёт
		_flying.append(false)
	_held = 0
	_boxes.clear()

## Завести мотор: начало заезда.
func start() -> void:
	garage = false
	_ignition = 0.0
	Sound.play(_engine + "_start", -4.0)

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_vehicle):
		return
	for loop: Loop in _loops.values():
		loop.target = 0.0
	_air()
	if garage:
		return
	_ignition = minf(_ignition + delta / 1.2, 1.0)
	_since_crash += delta
	_since_jolt += delta
	_digging -= delta
	_motor()
	_winch()
	_wheels()
	_tow()
	_contacts()
	_cargo()
	_events()
	_velocity = _vehicle.linear_velocity
	_spin = _vehicle.angular_velocity

func _process(delta: float) -> void:
	for loop: Loop in _loops.values():
		loop.level = lerpf(loop.level, loop.target, 1.0 - exp(-10.0 * delta))
		var audible := loop.level > 0.003
		if audible:
			loop.voice.volume_db = linear_to_db(loop.level)
		if audible == loop.on:
			continue
		loop.on = audible
		if audible:
			loop.voice.play(randf() * loop.voice.stream.get_length())
		else:
			loop.voice.stop()

## Сколько петли нужно в этом шаге: level 0..1. Не упомянутые затихают.
func _mix(title: String, level: float, pitch := 1.0) -> void:
	if not _loops.has(title):
		if level <= 0.0:
			return
		var stream := Sound.loop(title)
		if not stream:
			return
		var made := Loop.new()
		made.voice.stream = stream
		add_child(made.voice)
		_loops[title] = made
	var loop: Loop = _loops[title]
	loop.target = level
	loop.voice.pitch_scale = pitch

func _air() -> void:
	var speed := 0.0 if garage else _vehicle.linear_velocity.length()
	_mix("ambience/desert", 1.0)
	_mix("ambience/speed_wind", smoothstep(7.0, 25.0, speed), 0.9 + speed / 100.0)
	var nearest := INF
	for town in towns:
		nearest = minf(nearest, town.global_position.distance_to(_vehicle.global_position))
	_mix("ambience/settlement", clampf(1.0 - (nearest - Settlement.YARD) / TOWN_REACH, 0.0, 1.0))
	var inside := nearest < Settlement.YARD
	if inside and not _in_town and driving and speed > 1.5:
		Sound.play("delivery/arrive", -3.0)
	_in_town = inside

func _motor() -> void:
	if _vehicle.health <= 0.0:
		return
	var gas := _vehicle.noise()
	var speed := clampf(_vehicle.linear_velocity.length() / FULL_SPEED, 0.0, 1.0)
	# Ведущие колёса в воздухе или буксуют: мотор раскручивается быстрее, чем едет машина.
	var loose := _vehicle.wheels.any(func(w): return w.driven and (w.sliding or not w.grounded))
	var revs := maxf(speed, gas * (0.8 if loose else 0.35))
	_mix(_engine + "_idle", ENGINE * _ignition * lerpf(1.0, 0.2, gas), _tone * (1.0 + 0.6 * revs))
	_mix(_engine + "_run", ENGINE * _ignition * minf(0.85 * gas + 0.2 * speed, 1.0), _tone * (0.6 + 0.9 * revs))
	if _vehicle.health < Vehicle.SMOKE_BELOW:
		_mix("engine/damaged", ENGINE * _ignition * lerpf(1.0, 0.4, _vehicle.health / Vehicle.SMOKE_BELOW), 0.9 + 0.3 * revs)

## Лебёдка крюка: под машиной гудит ниже и громче, с ящиком - легко.
func _winch() -> void:
	if _vehicle.grapple.pulling:
		_mix("hook/winch", 1.0, clampf(0.8 + _vehicle.linear_velocity.length() * 0.08, 0.8, 1.6))
	elif _vehicle.grapple.towing():
		_mix("hook/winch", 0.5, 1.4)

func _wheels() -> void:
	var speed := _vehicle.linear_velocity.length()
	var share := 1.0 / _vehicle.wheels.size()
	var roll := {}               # имя петли -> доля колёс
	var skid := {}
	var fall := -_velocity.dot(_vehicle.global_basis.y)
	for i in _vehicle.wheels.size():
		var wheel := _vehicle.wheels[i]
		var bottomed := wheel.grounded and wheel.compression > wheel.travel * BOTTOM
		if (bottomed and not _bottomed[i]) or (wheel.grounded and _flying[i] and fall > LANDING):
			Sound.play("wheels/suspension", clampf(-12.0 + _velocity.length(), -10.0, 0.0))
		_bottomed[i] = bottomed
		_flying[i] = not wheel.grounded
		if not wheel.grounded:
			continue
		var ground: String = GROUNDS[wheel.earth.key()]
		var on := "wheels/roll_" + ("bridge" if wheel.on_bridge else ground)
		roll[on] = roll.get(on, 0.0) + share
		if not wheel.sliding:
			continue
		var slide := "wheels/skid_dirt"
		if ground == "sand" and speed < 3.0:
			slide = "wheels/spin_sand"
		elif ground == "swamp":
			slide = "wheels/spin_swamp"
		elif ground == "salt":
			slide = "wheels/skid_salt"
		elif wheel.on_bridge or _in_town:
			slide = "wheels/skid_screech"
		skid[slide] = skid.get(slide, 0.0) + share
	var pace := clampf(speed / FULL_SPEED, 0.0, 1.0)
	for on: String in roll:
		_mix(on, roll[on] * sqrt(pace) if speed > 0.4 else 0.0, 0.7 + 0.6 * pace)
	for slide: String in skid:
		# Буксует на месте - слышно по газу, на ходу - по скорости.
		_mix(slide, sqrt(skid[slide]) * clampf(maxf(speed / 8.0, _vehicle.noise() * 0.6), 0.0, 1.0), 0.85 + 0.3 * pace)

## Телега на сцепке: скрипит и стучит на ходу, гремит на кочках и от ударов. Брошенная молчит.
func _tow() -> void:
	var cart := _vehicle.cart
	if not cart:
		_cart = null
		return
	var heavy: float = 0.85 if cart.kind == cart.Kind.HEAVY else 1.0
	var pace := clampf(cart.linear_velocity.length() / FULL_SPEED, 0.0, 1.0)
	var down: int = cart.wheels.filter(func(wheel): return wheel.grounded).size()
	_mix("cart/roll", sqrt(pace) * down / 2.0 if pace > 0.02 else 0.0, heavy * (0.75 + 0.5 * pace))
	if cart == _cart:
		var jolt: float = cart.linear_velocity.distance_to(_cart_velocity)
		if jolt > JOLT and _since_jolt > JOLT_GAP:
			_since_jolt = 0.0
			Sound.at("cart/bump", cart, clampf(-13.0 + jolt * 8.0, -12.0, 0.0), heavy)
	_cart = cart
	_cart_velocity = cart.linear_velocity

## Удары и скрежет кузова: колёса стоят на лучах, поэтому касание - это всегда борт, навеска или днище.
func _contacts() -> void:
	var body := PhysicsServer3D.body_get_direct_state(_vehicle.get_rid())
	var hardest := 0.0
	var metal := false
	var ploughed := false
	var rub := 0.0
	var center := _vehicle.to_global(_vehicle.center_of_mass)
	for i in body.get_contact_count():
		var other := body.get_contact_collider_object(i)
		if not other is StaticBody3D: # свои ящики стучат отдельно
			continue
		var point := body.get_contact_local_position(i)
		var normal := body.get_contact_local_normal(i)
		var velocity := _velocity + _spin.cross(point - center)
		var closing := absf(velocity.dot(normal)) * KMH
		var earth: bool = other.get_parent() is Track
		if earth and _vehicle.build.plough and _vehicle.to_local(point).z < -_vehicle.plan.reach:
			ploughed = true
			continue
		rub = maxf(rub, velocity.slide(normal).length() * (0.5 if earth else 1.0))
		if closing > hardest:
			hardest = closing
			metal = other is Debris or other is Bridge
	_mix("crash/scrape", smoothstep(0.8, 9.0, rub), 0.85 + 0.03 * minf(rub, 10.0))
	if ploughed and _digging <= 0.0 and _velocity.length() > 1.5:
		_digging = 0.5
		Sound.play("crash/plough_dig", -4.0)
	if hardest < LIGHT or (_since_crash < CRASH_GAP and hardest <= _crash):
		return
	_crash = hardest
	_since_crash = 0.0
	if metal and hardest > LIGHT * 2.0:
		Sound.play("crash/debris", _loudness(hardest, LIGHT * 2.0, HEAVY))
	if hardest > HEAVY:
		Sound.play("crash/heavy")
	elif hardest > MEDIUM:
		Sound.play("crash/medium", _loudness(hardest, MEDIUM, HEAVY))
	else:
		Sound.play("crash/light", _loudness(hardest, LIGHT, MEDIUM))

func _loudness(value: float, low: float, high: float) -> float:
	return lerpf(-8.0, 0.0, clampf(inverse_lerp(low, high, value), 0.0, 1.0))

func _cargo() -> void:
	var cargo := _vehicle.cargo
	var held := cargo.held()
	if held < mini(_held, cargo.count()): # ящиков столько же, а ремней меньше
		Sound.play("cargo/strap_snap")
	_held = held
	var hit := 0.0
	var now := {}
	for box in cargo.boxes:
		if cargo.is_lost(box):
			continue
		now[box] = box.linear_velocity - _vehicle.linear_velocity
		if _boxes.has(box):
			hit = maxf(hit, now[box].distance_to(_boxes[box]))
	_boxes = now
	if hit > 0.9:
		Sound.play("cargo/bump", clampf(-14.0 + hit * 5.0, -10.0, 0.0))

func _events() -> void:
	var up := _vehicle.global_basis.y.y
	if not _on_side and up < 0.35:
		_on_side = true
		Sound.play("crash/rollover")
	elif up > 0.7:
		_on_side = false
	if _vehicle.handbrake != _handbrake:
		_handbrake = _vehicle.handbrake
		Sound.play("wheels/handbrake_on" if _handbrake else "wheels/handbrake_off")
	if _health >= Vehicle.WEAK_BELOW and _vehicle.health < Vehicle.WEAK_BELOW and _vehicle.health > 0.0:
		Sound.play("ui/warning")
	_health = _vehicle.health
