extends SceneTree
## Integration checks use an isolated save, never the player's progress.
## Two families of checks:
##  * composition - the gate meets the wall, nothing clips, the dungeon clears
##    the HUD, and the authoring spec still matches the scene;
##  * rules - gold only, manor level gating, roster capacity, guild refresh,
##    equipment, merchant stock and the night defence loop.
const Data := preload("res://scripts/town_data.gd")
const WALL_LEVELS := ["BoundaryLevel1", "BoundaryLevel2", "BoundaryLevel3", "BoundaryLevel4"]
const GATE_X := 800.0
var town: Node2D
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)

# ------------------------------------------------------------- geometry helpers

func sprite_world_rect(s: Sprite2D) -> Rect2:
	var r: Rect2 = s.get_rect()
	var sc: Vector2 = s.global_scale
	return Rect2(s.global_position + r.position * sc, r.size * sc)

func collect_sprites(node: Node, into: Array) -> void:
	for child in node.get_children():
		if child is Sprite2D and child.visible:
			into.append(child)
		collect_sprites(child, into)

func art_rect(building: Node2D) -> Rect2:
	var result := Rect2()
	var started := false
	for i in range(1, 5):
		var tier: Sprite2D = building.get_node_or_null("Level%d" % i)
		if tier == null or not tier.visible:
			continue
		var rect := sprite_world_rect(tier)
		result = rect if not started else result.merge(rect)
		started = true
	if not started:
		var plot: Polygon2D = building.get_node_or_null("ConstructionLot/Plot")
		if plot and plot.polygon.size() > 0:
			var lot := Rect2(plot.polygon[0], Vector2.ZERO)
			for point in plot.polygon:
				lot = lot.expand(point)
			result = Rect2(building.global_position + lot.position, lot.size)
	return result

func plate_rect(building: Node2D) -> Rect2:
	var plate: Control = building.get_node_or_null("Nameplate")
	return plate.get_global_rect() if plate else Rect2()

func bottom_wall_sprites(level: String) -> Array:
	var result := []
	var found := []
	collect_sprites(town.get_node("Environment/" + level), found)
	for s in found:
		if sprite_world_rect(s).position.y > 700.0:
			result.append(s)
	return result

func run_bounds(sprites: Array, left_side: bool) -> float:
	var edge: float = -1e9 if left_side else 1e9
	for s in sprites:
		var r := sprite_world_rect(s)
		var centre: float = r.position.x + r.size.x * 0.5
		if left_side and centre < GATE_X:
			edge = maxf(edge, r.position.x + r.size.x)
		elif not left_side and centre > GATE_X:
			edge = minf(edge, r.position.x)
	return edge

# ------------------------------------------------------------- composition checks

func check_wall_ring() -> void:
	var gate: Node2D = town.buildings.gate
	var gate_base: float = gate.global_position.y
	var gate_art := art_rect(gate)
	for level in WALL_LEVELS:
		var sprites := bottom_wall_sprites(level)
		check(sprites.size() > 4, "%s has a bottom wall run" % level)
		var base := 0.0
		for s in sprites:
			base = maxf(base, sprite_world_rect(s).position.y + sprite_world_rect(s).size.y)
		check(absf(base - gate_base) <= 1.5, "%s bottom wall shares the gate's ground line" % level)
		var left_end := run_bounds(sprites, true)
		var right_end := run_bounds(sprites, false)
		var gate_left: float = gate_art.position.x
		var gate_right: float = gate_art.position.x + gate_art.size.x
		check(left_end > gate_left + 6.0 and left_end < GATE_X - 30.0, "%s left wall reaches into the gate tower" % level)
		check(right_end < gate_right - 6.0 and right_end > GATE_X + 30.0, "%s right wall reaches into the gate tower" % level)
		check(left_end < GATE_X - 24.0 and right_end > GATE_X + 24.0, "%s keeps the gate arch open" % level)

