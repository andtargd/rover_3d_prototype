extends Node3D
## Водитель, болванка: грубая модель на скелете, показывает рост и как он помещается в кабину. Руль держит руками и поворачивает вместе с колёсами.
## Кости названы как в SkeletonProfileHumanoid: готовую модель с таким скелетом можно поставить вместо этой, позы останутся.
## Без class_name: новое имя класса не видно игре, пока редактор не пересмотрит проект.

const HEIGHT := 1.82         # м, в ботинках и намотке
const PALM := 0.08           # м от запястья до середины кулака: им он держит руль
const HIPS_UP := 0.09        # м от сиденья до таза
const SEAT_BACK := 0.17      # м от таза до спинки
const RIM := 0.19            # радиус руля
const BARS := 0.27           # половина руля тук-тука
const WHEEL_TURN := 1.4      # рад: на столько повёрнут руль, когда колёса вывернуты до упора. Больше - руки перекрестятся
const BARS_TURN := 0.6       # руль тук-тука поворачивается вместе с вилкой
const SMALL_TURNS := 0.6     # степень: на скорости колёса поворачиваются чуть-чуть, а руль должен двигаться заметно
const HANDS_RATE := 5.0      # 1/с, полный поворот руля
const SPAN := Vector2(0.18, 0.17) # колени и ступни от середины сиденья

const JACKET := Color("7c5b43")
const SCARF := Color("4d5548")
const LEATHER := Color("3b2c25")
const PANTS := Color("4b4138")
const BOOT := Color("44352b")
const SOLE := Color("2a221d")
const METAL := Color("8d867a")
const CLEAR := Color("c9cbc4")
const AMBER := Color("e0921c")
const DARK := Color("2b2623")

## Кости: [родитель, где сустав у стоящего]. Правые; левые - их отражение. Нос модели, как у машины, в -Z.
const BONES := {
	"Hips": ["", Vector3(0, 0.95, 0)],
	"Spine": ["Hips", Vector3(0, 1.06, 0)],
	"Chest": ["Spine", Vector3(0, 1.24, 0.01)],
	"Neck": ["Chest", Vector3(0, 1.52, 0.01)],
	"Head": ["Neck", Vector3(0, 1.6, 0)],
	"RightUpperArm": ["Chest", Vector3(0.2, 1.45, 0.01)],
	"RightLowerArm": ["RightUpperArm", Vector3(0.31, 1.19, 0.02)],
	"RightHand": ["RightLowerArm", Vector3(0.385, 0.945, 0.0)],
	"RightUpperLeg": ["Hips", Vector3(0.11, 0.93, 0)],
	"RightLowerLeg": ["RightUpperLeg", Vector3(0.15, 0.5, -0.005)],
	"RightFoot": ["RightLowerLeg", Vector3(0.18, 0.11, 0.01)],
}

static var _mesh: ArrayMesh
static var _paints := {}     # цвет -> SurfaceTool, пока сетка собирается
static var _bone := 0        # к какой кости крепятся следующие детали

var skeleton := Skeleton3D.new()
var wheel: Node3D            # руль; у стоящего нет
var column_end := Vector3.ZERO # где кончается колонка руля. Для проверки, что руль не висит
var reach_gap := 0.0         # м: на столько руки не достают до руля. Для проверки посадки
var _seat := Vector3.ZERO
var _lean := 0.0
var _feet := Vector3.ZERO    # пятки: высота пола и z щиколоток
var _bars := false
var _upright := Basis.IDENTITY # руль, повёрнутый прямо
var _turn := 0.0             # -1..1, плюс - влево
var _global := {}            # кость -> где она сейчас, в координатах машины

