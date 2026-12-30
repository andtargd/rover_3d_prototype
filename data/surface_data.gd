@tool
class_name SurfaceData
extends Resource

@export var title := ""
## Коэффициент сцепления μ.
@export var grip := 1.2
## Сопротивление качению для колеса радиусом 0,35 м, доля от нагрузки.
@export var rolling := 0.02
## Насколько большие колёса легче катятся: 0 - размер не важен.
@export var radius_effect := 0.0
@export_group("Вязкая: песок и болото")
## Сопротивление ведущему колесу, доля от нагрузки: x - мото, y - легковое, z - джип. Если задано, rolling не действует.
@export var driven_drag := Vector3.ZERO
## То же для неведущего. Оно зарывается: его сопротивление сцеплением не ограничено.
@export var idle_drag := Vector3.ZERO
## На сколько колесо проваливается, м: x - мото, y - легковое, z - джип. Просвет меньше на столько же. Есть и у обочины, хотя она не вязкая.
@export var sink := Vector3.ZERO
## Мокрая: блестит, стоят лужи и трава, вместо пыли летят брызги.
@export var wet := false
## За сколько секунд затягивается след колеса; 0 - остаётся.
@export var heal := 0.0
## Какая доля глубины следа остаётся потом: болото смыкается, песок осыпается не до конца.
@export var heal_left := 0.0
@export_group("")

## Цвет земли. У дороги, обочины и песков чем глубже, тем темнее (Track.LAND).
@export var tint := Color("a87a52")
@export var dust := Color(0.72, 0.52, 0.36, 0.6)

## Вязнут ли здесь колёса: решают их размер и привод.
func is_soft() -> bool:
	return idle_drag != Vector3.ZERO

## На сколько песок насыпан выше твёрдой земли, м: на глубину самого узкого колеса, поэтому ниже дороги не уходит никто. Болото не насыпано.
func pile() -> float:
	return 0.0 if wet else sink.x

func rolling_for(wheel: WheelData, driven: bool) -> float:
	if is_soft():
		return (driven_drag if driven else idle_drag)[wheel.size_class()]
	return rolling * pow(0.35 / wheel.radius, radius_effect)

## Имя файла: по нему поверхность узнают карта, звук, раскраска и расчёт дорог.
func key() -> String:
	return resource_path.get_file().get_basename()
