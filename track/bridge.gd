@tool
class_name Bridge
extends StaticBody3D
## Мост из ржавых листов без перил. Концы опускаются на рельеф, длина - вдоль Z узла.

@export var length := 16.0
@export var width := 3.2
## Опоры посередине; под мостом с проездом они не нужны.
@export var pillars := true

const THICKNESS := 0.35

func _ready() -> void:
	Look.collider(self, Vector3(width, THICKNESS, length), Vector3.DOWN * THICKNESS / 2.0)
	var planks := int(length / 1.0)
	for i in planks:
		var z := -length / 2.0 + (i + 0.5) * length / planks
		Look.box(self, Vector3(width, THICKNESS, length / planks - 0.05), Vector3(0, -THICKNESS / 2.0, z),
			Color("7a4326").darkened(0.12 * (i % 3)))
	for side in [-1, 1]:
		Look.box(self, Vector3(0.18, 0.3, length), Vector3(side * width / 2.0 * 0.8, -THICKNESS - 0.15, 0), Color("3b2a22"))
		if pillars:
			Look.box(self, Vector3(0.2, 6.0, 0.2), Vector3(side * width / 2.0 * 0.8, -3.2, 0), Color("3b2a22"))

func fit(track: Track) -> void:
	var ahead := -global_basis.z * length / 2.0
	var a := global_position + ahead
	var b := global_position - ahead
	a.y = track.ground(a.x, a.z) + 0.04
	b.y = track.ground(b.x, b.z) + 0.04
	look_at_from_position((a + b) / 2.0, a)
