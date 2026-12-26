class_name ResultPanel
extends CanvasLayer
## Итог заезда: время и довезённые ящики.

signal again_pressed
signal garage_pressed

func _ready() -> void:
	%Again.pressed.connect(func(): again_pressed.emit())
	%ToGarage.pressed.connect(func(): garage_pressed.emit())

func open(route: String, build: BuildData, time: float, boxes: int, broken := false, summary := "") -> void:
	%Title.text = "Машина сломана" if broken else "Доставлено" if boxes > 0 else "Заезд не засчитан"
	%Route.text = "%s, %s" % [route, build.title.to_lower()]
	%Boxes.text = summary if summary else "Ящики: %d из 4" % boxes
	%Time.text = ("Время: %02d:%04.1f" % [int(time) / 60, fmod(time, 60.0)]).replace(".", ",")
	show()
