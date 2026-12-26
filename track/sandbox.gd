@tool
class_name Sandbox
extends RouteMap
## Песочница 420×420 м: свободная езда по дорогам, холмикам и мостам. Дороги правятся в sandbox.tscn, узлы Roads/*.

## Поля холмиков: центр x, z, радиус поля, сколько холмиков.
const HUMPS := [[-38.0, -100.0, 26.0, 14], [-45.0, 95.0, 32.0, 20], [45.0, 40.0, 24.0, 12], [135.0, -20.0, 16.0, 7]]

func _init() -> void:
	map_half = 210
	hills = [
		[100.0, -76.0, 18.0, 50.0, 14.0],   # большая гора с серпантином
		[-105.0, -100.0, 6.0, 26.0, 7.0],
		[-135.0, 80.0, 5.0, 24.0, 6.0],
		[45.0, 118.0, 6.0, 24.0, 6.0],
		[45.0, -45.0, 4.0, 20.0, 5.0],
	]
	scatter_rocks = 170
	scatter_debris = 60
	scatter_view = 220.0
	_add_humps(HUMPS, 5)

func _add_humps(fields: Array, seed_number: int) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = seed_number
	for field in fields:
		for i in field[3]:
			var at: Vector2 = Vector2.from_angle(random.randf_range(-PI, PI)) * sqrt(random.randf()) * field[2]
			hills.append([field[0] + at.x, field[1] + at.y, 0.5, random.randf_range(6.0, 9.0), random.randf_range(1.8, 3.2)])

## На полях холмиков скал нет: там прыгают.
func _is_free(at: Vector3, margin: float) -> bool:
	for field in HUMPS:
		if Vector2(at.x - field[0], at.z - field[1]).length() < field[2] + 6.0:
			return false
	return super(at, margin)
