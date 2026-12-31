extends "res://tests/stage1.gd"
## Водитель помещается в каждую машину: голова под крышей, руки на руле и прямо, и на полном повороте, руль крутится туда же, куда колёса, и не висит в воздухе.
## godot --headless --path . --fixed-fps 60 --script res://tests/driver.gd

const HEAD := 0.09           # м, полуширина головы: зазор до крыши мерим по всей

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.TEST_GROUND)
	await physics_frame
	for index in main.BUILDS.size():
		await spawn(index, 28, 21)
		print("== ", car.build.title)
		var driver: Node3D = car.driver
		var over := _over_head(driver)
		check(over > 0.0, "над головой %s" % ("открыто" if over == INF else "%.0f см до крыши" % (over * 100.0)))
		check(_touches(driver.column_end), "колонка руля закреплена на машине")
		for side: float in [0.0, 1.0, -1.0]:
			await drive(1.0, 0, side)
			var name: String = "прямо" if side == 0.0 else ("вправо" if side > 0.0 else "влево")
			check(driver.reach_gap < 0.005, "%s: руки на руле" % name)
			check(is_equal_approx(driver._turn, -side) and signf(car.wheels[0].rotation.y) == -side, "%s: руль и колёса повёрнуты в одну сторону" % name)
	quit(failed)

## Сколько от макушки до того, что над ней, м.
func _over_head(driver: Node3D) -> float:
	var top: Vector3 = driver.head_top()
	var from: float = driver.joint("Head").y
	var least := INF
	for part in car.get_children():
		if not part is MeshInstance3D:
			continue
		var back: Transform3D = part.transform.affine_inverse()
		for shift in [Vector3.ZERO, Vector3(HEAD, 0, 0), Vector3(-HEAD, 0, 0), Vector3(0, 0, HEAD), Vector3(0, 0, -HEAD)]:
			var start: Vector3 = Vector3(top.x, from, top.z) + shift
			var hit: Variant = part.mesh.get_aabb().intersects_segment(back * start, back * (start + Vector3.UP * 2.0))
			if hit != null:
				least = minf(least, (part.transform * (hit as Vector3)).y - top.y)
	return least

## Есть ли в этой точке деталь машины.
func _touches(at: Vector3) -> bool:
	return car.get_children().any(func(part): return part is MeshInstance3D and part.mesh.get_aabb().grow(0.01).has_point(part.transform.affine_inverse() * at))