func _init() -> void:
	for bone: String in _bone_names():
		var at := _joint(bone)
		var parent := _parent(bone)
		skeleton.add_bone(bone)
		var index := skeleton.find_bone(bone)
		if parent:
			skeleton.set_bone_parent(index, skeleton.find_bone(parent))
			at -= _joint(parent)
		skeleton.set_bone_rest(index, Transform3D(Basis.IDENTITY, at))
	skeleton.reset_bone_poses()
	add_child(skeleton)
	if not _mesh:
		_mesh = _build_mesh(skeleton)
	var view := MeshInstance3D.new()
	view.name = "Body"
	view.mesh = _mesh
	view.skin = skeleton.create_skin_from_rest_transforms()
	skeleton.name = "Skeleton3D"
	skeleton.add_child(view)
	view.skeleton = NodePath("..")

## Посадить. Всё в координатах машины: seat - верх сиденья, hands - середина руля, mount - где его колонка уходит в панель, feet - высота пола и z щиколоток,
## lean - наклон спины назад, tilt - наклон руля от вертикали (у автобуса он почти лежит), рад.
func sit(seat: Vector3, hands: Vector3, mount: Vector3, feet: Vector3, lean: float, tilt: float, bars := false) -> void:
	_seat = seat
	_feet = feet
	_lean = lean
	_bars = bars
	_upright = Basis(Vector3.RIGHT, -tilt)
	wheel = Node3D.new()
	wheel.position = hands
	add_child(wheel)
	if bars:
		Look.beam(wheel, Vector3(-BARS, 0, 0), Vector3(BARS, 0, 0), 0.035, DARK)
	else:
		var ring := TorusMesh.new()
		ring.inner_radius = RIM - 0.014
		ring.outer_radius = RIM + 0.014
		ring.rings = 16
		ring.ring_segments = 6
		ring.material = Look.flat(DARK)
		var rim := MeshInstance3D.new()
		rim.mesh = ring
		rim.rotation.x = PI / 2.0
		wheel.add_child(rim)
		Look.box(wheel, Vector3(RIM * 2.0, 0.035, 0.02), Vector3.ZERO, DARK)
		Look.box(wheel, Vector3(0.035, RIM, 0.02), Vector3(0, -RIM / 2.0, 0), DARK)
	column_end = mount
	Look.beam(self, hands, mount, 0.04, DARK)
	_pose()

## Повернуть руль вслед за колёсами. share - доля полного поворота, плюс - влево.
func steer(share: float, delta: float) -> void:
	var goal := share if _bars else signf(share) * pow(absf(share), SMALL_TURNS)
	if goal == _turn:
		return
	_turn = move_toward(_turn, goal, HANDS_RATE * delta)
	_pose()

## Верх головы и колени в координатах машины: по ним видно, влез ли он.
func head_top() -> Vector3:
	return _global.Head * Vector3(0, HEIGHT - _joint("Head").y, 0)

func joint(bone: String) -> Vector3:
	return _global[bone].origin

# Поза

func _pose() -> void:
	var back := Basis(Vector3.RIGHT, _lean)
	var chest := Basis(Vector3.UP, _turn * 0.12) * Basis(Vector3.BACK, _turn * 0.1) * back
	_global = {"Hips": Transform3D(back, _seat + Vector3(0, HIPS_UP, 0))}
	_hang("Spine", back)
	_hang("Chest", chest)
	_hang("Neck", Basis(Vector3.UP, _turn * 0.25) * Basis(Vector3.RIGHT, _lean * 0.4))
	_hang("Head", Basis(Vector3.UP, _turn * 0.5)) # смотрит вперёд и в поворот
	wheel.basis = _upright * Basis(Vector3.BACK, _turn * (BARS_TURN if _bars else WHEEL_TURN))
	reach_gap = 0.0
	for side: float in [-1.0, 1.0]:
		var name := "Right" if side > 0.0 else "Left"
		var grip := wheel.transform * (Vector3(side * (BARS - 0.05), 0, 0) if _bars else Vector3(side * 0.95, 0.3, 0).normalized() * RIM)
		var missed := _bend(name + "UpperArm", name + "LowerArm", name + "Hand", grip, PALM, Vector3(side * 0.7, -1.0, 0.2), Vector3.BACK)
		reach_gap = maxf(reach_gap, missed)
		_hang(name + "Hand", _global[name + "LowerArm"].basis)
		var ankle := Vector3(_seat.x + side * SPAN.y, _feet.y + _joint("RightFoot").y, _feet.z)
		_bend(name + "UpperLeg", name + "LowerLeg", name + "Foot", ankle, 0.0, Vector3(side * 0.35, 1.0, -0.3), Vector3.FORWARD)
		_hang(name + "Foot", Basis(Vector3.UP, -side * 0.12))
	for bone: String in _global:
		var index := skeleton.find_bone(bone)
		var parent := _parent(bone)
		var turn: Basis = _global[bone].basis
		if parent:
			turn = _global[parent].basis.inverse() * turn
		else:
			skeleton.set_bone_pose_position(index, _global[bone].origin)
		skeleton.set_bone_pose_rotation(index, turn.get_rotation_quaternion())

