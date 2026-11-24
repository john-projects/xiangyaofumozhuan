extends Control
class_name StatsPanel

const Paper := preload("res://styles/paper_ui.gd")

## 角色属性面板 —— 上半部分是"角色形象 + 六个装备栏"（和背包完全一致），下半部分是属性表格。
##
## ── 打开方式（由 WorldMap 的输入状态机管）──
##   地图上按 `C`，或 `Esc` →「角色属性」；`Esc` / `C` / `B` 关闭。
##   ⚠ 打开时会**同时打开背包**（属性面板贴左边、背包贴右边，两个都能点）。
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
##   只放本项目真的定义了的属性；整块面板高度按内容算死，不做滚动。
##
## ── 尺寸与位置 ──
##   和背包**同宽（662）**；贴在屏幕**左下角**（背包在右下角，天然不重叠）。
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

## 面板宽度：和背包（BagPanel 的 662）一致。
const PANEL_WIDTH := 662.0
## 离屏幕右边/下边的留白（和背包/商人一致）。
const WINDOW_MARGIN := 16.0
## 面板内部上下留白（和 .tscn 里 Margin 的 margin_top/bottom 一致，算总高度时要加回来）。
const WINDOW_PADDING_V := 16.0
## 高度下限：内容再少也别缩成一条（正常情况下高度=视口高−上下边距，和背包一样占满）。
const MIN_HEIGHT := 620.0
## 表格：值框高度 / 行间距 / 名字列宽 / 每格右侧按钮区宽度（＋－各一半，或整个"确认加点"）。
const VALUE_HEIGHT := 26.0
const GRID_V_SEPARATION := 4
const LABEL_WIDTH := 62.0
const ACTION_WIDTH := 70.0
## 按内容算高度时多留的余量。
## 为什么需要：容器/字体取整会让实际排布比最小尺寸多出 1~2px，
## 不留余量的话属性页会莫名其妙冒出 1px 的滚动条（之前就踩过）。
const CONTENT_SLACK := 8.0
## 门派技能表的列宽（名称列用 0 = 占满剩余宽度；其余是固定宽）。
const SKILL_COL_LEVEL := 72.0
const SKILL_COL_TYPE := 52.0
const SKILL_COL_TARGET := 64.0
const SKILL_COL_COST := 118.0
## 格子种类：没有按钮 / 某个基础属性（0..4）/ 确认加点按钮。
const CELL_NONE := -1
const CELL_CONFIRM := -2

@onready var panel: Panel = get_node_or_null(^"Panel") as Panel
## 上半部分：形象 + 六个装备栏（和背包同一个场景）。
@onready var character_area: CharacterArea = %CharacterArea
@onready var content: VBoxContainer = %Content
@onready var attr_tab: Button = %AttrTab
@onready var skill_tab: Button = %SkillTab
@onready var other_tab: Button = %OtherTab
## 下半部分放在这个滚动容器里：页签内容比面板高时才出现滚动条（正常情况看不到）。
@onready var scroll: ScrollContainer = %Scroll
@onready var stats_box: VBoxContainer = %StatsBox

## 当前页：0 = 属性，1 = 门派技能，2 = 其他技能。
## 三页共用同一块下半部分区域（stats_box），切页就是清空重建；
## 上半部分（形象/装备栏）三页都保留 —— 换装备时不用切回属性页。
var _page := 0
## 「属性页」需要多高（标题 + 形象区 + 页签 + 属性内容 + 上下留白）。
## 打开时量一次并缓存：之后无论在属性页还是技能页，**面板高度都用这个值**，
## 所以切页签时窗口不会忽高忽低；技能页内容若超了，就在下半部分里滚动。
var _attributes_height := 0.0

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
## 外部指定的高度（WorldMap 在打开时传入背包的高度，让两个窗口看起来一样高）。
## 0 = 没指定，按内容自身需要的高度。
var _linked_height := 0.0

## 技能页的升级回执（"升级成功：太虚剑典 → Lv.2" / 失败原因）；切页/换人时清掉。
var _skill_message := ""
## 门派技能页里**当前选中**的那一行（0 起）：下半部分显示它的描述/花费/升级按钮。
var _selected_skill := 0

