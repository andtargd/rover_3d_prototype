class_name Order
extends RefCounted
## Заказ: сколько ящиков, в какой посёлок отвезти и сколько за это платят.

const BASE_PAY := 30.0       # жетонов за сам заказ
const BOX_PAY := 0.1         # жетонов за ящик и метр пути
const DAMAGED := 0.8         # потерян хоть один ящик: премии за целость нет, платят эту долю за довезённые

var goods := ""
var boxes := 1
var left := 0                # сколько ящиков ещё в кузове
var from: Settlement
var to: Settlement

## Расстояние между посёлками по прямой, м.
func distance() -> float:
	return from.global_position.distance_to(to.global_position)

## Оплата, если довезти столько ящиков.
func pay(whole: int) -> int:
	if whole <= 0:
		return 0
	var full := BASE_PAY + boxes * distance() * BOX_PAY
	var share := 1.0 if whole >= boxes else DAMAGED * whole / boxes
	return maxi(roundi(full * share / 5.0) * 5, 5)
