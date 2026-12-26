class_name LayoutData
extends Resource
## Укладка: где на раме стоят ящики и сколько их. Ящики всегда по два в ряд, ряды идут вдоль рамы.

const STEP := 0.48           # м между центрами соседних ящиков
const WALL := 0.08           # толщина борта, м
const CAB := 0.25            # м рамы, которые плоская укладка оставляет кабине

@export var title := ""
@export var note := ""
## Рядов вдоль рамы; 0 - сколько влезет.
@export var rows := 2
## Рядов на маршрутах, где ящиков всего четыре; 0 - как обычно.
@export var race_rows := 0
## Ярусов; 0 - сколько держит рама.
@export var tiers := 0
@export var extra_tiers := 0
## Два кузова по краям рамы, rows рядов в каждом.
@export var split := false
## Можно ли сдвинуть кузов вперёд или назад.
@export var movable := true
## Высота борта, м.
@export var wall := 0.24

## Сколько рядов в одном кузове.
func rows_for(frame: FrameData, race := false) -> int:
	if race and race_rows > 0:
		return race_rows
	return rows if rows > 0 else floori((frame.length - 2.0 * WALL - CAB - 0.08) / STEP)

func per_tier(frame: FrameData, race := false) -> int:
	return rows_for(frame, race) * (4 if split else 2)

func capacity(frame: FrameData) -> int:
	return per_tier(frame) * ((tiers if tiers > 0 else frame.tiers) + extra_tiers)

## Внутренняя длина одного кузова, м.
func bed_length(frame: FrameData, race := false) -> float:
	var count := rows_for(frame, race)
	return 0.52 if count == 1 else count * STEP + 0.08

## z середины каждого кузова.
func beds(frame: FrameData, place: BuildData.CargoPlace, race := false) -> Array[float]:
	var shift := (frame.length - bed_length(frame, race)) / 2.0 - WALL
	if split:
		return [-shift, shift]
	if not movable or place == BuildData.CargoPlace.REAR:
		return [shift]
	return [-shift if place == BuildData.CargoPlace.FRONT else 0.0]

## Места одного яруса (x, z). Первыми идут ближние к середине кузова, чтобы неполный груз не перевешивал.
func slots(frame: FrameData, place: BuildData.CargoPlace, race := false) -> Array[Vector2]:
	var count := rows_for(frame, race)
	var order := range(count)
	order.sort_custom(func(a, b):
		var far_a := absf(a - (count - 1) / 2.0)
		var far_b := absf(b - (count - 1) / 2.0)
		return a < b if is_equal_approx(far_a, far_b) else far_a < far_b)
	var list: Array[Vector2] = []
	for row in order:
		for center in beds(frame, place, race):
			for side in [-0.5, 0.5]:
				list.append(Vector2(side * STEP, center + (row - (count - 1) / 2.0) * STEP))
	return list