func _ready() -> void:
	Paper.add_panel_pattern(panel)
	hide()
	Paper.style_heading(%TitleLabel, "属")
	Paper.add_shortcut(content, "C", "关闭属性")
	# 换人 / 脱下装备的事件都来自上半部分，这里只负责转发给 WorldMap
	character_area.character_changed.connect(_on_area_character_changed)
	character_area.unequip_requested.connect(func(slot_type: int) -> void: unequip_requested.emit(slot_type))
	# 三个页签互斥：ButtonGroup 保证同一时刻只有一个处于按下状态（视觉上就是"当前页"）
	var group := ButtonGroup.new()
	attr_tab.button_group = group
	skill_tab.button_group = group
	other_tab.button_group = group
	attr_tab.pressed.connect(func() -> void: _switch_page(0))
	skill_tab.pressed.connect(func() -> void: _switch_page(1))
	other_tab.pressed.connect(func() -> void: _switch_page(2))
	_apply_geometry()
	get_viewport().size_changed.connect(_apply_geometry)


## 切页：0 = 属性，1 = 门派技能，2 = 其他技能。
## 参数 page：目标页。
## 副作用：改 _page、同步三个页签的按下状态、重建下半部分、重算高度（各页内容高度不同）。
func _switch_page(page: int) -> void:
	if page == _page:
		return
	_page = page
	_skill_message = ""       # 换页就把上一条升级回执清掉，免得串到别的页/别人身上
	attr_tab.button_pressed = page == 0
	skill_tab.button_pressed = page == 1
	other_tab.button_pressed = page == 2
	SoundManager.play_sound(SoundManager.Sound.UI)
	_rebuild()
	_apply_geometry()


## 外部指定高度（WorldMap 在打开属性面板时把背包的高度传进来，让两个窗口看起来一样高）。
## 参数 value：目标高度（像素；<=0 = 不指定，按内容自身高度）。
## 副作用：记下并重算一次面板尺寸。
func set_linked_height(value: float) -> void:
	_linked_height = value
	_apply_geometry()


## 打开面板并展示团队里"当前主角"的属性。
## 参数 members：团队名册（只读；**别叫 party**，模板里那类警告就是这么来的）。
## ⚠ 每次打开都回到「属性」页：面板高度是按属性页算的，先量到它再切页就不会跳高度。
func show_stats(members: Array[UnitStats]) -> void:
	show()
	_page = 0
	attr_tab.button_pressed = true
	skill_tab.button_pressed = false
	other_tab.button_pressed = false
	character_area.show_party(members)
	_rebuild()
	_apply_geometry()


## 面板当前展示的是谁（◀ / ▶ 切换的那个团队成员）。
func current_character() -> UnitStats:
	return character_area.current_character()


## 当前可以聚焦的控件：三个页签 + ◀ / ▶ + （＋ / －）× 5 + 确认加点（后两者只在属性页有）。
## 装备栏**不进环**：背包同屏，那边已经有一份可点的装备栏。
func focus_ring() -> Array[Control]:
	var out: Array[Control] = []
	for button in [attr_tab, skill_tab, other_tab]:
		if button != null and is_instance_valid(button):
			out.append(button)
	out.append_array(character_area.focus_ring())
	for button in _attr_plus_buttons:
		if button != null and is_instance_valid(button) and not button.disabled:
			out.append(button)
	for button in _attr_minus_buttons:
		if button != null and is_instance_valid(button) and not button.disabled:
			out.append(button)
	if _confirm_button != null and is_instance_valid(_confirm_button) and not _confirm_button.disabled:
		out.append(_confirm_button)
	return out


