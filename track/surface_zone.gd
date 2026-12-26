@tool
class_name SurfaceZone
extends Node3D
## Прямоугольный участок с другой поверхностью. Границы - по X и Z узла.

@export var surface: SurfaceData
@export var size := Vector2(20, 20)
@export var tint := Color("d9a860")

func contains(point: Vector3) -> bool:
	var local := to_local(point)
	return absf(local.x) <= size.x / 2.0 and absf(local.z) <= size.y / 2.0