## Кость висит на родителе, повёрнута сама по себе.
func _hang(bone: String, turn: Basis) -> void:
	var parent := _parent(bone)
	_global[bone] = Transform3D(turn, _global[parent] * (_joint(bone) - _joint(parent)))

## Рука или нога: согнуть так, чтобы конец (и ещё past метров за ним) попал в target. Локоть или колено смотрит в pole.
## Возвращает, сколько не хватило длины.
func _bend(upper: String, lower: String, end: String, target: Vector3, past: float, pole: Vector3, rest_pole: Vector3) -> float:
	var first := _joint(lower) - _joint(upper)
	var second := _joint(end) - _joint(lower)
	var a := first.length()
	var b := second.length() + past
	_hang(upper, Basis.IDENTITY)
	var from: Vector3 = _global[upper].origin
	var way := target - from
	var far := clampf(way.length(), absf(a - b) + 0.01, a + b - 0.002)
	var straight := way.normalized()
	var along := (a * a - b * b + far * far) / (2.0 * far)
	var out := (pole - straight * pole.dot(straight)).normalized()
	var middle := from + straight * along + out * sqrt(maxf(a * a - along * along, 0.0))
	_global[upper].basis = _frame(middle - from, out) * _frame(first, rest_pole).inverse()
	_hang(lower, _frame(from + straight * far - middle, out) * _frame(second, rest_pole).inverse())
	return maxf(way.length() - far, 0.0)

static func _frame(way: Vector3, pole: Vector3) -> Basis:
	var y := way.normalized()
	var z := (pole - y * pole.dot(y)).normalized()
	return Basis(y.cross(z), y, z)

# Скелет

static func _bone_names() -> Array[String]:
	var names: Array[String] = []
	for bone: String in BONES:
		names.append(bone)
	for bone: String in BONES:
		if bone.begins_with("Right"):
			names.append(bone.replace("Right", "Left"))
	return names

static func _joint(bone: String) -> Vector3:
	return BONES[bone.replace("Left", "Right")][1] * Vector3(-1.0 if bone.begins_with("Left") else 1.0, 1, 1)

static func _parent(bone: String) -> String:
	var parent: String = BONES[bone.replace("Left", "Right")][0]
	return parent.replace("Right", "Left") if bone.begins_with("Left") else parent

# Сетка. Размеры сняты с рисунка персонажа, поза - как на нём, стоя.

static func _build_mesh(bones: Skeleton3D) -> ArrayMesh:
	_paints = {}
	_body(bones)
	_head(bones)
	for side: float in [-1.0, 1.0]:
		_arm(bones, side)
		_leg(bones, side)
	var mesh := ArrayMesh.new()
	for color: Color in _paints:
		var tool: SurfaceTool = _paints[color]
		tool.set_material(Look.flat(color))
		tool.commit(mesh)
	_paints = {}
	return mesh

