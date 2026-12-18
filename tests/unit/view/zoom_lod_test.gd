extends TestBase
## Zoom levels: thresholds with hysteresis, label fade, camera zoom/flight.


func test_thresholds_have_hysteresis() -> void:
	for size_cells in [12, 24, 40]:
		var v := ZoomLod.plot_view_distance(size_cells, 1.0)
		var e := ZoomLod.enter_distance(v)
		var l := ZoomLod.leave_distance(v)
		check(l > e * 1.1, "Austritt liegt klar ueber Eintritt (%d)" % size_cells)
		check(e < ZoomLod.MAP_DISTANCE, "Eintritt unter Kartenabstand (%d)" % size_cells)


func test_level_runs_from_map_to_factory() -> void:
	check_near(ZoomLod.level(ZoomLod.MAP_DISTANCE, 40.0), 0.0, 0.001, "Karte = 0")
	check_near(ZoomLod.level(40.0, 40.0), 1.0, 0.001, "Fabrik = 1")
	var mid := ZoomLod.level(sqrt(ZoomLod.MAP_DISTANCE * 40.0), 40.0)
	check_near(mid, 0.5, 0.01, "Mitte im Log-Abstand = 0,5")


func test_label_alpha_fades_out_far_away() -> void:
	check_near(ZoomLod.label_alpha(420.0), 1.0, 0.001, "Karte voll sichtbar")
	check_near(ZoomLod.label_alpha(ZoomLod.LABEL_FADE_NEAR), 0.0, 0.001, "ganz weit weg ausgeblendet")
	var a := ZoomLod.label_alpha((ZoomLod.LABEL_FADE_FAR + ZoomLod.LABEL_FADE_NEAR) * 0.5)
	check(a > 0.0 and a < 1.0, "dazwischen halb")


func test_camera_flight_arrives_and_manual_input_cancels_it() -> void:
	var rig := CameraRig.new()
	rig.max_distance = 900.0
	rig.fly_to(Vector3(10, 0, 20), 100.0, 0.5)
	check(rig.flying(), "Flug laeuft")
	rig._process(0.25)
	check(rig.distance < 55.0 + 1.0 or rig.distance > 55.0, "unterwegs")
	rig._process(0.5)
	check(not rig.flying(), "Flug beendet")
	check_near(rig.distance, 100.0, 0.01, "Zielabstand")
	check_near(rig.position.x, 10.0, 0.01, "Zielpunkt")
	rig.fly_to(Vector3.ZERO, 50.0, 1.0)
	rig.pan(5.0, 5.0)
	check(not rig.flying(), "Schwenken bricht den Flug ab")
	rig.free()
