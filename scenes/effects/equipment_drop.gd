extends Node2D

const EquipmentSlot := preload("res://scenes/ui/equipment_slot.gd")
const UI_THEME := preload("res://styles/paper_theme.tres")
const ICON_SIZE := 46.0
const HOP_HEIGHTS: Array[float] = [80.0, 55.0, 30.0, 10.0]
const TRAIL_ARC := TAU * 0.13
const TRAIL_STEPS := 10
# 每束光的角度、长度、辉光宽度。扇形展开，保留几束更细的长光尾。
const FLASH_RAYS := [
	Vector3(-1.22, 285.0, 17.0), Vector3(-2.82, 233.0, 15.0),
	Vector3(-0.38, 208.0, 9.0), Vector3(0.37, 336.0, 31.0),
	Vector3(1.98, 154.0, 8.0), Vector3(2.46, 287.0, 17.0),
]
const FLASH_SPARKS := [
	Vector2(-132, -62), Vector2(-75, 41), Vector2(-47, -113), Vector2(-108, 97),
	Vector2(44, -127), Vector2(92, -80), Vector2(126, 51), Vector2(67, 67),
]

var _flash_progress := 0.0


func play(item: ItemEquipment) -> void:
	z_index = 5
	var icon := Sprite2D.new()
	icon.name = "ItemIcon"
	icon.texture = EquipmentSlot.icon_for(item.item_icon)
	var icon_size := icon.texture.get_size()
	icon.scale = Vector2.ONE * ICON_SIZE / maxf(icon_size.x, icon_size.y)
	var ground_y := -icon_size.y * icon.scale.y * 0.5
	# 图标和闪光共用弹跳节点，闪光保持以图标中心为原点。
	var motion := Node2D.new()
	motion.name = "DropMotion"
	motion.position.y = ground_y
	add_child(motion)
	var tween := create_tween().set_trans(Tween.TRANS_QUAD)
	var airtime := 0.0
	# 按高度缩短后续腾空时间，落地后立刻接下一跳。
	for height in HOP_HEIGHTS:
		var rise_time := 0.18 * sqrt(height / HOP_HEIGHTS[0])
		var fall_time := rise_time * 1.14
		tween.tween_property(motion, "position:y", ground_y - height, rise_time).set_ease(Tween.EASE_OUT)
		tween.tween_property(motion, "position:y", ground_y, fall_time).set_ease(Tween.EASE_IN)
		airtime += rise_time + fall_time

	# 红色传说和橙色史诗都显示掉落闪光。
	if item.item_tier in [Global.UpgradeTier.LEGENDARY, Global.UpgradeTier.MYTHIC]:
		_play_flash(motion, item.item_tier, airtime)
	motion.add_child(icon)
	_show_item_name(item)

	tween.tween_interval(0.42)
	tween.tween_property(self, "modulate:a", 0.0, 0.20)
	tween.tween_callback(queue_free)


func _show_item_name(item: ItemEquipment) -> void:
	var caption := Label.new()
	caption.name = "ItemName"
	caption.theme = UI_THEME
	caption.text = item.item_name
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_theme_font_size_override("font_size", 23)
	caption.add_theme_color_override("font_color", ItemBase.tier_color(item.item_tier).lerp(Color.WHITE, 0.25))
	caption.add_theme_color_override("font_outline_color", Color("#22170f"))
	caption.add_theme_constant_override("outline_size", 5)
	add_child(caption)
	caption.position = Vector2(-caption.get_minimum_size().x * 0.5, 4.0)


