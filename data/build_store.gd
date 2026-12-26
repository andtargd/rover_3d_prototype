class_name BuildStore
## Последняя сборка в user://. Хранятся пути к деталям и номера вариантов, а не сам ресурс:
## правки баланса в data/ действуют и на сохранённую машину.

static var path := "user://last_build.cfg" # тесты подменяют, чтобы не трогать сборку игрока
const SECTION := "build"
const PARTS := {"frame": "frames", "bay": "bays", "front_wheel": "wheels", "middle_wheel": "wheels", "rear_wheel": "wheels",
	"engine": "engines"} # деталь -> папка в data/
const OPTIONS := {"drive": "driven", "steering": "steered"} # маски осей: BuildData.Axle
const RENAMED := { # детали в старых сохранениях
	"small.tres": "car.tres", "big.tres": "jeep.tres",
	"short.tres": "tuktuk.tres", "wide_light.tres": "jeep.tres", "long_heavy.tres": "apc.tres",
}

static func save_build(build: BuildData) -> void:
	var file := ConfigFile.new()
	write(file, build)
	var error := file.save(path)
	if error:
		push_warning("Сборка не сохранена: %s" % error_string(error))

static func write(file: ConfigFile, build: BuildData) -> void:
	for key in PARTS:
		if build.get(key): # у двухосной рамы средних колёс может не быть
			file.set_value(SECTION, key, build.get(key).resource_path)
	for key: String in OPTIONS:
		file.set_value(SECTION, OPTIONS[key], build.get(key))
	file.set_value(SECTION, "third_axle", build.has_extra())
	file.set_value(SECTION, "plough", build.plough.resource_path if build.plough else "")

## Если файла нет или он не подходит к текущим деталям - вернуть запасную сборку.
static func load_build(fallback: BuildData) -> BuildData:
	var file := ConfigFile.new()
	return read(file, fallback) if file.load(path) == OK else fallback

static func read(file: ConfigFile, fallback: BuildData) -> BuildData:
	var build := BuildData.new()
	for key: String in PARTS:
		var part := _part(file, key, PARTS[key])
		# Раньше колесо было одно на все оси.
		if not part and key.ends_with("_wheel"):
			part = _part(file, "wheel", "wheels")
		build.set(key, part)
		if not part and key == "bay": # раньше он шёл только с рамой
			build.bay = build.frame.own_bay
		if not build.get(key) and key != "middle_wheel": # нет файла или в нём деталь другого рода
			return fallback
	build.third_axle = file.get_value(SECTION, "third_axle", false) is bool and file.get_value(SECTION, "third_axle", false)
	if build.has_middle() and not build.middle_wheel:
		build.middle_wheel = build.rear_wheel
	build.plough = _part(file, "plough", "ploughs") as PloughData # в старых сохранениях её нет
	for key: String in OPTIONS:
		var value: Variant = _axles(file, key, build.frame)
		if typeof(value) != TYPE_INT:
			return fallback
		build.set(key, value if value & build.axle_mask() else build.frame.own(key))
	return build

## Ведущие или рулевые оси; null - записано что-то другое.
static func _axles(file: ConfigFile, key: String, frame: FrameData) -> Variant:
	if file.has_section_key(SECTION, OPTIONS[key]):
		return file.get_value(SECTION, OPTIONS[key])
	# Раньше был выбор из двух: привод 1 - зад, 2 - все; рулевые 0 - перед, 1 - перед и зад.
	match file.get_value(SECTION, key, null):
		2 when key == "drive": return frame.axle_mask()
		1 when key == "steering": return BuildData.Axle.FRONT | BuildData.Axle.REAR
		0, 1: return frame.own(key)
	return null

static func _part(file: ConfigFile, key: String, folder: String) -> Resource:
	var part := str(file.get_value(SECTION, key, ""))
	part = part.get_base_dir().path_join(RENAMED.get(part.get_file(), part.get_file()))
	return load(part) if part.begins_with("res://data/%s/" % folder) and ResourceLoader.exists(part) else null
