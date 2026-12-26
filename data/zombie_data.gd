class_name ZombieData
extends Resource

@export var mass := 80.0
@export_group("Чувства")
@export var sight := 30.0
## Полный угол обзора, градусы.
@export var sight_angle := 120.0
## Слышит машину без газа и на полном газу, м.
@export var hearing_quiet := 8.0
@export var hearing_loud := 20.0
@export var wake_radius := 6.0
@export var notice_time := 0.6
## Бросает погоню, если столько секунд не видит и не слышит машину.
@export var give_up := 8.0
@export_group("Погоня")
@export var speed := 5.0
@export_group("Столкновение")
## Медленнее этого относительно машины - цепляется, быстрее - падает, м/с.
@export var grab_speed := 2.8
## От этой скорости удара погибает, м/с.
@export var kill_speed := 7.0
@export var ram_damage := 2.0
@export var down_time := 2.0
@export_group("На машине")
## Торможение ногами по земле, Н.
@export var drag := 220.0
@export var strike_time := 3.0
@export var strike_damage := 1.0
## Рывок машины, который начинает стряхивать, м/с². Поворот на пределе даёт около 9.
@export var shake_accel := 4.0
