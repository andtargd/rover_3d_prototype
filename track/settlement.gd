@tool
class_name Settlement
extends Node3D
## Посёлок: ровная площадь, дома по краю, мачта с названием. Высота узла - высота площади.
## Дома сами обходят дороги, поэтому посёлок можно двигать в редакторе вместе с концами дорог.

## Чем живёт город: от этого зависят особые постройки.
enum Style { PLAIN, OUTPOST, MOUNTAIN, SALT, SCRAP, DUNES, HIGHWAY }

@export var title := "Посёлок"
@export var color := Color("c23b22")
@export var radius := 24.0
@export var style := Style.PLAIN
## Надбавка к оплате ящиков за трудный подъезд: 0,2 - на пятую часть больше.
@export var hardship := 0.0
## Как сюда ехать: показывают карта и доска заказов.
@export var approach := ""

const YARD := 15.0           # м от центра: здесь берут и сдают заказы
const HOUSE_GAP := 8.0       # м от дома до оси дороги

## Площадь - это очень короткая и широкая дорога: рельеф ровняется тем же способом.
func square(surface: SurfaceData) -> Road:
	var road := Road.new()
	road.surface = surface
	road.width = radius * 2.0
	road.shoulder = 12.0
	road.curve = Curve3D.new()
	road.curve.add_point(position + Vector3.LEFT * 0.5)
	road.curve.add_point(position + Vector3.RIGHT * 0.5)
	return road

func has_point(point: Vector3) -> bool:
	return Vector2(point.x - global_position.x, point.z - global_position.z).length() < YARD

## Построить посёлок на готовом рельефе.
func build(track: Track) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = hash(title)
	var axes := PackedVector3Array()
	for road: Road in track.find_children("*", "Road"):
		for point in road.points():
			if Vector2(point.x - position.x, point.z - position.z).length() < radius + 12.0:
				axes.append(point)
	var free: Array[float] = []
	for i in 14:
		var angle := i * TAU / 14.0
		var at := position + Vector3(sin(angle), 0, cos(angle)) * (radius - 3.0)
		var clear := true
		for point in axes:
			clear = clear and Vector2(point.x - at.x, point.z - at.z).length() > HOUSE_GAP
		if clear:
			free.append(angle)
	for i in free.size():
		var at := Vector3(sin(free[i]), 0, cos(free[i])) * (radius - 3.0)
		var spot := _spot(track, at, free[i])
		if i == 0:
			_mast(spot)
			continue
		if style != Style.PLAIN and i % 3 == 1:
			_special(spot, random)
			continue
		match i % 4:
			1: _containers(spot, random)
			3: _tank(spot)
			_: _house(spot, random)
	_yard(track)

