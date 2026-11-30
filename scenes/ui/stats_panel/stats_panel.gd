extends Control
class_name StatsPanel

const Paper := preload("res://styles/paper_ui.gd")

## 角色属性面板 —— 上半部分是"角色形象 + 六个装备栏"（和背包完全一致），下半部分是属性表格。
##
## ── 打开方式（由 WorldMap 的输入状态机管）──
##   地图上按 `C`，或 `Esc` →「角色属性」；`Esc` / `C` / `B` 关闭。
##   和背包可同时打开，属性在左、背包在右。
##
## ── 上半部分：复用 CharacterArea（scenes/ui/character_area/）──
##   形象框 240×308 + 左右各 3 个 96px 装备栏 + 名字牌，和背包那块是同一个场景。
##   点已穿的装备栏 = 请求脱下（emit unequip_requested，判定仍在 GameRoot.unequip_slot）。
##
## ── 下半部分：两列表格（固定位置，仿"人物属性"面板）──
##   左列：名称 / 种族 / 气血 / 魔法 / 伤害 / 防御 / 速度 / 法伤 / 法防
##   右列：等级 / 门派 / 体质 / 魔力 / 力量 / 耐力 / 敏捷 / 自由点数+确认加点 / （空）
##   然后「经验」**单独占一整行**（长条顶到右边，升级按钮在长条内部右侧），
##   再下面是直接展示的 输出 / 抗性 两栏。
##   （布局固定：**左列是派生值，右列是能加点的五项基础属性**；
##     气血↔体质 / 魔法↔魔力 / 伤害↔力量 / 防御↔耐力 / 速度↔敏捷，法伤·法防单独一行。）
##
## ── 加点流程（先暂存，再确认）──
##   「＋/－」只改**面板里的暂存差值**（_pending），不写 Global：
##     · ＋：消耗 1 点（暂存后剩余自由点 ≥ 0 才允许）；
##     · －：撤销这一项上暂存的 1 点（已确认的点数**不会**被减，避免误操作洗点）；
##     · 自由点数的显示 = 真实剩余 − 暂存总量，边点边看到还剩多少；
##     · 点「确认加点」才调 GameRoot.apply_attr_deltas() 一次性落盘，然后清空暂存。
##   切换角色会丢弃暂存（避免"看 A 点了一堆，切到 B 又确认"）。
##
## ── 输出 / 抗性（直接展示，没有下拉、没有滚动条）──
##   表格下面左右两栏：输出（暴击率、暴击伤害、封印命中率、治疗量）/
##   抗性（躲避、格挡率、格挡值、抗暴击率、爆伤减免、抵抗封印）。
##   属性内容过高时在下半部分滚动。
##
## ── 尺寸与位置 ──
##   和背包同宽（662）、同高，贴在屏幕左下角。
##   ⚠ 本面板**故意不带全屏遮罩**：遮罩会把并排的背包压暗、吃掉它的鼠标事件。

## 面板里 ◀ / ▶ 换了展示的角色。WorldMap 收到后会让背包切到同一个人（反之亦然）。
signal character_view_changed(character: UnitStats)

## 点了某个**已穿上装备**的装备栏：请求脱下来。WorldMap 会转到和背包同一条通路。
signal unequip_requested(slot_type: int)

## 玩家点了「＋ / －」或「确认加点」。WorldMap 收到后重设焦点环
## （点数花完/暂存清空时按钮的可用状态变了）。
signal points_spent

## 手动升级的结果（成功/失败）→ WorldMap 用它弹一条「一行弹窗」。
signal level_up_reported(message: String)
signal skill_panel_changed

## 面板宽度：和背包（BagPanel 的 662）一致。
const PANEL_WIDTH := 662.0
## 离屏幕右边/下边的留白（和背包/商人一致）。
const WINDOW_MARGIN := 16.0
## 面板内部上下留白（和 .tscn 里 Margin 的 margin_top/bottom 一致，算总高度时要加回来）。
const WINDOW_PADDING_V := 16.0
## 单独使用面板场景时的高度下限。
const MIN_HEIGHT := 620.0
## 表格：值框高度 / 行间距 / 名字列宽 / 每格右侧按钮区宽度（＋－各一半，或整个"确认加点"）。
const VALUE_HEIGHT := 26.0
const GRID_V_SEPARATION := 4
const LABEL_WIDTH := 70.0
const SECTION_LABEL_WIDTH := 88.0
const ACTION_WIDTH := 80.0
const FONT_EMBOLDEN := 0.65
## 按内容算高度时多留的余量。
## 为什么需要：容器/字体取整会让实际排布比最小尺寸多出 1~2px，
## 不留余量的话属性页会莫名其妙冒出 1px 的滚动条（之前就踩过）。
const CONTENT_SLACK := 8.0
## 格子种类：没有按钮 / 某个基础属性（0..4）/ 确认加点按钮。
const CELL_NONE := -1
const CELL_CONFIRM := -2

