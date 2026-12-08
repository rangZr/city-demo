extends SceneTree
## Authoring utility. Rebuilds res://scenes/environment.tscn: ground, paved
## courtyard, the four wall variants and every tree / prop sprite.
##
## Layout rules that keep the result from clipping:
##  * The wall ring is generated from one spec, so all four walls share the same
##    ground line and the gate opening is cut out of the bottom wall exactly.
##  * Nothing random is placed until it passes an occupancy test against the
##    buildings, their nameplates, the wall band, the gate, the dungeon and the
##    gate approach. Trees north of the wall sit behind it (z_index 0), trees
##    south of it stand in front (z_index 6), so no tree slices a wall open.
## This script never runs during gameplay.

const WORLD := Vector2(1600, 1080)

## Wall ring. All four runs are anchored on these ground lines.
const RING := {"left": 140.0, "right": 1460.0, "top": 172.0, "bottom": 836.0}
## Half width of the gap left in the bottom wall for the gate arch.
const GATE_OPENING := 52.0
## Highest pixel of the tallest wall ornament; anything in front of the wall has
## to stay below this line so the wall silhouette is never broken.
const WALL_SKYLINE := 736.0
const GATE_X := 800.0
## The gate node's ground line; the wall ring must share it.
const GATE_BASE := 836.0

## Per upgrade level: sprite ids, drawn height / thickness / segment length.
const STYLES := [
	{"horizontal": "fence_low_horizontal", "vertical": "fence_low_vertical", "post": "fence_low_post", "height": 40.0, "thickness": 32.0},
	{"horizontal": "palisade_horizontal", "vertical": "palisade_vertical", "post": "fence_low_post", "height": 64.0, "thickness": 40.0},
	{"horizontal": "wall_stone_horizontal", "vertical": "wall_stone_vertical", "post": "wall_stone_post", "height": 78.0, "thickness": 40.0},
	{"horizontal": "wall_luxury_horizontal", "vertical": "wall_luxury_vertical", "post": "wall_stone_post", "height": 82.0, "thickness": 40.0},
]

## Building footprints at level 4 (the largest tier) plus their nameplates.
const BUILDINGS := [
	{"box": Rect2(663, 100, 274, 230), "plate": Rect2(670, 339, 260, 31)},
	{"box": Rect2(197, 205, 296, 220), "plate": Rect2(221, 434, 248, 31)},
	{"box": Rect2(1134, 112, 242, 210), "plate": Rect2(1140, 331, 231, 31)},
	{"box": Rect2(622, 328, 356, 280), "plate": Rect2(651, 617, 298, 31)},
	{"box": Rect2(1120, 356, 280, 192), "plate": Rect2(1142, 557, 235, 31)},
	{"box": Rect2(187, 481, 286, 255), "plate": Rect2(206, 745, 248, 31)},
	{"box": Rect2(1115, 571, 290, 179), "plate": Rect2(1138, 759, 244, 31)},
	{"box": Rect2(677, 651, 246, 185), "plate": Rect2(700, 845, 200, 31)},
	{"box": Rect2(716, 888, 168, 90), "plate": Rect2(722, 984, 156, 26)},
]

## Ground kept clear so the gate always reads as a passage.
const RESERVED := [
	Rect2(720, 836, 160, 150),
]

## Grass islands left inside the paved courtyard (the courtyard trees stand on
## these); everything else inside the ring is paved stone.
const BEDS := [
	Rect2(496, 250, 160, 84),
	Rect2(980, 416, 124, 304),
	Rect2(480, 544, 160, 192),
]

var world: Node2D
var tiles: TileSet
var counter := 0
var rng := RandomNumberGenerator.new()
var tree_rects: Array[Rect2] = []
var prop_rects: Array[Rect2] = []
var wall_rects: Array[Rect2] = []

func _initialize() -> void:
	call_deferred("build")

func own(node: Node, parent: Node) -> void:
	parent.add_child(node)
	node.owner = world

