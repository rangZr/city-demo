extends Node2D
## 夜晚守城 · 独立场景（实时制，参考王国守卫军）。
##
## 入夜后从城镇切到本场景：冒险者站在城墙内外，敌人沿道路从城外推进。
## 左键拖拽可框选我方单位，右键下达移动命令；单位会自动攻击射程内的敌人，
## 近战单位贴身时能挡住敌人的去路。敌人抵达城门会削减城墙耐久，耐久归零
## 则守夜失败；撑过全部波次即守夜成功。结果写入 NightRun，回到城镇后结算。
const Data := preload("res://scripts/town_data.gd")

const VIEW := Vector2(1600, 1080)
const WALL_TOP := 518.0
const WALL_BOTTOM := 602.0
const GATE_X := 800.0
const PATH := [
	Vector2(800, 1056), Vector2(800, 986), Vector2(678, 886),
	Vector2(606, 766), Vector2(628, 662), Vector2(738, 618), Vector2(800, 606),
]
const UNIT_SPEED := 152.0
const ENEMY_SPEED := 54.0
const SPAWN_GAP := 1.05
const WAVE_GAP := 3.4
const WAVE_COUNTS := [4, 5, 6]
const MELEE_RANGE := 96.0
const BLOCK_RADIUS := 74.0

const NIGHT := Color(0.07, 0.105, 0.115)
const GRASS := Color(0.14, 0.22, 0.18)
const STONE := Color(0.33, 0.36, 0.41)
const ROAD := Color(0.30, 0.26, 0.19)
const CYAN := Color(0.36, 0.8, 0.96)
const RED := Color(0.92, 0.36, 0.3)
const GOLD := Color(0.95, 0.8, 0.42)
const PARCHMENT := Color(0.92, 0.88, 0.78)
const MUTED := Color(0.62, 0.68, 0.76)

var units: Array = []
var enemies: Array = []
var wall_hp := 1200.0
var wall_max := 1200.0
var state := "defend"
var wave_index := 0
var spawn_left := 0
var spawn_timer := 0.4
var wave_timer := 0.0
var selected: Array = []
var box := Rect2()
var dragging := false
var drag_start := Vector2.ZERO
var kills := 0
var leaked := 0
var reward := 0
var font: Font
var _hint_timer := 0.0
var _flash := 0.0

func _ready() -> void:
	font = load("res://assets/fonts/town_ui.ttc")
	var payload_v := NightRun
	if payload_v != null and payload_v.active:
		wall_max = maxf(220.0, float(payload_v.durability))
		wall_hp = wall_max
		_build_units(payload_v.deployed)
	else:
		_build_units([])
	_spawn_left_for(0)
	queue_redraw()

# ------------------------------------------------------------------ setup

func _build_units(people: Array) -> void:
	units = []
	var left_slot := 0
	var right_slot := 0
	var melee_slot := 0
	var heal_slot := 0
	for person in people:
		var kind := "ranged"
		if person.role == "治愈师":
			kind = "healer"
		elif person.role == "铸造师" or person.role == "学者":
			kind = "melee"
		var pos := Vector2.ZERO
		match kind:
			"healer":
				pos = Vector2(560 + heal_slot * 66, 452)
				heal_slot += 1
			"melee":
				pos = Vector2(596 + melee_slot * 62, 664)
				melee_slot += 1
			_:
				if left_slot <= right_slot and left_slot < 4:
					pos = Vector2(452 + left_slot * 66, 548)
					left_slot += 1
				else:
					pos = Vector2(1128 - right_slot * 66, 548)
					right_slot += 1
		var stats: Dictionary = Data.stats(person)
		units.append({
			"id": units.size(),
			"name": person.name,
			"role": person.role,
			"kind": kind,
			"pos": pos,
			"target": null,
			"hp": float(stats.hp),
			"max_hp": float(stats.hp),
			"atk": float(stats.atk),
			"def": float(stats.def),
			"range": float(MELEE_RANGE if kind == "melee" else (300.0 if kind == "healer" else 340.0)),
			"cooldown": 0.0,
			"down": false,
			"flash": 0.0,
		})

func _spawn_left_for(index: int) -> void:
	if index >= WAVE_COUNTS.size():
		spawn_left = 0
		return
	spawn_left = int(WAVE_COUNTS[index])
	spawn_timer = 0.4

