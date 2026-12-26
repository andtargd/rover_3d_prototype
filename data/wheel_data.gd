class_name WheelData
extends Resource

@export var title := ""
@export var radius := 0.35
@export var width := 0.22
@export var mass := 15.0
## Больше этой тяги одно ведущее колесо не передаёт, Н: полный привод раскрывает большой мотор.
@export var max_drive := 2100.0
@export_group("Подвеска")
@export var travel := 0.25
## Н/м
@export var stiffness := 18000.0
## Н/(м/с)
@export var damping := 1700.0
