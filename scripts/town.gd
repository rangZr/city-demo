extends Node2D
## Gameplay controller. It only operates the nodes authored in town.tscn and
## town_hud.tscn; it never builds town geometry.
##
## Rules from the design sheet:
##  * Gold is the only resource, and there are no daily building errands.
##  * No building may be upgraded past the manor's level.
##  * Manor level sets the adventurer roster limit (4 / 8 / 12 / 16).
##  * The guild offers 2-4 fresh candidates every morning; clicking one opens
##    the adventurer detail page (person / equipment / skills).
##  * The merchant buys and sells equipment and restocks every seven days.
##  * The gate decides how many adventurers hold the wall at night
##    (levels 0-4 -> 4 / 6 / 8 / 10 / 12) and the wall's durability.
const Data := preload("res://scripts/town_data.gd")
const SAVE_PATH := "user://town_save_v2.json"
const LEGACY_SAVE_PATH := "user://town_save_v1.json"
const INITIAL_GOLD := 2400
## Scene node names for the four gear rows (capitalize() would split "trinket1").
const SLOT_NODES := {"weapon": "Weapon", "armor": "Armor", "trinket1": "Trinket1", "trinket2": "Trinket2"}
@export_enum("正式领地:0", "初建营地:1", "林间城镇:2", "石筑要塞:3", "辉煌王城:4") var stage_on_start: int = 0

@onready var hud: Control = $Interface/HUD
@onready var modal: Control = $Interface/HUD/Modal
@onready var window: Panel = $Interface/HUD/Modal/Window
@onready var content: Control = $Interface/HUD/Modal/Window/Content
@onready var person_window: Panel = $Interface/HUD/Modal/PersonWindow
@onready var roster_window: Panel = $Interface/HUD/Modal/RosterWindow

var gold: int = INITIAL_GOLD
var buildings: Dictionary = {}
var roster: Array = []
var guild_pool: Array = []
var inventory: Array = []
var market_stock: Array = []
var market_week: int = -1
var day := 1
var next_person_id := 1
var selected_building: Node2D
var selected_person: Dictionary = {}
var selected_source := "roster"
var previewing := false
var preview_stage := 2
var live_snapshot: Dictionary = {}
var save_enabled := true
var save_path := SAVE_PATH

func _ready() -> void:
	for building in $Buildings.get_children():
		buildings[building.building_id] = building
		building.selected.connect(open_building)
	for i in range(1, 5):
		hud.get_node("BottomBar/Stage%d" % i).pressed.connect(set_stage_preview.bind(i))
	hud.get_node("BottomBar/Overview").pressed.connect(show_overview)
	hud.get_node("BottomBar/Night").pressed.connect(enter_night)
	hud.get_node("BottomBar/Roster").pressed.connect(open_roster)
	hud.get_node("BottomBar/Help").pressed.connect(show_help)
	window.get_node("Close").pressed.connect(close_modal)
	window.get_node("OverviewTab").pressed.connect(show_tab.bind("overview"))
	window.get_node("UpgradeTab").pressed.connect(show_tab.bind("upgrade"))
	window.get_node("FeatureTab").pressed.connect(_feature_tab_pressed)
	content.get_node("OverviewPage/GoUpgrade").pressed.connect(show_tab.bind("upgrade"))
	content.get_node("UpgradePage/Confirm").pressed.connect(confirm_upgrade)
	content.get_node("UpgradePage/Cancel").pressed.connect(close_modal)
	content.get_node("ReportPage/Back").pressed.connect(close_modal)
	content.get_node("GatePage/OpenNight").pressed.connect(enter_night)
	for i in range(4):
		content.get_node("RecruitPage/Recruit%d/Hire" % i).pressed.connect(hire.bind(i))
		content.get_node("RecruitPage/Recruit%d/Detail" % i).pressed.connect(open_candidate.bind(i))
	for i in range(5):
		content.get_node("MarketPage/Stock%d/Buy" % i).pressed.connect(buy_item.bind(i))
		content.get_node("MarketPage/Bag%d/Sell" % i).pressed.connect(sell_item.bind(i))
	person_window.get_node("Close").pressed.connect(close_modal)
	person_window.get_node("PersonTab").pressed.connect(show_person_tab.bind("person"))
	person_window.get_node("GearTab").pressed.connect(show_person_tab.bind("gear"))
	person_window.get_node("SkillTab").pressed.connect(show_person_tab.bind("skill"))
	person_window.get_node("Action").pressed.connect(person_action)
	for slot in Data.SLOTS:
		person_window.get_node("GearPage/%s/Prev" % _slot_node(slot)).pressed.connect(cycle_gear.bind(slot, -1))
		person_window.get_node("GearPage/%s/Next" % _slot_node(slot)).pressed.connect(cycle_gear.bind(slot, 1))
	roster_window.get_node("Close").pressed.connect(close_modal)
	for i in range(16):
		roster_window.get_node("Card%d" % i).gui_input.connect(_roster_card_input.bind(i))
	$ToastTimer.timeout.connect(func(): hud.get_node("Toast").hide())
	if stage_on_start > 0:
		for id in Data.PRESETS[1]:
			buildings[id].level = Data.PRESETS[1][id]
	if not OS.get_cmdline_user_args().has("--test-town"):
		load_progress()
	else:
		save_enabled = false
	if guild_pool.is_empty():
		refresh_guild_pool()
	if market_stock.is_empty():
		refresh_market()
	update_environment()
	update_hud()
	_apply_night_result()
	if stage_on_start > 0:
		set_stage_preview(stage_on_start)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if modal.visible:
				close_modal()
			elif previewing:
				return_to_live()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_F1:
			show_help()