func check_ground_clearance() -> void:
	var gate: Node2D = town.buildings.gate
	var dungeon: Node2D = town.buildings.dungeon
	var dungeon_art := art_rect(dungeon)
	var gate_plate := plate_rect(gate)
	var gap: float = dungeon_art.position.y - gate.global_position.y
	check(gap >= 36.0, "Dungeon entrance stands clear of the gate (gap %.1f)" % gap)
	check(dungeon_art.position.y > gate_plate.position.y + gate_plate.size.y, "Gate nameplate is not covered by the dungeon")
	var bar: Control = town.hud.get_node("BottomBar")
	var bar_top: float = bar.get_global_rect().position.y
	var plate := plate_rect(dungeon)
	check(plate.position.y + plate.size.y <= bar_top, "Dungeon nameplate clears the bottom bar")
	for id in town.buildings:
		var art := art_rect(town.buildings[id])
		check(art.position.y < 1080.0 and art.position.y + art.size.y > 0.0, "%s stays inside the frame" % id)

func check_no_clipping() -> void:
	var buildings: Array = []
	for id in town.buildings:
		var b: Node2D = town.buildings[id]
		buildings.append({"id": id, "art": art_rect(b), "plate": plate_rect(b)})
	var wall_rects: Array[Rect2] = []
	for s in bottom_wall_sprites("BoundaryLevel2") + bottom_wall_sprites("BoundaryLevel3") + bottom_wall_sprites("BoundaryLevel4"):
		wall_rects.append(sprite_world_rect(s))
	var skyline := 1e9
	var wall_sprites := []
	collect_sprites(town.get_node("Environment/BoundaryLevel4"), wall_sprites)
	for s in wall_sprites:
		skyline = minf(skyline, sprite_world_rect(s).position.y)
	check(skyline < 800.0, "Wall silhouette has a measurable skyline")
	for group_name in ["ForestAndRocks", "ForegroundTrees", "TownGardens", "TownDecorations"]:
		var sprites := []
		collect_sprites(town.get_node("Environment/" + group_name), sprites)
		check(sprites.size() > 0, "%s holds authored sprites" % group_name)
		var walls_are_background: bool = town.get_node("Environment/" + group_name).z_index < 1
		for s in sprites:
			var rect := sprite_world_rect(s)
			var label: String = "%s/%s" % [group_name, s.name]
			var problems := 0
			for b in buildings:
				if rect.intersects(b.art):
					problems += 1
					check(false, "%s cuts through %s" % [label, b.id])
				if rect.intersects(b.plate):
					problems += 1
					check(false, "%s covers the %s nameplate" % [label, b.id])
			if not walls_are_background and rect.position.y < skyline:
				for wall in wall_rects:
					if rect.intersects(wall):
						problems += 1
						check(false, "%s breaks the wall skyline" % label)
			if problems == 0:
				checks += 1

func check_semantics() -> void:
	check(town.buildings.has("church"), "Chapel replaces the old cemetery slot")
	check(not town.buildings.has("cemetery"), "Legacy cemetery id is gone")
	var church: Node2D = town.buildings.church
	check((church.get_node("Nameplate/Text") as Label).text.begins_with("教堂"), "Chapel nameplate reads 教堂")
	check(Data.BUILDINGS.church.name == "教堂", "Chapel data uses church semantics")
	var gate_text: String = (town.buildings.gate.get_node("Nameplate/Text") as Label).text
	check(gate_text.begins_with("城门"), "Gate nameplate reads 城门")
	var gate_plate := town.buildings.gate.get_node("Nameplate") as Control
	check(absf(gate_plate.position.x + gate_plate.size.x * 0.5) < 12.0, "Gate nameplate is centred under the gate")
	var live := JSON.stringify(town.snapshot())
	var legacy := {"levels": {"cemetery": 3, "gate": 2}, "resources": {"gold": 10}, "day": 1}
	town.restore(legacy)
	check(town.buildings.church.level == 3, "Legacy save levels migrate to the chapel")
	town.restore(town.snapshot())
	town.restore(JSON.parse_string(live))
	check(JSON.stringify(town.snapshot()) == live, "Legacy migration leaves live progress untouched")

