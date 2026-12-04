extends Node2D

const ENTER_TIME := 0.10
const HOLD_TIME := 0.85
const FADE_TIME := 0.25
const HEIGHT := 72.0

@onready var glow: ColorRect = $Glow
@onready var title: Label = $Title


func present(spell_name: String) -> void:
	title.text = spell_name
	var width := maxf(180.0, title.get_minimum_size().x + 88.0)
	glow.size = Vector2(width, HEIGHT)
	glow.position = Vector2(-width * 0.5, -HEIGHT)
	title.size = glow.size
	title.position = glow.position

	scale = Vector2.ONE * 0.9
	modulate.a = 0.45
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector2.ONE, ENTER_TIME).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(self, "modulate:a", 1.0, ENTER_TIME)
	tween.tween_interval(HOLD_TIME)
	tween.tween_property(self, "modulate:a", 0.0, FADE_TIME)
	tween.parallel().tween_property(self, "position:y", position.y - 8.0, FADE_TIME)
	tween.tween_callback(queue_free)
