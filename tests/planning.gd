extends "res://tests/approaches.gd"
## Пустошь: города стоят порознь, до каждого доедет любая машина, а разным машинам выгодны разные дороги.
## godot --headless --path . --fixed-fps 60 --script res://tests/planning.gd

const APART := 90.0          # м от третьего города до прямой между двумя другими
const DETOUR := 1.25         # во столько раз дольше заехать по пути в третий город
const SHORTCUT := 1.15       # тем, кто срезает болотом: Солёный Брод им ближе к Эстакаде, но заезд туда всё равно крюк

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	main.set_physics_process(false)
	main.select_route(main.WASTELAND)
	await physics_frame
	var towns: Array[Settlement] = main.track.settlements()
	var net := RoadNet.new(main.track)
	check(towns.size() == 6 and main.track.half > 300, "городов %d, карта %d м" % [towns.size(), main.track.half * 2])
	_check_line(towns)
	_check_yards(towns)
	var skills: Array = main.BUILDS.map(func(build): return RoadNet.Skill.new(build, 4))
	for i in skills.size():
		_check_reach(net, main.BUILDS[i].title, skills[i])
		_check_detour(net, main.BUILDS[i].title, skills[i])
	_check_choice(net, skills)
	_check_highway(skills)
	_check_map()
	quit(failed)

func _pairs(size: int) -> Array:
	var list := []
	for a in size:
		for b in size:
			if a != b:
				list.append([a, b])
	return list

func _check_line(towns: Array[Settlement]) -> void:
	var worst := INF
	var who := ""
	for pair in _pairs(towns.size()):
		for c in towns.size():
			if c in pair:
				continue
			var a := Vector2(towns[pair[0]].position.x, towns[pair[0]].position.z)
			var b := Vector2(towns[pair[1]].position.x, towns[pair[1]].position.z)
			var p := Vector2(towns[c].position.x, towns[c].position.z)
			var far := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
			if far < worst:
				worst = far
				who = "%s от прямой %s - %s" % [towns[c].title, towns[pair[0]].title, towns[pair[1]].title]
	check(worst > APART, "по прямой в третий город не попасть: ближе всех %s, %.0f м" % [who, worst])

func _check_yards(towns: Array[Settlement]) -> void:
	for town in towns:
		var low := INF
		var high := -INF
		for i in 16:
			var at := town.position + Vector3(sin(i * TAU / 16), 0, cos(i * TAU / 16)) * 13.0
			var bed: float = main.track.ground(at.x, at.z) - main.track._sample(main.track._sand, at.x, at.z) # без песка: он заходит во двор по песчаной дороге
			low = minf(low, bed)
			high = maxf(high, bed)
		var roads: Array = main.track.find_children("*", "Road").filter(func(road):
			return [road.points()[0], road.points()[-1]].any(func(tip): return tip.distance_to(town.position) < 12.0))
		var kinds := {}
		for road in roads:
			kinds[road.name] = true
		var houses := town.find_children("*", "StaticBody3D", false, false).size()
		check(high - low < 1.0 and houses >= 5 and roads.size() >= 3, "%s: подъездов %d, построек %d, перепад двора %.2f м" % [town.title, roads.size(), houses, high - low])

func _check_reach(net: RoadNet, title: String, skill: RoadNet.Skill) -> void:
	var ok := range(6).all(func(i): return net.times(i, skill).all(func(time): return time < INF))
	check(ok, "%s доезжает из любого города в любой, из Кордона за %s с" % [title, net.times(0, skill).slice(1).map(func(time): return roundi(time))])

## Самый быстрый путь не ведёт через третий город, а заезд в него по пути - всегда крюк.
func _check_detour(net: RoadNet, title: String, skill: RoadNet.Skill) -> void:
	var least := INF
	var who := ""
	var through := 0
	for pair in _pairs(6):
		var straight: float = net.times(pair[0], skill)[pair[1]]
		for c in 6:
			if c in pair:
				continue
			through += int(net.passes(net.path(pair[0], pair[1], skill), c))
			var ratio: float = (net.times(pair[0], skill)[c] + net.times(c, skill)[pair[1]]) / straight
			if ratio < least:
				least = ratio
				who = "%s - %s - %s" % [net.towns[pair[0]].title, net.towns[c].title, net.towns[pair[1]].title]
	check(through == 0 and least >= (SHORTCUT if skill.swamp > 0.5 else DETOUR), "%s: путей через третий город %d, самый выгодный заезд по пути дольше в %.2f раза (%s)" % [title, through, least, who])

## Лучшая дорога в город зависит от машины.
func _check_choice(net: RoadNet, skills: Array) -> void:
	for town in 6:
		var ways := {}
		for skill in skills:
			for from in 6:
				if from != town:
					ways[net.names(net.path(from, town, skill))[-1]] = true
		check(ways.size() >= 3, "%s: разным машинам выгодны разные подъезды, их %d: %s" % [net.towns[town].title, ways.size(), ", ".join(ways.keys())])

func _check_highway(skills: Array) -> void:
	var highway: Highway = main.track.get_node("Highway")
	var able := range(9).filter(func(i): return skills[i].jump > Highway.jump_speed(highway.gaps[-1].y))
	check(able == [MUSCLE], "хайвей из готовых машин берёт только маслкар: %s" % [able.map(func(i): return main.BUILDS[i].title)])
	var tuned: BuildData = main.BUILDS[SEDAN].duplicate()
	tuned.engine = Garage.ENGINES[2]
	check(RoadNet.Skill.new(tuned, 4).jump > Highway.jump_speed(highway.gaps[-1].y), "седану для прыжка хватает V8")
	var under := INF
	for i in int(highway.length / 5.0):
		var at := highway.point(i * 5.0)
		if at.x > -110 and at.x < 240:
			under = minf(under, at.y - Highway.SLAB - main.track.ground(at.x, at.z))
	check(under > 3.0, "под полотном проедет любая машина: просвет %.1f м" % under)

func _check_map() -> void:
	main.restart(main.BUILDS[0])
	main.toggle_map()
	check(main.map.visible and not main.camera.mouse_look, "M открывает карту")
	main.toggle_map()
	check(not main.map.visible and main.camera.mouse_look, "и закрывает")