func check_layout_spec() -> void:
	var spec: Dictionary = load("res://tools/build_environment.gd").get_script_constant_map()
	var boxes: Array = spec["BUILDINGS"]
	var ids := ["manor", "library", "embassy", "guild", "tavern", "church", "market", "gate", "dungeon"]
	check(boxes.size() == ids.size(), "Authoring spec covers all nine buildings")
	for i in ids.size():
		var b: Node2D = town.buildings[ids[i]]
		var saved: int = b.level
		b.level = 1 if ids[i] == "dungeon" else 4
		var art := art_rect(b)
		var plate := plate_rect(b)
		b.level = saved
		var box: Rect2 = boxes[i].box
		var spec_plate: Rect2 = boxes[i].plate
		check(box.position.distance_to(art.position) <= 2.0 and box.size.distance_to(art.size) <= 2.0, "Authoring spec matches the %s footprint" % ids[i])
		check(spec_plate.position.distance_to(plate.position) <= 2.0 and spec_plate.size.distance_to(plate.size) <= 2.0, "Authoring spec matches the %s nameplate" % ids[i])

# ------------------------------------------------------------- rule checks

func fake_person(id: int, name: String, role: String, level: int) -> Dictionary:
	return {"id": id, "name": name, "race": "人类", "role": role, "level": level, "talent": Data.ROLES[role].talents[0], "portrait": Data.ROLES[role].portrait, "cost": 120, "gear": Data.empty_gear()}

func check_gold_only() -> void:
	check(town.get("resources") == null, "Wood and stone are gone; gold is the only resource")
	check(town.hud.get_node("TopBar").has_node("Gold"), "Top bar still shows gold")
	check(not town.hud.get_node("TopBar").has_node("Wood") and not town.hud.get_node("TopBar").has_node("Stone"), "Top bar no longer shows wood or stone")
	check(not town.has_method("perform_action"), "Daily building errands were removed")
	check(town.hud.get_node("TopBar").has_node("RosterValue"), "Top bar shows the roster headcount")

func check_manor_gating() -> void:
	town.gold = 99999
	town.buildings.manor.level = 1
	town.buildings.guild.level = 1
	town.open_building(town.buildings.guild)
	town.show_tab("upgrade")
	check(town.content.get_node("UpgradePage/Confirm").disabled, "Upgrade button is locked by the manor level")
	check(town.content.get_node("UpgradePage/Status").text.contains("领主府"), "Upgrade page explains the manor cap")
	town.confirm_upgrade()
	check(town.buildings.guild.level == 1, "No building may pass the manor's level")
	town.buildings.manor.level = 2
	town.refresh_upgrade()
	check(not town.content.get_node("UpgradePage/Confirm").disabled, "Upgrade unlocks when the manor catches up")
	town.confirm_upgrade()
	check(town.buildings.guild.level == 2, "Guild upgrades once the manor allows it")
	for level in range(1, 5):
		town.buildings.manor.level = level
		check(town.capacity() == [4, 8, 12, 16][level - 1], "Manor level %d sets the roster limit to %d" % [level, [4, 8, 12, 16][level - 1]])
	town.buildings.manor.level = 4

func check_guild_flow() -> void:
	town.roster.clear()
	town.guild_pool.clear()
	town.refresh_guild_pool()
	check(town.guild_pool.size() >= 2 and town.guild_pool.size() <= 4, "Guild offers 2-4 candidates each morning")
	var names := {}
	for person in town.guild_pool:
		names[person.name] = true
	check(names.size() == town.guild_pool.size(), "Candidates are distinct")
	var first_day_pool: Array = town.guild_pool.duplicate(true)
	town.advance_day()
	check(town.guild_pool.size() >= 2 and town.guild_pool.size() <= 4, "Guild refreshes on the new day")
	check(JSON.stringify(town.guild_pool) != JSON.stringify(first_day_pool), "The morning list changes with the day")
	town.gold = 5000
	var candidate: Dictionary = town.guild_pool[0]
	var before_gold: int = town.gold
	town.hire(0)
	check(town.roster.size() == 1, "Hiring adds the candidate to the roster")
	check(town.gold == before_gold - int(candidate.cost), "Hiring spends exact gold")
	check(town.guild_pool.size() >= 1, "The hired candidate leaves the morning list")
	# capacity ceiling
	town.buildings.manor.level = 1
	town.roster = [fake_person(101, "甲", "游侠", 4), fake_person(102, "乙", "游侠", 5), fake_person(103, "丙", "游侠", 6), fake_person(104, "丁", "游侠", 7)]
	town.guild_pool = [fake_person(201, "戊", "游侠", 8)]
	town.gold = 5000
	town.hire(0)
	check(town.roster.size() == 4 and town.guild_pool.size() == 1, "A full roster blocks further hiring")
	town.update_hud()
	check(town.hud.get_node("TopBar/RosterValue").text == "4 / 4", "Top bar tracks the roster limit")