func _play_flash(motion: Node2D, tier: int, airtime: float) -> void:
	var is_highest_tier := tier == Global.UpgradeTier.MYTHIC
	var tint := ItemBase.tier_color(tier)
	var highlight := tint.lerp(Color.WHITE, 0.28)
	var flash := Node2D.new()
	flash.name = "DropFlash"
	flash.material = EffectTex.additive()
	motion.add_child(flash)
	flash.draw.connect(_draw_flash.bind(flash, tint, highlight))

	var sweep := Node2D.new()
	sweep.name = "RotatingRays"
	sweep.use_parent_material = true
	sweep.self_modulate.a = 0.0
	flash.add_child(sweep)
	sweep.draw.connect(_draw_sweep.bind(sweep, tint, highlight))

	var spread := 2.04 if is_highest_tier else 1.72
	var duration := airtime + (0.20 if is_highest_tier else 0.08)
	var rotation_time := 0.84 if is_highest_tier else 0.73
	var tween := create_tween()
	tween.tween_method(func(progress: float) -> void:
		_flash_progress = progress
		sweep.rotation = TAU * minf(progress * duration / rotation_time, 1.0)
		sweep.scale = Vector2.ONE * _flash_reach(progress) * spread
		sweep.self_modulate.a = _flash_light(progress)
		flash.queue_redraw(), 0.0, 1.0, duration)
	tween.tween_callback(flash.queue_free)


func _flash_reach(progress: float) -> float:
	return lerpf(0.54, 1.08, ease(progress, 0.36))


func _flash_light(progress: float) -> float:
	return smoothstep(0.0, 0.12, progress) * (1.0 - smoothstep(0.46, 1.0, progress))


func _draw_flash(flash: Node2D, tint: Color, highlight: Color) -> void:
	var progress := _flash_progress
	var light := _flash_light(progress)
	var reach := _flash_reach(progress)
	var glow := EffectTex.glow()
	var aura := Vector2(350, 195) * reach
	flash.draw_texture_rect(glow, Rect2(-aura * 0.5, aura), false, Color(tint, light * 0.58))
	var core := Vector2(86, 86) * reach
	flash.draw_texture_rect(glow, Rect2(-core * 0.5, core), false, Color(highlight, light * 0.94))
	for spark in FLASH_SPARKS:
		var at: Vector2 = spark * reach * 1.4
		var size := 6.0 * (1.0 - progress * 0.5)
		flash.draw_texture_rect(glow, Rect2(at - Vector2.ONE * size, Vector2.ONE * size * 2.0),
			false, Color(highlight, light))


func _draw_sweep(sweep: Node2D, tint: Color, highlight: Color) -> void:
	var glow := EffectTex.glow()
	var peak := Color(highlight, 0.91)
	var clear := Color(tint, 0.0)
	# 扇形尾迹和光束一起转。尾迹在角度和半径上都渐隐，越远离光束越短。
	for ray in FLASH_RAYS:
		_draw_ray_trail(sweep, ray.x, ray.y, tint)

	for ray in FLASH_RAYS:
		var length: float = ray.y
		var width: float = ray.z
		var direction := Vector2.from_angle(ray.x)
		sweep.draw_set_transform(direction * length * 0.34, ray.x)
		sweep.draw_texture_rect(glow, Rect2(-length * 0.49, -width, length, width * 2.0),
			false, Color(tint, 0.61))
		sweep.draw_set_transform(Vector2.ZERO)
		var edge := direction.orthogonal() * width * 0.23
		sweep.draw_polygon(PackedVector2Array([-edge, direction * length, edge]),
			PackedColorArray([peak, clear, peak]))


func _draw_ray_trail(sweep: Node2D, angle: float, length: float, tint: Color) -> void:
	var from := Vector2.from_angle(angle) * length
	var from_color := Color(tint, 0.66)
	var clear := Color(tint, 0.0)
	for index in range(1, TRAIL_STEPS + 1):
		var age := float(index) / TRAIL_STEPS
		var to := Vector2.from_angle(angle - TRAIL_ARC * age) * length * lerpf(1.0, 0.58, age)
		var to_color := Color(tint, 0.66 * pow(1.0 - age, 1.1))
		sweep.draw_polygon(PackedVector2Array([from * 0.06, from * 0.51, to * 0.51, to * 0.06]),
			PackedColorArray([clear, from_color, to_color, clear]))
		sweep.draw_polygon(PackedVector2Array([from * 0.51, from, to, to * 0.51]),
			PackedColorArray([from_color, clear, clear, to_color]))
		from = to
		from_color = to_color
