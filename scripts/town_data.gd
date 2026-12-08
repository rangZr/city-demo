extends RefCounted
## All balance values and content pools live here, independently of the scenes.
## Only gold is a resource: wood and stone were removed with the daily building
## errands, so prices, rewards and equipment all speak in gold.

const BUILDINGS := {
	"manor": {
		"name": "领主府", "subtitle": "LORD'S MANOR", "symbol": "♜",
		"description": "城镇的心脏。领主在此分配编制，决定谁去守夜。\n领主府每升一级，其他建筑的扩建上限随之提高，冒险者编制也随之扩大。",
		"benefit": "冒险者编制上限", "values": [4, 8, 12, 16], "suffix": " 人", "feature": "",
	},
	"guild": {
		"name": "冒险者工会", "subtitle": "ADVENTURERS GUILD", "symbol": "⚑",
		"description": "每天都有新的面孔推门而入。\n工会在每个清晨刷新 2 – 4 名到访的冒险者，点击名册查看详情再决定是否招募。",
		"benefit": "每日到访冒险者", "values": ["2 – 4 人", "2 – 4 人", "2 – 4 人", "2 – 4 人"], "suffix": "", "feature": "冒险者名册",
	},
	"library": {
		"name": "图书馆", "subtitle": "THE GRAND LIBRARY", "symbol": "◈",
		"description": "泛黄的书页记录着古老的防御术。\n这里将负责城镇的科技研发，具体方向仍在整理中。",
		"benefit": "科技研发", "values": ["待定", "待定", "待定", "待定"], "suffix": "", "feature": "",
	},
	"church": {
		"name": "教堂", "subtitle": "THE GRAND CHAPEL", "symbol": "✧",
		"description": "钟声穿过石廊，彩窗下是整座城镇的守望。\n教堂的职能仍在讨论中，暂未开放具体事务。",
		"benefit": "信仰与守望", "values": ["待定", "待定", "待定", "待定"], "suffix": "", "feature": "",
	},
	"embassy": {
		"name": "外交馆", "subtitle": "DIPLOMATIC HALL", "symbol": "⚑",
		"description": "远方的旗帜在此相遇。\n外交馆的职能仍在讨论中，暂未开放具体事务。",
		"benefit": "城邦往来", "values": ["待定", "待定", "待定", "待定"], "suffix": "", "feature": "",
	},
	"tavern": {
		"name": "酒馆", "subtitle": "THE AMBER TAVERN", "symbol": "♧",
		"description": "炉火、麦酒和讲不完的远方故事。\n酒馆的职能仍在讨论中，暂未开放具体事务。",
		"benefit": "休整与传闻", "values": ["待定", "待定", "待定", "待定"], "suffix": "", "feature": "",
	},
	"market": {
		"name": "商人", "subtitle": "THE TRADING QUARTER", "symbol": "◇",
		"description": "满载货物的马车停在集市。\n商人每周带来一批冒险者装备，也收购你不再需要的旧物。",
		"benefit": "每周装备批次", "values": ["每周刷新", "每周刷新", "每周刷新", "每周刷新"], "suffix": "", "feature": "装备商店",
	},
	"gate": {
		"name": "城门", "subtitle": "THE TOWN GATE", "symbol": "♜",
		"description": "从木栅到石垒，城门是城镇唯一的入口。\n城墙决定每晚上阵的冒险者人数，也决定城防耐久。",
		"benefit": "每晚上阵人数", "values": [6, 8, 10, 12], "suffix": " 人", "feature": "城墙防线",
	},
	"dungeon": {
		"name": "地下城", "subtitle": "THE FORGOTTEN DEPTHS", "symbol": "◈",
		"description": "城门之外，青色火焰终年不息。\n石阶通往未知的深处，等待整装待发的队伍。",
		"benefit": "探索准备", "values": ["入口常驻", "入口常驻", "入口常驻", "入口常驻"], "suffix": "", "feature": "远征准备",
	},
}

const STAGE_NAMES := ["初建营地", "林间城镇", "石筑要塞", "辉煌王城"]
const PRESETS := [
	{"guild": 1, "manor": 1, "library": 0, "embassy": 0, "tavern": 0, "church": 0, "market": 0, "gate": 1, "dungeon": 1},
	{"guild": 2, "manor": 2, "library": 1, "embassy": 0, "tavern": 0, "church": 0, "market": 1, "gate": 2, "dungeon": 1},
	{"guild": 3, "manor": 3, "library": 3, "embassy": 1, "tavern": 2, "church": 1, "market": 3, "gate": 3, "dungeon": 1},
	{"guild": 4, "manor": 4, "library": 4, "embassy": 4, "tavern": 4, "church": 4, "market": 4, "gate": 4, "dungeon": 1},
]

## Upgrade prices in gold, indexed by the level being reached (2 -> 4).
const PRICES := [160, 380, 850]
const PRICE_MULTIPLIER := {"manor": 1.5, "gate": 1.3}

## How many adventurers can be on the roster for manor levels 1-4.
const CAPACITY := [4, 8, 12, 16]
## How many adventurers can hold the wall at night for gate levels 0-4.
const DEPLOY := [4, 6, 8, 10, 12]
## Wall durability for gate levels 0-4.
const DURABILITY := [0, 500, 1200, 2400, 4000]

