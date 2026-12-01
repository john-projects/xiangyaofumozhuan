extends Control

signal close_requested
signal focusables_changed
signal upgraded

enum Page { SECT, TRAINING, OTHER }

const Paper := preload("res://styles/paper_ui.gd")
const SectVisuals := preload("res://scenes/effects/sect/sect_visuals.gd")
const PAGE_TITLES := ["师门技能", "修炼技能", "其他技能"]
const TAB_SURFACE_DEPTH := 16.0

@onready var _frame: Panel = $Frame
@onready var _tab_rail: VBoxContainer = $Tabs
@onready var _tab_surface: Node2D = $TabSurface
@onready var _pages: VBoxContainer = %Pages
@onready var _title: Label = %Title
@onready var _tabs: Array[Button] = [%SectTab, %TrainingTab, %OtherTab]
@onready var _secondary_items: VBoxContainer = %SecondaryItems
@onready var _secondary_scroll: ScrollContainer = %SecondaryScroll
@onready var _skills: VBoxContainer = %Skills
@onready var _spells: VBoxContainer = %Spells
@onready var _description: Label = %Description
@onready var _detail_scroll: ScrollContainer = %DetailScroll
@onready var _status: Label = %Status
@onready var _upgrade: Button = %Upgrade
@onready var _upgrade_many: Button = %UpgradeMany
@onready var _back: Button = %Back

var _character: UnitStats
var _page := Page.SECT
var _sect_id := ""
var _uses_gates := false
var _entries: Array = []
var _related: Array = []
var _levels: Array[Label] = []
var _selected := 0
var _spell_index := -1


func _ready() -> void:
	Paper.add_panel_pattern($Frame)
	Paper.style_heading(%Title, "诀")
	for card in [%SkillCard, %SpellCard, %DetailCard, %SecondaryPage]:
		Paper.bind_panel(card, &"PanelContainer", Vector4(12, 9, 12, 9))
	_tab_surface.draw.connect(_draw_active_tab)
	_tab_rail.sort_children.connect(_tab_surface.queue_redraw)
	Paper.bind(_tab_rail, _style_docked_tabs)
	_pages.item_rect_changed.connect(_layout_tabs)
	_tabs[Page.SECT].pressed.connect(_switch_page.bind(Page.SECT))
	_tabs[Page.TRAINING].pressed.connect(_switch_page.bind(Page.TRAINING))
	_tabs[Page.OTHER].pressed.connect(_switch_page.bind(Page.OTHER))
	_back.pressed.connect(close_requested.emit)
	_upgrade.pressed.connect(_learn.bind(1))
	_upgrade_many.pressed.connect(_learn.bind(10))
	Paper.UiSkin.changed().connect(_refresh_skin)
	hide()


func set_panel_rect(value: Rect2) -> void:
	_frame.position = value.position
	_frame.size = value.size
	_layout_tabs()


func side_tab_width() -> float:
	return _tab_rail.get_combined_minimum_size().x


func _layout_tabs() -> void:
	_tab_rail.size.x = side_tab_width()
	_tab_rail.position.x = _frame.position.x - _tab_rail.size.x
	_tab_rail.global_position.y = _pages.global_position.y
	_tab_surface.queue_redraw()


func _style_docked_tabs() -> void:
	# 未选中的页签稍微内收，右侧收在面板边线下。
	for state in [&"normal", &"hover"]:
		var style := Paper.THEME.get_stylebox(state, &"Button").duplicate() as StyleBoxFlat
		style.expand_margin_left = -3.0
		style.expand_margin_right = _frame_left_inset()
		style.corner_radius_top_right = 0
		style.corner_radius_bottom_right = 0
		style.border_width_right = 0
		for tab in _tabs:
			tab.add_theme_stylebox_override(state, style)

	var active := StyleBoxEmpty.new()
	var normal := Paper.THEME.get_stylebox(&"normal", &"Button")
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		active.set_content_margin(side, normal.get_margin(side))

	# 键盘焦点用左侧短线标记，保留选中页签的开放轮廓。
	var focus := Paper.THEME.get_stylebox(&"focus", &"Button").duplicate() as StyleBoxFlat
	focus.set_corner_radius_all(0)
	focus.set_border_width_all(0)
	focus.border_width_left = 2
	focus.expand_margin_left = -4.0
	focus.expand_margin_top = -12.0
	focus.expand_margin_bottom = -12.0
	for tab in _tabs:
		tab.add_theme_stylebox_override("pressed", active)
		tab.add_theme_stylebox_override("hover_pressed", active)
		tab.add_theme_stylebox_override("focus", focus)
		tab.add_theme_color_override("font_pressed_color", Paper.tone(Paper.INK))
		tab.add_theme_color_override("font_hover_pressed_color", Paper.tone(Paper.INK))
	_tab_surface.queue_redraw()