static func _body(bones: Skeleton3D) -> void:
	_bone = bones.find_bone("Hips")
	_loft(PANTS, [Vector3(0, 0.83, 0), Vector3(0, 0.9, 0), Vector3(0, 1.03, 0)], [Vector2(0.12, 0.1), Vector2(0.19, 0.14), Vector2(0.18, 0.135)])
	_loft(LEATHER, [Vector3(0, 1.0, 0), Vector3(0, 1.05, 0)], [Vector2(0.198, 0.153), Vector2(0.198, 0.153)])
	_brick(METAL, Vector3(0.055, 0.045, 0.02), Vector3(0, 1.025, -0.145))
	var hook := [Vector3(-0.11, 1.03, -0.15), Vector3(-0.11, 0.96, -0.16), Vector3(-0.085, 0.925, -0.16), Vector3(-0.095, 0.885, -0.16), Vector3(-0.13, 0.88, -0.16), Vector3(-0.145, 0.91, -0.16)]
	for i in hook.size() - 1:
		_strip(METAL, hook[i], hook[i + 1], 0.02, 0.02)
	_bone = bones.find_bone("Spine")
	_loft(JACKET, [Vector3(0, 1.03, 0), Vector3(0, 1.14, 0), Vector3(0, 1.3, 0)], [Vector2(0.19, 0.145), Vector2(0.19, 0.145), Vector2(0.2, 0.145)])
	_bone = bones.find_bone("Chest")
	_loft(JACKET, [Vector3(0, 1.2, 0), Vector3(0, 1.34, 0), Vector3(0, 1.45, 0), Vector3(0, 1.51, 0)], [Vector2(0.196, 0.147), Vector2(0.225, 0.155), Vector2(0.21, 0.135), Vector2(0.13, 0.1)])
	for side in [-1.0, 1.0]: # отвороты
		_strip(JACKET.lightened(0.12), Vector3(side * 0.13, 1.45, -0.125), Vector3(side * 0.035, 1.32, -0.148), 0.08, 0.02)
	_strip(METAL, Vector3(0.04, 1.32, -0.146), Vector3(0.04, 1.2, -0.139), 0.012, 0.012)
	for face in [-1.0, 1.0]: # ремень через плечо, спереди и на спине
		var belt := [Vector3(0.18, 1.48, 0.08), Vector3(0.09, 1.42, 0.155), Vector3(-0.09, 1.3, 0.165), Vector3(-0.215, 1.22, 0.07)]
		for i in belt.size() - 1:
			_strip(LEATHER, belt[i] * Vector3(1, 1, face), belt[i + 1] * Vector3(1, 1, face), 0.055, 0.02)
	_brick(LEATHER, Vector3(0.19, 0.025, 0.21), Vector3(0.225, 1.525, 0), Basis(Vector3.BACK, -0.4))
	_loft(SCARF, [Vector3(0, 1.52, -0.09), Vector3(0, 1.43, -0.135), Vector3(0, 1.33, -0.158)], [Vector2(0.13, 0.05), Vector2(0.09, 0.03), Vector2(0.012, 0.01)])
	_brick(SCARF, Vector3(0.12, 0.16, 0.03), Vector3(-0.09, 1.46, 0.135), Basis(Vector3.RIGHT, 0.25))

static func _head(bones: Skeleton3D) -> void:
	_bone = bones.find_bone("Neck")
	_loft(SCARF, [Vector3(0, 1.45, 0), Vector3(0, 1.51, 0), Vector3(0, 1.57, -0.005), Vector3(0, 1.63, -0.005)], [Vector2(0.15, 0.135), Vector2(0.17, 0.155), Vector2(0.135, 0.14), Vector2(0.105, 0.12)])
	_bone = bones.find_bone("Head")
	_loft(SCARF.lightened(0.04), [Vector3(0, 1.57, 0), Vector3(0, 1.64, 0), Vector3(0, 1.72, 0), Vector3(0, 1.78, 0.005), Vector3(0, HEIGHT, 0.01)], [Vector2(0.08, 0.09), Vector2(0.1, 0.12), Vector2(0.105, 0.125), Vector2(0.095, 0.115), Vector2(0.05, 0.06)])
	_loft(LEATHER, [Vector3(0, 1.695, 0), Vector3(0, 1.725, 0)], [Vector2(0.112, 0.132), Vector2(0.112, 0.132)])
	for side in [-1.0, 1.0]:
		var at := Vector3(side * 0.045, 1.71, 0)
		_loft(METAL, [at + Vector3(0, 0, -0.1), at + Vector3(0, 0, -0.15)], [Vector2.ONE * 0.042, Vector2.ONE * 0.04])
		_loft(CLEAR if side > 0.0 else AMBER, [at + Vector3(0, 0, -0.1), at + Vector3(0, 0, -0.154)], [Vector2.ONE * 0.031, Vector2.ONE * 0.031])

