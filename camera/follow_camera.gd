class_name FollowCamera
extends Camera3D
## Камера от третьего лица: поворачивается за машиной по курсу, но не наклоняется с кузовом.
## Движение мыши поворачивает взгляд; если мышь не трогать, на ходу он сам возвращается за машину.

signal clicked(button: int)    # щелчок во время заезда; тот, что возвращает курсор, не в счёт

@export var distance := 6.0
@export var height := 3.0
@export var turn_speed := 3.5
@export var lift_speed := 6.0
@export var clearance := 0.5 # минимальное расстояние до рельефа

@export var look_speed := 0.003  # рад на пиксель
@export var return_delay := 1.5  # с после последнего движения мыши
@export var return_speed := 3.0

const OVER_ROOF := deg_to_rad(13.0) # на столько взгляд поднят над машиной: в центре экрана прицел крюка, а не её крыша
const TOW := Vector2(3.5, 2.5) # с телегой камера дальше на столько метров, отъезжает с такой скоростью, м/с
const PITCH_RANGE := Vector2(0.05, 1.35) # наклон взгляда сверху, рад

var target: RigidBody3D
var towing := false          # за машиной телега: без запаса она закрывала бы дорогу
var aiming := false          # на машине есть крюк: взгляд выше и чуть дальше, чтобы прицел не упирался в крышу
var mouse_look := false:          # идёт заезд: мышь управляет камерой, курсор скрыт
	set(value):
		mouse_look = value
		capture_mouse(value)
var _paused := false             # игрок отпустил курсор (Esc, другое окно)
var _captured := false           # захват сработал хотя бы раз после последнего запроса
var _look := Vector2.ZERO        # отклонение от обычного вида: поворот и наклон
var _idle := 0.0
var _tow := 0.0
var _yaw := 0.0
var _focus := Vector3.ZERO

## От длинной машины камера стоит дальше: тук-тук 6 м, БТР 7 м. С крюком - ещё на метр.
func keep_off(length: float) -> void:
	distance = (5.6 if aiming else 4.6) + length * 0.5
	height = distance / 2.0

func snap() -> void:
	_look = Vector2.ZERO
	_yaw = _target_yaw()
	_tow = TOW.x if towing else 0.0
	_focus = target.global_position
	_update(0.0)
	reset_physics_interpolation()

func _target_yaw() -> float:
	var ahead := -target.global_basis.z
	if Vector2(ahead.x, ahead.z).length() < 0.3:
		return _yaw # машина стоит на носу: курс не определён
	return atan2(-ahead.x, -ahead.z)

func _physics_process(delta: float) -> void:
	if not is_instance_valid(target):
		return
	_idle += delta
	if _idle > return_delay and target.linear_velocity.length() > 2.0:
		_look = _look.lerp(Vector2.ZERO, 1.0 - exp(-return_speed * delta))
	_update(delta)

## Захватить или отпустить курсор. В браузере захват возможен только после клика или клавиши,
## а во встроенных окнах его может не быть: тогда камера слушает обычное движение мыши.
func capture_mouse(on: bool) -> void:
	_paused = not on
	_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		capture_mouse(false)

func _unhandled_input(event: InputEvent) -> void:
	if not current or not mouse_look:
		return
	if event is InputEventMouseButton and event.pressed:
		var waited := _paused
		capture_mouse(true) # после Esc клик возвращает управление камерой
		if not waited:
			clicked.emit(event.button_index)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		capture_mouse(false)
	elif event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_captured = true
		elif _captured:
			_paused = true # браузер сам снял захват по Esc
		if not _paused:
			look(event.relative)

## Куда смотрит прицел крюка: он в центре экрана.
func aim_way() -> Vector3:
	return -global_basis.z

## Повернуть взгляд на сдвиг мыши в пикселях.
func look(shift: Vector2) -> void:
	var pitch := atan2(height, distance)
	_look.x = wrapf(_look.x - shift.x * look_speed, -PI, PI)
	_look.y = clampf(_look.y + shift.y * look_speed, PITCH_RANGE.x - pitch, PITCH_RANGE.y - pitch)
	_idle = 0.0

func _update(delta: float) -> void:
	_yaw = lerp_angle(_yaw, _target_yaw(), 1.0 - exp(-turn_speed * delta))
	var at := target.global_position
	# По высоте камера сглаживает кочки, по горизонтали держится за машину жёстко.
	_focus = Vector3(at.x, lerpf(_focus.y, at.y, 1.0 - exp(-lift_speed * delta)), at.z)
	var pivot := _focus + Vector3.UP * 1.2
	var angle := _yaw + _look.x
	var pitch := atan2(height, distance) + _look.y
	_tow = move_toward(_tow, TOW.x if towing else 0.0, TOW.y * delta)
	var reach := Vector2(distance, height).length() + _tow
	var flat := cos(pitch) * reach
	var wanted := _focus + Vector3(sin(angle) * flat, sin(pitch) * reach, cos(angle) * flat)

	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pivot, wanted, 1))
	if hit:
		wanted = hit.position + (pivot - wanted).normalized() * clearance
	hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(wanted + Vector3.UP * 3.0, wanted + Vector3.DOWN * clearance, 1))
	if hit and hit.position.y < pivot.y + height:
		wanted.y = maxf(wanted.y, hit.position.y + clearance)
	look_at_from_position(wanted, pivot)
	if aiming:
		rotate_object_local(Vector3.RIGHT, OVER_ROOF)