func _frame_left_inset() -> float:
	return 1.0 if Paper.UiSkin.is_ink() else 5.0


func _draw_active_tab() -> void:
	var frame_style := _frame.get_theme_stylebox(&"panel") as StyleBoxTexture
	var texture := frame_style.texture
	var texture_size := texture.get_size()
	var tab := _tabs[_page].get_rect()
	tab.position += _tab_rail.position
	var left := tab.position.x
	var top := tab.position.y
	var bottom := tab.end.y
	var right := _frame.position.x + TAB_SURFACE_DEPTH
	var points := PackedVector2Array([
		Vector2(right, top), Vector2(left + 7.0, top), Vector2(left + 3.0, top + 1.0),
		Vector2(left + 1.0, top + 3.0), Vector2(left, top + 7.0),
		Vector2(left, bottom - 7.0), Vector2(left + 1.0, bottom - 3.0),
		Vector2(left + 3.0, bottom - 1.0), Vector2(left + 7.0, bottom), Vector2(right, bottom),
	])

	# 取面板九宫格的中段贴图，铺过选中页签处原有的纵向边线。
	var top_margin := frame_style.texture_margin_top
	var vertical_margins := top_margin + frame_style.texture_margin_bottom
	var texture_scale_y := (texture_size.y - vertical_margins) / maxf(1.0, _frame.size.y - vertical_margins)
	var uvs := PackedVector2Array()
	for point in points:
		var sample_x := TAB_SURFACE_DEPTH + (right - point.x) * 0.35
		var sample_y := top_margin + (point.y - _frame.position.y - top_margin) * texture_scale_y
		uvs.append(Vector2(sample_x, sample_y) / texture_size)
	_tab_surface.draw_polygon(points, PackedColorArray([Color.WHITE]), uvs, texture)

	var frame_edge := _frame.position.x + _frame_left_inset()
	points[0].x = frame_edge
	points[points.size() - 1].x = frame_edge
	var border := Color("#8ea4af") if Paper.UiSkin.is_ink() else Color("#795939")
	_tab_surface.draw_polyline(points, border, 1.5, true)


func open_for(character: UnitStats, grab_focus := true) -> void:
	if visible and _character == character:
		return
	if not visible:
		_page = Page.SECT
	_character = character
	_sect_id = GameRoot.sect_of(character)
	_uses_gates = Global.sect_uses_gates(_sect_id)
	_entries = Global.sect_gates(_sect_id) if _uses_gates else Global.sect_passives(_sect_id) + Global.sect_actives(_sect_id)
	_status.text = ""
	_selected = 0
	_spell_index = -1
	_build_skills()
	_apply_page()
	show()
	_refresh_selection()
	if grab_focus:
		focus_ring()[0].grab_focus()


func focus_ring() -> Array[Control]:
	return Global.collect_focusable(self).filter(func(control: Control) -> bool:
		return control.is_visible_in_tree())


func _switch_page(page: Page) -> void:
	if _page == page:
		return
	_page = page
	_apply_page()
	SoundManager.play_sound(SoundManager.Sound.UI)
	focusables_changed.emit()


func _apply_page() -> void:
	var is_sect := _page == Page.SECT
	_tabs[_page].button_pressed = true
	_title.text = PAGE_TITLES[_page]
	_tab_surface.queue_redraw()
	%SectPage.visible = is_sect
	%SecondaryPage.visible = not is_sect
	_upgrade.visible = is_sect
	_upgrade_many.visible = is_sect
	if not is_sect:
		_build_secondary_page()


