class_name BayData
extends Resource
## Грузовой отсек: стенки вокруг ящиков. Сколько ящиков войдёт, решает рама. Пока у каждой рамы один базовый.

@export var title := "Базовый"
@export var mass := 30.0
## Высота борта, м.
@export var wall := 0.24
## Могут ли зомби вытащить ящик.
@export var open := true
