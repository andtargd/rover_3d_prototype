@tool
class_name Road
extends Path3D
## Дорога по кривой: рельеф подстраивается под её высоту, поверхность красится по ширине.

@export var surface: SurfaceData
@export var width := 8.0
## Ширина откоса, на котором дорога переходит в окружающий рельеф.
@export var shoulder := 6.0
## Поперечный уклон, градусы: плюс - правый край выше.
@export var bank := 0.0
## Неровности на дороге: полная высота кочек, м.
@export var bumps := 0.0

## Не дорога, а просто такое место: расчёт дорог его не видит, табличек там нет.
@export var wild := false

const STEP := 2.5

func points() -> PackedVector3Array:
	curve.bake_interval = STEP
	var list := PackedVector3Array()
	for point in curve.get_baked_points():
		list.append(position + point)
	return list