# ------------------------------------------------------------------ helpers

func format_number(value: int) -> String:
	var text := str(value)
	var result := ""
	for i in range(text.length()):
		if i > 0 and (text.length() - i) % 3 == 0:
			result += ","
		result += text[i]
	return result

func toast(message: String) -> void:
	hud.get_node("Toast/Text").text = message
	hud.get_node("Toast").show()
	$ToastTimer.start()

func _slot_node(slot: String) -> String:
	return str(SLOT_NODES.get(slot, slot))

func capacity() -> int:
	return Data.capacity(buildings.manor.level)

func deploy_limit() -> int:
	return Data.deploy_count(buildings.gate.level)

func wall_durability() -> int:
	return Data.durability(buildings.gate.level)

func level_cap(id: String) -> int:
	return 4 if id == "manor" else buildings.manor.level

func at_level_cap(id: String) -> bool:
	return buildings[id].level >= level_cap(id)

func rng_for(salt: int) -> RandomNumberGenerator:
	var generator := RandomNumberGenerator.new()
	generator.seed = 7717 + day * 131 + salt * 977 + roster.size() * 37
	return generator

# ------------------------------------------------------------------ state

func snapshot() -> Dictionary:
	var levels := {}
	for id in buildings:
		levels[id] = buildings[id].level
	return {
		"version": 2,
		"gold": gold,
		"levels": levels,
		"roster": roster.duplicate(true),
		"guild_pool": guild_pool.duplicate(true),
		"inventory": inventory.duplicate(),
		"market_stock": market_stock.duplicate(),
		"market_week": market_week,
		"day": day,
		"next_person_id": next_person_id,
	}

func restore(state: Dictionary) -> void:
	var levels: Dictionary = state.get("levels", {}).duplicate()
	if levels.has("cemetery") and not levels.has("church"):
		levels["church"] = levels["cemetery"]
	levels.erase("cemetery")
	for id in buildings:
		buildings[id].level = 1 if id == "dungeon" else clampi(int(levels.get(id, buildings[id].level)), 0, 4)
	gold = maxi(0, int(state.get("gold", INITIAL_GOLD)))
	roster = []
	for person in state.get("roster", []):
		roster.append(_sanitize_person(person))
	guild_pool = []
	for person in state.get("guild_pool", []):
		guild_pool.append(_sanitize_person(person))
	inventory = []
	for item_id in state.get("inventory", []):
		if Data.ITEMS.has(str(item_id)):
			inventory.append(str(item_id))
	market_stock = []
	for item_id in state.get("market_stock", []):
		if Data.ITEMS.has(str(item_id)):
			market_stock.append(str(item_id))
	market_week = int(state.get("market_week", -1))
	next_person_id = maxi(1, int(state.get("next_person_id", roster.size() + guild_pool.size() + 1)))
	day = maxi(1, int(state.get("day", 1)))
	update_environment()
	update_hud()
	if roster_window.visible:
		refresh_roster_window()

func _sanitize_person(source: Dictionary) -> Dictionary:
	var role: String = str(source.get("role", "游侠"))
	if not Data.ROLES.has(role):
		role = "游侠"
	var person := {
		"id": int(source.get("id", next_person_id)),
		"name": str(source.get("name", "无名者")),
		"race": str(source.get("race", "人类")),
		"role": role,
		"level": clampi(int(source.get("level", 5)), 1, 20),
		"talent": str(source.get("talent", Data.ROLES[role].talents[0])),
		"portrait": str(source.get("portrait", Data.ROLES[role].portrait)),
		"cost": int(source.get("cost", 120)),
		"gear": Data.empty_gear(),
	}
	var gear: Dictionary = source.get("gear", {})
	for slot in Data.SLOTS:
		var item_id: String = str(gear.get(slot, ""))
		if item_id == "" or Data.ITEMS.has(item_id):
			person.gear[slot] = item_id
	return person

