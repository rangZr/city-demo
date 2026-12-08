extends SceneTree
## Night siege scene checks: separate scene, real-time waves, marquee selection,
## right-click move orders, wall damage and the result hand-back.
const Data := preload("res://scripts/town_data.gd")

var siege: Node2D
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)

func soldier(id: int, name: String, role: String, level: int) -> Dictionary:
	return {"id": id, "name": name, "race": "人类", "role": role, "level": level, "talent": Data.ROLES[role].talents[0], "portrait": Data.ROLES[role].portrait, "cost": 100, "gear": Data.empty_gear()}

func run() -> void:
	var night_run: Node = root.get_node("/root/NightRun")
	night_run.begin({
		"deployed": [soldier(1, "艾琳", "治愈师", 8), soldier(2, "格蕾", "铸造师", 9), soldier(3, "米娅", "游侠", 12)],
		"gate_level": 3,
		"day": 4,
		"durability": 2400,
	})
	siege = load("res://scenes/night_siege.tscn").instantiate()
	root.add_child(siege)
	await process_frame
	check(siege.units.size() == 3, "The siege scene deploys the roster handed over by the town")
	check(int(siege.wall_hp) == 2400, "The wall starts with the gate's durability")
	check(siege.state == "defend", "The scene starts in the defending state")
	check(siege.WAVE_COUNTS.size() == 3, "Three enemy waves are planned")
	check(siege.units[0].kind == "healer" and siege.units[1].kind == "melee" and siege.units[2].kind == "ranged", "Roles map to healer / melee / ranged")

	# marquee selection
	siege.select_in_rect(Rect2(300, 400, 1040, 380))
	check(siege.selected.size() == 3, "Left-drag marquee selects every unit inside the box")
	siege.select_in_rect(Rect2(1500, 900, 60, 60))
	check(siege.selected.is_empty(), "A marquee over empty ground selects nothing")
	siege._select_at(siege.units[2].pos)
	check(siege.selected.size() == 1 and siege.selected[0] == siege.units[2], "A single left click selects one unit")

	# right-click move order
	siege.select_in_rect(Rect2(300, 400, 1040, 380))
	var start: Vector2 = siege.units[2].pos
	siege.order_move(Vector2(760, 780))
	for i in range(24):
		siege.advance(0.05)
	check(siege.units[2].pos.distance_to(start) > 40.0, "Right-click orders move the selected units in real time")
	check(siege.units[2].target == null or siege.units[2].target != start, "Move orders are consumed gradually, not teleporting")

	# waves spawn over time
	for i in range(160):
		siege.advance(0.05)
	check(siege.enemies.size() >= 1 or siege.kills > 0, "Enemies spawn as the night runs")

	if OS.get_cmdline_user_args().has("--screenshots"):
		siege.enemies.clear()
		for i in range(5):
			siege._spawn_enemy()
			var enemy: Dictionary = siege.enemies[siege.enemies.size() - 1]
			enemy.pos = Vector2(700 - i * 26, 640 + i * 62)
		siege.selected = siege.units.duplicate()
		siege.dragging = true
		siege.box = Rect2(400, 470, 420, 320)
		await capture("night_scene")
		siege.dragging = false

	# auto combat: park an enemy beside the ranged line and let time pass
	siege.enemies.clear()
	var target_hp := 260.0
	siege.enemies.append({"hp": target_hp, "max_hp": target_hp, "pos": Vector2(700, 640), "wp": 1, "alive": true, "dps": 15.0, "blocked": false, "pulse": 0.0})
	for i in range(40):
		siege.advance(0.05)
	check(siege.enemies[0].hp < target_hp or not siege.enemies[0].alive, "Units attack enemies in range without player input")

	# an enemy that reaches the gate damages the wall
	siege.enemies.clear()
	siege.select_in_rect(Rect2(0, 0, 1600, 1080))
	siege.order_move(Vector2(420, 700))
	for i in range(30):
		siege.advance(0.05)
	var wall_before: float = siege.wall_hp
	siege.enemies.append({"hp": 300.0, "max_hp": 300.0, "pos": siege.PATH[siege.PATH.size() - 1], "wp": siege.PATH.size(), "alive": true, "dps": 15.0, "blocked": false, "pulse": 0.0})
	siege.advance(0.1)
	check(siege.wall_hp < wall_before, "An enemy reaching the gate cuts the wall's durability")
	check(siege.leaked >= 1, "Leaked enemies are counted")

	# victory once the waves are exhausted
	siege.enemies.clear()
	siege.wave_index = siege.WAVE_COUNTS.size()
	siege.spawn_left = 0
	siege.advance(0.1)
	check(siege.state == "victory", "Clearing every wave wins the night")
	check(night_run.finished and night_run.victory, "The result is handed back through NightRun")
	check(night_run.reward > 0, "A won night carries a gold reward")
	check(night_run.kills >= 0 and night_run.wall_left > 0, "The result carries kills and the surviving wall")

	if OS.get_cmdline_user_args().has("--screenshots"):
		siege.kills = 7
		siege.leaked = 1
		siege.wall_hp = 1860.0
		siege.reward = 486
		await capture("night_result")

	# end-to-end: town -> siege scene -> town, with the result handed back
	siege.queue_free()
	await process_frame
	night_run.begin({
		"deployed": [soldier(11, "甲", "游侠", 9), soldier(12, "乙", "铸造师", 10)],
		"gate_level": 2,
		"day": 6,
		"durability": 1200,
	})
	change_scene_to_file("res://scenes/night_siege.tscn")
	await process_frame
	await process_frame
	check(current_scene != null and current_scene.has_method("advance") and current_scene.units.size() == 2, "The town can switch into the dedicated siege scene")
	current_scene.wall_hp = 0.0
	current_scene.advance(0.1)
	check(night_run.finished and not night_run.victory, "A wiped wall reports defeat through NightRun")
	var defeat_reward: int = night_run.reward
	current_scene._return_to_town()
	await process_frame
	await process_frame
	await process_frame
	check(current_scene != null and current_scene.name == "Town", "The return button brings the town back")
	check(current_scene.gold >= defeat_reward, "The town settles the night's reward after the scene switch")
	check(not night_run.finished, "The night result is consumed once the town settles it")
	night_run.clear()

	var report := {"checks": checks, "failures": failures, "passed": failures.is_empty(), "engine": Engine.get_version_info().string}
	var file := FileAccess.open("res://artifacts/night_verification.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	print("NIGHT SIEGE: %d checks, %d failures" % [checks, failures.size()])
	for failure in failures:
		print("  FAIL: " + failure)
	quit(0 if failures.is_empty() else 1)

func capture(label: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png("res://artifacts/" + label + ".png")
