extends TestBase
## Hilfs-Tools: production chain overview (recipe tree of one end product).


func test_steel_sheets_chain_has_raw_materials_left_and_product_right() -> void:
	var c := ProductionChain.new(real_registry())
	check(c.build("stahlbleche"), "Kette baubar")
	check(c.nodes.has("eisenerz") and c.nodes.has("kohle"), "Rohstoffe drin")
	check(int(c.nodes["stahlbleche"]["col"]) == c.columns - 1, "Endprodukt ganz rechts")
	check(int(c.nodes["eisenerz"]["col"]) < int(c.nodes["stahlbleche"]["col"]), "Erz links vom Produkt")
	check(String(c.nodes["eisenerz"]["machine"]).is_empty(), "Rohstoff ohne Maschine")
	check_near(float(c.nodes["stahlbleche"]["need"]), 1.0, 0.001, "Endprodukt: 1 pro min")
	check(float(c.nodes["eisenerz"]["need"]) > 0.0, "Erz-Bedarf je Blech > 0")


func test_raw_material_has_no_chain() -> void:
	var c := ProductionChain.new(real_registry())
	check(not c.build("eisenerz"), "Rohstoff hat keine Kette")


func test_every_reference_product_builds_a_chain() -> void:
	var c := ProductionChain.new(real_registry())
	for p: String in ChainBuilder.REFERENCE:
		check(c.build(p), "Kette für %s" % p)
		check(c.nodes.size() > 3, "%s hat mehrere Stufen" % p)
