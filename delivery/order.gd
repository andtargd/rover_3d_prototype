class_name Order
extends RefCounted
## Заказ: сколько ящиков, в какой посёлок отвезти и сколько за это платят.
## У срочного есть срок: успел - премия целиком, опоздал - она тает, а плата за ящики остаётся.
## Вместо ящиков может быть телега: её тащат за машиной, кузов она не занимает.

const BASE_PAY := 30.0       # жетонов за сам заказ
const BOX_PAY := 0.08        # жетонов за ящик и метр пути
const DAMAGED := 0.8         # потерян хоть один ящик: премии за целость нет, платят эту долю за довезённые
const RUSH_BASE := 100.0     # премия срочного: сразу
const RUSH_PAY := 3.5        # и за каждую секунду срока
const LATE := 15.0            # с после срока, за которые премия тает до нуля
const CART := "res://vehicle/cart.gd" # не preload: причина та же, что у крюка в vehicle.gd
const CART_BOXES := [3, 6]   # за сколько ящиков платят телегу, по видам из cart.gd

var goods := ""
var boxes := 1
var left := 0                # сколько ящиков ещё в кузове
var limit := 0.0             # срок, с; 0 - заказ не срочный
var closed := false          # сдан: выпавшие по дороге ящики больше не нужны
var spent := 0.0             # сколько секунд заказ уже в дороге
var cart := -1               # вид телеги из cart.gd; -1 - обычный заказ
var cart_body: Node3D        # сама телега на карте, ставит main.gd
var fell := false            # телега падала: премии за целость нет
var from: Settlement
var to: Settlement

## Расстояние между посёлками по прямой, м.
func distance() -> float:
	return from.global_position.distance_to(to.global_position)

## Надбавка за трудный подъезд: по самому трудному из двух городов, иначе из него невыгодно было бы вывозить.
func hardship() -> float:
	return maxf(from.hardship, to.hardship)

func is_cart() -> bool:
	return cart >= 0

func cart_mass() -> float:
	return load(CART).KINDS[cart].mass if is_cart() else 0.0

## Телега стоит на колёсах во дворе этого посёлка: её можно сдать. Цеплять её к машине не нужно.
func cart_arrived(town: Settlement) -> bool:
	return is_instance_valid(cart_body) and not cart_body.is_down() and town.has_point(cart_body.global_position)

func urgent() -> bool:
	return limit > 0.0

## Секунд до конца срока; меньше нуля - опоздал.
func rest() -> float:
	return limit - spent

## Премия за срочность, если сдать сейчас.
func rush() -> float:
	return (RUSH_BASE + limit * RUSH_PAY) * clampf(1.0 + rest() / LATE, 0.0, 1.0) if urgent() else 0.0

## «1:05».
static func clock(seconds: float) -> String:
	var whole := ceili(maxf(seconds, 0.0))
	return "%d:%02d" % [whole / 60, whole % 60]

## «осталось 1:05» или «опоздание 0:12».
func hurry() -> String:
	return "осталось " + clock(rest()) if rest() > 0.0 else "опоздание " + clock(-rest())

## Оплата, если довезти столько ящиков. Телегу привозят целиком, число ящиков для неё ничего не значит.
func pay(whole: int) -> int:
	if whole <= 0 and not is_cart():
		return 0
	var worth: int = CART_BOXES[cart] if is_cart() else boxes
	var full := BASE_PAY + worth * distance() * BOX_PAY * (1.0 + hardship()) + rush()
	var share := 1.0
	if is_cart():
		share = DAMAGED if fell else 1.0
	elif whole < boxes:
		share = DAMAGED * whole / boxes
	return maxi(roundi(full * share / 5.0) * 5, 5)