func save_progress() -> bool:
	if previewing or not save_enabled:
		return false
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		toast("暂时无法写入本地存档。")
		return false
	file.store_string(JSON.stringify(snapshot(), "\t"))
	file.close()
	return true

func load_progress() -> void:
	if FileAccess.file_exists(save_path):
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
		if raw is Dictionary and int(raw.get("version", 0)) == 2:
			restore(raw)
			return
		toast("存档无法读取，已载入初始城镇。")
		return
	# One-time migration from the resource-era save (gold only, no roster).
	if FileAccess.file_exists(LEGACY_SAVE_PATH):
		var legacy: Variant = JSON.parse_string(FileAccess.get_file_as_string(LEGACY_SAVE_PATH))
		if legacy is Dictionary and int(legacy.get("version", 0)) == 1:
			var owed: Dictionary = legacy.get("resources", {})
			restore({
				"gold": int(owed.get("gold", INITIAL_GOLD)),
				"levels": legacy.get("levels", {}),
				"day": int(legacy.get("day", 1)),
			})
			toast("已按新版规则迁移旧存档：木材与石材折算为金币。")
			save_progress()
			return
	save_progress()

# ------------------------------------------------------------------ hud

func update_hud() -> void:
	hud.get_node("TopBar/Gold").text = format_number(gold)
	hud.get_node("TopBar/RosterValue").text = "%d / %d" % [roster.size(), capacity()]
	hud.get_node("TopBar/Day").text = "晴  /  领地第 %02d 日" % day
	hud.get_node("TopBar/SaveState").text = "阶段预览 · 不影响存档" if previewing else "●  已保存至本地"
	hud.get_node("BottomBar/Overview").text = "返回领地" if previewing else "领地总览"
	var stage: int = preview_stage if previewing else int(buildings.gate.level)
	for i in range(1, 5):
		hud.get_node("BottomBar/Stage%d" % i).set_pressed_no_signal(i == stage)
	hud.get_node("Quest/QuestText").text = "领主府 Lv.%d  ·  编制 %d 人  /  每晚上阵 %d 人" % [buildings.manor.level, capacity(), deploy_limit()]
	var hint: Label = hud.get_node("Hint/HintText")
	hint.text = "点击建筑管理  ·  名册里点开冒险者详情"

func update_environment() -> void:
	var wall_level: int = maxi(1, buildings.gate.level)
	for i in range(1, 5):
		$Environment.get_node("BoundaryLevel%d" % i).visible = i == wall_level
	$Environment/StoneRoads.visible = wall_level >= 2
	$Environment/TownGardens.visible = wall_level >= 2
	$Environment/TownDecorations.visible = wall_level >= 2

# ------------------------------------------------------------------ building window

func open_building(building: Node2D) -> void:
	selected_building = building
	person_window.hide()
	roster_window.hide()
	modal.show()
	window.show()
	refresh_modal()
	show_tab("overview")

func refresh_modal() -> void:
	if not is_instance_valid(selected_building):
		return
	var id: String = selected_building.building_id
	var level: int = selected_building.level
	var data: Dictionary = Data.BUILDINGS[id]
	window.get_node("Title").text = data.name
	window.get_node("Subtitle").text = data.subtitle
	window.get_node("Preview/BuildingArt").texture = building_texture(id, maxi(1, level))
	window.get_node("Preview/Level").text = "未知的深处" if id == "dungeon" else ("等待第一块基石" if level == 0 else "Lv.%d  /  %s" % [level, Data.STAGE_NAMES[level - 1]])
	window.get_node("Preview/Description").text = data.description
	var feature: String = data.get("feature", "")
	window.get_node("FeatureTab").text = feature if feature != "" else "暂未开放"
	window.get_node("FeatureTab").disabled = feature == "" or level == 0
	window.get_node("UpgradeTab").disabled = id == "dungeon"
	var overview := content.get_node("OverviewPage")
	overview.get_node("Heading").text = "未知，正在门后等待。" if id == "dungeon" else ("从一块基石开始。" if level == 0 else "在这里，开启新的故事。")
	overview.get_node("Body").text = data.description
	var value: Variant = data.values[maxi(0, level - 1)]
	var value_text := "%s   %s" % [data.benefit, str(value)]
	if level == 0:
		value_text = "%s   %s" % [data.benefit, "尚未建造"]
	overview.get_node("BenefitCard/Value").text = value_text
	overview.get_node("Note").text = note_for(id, level)
	overview.get_node("GoUpgrade").visible = id != "dungeon"
	overview.get_node("GoUpgrade").text = "已达到最高等级" if level >= 4 else ("领主府等级不足" if at_level_cap(id) and level < 4 else "扩建这座建筑  →")
	overview.get_node("GoUpgrade").disabled = level >= 4
	refresh_upgrade()
	refresh_recruits()
	refresh_market_ui()
	refresh_gate_page()