@onready var panel: Panel = get_node_or_null(^"Panel") as Panel
## 上半部分：形象 + 六个装备栏（和背包同一个场景）。
@onready var character_area: CharacterArea = %CharacterArea
@onready var content: VBoxContainer = %Content
@onready var skill_button: Button = %SkillButton
@onready var skill_panel = %SectSkills
@onready var stats_box: VBoxContainer = %StatsBox

var _bold_font := FontVariation.new()
var _bold_heading := FontVariation.new()
var _value_box_style := _make_value_style()

## 网格里留下的引用（都按 ATTR_KEYS 下标索引，加点后就地刷新，不重建节点）。
var _attr_value_labels: Array[Label] = []
var _attr_plus_buttons: Array[Button] = []
var _attr_minus_buttons: Array[Button] = []
var _confirm_button: Button = null
var _derived_labels: Dictionary = {}
var _free_label: Label = null

## 暂存的加点差值（还没确认的那些点）。长度 5，顺序同 ATTR_KEYS。
var _pending: Array[int] = [0, 0, 0, 0, 0]
## 暂存属于哪个角色（换人就丢弃，见文件头的"加点流程"）。
var _pending_character: UnitStats = null
var _bag_frame: Control


func _ready() -> void:
	Paper.add_panel_pattern(panel)
	hide()
	var heading := %TitleLabel as Label
	Paper.style_heading(heading, "属")
	Paper.bind(self, _refresh_text_style)
	heading.add_theme_font_override("font", _bold_heading)
	heading.add_theme_font_size_override("font_size", heading.get_theme_font_size("font_size") + 1)
	for control in [%CloseKey, %CloseHint, skill_button]:
		_style_text(control, control.get_theme_font_size("font_size"))
	skill_button.pressed.connect(_open_skill_panel)
	skill_panel.close_requested.connect(close_skill_panel)
	skill_panel.focusables_changed.connect(skill_panel_changed.emit)
	skill_panel.upgraded.connect(refresh)
	# 换人 / 脱下装备的事件都来自上半部分，这里只负责转发给 WorldMap
	character_area.character_changed.connect(_on_area_character_changed)
	character_area.unequip_requested.connect(func(slot_type: int) -> void: unequip_requested.emit(slot_type))
	_apply_geometry()
	get_viewport().size_changed.connect(_apply_geometry)


func _refresh_text_style() -> void:
	_bold_font.base_font = Paper.THEME.default_font
	_bold_font.variation_embolden = FONT_EMBOLDEN
	_bold_heading.base_font = Paper.THEME.get_font(&"font", &"PaperHeading")
	_bold_heading.variation_embolden = FONT_EMBOLDEN
	_value_box_style.bg_color = Color("#bccbd5") if Paper.UiSkin.is_ink() else Paper.PAPER
	_value_box_style.border_color = Paper.tone(Paper.PALE_EDGE)


func _style_text(control: Control, base_size: int) -> void:
	control.add_theme_font_override("font", _bold_font)
	control.add_theme_font_size_override("font_size", base_size + 1)


## 打开面板并展示团队里"当前主角"的属性。
## 参数 members：团队名册（只读；**别叫 party**，模板里那类警告就是这么来的）。
func show_stats(members: Array[UnitStats]) -> void:
	skill_panel.hide()
	panel.show()
	show()
	character_area.show_party(members)
	_rebuild()
	_apply_geometry()


func _open_skill_panel() -> void:
	var character := current_character()
	if character == null:
		return
	if is_skill_panel_open():
		close_skill_panel()
		return
	TooltipManager.hide_tip()
	SoundManager.play_sound(SoundManager.Sound.UI)
	_layout_skill_panel()
	skill_panel.open_for(character)


func set_bag_frame(frame: Control) -> void:
	_bag_frame = frame
	frame.item_rect_changed.connect(_apply_geometry)
	_apply_geometry()


