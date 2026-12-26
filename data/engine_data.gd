class_name EngineData
extends Resource

@export var title := ""
@export var mass := 60.0
## Тяга на малой скорости, Н.
@export var max_force := 2800.0
## Мощность, Вт: с ростом скорости тяга падает как мощность / скорость.
@export var power := 16000.0
@export_group("Звук")
## Начало имён в sounds/engine; высота тона меньше единицы - мотор ниже и крупнее.
@export var voice := ""
@export var pitch := 1.0

## Сторона мотора, м.
func size() -> float:
	return 0.32 + mass / 600.0