## 切到指定的角色（WorldMap 在"背包换人了"时调它）。
## ⚠ 换人会丢弃暂存加点（_rebuild 里按角色判断）。
func show_character(character: UnitStats) -> void:
	character_area.show_character(character)
	_rebuild()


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
	character_view_changed.emit(character)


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
		_skill_message = ""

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

	if character == null:
		var note := Label.new()
		note.text = "（没有可展示的角色）"
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stats_box.add_child(note)
		return

	# 门派技能页 / 其他技能页：同一块区域换成技能列表（上半部分形象/装备栏保留）
	if _page == 1:
		_build_skills_page(character)
		return
	if _page == 2:
		_build_other_skills_page(character)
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
	var gained_bar := PanelContainer.new()
	gained_bar.name = "GainedExpBar"
	gained_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gained_bar.custom_minimum_size = Vector2(0, VALUE_HEIGHT)
	gained_bar.add_theme_stylebox_override("panel", _value_style())
	var gained_label := Label.new()
	if Paper.UiSkin.is_ink():
		gained_label.add_theme_color_override("font_color", Color("#172832"))
	gained_label.text = gained_exp_text
	gained_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gained_label.add_theme_font_size_override("font_size", 17)
	gained_bar.add_child(gained_label)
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
	var exp_bar := PanelContainer.new()
	exp_bar.name = "ExpBar"
	exp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	exp_bar.custom_minimum_size = Vector2(0, VALUE_HEIGHT)
	exp_bar.add_theme_stylebox_override("panel", _value_style())
	var exp_label := Label.new()
	if Paper.UiSkin.is_ink():
		exp_label.add_theme_color_override("font_color", Color("#172832"))
	exp_label.text = need_exp_text
	exp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	exp_label.add_theme_font_size_override("font_size", 17)
	exp_bar.add_child(exp_label)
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
	button.add_theme_font_size_override("font_size", 14)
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


## 小节标题（"基础属性" / "派生属性"），比正文淡一点、字号小一点。
func _make_section_title(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK))
	return label






func _make_grid_label(text: String) -> Control:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(LABEL_WIDTH, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK))
	return label


## 表格里的值框（深色描边盒子 + 左对齐数值）。
## 参数 attr_index >= 0 时把这个 Label 记进 _attr_value_labels[attr_index]；
##   key 非空时记进 _derived_labels（确认加点后就地改）。
func _make_grid_value(text: String, key := "", attr_index := -1) -> PanelContainer:
	var box := PanelContainer.new()
	box.name = "ValueBox"
	box.custom_minimum_size = Vector2(0, VALUE_HEIGHT)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_stylebox_override("panel", _value_style())
	var label := Label.new()
	label.name = "ValueLabel"
	if Paper.UiSkin.is_ink():
		label.add_theme_color_override("font_color", Color("#172832"))
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 17)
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
	button.add_theme_font_size_override("font_size", 18)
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
	button.add_theme_font_size_override("font_size", 13)
	button.clip_text = true
	button.tooltip_text = "把 ＋/－ 暂存的点数真正加到角色身上"
	button.pressed.connect(_on_confirm_pressed)
	_confirm_button = button
	return button


## 值框的底板样式：深色底 + 细描边 + 小圆角。
func _value_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#bccbd5") if Paper.UiSkin.is_ink() else Paper.PAPER
	style.border_color = Paper.tone(Paper.PALE_EDGE)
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


# ── 门派技能页（表格 + 选中后看描述/升级，仿"技能列表"面板）──────────────

## 造「门派技能」页：上面是一张技能表（名称 / 等级 / 类型 / 目标 / 消耗），
## 点某一行就在下面显示它的**描述 + 升级条件 + 拥有**，以及「升级 / 升级10次」按钮。
## 参数 character：当前展示的角色。
func _build_skills_page(character: UnitStats) -> void:
	var sect_id := GameRoot.sect_of(character)
	if sect_id.is_empty():
		_add_skills_header("门派技能")
		_add_skills_note("还没有拜入门派 —— 去桃花村找五位掌门拜师，入门即学会本门技能。")
		# 面板默认看队长；队长没拜师时，提示"队里谁拜了师、用 ▶ 切过去"，否则玩家会以为没有升级入口
		var hint := _party_member_with_sect()
		if not hint.is_empty():
			_add_skills_note(hint)
		return

	# 6 门结构（太虚剑宗）：一行一门，点开看法术。
	if Global.sect_uses_gates(sect_id):
		_build_gate_skills_page(character, sect_id)
		return

	var skills: Array = Global.sect_passives(sect_id) + Global.sect_actives(sect_id)
	_selected_skill = clampi(_selected_skill, 0, maxi(0, skills.size() - 1))
	_add_skills_header("%s · 门派技能" % Global.sect_name(sect_id))
	stats_box.add_child(_make_skill_table_header())
	for i in skills.size():
		stats_box.add_child(_make_skill_table_row(i, skills[i], character, i == _selected_skill))
	_add_skill_detail(skills[_selected_skill], character)
	if not _skill_message.is_empty():
		_add_skills_note(_skill_message)


