class_name WheelData
extends Resource
## Колесо. Подвеска задана в креплении оси: AxleData.

@export var title := ""
@export var radius := 0.35
@export var width := 0.22
@export var mass := 15.0
## Больше этой тяги одно ведущее колесо не передаёт, Н: полный привод раскрывает большой мотор.
@export var max_drive := 2100.0
