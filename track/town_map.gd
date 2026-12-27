@tool
class_name TownMap
extends Sandbox
## Карта с посёлками: песочница в середине, вокруг дороги к посёлкам, у каждой своё испытание - щель, песок, крутизна, прыжок, зомби.

## Поля холмиков за пределами песочницы: центр x, z, радиус поля, сколько холмиков.
var outer_humps: Array = []

func _prepare() -> void:
	super()
	for settlement in settlements():
		var square := settlement.square(PACKED)
		_lay_road(square)
		square.free()

func _decorate() -> void:
	for settlement in settlements():
		settlement.build(self)
	for ridge in find_children("*", "Ridge"):
		ridge.build(self)
	for highway in find_children("*", "Highway"):
		highway.build(self)
	super()

func _is_free(at: Vector3, margin: float) -> bool:
	for field in outer_humps:
		if Vector2(at.x - field[0], at.z - field[1]).length() < field[2] + 6.0:
			return false
	for ridge in _solid: # россыпь не загораживает щели и не лезет под хайвей
		if ridge is Ridge and Vector2(at.x - ridge.position.x, at.z - ridge.position.z).length() < ridge.wings + 4.0:
			return false
		if ridge is Highway:
			var local: Vector3 = ridge.to_local(at)
			if absf(local.x) < ridge.width and local.z < 8.0 and local.z > -ridge.length - 8.0:
				return false
	return super(at, margin)

var _solid: Array[Node] = []

func _enter_tree() -> void:
	_solid = find_children("*", "Ridge") + find_children("*", "Highway")