func note_for(id: String, level: int) -> String:
	match id:
		"manor":
			return "其他建筑的等级不能超过领主府。当前编制上限 %d 人。" % capacity()
		"guild":
			return "今日到访 %d 人。招募上限由领主府决定：%d / %d。" % [guild_pool.size(), roster.size(), capacity()]
		"market":
			return "本周货物刷新于第 %d 周，收购价为售价的六成。" % (int((day - 1) / 7) + 1)
		"gate":
			return "城墙 Lv.%d：每晚上阵 %d 人，耐久 %s。" % [level, deploy_limit(), format_number(wall_durability())]
		"dungeon":
			return "地下城入口常驻开放，不参与等级成长。"
		_:
			return "该建筑的职能仍在设计中，升级只影响外观与将来的功能。"

func building_texture(id: String, level: int) -> Texture2D:
	if id == "dungeon":
		return load("res://assets/buildings/dungeon.png")
	return load("res://assets/buildings/%s_%d.png" % [id, clampi(level, 1, 4)])

func show_tab(tab: String) -> void:
	for name in ["OverviewPage", "UpgradePage", "RecruitPage", "MarketPage", "GatePage", "ReportPage"]:
		content.get_node(name).visible = false
	var page := "OverviewPage"
	if tab == "upgrade":
		page = "UpgradePage"
	elif tab == "recruit":
		page = "RecruitPage"
	elif tab == "market":
		page = "MarketPage"
	elif tab == "gate":
		page = "GatePage"
	elif tab == "report":
		page = "ReportPage"
	content.get_node(page).visible = true
	window.get_node("OverviewTab").set_pressed_no_signal(tab == "overview")
	window.get_node("UpgradeTab").set_pressed_no_signal(tab == "upgrade")
	window.get_node("FeatureTab").set_pressed_no_signal(tab in ["recruit", "market", "gate", "report"])
	if is_instance_valid(selected_building) and tab in ["overview", "upgrade"]:
		window.get_node("Preview/BuildingArt").texture = building_texture(selected_building.building_id, maxi(1, selected_building.level))
	if tab == "upgrade":
		window.get_node("Preview/BuildingArt").texture = load("res://assets/portraits/builder.png")
		window.get_node("Preview/Level").text = "城镇工匠 · 贝拉"
		window.get_node("Preview/Description").text = "每一块石头，都有它的位置。\n\n金币准备妥当，我们就开工吧。"
		refresh_upgrade()

func _feature_tab_pressed() -> void:
	if not is_instance_valid(selected_building):
		return
	match selected_building.building_id:
		"guild":
			show_tab("recruit")
		"market":
			show_tab("market")
		"gate":
			show_tab("gate")
		"dungeon":
			show_dungeon()
		_:
			show_report(Data.BUILDINGS[selected_building.building_id].name, Data.BUILDINGS[selected_building.building_id].description + "\n\n该功能仍在设计中。")

# ------------------------------------------------------------------ upgrades

func refresh_upgrade() -> void:
	if not is_instance_valid(selected_building):
		return
	var page := content.get_node("UpgradePage")
	var id: String = selected_building.building_id
	var level: int = selected_building.level
	var target: int = mini(level + 1, 4)
	page.get_node("Before/Art").texture = building_texture(id, maxi(1, level))
	page.get_node("Before/Art").modulate.a = 0.3 if level == 0 else 1.0
	page.get_node("After/Art").texture = building_texture(id, target)
	page.get_node("Before/Level").text = "未建造" if level == 0 else "Lv.%d" % level
	page.get_node("After/Level").text = "Lv.%d" % target
	var price := Data.cost(id, target)
	var value: Label = page.get_node("GoldCost/Value")
	value.text = "◆  %s  /  %s" % [format_number(price), format_number(gold)]
	value.add_theme_color_override("font_color", Color("4b633a") if gold >= price else Color("a94738"))
	var capped: bool = id != "manor" and target > int(buildings.manor.level)
	page.get_node("Confirm").disabled = gold < price or level >= 4 or id == "dungeon" or capped
	page.get_node("Confirm").text = "已达到最高等级" if level >= 4 else ("确认建造" if level == 0 else "确认升级")
	if id == "dungeon":
		page.get_node("Status").text = "地下城不参与等级成长。"
	elif level >= 4:
		page.get_node("Status").text = "建筑已经达到 4 级。"
	elif capped:
		page.get_node("Status").text = "领主府需要先达到 Lv.%d，其他建筑才能继续扩建。" % target
	elif gold < price:
		page.get_node("Status").text = "金币不足。守夜与远征是目前的金币来源。"
	else:
		page.get_node("Status").text = "金币已备齐，工匠们随时可以开始。"