func _build_secondary_page() -> void:
	_clear(_secondary_items)
	_secondary_scroll.scroll_vertical = 0
	if _page == Page.TRAINING:
		_secondary_items.add_child(_label("暂无修炼技能", 18, Paper.SOFT_INK))
		return
	for skill in _character.skills:
		if skill == null:
			continue
		if _secondary_items.get_child_count() > 0:
			_secondary_items.add_child(HSeparator.new())
		var name_label := _label(skill.display_name, 21, Paper.INK)
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_secondary_items.add_child(name_label)
		if not skill.description.is_empty():
			var description := _label(skill.description, 18, Paper.SOFT_INK)
			description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_secondary_items.add_child(description)
	if _secondary_items.get_child_count() == 0:
		_secondary_items.add_child(_label("暂无其他技能", 18, Paper.SOFT_INK))


func _build_skills() -> void:
	_clear(_skills)
	_levels.clear()
	if _entries.is_empty():
		_skills.add_child(_label("暂无师门技能", 18, Paper.SOFT_INK))
		return
	var group := ButtonGroup.new()
	for i in _entries.size():
		var entry: Dictionary = _entries[i]
		var button := _choice_button(group)
		button.accessibility_name = String(entry["name"])
		button.tooltip_text = String(entry["name"])
		button.button_pressed = i == _selected
		button.custom_minimum_size.y = 54
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 7)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(row)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 10
		row.offset_right = -10
		row.add_child(_skill_badge(entry))
		var name_label := _label(String(entry["name"]), 21, Paper.INK)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(name_label)
		var level := _label("", 18, Paper.SOFT_INK)
		level.custom_minimum_size.x = 64
		level.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(level)
		_levels.append(level)
		button.pressed.connect(_select_skill.bind(i))
		_skills.add_child(button)
		var refresh_colors := func(pressed: bool) -> void:
			var selected_color := button.get_theme_color(&"font_pressed_color")
			name_label.add_theme_color_override("font_color", selected_color if pressed else Paper.tone(Paper.INK))
			level.add_theme_color_override("font_color", selected_color if pressed else Paper.tone(Paper.SOFT_INK))
		button.toggled.connect(refresh_colors)
		refresh_colors.call(button.button_pressed)


func _skill_badge(entry: Dictionary) -> Control:
	var texture := SectVisuals.icon(String(entry["id"]))
	if texture != null:
		var icon := TextureRect.new()
		icon.texture = texture
		icon.custom_minimum_size = Vector2(28, 28)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return icon
	var seal := _label(String(entry["name"]).left(1), 14, Color.WHITE)
	seal.theme_type_variation = &"PaperSeal"
	seal.custom_minimum_size = Vector2(28, 28)
	seal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	seal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return seal


func _select_skill(index: int) -> void:
	if index == _selected and _spell_index < 0:
		return
	_selected = index
	(_skills.get_child(index) as Button).button_pressed = true
	_spell_index = -1
	_status.text = ""
	_refresh_selection()


func _refresh_selection() -> void:
	for i in _levels.size():
		_levels[i].text = "%d/%d" % [_level(_entries[i]), Global.SECT_SKILL_MAX_LEVEL]

	var entry: Dictionary = _entries[_selected] if not _entries.is_empty() else {}
	_related = Global.sect_gate_spells(entry) if _uses_gates else []
	if not _uses_gates and not entry.is_empty() and Global.sect_actives(_sect_id).has(entry):
		_related = [entry]
	_spell_index = clampi(_spell_index, -1, _related.size() - 1)
	_build_spells()
	_render_description(entry)
	_refresh_costs(entry)
	focusables_changed.emit()


func _build_spells() -> void:
	_clear(_spells)
	if _related.is_empty():
		_spells.add_child(_label("无相关法术", 18, Paper.SOFT_INK))
		return
	var group := ButtonGroup.new()
	for i in _related.size():
		var spell: Dictionary = _related[i]
		var button := _choice_button(group)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text = String(spell["name"])
		button.tooltip_text = button.text
		var skill := Global.sect_spell_resource(_sect_id, String(spell["id"])) if _uses_gates else Global.sect_skill_resource(String(spell["id"]))
		if skill != null and skill.icon != null:
			button.icon = skill.icon
			button.expand_icon = true
			button.add_theme_constant_override("icon_max_width", 29)
		button.button_pressed = i == _spell_index
		button.pressed.connect(_select_spell.bind(i))
		_spells.add_child(button)