## Candidate pool: names, races and the roles that carry a portrait.
const NAMES := ["艾琳", "格蕾", "米娅", "罗德", "希尔达", "卡兰", "诺娅", "特奥", "贝恩", "伊芙", "卢卡", "瑟拉", "奥托", "薇拉", "杰洛", "莉安", "柯林", "黛西"]
const RACES := ["人类", "矮人", "精灵", "半身人"]
const ROLES := {
	"治愈师": {"portrait": "res://assets/portraits/healer.png", "hp": 58, "atk": 6, "def": 5, "talents": ["治愈术", "圣言", "守护祷言"]},
	"铸造师": {"portrait": "res://assets/portraits/smith.png", "hp": 84, "atk": 11, "def": 9, "talents": ["锻造", "重锤", "铁壁"]},
	"游侠": {"portrait": "res://assets/portraits/ranger.png", "hp": 70, "atk": 15, "def": 4, "talents": ["寻踪", "连射", "陷阱"]},
	"学者": {"portrait": "res://assets/portraits/healer.png", "hp": 52, "atk": 9, "def": 3, "talents": ["辨识", "秘术", "星象"]},
}
const ROLE_ORDER := ["治愈师", "游侠", "铸造师", "学者"]

const SLOTS := ["weapon", "armor", "trinket1", "trinket2"]
const SLOT_NAMES := {"weapon": "武器", "armor": "护甲", "trinket1": "饰品一", "trinket2": "饰品二"}
const SLOT_TYPE := {"weapon": "weapon", "armor": "armor", "trinket1": "trinket", "trinket2": "trinket"}
const SLOT_GLYPH := {"weapon": "武", "armor": "甲", "trinket1": "饰", "trinket2": "饰"}

## Equipment the merchant can stock. Trinkets fit either trinket slot.
const ITEMS := {
	"iron_sword": {"name": "铁剑", "slot": "weapon", "atk": 6, "def": 0, "hp": 0, "price": 220, "note": "基础双手剑，稳定可靠。"},
	"hunting_bow": {"name": "猎弓", "slot": "weapon", "atk": 9, "def": 0, "hp": 0, "price": 300, "note": "轻便的远程武器。"},
	"oak_staff": {"name": "橡木法杖", "slot": "weapon", "atk": 5, "def": 0, "hp": 8, "price": 260, "note": "杖头的符文微微发亮。"},
	"war_pick": {"name": "战镐", "slot": "weapon", "atk": 11, "def": -1, "hp": 0, "price": 380, "note": "矮人锻造，破甲极佳。"},
	"leather_armor": {"name": "皮甲", "slot": "armor", "atk": 0, "def": 4, "hp": 8, "price": 210, "note": "轻便，不妨碍行动。"},
	"chain_mail": {"name": "锁子甲", "slot": "armor", "atk": 0, "def": 8, "hp": 4, "price": 330, "note": "环环相扣的铁网。"},
	"travel_cloak": {"name": "旅人斗篷", "slot": "armor", "atk": 0, "def": 2, "hp": 14, "price": 250, "note": "挡风，也挡一点刀。"},
	"lucky_charm": {"name": "幸运护符", "slot": "trinket", "atk": 2, "def": 0, "hp": 6, "price": 180, "note": "据说能让人躲开要害。"},
	"owl_totem": {"name": "夜枭图腾", "slot": "trinket", "atk": 0, "def": 3, "hp": 2, "price": 200, "note": "夜里看得更清楚。"},
	"ember_ring": {"name": "余烬戒指", "slot": "trinket", "atk": 4, "def": 0, "hp": 0, "price": 260, "note": "戒面里封着一小簇火。"},
	"iron_band": {"name": "铁环", "slot": "trinket", "atk": 1, "def": 2, "hp": 0, "price": 140, "note": "朴素，但结实。"},
}
const ITEM_ORDER := ["iron_sword", "hunting_bow", "oak_staff", "war_pick", "leather_armor", "chain_mail", "travel_cloak", "lucky_charm", "owl_totem", "ember_ring", "iron_band"]

const MARKET_SIZE := 5
const SELL_RATE := 0.6

static func cost(id: String, target: int) -> int:
	var base: int = PRICES[clampi(target - 2, 0, 2)]
	return int(round(base * float(PRICE_MULTIPLIER.get(id, 1.0))))

static func capacity(manor_level: int) -> int:
	return CAPACITY[clampi(manor_level - 1, 0, 3)]

static func deploy_count(gate_level: int) -> int:
	return DEPLOY[clampi(gate_level, 0, 4)]

static func durability(gate_level: int) -> int:
	return DURABILITY[clampi(gate_level, 0, 4)]

static func item(item_id: String) -> Dictionary:
	return ITEMS.get(item_id, {})

static func sell_price(item_id: String) -> int:
	return int(round(float(ITEMS[item_id].price) * SELL_RATE))

## Adventurer numbers: base role stats scaled by level, plus every equipped item.
static func stats(adventurer: Dictionary) -> Dictionary:
	var role: Dictionary = ROLES[adventurer.role]
	var level: int = int(adventurer.level)
	var hp: int = int(role.hp) + level * 4
	var atk: int = int(role.atk) + level
	var def: int = int(role.def) + int(level * 0.5)
	for slot in SLOTS:
		var item_id: String = adventurer.gear.get(slot, "")
		if item_id == "" or not ITEMS.has(item_id):
			continue
		hp += int(ITEMS[item_id].hp)
		atk += int(ITEMS[item_id].atk)
		def += int(ITEMS[item_id].def)
	return {"hp": maxi(1, hp), "atk": maxi(0, atk), "def": maxi(0, def)}

static func power(adventurer: Dictionary) -> int:
	var s := stats(adventurer)
	return int(s.atk * 3 + s.def * 2 + s.hp * 0.4)

static func empty_gear() -> Dictionary:
	var gear := {}
	for slot in SLOTS:
		gear[slot] = ""
	return gear