func confirm_upgrade() -> void:
	if not is_instance_valid(selected_building):
		return
	var id: String = selected_building.building_id
	var level: int = selected_building.level
	if level >= 4 or id == "dungeon":
		return
	if id != "manor" and level + 1 > buildings.manor.level:
		toast("领主府的等级不够，其他建筑不能超过它。")
		return
	var price := Data.cost(id, level + 1)
	if gold < price:
		toast("金币不足，暂时无法施工。")
		return
	gold -= price
	selected_building.level = level + 1
	selected_building.celebrate()
	update_environment()
	update_hud()
	save_progress()
	refresh_modal()
	show_tab("overview")
	toast("%s已%s至 Lv.%d" % [Data.BUILDINGS[id].name, "建造" if level == 0 else "升级", level + 1])

# ------------------------------------------------------------------ guild

func refresh_guild_pool() -> void:
	var generator := rng_for(1)
	var count := generator.randi_range(2, 4)
	guild_pool = []
	var used := {}
	for person in roster:
		used[person.name] = true
	for i in range(count):
		guild_pool.append(_make_candidate(generator, used))

func _make_candidate(generator: RandomNumberGenerator, used: Dictionary) -> Dictionary:
	var name := ""
	for attempt in range(40):
		var candidate: String = Data.NAMES[generator.randi_range(0, Data.NAMES.size() - 1)]
		if not used.has(candidate):
			name = candidate
			break
	if name == "":
		name = "旅人%d" % (next_person_id + 100)
	used[name] = true
	var role: String = Data.ROLE_ORDER[generator.randi_range(0, Data.ROLE_ORDER.size() - 1)]
	var level := generator.randi_range(2, 14)
	var talent: String = Data.ROLES[role].talents[generator.randi_range(0, 2)]
	var person_id := next_person_id
	next_person_id += 1
	return {
		"id": person_id,
		"name": name,
		"race": Data.RACES[generator.randi_range(0, Data.RACES.size() - 1)],
		"role": role,
		"level": level,
		"talent": talent,
		"portrait": Data.ROLES[role].portrait,
		"cost": 40 + level * 12,
		"gear": Data.empty_gear(),
	}

func refresh_recruits() -> void:
	var page := content.get_node("RecruitPage")
	page.get_node("Capacity").text = "今日到访 %d 人    ·    编制 %d / %d    ·    金币 %s" % [guild_pool.size(), roster.size(), capacity(), format_number(gold)]
	var full: bool = roster.size() >= capacity()
	for i in range(4):
		var row := page.get_node("Recruit%d" % i)
		var has: bool = i < guild_pool.size()
		row.visible = has
		if not has:
			continue
		var person: Dictionary = guild_pool[i]
		row.get_node("Portrait").texture = load(person.portrait)
		row.get_node("Name").text = "%s  ·  %s" % [person.name, person.race]
		row.get_node("Role").text = "%s  Lv.%d" % [person.role, person.level]
		row.get_node("Info").text = "天赋：%s     战力 %d" % [person.talent, Data.power(person)]
		var hire: Button = row.get_node("Hire")
		hire.text = "◆ %d 招募" % person.cost
		hire.disabled = full or gold < int(person.cost)
	page.get_node("Note").text = "编制已满，先扩建领主府。" if full else "点击「详情」查看冒险者的装备与能力。"

func hire(index: int) -> void:
	if index < 0 or index >= guild_pool.size():
		return
	if roster.size() >= capacity():
		toast("编制已满，先扩建领主府。")
		return
	var person: Dictionary = guild_pool[index]
	if gold < int(person.cost):
		toast("金币不足。")
		return
	gold -= int(person.cost)
	roster.append(person)
	guild_pool.remove_at(index)
	if selected_source == "pool" and selected_person.get("id", -1) == person.get("id", -2):
		close_modal()
	update_hud()
	refresh_recruits()
	refresh_modal()
	save_progress()
	toast("%s加入了冒险者名册。" % person.name)

func open_candidate(index: int) -> void:
	if index < 0 or index >= guild_pool.size():
		return
	open_person(guild_pool[index], "pool")

# ------------------------------------------------------------------ market

