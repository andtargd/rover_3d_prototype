class_name BuildStore
## Последняя сборка в user://. Хранятся пути к деталям и номера вариантов, а не сам ресурс:
## правки баланса в data/ действуют и на сохранённую машину.

static var path := "user://last_build.cfg" # тесты подменяют, чтобы не трогать сборку игрока
const SECTION := "build"
const PARTS := {"frame": "frames", "front_wheel": "wheels", "middle_wheel": "wheels", "rear_wheel": "wheels",
	"engine": "engines", "layout": "layouts"} # деталь -> папка в data/
const OPTIONS := ["wheel_count", "drive", "steering", "cargo_place"]
const RENAMED := {"small.tres": "car.tres", "big.tres": "jeep.tres"} # колёса и моторы в старых сохранениях

static func save_build(build: BuildData) -> void:
	var file := ConfigFile.new()
	write(file, build)
	var error := file.save(path)
	if error:
		push_warning("Сборка не сохранена: %s" % error_string(error))

static func write(file: ConfigFile, build: BuildData) -> void:
	for key in PARTS:
		file.set_value(SECTION, key, build.get(key).resource_path)
	for key in OPTIONS:
		file.set_value(SECTION, key, build.get(key))
	file.set_value(SECTION, "plough", build.plough.resource_path if build.plough else "")

## Если файла нет или он не подходит к текущим деталям - вернуть запасную сборку.
static func load_build(fallback: BuildData) -> BuildData:
	var file := ConfigFile.new()
	return read(file, fallback) if file.load(path) == OK else fallback

static func read(file: ConfigFile, fallback: BuildData) -> BuildData:
	var build := BuildData.new()
	for key: String in PARTS:
		var part := _part(file, key, PARTS[key])
		# Раньше колесо было одно на все оси, а укладок две, и высокой больше нет.
		if not part and key.ends_with("_wheel"):
			part = _part(file, "wheel", "wheels")
		if not part and key == "layout" and file.has_section_key(SECTION, "cargo_high"):
			part = load("res://data/layouts/cube.tres")
		build.set(key, part)
		if not build.get(key): # нет файла или в нём деталь другого рода
			return fallback
	build.plough = _part(file, "plough", "ploughs") as PloughData # в старых сохранениях её нет
	for key in OPTIONS:
		var value: Variant = file.get_value(SECTION, key, null)
		if typeof(value) != typeof(build.get(key)):
			return fallback
		build.set(key, value)
	var valid: bool = build.wheel_count in [3, 4, 6] and build.drive in BuildData.Axles.values() \
		and build.steering in BuildData.Steering.values() and build.cargo_place in BuildData.CargoPlace.values()
	return build if valid and build.problem().is_empty() else fallback

static func _part(file: ConfigFile, key: String, folder: String) -> Resource:
	var part := str(file.get_value(SECTION, key, ""))
	part = part.get_base_dir().path_join(RENAMED.get(part.get_file(), part.get_file()))
	return load(part) if part.begins_with("res://data/%s/" % folder) and ResourceLoader.exists(part) else null