func _wave_count(index: int) -> int:
	var extra := 1 if NightRun != null and int(NightRun.gate_level) >= 3 else 0
	return int(WAVE_COUNTS[index]) + extra

# ------------------------------------------------------------------ queries

func living_enemies() -> int:
	var count := 0
	for enemy in enemies:
		if enemy.alive:
			count += 1
	return count

func _nearest_enemy(from: Vector2, radius: float) -> Dictionary:
	var best := {}
	var best_d := radius
	for enemy in enemies:
		if not enemy.alive:
			continue
		var d: float = from.distance_to(enemy.pos)
		if d < best_d:
			best_d = d
			best = enemy
	return best

func _nearest_blocker(from: Vector2) -> Dictionary:
	var best := {}
	var best_d: float = BLOCK_RADIUS
	for unit in units:
		if unit.down or unit.kind != "melee":
			continue
		var d: float = from.distance_to(unit.pos)
		if d < best_d:
			best_d = d
			best = unit
	return best

func _most_hurt_ally(from: Vector2, radius: float) -> Dictionary:
	var best := {}
	var worst := 0.0
	for unit in units:
		if unit.down or unit.hp >= unit.max_hp:
			continue
		if from.distance_to(unit.pos) > radius:
			continue
		var missing: float = unit.max_hp - unit.hp
		if missing > worst:
			worst = missing
			best = unit
	return best

# ------------------------------------------------------------------ simulation

func _process(delta: float) -> void:
	advance(delta)

## One simulation step; tests drive this directly.
func advance(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta)
	_hint_timer = maxf(0.0, _hint_timer - delta)
	if state != "defend":
		queue_redraw()
		return
	_spawn_step(delta)
	_enemy_step(delta)
	_unit_step(delta)
	_check_end()
	queue_redraw()

func _spawn_step(delta: float) -> void:
	if wave_index >= WAVE_COUNTS.size():
		return
	if spawn_left > 0:
		spawn_timer -= delta
		if spawn_timer <= 0.0:
			_spawn_enemy()
			spawn_left -= 1
			spawn_timer = SPAWN_GAP
			if spawn_left == 0:
				wave_timer = WAVE_GAP
		return
	if living_enemies() == 0:
		wave_timer -= delta
		if wave_timer <= 0.0:
			wave_index += 1
			if wave_index < WAVE_COUNTS.size():
				spawn_left = _wave_count(wave_index)
				spawn_timer = 0.5
				wave_timer = WAVE_GAP

func _spawn_enemy() -> void:
	var hp: float = 64.0 + float(NightRun.day if NightRun != null else 1) * 6.0
	if wave_index >= 2:
		hp *= 1.25
	enemies.append({
		"hp": hp,
		"max_hp": hp,
		"pos": PATH[0],
		"wp": 1,
		"alive": true,
		"dps": 15.0,
		"blocked": false,
		"pulse": randf() * TAU,
	})

func _enemy_step(delta: float) -> void:
	for enemy in enemies:
		if not enemy.alive:
			continue
		var blocker := _nearest_blocker(enemy.pos)
		if not blocker.is_empty():
			enemy.blocked = true
			blocker.hp = maxf(0.0, blocker.hp - float(enemy.dps) * delta)
			blocker.flash = 0.15
			if blocker.hp <= 0.0:
				blocker.down = true
				enemy.blocked = false
			continue
		enemy.blocked = false
		if enemy.wp >= PATH.size():
			_leak(enemy)
			continue
		var goal: Vector2 = PATH[enemy.wp]
		var to_goal: Vector2 = goal - enemy.pos
		if to_goal.length() <= 6.0:
			enemy.wp += 1
			if enemy.wp >= PATH.size():
				_leak(enemy)
			continue
		enemy.pos += to_goal.normalized() * ENEMY_SPEED * delta

func _leak(enemy: Dictionary) -> void:
	enemy.alive = false
	leaked += 1
	var damage: float = maxf(60.0, wall_max * 0.09)
	wall_hp = maxf(0.0, wall_hp - damage)
	_flash = 0.4
	_hint_timer = 1.6