func check_person_and_gear() -> void:
	town.buildings.manor.level = 4
	var person := fake_person(301, "格蕾", "铸造师", 10)
	town.roster = [person]
	town.inventory = ["iron_sword", "chain_mail", "lucky_charm", "iron_band"]
	town.open_person(person, "roster")
	for slot in Data.SLOTS:
		check(town.person_window.has_node("GearPage/%s" % town._slot_node(slot)), "Detail page shows the %s slot" % Data.SLOT_NAMES[slot])
	town.show_person_tab("gear")
	check(town.person_window.get_node("GearPage/Weapon/ItemName").text == "— 空 —", "Empty weapon slot is labelled")
	var base_stats: Dictionary = Data.stats(person)
	town.cycle_gear("weapon", 1)
	check(person.gear.weapon == "iron_sword", "Weapon slot equips from the bag")
	check(not town.inventory.has("iron_sword"), "Equipped item leaves the bag")
	check(Data.stats(person).atk == int(base_stats.atk) + 6, "Weapon raises attack")
	town.cycle_gear("armor", 1)
	town.cycle_gear("trinket1", 1)
	town.cycle_gear("trinket2", -1)
	check(person.gear.armor == "chain_mail" and person.gear.trinket1 == "lucky_charm" and person.gear.trinket2 == "iron_band", "All four slots accept equipment")
	check(Data.stats(person).def > int(base_stats.def), "Armour raises defence")
	town.show_person_tab("person")
	check(town.person_window.get_node("PersonPage/Stats").text.contains("战力"), "Person tab reports power")
	town.guild_pool = [fake_person(701, "候选者", "游侠", 5)]
	town.open_candidate(0)
	check(not town.person_window.get_node("GearTab").visible, "Candidates do not see the equipment tab")
	check(town.person_window.get_node("SkillTab").visible, "Candidates still see the ability tab")
	town.show_person_tab("gear")
	check(town.person_window.get_node("PersonPage").visible, "Gear tab falls back to the profile for candidates")
	town.open_person(person, "roster")
	check(town.person_window.get_node("GearTab").visible, "Recruited adventurers see the equipment tab")
	town.show_person_tab("skill")
	check(town.person_window.get_node("SkillPage/Text").text.contains(person.talent), "Skill tab lists the talent")
	for slot in Data.SLOTS:
		if person.gear[slot] != "":
			town.cycle_gear(slot, -1)
	var stripped := true
	for slot in Data.SLOTS:
		if person.gear[slot] != "":
			stripped = false
	check(stripped, "Unequipping empties every slot")
	check(town.inventory.size() == 4, "Unequipping returns items to the bag")
	town.close_modal()

func check_market() -> void:
	town.roster.clear()
	town.inventory.clear()
	town.gold = 5000
	town.market_stock.clear()
	town.market_week = -1
	town.refresh_market()
	check(town.market_stock.size() == Data.MARKET_SIZE, "Merchant stocks a full shelf")
	var week_before: int = town.market_week
	var item_id: String = town.market_stock[0]
	var before_gold: int = town.gold
	town.buy_item(0)
	check(town.gold == before_gold - int(Data.ITEMS[item_id].price), "Buying spends the listed price")
	check(town.inventory.has(item_id), "Bought gear lands in the bag")
	check(town.market_stock.size() == Data.MARKET_SIZE - 1, "Bought gear leaves the shelf")
	var gold_after_buy: int = town.gold
	town.sell_item(0)
	check(town.gold == gold_after_buy + Data.sell_price(item_id), "Selling pays the resale value")
	check(town.inventory.is_empty(), "Sold gear leaves the bag")
	for i in range(7):
		town.advance_day()
	check(town.market_week > week_before, "Merchant restocks with the new week")
	check(town.market_stock.size() == Data.MARKET_SIZE, "Weekly restock refills the shelf")
	town.open_building(town.buildings.market)
	town.show_tab("market")
	check(town.content.get_node("MarketPage/Stock0").visible, "Market page lists stock rows")
	town.close_modal()