func atlas(index: int) -> Vector2i:
	return Vector2i(index % 8, index / 8)

func layer(label: String, depth: int) -> TileMapLayer:
	var result := TileMapLayer.new()
	result.name = label
	result.tile_set = tiles
	result.z_index = depth
	own(result, world)
	return result

func group(label: String, depth: int = 0) -> Node2D:
	var result := Node2D.new()
	result.name = label
	result.z_index = depth
	own(result, world)
	return result

func sprite(id: String, category: String, pos: Vector2, size: Vector2, parent: Node2D) -> Sprite2D:
	var texture: Texture2D = load("res://assets/environment/Sprites/%s/%s.png" % [category, id])
	var result := Sprite2D.new()
	counter += 1
	result.name = "%s_%03d" % [id.to_pascal_case(), counter]
	result.texture = texture
	result.position = pos
	result.offset = Vector2(0, -texture.get_height() * 0.5)
	result.scale = size / texture.get_size()
	own(result, parent)
	return result

## Rect a base-anchored sprite occupies, in world pixels.
func sprite_rect(pos: Vector2, size: Vector2) -> Rect2:
	return Rect2(pos.x - size.x * 0.5, pos.y - size.y, size.x, size.y)

func overlaps_any(rect: Rect2, list: Array) -> bool:
	for other in list:
		if rect.intersects(other):
			return true
	return false

func hits_building(rect: Rect2) -> bool:
	for b in BUILDINGS:
		if rect.intersects(b.box) or rect.intersects(b.plate):
			return true
	return false

func blocked(rect: Rect2, allow_wall: bool = false) -> bool:
	if hits_building(rect):
		return true
	if not allow_wall and overlaps_any(rect, wall_rects):
		return true
	return overlaps_any(rect, RESERVED)

# ---------------------------------------------------------------- ground

## Courtyard paving: one large rounded courtyard with the garden islands carved
## out, plus the strip that runs from the gate down to the dungeon.
func paved(p: Vector2) -> bool:
	var plaza := Rect2(176, 186, 1248, 640)
	var radius := 74.0
	if plaza.has_point(p):
		var carved := false
		for bed in BEDS:
			if bed.has_point(p):
				carved = true
				break
		if not carved:
			var inner := plaza.grow(-radius)
			if inner.has_point(p):
				return true
			var corner := Vector2(
				clampf(p.x, inner.position.x, inner.position.x + inner.size.x),
				clampf(p.y, inner.position.y, inner.position.y + inner.size.y))
			if p.distance_to(corner) <= radius:
				return true
	# approach outside the gate
	if absf(p.x - GATE_X) < 62.0 and p.y > 836.0 and p.y < 1016.0:
		return true
	return false

func dirt(p: Vector2) -> bool:
	if absf(p.x - GATE_X) < 54.0 and p.y > 190.0:
		return true
	if p.x > 250.0 and p.x < 1350.0:
		if absf(p.y - 430.0) < 34.0 or absf(p.y - 610.0) < 34.0:
			return true
	if p.y > 300.0 and p.y < 720.0:
		if absf(p.x - 560.0) < 30.0 or absf(p.x - 1045.0) < 30.0:
			return true
	return false

func water(p: Vector2) -> bool:
	return p.x > 1516.0 - p.y * 0.40 and p.y < 250.0

func path_layer(label: String, first: int, test: Callable) -> TileMapLayer:
	var result := layer(label, -18)
	var offsets := [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.ONE, Vector2i.DOWN]
	for y in range(34):
		for x in range(50):
			var mask := 0
			for i in range(4):
				var p := Vector2(Vector2i(x, y) + offsets[i]) * 32.0
				if test.call(p):
					mask |= 1 << i
			if mask > 0:
				result.set_cell(Vector2i(x, y), 0, atlas(first + mask))
	return result

# ---------------------------------------------------------------- walls

