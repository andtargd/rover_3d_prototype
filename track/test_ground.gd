@tool
class_name TestGround
extends Track
## Полигон этапа 1: подъёмы, косогор, проезды, два песка и болото. Скалы, зоны и точки стоят в сцене.
## На нём же держатся измерения в tests/.

const HILL_TOP := 6.0
const HILL_EDGE := -46.0     # z, где подъёмы выходят на вершину

## Обе для проб, впереди по сторонам от старта, дышлом туда же, куда смотрит машина: проехать мимо и сдать назад.
func carts() -> Array:
	return [[0, 8.0, -6.0, 0.0], [1, -8.0, -6.0, 0.0]]

func _shape(x: float, z: float) -> float:
	return maxf(_hill(x, z), _side_slope(x, z)) + _flat_dunes(x, z) + _rim(x, z)

## Холм на севере: слева направо подъёмы 15°, 22° и 30°.
func _hill(x: float, z: float) -> float:
	var angle := 15.0 + 7.0 * smoothstep(-7.0, -5.0, x) + 8.0 * smoothstep(5.0, 7.0, x)
	var up := HILL_TOP - (z - HILL_EDGE) * tan(deg_to_rad(angle))
	var down := HILL_TOP - (-54.0 - z) * tan(deg_to_rad(15.0))
	return clampf(minf(up, down), 0.0, HILL_TOP) * smoothstep(32.0, 20.0, absf(x))

## Косогор на востоке: ехать вдоль Z, склон поперёк. С юга на север 15°, 22°, 28°.
func _side_slope(x: float, z: float) -> float:
	var angle := 15.0 + 7.0 * smoothstep(12.0, 8.0, z) + 6.0 * smoothstep(-8.0, -12.0, z)
	var top := 14.0 * tan(deg_to_rad(angle))
	var up := (x - 34.0) * tan(deg_to_rad(angle))
	var down := top - (x - 52.0) * tan(deg_to_rad(14.0))
	return clampf(minf(up, down), 0.0, top) * smoothstep(44.0, 30.0, absf(z))

func _flat_dunes(x: float, z: float) -> float:
	var stations := 1.0 if Vector2(x, z).length() < 14.0 or (x < -28.0 and x > -58.0 and absf(z) < 20.0) else 0.0
	return _dunes(x, z) * lerpf(0.9, 0.15, stations)