func _layout_skill_panel() -> void:
	var left := panel.get_rect().end.x
	var right := get_viewport_rect().size.x - left
	if is_instance_valid(_bag_frame):
		right = _bag_frame.get_rect().position.x
	# 将左侧外置页签一起放进两面板之间的空位。
	left += skill_panel.side_tab_width()
	var width := clampf(right - left - WINDOW_MARGIN, 0.0, panel.size.x)
	var x := (left + right - width) * 0.5
	skill_panel.set_panel_rect(Rect2(x, panel.position.y, width, panel.size.y))


func is_skill_panel_open() -> bool:
	return skill_panel.is_visible_in_tree()


func close_skill_panel() -> void:
	if not is_skill_panel_open():
		return
	skill_panel.hide()
	skill_button.grab_focus()
	skill_panel_changed.emit()


## 面板当前展示的是谁（◀ / ▶ 切换的那个团队成员）。
func current_character() -> UnitStats:
	return character_area.current_character()


## 当前可以聚焦的控件。
## 装备栏**不进环**：背包同屏，那边已经有一份可点的装备栏。
func focus_ring() -> Array[Control]:
	var out: Array[Control] = []
	out.append_array(character_area.focus_ring())
	for button in _attr_plus_buttons:
		if button != null and is_instance_valid(button) and not button.disabled:
			out.append(button)
	for button in _attr_minus_buttons:
		if button != null and is_instance_valid(button) and not button.disabled:
			out.append(button)
	if _confirm_button != null and is_instance_valid(_confirm_button) and not _confirm_button.disabled:
		out.append(_confirm_button)
	if not skill_button.disabled:
		out.append(skill_button)
	if is_skill_panel_open():
		out.append_array(skill_panel.focus_ring())
	return out


## 切到指定的角色（WorldMap 在"背包换人了"时调它）。
## ⚠ 换人会丢弃暂存加点（_rebuild 里按角色判断）。
func show_character(character: UnitStats) -> void:
	character_area.show_character(character)
	_rebuild()
	_sync_skill_character()


## 按当前角色重新读一遍数据（装备变了但"看谁"没变时用）。
## 暂存的加点**不会**被清掉（只是重建界面）。
func refresh() -> void:
	if not visible:
		return
	character_area.refresh()
	_rebuild()
	_apply_geometry()


## 上半部分换了人：重建属性 + 通知 WorldMap（让背包跟着切）。
func _on_area_character_changed(character: UnitStats) -> void:
	_rebuild()
	_sync_skill_character()
	character_view_changed.emit(character)


func _sync_skill_character() -> void:
	var character := current_character()
	if character != null and is_skill_panel_open():
		skill_panel.open_for(character, false)


## ◀ / ▶ 的兼容入口（下标由 CharacterArea 管）。
func _step_player(step: int) -> void:
	character_area.step_player(step)


# ══════════════════════════════════════════════════════════
#  内容重建
# ══════════════════════════════════════════════════════════

## 重建**下半部分**（两列表格 + 经验行 + 输出/抗性）。上半部分（形象/装备栏）归 CharacterArea 自己刷。
func _rebuild() -> void:
	var character := current_character()
	# 换人就丢弃暂存：否则会出现"给 A 点了一堆，切到 B 却把点数确认到 B 身上"
	if character != _pending_character:
		_pending = [0, 0, 0, 0, 0]
		_pending_character = character

	_clear(stats_box)
	_attr_value_labels.clear()
	_attr_plus_buttons.clear()
	_attr_minus_buttons.clear()
	for i in GameRoot.ATTR_KEYS.size():
		_attr_value_labels.append(null)
		_attr_plus_buttons.append(null)
		_attr_minus_buttons.append(null)
	_derived_labels.clear()
	_free_label = null
	_confirm_button = null

	skill_button.disabled = character == null
	if character == null:
		var note := Label.new()
		note.text = "（没有可展示的角色）"
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stats_box.add_child(note)
		_style_text(note, note.get_theme_font_size("font_size"))
		return

	var derived := GameRoot.derived_stats(character)
	_build_stats_grid(character, derived)
	_build_sections(character, derived)
	_refresh_attr_values()


# ── 两列表格 ───────────────────────────────────────────────────────────────