## A sprite cut from a texture region, still anchored on its base line.
func sprite_region(id: String, category: String, pos: Vector2, size: Vector2, region: Rect2, parent: Node2D) -> Sprite2D:
	var texture: Texture2D = load("res://assets/environment/Sprites/%s/%s.png" % [category, id])
	var result := Sprite2D.new()
	counter += 1
	result.name = "%s_%03d" % [id.to_pascal_case(), counter]
	result.texture = texture
	result.region_enabled = true
	result.region_rect = region
	result.position = pos
	result.offset = Vector2(0, -region.size.y * 0.5)
	result.scale = size / region.size
	own(result, parent)
	return result

## One horizontal run, split into equal segments so the run lands exactly on both
## end points (a fixed step leaves gaps next to the gate opening).
func horizontal_run(parent: Node2D, style: Dictionary, base_y: float, from_x: float, to_x: float) -> void:
	var span: float = to_x - from_x
	if span <= 4.0:
		return
	var count: int = maxi(1, int(round(span / 112.0)))
	var width: float = span / count
	for i in range(count):
		var center := from_x + width * (i + 0.5)
		var size := Vector2(width + 6.0, style.height)
		sprite(style.horizontal, "boundaries", Vector2(center, base_y), size, parent)
		wall_rects.append(sprite_rect(Vector2(center, base_y), size))

## Vertical runs. The vertical wall art is a single capped pillar: tiling the
## whole sprite would repeat its rounded ends and read as a chain of separate
## posts. So the run keeps one cap at each end and tiles only the brick body.
func vertical_run(parent: Node2D, style: Dictionary, x: float, from_y: float, to_y: float) -> void:
	var span: float = to_y - from_y
	if span <= 16.0:
		return
	var texture: Texture2D = load("res://assets/environment/Sprites/boundaries/%s.png" % style.vertical)
	var tex: Vector2 = texture.get_size()
	var cap: float = roundf(tex.y * 0.09)
	var body: float = tex.y - cap * 2.0
	var scale: float = style.thickness / tex.x
	var cap_h: float = cap * scale
	var body_span: float = span - cap_h * 2.0
	var tiles: int = maxi(1, int(round(body_span / (body * scale))))
	var tile_h: float = body_span / tiles
	sprite_region(style.vertical, "boundaries", Vector2(x, from_y + cap_h), Vector2(style.thickness, cap_h), Rect2(0, 0, tex.x, cap), parent)
	for i in range(tiles):
		var base_y: float = from_y + cap_h + tile_h * (i + 1)
		sprite_region(style.vertical, "boundaries", Vector2(x, base_y), Vector2(style.thickness, tile_h), Rect2(0, cap, tex.x, body), parent)
	sprite_region(style.vertical, "boundaries", Vector2(x, to_y), Vector2(style.thickness, cap_h), Rect2(0, tex.y - cap, tex.x, cap), parent)
	wall_rects.append(sprite_rect(Vector2(x, from_y + span * 0.5), Vector2(style.thickness, span)))

func borders(level: int) -> void:
	var parent := group("BoundaryLevel%d" % level, 1)
	parent.visible = level == 2
	var style: Dictionary = STYLES[level - 1]
	horizontal_run(parent, style, RING.top, RING.left, RING.right)
	horizontal_run(parent, style, RING.bottom, RING.left, GATE_X - GATE_OPENING)
	horizontal_run(parent, style, RING.bottom, GATE_X + GATE_OPENING, RING.right)
	vertical_run(parent, style, RING.left, RING.top, RING.bottom)
	vertical_run(parent, style, RING.right, RING.top, RING.bottom)
	var post_size := Vector2(48, 86) if level < 3 else Vector2(56, 100)
	for p in [Vector2(RING.left, RING.top), Vector2(RING.right, RING.top), Vector2(RING.left, RING.bottom), Vector2(RING.right, RING.bottom)]:
		sprite(style.post, "boundaries", p, post_size, parent)
		wall_rects.append(sprite_rect(p, post_size))
	if level >= 3:
		for y in [RING.top + 220.0, RING.bottom - 170.0]:
			for x in [RING.left, RING.right]:
				sprite(style.post, "boundaries", Vector2(x, y), Vector2(48, 86), parent)
				wall_rects.append(sprite_rect(Vector2(x, y), Vector2(48, 86)))

