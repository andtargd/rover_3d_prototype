class_name PloughData
extends Resource
## Навеска спереди: клин, шипы или ковш.

enum Kind { WEDGE, SPIKES, SCOOP }

@export var title := ""
@export var note := ""
@export var kind := Kind.WEDGE
@export var mass := 60.0
## Насколько выступает вперёд, м.
@export var depth := 0.6
## Просвет под нижним краем, м: чем меньше, тем раньше цепляет подъёмы. На раме с длинным носом навеска поднята выше.
@export var clearance := 0.3
## От этой скорости удара зомби погибает, м/с.
@export var kill_speed := 7.0
## Доля удара, которая тормозит машину: 1 - как без навески.
@export var shock := 1.0
## Сколько зомби помещается.
@export var capacity := 0
