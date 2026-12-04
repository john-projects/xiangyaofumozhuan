extends RefCounted

## 共用界面样式。下列颜色是绢纸卷轴的原始色值。
const UiSkin := preload("res://styles/ui_skin.gd")
const INK := Color("#433123")
const SOFT_INK := Color("#6c563f")
const VERMILION := Color("#894434")
const PAPER := Color("#dac19b")
const INSET := Color("#c4a880")
const EDGE := Color("#b4976b")
const PALE_EDGE := Color("#ad9069")
const TAB_SURFACE_DEPTH := 16.0
const THEME := UiSkin.THEME
const PORTRAIT_WASH := preload("res://assets/ui/paper_portrait.png")
const INK_TONES := {
	"433123": "#e7eef3", "6c563f": "#aac0ca", "894434": "#f08ea9",
	"dac19b": "#354b57", "c4a880": "#233840", "b4976b": "#688594",
	"ad9069": "#526e7c", "f2e2c0": "#2b414a", "efd5b2": "#3c485e",
	"983c30": "#ff9c94", "2b684c": "#9ce2b6", "2b557b": "#acd3fb",
	"477756": "#79be95", "a34f45": "#e88481", "49352b": "#243544",
	"256247": "#99e0b1", "175e64": "#8cdbdf", "775119": "#efd1a0",
	"76511e": "#f2d7a2", "255477": "#a7d2ff", "69417f": "#d4b2f4",
	"8e3e67": "#edadd1", "904c1d": "#ffb989", "9c342a": "#ffa19a",
	"695844": "#b5c6ce",
}


static func tone(original: Color) -> Color:
	if not UiSkin.is_ink():
		return original
	var mapped: String = INK_TONES.get(original.to_html(false), "")
	return Color(mapped, original.a) if not mapped.is_empty() else original


## 装饰与样式跟随皮肤，节点离树时解除监听。
static func bind(control: Node, refresh: Callable) -> void:
	refresh.call()
	UiSkin.changed().connect(refresh)
	control.tree_exiting.connect(func(): UiSkin.changed().disconnect(refresh), CONNECT_ONE_SHOT)


static func bind_panel(control: Control, source_type: StringName, margins: Vector4) -> void:
	bind(control, func():
		var style := THEME.get_stylebox(&"panel", source_type).duplicate() as StyleBox
		style.content_margin_left = margins.x
		style.content_margin_top = margins.y
		style.content_margin_right = margins.z
		style.content_margin_bottom = margins.w
		control.add_theme_stylebox_override("panel", style))


static func add_heading(content: VBoxContainer, title: String, mark: String) -> void:
	var heading := Label.new()
	heading.text = title
	content.add_child(heading)
	content.move_child(heading, 0)
	style_heading(heading, mark)


static func style_heading(heading: Label, mark: String, title_scale := 1.0) -> void:
	var parent := heading.get_parent()
	var index := heading.get_index()
	var header := VBoxContainer.new()
	header.add_theme_constant_override("separation", roundi(4.0 * title_scale))
	parent.add_child(header)
	parent.move_child(header, index)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(12.0 * title_scale))
	header.add_child(row)
	var seal := Label.new()
	seal.theme_type_variation = &"PaperSeal"
	seal.custom_minimum_size = Vector2(36, 36) * title_scale
	if title_scale != 1.0:
		var font_size := THEME.get_font_size(&"font_size", &"PaperSeal")
		seal.add_theme_font_size_override("font_size", roundi(font_size * title_scale))
	seal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal.text = mark
	row.add_child(seal)
	heading.reparent(row, false)
	heading.theme_type_variation = &"PaperHeading"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(HSeparator.new())


static func add_shortcut(content: VBoxContainer, shortcut: String, caption: String) -> Label:
	var row := HBoxContainer.new()
	content.add_child(row)
	row.add_theme_constant_override("separation", 8)
	var key := Label.new()
	key.theme_type_variation = &"PaperKey"
	key.text = shortcut
	row.add_child(key)
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 15)
	label.text = caption
	row.add_child(label)
	bind(label, func(): label.add_theme_color_override("font_color", tone(SOFT_INK)))
	return label