# ── 6 门结构（太虚剑宗）：6 行"门"，点开看法术 ──────────────────────────

## 造 6 门技能页：一行一门，选中后下面列出这门下的 3—4 个法术。
func _build_gate_skills_page(character: UnitStats, sect_id: String) -> void:
	var gates: Array = Global.sect_gates(sect_id)
	_selected_skill = clampi(_selected_skill, 0, maxi(0, gates.size() - 1))
	_add_skills_header("%s · 门派技能" % Global.sect_name(sect_id))
	stats_box.add_child(_make_gate_table_header())
	for i in gates.size():
		stats_box.add_child(_make_gate_table_row(i, gates[i], character, i == _selected_skill))
	_add_gate_detail(gates[_selected_skill], character)
	if not _skill_message.is_empty():
		_add_skills_note(_skill_message)


func _make_gate_table_header() -> Control:
	var box := PanelContainer.new()
	box.name = "GateTableHeader"
	box.add_theme_stylebox_override("panel", _skill_header_style())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(_make_table_cell("技能", 0, 15, Paper.SOFT_INK))
	row.add_child(_make_table_cell("等级", SKILL_COL_LEVEL, 15, Paper.SOFT_INK))
	row.add_child(_make_table_cell("被动", 0, 15, Paper.SOFT_INK))
	row.add_child(_make_table_cell("法术", SKILL_COL_TARGET, 15, Paper.SOFT_INK))
	row.add_child(_make_table_cell("消耗", SKILL_COL_COST, 15, Paper.SOFT_INK))
	box.add_child(row)
	return box


func _make_gate_table_row(index: int, gate: Dictionary, character: UnitStats, selected: bool) -> Control:
	var gate_id := String(gate["id"])
	var level := GameRoot.sect_skill_level(character, gate_id)
	var box := PanelContainer.new()
	box.name = "GateRow_%s" % gate_id
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.add_theme_stylebox_override("panel", _skill_row_style(selected, index))
	box.gui_input.connect(_on_skill_row_input.bind(index))
	box.tooltip_text = "点一下查看这门的法术"

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_color := Paper.VERMILION if selected else Paper.INK
	row.add_child(_make_table_cell(String(gate["name"]), 0, 16, name_color))
	row.add_child(_make_table_cell("%d/%d" % [level, Global.SECT_SKILL_MAX_LEVEL], SKILL_COL_LEVEL, 14))
	row.add_child(_make_table_cell(_gate_stat_text(gate), 0, 13, Paper.SOFT_INK))
	row.add_child(_make_table_cell("%d 个" % Global.sect_gate_spells(gate).size(), SKILL_COL_TARGET, 14))
	row.add_child(_make_table_cell(_skill_cost_text(level), SKILL_COL_COST, 13))
	box.add_child(row)
	return box


## 门被动的显示文本（"+0.4%/级"这类）。
func _gate_stat_text(gate: Dictionary) -> String:
	var per := float(gate.get("per_level", 0.0))
	match String(gate.get("stat", "")):
		"damage_pct": return "伤害 +%.1f%%/级" % per
		"crit_rate": return "暴击 +%.1f%%/级" % per
		"crit_damage_bonus": return "暴伤 +%.1f%%/级" % per
		"hp_pct": return "气血 +%.1f%%/级" % per
		"speed": return "速度 +%.1f/级" % per
		"defense": return "防御 +%.1f/级" % per
		"spell_damage": return "法伤 +%.1f/级" % per
		"healing": return "治疗 +%.1f/级" % per
		"seal_hit": return "封印命中 +%.1f%%/级" % per
		_: return "—"