## 造下半部分的固定两列表格（4 列网格：名字 / 格子 / 名字 / 格子；
## 每个"格子" = 值框 + 右侧按钮区，按钮区宽度固定，所以所有值框左右对齐）。
func _build_stats_grid(character: UnitStats, derived: Dictionary) -> void:
	# 头部两行（名称/等级、种族/门派）单独一个表格，后面还要插"基础属性"和"派生属性"两节
	var grid := GridContainer.new()
	grid.name = "StatsGrid"
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", GRID_V_SEPARATION)
	stats_box.add_child(grid)

	# 等级/经验都是**这个角色自己的**（团队模式下按人练级，见 GameRoot.add_exp）
	# 两个数拆成两行显示：
	#   「获得经验」= 当前已攒的经验（原来的分子）
	#   「升级经验」= 升到下一级还需要多少（原来的分母）
	# 不再显示百分比，也不再拼成 "120 / 500" 一条。
	var level := GameRoot.level_of(character)
	var cur_exp := GameRoot.exp_of(character)
	var gained_exp_text := Global.format_stat(cur_exp)
	var need_exp_text := "已满级"
	if level < GameRoot.MAX_LEVEL:
		need_exp_text = Global.format_stat(GameRoot.exp_to_next(level))
	var sect_id := GameRoot.sect_of(character)
	var sect_text := Global.sect_name(sect_id) if not sect_id.is_empty() else "无门派"

	# 第 1 行：名称 / 等级
	_add_grid_row(grid, "名称", character.name, CELL_NONE,
			"等级", "%d / %d" % [level, GameRoot.MAX_LEVEL], CELL_NONE)
	# 第 2 行：种族 / 门派
	_add_grid_row(grid, "种族", character.race_name(), CELL_NONE, "门派", sect_text, CELL_NONE)

	# ── 属性区：**每个能加点的属性固定放右列**，左列是对应的派生值 ──
	# 左：由基础属性算出来的结果；右：五项基础属性（带 ＋/−）。
	# 五行的配对固定为 气血↔体质 / 魔法↔魔力 / 伤害↔力量 / 防御↔耐力 / 速度↔敏捷。
	var attr_grid := GridContainer.new()
	attr_grid.name = "AttrGrid"
	attr_grid.columns = 4
	attr_grid.add_theme_constant_override("h_separation", 8)
	attr_grid.add_theme_constant_override("v_separation", GRID_V_SEPARATION)
	stats_box.add_child(attr_grid)

	var pairings := [
		["hp", "气血", 0],          # 体质
		["mana", "魔法", 1],        # 魔力
		["damage", "伤害", 2],      # 力量
		["defense", "防御", 3],     # 耐力
		["speed", "速度", 4],       # 敏捷
	]
	for row in pairings:
		var row_labels := _add_grid_row(attr_grid, String(row[1]),
				_stat_text(float(derived[row[0]])), CELL_NONE,
				GameRoot.ATTR_NAMES[int(row[2])], _attr_text(int(row[2])), int(row[2]),
				String(row[0]), "")
		_derived_labels[String(row[0])] = row_labels[0]

	# 法伤（左） / 自由点数 + 确认加点（右）
	var spell_row := _add_grid_row(attr_grid, "法伤",
			_fmt("spell_damage", float(derived["spell_damage"])), CELL_NONE,
			"自由点数", "%d 点" % _free_display(), CELL_CONFIRM,
			"spell_damage", "")
	_derived_labels["spell_damage"] = spell_row[0]
	_free_label = spell_row[1]

	# 法防（左） / 右侧留空（不放值框，避免多一个空盒子）
	attr_grid.add_child(_make_grid_label("法防"))
	var def_cell := _make_cell(_fmt("spell_defense", float(derived["spell_defense"])),
			CELL_NONE, "spell_defense")
	attr_grid.add_child(def_cell)
	attr_grid.add_child(_make_grid_label(""))
	var def_spacer := Control.new()
	def_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	attr_grid.add_child(def_spacer)

	# 经验：单独一整行，**几何上和上面的 4 列表格对齐**：
	#   左边从"左列数值框"的起点开始，右端停在"右列数值框"的右缘（= 面板宽 − ACTION_WIDTH）。
	#   做法：separation 0 + 手动 8px 间隔（对齐表格的 h_separation）+ 右侧留 ACTION_WIDTH 给升级按钮。
	# ⚠ 按钮必须在长条**外面**：直接塞进表格里会被 ＋/－ 的按钮区挤短。
	# 顺序：先「获得经验」（当前攒了多少），再「升级经验」（还差多少）。升级按钮挂在第二行。
	var gained_row := HBoxContainer.new()
	gained_row.name = "GainedExpRow"
	gained_row.add_theme_constant_override("separation", 0)
	gained_row.add_child(_make_grid_label("获得经验"))
	var gained_gap := Control.new()
	gained_gap.custom_minimum_size = Vector2(8, 0)
	gained_row.add_child(gained_gap)
	var gained_bar := _make_grid_value(gained_exp_text)
	gained_bar.name = "GainedExpBar"
	gained_row.add_child(gained_bar)
	# 这一行没有按钮，补 ACTION_WIDTH 占位让两行值框右缘对齐
	var gained_spacer := Control.new()
	gained_spacer.custom_minimum_size = Vector2(ACTION_WIDTH, 0)
	gained_row.add_child(gained_spacer)

	var exp_row := HBoxContainer.new()
	exp_row.name = "ExpRow"
	exp_row.add_theme_constant_override("separation", 0)
	exp_row.add_child(_make_grid_label("升级经验"))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(8, 0)
	exp_row.add_child(gap)
	var exp_bar := _make_grid_value(need_exp_text)
	exp_bar.name = "ExpBar"
	exp_row.add_child(exp_bar)
	exp_row.add_child(_make_level_up_button(character))
	# 顺序：先「升级经验」（还差多少，带升级按钮），再「获得经验」（当前攒了多少）
	stats_box.add_child(exp_row)
	stats_box.add_child(gained_row)