## Основание постройки: стоит на земле, фасад (-Z) смотрит на площадь.
func _spot(track: Track, at: Vector3, angle: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = Vector3(at.x, track.ground(position.x + at.x, position.z + at.z) - position.y, at.z)
	body.rotation.y = angle
	return body

func _house(body: Node3D, random: RandomNumberGenerator) -> void:
	var size := Vector3(random.randf_range(5.0, 6.5), random.randf_range(2.8, 4.2), random.randf_range(3.8, 4.8))
	var wall := Color("b98a5e").lerp(Color("8f6a4c"), random.randf())
	_solid(body, size + Vector3.UP, Vector3(0, size.y / 2.0 - 0.5, 0), wall)
	Look.box(body, Vector3(size.x + 0.7, 0.25, size.z + 0.7), Vector3(0, size.y + 0.1, 0), Color("6b3a22"))
	var front := -size.z / 2.0
	Look.box(body, Vector3(1.1, 2.0, 0.1), Vector3(-size.x * 0.25, 1.0, front - 0.03), Color("35261f"))
	Look.box(body, Vector3(1.3, 0.8, 0.1), Vector3(size.x * 0.22, 1.6, front - 0.03), Color("ffd88a"))
	Look.box(body, Vector3(size.x * 0.9, 0.12, 1.3), Vector3(0, 2.4, front - 0.6), color).rotation.x = -0.2

func _containers(body: Node3D, random: RandomNumberGenerator) -> void:
	_solid(body, Vector3(5.5, 2.8, 2.4), Vector3(0, 1.0, 0), color.darkened(0.25))
	_solid(body, Vector3(5.5, 2.4, 2.4), Vector3(random.randf_range(-0.8, 0.8), 3.6, 0), Color("7d4426"))
	for i in 3:
		_solid(body, Vector3(0.9, 0.9, 0.9), Vector3(-1.6 + i * 1.2, 0.4, -2.0), Color("d99a38"))

func _tank(body: Node3D) -> void:
	for x in [-1, 1]:
		for z in [-1, 1]:
			_solid(body, Vector3(0.25, 5.5, 0.25), Vector3(x * 1.3, 2.0, z * 1.3), Color("35261f"))
	_solid(body, Vector3(3.4, 2.4, 3.4), Vector3(0, 5.9, 0), Color("6f4a3a"))
	Look.box(body, Vector3(3.5, 0.4, 3.5), Vector3(0, 5.9, 0), color)

## Постройка, по которой узнают город.
func _special(body: Node3D, random: RandomNumberGenerator) -> void:
	match style:
		Style.OUTPOST: # вышка охраны за мешками
			for x in [-1, 1]:
				for z in [-1, 1]:
					_solid(body, Vector3(0.25, 8.0, 0.25), Vector3(x * 1.2, 3.4, z * 1.2), Color("4a3326"))
			_solid(body, Vector3(3.2, 0.2, 3.2), Vector3(0, 7.2, 0), Color("6b3a22"))
			Look.box(body, Vector3(3.2, 1.0, 0.12), Vector3(0, 7.8, -1.6), color)
			Look.box(body, Vector3(3.6, 0.2, 3.6), Vector3(0, 9.6, 0), Color("6b3a22"))
			_solid(body, Vector3(5.0, 0.9, 0.7), Vector3(0, 0.3, -2.8), Color("a08a5c"))
		Style.MOUNTAIN: # ветряк
			_solid(body, Vector3(0.6, 11.0, 0.6), Vector3(0, 5.0, 0), Color("cfc6b8"))
			for i in 3:
				var blade := Look.box(body, Vector3(0.45, 5.2, 0.12), Vector3(0, 10.4, -0.5), color.lightened(0.3))
				blade.rotation.z = i * TAU / 3.0 + 0.3
				blade.position += blade.basis.y * 2.6
			_solid(body, Vector3(3.0, 1.8, 3.0), Vector3(0, 0.6, 0), Color("7b7168"))
		Style.SALT: # отвалы соли
			for i in 3:
				var size := random.randf_range(2.2, 3.6)
				var at := Vector3((i - 1) * 2.8, size * 0.2, random.randf_range(-0.6, 0.6))
				_solid(body, Vector3(size, size * 0.7, size), at, Color("e8e2d8"))
				Look.box(body, Vector3(size * 0.6, size * 0.5, size * 0.6), at + Vector3.UP * size * 0.5, Color("f4efe6")).rotation.y = 0.6
		Style.SCRAP: # штабель битых машин
			for i in 3:
				_solid(body, Vector3(4.0, 1.0, 1.8), Vector3(random.randf_range(-0.4, 0.4), 0.3 + i * 1.1, 0), Color("7d4426").lerp(Color("5f6a6e"), random.randf()))
				Look.box(body, Vector3(1.9, 0.3, 1.5), Vector3(0, 0.95 + i * 1.1, 0), Color("35261f"))
			_solid(body, Vector3(1.6, 1.6, 1.6), Vector3(3.2, 0.5, 0.4), Color("7d4426"))
		Style.DUNES: # шатёр
			_solid(body, Vector3(5.0, 2.0, 4.0), Vector3(0, 0.7, 0), Color("cdb088"))
			for side in [-1, 1]:
				Look.box(body, Vector3(3.2, 0.15, 5.0), Vector3(side * 1.35, 2.45, 0), color if side > 0 else color.lightened(0.35)).rotation.z = -side * 0.55
			Look.box(body, Vector3(1.4, 1.6, 0.1), Vector3(0, 0.8, -2.03), Color("35261f"))
		Style.HIGHWAY: # обломок полотна на опоре и дорожный щит
			_solid(body, Vector3(1.2, 5.0, 1.2), Vector3(0, 1.8, 0), Color("8d8375"))
			_solid(body, Vector3(6.0, 0.6, 4.0), Vector3(0, 4.5, 0), Color("565049"))
			Look.box(body, Vector3(4.6, 1.6, 0.12), Vector3(0, 6.2, -1.6), color.darkened(0.2))
			Look.box(body, Vector3(3.4, 0.18, 0.05), Vector3(0, 6.4, -1.68), Color("efe3cf"))
			Look.box(body, Vector3(2.4, 0.18, 0.05), Vector3(-0.5, 5.9, -1.68), Color("efe3cf"))

## Мачта с флагом и названием видна издалека.
func _mast(body: Node3D) -> void:
	_solid(body, Vector3(1.6, 1.2, 1.6), Vector3(0, 0.1, 0), Color("6b3a22"))
	Look.box(body, Vector3(0.3, 16.0, 0.3), Vector3(0, 8.0, 0), Color("35261f"))
	Look.box(body, Vector3(4.0, 2.0, 0.1), Vector3(2.1, 14.8, 0), color)
	var label := Label3D.new()
	label.text = title
	label.position.y = 18.0
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 96
	label.outline_size = 24
	label.pixel_size = 0.03
	label.modulate = color.lightened(0.45)
	label.outline_modulate = Color("2a1810")
	body.add_child(label)

## Граница двора, где принимают заказы: низкие цветные плиты.
func _yard(track: Track) -> void:
	for i in 24:
		var angle := i * TAU / 24.0
		var at := Vector3(sin(angle), 0, cos(angle)) * YARD
		at.y = track.ground(position.x + at.x, position.z + at.z) - position.y
		Look.box(self, Vector3(1.6, 0.08, 0.35), at, color).rotation.y = angle

func _solid(body: Node3D, size: Vector3, at: Vector3, tint: Color) -> void:
	Look.box(body, size, at, tint)
	Look.collider(body, size, at)