## 选中门后的详情：风味文案 + 被动 + 法术列表（未解锁灰显）+ 升级按钮。
func _add_gate_detail(gate: Dictionary, character: UnitStats) -> void:
	var gate_id := String(gate["id"])
	var level := GameRoot.sect_skill_level(character, gate_id)
	var box := PanelContainer.new()
	box.name = "GateDetail"
	box.add_theme_stylebox_override("panel", _skill_detail_style())
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	box.add_child(content)

	var title := Label.new()
	title.text = "%s　Lv.%d/%d　%s" % [gate["name"], level, Global.SECT_SKILL_MAX_LEVEL, _gate_stat_text(gate)]
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Paper.tone(Paper.VERMILION))
	content.add_child(title)

	var lore := String(gate.get("lore", ""))
	if not lore.is_empty():
		var lore_label := Label.new()
		lore_label.text = "【描述】" + lore
		lore_label.add_theme_font_size_override("font_size", 14)
		lore_label.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK))
		lore_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		content.add_child(lore_label)

	var desc := Label.new()
	desc.text = "【被动】" + String(gate["desc"])
	desc.add_theme_font_size_override("font_size", 14)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(desc)

	var spells: Array = Global.sect_gate_spells(gate)
	var unlocked_count := 0
	for spell in spells:
		var unlock := int(spell.get("unlock", 1))
		if level >= unlock:
			unlocked_count += 1
	var head := Label.new()
	head.text = "【法术】%d/%d 已解锁" % [unlocked_count, spells.size()]
	head.add_theme_font_size_override("font_size", 14)
	head.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK))
	content.add_child(head)
	for spell in spells:
		var unlock := int(spell.get("unlock", 1))
		var unlocked := level >= unlock
		var line := Label.new()
		line.text = "%s　%s —— %s" % ["Lv.%d" % unlock, spell["name"], spell["desc"]]
		line.add_theme_font_size_override("font_size", 13)
		line.add_theme_color_override("font_color", Paper.tone(Paper.INK if unlocked else Paper.SOFT_INK))
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		content.add_child(line)

	var why := GameRoot.sect_skill_upgrade_why(character, gate_id)
	var cond := Label.new()
	if level >= Global.SECT_SKILL_MAX_LEVEL:
		cond.text = "【条件】已满级"
		cond.add_theme_color_override("font_color", Paper.tone(Paper.VERMILION))
	else:
		var cost := GameRoot.sect_skill_upgrade_cost(level)
		cond.text = "【条件】经验 %d · 金币 %d%s" % [int(cost["exp"]), int(cost["coins"]),
				"" if why.is_empty() else "　（%s）" % why]
		cond.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK if why.is_empty() else Paper.VERMILION))
	cond.add_theme_font_size_override("font_size", 13)
	content.add_child(cond)

	var owned := Label.new()
	owned.text = "【拥有】经验 %s · 金币 %s" % [
			Global.format_stat(GameRoot.exp_of(character)), Global.format_stat(Global.coins)]
	owned.add_theme_font_size_override("font_size", 13)
	owned.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK))
	content.add_child(owned)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 8)
	var up := _make_upgrade_button("升级", gate_id, String(gate["name"]), 1, character)
	var up10 := _make_upgrade_button("升级10次", gate_id, String(gate["name"]), 10, character)
	up.custom_minimum_size = Vector2(96, 30)
	up10.custom_minimum_size = Vector2(96, 30)
	buttons.add_child(up)
	buttons.add_child(up10)
	content.add_child(buttons)
	stats_box.add_child(box)


## 造「其他技能」页：`UnitStats.skills` 里配置的 SkillData（不属于门派技能）。
## 参数 character：当前展示的角色。
func _build_other_skills_page(character: UnitStats) -> void:
	_add_skills_header("其他技能")
	_add_skills_note("这些是角色自身配置的技能（UnitStats.skills），不随门派变化，也没有升级。")
	if character.skills.is_empty():
		_add_skills_note("暂无（这个角色的 UnitStats.skills 里没有配技能）。")
		return
	for skill in character.skills:
		if skill == null:
			continue
		_add_plain_skill_row("技能", skill.display_name, skill.description)