func _select_spell(index: int) -> void:
	(_spells.get_child(index) as Button).button_pressed = true
	_spell_index = index
	_render_description(_entries[_selected])


func _render_description(entry: Dictionary) -> void:
	_detail_scroll.scroll_vertical = 0
	# 说明卡标题（第一行“技能说明/法术说明”）由【技能】【效果】标签取代，不再显示。
	%DetailTitle.visible = false
	if entry.is_empty():
		_description.text = "拜师后可在这里查看和升级师门技能。" if _sect_id.is_empty() else "此门派暂无可学习的技能。"
		return
	if _spell_index >= 0:
		var spell: Dictionary = _related[_spell_index]
		var spell_lore := String(spell.get("lore", ""))
		if spell_lore.is_empty():
			spell_lore = String(spell.get("desc", ""))
		_description.text = _skill_text(String(spell.get("name", "")), spell_lore,
				String(spell.get("effect", "")))
		return
	var heading := String(entry["name"])
	var lore := String(entry.get("lore", ""))
	if lore.is_empty():
		lore = String(entry.get("desc", ""))
	_description.text = _skill_text(heading, lore, String(entry.get("effect", "")))


## 说明卡正文：技能名 + 修仙说明 + 数值效果。
func _skill_text(name: String, desc: String, effect: String) -> String:
	var lines: Array[String] = ["【技能】%s" % name]
	if not desc.is_empty():
		lines.append("【说明】%s" % desc)
	if not effect.is_empty():
		lines.append("【效果】%s" % effect)
	return "\n".join(lines)


func refresh_budget() -> void:
	var entry: Dictionary = _entries[_selected] if not _entries.is_empty() else {}
	_status.text = ""
	_refresh_costs(entry)
	focusables_changed.emit()


func _refresh_costs(entry: Dictionary) -> void:
	%OwnedExp.text = Global.format_stat(GameRoot.exp_of(_character))
	%OwnedCoins.text = Global.format_stat(Global.coins)
	var level := _level(entry)
	var cost := GameRoot.sect_skill_upgrade_cost(level)
	var has_cost := level > 0 and level < Global.SECT_SKILL_MAX_LEVEL
	%NeedExp.text = Global.format_stat(int(cost["exp"])) if has_cost else "—"
	%NeedCoins.text = Global.format_stat(int(cost["coins"])) if has_cost else "—"
	var why := GameRoot.sect_skill_upgrade_why(_character, String(entry.get("id", ""))) if not entry.is_empty() else ""
	_upgrade.disabled = entry.is_empty() or not why.is_empty()
	_upgrade_many.disabled = _upgrade.disabled
	_upgrade.tooltip_text = why
	_upgrade_many.tooltip_text = why
	if _status.text.is_empty():
		_status.text = why


func _learn(times: int) -> void:
	if _entries.is_empty():
		return
	var entry: Dictionary = _entries[_selected]
	var result := GameRoot.upgrade_sect_skill(_character, String(entry["id"]), times)
	_status.text = "升级 %d 次，%s达到 Lv.%d" % [result["count"], entry["name"], result["level"]] if result["ok"] else String(result["why"])
	SoundManager.play_sound(SoundManager.Sound.UI)
	if result["ok"]:
		upgraded.emit()
		var effect := SectVisuals.play($Frame, String(entry["id"]), $Frame.size * Vector2(0.71, 0.55), 0.68)
		if effect != null:
			effect.modulate.a = 0.87
	_refresh_selection()
	if _upgrade.disabled:
		_back.grab_focus()


func _level(entry: Dictionary) -> int:
	return GameRoot.sect_skill_level(_character, String(entry["id"])) if not entry.is_empty() else 0


func _choice_button(group: ButtonGroup) -> Button:
	var button := Button.new()
	button.button_group = group
	button.toggle_mode = true
	button.custom_minimum_size.y = 46
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.add_theme_font_size_override("font_size", 20)
	return button


func _label(value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Paper.tone(color))
	return label


func _refresh_skin() -> void:
	if visible and _character != null:
		_build_skills()
		_refresh_selection()
		if _page != Page.SECT:
			_build_secondary_page()
		_tabs[_page].grab_focus()


func _clear(list: Control) -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