func _unit_step(delta: float) -> void:
	for unit in units:
		if unit.down:
			continue
		unit.flash = maxf(0.0, float(unit.flash) - delta)
		if unit.target != null:
			var to_target: Vector2 = unit.target - unit.pos
			if to_target.length() <= 6.0:
				unit.pos = unit.target
				unit.target = null
			else:
				unit.pos += to_target.normalized() * UNIT_SPEED * delta
		unit.cooldown = maxf(0.0, float(unit.cooldown) - delta)
		if unit.kind == "healer":
			if unit.cooldown <= 0.0:
				var ally := _most_hurt_ally(unit.pos, unit.range)
				if not ally.is_empty():
					ally.hp = minf(ally.max_hp, ally.hp + 26.0)
					unit.cooldown = 1.0
					unit.flash = 0.12
			continue
		if unit.cooldown > 0.0:
			continue
		var foe := _nearest_enemy(unit.pos, unit.range)
		if foe.is_empty():
			continue
		foe.hp -= float(unit.atk)
		unit.cooldown = 1.1
		unit.flash = 0.14
		if foe.hp <= 0.0:
			foe.alive = false
			kills += 1

func _check_end() -> void:
	if wall_hp <= 0.0:
		_finish(false)
		return
	if wave_index >= WAVE_COUNTS.size() and spawn_left == 0 and living_enemies() == 0:
		_finish(true)

func _finish(victory: bool) -> void:
	if state != "defend":
		return
	state = "victory" if victory else "defeat"
	if victory:
		reward = 150 + kills * 24 + int(200.0 * (wall_hp / maxf(1.0, wall_max)))
	else:
		reward = 40 + kills * 14
	NightRun.complete({"victory": victory, "reward": reward, "kills": kills, "wall_left": int(wall_hp)})
	queue_redraw()

# ------------------------------------------------------------------ input

func _unhandled_input(event: InputEvent) -> void:
	if state != "defend":
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if _return_rect().has_point(event.position):
				_return_to_town()
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				dragging = true
				drag_start = event.position
				box = Rect2(drag_start, Vector2.ZERO)
			elif dragging:
				dragging = false
				if box.size.length() < 14.0:
					_select_at(event.position)
				else:
					select_in_rect(box)
				box = Rect2()
				queue_redraw()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			order_move(event.position)
	elif event is InputEventMouseMotion and dragging:
		box = Rect2(drag_start, event.position - drag_start).abs()
		queue_redraw()

func _select_at(point: Vector2) -> void:
	selected = []
	for unit in units:
		if not unit.down and unit.pos.distance_to(point) <= 30.0:
			selected = [unit]
			break
	queue_redraw()

func select_in_rect(rect: Rect2) -> void:
	selected = []
	for unit in units:
		if not unit.down and rect.has_point(unit.pos):
			selected.append(unit)
	queue_redraw()

func order_move(point: Vector2) -> void:
	if selected.is_empty():
		return
	var clamped := Vector2(clampf(point.x, 300.0, 1300.0), clampf(point.y, 420.0, 940.0))
	var index := 0
	for unit in selected:
		if unit.down:
			continue
		var offset := Vector2(float(index % 3) * 54.0 - 54.0, float(int(index / 3)) * 46.0)
		unit.target = Vector2(clampf(clamped.x + offset.x, 300.0, 1300.0), clampf(clamped.y + offset.y, 420.0, 940.0))
		index += 1
	_hint_timer = 1.2
	queue_redraw()

func _return_rect() -> Rect2:
	return Rect2(VIEW.x * 0.5 - 130, 706, 260, 62)

func _return_to_town() -> void:
	get_tree().change_scene_to_file("res://scenes/town.tscn")

# ------------------------------------------------------------------ drawing

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW), NIGHT)
	_draw_terrain()
	_draw_skyline()
	_draw_road()
	_draw_wall()
	_draw_enemies()
	_draw_units()
	_draw_box()
	_draw_hud()
	if state != "defend":
		_draw_result()