static func _arm(bones: Skeleton3D, side: float) -> void:
	var name := "Right" if side > 0.0 else "Left"
	var shoulder := _joint(name + "UpperArm")
	var elbow := _joint(name + "LowerArm")
	var wrist := _joint(name + "Hand")
	_bone = bones.find_bone(name + "UpperArm")
	_loft(JACKET, [shoulder.lerp(elbow, -0.2), shoulder, shoulder.lerp(elbow, 0.5), shoulder.lerp(elbow, 1.08)], [Vector2(0.055, 0.06), Vector2(0.085, 0.092), Vector2(0.076, 0.082), Vector2(0.062, 0.066)])
	if side > 0.0: # нижняя пластина наплечника
		_brick(LEATHER, Vector3(0.17, 0.025, 0.2), Vector3(0.285, 1.43, 0), Basis(Vector3.BACK, -0.95))
	_bone = bones.find_bone(name + "LowerArm")
	_loft(JACKET, [elbow.lerp(wrist, -0.1), elbow.lerp(wrist, 0.3), elbow.lerp(wrist, 0.82)], [Vector2(0.06, 0.064), Vector2(0.069, 0.072), Vector2(0.056, 0.06)])
	_loft(LEATHER, [elbow.lerp(wrist, 0.75), elbow.lerp(wrist, 1.05)], [Vector2(0.046, 0.05), Vector2(0.036, 0.04)])
	_bone = bones.find_bone(name + "Hand")
	var way := (wrist - elbow).normalized()
	_loft(LEATHER, [wrist - way * 0.01, wrist + way * 0.05, wrist + way * 0.1, wrist + way * 0.145], [Vector2(0.032, 0.036), Vector2(0.036, 0.052), Vector2(0.036, 0.05), Vector2(0.024, 0.034)])
	_strip(LEATHER, wrist + way * 0.02 + Vector3(-side * 0.01, 0, -0.04), wrist + way * 0.09 + Vector3(-side * 0.035, 0, -0.055), 0.028, 0.028)

static func _leg(bones: Skeleton3D, side: float) -> void:
	var name := "Right" if side > 0.0 else "Left"
	var hip := _joint(name + "UpperLeg")
	var knee := _joint(name + "LowerLeg")
	var ankle := _joint(name + "Foot")
	_bone = bones.find_bone(name + "UpperLeg")
	_loft(PANTS, [hip.lerp(knee, -0.12), hip, hip.lerp(knee, 0.5), hip.lerp(knee, 1.08)], [Vector2(0.07, 0.08), Vector2(0.108, 0.12), Vector2(0.105, 0.11), Vector2(0.082, 0.085)])
	_bone = bones.find_bone(name + "LowerLeg")
	_loft(PANTS, [knee.lerp(ankle, -0.1), knee.lerp(ankle, 0.1), knee.lerp(ankle, 0.27)], [Vector2(0.078, 0.082), Vector2(0.096, 0.1), Vector2(0.088, 0.092)])
	_loft(BOOT, [knee.lerp(ankle, 0.24), knee.lerp(ankle, 0.6), knee.lerp(ankle, 1.05)], [Vector2(0.092, 0.098), Vector2(0.078, 0.086), Vector2(0.06, 0.07)])
	for part: float in [0.32, 0.7]: # ремни с пряжками
		var at := knee.lerp(ankle, part)
		var wide := lerpf(0.098, 0.074, part)
		_loft(LEATHER, [at + Vector3.UP * 0.016, at + Vector3.DOWN * 0.016], [Vector2(wide, wide + 0.008), Vector2(wide, wide + 0.008)])
		_brick(METAL, Vector3(0.035, 0.04, 0.02), at + Vector3(side * 0.04, 0, -wide))
	_bone = bones.find_bone(name + "Foot")
	var sole := Vector3(ankle.x, 0, 0)
	_loft(BOOT, [sole + Vector3(0, 0.07, 0.09), sole + Vector3(0, 0.08, 0.03), sole + Vector3(0, 0.07, -0.08), sole + Vector3(0, 0.058, -0.17), sole + Vector3(0, 0.05, -0.21)],
		[Vector2(0.045, 0.045), Vector2(0.06, 0.065), Vector2(0.062, 0.055), Vector2(0.062, 0.04), Vector2(0.04, 0.02)])
	_brick(SOLE, Vector3(0.12, 0.035, 0.29), sole + Vector3(0, 0.0175, -0.055))

