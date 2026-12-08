@tool
extends Node2D
## Each level is an authored Sprite2D saved in the building's .tscn.
signal selected(building: Node2D)

@export var building_id: String = "guild"
@export_range(0, 4) var level: int = 2:
	set(value):
		level = clampi(value, 0, 4)
		if is_inside_tree():
			refresh()

var hovering := false

func _ready() -> void:
	refresh()
	if Engine.is_editor_hint():
		return
	$HitArea.input_event.connect(_on_input)
	$HitArea.mouse_entered.connect(_on_enter)
	$HitArea.mouse_exited.connect(_on_exit)

func refresh() -> void:
	for i in range(1, 5):
		var tier := get_node_or_null("Level%d" % i)
		if tier:
			tier.visible = i == maxi(level, 1) and level > 0
	$ConstructionLot.visible = level == 0
	var data: Dictionary = preload("res://scripts/town_data.gd").BUILDINGS.get(building_id, {})
	$Nameplate/Text.text = str(data.get("name", building_id)) + ("  ·  待建" if level == 0 else ("" if building_id == "dungeon" else "  ·  Lv.%d" % level))
	$Nameplate.modulate = Color(1, 1, 1, 0.95 if hovering else 0.83)
	$Selection.visible = hovering

func _on_input(_viewport: Node, event: InputEvent, _shape: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		selected.emit(self)
		get_viewport().set_input_as_handled()

func _on_enter() -> void:
	hovering = true
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	refresh()
	for i in range(1, 5):
		var sprite := get_node_or_null("Level%d" % i)
		if sprite:
			sprite.modulate = Color(1.12, 1.1, 1.04)

func _on_exit() -> void:
	hovering = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	refresh()
	for i in range(1, 5):
		var sprite := get_node_or_null("Level%d" % i)
		if sprite:
			sprite.modulate = Color.WHITE

func celebrate() -> void:
	var tween := create_tween()
	modulate = Color(1.5, 1.4, 1.1)
	tween.tween_property(self, "modulate", Color.WHITE, 0.7)
