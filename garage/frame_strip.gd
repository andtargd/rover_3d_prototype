class_name FrameStrip
extends HBoxContainer
## Силуэты всех рам в одном масштабе и человек рядом: размер видно до покупки.
## Силуэты снимаются с настоящих машин один раз, отдельной камерой, поэтому не расходятся с игрой.

signal picked(frame: FrameData)

const SCALE := 25.0          # пикселей на метр
const TALL := 3.05           # м, высота снимка: автобус 2,9
const PAD := 0.25            # м вокруг машины на снимке
const SHARP := 2.0           # снимок крупнее экрана, чтобы края были гладкими
const MAN := 0.7             # м, место под человека
const TINT := """
shader_type canvas_item;
void fragment() {
	vec4 shot = texture(TEXTURE, UV);
	COLOR = vec4(COLOR.rgb * mix(0.72, 1.12, dot(shot.rgb, vec3(0.333))), shot.a * COLOR.a);
}
"""
const LIGHT := Color("e8d3b4")
const LOCKED := Color("8f7355")
const CURRENT := Color("f2ad52")

var buttons: Array[Button] = []
var _frames: Array[FrameData] = []
var _pictures: Array[Control] = []
var _labels: Array[Label] = []
var _spans: Array[Vector2] = [] # где на снимке каждая рама, последним - человек: начало и длина, м
var _shot: SubViewport

func setup(frames: Array[FrameData]) -> void:
	_frames = frames
	var at := 0.0
	for frame in frames:
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func(): picked.emit(frame))
		add_child(button)
		buttons.append(button)
		at = _place(button, at, frame.length() + PAD * 2.0)
		_labels.append(_caption(button))
	var man := Control.new()
	man.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(man)
	_place(man, at, MAN)
	_caption(man).text = "1,8 м"

func _place(box: Control, at: float, length: float) -> float:
	_spans.append(Vector2(at, length))
	box.custom_minimum_size = Vector2(maxf(length * SCALE + 4.0, 44.0), TALL * SCALE + 34.0)
	var picture := Control.new()
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	picture.draw.connect(_draw_picture.bind(picture, _pictures.size()))
	box.add_child(picture)
	_pictures.append(picture)
	return at + length

func _caption(box: Control) -> Label:
	var label := Label.new()
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -34.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_constant_override("line_spacing", -3)
	box.add_child(label)
	return label

func _draw_picture(picture: Control, index: int) -> void:
	if not _shot:
		return
	var span := _spans[index]
	var area := Vector2(span.y, TALL) * SCALE
	picture.draw_texture_rect_region(_shot.get_texture(), Rect2(Vector2((picture.size.x - area.x) / 2.0, 2.0), area),
		Rect2(Vector2(span.x, 0) * SCALE * SHARP, area * SHARP))

## notes: рама -> [вторая строка подписи, куплена ли]. Прозрачность та же у всех: дорогие не гаснут, только темнее.
func refresh(current: FrameData, notes: Dictionary) -> void:
	for i in _frames.size():
		var frame := _frames[i]
		_labels[i].text = "%s\n%s" % [frame.title, notes[frame][0]]
		_labels[i].add_theme_color_override("font_color", Color("ffcc66") if not notes[frame][1] else Color("fff0d9"))
		_pictures[i].modulate = CURRENT if frame == current else (LIGHT if notes[frame][1] else LOCKED)
		for state in ["normal", "hover", "pressed"]:
			if frame == current:
				buttons[i].add_theme_stylebox_override(state, Shelf._frame_box())
			else:
				buttons[i].remove_theme_stylebox_override(state)
	_pictures[-1].modulate = Color("d3e6a8")

## Снять силуэты с готовых машин; порядок тот же, что у рам.
func shoot(builds: Array[BuildData], track: Node) -> void:
	if _shot or DisplayServer.get_name() == "headless":
		return
	var length := _spans[-1].x + _spans[-1].y
	_shot = SubViewport.new()
	_shot.size = Vector2i((Vector2(length, TALL) * SCALE * SHARP).ceil())
	_shot.own_world_3d = true
	_shot.transparent_bg = true
	_shot.msaa_3d = Viewport.MSAA_4X
	_shot.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_shot)
	for i in builds.size():
		var picture := _portrait(builds[i], track)
		var plan := Blueprint.new(builds[i])
		var middle := (plan.back - plan.reach) / 2.0
		picture.position = Vector3(0, -plan.ground, _spans[i].x + _spans[i].y / 2.0 - middle)
		_shot.add_child(picture)
	_add_man(_spans[-1].x + _spans[-1].y / 2.0)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = TALL
	camera.far = 40.0
	_shot.add_child(camera)
	camera.look_at_from_position(Vector3(-20, TALL / 2.0 - 0.02, length / 2.0), Vector3(0, TALL / 2.0 - 0.02, length / 2.0))
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, -1.2, 0)
	_shot.add_child(sun)
	var shader := Shader.new()
	shader.code = TINT
	var material := ShaderMaterial.new()
	material.shader = shader
	for picture in _pictures:
		picture.material = material
		picture.queue_redraw()

## Только внешний вид машины: ни физики, ни груза.
func _portrait(build: BuildData, track: Node) -> Node3D:
	var car: Vehicle = Garage.VEHICLE.instantiate()
	car.setup(build, track)
	car.pose()
	var view := Node3D.new()
	for child in car.get_children():
		if child is MeshInstance3D or child is Wheel:
			car.remove_child(child)
			view.add_child(child)
	car.free()
	return view

func _add_man(z: float) -> void:
	var man := Node3D.new()
	man.position.z = z
	_shot.add_child(man)
	Look.box(man, Vector3(0.3, 0.85, 0.2), Vector3(0, 0.42, 0), Color.GRAY)
	Look.box(man, Vector3(0.42, 0.62, 0.26), Vector3(0, 1.15, 0), Color.LIGHT_GRAY)
	Look.box(man, Vector3(0.12, 0.6, 0.12), Vector3(-0.2, 1.12, 0.12), Color.GRAY)
	Look.box(man, Vector3(0.24, 0.28, 0.24), Vector3(0, 1.66, 0), Color.WHITE)
