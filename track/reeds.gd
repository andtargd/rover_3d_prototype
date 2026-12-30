class_name Reeds
extends Node3D
## Болотная трава: пучки на рельефе. Только вид, колёса проходят сквозь неё.

const DENSITY := 0.3         # пучков на м², если трава растёт сплошь
const THIN := 0.12           # такая доля пучков остаётся на середине дороги
const WAY := 7.0             # м от оси дороги: дальше трава обычная
const PATCH := 0.045         # частота пятен: где-то густо, где-то одна вода
const CHUNK := 40.0          # м: пучки рисуются кусками, дальние и те, что за спиной, пропускаются
const VIEW := 190.0          # м, дальше травы не видно
const STEEP := 0.8           # м на двух метрах: круче сухо
const BLADES := 7

static var _mesh: ArrayMesh

func _init(track: Track, spots: PackedVector2Array, ways: PackedVector2Array) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var random := RandomNumberGenerator.new()
	random.seed = 5
	var patches := FastNoiseLite.new()
	patches.seed = 21
	patches.frequency = PATCH
	var axis := {}               # клетка WAY × WAY -> точки оси дороги рядом
	for point in ways:
		for x in [-1, 0, 1]:
			for z in [-1, 0, 1]:
				axis.get_or_add(Vector2i((point / WAY).floor()) + Vector2i(x, z), []).append(point)
	var chunks := {}             # клетка CHUNK -> Array[Transform3D]
	for spot in spots:
		if absf(track.ground(spot.x + 1.0, spot.y) - track.ground(spot.x - 1.0, spot.y)) > STEEP or absf(track.ground(spot.x, spot.y + 1.0) - track.ground(spot.x, spot.y - 1.0)) > STEEP:
			continue
		var share := smoothstep(-0.25, 0.35, patches.get_noise_2dv(spot)) * DENSITY
		var near := WAY
		for point: Vector2 in axis.get(Vector2i((spot / WAY).floor()), []):
			near = minf(near, point.distance_to(spot))
		share *= lerpf(THIN, 1.0, smoothstep(WAY * 0.4, WAY, near))
		if random.randf() > share:
			continue
		var at := spot + Vector2(random.randf_range(-0.5, 0.5), random.randf_range(-0.5, 0.5))
		var tall := random.randf_range(0.55, 1.25)
		var turn := Basis(Vector3.UP, random.randf() * TAU).scaled(Vector3(1.0, tall, 1.0))
		chunks.get_or_add(Vector2i((at / CHUNK).floor()), []).append(Transform3D(turn, Vector3(at.x, track.ground(at.x, at.y) - 0.05, at.y)))
	for key: Vector2i in chunks:
		var tufts := MultiMesh.new()
		tufts.transform_format = MultiMesh.TRANSFORM_3D
		tufts.use_colors = true
		tufts.mesh = _tuft()
		tufts.instance_count = chunks[key].size()
		# Начало куска - его середина: от неё считается дальность.
		var middle: Vector3 = chunks[key][0].origin
		for i in tufts.instance_count:
			var place: Transform3D = chunks[key][i]
			place.origin -= middle
			tufts.set_instance_transform(i, place)
			tufts.set_instance_color(i, Color("6d7038").lerp(Color("a3924f"), random.randf()))
		var view := MultiMeshInstance3D.new()
		view.multimesh = tufts
		view.position = middle
		view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		view.visibility_range_end = VIEW
		add_child(view)

## Пучок: узкие листья врозь из одной точки, у корня темнее.
static func _tuft() -> ArrayMesh:
	if _mesh:
		return _mesh
	var random := RandomNumberGenerator.new()
	random.seed = 2
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for i in BLADES:
		var way := Vector3.FORWARD.rotated(Vector3.UP, (i + random.randf_range(-0.3, 0.3)) * TAU / BLADES)
		var side := way.cross(Vector3.UP) * 0.035
		var root := way * random.randf_range(0.02, 0.16)
		var tip := root + way * random.randf_range(0.1, 0.4) + Vector3.UP * random.randf_range(0.7, 1.1)
		points.append_array([root - side, root + side, tip])
		normals.append_array([Vector3.UP, Vector3.UP, Vector3.UP]) # освещается как земля, без тёмных изнанок
		colors.append_array([Color(0.45, 0.45, 0.45), Color(0.45, 0.45, 0.45), Color.WHITE])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := Look.flat(Color.WHITE)
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh.surface_set_material(0, material)
	return _mesh