## 经验条右侧的「升级」按钮：经验够（且没满级）才能点，点一下扣经验升一级。
## 参数 character：当前展示的角色（升级只升他）。
func _make_level_up_button(character: UnitStats) -> Button:
	var button := Button.new()
	button.name = "LevelUpButton"
	button.text = "升级"
	button.theme_type_variation = &"PaperPrimary"
	button.custom_minimum_size = Vector2(ACTION_WIDTH, VALUE_HEIGHT)
	_style_text(button, 14)
	var why := GameRoot.upgrade_level_why(character)
	button.disabled = not why.is_empty()
	button.tooltip_text = why if not why.is_empty() else "消耗 %d 经验升一级" % GameRoot.exp_to_next(GameRoot.level_of(character))
	button.pressed.connect(_on_level_up_pressed)
	return button


## 点了「升级」：走 GameRoot.upgrade_level()（唯一写入口），成功后弹一条提示并重建面板。
func _on_level_up_pressed() -> void:
	var character := current_character()
	if character == null:
		return
	var result := GameRoot.upgrade_level(character)
	if bool(result["ok"]):
		SoundManager.play_sound(SoundManager.Sound.UI)
		level_up_reported.emit("%s 升到 Lv.%d（获得 %d 点自由属性）" % [
				character.name, int(result["level"]), GameRoot.ATTR_FREE_PER_LEVEL])
	else:
		level_up_reported.emit("升级失败：%s" % String(result["why"]))
	_rebuild()
	_apply_geometry()
	if is_skill_panel_open():
		skill_panel.refresh_budget()


## 加一行表格。左右各一个"名字 + 格子"；格子 = 值框 + 按钮区（kind 决定按钮）。
## 参数 left_kind/right_kind：CELL_NONE / 0..4（基础属性）/ CELL_CONFIRM；
##   left_key/right_key：派生属性键（非空时记进 _derived_labels，确认加点后刷新）。
## 返回值：[左值 Label, 右值 Label]。
func _add_grid_row(grid: GridContainer, left_label: String, left_value: String, left_kind: int,
		right_label: String, right_value: String, right_kind: int,
		left_key := "", right_key := "") -> Array[Label]:
	grid.add_child(_make_grid_label(left_label))
	var left_cell := _make_cell(left_value, left_kind, left_key)
	grid.add_child(left_cell)
	grid.add_child(_make_grid_label(right_label))
	var right_cell := _make_cell(right_value, right_kind, right_key)
	grid.add_child(right_cell)
	var out: Array[Label] = []
	var left_box := left_cell.get_node_or_null(^"ValueBox")
	out.append(left_box.get_node_or_null(^"ValueLabel") as Label if left_box != null else null)
	var right_box := right_cell.get_node_or_null(^"ValueBox")
	out.append(right_box.get_node_or_null(^"ValueLabel") as Label if right_box != null else null)
	return out


