extends Node2D

const Visuals := preload("res://scenes/effects/sect/sect_visuals.gd")
const ICON_SIZE := 22.0
const ICON_GAP := 2

var _loops: Dictionary = {}
var _badges: HBoxContainer


func _ready() -> void:
	_badges = HBoxContainer.new()
	_badges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badges.add_theme_constant_override("separation", ICON_GAP)
	_badges.z_index = 5
	add_child(_badges)


func sync(statuses: Array[Dictionary], alive: bool, stacks: int, badge_y: float) -> void:
	var active: Dictionary = {}
	if alive:
		for status in statuses:
			var key := Visuals.status_key(String(status["stat"]), String(status.get("skill_id", "")), stacks)
			if not key.is_empty():
				active[key] = maxi(int(active.get(key, 0)), int(status["turns"]))

	for key in _loops.keys():
		if active.has(key):
			continue
		var effect: AnimatedSprite2D = _loops[key]
		_loops.erase(key)
		if alive:
			effect.play(&"exit")
		else:
			effect.queue_free()

	for key in active:
		if _loops.has(key):
			continue
		var effect := Visuals.sprite(key, Vector2.ZERO, 0.66)
		if effect == null:
			continue
		_loops[key] = effect
		effect.modulate.a = 0.80
		add_child(effect)
		effect.animation_finished.connect(_on_animation_finished.bind(effect))
		effect.play(&"entry")

	for badge in _badges.get_children():
		_badges.remove_child(badge)
		badge.queue_free()
	for key in active:
		var texture := Visuals.icon(key)
		if texture == null:
			continue
		var badge := TextureRect.new()
		badge.texture = texture
		badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		badge.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_badges.add_child(badge)
	var count := _badges.get_child_count()
	var width := count * (ICON_SIZE + ICON_GAP) - ICON_GAP
	_badges.position = Vector2(-width * 0.5, badge_y - ICON_SIZE - 1.0)
	_badges.size = Vector2(maxf(0.0, width), ICON_SIZE)


func _on_animation_finished(effect: AnimatedSprite2D) -> void:
	if effect.animation == &"entry":
		effect.play(&"loop")
	else:
		effect.queue_free()