func check_gate_and_night() -> void:
	for level in range(0, 5):
		town.buildings.gate.level = level
		check(town.deploy_limit() == [4, 6, 8, 10, 12][level], "Gate level %d deploys %d adventurers" % [level, [4, 6, 8, 10, 12][level]])
		check(town.wall_durability() == [0, 500, 1200, 2400, 4000][level], "Gate level %d sets wall durability" % level)
	town.buildings.gate.level = 4
	town.buildings.manor.level = 4
	town.roster = [fake_person(401, "甲", "游侠", 6), fake_person(402, "乙", "铸造师", 9), fake_person(403, "丙", "治愈师", 3)]
	var payload: Dictionary = town.prepare_night()
	check(payload.deployed.size() == mini(town.deploy_limit(), town.roster.size()), "Night hand-over carries only the deployed roster")
	check(int(payload.gate_level) == 4 and int(payload.durability) == 4000 and int(payload.day) == town.day, "Night hand-over carries the wall state and the day")
	var night_run: Node = root.get_node("/root/NightRun")
	night_run.begin(payload)
	check(night_run.active and night_run.deployed.size() == payload.deployed.size(), "NightRun receives the run for the night scene")
	night_run.complete({"victory": true, "reward": 300, "kills": 5, "wall_left": 900})
	town.gold = 100
	var day_before: int = town.day
	town._apply_night_result()
	check(town.gold == 400, "Returning from the night scene pays the reward")
	check(town.day == day_before + 1, "A finished night advances the day")
	check(not night_run.finished, "NightRun is cleared once the town has settled it")
	check(town.guild_pool.size() >= 2 and town.guild_pool.size() <= 4, "Morning brings new guild candidates")

func check_stage_preview() -> void:
	var original := JSON.stringify(town.snapshot())
	for stage in range(1, 5):
		town.set_stage_preview(stage)
		check(town.buildings.dungeon.level == 1, "Dungeon remains unlevelled in stage %d" % stage)
		for id in Data.PRESETS[stage - 1]:
			check(town.buildings[id].level == Data.PRESETS[stage - 1][id], "Stage %d: %s has correct level" % [stage, id])
		for boundary in range(1, 5):
			check(town.get_node("Environment/BoundaryLevel%d" % boundary).visible == (stage == boundary), "Stage boundary visibility")
	town.return_to_live()
	check(JSON.stringify(town.snapshot()) == original, "Stage preview restores the complete live snapshot")

# ------------------------------------------------------------- suite