## 技能表的表头：名称 / 等级 / 类型 / 目标 / 消耗。
func _make_skill_table_header() -> Control:
	var box := PanelContainer.new()
	box.name = "SkillTableHeader"
	box.add_theme_stylebox_override("panel", _skill_header_style())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(_make_table_cell("名称", 0, 15, Paper.SOFT_INK))
	row.add_child(_make_table_cell("等级", SKILL_COL_LEVEL, 15, Paper.SOFT_INK))
	row.add_child(_make_table_cell("类型", SKILL_COL_TYPE, 15, Paper.SOFT_INK))
	row.add_child(_make_table_cell("目标", SKILL_COL_TARGET, 15, Paper.SOFT_INK))
	row.add_child(_make_table_cell("消耗", SKILL_COL_COST, 15, Paper.SOFT_INK))
	box.add_child(row)
	return box


## 表头底板：深色 + 只有下边框的一条金线。
func _skill_header_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Paper.tone(Paper.INSET)
	style.border_color = Paper.tone(Paper.EDGE)
	style.border_width_bottom = 1
	style.corner_radius_top_left = 5
	style.corner_radius_top_right = 5
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	return style


## 技能表的一行。整行可点：点了就选中它，下面显示它的描述/升级按钮。
## 参数 index：第几行；skill：技能字典；character：当前角色；selected：是不是当前选中行。
func _make_skill_table_row(index: int, skill: Dictionary, character: UnitStats, selected: bool) -> Control:
	var skill_id := String(skill["id"])
	var level := GameRoot.sect_skill_level(character, skill_id)
	var box := PanelContainer.new()
	box.name = "SkillRow_%s" % skill_id
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.add_theme_stylebox_override("panel", _skill_row_style(selected, index))
	box.gui_input.connect(_on_skill_row_input.bind(index))
	box.tooltip_text = "点一下选中这个技能"

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_color := Paper.VERMILION if selected else Paper.INK
	row.add_child(_make_table_cell(String(skill["name"]), 0, 16, name_color))
	row.add_child(_make_table_cell("%d/%d" % [level, Global.SECT_SKILL_MAX_LEVEL], SKILL_COL_LEVEL, 14))
	row.add_child(_make_table_cell("主动" if skill.has("targets") or bool(skill.get("targets_all", false)) else "被动",
			SKILL_COL_TYPE, 14))
	row.add_child(_make_table_cell(_skill_target_text(skill, level), SKILL_COL_TARGET, 14))
	row.add_child(_make_table_cell(_skill_cost_text(level), SKILL_COL_COST, 13))
	box.add_child(row)
	return box


## 表格里的一格：固定宽度的 Label（width = 0 表示占满剩余宽度）。
func _make_table_cell(text: String, width: float, font_size: int, color := Paper.INK) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.modulate = color
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if width <= 0.0:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		label.custom_minimum_size = Vector2(width, 0)
	return label