## 一个"格子"：值框 + 右侧按钮区。按钮区宽度固定（ACTION_WIDTH），
## 所以有没有按钮、按钮是什么，都不会让左右两列的值框宽度跳动。
func _make_cell(value: String, kind: int, key := "") -> HBoxContainer:
	var cell := HBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_constant_override("separation", 0)
	cell.add_child(_make_grid_value(value, key, kind if kind >= 0 else -1))
	if kind >= 0:
		cell.add_child(_make_attr_button(kind, 1))
		cell.add_child(_make_attr_button(kind, -1))
	elif kind == CELL_CONFIRM:
		cell.add_child(_make_confirm_button())
	else:
		var spacer := Control.new()
		spacer.custom_minimum_size = Vector2(ACTION_WIDTH, 0)
		cell.add_child(spacer)
	return cell


func _make_grid_label(text: String, label_width := LABEL_WIDTH) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(label_width, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_style_text(label, 16)
	return label


## 表格里的值框（深色描边盒子 + 左对齐数值）。
## 参数 attr_index >= 0 时把这个 Label 记进 _attr_value_labels[attr_index]；
##   key 非空时记进 _derived_labels（确认加点后就地改）。
func _make_grid_value(text: String, key := "", attr_index := -1) -> PanelContainer:
	var box := PanelContainer.new()
	box.name = "ValueBox"
	box.custom_minimum_size = Vector2(0, VALUE_HEIGHT)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_stylebox_override("panel", _value_box_style)
	var label := Label.new()
	label.name = "ValueLabel"
	label.add_theme_color_override("font_color", Paper.INK)
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_style_text(label, 17)
	box.add_child(label)
	if attr_index >= 0:
		_attr_value_labels[attr_index] = label
	if not key.is_empty():
		_derived_labels[key] = label
	return box


## 基础属性的「＋ / －」小按钮（各占半个按钮区）。
## delta = +1 加一点（暂存），-1 撤销这点属性上暂存的 1 点。
func _make_attr_button(index: int, delta: int) -> Button:
	var button := Button.new()
	button.text = "＋" if delta > 0 else "－"
	button.custom_minimum_size = Vector2(ACTION_WIDTH / 2.0, VALUE_HEIGHT)
	_style_text(button, 18)
	if delta > 0:
		button.tooltip_text = "给%s暂存 1 点（还要点「确认加点」才生效）" % GameRoot.ATTR_NAMES[index]
		_attr_plus_buttons[index] = button
	else:
		button.tooltip_text = "撤销 %s 上暂存的 1 点" % GameRoot.ATTR_NAMES[index]
		_attr_minus_buttons[index] = button
	button.pressed.connect(_on_attr_button.bind(index, delta))
	return button


## 「确认加点」按钮（放在自由点数那一格的右边，宽度正好占满按钮区）。
func _make_confirm_button() -> Button:
	var button := Button.new()
	button.name = "ConfirmButton"
	button.text = "确认加点"
	button.theme_type_variation = &"PaperPrimary"
	button.custom_minimum_size = Vector2(ACTION_WIDTH, VALUE_HEIGHT)
	_style_text(button, 13)
	button.clip_text = true
	button.tooltip_text = "把 ＋/－ 暂存的点数真正加到角色身上"
	button.pressed.connect(_on_confirm_pressed)
	_confirm_button = button
	return button


## 属性和经验值框共用底板。
func _make_value_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	return style


# ── 输出 / 抗性（直接展示，没有下拉）──────────────────────────────────────────

## 造表格下面的"输出 / 抗性"两栏（左右并排，省一半高度）。
## 参数 character：角色；derived：GameRoot.derived_stats() 的结果。
## 只放本项目真的定义了的属性：参考图里的命中/活力/愤怒之类一律没有，直接不显示。
## 每一行都是「名字 + 值框」，和上面主表格同一套样式；key 非空时记进 _derived_labels（确认加点后刷新）。
func _build_sections(character: UnitStats, derived: Dictionary) -> void:
	# 和上面的基础属性表格拉开一点距离（不然两块贴在一起，看着像一张表）
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 16)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_box.add_child(gap)

	var row := HBoxContainer.new()
	row.name = "SectionsRow"
	row.add_theme_constant_override("separation", 16)
	stats_box.add_child(row)

	# 左栏：输出（四项二级输出属性；法伤已经在上面表格里，不重复）
	var attack_col := _make_section_column("输出")
	_add_section_row(attack_col, "暴击率", _fmt("crit_rate", float(derived["crit_rate"])), "crit_rate")
	_add_section_row(attack_col, "暴击伤害",
			_fmt("crit_damage_bonus", float(derived["crit_damage_bonus"])), "crit_damage_bonus")
	_add_section_row(attack_col, "封印命中率", _fmt("seal_hit", float(derived["seal_hit"])), "seal_hit")
	_add_section_row(attack_col, "治疗量", _fmt("healing", float(derived["healing"])), "healing")
	row.add_child(attack_col)

	# 右栏：抗性（躲避 + 四项二级防御属性）
	var defense_col := _make_section_column("抗性")
	_add_section_row(defense_col, "躲避", _fmt("dodge", float(derived["dodge"])), "dodge")
	# 格挡只有"格挡值"（固定减伤），不再有概率格挡
	_add_section_row(defense_col, "格挡值", _fmt("block_value", float(derived["block_value"])), "block_value")
	_add_section_row(defense_col, "抗暴击率", _fmt("crit_resist", float(derived["crit_resist"])), "crit_resist")
	_add_section_row(defense_col, "爆伤减免",
			_fmt("crit_damage_resist", float(derived["crit_damage_resist"])), "crit_damage_resist")
	_add_section_row(defense_col, "抵抗封印", _fmt("seal_resist", float(derived["seal_resist"])), "seal_resist")
	row.add_child(defense_col)