func current_week() -> int:
	return int((day - 1) / 7)

func refresh_market(force: bool = false) -> void:
	if not force and market_week == current_week() and not market_stock.is_empty():
		return
	var generator := rng_for(2)
	var pool := Data.ITEM_ORDER.duplicate()
	market_stock = []
	for i in range(Data.MARKET_SIZE):
		if pool.is_empty():
			break
		var pick: int = generator.randi_range(0, pool.size() - 1)
		market_stock.append(pool[pick])
		pool.remove_at(pick)
	market_week = current_week()

func refresh_market_ui() -> void:
	var page := content.get_node("MarketPage")
	page.get_node("Heading").text = "商人 · 第 %d 周的货物" % (current_week() + 1)
	for i in range(5):
		var row := page.get_node("Stock%d" % i)
		var has: bool = i < market_stock.size()
		row.visible = has
		if has:
			var item_id: String = market_stock[i]
			var item: Dictionary = Data.ITEMS[item_id]
			row.get_node("Glyph/Text").text = Data.SLOT_GLYPH[_slot_for_item(item_id)]
			row.get_node("Name").text = item.name
			row.get_node("Attr").text = _item_spec(item)
			row.get_node("Buy").text = "◆ %d" % item.price
			row.get_node("Buy").disabled = gold < int(item.price)
	for i in range(5):
		var row := page.get_node("Bag%d" % i)
		var has: bool = i < inventory.size()
		row.visible = has
		if has:
			var item_id: String = inventory[i]
			var item: Dictionary = Data.ITEMS[item_id]
			row.get_node("Glyph/Text").text = Data.SLOT_GLYPH[_slot_for_item(item_id)]
			row.get_node("Name").text = item.name
			row.get_node("Attr").text = _item_spec(item)
			row.get_node("Sell").text = "◆ %d" % Data.sell_price(item_id)
			row.get_node("Sell").disabled = false
	page.get_node("BagNote").text = ("行囊 %d 件 · 每周日重排货物" % inventory.size()) if inventory.size() > 0 else "行囊空空如也。"

func _slot_for_item(item_id: String) -> String:
	var slot: String = Data.ITEMS[item_id].slot
	return "trinket1" if slot == "trinket" else slot

func _item_spec(item: Dictionary) -> String:
	var parts := []
	if int(item.atk) != 0:
		parts.append("攻 %+d" % int(item.atk))
	if int(item.def) != 0:
		parts.append("防 %+d" % int(item.def))
	if int(item.hp) != 0:
		parts.append("体 %+d" % int(item.hp))
	return "  ".join(parts) if not parts.is_empty() else "无属性"

func buy_item(index: int) -> void:
	if index < 0 or index >= market_stock.size():
		return
	var item_id: String = market_stock[index]
	var price: int = int(Data.ITEMS[item_id].price)
	if gold < price:
		toast("金币不足。")
		return
	gold -= price
	inventory.append(item_id)
	market_stock.remove_at(index)
	update_hud()
	refresh_market_ui()
	refresh_recruits()
	save_progress()
	toast("买下了%s。" % Data.ITEMS[item_id].name)

func sell_item(index: int) -> void:
	if index < 0 or index >= inventory.size():
		return
	var item_id: String = inventory[index]
	gold += Data.sell_price(item_id)
	inventory.remove_at(index)
	update_hud()
	refresh_market_ui()
	save_progress()
	toast("卖出了%s。" % Data.ITEMS[item_id].name)

# ------------------------------------------------------------------ gate & night

func refresh_gate_page() -> void:
	var page := content.get_node("GatePage")
	var level: int = buildings.gate.level
	page.get_node("LevelValue").text = "Lv.%d" % level
	page.get_node("DeployValue").text = "%d 人" % deploy_limit()
	page.get_node("DurabilityValue").text = format_number(wall_durability())
	page.get_node("Note").text = "城墙决定每晚上阵的冒险者人数（等级 0-4：4 / 6 / 8 / 10 / 12），\n耐久随等级提升。守夜结束后进入新的一天。"

func deployed_roster() -> Array:
	var sorted := roster.duplicate()
	sorted.sort_custom(func(a, b): return Data.power(a) > Data.power(b))
	var limit: int = mini(deploy_limit(), sorted.size())
	return sorted.slice(0, limit)

func prepare_night() -> Dictionary:
	var party: Array = deployed_roster()
	return {
		"deployed": party.duplicate(true),
		"gate_level": int(buildings.gate.level),
		"day": day,
		"durability": wall_durability(),
	}