## 大幅纸面的纤维和淡墨印在内容下面，纹理平铺，山形等比缩放。
static func add_panel_pattern(frame: Control) -> void:
	if frame == null:
		return
	var pattern := Control.new()
	pattern.name = "PaperPattern"
	pattern.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pattern.clip_contents = true
	frame.add_child(pattern)
	frame.move_child(pattern, 0)
	bind(pattern, func(): pattern.visible = not UiSkin.is_ink())
	if not frame is Container:
		pattern.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		pattern.offset_left = 17
		pattern.offset_top = 17
		pattern.offset_right = -17
		pattern.offset_bottom = -17

	var fibers := TextureRect.new()
	fibers.texture = load("res://assets/ui/paper_fibers.png") as Texture2D
	fibers.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fibers.stretch_mode = TextureRect.STRETCH_TILE
	fibers.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	fibers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pattern.add_child(fibers)
	fibers.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var landscape := TextureRect.new()
	landscape.texture = load("res://assets/ui/paper_landscape.png") as Texture2D
	landscape.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	landscape.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pattern.add_child(landscape)
	if landscape.texture != null:
		var original_size := landscape.texture.get_size()
		var place_landscape := func() -> void:
			var room := pattern.size * Vector2(0.90, 0.75)
			var factor := minf(room.x / original_size.x, room.y / original_size.y)
			landscape.size = original_size * factor
			landscape.position = pattern.size - landscape.size
		pattern.resized.connect(place_landscape)
		place_landscape.call()


static func add_portrait_wash(frame: Control) -> void:
	var wash := TextureRect.new()
	wash.texture = PORTRAIT_WASH
	wash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wash.stretch_mode = TextureRect.STRETCH_SCALE
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(wash)
	frame.move_child(wash, 0)
	bind(wash, func(): wash.visible = not UiSkin.is_ink())
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wash.offset_left = 3
	wash.offset_top = 3
	wash.offset_right = -3
	wash.offset_bottom = -3


static func style_docked_tabs(buttons: Array[Button], selected: Button, dock_side := SIDE_LEFT,
		seam_inset := -1.0, top_padding := 4.0) -> void:
	# 页签底色跟随已显示的页面，按住鼠标时保持当前轮廓。
	var active := StyleBoxEmpty.new()
	var normal := THEME.get_stylebox(&"normal", &"Button")
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		active.set_content_margin(side, normal.get_margin(side))
	var above := dock_side == SIDE_TOP
	if above:
		active.content_margin_left = top_padding
		active.content_margin_right = top_padding
	var focus := StyleBoxEmpty.new()
	var inset := _docked_frame_inset() if seam_inset < 0.0 else seam_inset
	for state in [&"normal", &"hover"]:
		var style := THEME.get_stylebox(state, &"Button").duplicate() as StyleBoxFlat
		style.corner_radius_bottom_right = 0
		if above:
			style.expand_margin_top = -3.0
			style.expand_margin_bottom = inset
			style.corner_radius_bottom_left = 0
			style.border_width_bottom = 0
			style.content_margin_left = active.content_margin_left
			style.content_margin_right = active.content_margin_right
		else:
			style.expand_margin_left = -3.0
			style.expand_margin_right = inset
			style.corner_radius_top_right = 0
			style.border_width_right = 0
		for tab in buttons:
			tab.add_theme_stylebox_override(state, active if tab == selected else style)

	for tab in buttons:
		var pressed := tab.get_theme_stylebox(&"hover")
		tab.add_theme_stylebox_override("pressed", pressed)
		tab.add_theme_stylebox_override("hover_pressed", pressed)
		tab.add_theme_stylebox_override("focus", focus)
		tab.add_theme_color_override("font_focus_color", tone(VERMILION))
		tab.add_theme_color_override("font_pressed_color", tone(INK))
		tab.add_theme_color_override("font_hover_pressed_color", tone(INK))