func _draw_skyline() -> void:
	# 城墙之后的城镇剪影，让画面有纵深
	var houses := [
		[Vector2(268, 240), 132.0, 96.0], [Vector2(418, 240), 96.0, 74.0],
		[Vector2(556, 240), 150.0, 118.0], [Vector2(742, 240), 110.0, 86.0],
		[Vector2(884, 240), 168.0, 132.0], [Vector2(1084, 240), 104.0, 78.0],
		[Vector2(1216, 240), 140.0, 104.0],
	]
	for house in houses:
		var base: Vector2 = house[0]
		var w: float = house[1]
		var h: float = house[2]
		draw_rect(Rect2(base.x, base.y - h, w, h), Color(0.085, 0.10, 0.13))
		draw_colored_polygon(PackedVector2Array([
			Vector2(base.x - 8, base.y - h),
			Vector2(base.x + w * 0.5, base.y - h - 46),
			Vector2(base.x + w + 8, base.y - h),
		]), Color(0.10, 0.12, 0.16))
		var wx: float = base.x + 18.0
		while wx < base.x + w - 24.0:
			draw_rect(Rect2(wx, base.y - h + 22, 12, 16), Color(0.95, 0.75, 0.42, 0.28))
			wx += 34.0

func _draw_terrain() -> void:
	draw_rect(Rect2(0, 0, VIEW.x, WALL_TOP), GRASS)
	# courtyard behind the wall
	draw_rect(Rect2(232, 236, 1136, 282), Color(0.28, 0.29, 0.28))
	draw_rect(Rect2(232, 236, 1136, 282), Color(0.46, 0.48, 0.45, 0.55), false, 3.0)
	var x := 260.0
	while x < 1340.0:
		draw_line(Vector2(x, 236), Vector2(x, 518), Color(0.42, 0.44, 0.41, 0.3), 1.0)
		x += 64.0
	var y := 268.0
	while y < 518.0:
		draw_line(Vector2(232, y), Vector2(1368, y), Color(0.42, 0.44, 0.41, 0.26), 1.0)
		y += 56.0
	# trees and undergrowth outside for depth
	for spot in [Vector2(180, 840), Vector2(1420, 900), Vector2(220, 980), Vector2(1380, 780), Vector2(120, 640)]:
		draw_circle(spot + Vector2(0, -16), 26.0, Color(0.07, 0.14, 0.11))
		draw_circle(spot, 16.0, Color(0.06, 0.10, 0.09))
	for spot in [Vector2(120, 760), Vector2(1480, 700), Vector2(300, 1040), Vector2(1260, 1040), Vector2(1460, 1000), Vector2(90, 520)]:
		draw_circle(spot, 13.0, Color(0.08, 0.15, 0.12))
		draw_circle(spot + Vector2(14, 4), 9.0, Color(0.07, 0.13, 0.10))

func _draw_road() -> void:
	var points := PackedVector2Array()
	for waypoint in PATH:
		points.append(waypoint)
	draw_polyline(points, ROAD, 74.0, true)
	draw_polyline(points, Color(0.39, 0.33, 0.24), 46.0, true)
	# spawn marker
	draw_arc(PATH[0], 30.0, 0, TAU, 28, Color(RED, 0.35), 3.0)

func _draw_wall() -> void:
	var band := Rect2(268, WALL_TOP, 1064, WALL_BOTTOM - WALL_TOP)
	draw_rect(band, STONE)
	draw_rect(band, Color(0.45, 0.5, 0.56, 0.55), false, 3.0)
	var x := band.position.x
	while x < band.end.x - 12.0:
		draw_rect(Rect2(x, WALL_TOP - 14, 30, 14), Color(0.28, 0.31, 0.35))
		x += 44.0
	for tower_x in [248.0, 1302.0]:
		draw_rect(Rect2(tower_x, WALL_TOP - 34, 54, 96), Color(0.26, 0.29, 0.33))
		draw_rect(Rect2(tower_x, WALL_TOP - 34, 54, 96), Color(0.5, 0.55, 0.62, 0.55), false, 3.0)
		draw_circle(Vector2(tower_x + 27, WALL_TOP - 44), 10.0, Color(0.95, 0.7, 0.35, 0.75))
	var gate := Rect2(GATE_X - 42, WALL_TOP - 6, 84, WALL_BOTTOM - WALL_TOP + 6)
	draw_rect(gate, Color(0.06, 0.07, 0.09))
	draw_arc(Vector2(GATE_X, gate.end.y - 12), 38.0, PI, TAU, 24, Color(0.45, 0.5, 0.6, 0.6), 3.0)
	draw_rect(gate, Color(0.45, 0.5, 0.6, 0.55), false, 2.0)
	# torches along the wall
	for torch_x in [360.0, 520.0, 1080.0, 1240.0]:
		draw_circle(Vector2(torch_x, WALL_TOP - 20), 12.0, Color(0.95, 0.65, 0.3, 0.18))
		draw_circle(Vector2(torch_x, WALL_TOP - 20), 5.0, Color(1.0, 0.78, 0.42, 0.9))
	_text(Vector2(276, WALL_TOP - 24), "城墙", 18, PARCHMENT)
	_text(Vector2(GATE_X - 34, gate.end.y + 26), "城门", 16, Color(GOLD, 0.95))

