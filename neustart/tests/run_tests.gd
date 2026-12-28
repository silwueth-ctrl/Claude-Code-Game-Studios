## Mini-Testlauf ohne Zusatz-Addon:
## godot --headless --path . -s res://tests/run_tests.gd
## Beendet sich mit Code 0, wenn alles passt, sonst 1.
extends SceneTree

var _failed: int = 0
var _passed: int = 0


func _init() -> void:
	for script: GDScript in [preload("res://tests/unit/plot_grid_test.gd"),
			preload("res://tests/unit/plot_catalog_test.gd"),
			preload("res://tests/unit/sim_dock_test.gd"),
			preload("res://tests/unit/building_grid_test.gd"),
			preload("res://tests/unit/data_registry_test.gd"),
			preload("res://tests/unit/sim_machine_test.gd"),
			preload("res://tests/unit/belt_system_test.gd"),
			preload("res://tests/unit/simulation_test.gd"),
			preload("res://tests/unit/rate_meter_test.gd"),
			preload("res://tests/unit/save_game_test.gd"),
			preload("res://tests/unit/economy_test.gd"),
			preload("res://tests/unit/packer_test.gd"),
			preload("res://tests/unit/debug_commands_test.gd"),
			preload("res://tests/unit/sim_link_test.gd"),
			preload("res://tests/unit/forklift_system_test.gd"),
			preload("res://tests/unit/pipe_system_test.gd"),
			preload("res://tests/unit/blueprint_test.gd"),
			preload("res://tests/unit/belt_bridge_test.gd"),
			preload("res://tests/unit/sound_fx_test.gd"),
			preload("res://tests/integration/end_products_test.gd")]:
		var suite: Object = script.new()
		for m: Dictionary in suite.get_method_list():
			var name: String = m["name"]
			if name.begins_with("test_"):
				var msg: String = suite.call(name)
				if msg.is_empty():
					_passed += 1
				else:
					_failed += 1
					print("FEHLER %s.%s: %s" % [script.resource_path.get_file(), name, msg])
	print("Tests: %d ok, %d fehlgeschlagen" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
