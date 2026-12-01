extends RefCounted

const Paper := preload("res://styles/paper_ui.gd")

const HEIGHT := 30.0
const SHORT_CAPTION_WIDTH := 46.0
const WIDE_CAPTION_WIDTH := 76.0
const GAP := 8
const VALUE_EMBOLDEN := 0.65

var value_font := FontVariation.new()
var _caption_font := FontVariation.new()
var _box_style := StyleBoxFlat.new()


func _init() -> void:
	_caption_font.variation_embolden = 1.0
	value_font.variation_embolden = VALUE_EMBOLDEN
	_box_style.set_border_width_all(1)
	_box_style.set_corner_radius_all(7)
	_box_style.content_margin_left = 12
	_box_style.content_margin_right = 12
	_box_style.content_margin_top = 2
	_box_style.content_margin_bottom = 2


func refresh_skin() -> void:
	_caption_font.base_font = Paper.THEME.default_font
	value_font.base_font = Paper.THEME.default_font
	_box_style.bg_color = Color("#c3d1d8") if Paper.UiSkin.is_ink() else Paper.PAPER.lightened(0.14)
	_box_style.border_color = Paper.tone(Paper.PALE_EDGE)


func style_caption(label: Label, width := WIDE_CAPTION_WIDTH) -> void:
	label.custom_minimum_size.x = width
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", _caption_font)
	label.add_theme_font_size_override("font_size", 18)


func style_value(box: PanelContainer, label: Label, alignment: HorizontalAlignment) -> void:
	box.custom_minimum_size.y = HEIGHT
	box.add_theme_stylebox_override("panel", _box_style)
	label.horizontal_alignment = alignment
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Paper.INK)
	label.add_theme_font_override("font", value_font)
	label.add_theme_font_size_override("font_size", 19)
