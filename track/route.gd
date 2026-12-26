class_name Route
extends Node3D
## Маршрут: дочерние точки по порядку, первая - старт, последняя - финиш.

@export var title := ""

func checkpoints() -> Array[Checkpoint]:
	var list: Array[Checkpoint] = []
	for node in get_children():
		if node is Checkpoint:
			list.append(node)
	return list
