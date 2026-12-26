@tool
class_name DeliveryMap
extends Sandbox
## Карта доставки 600×600 м: песочница в середине, вокруг внешнее кольцо дорог и четыре посёлка.
## Дороги и посёлки правятся в delivery.tscn, узлы Roads/* и Settlements/*.

const OUTER_HUMPS := [[-215.0, -120.0, 14.0, 6], [195.0, 60.0, 16.0, 8], [-20.0, 252.0, 16.0, 8], [30.0, -240.0, 16.0, 8]]

func _init() -> void:
	super()
	map_half = 300
	hills.append_array([
		[215.0, -225.0, 34.0, 88.0, 12.0],   # плато Верхнего
		[-262.0, -60.0, 5.0, 30.0, 9.0],
		[-190.0, 40.0, 5.0, 26.0, 7.0],
		[-120.0, 255.0, 6.0, 28.0, 8.0],
		[120.0, 250.0, 5.0, 26.0, 7.0],
		[268.0, 60.0, 5.0, 28.0, 8.0],
		[200.0, -50.0, 5.0, 24.0, 6.0],
		[-120.0, -245.0, 6.0, 30.0, 8.0],
	])
	_add_humps(OUTER_HUMPS, 9)
	scatter_rocks = 320
	scatter_debris = 110

func _prepare() -> void:
	super()
	for settlement in settlements():
		var square := settlement.square(PACKED)
		_lay_road(square)
		square.free()

func _decorate() -> void:
	for settlement in settlements():
		settlement.build(self)
	super()

func _is_free(at: Vector3, margin: float) -> bool:
	for field in OUTER_HUMPS:
		if Vector2(at.x - field[0], at.z - field[1]).length() < field[2] + 6.0:
			return false
	return super(at, margin)
