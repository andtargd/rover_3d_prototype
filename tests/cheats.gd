extends "res://tests/career.gd"
## Читы по F1: жетоны и детали сохраняются, ремонт, бессмертие, зомби, дальность колеи, прыжок в посёлок с грузом.
## godot --headless --path . --fixed-fps 60 --script res://tests/cheats.gd

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.select_route(main.DELIVERY)
	await physics_frame
	var career: Career = main.career
	var garage: Garage = main.garage
	var panel: CanvasLayer = main.cheats

	print("== В гараже")
	garage.set_option("frame", Garage.FRAMES[JEEP])
	check(garage._drive.disabled, "рама джипа не по карману: «%s»" % garage._drive.text)
	_key(KEY_F1)
	check(panel.visible and not main.camera.mouse_look, "F1 открывает окно")
	_key(KEY_TAB)
	check(garage.visible, "под окном клавиши игры молчат")
	_press_button("+5000")
	check(career.money == 5000 and career.orders == 0 and not garage._drive.disabled, "+5000, гараж сразу продаёт: «%s»" % garage._drive.text)
	check(Career.new().money == 5000, "жетоны сохранены")
	check(_button("Починить машину").disabled and not panel._towns.visible, "в гараже чинить и прыгать нельзя")
	_press_button("Открыть все детали")
	check(garage.can_drive() and career.build.frame == Garage.FRAMES[JEEP], "все детали открыты, джип едет")
	check(main.BUILDS.all(func(build): return Career.new().cost(build) == 0) and career.money == 5000, "сохранены, жетоны не потрачены")
	_key(KEY_F1)
	check(not panel.visible and not main.camera.mouse_look, "F1 закрывает, в гараже курсор свободен")
	_key(KEY_QUOTELEFT)
	check(panel.visible, "Ё тоже открывает")
	_key(KEY_QUOTELEFT)
	check(not panel.visible, "и закрывает")

	print("== В заезде")
	main._leave_garage()
	await physics_frame
	check(main.camera.mouse_look, "мышь крутит камеру")
	var order := _order(4, 1)
	main.dispatcher.offers(order.from).append(order)
	main.dispatcher.take(order)
	main.vehicle.hurt(60.0)
	_key(KEY_F1)
	await physics_frame
	check(not main.camera.mouse_look and main.vehicle.handbrake, "под окном машина стоит на ручнике")
	_press_button("Починить машину")
	check(main.vehicle.health == main.vehicle.build.frame.body.health, "починена")
	var shield := _button("Бессмертная машина: выключено")
	shield.button_pressed = true
	main.vehicle.hurt(1000.0)
	check(main.vehicle.health > 0.0 and not main.finished, "бессмертную не сломать")
	check(main.horde.zombies.size() > 0, "зомби на карте: %d" % main.horde.zombies.size())
	_press_button("40")
	check(Ruts.keep == 40, "колея хранится в 40 м")
	_press_button("160")
	check(Ruts.keep == 160, "и снова в 160 м")
	await _check_hook_off()
	var near: float = main.camera.distance
	_button("Крюк-кошка: выключена").button_pressed = true
	await process_frame
	check(main.vehicle.grapple.is_visible_in_tree() and main.vehicle.grapple.can_shoot() and panel._winch.visible, "крюк включён: турель на машине, ползунки видны")
	check(main.camera.aiming and is_equal_approx(main.camera.distance, near + 1.0) and "крюк" in main.hud._keys.text, "камера отошла, в подсказке крюк")
	check(is_equal_approx(panel._force.value, 0.7) and _button("Обычная тяга").disabled, "ползунок стоит на обычной силе крюка")
	panel._force.value = 1.5
	check(is_equal_approx(main.vehicle.grapple.winch_force, 1.5) and "1,50" in panel._force_title.text, "«%s»" % panel._force_title.text)
	_press_button("Обычная тяга")
	check(is_equal_approx(main.vehicle.grapple.winch_force, 0.7), "обычная сила вернулась")
	_press_button("Убить всех зомби")
	check(main.horde.zombies.all(func(z): return z.state == Zombie.State.DEAD), "все мертвы")
	_press_button(order.to.title)
	check(not panel.visible and main.camera.mouse_look, "после прыжка окно закрыто")
	for i in 90:
		await physics_frame
	check(main.dispatcher.town_at(main.vehicle.global_position) == order.to and main.vehicle.global_basis.y.y > 0.95, "машина в другом посёлке, на колёсах")
	check(main.vehicle.cargo.count() == 4 and order.left == 4, "груз доехал")
	main.open_orders()
	check(main.orders.visible, "заказы открылись")
	_key(KEY_F1)
	_press_button("+500")
	check("5500" in main.orders._money.text, "жетоны видны в окне заказов")
	_key(KEY_ESCAPE)
	check(not panel.visible and main.orders.visible and not main.camera.mouse_look, "Esc закрывает только читы")
	main.orders.deliver()
	check(career.money == 5500 + order.pay(4), "заказ сдан и оплачен")
	main.orders.close()
	main.restart(main.build)
	check(main.vehicle.grapple.can_shoot(), "крюк переходит на новую машину")
	_button("Крюк-кошка: включена").button_pressed = false
	await _check_hook_off()
	main.vehicle.hurt(1000.0)
	check(main.vehicle.health > 0.0, "бессмертие переходит на новую машину")
	shield.button_pressed = false
	main.vehicle.hurt(1000.0)
	check(main.finished, "выключено - машина снова ломается")
	quit(failed)

## Без крюка игра такая, будто его нет: ни турели, ни выстрела, ни прицела, ни слов о нём.
func _check_hook_off() -> void:
	await process_frame
	await process_frame
	var hook: Node3D = main.vehicle.grapple
	main._on_click(MOUSE_BUTTON_LEFT)
	hook.fire()
	check(not hook.is_visible_in_tree() and not hook._hook.is_visible_in_tree() and hook.state == hook.State.READY and not main.hud._crosshair.visible, "крюк выключен: турели и прицела нет, не стреляет")
	check(not "крюк" in main.hud._keys.text and not main.camera.aiming and not main.cheats._winch.visible, "камера обычная, в подсказке крюка нет")

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event)

func _button(text: String) -> Button:
	for button: Button in main.cheats.find_children("*", "Button", true, false):
		if button.text == text:
			return button
	return null

func _press_button(text: String) -> void:
	_button(text).pressed.emit()