## 技能行的底板样式：选中行金色边框 + 浅底，未选中行透明底（只靠 hover 提示可点）。
func _skill_row_style(selected: bool, index := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	if selected:
		style.bg_color = Paper.tone(Paper.INSET)
		style.border_color = Paper.tone(Paper.VERMILION)
		style.set_border_width_all(2)
	else:
		# 斑马纹：奇偶行底色略有差别，密集列表更好读
		style.bg_color = Paper.tone(Paper.PAPER if index % 2 == 0 else Color("#f2e2c0"))
		style.border_color = Paper.tone(Paper.PALE_EDGE)
		style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	return style


## 点了技能表的某一行：切换选中项并重建（下面那块描述/按钮跟着换）。
func _on_skill_row_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_select_skill(index)


## 选中第 index 个门派技能。
func _select_skill(index: int) -> void:
	if index == _selected_skill:
		return
	_selected_skill = index
	_skill_message = ""
	_rebuild()
	_apply_geometry()


## 表格"目标"列的文字：被动写「—」，群体写「全体」，其它写「N 个」。
func _skill_target_text(skill: Dictionary, level: int) -> String:
	if not (skill.has("targets") or bool(skill.get("targets_all", false))):
		return "—"
	return Global.sect_skill_targets_text(skill, level)


## 表格"消耗"列的文字（经验 + 金币 / 满级）。只跟等级有关，所以只收 level。
func _skill_cost_text(level: int) -> String:
	if level >= Global.SECT_SKILL_MAX_LEVEL:
		return "满级"
	var cost := GameRoot.sect_skill_upgrade_cost(level)
	return "%d经验 %d金" % [int(cost["exp"]), int(cost["coins"])]


## 选中技能后，下面那一块：描述 + 升级条件 + 拥有 + 「升级 / 升级10次」。
## 参数 skill：选中的技能字典；character：当前角色。
## 技能详情卡：深底 + 2px 暗金描边 + 大内边距，和上面的列表区分开。
func _skill_detail_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Paper.tone(Paper.PAPER)
	style.border_color = Paper.tone(Paper.EDGE)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style


func _add_skill_detail(skill: Dictionary, character: UnitStats) -> void:
	var skill_id := String(skill["id"])
	var level := GameRoot.sect_skill_level(character, skill_id)
	var box := PanelContainer.new()
	box.name = "SkillDetail"
	box.add_theme_stylebox_override("panel", _skill_detail_style())
	var box_content := VBoxContainer.new()
	box_content.add_theme_constant_override("separation", 6)
	box.add_child(box_content)

	var title := Label.new()
	title.text = "%s　Lv.%d/%d　%s" % [skill["name"], level, Global.SECT_SKILL_MAX_LEVEL,
			"主动" if skill.has("targets") or bool(skill.get("targets_all", false)) else "被动"]
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Paper.tone(Paper.VERMILION))
	box_content.add_child(title)

	# 【描述】放风味文案，【效果】放机制说明
	var lore := String(skill.get("lore", ""))
	if not lore.is_empty():
		var lore_label := Label.new()
		lore_label.text = "【描述】" + lore
		lore_label.add_theme_font_size_override("font_size", 14)
		lore_label.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK))
		lore_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box_content.add_child(lore_label)

	var desc := Label.new()
	desc.text = "【效果】" + String(skill["desc"])
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", Paper.tone(Paper.INK))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box_content.add_child(desc)

	var why := GameRoot.sect_skill_upgrade_why(character, skill_id)
	var cond := Label.new()
	if level >= Global.SECT_SKILL_MAX_LEVEL:
		cond.text = "【条件】已满级"
		cond.add_theme_color_override("font_color", Paper.tone(Paper.VERMILION))
	else:
		var cost := GameRoot.sect_skill_upgrade_cost(level)
		cond.text = "【条件】经验 %d · 金币 %d%s" % [int(cost["exp"]), int(cost["coins"]),
				"" if why.is_empty() else "　（%s）" % why]
		cond.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK if why.is_empty() else Paper.VERMILION))
	cond.add_theme_font_size_override("font_size", 13)
	box_content.add_child(cond)

	var owned := Label.new()
	owned.text = "【拥有】经验 %s · 金币 %s" % [
			Global.format_stat(GameRoot.exp_of(character)), Global.format_stat(Global.coins)]
	owned.add_theme_font_size_override("font_size", 13)
	owned.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK))
	box_content.add_child(owned)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 8)
	var up := _make_upgrade_button("升级", skill_id, String(skill["name"]), 1, character)
	var up10 := _make_upgrade_button("升级10次", skill_id, String(skill["name"]), 10, character)
	up.custom_minimum_size = Vector2(96, 30)
	up10.custom_minimum_size = Vector2(96, 30)
	buttons.add_child(up)
	buttons.add_child(up10)
	box_content.add_child(buttons)

	stats_box.add_child(box)





## 当前角色没拜师时，找队里**已经拜师**的那个人，拼一句提示（"队里的陆孤鸣已拜入太虚剑宗，用 ▶ 切过去"）。
## 返回空串 = 队里也没人拜师。
func _party_member_with_sect() -> String:
	var current := current_character()
	for member in character_area.party():
		if member == null or member == current:
			continue
		var sect_id := GameRoot.sect_of(member)
		if not sect_id.is_empty():
			return "（队里的 %s 已拜入%s —— 用 ◀ / ▶ 切到他那个人，就能在这里升级他的技能）" % [
					member.name, Global.sect_name(sect_id)]
	return ""