## axes 将页签的方向转到左侧，join_edge 是内容区接缝在转换后的坐标。
static func docked_tab_outline(tab: Rect2, axes: Transform2D, join_edge := 0.0) -> PackedVector2Array:
	var origin := axes * tab.position
	var edge := origin + axes * tab.size
	var corner := 7.0
	# 与内容区重叠 1 像素，合并时保留一个连续轮廓。
	return axes * PackedVector2Array([
		Vector2(join_edge + 1.0, origin.y), Vector2(origin.x + corner, origin.y),
		Vector2(origin.x + 2.0, origin.y + 2.0),
		Vector2(origin.x, origin.y + corner), Vector2(origin.x, edge.y - corner),
		Vector2(origin.x + 2.0, edge.y - 2.0),
		Vector2(origin.x + corner, edge.y), Vector2(join_edge + 1.0, edge.y),
	])


static func draw_docked_outline(surface: CanvasItem, outline: PackedVector2Array) -> void:
	var path := outline.duplicate()
	path.append(path[0])
	var ink := UiSkin.is_ink()
	var edge := Color("#4a6573") if ink else Color("#795939")
	var highlight := Color("#8ea4af") if ink else Color("#b49060")
	surface.draw_polyline(path, edge, 3.5, true)
	surface.draw_polyline(path, highlight, 1.5, true)


static func _docked_frame_inset() -> float:
	return 1.0 if UiSkin.is_ink() else 5.0


static func draw_docked_tab(surface: Node2D, frame: Panel, selected: Button, dock_side := SIDE_LEFT) -> void:
	var frame_style := frame.get_theme_stylebox(&"panel") as StyleBoxTexture
	var texture := frame_style.texture
	var texture_size := texture.get_size()
	var to_surface := surface.get_global_transform().affine_inverse()
	# 顶部页签交换两个坐标轴，沿用左侧页签的轮廓和贴图采样。
	var above := dock_side == SIDE_TOP
	var axes := Transform2D(Vector2.DOWN, Vector2.RIGHT, Vector2.ZERO) if above else Transform2D.IDENTITY
	var frame_origin := axes * (to_surface * frame.global_position)
	var tab := Rect2(axes * (to_surface * selected.global_position), axes * selected.size)
	var left := tab.position.x
	var top := tab.position.y
	var bottom := tab.end.y
	var right := frame_origin.x + TAB_SURFACE_DEPTH
	var points := PackedVector2Array([
		Vector2(right, top), Vector2(left + 7.0, top), Vector2(left + 3.0, top + 1.0),
		Vector2(left + 1.0, top + 3.0), Vector2(left, top + 7.0),
		Vector2(left, bottom - 7.0), Vector2(left + 1.0, bottom - 3.0),
		Vector2(left + 3.0, bottom - 1.0), Vector2(left + 7.0, bottom), Vector2(right, bottom),
	])

	# 取面板九宫格的中段贴图，铺过选中页签处原有的边线。
	var start_margin := frame_style.get_texture_margin(SIDE_LEFT if above else SIDE_TOP)
	var edge_margins := start_margin + frame_style.get_texture_margin(SIDE_RIGHT if above else SIDE_BOTTOM)
	var texture_span := (axes * texture_size).y - edge_margins
	var frame_span := (axes * frame.size).y - edge_margins
	var texture_scale_y := texture_span / maxf(1.0, frame_span)
	var uvs := PackedVector2Array()
	for point in points:
		var sample_x := TAB_SURFACE_DEPTH + (right - point.x) * 0.35
		var sample_y := start_margin + (point.y - frame_origin.y - start_margin) * texture_scale_y
		uvs.append((axes * Vector2(sample_x, sample_y)) / texture_size)
	surface.draw_polygon(axes * points, PackedColorArray([Color.WHITE]), uvs, texture)

	var frame_edge := frame_origin.x + _docked_frame_inset()
	points[0].x = frame_edge
	points[points.size() - 1].x = frame_edge
	var border := Color("#8ea4af") if UiSkin.is_ink() else Color("#795939")
	surface.draw_polyline(axes * points, border, 1.5, true)
