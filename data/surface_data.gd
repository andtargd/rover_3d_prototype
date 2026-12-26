class_name SurfaceData
extends Resource

@export var title := ""
## Коэффициент сцепления μ.
@export var grip := 1.2
## Сопротивление качению для колеса радиусом 0,35 м, доля от нагрузки.
@export var rolling := 0.02
## Насколько большие колёса легче катятся: 0 - размер не важен.
@export var radius_effect := 0.0

@export var dust := Color(0.72, 0.52, 0.36, 0.6)

func rolling_for(radius: float) -> float:
	return rolling * pow(0.35 / radius, radius_effect)
