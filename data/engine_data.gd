class_name EngineData
extends Resource

@export var title := ""
@export var mass := 60.0
## Тяга на малой скорости, Н.
@export var max_force := 2800.0
## Мощность, Вт: с ростом скорости тяга падает как мощность / скорость.
@export var power := 16000.0