func _draw_units() -> void:
	for unit in units:
		var pos: Vector2 = unit.pos
		if unit.down:
			draw_line(pos + Vector2(-10, -10), pos + Vector2(10, 10), Color(0.6, 0.3, 0.3, 0.7), 3.0)
			draw_line(pos + Vector2(10, -10), pos + Vector2(-10, 10), Color(0.6, 0.3, 0.3, 0.7), 3.0)
			continue
		var is_selected := selected.has(unit)
		var base := Color(0.07, 0.12, 0.17, 0.92)
		if unit.flash > 0.0:
			base = Color(0.2, 0.36, 0.44, 0.95)
		draw_circle(pos, 24.0, base)
		draw_arc(pos, 24.0, 0, TAU, 30, Color(CYAN, 0.9 if is_selected else 0.55), 3.0 if is_selected else 2.0)
		if is_selected:
			draw_arc(pos, 31.0, -PI * 0.5, PI * 1.5, 32, Color(CYAN, 0.55), 2.0)
		var glyph := "弓"
		if unit.role == "铸造师":
			glyph = "铸"
		elif unit.role == "学者":
			glyph = "书"
		elif unit.role == "治愈师":
			glyph = "愈"
		_text(pos + Vector2(-8, 7), glyph, 17, PARCHMENT)
		# hp bar
		var ratio: float = clampf(unit.hp / unit.max_hp, 0.0, 1.0)
		draw_rect(Rect2(pos.x - 24, pos.y - 38, 48, 6), Color(0.12, 0.14, 0.16))
		draw_rect(Rect2(pos.x - 24, pos.y - 38, 48 * ratio, 6), Color(0.45, 0.8, 0.55) if ratio > 0.35 else Color(0.9, 0.5, 0.35))
		_text(Vector2(pos.x - 26, pos.y + 42), unit.name, 12, Color(MUTED, 0.95))
		if unit.target != null:
			draw_line(pos, unit.target, Color(CYAN, 0.22), 1.5)

func _draw_enemies() -> void:
	for enemy in enemies:
		if not enemy.alive:
			continue
		var pos: Vector2 = enemy.pos
		var hex := PackedVector2Array()
		for k in range(6):
			var angle: float = -PI * 0.5 + TAU * k / 6.0
			hex.append(pos + Vector2(cos(angle), sin(angle)) * 24.0)
		draw_colored_polygon(hex, Color(0.18, 0.07, 0.08, 0.95))
		for k in range(6):
			draw_line(hex[k], hex[(k + 1) % 6], Color(RED, 0.9), 2.0)
		if enemy.blocked:
			draw_arc(pos, 30.0, 0, TAU, 24, Color(GOLD, 0.5), 2.0)
		var bar := Rect2(pos.x - 22, pos.y - 38, 44, 6)
		draw_rect(bar, Color(0.16, 0.08, 0.09))
		var ratio: float = clampf(enemy.hp / enemy.max_hp, 0.0, 1.0)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color(RED, 0.95))
		draw_rect(bar, Color(0.85, 0.45, 0.4, 0.5), false, 1.0)

func _draw_box() -> void:
	if not dragging or box.size.length() < 4.0:
		return
	draw_rect(box, Color(CYAN, 0.12))
	var corners := [box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]
	for i in range(4):
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var length: float = a.distance_to(b)
		var steps: int = maxi(1, int(length / 14.0))
		for s in range(steps):
			if s % 2 == 0:
				var p0: Vector2 = a.lerp(b, float(s) / steps)
				var p1: Vector2 = a.lerp(b, float(s + 1) / steps)
				draw_line(p0, p1, Color(CYAN, 0.7), 1.5)

