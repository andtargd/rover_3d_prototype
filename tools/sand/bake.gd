extends SceneTree
## Рисует текстуры земли: песок (track/sand_grains.res, track/sand_ripples.res), трещины дороги (track/road_cracks.res)
## и пятна, которыми одна земля переходит в другую (track/land_patches.res). Запускать после правок в этом файле:
## godot --headless --path . --script res://tools/sand/bake.gd

const SIDE := 256
const CRACK_SIDE := 512
const CRACK_TILE := 5.0      # м, сторона плитки с трещинами; то же число в furrows.gdshaderinc
const PLATES := 10           # корок на сторону плитки

func _init() -> void:
	ResourceSaver.save(ImageTexture.create_from_image(_grains()), "res://track/sand_grains.res", ResourceSaver.FLAG_COMPRESS)
	ResourceSaver.save(ImageTexture.create_from_image(_ripples()), "res://track/sand_ripples.res", ResourceSaver.FLAG_COMPRESS)
	ResourceSaver.save(ImageTexture.create_from_image(_cracks()), "res://track/road_cracks.res", ResourceSaver.FLAG_COMPRESS)
	ResourceSaver.save(ImageTexture.create_from_image(_patches()), "res://track/land_patches.res", ResourceSaver.FLAG_COMPRESS)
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

## Потрескавшаяся корка: rg - наклон, b - насколько здесь трещина, a - оттенок корки.
func _cracks() -> Image:
	var bend := _wave(CRACK_SIDE, 0.022, 21)
	var bend_too := _wave(CRACK_SIDE, 0.022, 22)
	var width := _wave(CRACK_SIDE, 0.012, 23)
	var heights := PackedFloat32Array()
	var marks := PackedVector2Array()
	for y in CRACK_SIDE:
		for x in CRACK_SIDE:
			var at := Vector2(x, y) / CRACK_SIDE * PLATES
			at += Vector2(bend.get_pixel(x, y).r, bend_too.get_pixel(x, y).r) * 0.5
			var big := _plate(at, PLATES, 0)
			var small := _plate(at * 2.0, PLATES * 2, 7) # тонкие трещины внутри корок, не у каждой
			var gap := big.x * CRACK_TILE / PLATES
			var thin := small.x * CRACK_TILE / PLATES / 2.0
			var wide := lerpf(0.008, 0.022, width.get_pixel(x, y).r)
			var crack := 1.0 - smoothstep(wide * 0.4, wide * 1.5, gap)
			if big.y > 0.5:
				crack = maxf(crack, (1.0 - smoothstep(0.003, 0.012, thin)) * 0.6)
			heights.append(-0.02 * crack + 0.012 * exp(-gap / 0.05)) # края корки приподняты
			marks.append(Vector2(crack, big.y))
	var data := PackedByteArray()
	for y in CRACK_SIDE:
		for x in CRACK_SIDE:
			var here := y * CRACK_SIDE + x
			var right := heights[y * CRACK_SIDE + (x + 1) % CRACK_SIDE] - heights[here]
			var down := heights[(y + 1) % CRACK_SIDE * CRACK_SIDE + x] - heights[here]
			for part: float in [right / CRACK_TILE * CRACK_SIDE * 0.4 + 0.5, down / CRACK_TILE * CRACK_SIDE * 0.4 + 0.5, marks[here].x, marks[here].y]:
				data.append(clampi(roundi(part * 255.0), 0, 255))
	var image := Image.create_from_data(CRACK_SIDE, CRACK_SIDE, false, Image.FORMAT_RGBA8, data)
	image.generate_mipmaps()
	return image

## До ближайшего края корки (в клетках) и случайное число этой корки. count - клеток до повтора.
func _plate(at: Vector2, count: int, salt: int) -> Vector2:
	var cell := at.floor()
	var near := Vector2.ZERO
	var best := 99.0
	var spots: Array[Vector2] = []
	for y in range(-2, 3):
		for x in range(-2, 3):
			var there := cell + Vector2(x, y)
			var key := hash(Vector3i(posmod(int(there.x), count), posmod(int(there.y), count), salt))
			var spot := there + Vector2(0.12 + 0.76 * (key % 1009) / 1009.0, 0.12 + 0.76 * (key % 2003) / 2003.0)
			spots.append(spot)
			if at.distance_squared_to(spot) < best:
				best = at.distance_squared_to(spot)
				near = spot
	var edge := 99.0
	for spot in spots:
		if spot != near:
			edge = minf(edge, ((near + spot) / 2.0 - at).dot((spot - near).normalized()))
	var own := Vector3i(posmod(floori(near.x), count), posmod(floori(near.y), count), salt + 1)
	return Vector2(edge, (hash(own) % 997) / 997.0)

## Пятна: r - крупные, g - мелкие.
func _patches() -> Image:
	var big := _wave(SIDE, 0.022, 31)
	var small := _wave(SIDE, 0.05, 32)
	var data := PackedByteArray()
	for y in SIDE:
		for x in SIDE:
			data.append(big.get_pixel(x, y).r8)
			data.append(small.get_pixel(x, y).r8)
	var image := Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_RG8, data)
	image.generate_mipmaps()
	return image

## Бесшовный шум, растянутый на весь диапазон 0..1.
func _wave(side: int, frequency: float, number: int) -> Image:
	var noise := FastNoiseLite.new()
	noise.seed = number
	noise.frequency = frequency
	return noise.get_seamless_image(side, side)
