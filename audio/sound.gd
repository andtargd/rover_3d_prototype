class_name Sound
extends Node
## Проигрыватель всех звуков из sounds/. Разовые звуки: Sound.play("ui/click") - ровно, Sound.at("zombie/kill", node) - из точки карты.
## Имя - путь без номера и расширения; если файлов несколько (kill_1, kill_2...), берётся случайный.
## Без узла Sound в сцене (main.gd) вызовы ничего не делают.

const FOLDER := "res://sounds"
const VOLUME := -7.0         # дБ, общая громкость: запас, чтобы удары поверх мотора не хрипели
const VOICES := 12           # разовых звуков одновременно; если все заняты, обрывается тот, что ближе к концу
const VOICES_3D := 14
const REPEAT := 0.1          # с, чаще один и тот же звук не повторяется
const NEAR := 9.0            # м, до этого расстояния звук с карты слышен в полную силу
const REACH := 90.0          # м, дальше не слышен
const SHIFT := 0.06          # разброс высоты повторяющихся звуков

## В браузере Godot 4.3 изображает петлю перезапуском: каждый круг с паузой, высота сбивается, а начатая с середины петля
## дальше крутит один хвост. Здесь петли узнаются по длительности и включается настоящий цикл Web Audio.
const WEB_LOOPS := """
if (!window.soundLoops) {
	window.soundLoops = new Set();
	const start = AudioBufferSourceNode.prototype.start;
	AudioBufferSourceNode.prototype.start = function (...args) {
		if (this.buffer && window.soundLoops.has(Math.round(this.buffer.duration * 1000))) this.loop = true;
		return start.apply(this, args);
	};
}
"""

static var heard := {}       # имя -> сколько раз прозвучало; по нему сверяются тесты
static var _self: Sound

var _files := {}             # имя -> Array[String]
var _queue: Array[String] = [] # что ещё не загружено
var _streams := {}           # путь -> AudioStream
var _clock := 0.0            # с, часы игры
var _last := {}              # имя -> когда звучало
var _flat: Array[AudioStreamPlayer] = []
var _spatial: Array[AudioStreamPlayer3D] = []
var _sources: Array = []     # за каким узлом следует голос
var _ends := {}              # голос -> когда освободится
var _web := OS.has_feature("web")

func _enter_tree() -> void:
	_self = self
	AudioServer.set_bus_volume_db(0, VOLUME)
	get_tree().node_added.connect(_on_node_added)

func _exit_tree() -> void:
	get_tree().node_added.disconnect(_on_node_added)
	if _self == self:
		_self = null

func _ready() -> void:
	if _web:
		JavaScriptBridge.eval(WEB_LOOPS, true)
	for group in DirAccess.get_directories_at(FOLDER):
		for file in DirAccess.get_files_at(FOLDER.path_join(group)):
			if not file.ends_with(".ogg.import"): # в собранной игре рядом нет самих .ogg
				continue
			var path := FOLDER.path_join(group).path_join(file.trim_suffix(".import"))
			var title := file.trim_suffix(".ogg.import")
			var cut := title.rfind("_")
			if cut > 0 and title.substr(cut + 1).is_valid_int():
				title = title.left(cut)
			_files.get_or_add(group.path_join(title), []).append(path)
			_queue.append(path)
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_flat.append(voice)
	for i in VOICES_3D:
		var voice := AudioStreamPlayer3D.new()
		voice.unit_size = NEAR
		voice.max_db = 0.0
		voice.max_distance = REACH
		voice.attenuation_filter_cutoff_hz = 20500.0 # в браузере этого фильтра нет: пусть везде звучит одинаково
		add_child(voice)
		_spatial.append(voice)
		_sources.append(null)

## Файлы загружаются по одному за кадр, пока игрок в гараже: иначе первый удар дёргал бы картинку.
func _process(delta: float) -> void:
	_clock += delta
	if _queue:
		_stream(_queue.pop_back())
	for i in VOICES_3D:
		if is_instance_valid(_sources[i]):
			_spatial[i].global_position = _sources[i].global_position

## Разовый звук без места: машина игрока, интерфейс.
static func play(title: String, db := 0.0, pitch := 1.0) -> void:
	if _self and _self._due(title):
		_self._start(_self._vacant(_self._flat), title, db, pitch)

## Разовый звук из точки карты; если узел движется, звук следует за ним.
static func at(title: String, source: Node3D, db := 0.0, pitch := 1.0) -> void:
	if not _self or not source.is_inside_tree():
		return
	var camera := source.get_viewport().get_camera_3d()
	if camera and camera.global_position.distance_to(source.global_position) > REACH:
		return
	if not _self._due(title):
		return
	var voice: AudioStreamPlayer3D = _self._vacant(_self._spatial)
	_self._sources[_self._spatial.find(voice)] = source
	voice.global_position = source.global_position
	_self._start(voice, title, db, pitch)

## Файл петли для собственного проигрывателя.
static func loop(title: String) -> AudioStream:
	return _self._stream(_self._files[title][0]) if _self else null

func _due(title: String) -> bool:
	if not _files.has(title):
		push_error("Нет звука %s" % title)
		return false
	if _clock - _last.get(title, -REPEAT) < REPEAT:
		return false
	_last[title] = _clock
	heard[title] = heard.get(title, 0) + 1
	return true

## Голос, который освободился раньше всех или освободится первым.
func _vacant(voices: Array) -> Node:
	var best: Node = voices[0]
	for voice in voices:
		if _ends.get(voice, 0.0) < _ends.get(best, 0.0):
			best = voice
	return best

## voice - AudioStreamPlayer или AudioStreamPlayer3D: общего предка у них нет.
func _start(voice: Node, title: String, db: float, pitch: float) -> void:
	var files: Array = _files[title]
	voice.stream = _stream(files.pick_random())
	voice.volume_db = db
	voice.pitch_scale = pitch * (randf_range(1.0 - SHIFT, 1.0 + SHIFT) if files.size() > 1 else 1.0)
	_ends[voice] = _clock + voice.stream.get_length() / voice.pitch_scale
	voice.play()

func _stream(path: String) -> AudioStream:
	if not _streams.has(path):
		var stream: AudioStream = load(path)
		_streams[path] = stream
		if _web and not AudioServer.is_stream_registered_as_sample(stream):
			AudioServer.register_stream_as_sample(stream)
			if stream.loop:
				JavaScriptBridge.eval("soundLoops.add(%d)" % roundi(stream.get_length() * 1000.0), true)
	return _streams[path]

# Кнопки всех окон озвучены здесь. Особые звуки (покупка, деталь) добавляются в своих окнах.

func _on_node_added(node: Node) -> void:
	var button := node as Button
	if not button or button.gui_input.is_connected(_on_button_input):
		return
	button.pressed.connect(func(): play("ui/click"))
	button.mouse_entered.connect(func(): if not button.disabled: play("ui/hover"))
	button.gui_input.connect(_on_button_input.bind(button))

## Нажатие на погасшую кнопку сигнала pressed не даёт.
func _on_button_input(event: InputEvent, button: Button) -> void:
	if button.disabled and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		play("garage/denied")
