class_name FrameData
extends Resource

@export var title := ""
@export var length := 2.0
@export var width := 1.4
@export var mass := 250.0
## Во сколько ярусов рама держит ящики в доставке.
@export_range(1, 5) var tiers := 2
## Сопротивление воздуха, Н/(м/с)²: вместе с мощностью задаёт максимальную скорость.
@export var air_drag := 3.0
@export var color := Color("8a4b2a")
