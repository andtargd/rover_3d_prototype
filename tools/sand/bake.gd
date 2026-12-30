extends SceneTree
## Рисует текстуры песка: track/sand_grains.res и track/sand_ripples.res. Запускать после правок в этом файле:
## godot --headless --path . --script res://tools/sand/bake.gd

const SIDE := 256

func _init() -> void:
	ResourceSaver.save(ImageTexture.create_from_image(_grains()), "res://track/sand_grains.res", ResourceSaver.FLAG_COMPRESS)
	ResourceSaver.save(ImageTexture.create_from_image(_ripples()), "res://track/sand_ripples.res", ResourceSaver.FLAG_COMPRESS)
	quit()

## Зерно: наклоны песчинок, чаще небольшие. Обычные уменьшенные копии усредняют шум в ровное поле,
## поэтому здесь у каждой свой шум той же силы: зерно остаётся зерном на любом расстоянии.
func _grains() -> Image:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var data := PackedByteArray()
	var side := SIDE
	while side >= 1:
		for i in side * side * 2:
			data.append(clampi(roundi(random.randfn(127.5, 34.0)), 0, 255))
		@warning_ignore("integer_division")
		side /= 2
	return Image.create_from_data(SIDE, SIDE, true, Image.FORMAT_RG8, data)

## Рябь: rg - наклон мелкой, ba - крупной. Плитка бесшовная: шум взят на окружностях.
func _ripples() -> Image:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.012
	var data := PackedByteArray()
	for y in SIDE:
		for x in SIDE:
			var here := _height(noise, x, y)
			var right := _height(noise, x + 1, y) - here
			var down := _height(noise, x, y + 1) - here
			for slope: float in [right.x * 1.6, down.x * 1.6, right.y * 4.0, down.y * 4.0]:
				data.append(clampi(roundi((slope + 0.5) * 255.0), 0, 255))
	var image := Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_RGBA8, data)
	image.generate_mipmaps()
	return image

## Высота мелкой и крупной ряби: гребни поперёк ветра, волнистые, местами рвутся.
func _height(noise: FastNoiseLite, x: int, y: int) -> Vector2:
	var u := TAU * x / SIDE
	var v := TAU * y / SIDE
	var bend := noise.get_noise_3d(cos(u) * 60, sin(u) * 60, cos(v) * 60 + 300) + noise.get_noise_3d(sin(v) * 60, cos(u) * 60 + 900, sin(u) * 60)
	var gap := 0.55 + 0.45 * sin(noise.get_noise_3d(cos(u) * 90 + 500, sin(u) * 90, sin(v) * 90) * 7.0 + v)
	return Vector2(pow(0.5 + 0.5 * sin(v * 20.0 + bend * 3.2), 1.6) * gap, pow(0.5 + 0.5 * sin(v * 6.0 + u + bend * 3.5), 1.4))
