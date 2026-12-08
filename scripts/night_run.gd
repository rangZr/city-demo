extends Node
## 夜晚守城的跨场景数据（自动加载单例）。
## 城镇把上阵名单与城墙状态写进来，守城场景读取它，结束后把结果写回。

var active := false
var finished := false
var deployed: Array = []
var gate_level := 1
var day := 1
var durability := 0
var victory := false
var reward := 0
var kills := 0
var wall_left := 0

func begin(payload: Dictionary) -> void:
	active = true
	finished = false
	deployed = payload.get("deployed", []).duplicate(true)
	gate_level = int(payload.get("gate_level", 1))
	day = int(payload.get("day", 1))
	durability = int(payload.get("durability", 500))
	victory = false
	reward = 0
	kills = 0
	wall_left = 0

func complete(result: Dictionary) -> void:
	finished = true
	active = false
	victory = bool(result.get("victory", false))
	reward = int(result.get("reward", 0))
	kills = int(result.get("kills", 0))
	wall_left = int(result.get("wall_left", 0))

func clear() -> void:
	active = false
	finished = false
	deployed = []
	reward = 0
	kills = 0
	victory = false
	wall_left = 0
