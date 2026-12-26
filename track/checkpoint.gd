class_name Checkpoint
extends Area3D
## Точка возврата по R. Машина встаёт здесь носом в -Z узла.

signal reached(checkpoint: Checkpoint)

@export var width := 9.0
@export var finish := false

func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	Look.collider(self, Vector3(width, 8.0, 1.5), Vector3.UP * 2.0)
	for side in [-1, 1]:
		Look.box(self, Vector3(0.12, 3.6, 0.12), Vector3(side * width / 2.0, 0.8, 0), Color("4a3326"))
		if not finish:
			Look.box(self, Vector3(0.7, 0.4, 0.04), Vector3(side * (width / 2.0 - 0.35), 2.3, 0), Color("c23b22"))
	if finish:
		for i in 10:
			var cell := width / 10.0
			Look.box(self, Vector3(cell, 0.5, 0.05), Vector3(-width / 2.0 + cell * (i + 0.5), 2.6, 0),
				Color("efe3cf") if i % 2 else Color("2a2320"))
	body_entered.connect(func(_body): reached.emit(self))
