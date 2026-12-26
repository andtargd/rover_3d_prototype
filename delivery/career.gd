class_name Career
extends RefCounted
## Прогресс на карте доставки: жетоны, купленные детали, своя машина. Хранится в user://career.cfg.
## На остальных картах все детали открыты.

static var path := "user://career.cfg" # тесты подменяют, чтобы не трогать прогресс игрока
const SECTION := "career"
const VERSION := 2           # 1 - колёс и моторов было по два класса
const START: BuildData = preload("res://data/builds/tricycle.tres")

## Вся кривая прогрессии: [свойство сборки, значение, цена, название], по возрастанию цены.
## Средний заказ приносит около 175 жетонов. Сначала цены растут на 150, дальше шаг увеличивается.
## Чего здесь нет, то бесплатно: детали трицикла, передний привод, место груза, укладки «Плоско» и «Кубом».
## Колёса покупаются классом и ставятся на любую ось.
const UPGRADES := [
	["wheel_count", 4, 400, "четыре колеса"],
	["engine", "car", 550, "легковой мотор"],
	["plough", "wedge", 700, "клин"],
	["wheel", "car", 850, "легковые колёса"],
	["layout", "split", 1000, "укладка по краям"],
	["steering", BuildData.Steering.FRONT_AND_REAR, 1150, "рулевые перед и зад"],
	["frame", "wide_light", 1300, "широкая рама"],
	["plough", "spikes", 1500, "шипы"],
	["layout", "high", 1750, "укладка горой"],
	["wheel", "jeep", 2000, "колёса джипа"],
	["drive", BuildData.Axles.ALL, 2300, "полный привод"],
	["engine", "jeep", 2650, "мотор джипа"],
	["plough", "scoop", 3050, "ковш"],
	["wheel_count", 6, 3500, "шесть колёс"],
	["frame", "long_heavy", 4000, "тяжёлая рама"],
]

var money := 0
var orders := 0              # сдано заказов за всё время
var build: BuildData = START # последняя сборка из купленных деталей
var _owned := {}             # номер строки UPGRADES -> true

func _init() -> void:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	money = maxi(int(file.get_value(SECTION, "money", 0)), 0)
	orders = maxi(int(file.get_value(SECTION, "orders", 0)), 0)
	var names: Array = file.get_value(SECTION, "owned", [])
	if int(file.get_value(SECTION, "version", 1)) < 2:
		# Прежние малые детали стали легковыми, большие - джиповыми. Малые были бесплатны.
		names = names.map(func(part): return str(part).replace(":big", ":jeep")) + ["wheel:car", "engine:car"]
	for i in UPGRADES.size():
		if _name(i) in names:
			_owned[i] = true
	var saved := BuildStore.read(file, START)
	if cost(saved) == 0:
		build = saved

func save() -> void:
	var file := ConfigFile.new()
	file.set_value(SECTION, "version", VERSION)
	file.set_value(SECTION, "money", money)
	file.set_value(SECTION, "orders", orders)
	file.set_value(SECTION, "owned", _owned.keys().map(_name))
	BuildStore.write(file, build)
	var error := file.save(path)
	if error:
		push_warning("Прогресс не сохранён: %s" % error_string(error))

## Начать сначала: без денег, на трицикле.
func reset() -> void:
	money = 0
	orders = 0
	build = START
	_owned.clear()
	save()

func earn(amount: int) -> void:
	money += amount
	orders += 1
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

## Купить всё, чего не хватает для сборки. false - мало жетонов.
func buy(wanted: BuildData) -> bool:
	var sum := cost(wanted)
	if sum > money:
		return false
	money -= sum
	for index in _parts(wanted):
		_owned[index] = true
	keep(wanted)
	return true

## Запомнить машину, если все детали куплены.
func keep(wanted: BuildData) -> void:
	if cost(wanted) == 0:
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
		var values: Array = wanted.axle_wheels() if property == "wheel" else [wanted.get(property)]
		return values.any(func(value): return _find(property, value) == i))

func _find(property: String, value: Variant) -> int:
	# Детали-ресурсы узнаются по имени файла.
	var key: Variant = value.resource_path.get_file().get_basename() if value is Resource else value
	if property.ends_with("_wheel"):
		property = "wheel"
	for i in UPGRADES.size():
		if UPGRADES[i][0] == property and typeof(UPGRADES[i][1]) == typeof(key) and UPGRADES[i][1] == key:
			return i
	return -1

func _name(index: int) -> String:
	return "%s:%s" % [UPGRADES[index][0], UPGRADES[index][1]]
