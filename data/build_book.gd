class_name BuildBook
extends RefCounted
## Память гаража: последняя машина на каждой раме и сборки, которым игрок дал имя.
## У свободных карт она лежит в BuildStore, у доставки машины по рамам помнит Career; имена общие.

const MOST := 20             # своих сборок с именами
const NAME_LENGTH := 24

var named: Array[BuildData] = []
var _frames := {}            # рама -> BuildData

func of(frame: FrameData) -> BuildData:
	return _frames.get(frame)

func remember(build: BuildData) -> void:
	if build.is_whole():
		_frames[build.frame] = build.duplicate()

func forget_frames() -> void:
	_frames.clear()

## Сохранить под именем; такое же имя перезаписывается. false - места больше нет.
func put(title: String, build: BuildData) -> bool:
	var copy: BuildData = build.duplicate()
	copy.title = title
	copy.character = "собрана в гараже"
	for i in named.size():
		if named[i].title == title:
			named[i] = copy
			return true
	if named.size() >= MOST:
		return false
	named.append(copy)
	return true

## Свободное имя для машины на этой раме: «Джип 2».
func free_name(frame: FrameData) -> String:
	var number := 1
	while named.any(func(b): return b.title == "%s %d" % [frame.title, number]):
		number += 1
	return "%s %d" % [frame.title, number]

func write(file: ConfigFile) -> void:
	for frame: FrameData in _frames:
		BuildStore.write(file, _frames[frame], "frame_" + frame.resource_path.get_file().get_basename())
	for i in named.size():
		BuildStore.write(file, named[i], "named_%d" % i)
		file.set_value("named_%d" % i, "title", named[i].title)

func read(file: ConfigFile) -> void:
	for section in file.get_sections():
		if not (section.begins_with("frame_") or section.begins_with("named_")):
			continue
		var build := BuildStore.read(file, null, section)
		if not build: # деталь исчезла из игры
			continue
		if section.begins_with("frame_"):
			_frames[build.frame] = build
		elif named.size() < MOST:
			build.title = str(file.get_value(section, "title", build.frame.title)).left(NAME_LENGTH)
			build.character = "собрана в гараже"
			named.append(build)