# ---------------------------------------------------------------- nature

## Trees north / west / east of the wall are drawn behind it (z_index 0).
func distant_forest() -> void:
	var parent := group("ForestAndRocks", 0)
	var kinds := ["pine_tall", "pine_small", "broadleaf_tall", "broadleaf_dark"]
	var bands := [
		Rect2(20, -50, 1560, 190),
		Rect2(-45, 110, 165, 800),
		Rect2(1482, 120, 160, 790),
	]
	var placed := 0
	var attempts := 0
	while placed < 58 and attempts < 1200:
		attempts += 1
		var band: Rect2 = bands[placed % bands.size()]
		var height := rng.randf_range(105.0, 160.0)
		var pos := Vector2(rng.randf_range(band.position.x, band.position.x + band.size.x), rng.randf_range(band.position.y, band.position.y + band.size.y))
		var size := Vector2(height * 0.72, height)
		var rect := sprite_rect(pos, size).grow(4.0)
		if hits_building(rect) or overlaps_any(rect, RESERVED):
			continue
		sprite(kinds[placed % kinds.size()], "nature", pos, size, parent)
		tree_rects.append(rect)
		placed += 1
	# ground cover keeps the open fields from looking empty
	for i in range(44):
		var pos := Vector2(rng.randf_range(0, WORLD.x), rng.randf_range(60, WORLD.y))
		if pos.x > 130.0 and pos.x < 1470.0 and pos.y > 150.0 and pos.y < 866.0:
			continue
		var size := Vector2(46, 38) * rng.randf_range(0.7, 1.25)
		var rect := sprite_rect(pos, size).grow(2.0)
		if blocked(rect) or overlaps_any(rect, tree_rects):
			continue
		sprite(["rock_cluster", "bush_round", "bush_flowering", "grass_flowers"][i % 4], "nature", pos, size, parent)

## Trees south of the wall stand in front of it; they only have to stay off the
## gate approach, the dungeon and each other.
func foreground_forest() -> void:
	var parent := group("ForegroundTrees", 6)
	var kinds := ["pine_tall", "broadleaf_tall", "pine_small", "broadleaf_dark"]
	var placed := 0
	var attempts := 0
	while placed < 30 and attempts < 900:
		attempts += 1
		var pos := Vector2(rng.randf_range(30.0, 1570.0), rng.randf_range(872.0, 1114.0))
		var ceiling: float = pos.y - WALL_SKYLINE - 8.0
		if ceiling < 96.0:
			continue
		var height := rng.randf_range(96.0, minf(150.0, ceiling))
		var size := Vector2(height * 0.72, height)
		var rect := sprite_rect(pos, size).grow(4.0)
		if blocked(rect, true) or overlaps_any(rect, tree_rects) or overlaps_any(rect, prop_rects):
			continue
		sprite(kinds[placed % kinds.size()], "nature", pos, size, parent)
		tree_rects.append(rect)
		placed += 1
	for i in range(16):
		var pos := Vector2(rng.randf_range(40.0, 1560.0), rng.randf_range(866.0, 1070.0))
		var size := Vector2(48, 40) * rng.randf_range(0.75, 1.2)
		var rect := sprite_rect(pos, size).grow(2.0)
		if blocked(rect) or overlaps_any(rect, tree_rects):
			continue
		sprite(["rock_cluster", "bush_round", "bush_flowering", "grass_flowers"][i % 4], "nature", pos, size, parent)

# ---------------------------------------------------------------- town dressing

