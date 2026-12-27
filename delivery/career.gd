class_name Career
extends RefCounted
## Прогресс на карте доставки: жетоны, купленные детали, своя машина. Хранится в user://career.cfg.
## На остальных картах все детали открыты.

static var path := "user://career.cfg" # тесты подменяют, чтобы не трогать прогресс игрока
const SECTION := "career"
const VERSION := 4           # 1 - колёс и моторов было по два класса, 2 - рамы были плитами трёх размеров,
                             # 3 - привод и руль выбирались из двух вариантов
const EXTRA := "extra"       # ось, которой у рамы не было, или которую она сама не вела или не поворачивала
const START: BuildData = preload("res://data/builds/tuktuk.tres")

## Вся кривая прогрессии: [свойство сборки, значение, цена, название], по возрастанию цены.
## Средний заказ приносит около 200 жетонов.
## Чего здесь нет, то бесплатно: детали тук-тука, родной привод и руль.
## Отсек идёт с рамой: куплена рама - ставь его на любую другую.
## Колёса, моторы, привод, тяги и третья ось покупаются один раз и встают на любую раму.
const UPGRADES := [
	["plough", "wedge", 400, "клин"],
	["frame", "sedan", 450, "рама седана"],
	["frame", "jeep", 600, "рама джипа"],
	["wheel", "car", 700, "легковые колёса"],
	["frame", "kei", 800, "рама кей-трака"], # 12 ящиков на любой лёгкой раме: лучшая ранняя покупка
	["engine", "car", 900, "легковой мотор"], # в тук-туке он сразу ускоряет рейсы на четверть, поэтому дороже колёс
	["frame", "buggy", 1000, "рама багги"],
	["plough", "spikes", 1150, "шипы"],
	["frame", "muscle", 1250, "рама маслкара"],
	["steering", EXTRA, 1400, "рулевые тяги"],
	["axle", EXTRA, 1550, "третья ось"],
	["wheel", "jeep", 1700, "колёса джипа"],
	["drive", EXTRA, 2000, "привод на любую ось"],
	["engine", "jeep", 2200, "мотор V8"],
	["plough", "scoop", 2400, "ковш"],
	["frame", "pickup", 2800, "рама пикапа"],  # отсеки пикапа и автобуса зарабатывают больше всех, поэтому дороже
	["frame", "apc", 3500, "рама БТРа"],
	["frame", "bus", 3800, "рама автобуса"],
	["engine", "diesel", 4000, "дизель"],
]
const BUY_ORDER := ["frame", "axle", "wheel", "engine", "drive", "steering", "plough"] # чего не хватает, предлагается в этом порядке
## Прогресс версии 2: рамы стали другими, за исчезнувшие детали возвращаются жетоны.
const OLD_NAMES := {"frame:wide_light": "frame:jeep", "frame:long_heavy": "frame:pickup"}
const RENAMED_4 := {"drive:2": "drive:extra", "steering:1": "steering:extra"}
const REFUNDS := {"wheel_count:4": 400, "wheel_count:6": 3500, "layout:split": 1000, "layout:high": 1750}

var money := 0
var orders := 0              # сдано заказов за всё время
var build: BuildData = START # последняя сборка из купленных деталей
var book := BuildBook.new()  # какая машина осталась на каждой купленной раме
var _owned := {}             # номер строки UPGRADES -> true

func _init() -> void:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	money = maxi(int(file.get_value(SECTION, "money", 0)), 0)
	orders = maxi(int(file.get_value(SECTION, "orders", 0)), 0)
	var names: Array = file.get_value(SECTION, "owned", [])
	var version := int(file.get_value(SECTION, "version", 1))
	if version < 2:
		# Прежние малые детали стали легковыми, большие - джиповыми. Малые были бесплатны.
		names = names.map(func(part): return str(part).replace(":big", ":jeep")) + ["wheel:car", "engine:car"]
	if version < 3:
		for part in names:
			money += REFUNDS.get(str(part), 0)
		names = names.map(func(part): return OLD_NAMES.get(str(part), part))
	names = names.map(func(part): return RENAMED_4.get(str(part), part))
	for i in UPGRADES.size():
		if _name(i) in names:
			_owned[i] = true
	var saved := BuildStore.read(file, START)
	if cost(saved) == 0:
		build = saved
	book.read(file)
	if version < VERSION:
		save() # жетоны возвращаются один раз