func enter_night() -> void:
	if roster.is_empty():
		toast("名册里还没有冒险者，先去工会招募。")
		return
	NightRun.begin(prepare_night())
	get_tree().change_scene_to_file("res://scenes/night_siege.tscn")

func _apply_night_result() -> void:
	if NightRun == null or not NightRun.finished:
		return
	var won: bool = NightRun.victory
	var reward: int = NightRun.reward
	gold += reward
	NightRun.clear()
	advance_day()
	toast("%s：领取 ◆%d 金币，迎来了新的清晨。" % ["守夜成功" if won else "守夜失败", reward])

func advance_day() -> void:
	day += 1
	refresh_guild_pool()
	refresh_market()
	update_hud()
	if window.visible:
		refresh_modal()
	if roster_window.visible:
		refresh_roster_window()
	save_progress()

# ------------------------------------------------------------------ roster & person

func open_roster() -> void:
	window.hide()
	person_window.hide()
	modal.show()
	roster_window.show()
	refresh_roster_window()

func refresh_roster_window() -> void:
	roster_window.get_node("Capacity").text = "编制 %d / %d    ·    每晚上阵 %d 人" % [roster.size(), capacity(), deploy_limit()]
	roster_window.get_node("EmptyTip").visible = roster.is_empty()
	for i in range(16):
		var card: Control = roster_window.get_node("Card%d" % i)
		var has: bool = i < roster.size()
		card.visible = has
		if not has:
			continue
		var person: Dictionary = roster[i]
		card.get_node("Portrait").texture = load(person.portrait)
		card.get_node("Name").text = person.name
		card.get_node("Level").text = "%s Lv.%d" % [person.role, person.level]
		card.get_node("Power").text = "战力 %d" % Data.power(person)

func _roster_card_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if index >= 0 and index < roster.size():
			open_person(roster[index], "roster")

func open_person(person: Dictionary, source: String) -> void:
	selected_person = person
	selected_source = source
	var gear_tab: Button = person_window.get_node("GearTab")
	gear_tab.visible = source == "roster"
	(person_window.get_node("SkillTab") as Button).position.x = 826.0 if gear_tab.visible else 588.0
	window.hide()
	roster_window.hide()
	modal.show()
	person_window.show()
	refresh_person()
	show_person_tab("person")

func refresh_person() -> void:
	if selected_person.is_empty():
		return
	var person := selected_person
	var role: Dictionary = Data.ROLES[person.role]
	person_window.get_node("Title").text = person.name
	person_window.get_node("Portrait").texture = load(person.portrait)
	person_window.get_node("Name").text = person.name
	person_window.get_node("Meta").text = "%s  ·  %s  ·  Lv.%d" % [person.race, person.role, person.level]
	var stats: Dictionary = Data.stats(person)
	person_window.get_node("PersonPage/Stats").text = "等级   Lv.%d\n种族   %s\n职业   %s\n天赋   %s\n\n生命   %d        攻击   %d        防御   %d\n战力   %d" % [person.level, person.race, person.role, person.talent, stats.hp, stats.atk, stats.def, Data.power(person)]
	person_window.get_node("PersonPage/Bio").text = "%s是一名%s出身的%s。\n%s" % [person.name, person.race, person.role, role.talents[0] + "让身边的人愿意跟着他走。"]
	person_window.get_node("SkillPage/Text").text = "天赋 · %s\n\n%s\n\n技能树仍在整理中：后续将按职业开放主动与被动能力。" % [person.talent, "以" + person.talent + "为核心的战斗风格。"]
	for slot in Data.SLOTS:
		var key: String = _slot_node(slot)
		var row := person_window.get_node("GearPage/%s" % key)
		var item_id: String = person.gear.get(slot, "")
		var glyph: Label = row.get_node("Glyph/Text")
		glyph.text = Data.SLOT_GLYPH[slot]
		row.get_node("SlotName").text = Data.SLOT_NAMES[slot]
		if item_id == "":
			row.get_node("ItemName").text = "— 空 —"
			row.get_node("Attr").text = "点击 ▶ 装备一件" + Data.SLOT_NAMES[slot]
		else:
			var item: Dictionary = Data.ITEMS[item_id]
			row.get_node("ItemName").text = item.name
			row.get_node("Attr").text = "%s    %s" % [_item_spec(item), item.note]
	var action: Button = person_window.get_node("Action")
	if selected_source == "pool":
		action.show()
		action.text = "招募 %s · ◆ %d" % [person.name, int(person.cost)]
		action.disabled = roster.size() >= capacity() or gold < int(person.cost)
	else:
		action.hide()
	person_window.get_node("GearPage/Note").text = "行囊 %d 件 · 点击 ◀ ▶ 在当前栏位可用的装备间切换" % inventory.size()

