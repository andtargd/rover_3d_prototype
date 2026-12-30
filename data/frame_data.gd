class_name FrameData
extends Resource
## Рама - основа машины: размер, оси, место мотора и груза. Концепт: docs/tz_3_frames.md.
## Высоты считаются от земли, когда на раме стоят колёса радиуса design_radius; с другими машина выше или ниже.
## z: 0 - середина базы, нос смотрит в минус.

@export var title := ""
@export var width := 1.8
## Края машины без навески, м.
@export var nose := -1.9
@export var tail := 2.0
@export var design_radius := 0.55
## Корпус: кабина с водителем. Он часть рамы и отдельно не меняется.
@export var body: BodyData
## Масса рамы с капотом и крыльями: корпус, отсек, мотор и колёса считаются отдельно.
@export var mass := 250.0
@export var center := Vector3(0, 0.6, 0)
## Сопротивление воздуха, Н/(м/с)²: вместе с мощностью задаёт максимальную скорость.
@export var air_drag := 3.0
## На скорости руль ограничен таким боковым ускорением, м/с²: узкую машину берегут от опрокидывания.
@export var turn_accel := 7.5
## Водитель отклоняется против крена, Н·м: лёгкой узкой машине это заметно помогает устоять.
@export var balance := 0.0
## Оси спереди назад.
@export var axles: Array[AxleData] = []
## Место под третью ось между ними; пусто - её не поставить.
@export var spare_axle: AxleData
## Капот, крылья, борта: всё, кроме кабины.
@export var color := Color("8a4b2a")
## Просвет под рамой на колёсах design_radius, м.
@export var clearance := 0.5
@export_group("Родное")
## Самый большой мотор, под который сделаны место и подвеска. Больший торчит, меньший болтается.
@export var own_engine: EngineData
## Самый маленький родной; пусто - любой крупнее Blueprint.LOOSE от большого. Меньший притянут ремнями.
@export var least_engine: EngineData
## Оси, которые рама ведёт и поворачивает без переделок.
@export_flags("Перед:1", "Середина:2", "Зад:4") var own_drive := 4
@export_flags("Перед:1", "Середина:2", "Зад:4") var own_steering := 1
@export_group("Места")
## Середина места мотора: высота от земли и z.
@export var engine_at := Vector3(0, 0.8, -1.2)
## Мотор стоит под отсеком: большой поднимает платформу с грузом.
@export var engine_below := false
## Мотор стоит под кабиной: большой поднимает её вместе с водителем.
@export var engine_under_cab := false
## Где начинается кабина: z переднего края и высота пола.
@export var cab_front := -0.6
@export var cab_height := 0.77
## Пол отсека: высота и z переднего края изнутри. Длинный чужой свисает сзади.
@export var bed_height := 0.9
@export var bed_front := 0.7
## Место для крюка-кошки на капоте, если крыша занята решёткой с грузом: высота от земли и z. Ноль - капота нет.
@export var hood := Vector2.ZERO
## Отсек, с которым рама продаётся.
@export var own_bay: BayData

const HUB_Y := -0.08         # высота ступицы на ровном месте в координатах машины

func length() -> float:
	return tail - nose

## Биты осей, которые есть у рамы без добавленной третьей: BuildData.Axle.
func axle_mask() -> int:
	return 7 if axles.size() == 3 else 5

## Родные ведущие или рулевые оси.
func own(property: String) -> int:
	return own_drive if property == "drive" else own_steering

## Высота от земли -> y в координатах машины.
func level(height: float) -> float:
	return height - design_radius + HUB_Y
