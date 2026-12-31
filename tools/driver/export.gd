extends SceneTree
## Выгрузить болванку водителя со скелетом в docs/driver.glb: открыть в Blender или отдать художнику как эталон роста и пропорций.
## godot --headless --path . --script res://tools/driver/export.gd

func _initialize() -> void:
	var driver: Node3D = load("res://vehicle/driver.gd").new()
	driver.name = "Driver"
	root.add_child(driver)
	for node: Node in driver.find_children("*", "", true, false):
		node.owner = driver
	var state := GLTFState.new()
	var document := GLTFDocument.new()
	var error := document.append_from_scene(driver, state)
	if error == OK:
		error = document.write_to_filesystem(state, ProjectSettings.globalize_path("res://docs/driver.glb"))
	print("docs/driver.glb: ", error_string(error))
	quit(error)