func show_person_tab(tab: String) -> void:
	if tab == "gear" and not person_window.get_node("GearTab").visible:
		tab = "person"
	for name in ["PersonPage", "GearPage", "SkillPage"]:
		person_window.get_node(name).visible = name.to_lower().begins_with(tab)
	person_window.get_node("PersonTab").set_pressed_no_signal(tab == "person")
	person_window.get_node("GearTab").set_pressed_no_signal(tab == "gear")
	person_window.get_node("SkillTab").set_pressed_no_signal(tab == "skill")

func cycle_gear(slot: String, direction: int) -> void:
	if selected_person.is_empty():
		return
	var current: String = selected_person.gear.get(slot, "")
	var options := [""]
	if current != "":
		options.append(current)
	for item_id in inventory:
		if Data.ITEMS[item_id].slot == Data.SLOT_TYPE[slot]:
			options.append(item_id)
	if options.size() <= 1:
		toast("行囊里没有可用的%s。" % Data.SLOT_NAMES[slot])
		return
	var index: int = options.find(current)
	index = posmod(index + direction, options.size())
	var chosen: String = options[index]
	if chosen == current:
		return
	selected_person.gear[slot] = ""
	if current != "":
		inventory.append(current)
	if chosen != "":
		inventory.erase(chosen)
		selected_person.gear[slot] = chosen
	refresh_person()
	refresh_market_ui()
	update_hud()
	save_progress()

func person_action() -> void:
	if selected_person.is_empty() or selected_source != "pool":
		return
	for i in range(guild_pool.size()):
		if guild_pool[i].get("id", -1) == selected_person.get("id", -2):
			hire(i)
			return

# ------------------------------------------------------------------ pages

func show_overview() -> void:
	if previewing:
		return_to_live()
		return
	modal.show()
	window.show()
	person_window.hide()
	roster_window.hide()
	open_building(buildings.manor)
	var text := ""
	for id in ["manor", "guild", "library", "church", "embassy", "tavern", "market", "gate"]:
		text += "%s    %s\n" % [Data.BUILDINGS[id].name, "未建造" if buildings[id].level == 0 else "Lv.%d" % buildings[id].level]
	text += "\n冒险者名册 %d / %d 人    ·    每晚上阵 %d 人    ·    领地第 %d 日" % [roster.size(), capacity(), deploy_limit(), day]
	show_report("暮星镇 · 领地总览", text)

func show_dungeon() -> void:
	var party := "尚未招募冒险者，请先前往冒险者工会。" if roster.is_empty() else "当前名册：\n"
	if not roster.is_empty():
		for person in roster:
			party += "  %s  ·  %s Lv.%d\n" % [person.name, person.role, person.level]
	show_report("地下城 · 远征准备", party + "\n入口已开放。战斗场景尚未接入，\n这里的队伍会在夜晚守城时上阵。")

func show_report(title: String, body: String) -> void:
	window.show()
	person_window.hide()
	roster_window.hide()
	content.get_node("ReportPage/Heading").text = title
	content.get_node("ReportPage/Text").text = body
	show_tab("report")

func show_help() -> void:
	modal.show()
	window.show()
	open_building(buildings.manor)
	show_report("领主指南", "只有金币一种资源，建筑事务已取消。\n\n· 领主府决定编制与扩建上限：其他建筑不能超过领主府等级。\n· 冒险者工会每天刷新 2 – 4 人到访，点开即可查看详情。\n· 冒险者可以装备武器、护甲与两件饰品；商人在酒馆旁收购与出售装备，每周换一批货。\n· 城墙决定每晚上阵人数（4 / 6 / 8 / 10 / 12）与耐久。\n· 「夜晚守城」结束本日并结算金币，同时刷新工会名册。\n\nEsc 关闭窗口  /  F1 查看本指南。")

func close_modal() -> void:
	modal.hide()
	window.hide()
	person_window.hide()
	roster_window.hide()
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)

# ------------------------------------------------------------------ stage preview

func set_stage_preview(stage: int) -> void:
	if not previewing:
		live_snapshot = snapshot()
	previewing = true
	preview_stage = clampi(stage, 1, 4)
	close_modal()
	var state := snapshot()
	state["levels"] = Data.PRESETS[preview_stage - 1]
	state["gold"] = INITIAL_GOLD
	restore(state)
	toast("正在预览 · %s    /    点击「返回领地」恢复进度" % Data.STAGE_NAMES[preview_stage - 1])

func return_to_live() -> void:
	if not previewing:
		return
	previewing = false
	restore(live_snapshot)
	live_snapshot.clear()
	close_modal()
	toast("已返回你的领地，建设进度已恢复。")
