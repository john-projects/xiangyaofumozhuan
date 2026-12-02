extends Control

signal close_requested
signal focusables_changed
signal upgraded

enum Page { SECT, TRAINING, OTHER }

const Paper := preload("res://styles/paper_ui.gd")
const SectVisuals := preload("res://scenes/effects/sect/sect_visuals.gd")
const EquipmentSlot := preload("res://scenes/ui/equipment_slot.gd")
const PAGE_TITLES := ["师门技能", "修炼技能", "其他技能"]
const TAB_SURFACE_DEPTH := 16.0
const CHOICE_FONT_SIZE := 22
const CHOICE_ICON_SIZE := Vector2(42, 42)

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
@onready var _description: RichTextLabel = %Description
@onready var _effect_text: Label = %EffectText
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
	Paper.bind(_description, func():
		_description.add_theme_color_override("default_color", Paper.THEME.get_color(&"font_color", &"Label")))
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
	# 页签底色跟随已显示的页面，按住鼠标时保持当前轮廓。
	var active := StyleBoxEmpty.new()
	var normal := Paper.THEME.get_stylebox(&"normal", &"Button")
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		active.set_content_margin(side, normal.get_margin(side))
	var focus := StyleBoxEmpty.new()
	for state in [&"normal", &"hover"]:
		var style := Paper.THEME.get_stylebox(state, &"Button").duplicate() as StyleBoxFlat
		style.expand_margin_left = -3.0
		style.expand_margin_right = _frame_left_inset()
		style.corner_radius_top_right = 0
		style.corner_radius_bottom_right = 0
		style.border_width_right = 0
		for i in _tabs.size():
			_tabs[i].add_theme_stylebox_override(state, active if i == _page else style)

	for tab in _tabs:
		var pressed := tab.get_theme_stylebox(&"hover")
		tab.add_theme_stylebox_override("pressed", pressed)
		tab.add_theme_stylebox_override("hover_pressed", pressed)
		tab.add_theme_stylebox_override("focus", focus)
		tab.add_theme_color_override("font_focus_color", Paper.tone(Paper.VERMILION))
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
	_style_docked_tabs()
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
		var name_label := _label(skill.display_name, CHOICE_FONT_SIZE, Paper.INK)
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
		var skill_name := String(entry["name"])
		var button := _choice_button(group, skill_name)
		button.button_pressed = i == _selected
		var row := _add_choice_row(button, skill_name, SectVisuals.icon(String(entry["id"])))
		var level := _label("", 18, Paper.SOFT_INK)
		level.custom_minimum_size.x = 64
		level.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(level)
		_levels.append(level)
		button.pressed.connect(_select_skill.bind(i))
		_skills.add_child(button)
		var refresh_colors := func(pressed: bool) -> void:
			var selected_color := button.get_theme_color(&"font_pressed_color")
			level.add_theme_color_override("font_color", selected_color if pressed else Paper.tone(Paper.SOFT_INK))
		button.toggled.connect(refresh_colors)
		refresh_colors.call(button.button_pressed)


func _add_choice_row(button: Button, choice_name: String, texture: Texture2D) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10
	row.offset_right = -10
	row.add_child(_choice_badge(choice_name, texture))
	var name_label := _label(choice_name, CHOICE_FONT_SIZE, Paper.INK)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(name_label)
	var refresh_name := func(pressed: bool):
		var selected_color := button.get_theme_color(&"font_pressed_color")
		name_label.add_theme_color_override("font_color", selected_color if pressed else Paper.tone(Paper.INK))
	button.toggled.connect(refresh_name)
	# 入树后再读按钮主题，初次渲染时保持选中样式。
	button.ready.connect(func(): refresh_name.call(button.button_pressed))
	return row


func _choice_badge(choice_name: String, texture: Texture2D) -> Control:
	if texture != null:
		var icon := TextureRect.new()
		icon.texture = EquipmentSlot.icon_for(texture)
		icon.custom_minimum_size = CHOICE_ICON_SIZE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return icon
	var seal := _label(choice_name.left(1), CHOICE_FONT_SIZE, Color.WHITE)
	seal.theme_type_variation = &"PaperSeal"
	seal.custom_minimum_size = CHOICE_ICON_SIZE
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
		_spells.add_child(_label("无法术", 18, Paper.SOFT_INK))
		return
	var group := ButtonGroup.new()
	for i in _related.size():
		var spell: Dictionary = _related[i]
		var spell_name := String(spell["name"])
		var button := _choice_button(group, spell_name)
		var skill := _spell_resource(spell)
		button.button_pressed = i == _spell_index
		_add_choice_row(button, spell_name, skill.icon if skill != null else null)
		button.pressed.connect(_select_spell.bind(i))
		_spells.add_child(button)


func _select_spell(index: int) -> void:
	(_spells.get_child(index) as Button).button_pressed = true
	_spell_index = index
	_render_description(_entries[_selected])


func _render_description(entry: Dictionary) -> void:
	_detail_scroll.scroll_vertical = 0
	_description.clear()
	_effect_text.hide()
	if entry.is_empty():
		_description.add_text("拜师后可在这里查看和升级师门技能。" if _sect_id.is_empty() else "此门派暂无可学习的技能。")
		return

	var is_spell := _spell_index >= 0
	var definition: Dictionary = _related[_spell_index] if is_spell else entry
	var name_label := "【法术】" if is_spell else "【技能】"
	var lines: Array[String] = [name_label + String(definition["name"])]
	var lore := String(definition.get("lore", ""))
	if lore.is_empty():
		lore = String(definition.get("desc", ""))
	if not lore.is_empty():
		lines.append("【说明】" + lore)
	if is_spell:
		var progression := _target_progression(definition)
		if not progression.is_empty():
			lines.append(progression if not lore.is_empty() else "【说明】" + progression)
	_description.add_text("\n".join(lines))
	if is_spell:
		var unlock_level := int(definition.get("unlock", 1))
		if _level(entry) < unlock_level:
			var unlock_color := Color("#ff929c") if Paper.UiSkin.is_ink() else Color("#a3262b")
			_description.push_color(unlock_color)
			_description.add_text("（技能 %d 级时解锁）" % unlock_level)
			_description.pop()
	var effect := String(definition.get("effect", ""))
	if not effect.is_empty():
		_effect_text.text = ("【主动】" if is_spell else "【被动】") + effect
		_effect_text.show()


func _spell_resource(spell: Dictionary) -> SkillData:
	var spell_id := String(spell["id"])
	return Global.sect_spell_resource(_sect_id, spell_id) if _uses_gates else Global.sect_skill_resource(spell_id)


func _target_progression(spell: Dictionary) -> String:
	var tiers: Array = spell.get("targets", [])
	if tiers.size() < 2:
		return ""
	var levels := PackedStringArray()
	var counts := PackedStringArray()
	for tier: Dictionary in tiers:
		levels.append(str(tier["level"]))
		counts.append(str(tier["count"]))
	var skill := _spell_resource(spell)
	var action := "作用于 %s 个队友" if skill != null and skill.target_mode == SkillData.TargetMode.ALLY_SINGLE else "攻击 %s 个目标"
	return "当技能等级 %s 时，%s" % ["/".join(levels), action % "/".join(counts)]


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


func _choice_button(group: ButtonGroup, choice_name: String) -> Button:
	var button := Button.new()
	button.button_group = group
	button.toggle_mode = true
	button.custom_minimum_size.y = 58
	button.accessibility_name = choice_name
	button.tooltip_text = choice_name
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