func _draw_hud() -> void:
	draw_rect(Rect2(0, 0, VIEW.x, 92), Color(0.03, 0.05, 0.07, 0.92))
	draw_line(Vector2(0, 92), Vector2(VIEW.x, 92), Color(0.4, 0.5, 0.62, 0.45), 2.0)
	_text(Vector2(36, 42), "夜 晚 守 城", 26, PARCHMENT)
	_text(Vector2(36, 72), "N I G H T   S I E G E   ·   实时防守", 12, Color(MUTED, 0.9))
	var wave_text := "第 %d / %d 波" % [mini(wave_index + 1, WAVE_COUNTS.size()), WAVE_COUNTS.size()]
	if wave_index >= WAVE_COUNTS.size():
		wave_text = "最后一波"
	_text(Vector2(320, 52), wave_text, 22, Color(GOLD, 0.95))
	# wall durability
	var bar := Rect2(560, 34, 420, 22)
	_text(Vector2(560, 26), "城墙耐久", 13, Color(MUTED, 0.95))
	draw_rect(bar, Color(0.10, 0.14, 0.16))
	var ratio: float = clampf(wall_hp / maxf(1.0, wall_max), 0.0, 1.0)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color(0.5, 0.78, 0.55) if ratio > 0.4 else Color(0.9, 0.55, 0.35))
	draw_rect(bar, Color(0.5, 0.6, 0.7, 0.5), false, 2.0)
	_text(Vector2(bar.position.x + 10, bar.position.y + 17), "%d / %d" % [int(wall_hp), int(wall_max)], 14, Color(0.08, 0.1, 0.12))
	_text(Vector2(1030, 44), "敌方 %d" % living_enemies(), 18, Color(RED, 0.9))
	_text(Vector2(1030, 70), "我方 %d" % _alive_units(), 14, Color(CYAN, 0.85))
	_text(Vector2(1150, 44), "击败 %d" % kills, 16, Color(PARCHMENT, 0.85))
	_text(Vector2(1150, 70), "漏过 %d" % leaked, 14, Color(MUTED, 0.9))
	# message strip
	if _hint_timer > 0.0 or _flash > 0.0:
		var color := Color(GOLD, 0.9) if _hint_timer > 0.0 else Color(RED, 0.9)
		_text(Vector2(36, VIEW.y - 92), "有人越过城门，城墙承受了冲击。", 16, color)
	if wave_index < WAVE_COUNTS.size() and spawn_left == 0 and living_enemies() == 0 and wave_timer > 0.0:
		_text(Vector2(VIEW.x * 0.5 - 76, 150), "下一波：%.1f 秒" % maxf(0.0, wave_timer), 18, Color(GOLD, 0.9))

func _alive_units() -> int:
	var count := 0
	for unit in units:
		if not unit.down:
			count += 1
	return count

func _draw_result() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW), Color(0.02, 0.03, 0.05, 0.58))
	var card := Rect2(VIEW.x * 0.5 - 300, 300, 600, 370)
	draw_rect(card, Color(0.06, 0.09, 0.14, 0.98))
	draw_rect(card, Color(GOLD, 0.65) if state == "victory" else Color(RED, 0.65), false, 3.0)
	_text(Vector2(card.position.x + 36, card.position.y + 62), "守夜成功" if state == "victory" else "城墙失守", 34, GOLD if state == "victory" else RED)
	_text(Vector2(card.position.x + 36, card.position.y + 112), "击败 %d 个敌方单位 · 漏过 %d 个 · 剩余耐久 %d" % [kills, leaked, int(wall_hp)], 16, MUTED)
	_text(Vector2(card.position.x + 36, card.position.y + 156), "赏金 ◆ %d" % reward, 24, GOLD)
	_text(Vector2(card.position.x + 36, card.position.y + 210), "上阵 %d 人 · 城墙 Lv.%d · 领地第 %d 日" % [units.size(), NightRun.gate_level, NightRun.day], 15, Color(MUTED, 0.9))
	_text(Vector2(card.position.x + 36, card.position.y + 250), "回到城镇后将进入新的一天：工会刷新，商人按周换货。", 14, Color(MUTED, 0.8))
	var button := _return_rect()
	draw_rect(button, Color(0.16, 0.26, 0.34, 0.95))
	draw_rect(button, Color(CYAN, 0.55), false, 2.0)
	var label := "返回城镇"
	var size_px := 20
	var width: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	_text(Vector2(button.get_center().x - width * 0.5, button.position.y + 40), label, size_px, PARCHMENT)

func _text(pos: Vector2, text: String, size_px: int, color: Color) -> void:
	if font == null:
		return
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, color)
