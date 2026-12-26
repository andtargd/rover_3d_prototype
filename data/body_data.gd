class_name BodyData
extends Resource
## Корпус: кабина и защита машины, водитель входит в массу. У каждой рамы свой, отдельно его не выбирают.
## Размеры свои: z - от переднего края кабины назад, y - от её пола. Куда их поставить, говорит рама.

@export var title := ""
@export var mass := 120.0
@export var center := Vector3(0, 0.3, 0.6)
@export var health := 100.0
@export var color := Color("8a4b2a")
@export var width := 1.0
@export var length := 1.0
## От пола кабины до верха крыши: над ней встаёт решётка с грузом, м.
@export var height := 1.3
## Где по бокам кабины висят зомби, z.
@export var side_grips: Array[float] = []