func try_place(id: String, category: String, pos: Vector2, size: Vector2, parent: Node2D, grow: float = 3.0, allow_wall: bool = false) -> bool:
	var rect := sprite_rect(pos, size).grow(grow)
	if blocked(rect, allow_wall) or overlaps_any(rect, tree_rects) or overlaps_any(rect, prop_rects):
		if OS.get_cmdline_user_args().has("--verbose"):
			var why := "?"
			for i in BUILDINGS.size():
				if rect.intersects(BUILDINGS[i].box) or rect.intersects(BUILDINGS[i].plate):
					why = "building #%d %s" % [i, BUILDINGS[i].box]
			for w in wall_rects:
				if rect.intersects(w):
					why = "wall %s" % w
			for w in RESERVED:
				if rect.intersects(w):
					why = "reserved %s" % w
			for w in tree_rects:
				if rect.intersects(w):
					why = "tree %s" % w
			for w in prop_rects:
				if rect.intersects(w):
					why = "prop %s" % w
			print("  skip %s %s %s due to %s" % [id, pos, rect, why])
		return false
	sprite(id, category, pos, size, parent)
	if category == "nature":
		tree_rects.append(rect)
	else:
		prop_rects.append(rect)
	return true

func gardens_and_decor() -> void:
	var gardens := group("TownGardens", 2)
	var decor := group("TownDecorations", 5)

	# Fountain square between the library and the manor: the basin centred on a
	# paved court, two lamps behind it and two planters at the front corners.
	try_place("fountain", "props", Vector2(558, 456), Vector2(96, 84), decor)

	# Courtyard trees, each standing on its own grass island.
	for entry in [[Vector2(548, 336), 120.0], [Vector2(1040, 470), 126.0], [Vector2(1040, 596), 114.0], [Vector2(1040, 700), 96.0], [Vector2(548, 604), 140.0], [Vector2(548, 726), 112.0]]:
		var pos: Vector2 = entry[0]
		var height: float = entry[1]
		try_place("broadleaf_small", "nature", pos, Vector2(height * 0.72, height), gardens)

	# Street lamps down the approach road, outside the wall.
	try_place("lamp_iron", "props", Vector2(664, 944), Vector2(27, 79), decor)
	try_place("lamp_iron", "props", Vector2(936, 944), Vector2(27, 79), decor)

	# Market goods beside the stalls, building materials along the road.
	try_place("crates_stack", "props", Vector2(960, 748), Vector2(58, 56), decor)
	try_place("barrels_stack", "props", Vector2(560, 946), Vector2(52, 46), decor)
	try_place("cart_stones", "props", Vector2(600, 900), Vector2(68, 54), decor)
	try_place("logs_stack", "props", Vector2(1010, 918), Vector2(70, 52), decor)
	try_place("stone_materials", "props", Vector2(1090, 946), Vector2(64, 46), decor)

func build() -> void:
	rng.seed = 20261208
	world = Node2D.new()
	world.name = "Environment"
	world.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.add_child(world)
	tiles = TileSet.new()
	tiles.tile_size = Vector2i(32, 32)
	var source := TileSetAtlasSource.new()
	source.texture = load("res://assets/environment/Tilemap/terrain_packed.png")
	source.texture_region_size = Vector2i(32, 32)
	for i in range(64):
		source.create_tile(atlas(i))
	tiles.add_source(source, 0)
	var grass := layer("Grass", -20)
	for y in range(34):
		for x in range(50):
			grass.set_cell(Vector2i(x, y), 0, atlas(rng.randi_range(0, 3)))
	path_layer("EarlyDirtRoads", 16, dirt)
	var stone := path_layer("StoneRoads", 32, paved)
	stone.visible = true
	path_layer("River", 48, water)
	for i in range(1, 5):
		borders(i)
	distant_forest()
	gardens_and_decor()
	foreground_forest()
	var packed := PackedScene.new()
	packed.pack(world)
	var err := ResourceSaver.save(packed, "res://scenes/environment.tscn")
	print("Saved editable town environment: %d sprites, %d wall segments, status %s" % [counter, wall_rects.size(), error_string(err)])
	quit(err)
