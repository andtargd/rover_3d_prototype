class_name AxleData
extends Resource
## Крепление оси на раме: где стоит, какая подвеска, какое колесо входит в арку. Встаёт любое.

enum Kind { FORK, ARMS, BEAM } # вилка с одним колесом, независимая, неразрезной мост

@export var kind := Kind.ARMS
@export var z := 0.0
## Колесо большего радиуса в арку не входит: встаёт снаружи на проставках, а вилке удлиняют перья.
@export var arch := 0.55
## Спаренные колёса: с каждой стороны по два рядом. Тянут вдвое сильнее одного, весят вдвое больше.
@export var twin := false
## Во сколько раз больше тяги передают колёса на этой оси: у маслкара сзади самоблок и широкие ступицы.
@export var traction := 1.0
## Масса самой оси, если её ставят отдельно от рамы, кг.
@export var mass := 0.0
@export_group("Подвеска")
@export var travel := 0.25
## Н/м
@export var stiffness := 18000.0
## Н/(м/с)
@export var damping := 1700.0
## Стабилизатор: сила на метр разницы сжатия левого и правого колеса, Н/м. Меньше крен, но хуже огибает кочки.
@export var anti_roll := 0.0

func wheel_count() -> int:
	return 1 if kind == Kind.FORK else 2

## Во сколько раз больше тяги держит одна ступица, чем одно обычное колесо.
func drive_factor() -> float:
	return tyres() * traction

## Сколько колёс стоит рядом на одной ступице.
func tyres() -> int:
	return 2 if twin else 1