# Кирпичики сетки

## Гранёная труба через точки; radii - полуширина по x и поперёк.
static func _loft(color: Color, points: Array, radii: Array) -> void:
	var way: Vector3 = (points[-1] - points[0]).normalized()
	var x := (Vector3.RIGHT - way * way.x).normalized()
	var z := way.cross(x)
	var rings: Array = []
	for i in points.size():
		var ring: Array[Vector3] = []
		for k in 8:
			var angle := (k + 0.5) * TAU / 8.0
			ring.append(points[i] + x * cos(angle) * radii[i].x * 1.06 + z * sin(angle) * radii[i].y * 1.06)
		rings.append(ring)
	for i in points.size() - 1:
		var inside: Vector3 = (points[i] + points[i + 1]) / 2.0
		for k in 8:
			var next := (k + 1) % 8
			_face(color, [rings[i][k], rings[i][next], rings[i + 1][next], rings[i + 1][k]], inside)
	_face(color, rings[0], points[1])
	_face(color, rings[-1], points[-2])

static func _brick(color: Color, size: Vector3, at: Vector3, turn := Basis.IDENTITY) -> void:
	for axis in 3:
		for side in [-0.5, 0.5]:
			var corners: Array[Vector3] = []
			for corner in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
				var point := Vector3.ZERO
				point[axis] = side
				point[(axis + 1) % 3] = corner.x
				point[(axis + 2) % 3] = corner.y
				corners.append(at + turn * (point * size))
			_face(color, corners, at)

## Полоса между двумя точками, широкой стороной вперёд.
static func _strip(color: Color, from: Vector3, to: Vector3, wide: float, thick: float) -> void:
	_brick(color, Vector3(wide, from.distance_to(to) + thick * 0.5, thick), (from + to) / 2.0, _frame(to - from, Vector3.BACK))

## Выпуклая плоская грань, лицом от точки inside.
static func _face(color: Color, corners: Array, inside: Vector3) -> void:
	if not _paints.has(color):
		var fresh := SurfaceTool.new()
		fresh.begin(Mesh.PRIMITIVE_TRIANGLES)
		_paints[color] = fresh
	var tool: SurfaceTool = _paints[color]
	for i in range(1, corners.size() - 1):
		var a: Vector3 = corners[0]
		var b: Vector3 = corners[i]
		var c: Vector3 = corners[i + 1]
		var normal := (b - a).cross(c - a).normalized()
		if normal.dot(a - inside) > 0.0: # лицевая сторона - по часовой стрелке
			var swap := b
			b = c
			c = swap
		else:
			normal = -normal
		for point: Vector3 in [a, b, c]:
			tool.set_normal(normal)
			tool.set_bones(PackedInt32Array([_bone, 0, 0, 0]))
			tool.set_weights(PackedFloat32Array([1, 0, 0, 0]))
			tool.add_vertex(point)