func save() -> void:
	var file := ConfigFile.new()
	file.set_value(SECTION, "version", VERSION)
	file.set_value(SECTION, "money", money)
	file.set_value(SECTION, "orders", orders)
	file.set_value(SECTION, "owned", _owned.keys().map(_name))
	BuildStore.write(file, build)
	book.write(file)
	var error := file.save(path)
	if error:
		push_warning("Прогресс не сохранён: %s" % error_string(error))

## Начать сначала: без денег, на тук-туке.
func reset() -> void:
	money = 0
	orders = 0
	build = START
	_owned.clear()
	book.forget_frames()
	save()

func earn(amount: int) -> void:
	money += amount
	orders += 1
	save()

## Чит: жетоны без заказа.
func gift(amount: int) -> void:
	money += amount
	save()

## Чит: купить всё бесплатно.
func unlock_all() -> void:
	for i in UPGRADES.size():
		_owned[i] = true
	save()

## Цена варианта; 0 - уже куплен или бесплатный.
func price(property: String, value: Variant) -> int:
	var index := _find(property, value)
	return 0 if index < 0 or _owned.has(index) else UPGRADES[index][2]

## Сколько стоят все некупленные детали сборки.
func cost(wanted: BuildData) -> int:
	var sum := 0
	for index in _parts(wanted):
		if not _owned.has(index):
			sum += UPGRADES[index][2]
	return sum

## Строки UPGRADES, которых не хватает сборке, в порядке BUY_ORDER.
func missing(wanted: BuildData) -> Array:
	var list := _parts(wanted).filter(func(i): return not _owned.has(i))
	list.sort_custom(func(a, b):
		var place_a := BUY_ORDER.find(UPGRADES[a][0])
		var place_b := BUY_ORDER.find(UPGRADES[b][0])
		return a < b if place_a == place_b else place_a < place_b)
	return list

## Что покупать следующим: первая недостающая деталь, на которую хватает жетонов, иначе просто первая.
func next_part(wanted: BuildData) -> Array:
	var list := missing(wanted)
	if list.is_empty():
		return []
	for index in list:
		if UPGRADES[index][2] <= money:
			return UPGRADES[index]
	return UPGRADES[list[0]]

## Купить одну недостающую деталь. false - мало жетонов.
func buy(wanted: BuildData) -> bool:
	var part := next_part(wanted)
	if part.is_empty() or part[2] > money:
		return false
	money -= part[2]
	_owned[UPGRADES.find(part)] = true
	keep(wanted)
	save()
	return true

## Запомнить машину, если она собрана и все детали куплены.
func keep(wanted: BuildData) -> void:
	if wanted.is_whole() and cost(wanted) == 0:
		build = wanted.duplicate() # гараж правит свою копию на ходу
		save()

## Самое дешёвое из некупленного: к чему копить.
func goal() -> String:
	for i in UPGRADES.size():
		if not _owned.has(i):
			return "Дальше: %s, %d" % [UPGRADES[i][3], UPGRADES[i][2]]
	return "Все улучшения куплены"

## «1 жетон», «3 жетона», «25 жетонов».
static func amount(number: int) -> String:
	var tail := number % 100
	var last := number % 10
	if last == 1 and tail != 11:
		return "%d жетон" % number
	return "%d %s" % [number, "жетона" if last in [2, 3, 4] and tail not in [12, 13, 14] else "жетонов"]

## Строки UPGRADES, которые есть в сборке.
func _parts(wanted: BuildData) -> Array:
	return range(UPGRADES.size()).filter(func(i):
		var property: String = UPGRADES[i][0]
		if UPGRADES[i][1] is String and UPGRADES[i][1] == EXTRA:
			return wanted.has_extra() if property == "axle" else wanted.foreign(property) != 0
		var values: Array = [wanted.get(property)]
		if property == "wheel":
			values = wanted.axle_wheels()
		elif property == "frame":
			values = [wanted.frame, wanted.bay]
		return values.any(func(value): return _find(property, value) == i))

func _find(property: String, value: Variant) -> int:
	# Детали-ресурсы узнаются по имени файла.
	var key: Variant = value.resource_path.get_file().get_basename() if value is Resource else value
	if property.ends_with("_wheel"):
		property = "wheel"
	elif property == "bay":
		property = "frame"
	for i in UPGRADES.size():
		if UPGRADES[i][0] == property and typeof(UPGRADES[i][1]) == typeof(key) and UPGRADES[i][1] == key:
			return i
	return -1

func _name(index: int) -> String:
	return "%s:%s" % [UPGRADES[index][0], UPGRADES[index][1]]