## 技能页里的一条**角色技能**（UnitStats.skills 里的 SkillData，没有等级/升级）。
## 参数 skill_name：技能名（**不要叫 name** —— 那会遮蔽 Node.name，编辑器会警告）。
func _add_plain_skill_row(tag: String, skill_name: String, desc: String) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(_make_tag_label(tag))
	var name_label := Label.new()
	name_label.text = skill_name
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	row.add_child(head)
	var desc_label := Label.new()
	desc_label.text = desc
	desc_label.add_theme_font_size_override("font_size", 12)
	desc_label.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK))
	desc_label.clip_text = true
	desc_label.tooltip_text = desc
	desc_label.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(desc_label)
	stats_box.add_child(row)


## 技能行左侧的【被动】/【主动】标签。
func _make_tag_label(tag: String) -> Label:
	var label := Label.new()
	label.text = "【%s】" % tag
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Paper.tone(Paper.VERMILION))
	return label


## 技能行右侧的升级按钮（「升级」= 1 次，可连点；「升级10次」= 一次升到没钱/满级为止）。
func _make_upgrade_button(text: String, skill_id: String, skill_name: String,
		times: int, character: UnitStats) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(76, 26)
	button.add_theme_font_size_override("font_size", 14)
	button.disabled = not GameRoot.sect_skill_upgrade_why(character, skill_id).is_empty()
	button.tooltip_text = button.text + skill_name
	button.pressed.connect(_on_skill_upgrade_pressed.bind(skill_id, skill_name, times))
	return button


## 点了「升级 / 升级10次」：走 GameRoot.upgrade_sect_skill()（唯一写入口），然后整页重建。
## 参数 skill_id：技能 id；skill_name：技能名（只用于提示文案）；times：连升几次。
func _on_skill_upgrade_pressed(skill_id: String, skill_name: String, times: int) -> void:
	var character := current_character()
	if character == null:
		return
	var result := GameRoot.upgrade_sect_skill(character, skill_id, times)
	if bool(result["ok"]):
		_skill_message = "升级成功：%s → Lv.%d（本次 %d 级）" % [skill_name, int(result["level"]), int(result["count"])]
		SoundManager.play_sound(SoundManager.Sound.UI)
	else:
		_skill_message = "升级失败：%s" % String(result["why"])
	_rebuild()
	_apply_geometry()


## 技能页的分组标题（"太虚剑宗 · 门派技能 Lv.3" / "角色技能"）。
func _add_skills_header(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 17)
	label.add_theme_color_override("font_color", Paper.tone(Paper.VERMILION))
	stats_box.add_child(label)


## 技能页的说明文字（没拜师 / 没配技能时的提示）。
func _add_skills_note(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_box.add_child(label)


## 一栏"输出"或"抗性"：小标题 + 若干行（值框）。
func _make_section_column(title: String) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 4)
	var header := Label.new()
	header.text = title
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Paper.tone(Paper.VERMILION))
	column.add_child(header)
	return column


## 一栏里的一行「名字 + 值框」。key 非空时记进 _derived_labels（确认加点后一起刷新）。
func _add_section_row(column: VBoxContainer, title: String, value: String, key := "") -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(_make_grid_label(title))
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
## 高度 = max(「属性页需要的高度」,「背包高度」)，再夹进屏幕可用高度 —— 于是窗口拉大时和背包差不多高。
## ⚠ 高度**只按属性页算**（`_attributes_height` 缓存）：切到技能页高度不变；
##   技能页内容太多时，由下半部分的 `Scroll` 滚动展示。
func _apply_geometry() -> void:
	if panel == null:
		return
	var view := get_viewport_rect().size
	var available := view.y - WINDOW_MARGIN * 2.0
	# 属性页：把"这一页要多高"量一次并缓存（标题 / 形象区 / 页签 / 表格 / 留白 + 一点余量）
	if _page == 0 and stats_box != null:
		_attributes_height = _chrome_height() + stats_box.get_combined_minimum_size().y + CONTENT_SLACK
	var needed := _attributes_height
	if needed <= 0.0:
		needed = _chrome_height()
	var height := maxf(MIN_HEIGHT, maxf(_linked_height, needed))
	height = minf(height, available)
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


## 面板里"除下半部分之外"的固定高度：标题 + 形象区 + 页签 + 行距 + 上下留白。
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