func run() -> void:
	town = load("res://scenes/town.tscn").instantiate()
	root.add_child(town)
	await process_frame
	town.save_enabled = false
	check(town.buildings.size() == 9, "Nine distinct editable building instances")
	check(town.get_node("Environment/Grass").get_used_cells().size() == 1700, "Ground is a saved editable TileMapLayer")
	check(town.get_node("Environment/StoneRoads").get_used_cells().size() > 700, "Courtyard paving is authored")
	for stage in range(1, 5):
		var scene: PackedScene = load("res://scenes/stages/stage_%02d.tscn" % stage)
		var authored := scene.instantiate()
		check(authored.get_node("Buildings/Guild").level == stage, "Authored stage %d stores correct building level before runtime" % stage)
		check(authored.get_node("Environment/BoundaryLevel%d" % stage).visible, "Authored stage %d stores correct wall variant" % stage)
		authored.free()
	check_wall_ring()
	check_ground_clearance()
	check_no_clipping()
	check_semantics()
	check_layout_spec()
	check_gold_only()
	check_manor_gating()
	check_stage_preview()
	check_guild_flow()
	check_person_and_gear()
	check_market()
	check_gate_and_night()
	# Isolated save round trip. CI sandboxes can make user:// read-only, so the
	# suite falls back to the project's artifacts folder and says so.
	town.roster = [fake_person(501, "甲", "游侠", 7)]
	town.inventory = ["iron_sword"]
	town.gold = 3210
	var probe := FileAccess.open("user://town_verification_probe.txt", FileAccess.WRITE)
	if probe:
		probe.close()
		DirAccess.remove_absolute("user://town_verification_probe.txt")
		town.save_path = "user://town_verification_only.json"
	else:
		town.save_path = "res://artifacts/town_verification_only.json"
		print("NOTE: user:// is read-only in this environment; save round trip runs under res://artifacts")
	town.save_enabled = true
	check(town.save_progress(), "Isolated local save writes successfully")
	var persisted := JSON.stringify(town.snapshot())
	town.gold = 1
	town.roster.clear()
	town.inventory.clear()
	town.load_progress()
	check(JSON.stringify(town.snapshot()) == persisted, "Disk save/load round trip restores gold, levels, roster and gear")
	DirAccess.remove_absolute(town.save_path)
	town.save_enabled = false
	if OS.get_cmdline_user_args().has("--screenshots"):
		await capture_screens()
	var report := {"checks": checks, "failures": failures, "passed": failures.is_empty(), "engine": Engine.get_version_info().string}
	var file := FileAccess.open("res://artifacts/verification.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	print("TOWN INTEGRATION: %d checks, %d failures" % [checks, failures.size()])
	for failure in failures:
		print("  FAIL: " + failure)
	quit(0 if failures.is_empty() else 1)

func capture_screens() -> void:
	town.roster = [
		fake_person(601, "艾琳", "治愈师", 12),
		fake_person(602, "格蕾", "铸造师", 9),
		fake_person(603, "米娅", "游侠", 15),
		fake_person(604, "罗德", "游侠", 7),
		fake_person(605, "希尔达", "铸造师", 11),
	]
	town.roster[0].gear.weapon = "oak_staff"
	town.roster[1].gear.armor = "chain_mail"
	town.roster[2].gear.trinket1 = "ember_ring"
	town.inventory = ["iron_sword", "lucky_charm", "leather_armor"]
	town.gold = 2400
	for stage in range(1, 5):
		town.set_stage_preview(stage)
		town.hud.get_node("Toast").hide()
		await capture("stage_%02d" % stage)
	town.set_stage_preview(4)
	town.hud.get_node("Toast").hide()
	await capture("town_full")
	town.return_to_live()
	town.gold = 2400
	town.buildings.manor.level = 4
	town.buildings.guild.level = 4
	town.buildings.market.level = 4
	town.buildings.gate.level = 4
	town.refresh_guild_pool()
	town.open_building(town.buildings.guild)
	town.show_tab("recruit")
	town.hud.get_node("Toast").hide()
	await capture("guild_recruit")
	if not town.guild_pool.is_empty():
		town.open_candidate(0)
		town.hud.get_node("Toast").hide()
		await capture("person_detail")
	town.close_modal()
	town.open_roster()
	town.hud.get_node("Toast").hide()
	await capture("roster_grid")
	town.open_person(town.roster[2], "roster")
	town.show_person_tab("gear")
	town.hud.get_node("Toast").hide()
	await capture("person_gear")
	town.show_person_tab("skill")
	await capture("person_skill")
	town.close_modal()
	town.market_stock = ["iron_sword", "chain_mail", "lucky_charm", "hunting_bow", "owl_totem"]
	town.market_week = town.current_week()
	town.open_building(town.buildings.market)
	town.show_tab("market")
	town.hud.get_node("Toast").hide()
	await capture("market_shop")
	town.close_modal()
	town.open_building(town.buildings.library)
	town.hud.get_node("Toast").hide()
	await capture("library_page")
	town.close_modal()
	town.open_building(town.buildings.gate)
	town.show_tab("gate")
	town.hud.get_node("Toast").hide()
	await capture("gate_page")
	town.close_modal()
	await capture("town_ready")

func capture(label: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png("res://artifacts/" + label + ".png")