## 一栏"输出"或"抗性"：小标题 + 若干行（值框）。
func _make_section_column(title: String) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 4)
	var header := Label.new()
	header.text = title
	_style_text(header, 16)
	Paper.bind(header, func(): header.add_theme_color_override("font_color", Paper.tone(Paper.VERMILION)))
	column.add_child(header)
	return column


## 一栏里的一行「名字 + 值框」。key 非空时记进 _derived_labels（确认加点后一起刷新）。
func _add_section_row(column: VBoxContainer, title: String, value: String, key := "") -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(_make_grid_label(title, SECTION_LABEL_WIDTH))
	row.add_child(_make_grid_value(value, key))
	column.add_child(row)


## 二级属性的显示格式：百分数带 %，暴击伤害显示"基础 150% + 加成"，其余直接取整。
## 参数 key：derived_stats() 的键；value：数值（百分数语义）。
func _fmt(key: String, value: float) -> String:
	if key == "crit_damage_bonus":
		# 战斗里暴击固定 ×1.5，所以"暴击伤害"显示的是 150% + 额外加成
		return "%s%%" % _stat_text(value + 150.0)
	if key in ["crit_rate", "seal_hit", "crit_resist", "crit_damage_resist",
			"seal_resist", "dodge"]:
		return "%s%%" % _stat_text(value)
	return _stat_text(value)


# ── 加点（暂存 → 确认）──────────────────────────────────────────────────

## 点了一次「＋」或「－」：只改**暂存差值**，不写 Global。
## 参数 index：哪一项（0..4，顺序同 ATTR_KEYS）；delta：+1 / -1。
## 副作用：改 _pending；就地刷新五项数值、自由点数、按钮可用状态；发 points_spent 让 WorldMap 重设焦点环。
func _on_attr_button(index: int, delta: int) -> void:
	var character := current_character()
	if character == null:
		return
	if delta > 0:
		# 暂存后剩余自由点必须 ≥ 0 才允许加
		if GameRoot.free_attribute_points(character) - _pending_total() <= 0:
			return
		_pending[index] += 1
	else:
		# 只能撤销"暂存"的点；已经确认过的点数不会被减（避免误操作洗点）
		if _pending[index] <= 0:
			return
		_pending[index] -= 1
	SoundManager.play_sound(SoundManager.Sound.UI)
	_refresh_attr_values()
	points_spent.emit()


## 点「确认加点」：把暂存的一组差值一次性写进 Global（GameRoot.apply_attr_deltas 是唯一写入点）。
## 副作用：成功后清空暂存、刷新数值（派生属性这时才变）、发 points_spent。
func _on_confirm_pressed() -> void:
	var character := current_character()
	if character == null or _pending_total() == 0:
		return
	var why := GameRoot.apply_attr_deltas(character, _pending)
	if not why.is_empty():
		return
	_pending = [0, 0, 0, 0, 0]
	SoundManager.play_sound(SoundManager.Sound.UI)
	_refresh_attr_values()
	points_spent.emit()


## 刷新表格里的数字与按钮状态：五项基础属性（含暂存）、自由点数、派生属性、＋/－/确认 的可用性。
func _refresh_attr_values() -> void:
	var character := current_character()
	if character == null:
		return
	var points := GameRoot.attribute_points(character)
	var free_points := _free_display()
	for i in points.size():
		if i < _attr_value_labels.size() and _attr_value_labels[i] != null \
				and is_instance_valid(_attr_value_labels[i]):
			_attr_value_labels[i].text = str(points[i] + _pending[i])
		if i < _attr_plus_buttons.size() and _attr_plus_buttons[i] != null \
				and is_instance_valid(_attr_plus_buttons[i]):
			_attr_plus_buttons[i].disabled = free_points <= 0
		if i < _attr_minus_buttons.size() and _attr_minus_buttons[i] != null \
				and is_instance_valid(_attr_minus_buttons[i]):
			_attr_minus_buttons[i].disabled = _pending[i] <= 0
	if _free_label != null and is_instance_valid(_free_label):
		_free_label.text = "%d 点" % free_points
	if _confirm_button != null and is_instance_valid(_confirm_button):
		_confirm_button.disabled = _pending_total() == 0
	var derived := GameRoot.derived_stats(character)
	for key in _derived_labels:
		var label: Label = _derived_labels[key]
		if label == null or not is_instance_valid(label):
			continue
		label.text = _fmt(String(key), float(derived.get(key, 0.0)))


## 自由点数的**显示值** = 真实剩余 − 暂存总量（边点边能看到还剩多少）。
func _free_display() -> int:
	var character := current_character()
	if character == null:
		return 0
	return maxi(0, GameRoot.free_attribute_points(character) - _pending_total())


## 暂存差值总和。
func _pending_total() -> int:
	var total := 0
	for value in _pending:
		total += value
	return total


## 某一项基础属性的**显示值** = 已确认的点数 + 暂存。
func _attr_text(index: int) -> String:
	var character := current_character()
	if character == null:
		return "0"
	var points := GameRoot.attribute_points(character)
	return str(points[index] + _pending[index])


## 属性值 → 显示文本：四舍五入到整数（系数是小数，会算出 43.375 这种数）。
func _stat_text(value: float) -> String:
	return Global.format_stat(roundf(value))


# ══════════════════════════════════════════════════════════
#  窗口位置与尺寸（左下角，和背包同宽）
# ══════════════════════════════════════════════════════════

## 把面板摆到屏幕**左下角**（背包在右下角，两个窗口并排不重叠）。
## 背包框的实际高度也用于属性面板。内容超出时在 Scroll 里滚动。
func _apply_geometry() -> void:
	if panel == null:
		return
	var height: float
	if is_instance_valid(_bag_frame) and _bag_frame.size.y > 0.0:
		height = _bag_frame.size.y
	else:
		var available := get_viewport_rect().size.y - WINDOW_MARGIN * 2.0
		var needed := _chrome_height() + stats_box.get_combined_minimum_size().y + CONTENT_SLACK
		height = minf(maxf(MIN_HEIGHT, needed), available)
	panel.anchor_left = 0.0
	panel.anchor_top = 1.0
	panel.anchor_right = 0.0
	panel.anchor_bottom = 1.0
	panel.grow_horizontal = Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = WINDOW_MARGIN
	panel.offset_right = WINDOW_MARGIN + PANEL_WIDTH
	panel.offset_top = -(height + WINDOW_MARGIN)
	panel.offset_bottom = -WINDOW_MARGIN
	_layout_skill_panel()


## 单独使用面板场景时，计算除滚动区外的固定高度。
## 为什么单独算：下半部分被 ScrollContainer 包着，它的最小高度不可靠（会被压扁），
##   所以总高度 = 这段固定高度 + 当前页内容的最小高度。
func _chrome_height() -> float:
	if content == null:
		return 0.0
	var total := WINDOW_PADDING_V * 2.0
	var separation := float(content.get_theme_constant("separation"))
	for child in content.get_children():
		var control := child as Control
		if control == null or control is ScrollContainer:
			continue
		total += control.get_combined_minimum_size().y
	total += separation * maxf(0.0, float(content.get_child_count() - 1))
	return total


## 清空一个容器（先 remove_child 再 queue_free，避免"正在发信号的控件被立刻摘掉"）。
func _clear(container: Container) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
