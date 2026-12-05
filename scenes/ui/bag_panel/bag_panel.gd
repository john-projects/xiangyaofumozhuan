extends Control
class_name BagPanel

const Paper := preload("res://styles/paper_ui.gd")
const EquipmentSlot := preload("res://scenes/ui/equipment_slot.gd")
const ValueField := preload("res://styles/value_field.gd")

## 背包面板：方格背包（8 列 × 15 行 = 120 格）+ 角色区（形象 + 左右各 3 个装备栏）。
## 只读展示：不改游戏数据，点击只发信号，卖 / 穿 / 脱的规则由 WorldMap 与 GameRoot 决定。
## 角色区 ◀/▶ 只在团队名册里切换"看谁"，不动队长与上阵名单。
## 窗口位置与尺寸由 _apply_window_geometry() 算出，不依赖 .tscn 里的 offset / 尺寸。
## 由 WorldMap._setup_overlays() 实例化后挂在 UI（CanvasLayer）下。

## 背包格子被点。卖还是穿由 WorldMap 按交易界面是否打开分流；item 是 ItemBase，兼容新装备类型。
signal item_activated(item: ItemBase, bag_index: int)

## 已穿装备的栏位被点：请求脱下放回背包。参数是 ItemBase.EquipType 成员值。
signal unequip_requested(slot_type: int)

## 展示角色变了（◀/▶）。WorldMap 据此切换并排属性面板；本面板不 emit 反向同步。
signal character_view_changed(character: UnitStats)

signal sort_requested
signal filter_changed

## 关闭请求：留给以后的关闭按钮，WorldMap 已接好。
signal close_requested

## 每行格数。改这里要同步改 .tscn 里 GridContainer 的 columns。
const GRID_COLUMNS := 8
## 一屏显示的行数，只影响滚动区可见高度；视口不够时 _apply_window_geometry() 会自动调小。
## 总格数见 GameRoot.BAG_SLOTS（120），格子全部画出，其余靠滚动。
const VISIBLE_ROWS := 7
## 格子间距（横纵共用）。
const GRID_SEPARATION := 10
## 背包格子边长。68 是按 1920×1080 反推的上限；别和 EQUIP_SLOT_SIZE 合并。
const SLOT_SIZE := 68.0

## 形象左右各几个装备栏。
const EQUIP_SLOTS_PER_SIDE := 4
## 八个装备栏的固定顺序（左列→右列）。长度须为 EQUIP_SLOTS_PER_SIDE×2；类型定义在 ItemBase.EquipType。
## 左列：武器 / 衣服 / 腰带 / 鞋子　右列：头盔 / 项链 / 戒指 / 耳饰
const EQUIP_LAYOUT: Array[int] = [
	ItemBase.EquipType.WEAPON,
	ItemBase.EquipType.ARMOR,
	ItemBase.EquipType.BELT,
	ItemBase.EquipType.BOOTS,
	ItemBase.EquipType.HELMET,
	ItemBase.EquipType.NECKLACE,
	ItemBase.EquipType.RING,
	ItemBase.EquipType.EARRING,
]
const FILTER_ALL := -1
const FILTER_EQUIPMENT := ItemBase.EquipType.NONE
const WEAPON_FILTER_BASE := 100
## 装备栏边长。比背包格子大：形象框要保持竖长，装备栏也更醒目。
const EQUIP_SLOT_SIZE := 84.0
## 形象框尺寸；高度 = 一列装备栏叠起来（4 个 × 84 + 3 × 间距）。
const PLAYER_FRAME_WIDTH := 240.0
const PLAYER_FRAME_HEIGHT := EQUIP_SLOTS_PER_SIDE * EQUIP_SLOT_SIZE \
		+ (EQUIP_SLOTS_PER_SIDE - 1) * GRID_SEPARATION
## 切换箭头尺寸。
const ARROW_WIDTH := 44.0
const ARROW_HEIGHT := 60.0
## 角色区各块之间的间距。
const PLAYER_ROW_SEPARATION := 16.0
## 角色区总高（银两已挪到信息行）。
const PLAYER_ROW_HEIGHT := PLAYER_FRAME_HEIGHT

# ── 全队头像选择器（点形象框弹出）──
## 每格人像边长（不含底部名字行）。
const PICKER_SLOT_SIZE := 96.0
const PICKER_BG := Paper.INSET
const PICKER_BG_HOVER := Paper.PAPER
const PICKER_BORDER := Paper.PALE_EDGE
const PICKER_BORDER_HOVER := Paper.VERMILION
const PICKER_TEXT := Paper.INK

## 窗口外边距与面板内边距（16 省高度）。
const WINDOW_MARGIN := 16.0
const WINDOW_PADDING := 16.0
const WINDOW_PADDING_V := 16.0
## 标题行 / 信息行的高度。
const TITLE_ROW_HEIGHT := 44.0
const SHORTCUT_HEIGHT := 24.0
const INFO_ROW_HEIGHT := ValueField.HEIGHT
const SILVER_TIER_MINIMUMS := [100_000, 1_000_000, 10_000_000, 100_000_000]
## VBox 块间距（.tscn 同值）。
const VBOX_SEPARATION := 8.0
## 竖直滚动条预留宽度，免得挤掉最后一列。
const SCROLLBAR_ALLOWANCE := 16.0

@onready var coins_label: Label = %CoinsLabel
@onready var count_label: Label = %CountLabel
## 弹窗消息栈（原来的底部信息行已移除）。
@onready var toast_stack: VBoxContainer = get_node_or_null(^"%ToastStack") as VBoxContainer
## 提示栈相对屏幕中心上移多少（与地图 / 团队 / 商人面板一致）。
const TOAST_RISE := 150.0
## 统一的弹窗消息外观（四处共用一套）。
const UiToast := preload("res://scenes/shared/ui_toast.gd")
@onready var grid: GridContainer = %Grid
@onready var grid_padding: MarginContainer = %GridPadding
@onready var sort_button: Button = %SortButton
@onready var all_filter_button: Button = %AllFilterButton
@onready var equipment_type_filter: OptionButton = %EquipmentTypeFilter
## 角色区节点可能缺失（场景被旧副本覆盖），缺失就整块跳过。
@onready var player_view: TextureRect = get_node_or_null(^"%PlayerView") as TextureRect
@onready var player_fallback: Label = get_node_or_null(^"%PlayerFallback") as Label
@onready var player_name: Label = get_node_or_null(^"%PlayerNameLabel") as Label
@onready var prev_button: Button = get_node_or_null(^"%PrevPlayerButton") as Button
@onready var next_button: Button = get_node_or_null(^"%NextPlayerButton") as Button
@onready var left_slots: VBoxContainer = get_node_or_null(^"%LeftSlots") as VBoxContainer
@onready var right_slots: VBoxContainer = get_node_or_null(^"%RightSlots") as VBoxContainer
## 形象框：点它弹出"全队头像选择器"（见 _open_picker）。
@onready var player_frame: Control = get_node_or_null(^"%PlayerFrame") as Control

## 滚动容器由 _ensure_scroll() 解析：%Scroll 为 null 时直接取 custom_minimum_size 会崩。
var scroll: ScrollContainer

## 焦点环：只含有东西的背包格子。
var _slots: Array[Control] = []
var _items: Array[ItemBase] = []
var _active_filter := FILTER_ALL
## 已穿装备的装备栏（空栏位 disabled，不进焦点环）。
var _equip_slots: Array[Control] = []
var _balance_field := ValueField.new()
## 格子是否允许拿焦点。刷新装备栏时要按它设 FOCUS_ALL/NONE，否则会冲掉交易确认框的模态状态。
var _slot_focus_enabled := true

## 展示中的团队名册（引用 WorldMap._party，只读）与下标；只决定"看谁 / 穿给谁"，不写回游戏数据。
var _party: Array[UnitStats] = []
var _view_index := 0
## 全队头像选择器（点形象框弹出；懒创建，见 _ensure_picker）。
var _picker: PanelContainer = null
var _picker_grid: GridContainer = null
## 打开选择器时焦点该落到哪一格（当前角色那一格）。
var _picker_focus_target: Button = null
## 形象框的原始样式（聚焦时临时换金边，失去焦点要还原）。


func _ready() -> void:
	Paper.add_panel_pattern($Panel)
	hide()
	Paper.style_heading(count_label, "囊")
	Paper.bind(self, _balance_field.refresh_skin)
	%InfoRow.add_theme_constant_override("separation", ValueField.GAP)
	_balance_field.style_caption(%SilverCaption, ValueField.SHORT_CAPTION_WIDTH)
	_balance_field.style_value(%SilverValue, coins_label, HORIZONTAL_ALIGNMENT_LEFT)
	coins_label.add_theme_font_size_override("font_size", 21)
	coins_label.add_theme_constant_override("outline_size", 0)
	var balance_box := %SilverValue as PanelContainer
	var backdrop := balance_box.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	balance_box.add_theme_stylebox_override("panel", backdrop)
	Paper.bind(balance_box, func():
		coins_label.add_theme_font_override("font", Paper.THEME.default_font)
		backdrop.bg_color = Color("#131e25") if Paper.UiSkin.is_ink() else Color("#231915")
		backdrop.border_color = Paper.tone(Paper.PALE_EDGE))
	Paper.bind(%GridFrame, _style_grid_frame)
	sort_button.add_theme_font_override("font", _balance_field.value_font)
	sort_button.pressed.connect(sort_requested.emit)
	_setup_filters()
	Paper.add_shortcut($Panel/Margin/VBox, "B", "关闭背包")
	_ensure_scroll()          # 内部会把"可见行数 / 跟随焦点 / 禁横向滚动"都配好
	_build_equip_slots()
	if prev_button != null:
		prev_button.pressed.connect(_step_player.bind(-1))
	if next_button != null:
		next_button.pressed.connect(_step_player.bind(1))
	# 点形象框 = 打开全队头像选择器（比一格格 ◀/▶ 翻快得多）
	if player_frame != null:
		player_frame.mouse_filter = Control.MOUSE_FILTER_STOP
		player_frame.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		# 键盘也要能选中它：Panel 默认 focus_mode = NONE，Tab / 方向键根本到不了
		player_frame.focus_mode = Control.FOCUS_ALL
		Paper.add_portrait_wash(player_frame)
		player_frame.focus_entered.connect(_on_player_frame_focus.bind(true))
		player_frame.focus_exited.connect(_on_player_frame_focus.bind(false))
		player_frame.gui_input.connect(_on_player_frame_input)
	_refresh_player_view()
	grid.columns = GRID_COLUMNS
	# 间距也由代码统一设，保证尺寸算式和实际排布是同一套数字（.tscn 里填的会被这里覆盖）
	grid.add_theme_constant_override("h_separation", GRID_SEPARATION)
	grid.add_theme_constant_override("v_separation", GRID_SEPARATION)
	_apply_window_geometry()
	# 窗口大小变了就重新摆一次（右下角锚点 + 必要时少显示几行）
	get_viewport().size_changed.connect(_apply_window_geometry)


## 按格位刷新背包。背包打开期间复用格子与滚动位置。
func show_bag(items: Array[ItemBase], capacity: int, members: Array[UnitStats] = []) -> void:
	var was_visible := visible
	show()
	_items = items
	if not was_visible:
		_active_filter = FILTER_ALL
		_refresh_filter_buttons()
	_party = members
	# 名册可能变短（有人被移出团队）：下标越界就退回第一个人，避免展示/穿装备落到空角色上。
	if _view_index < 0 or _view_index >= _party.size():
		_view_index = 0
	_refresh_player_view()
	_refresh_equip_slots()    # 装备栏显示的是"当前展示的角色"那一套
	count_label.text = "背包　%d/%d" % [items.size() - items.count(null), capacity]
	refresh_coins()
	if grid.get_child_count() != capacity:
		for child in grid.get_children():
			grid.remove_child(child)
			child.queue_free()
		for _index in capacity:
			grid.add_child(_make_slot())
	_refresh_grid()
	_refresh_sort_button()
	if not was_visible:
		scroll.scroll_vertical = 0
	_apply_window_geometry()


func _setup_filters() -> void:
	for button in [all_filter_button, equipment_type_filter]:
		button.add_theme_font_override("font", _balance_field.value_font)
	var popup := equipment_type_filter.get_popup()
	popup.add_theme_font_size_override("font_size", 17)
	equipment_type_filter.add_item("所有装备", FILTER_EQUIPMENT)
	for weapon_type in range(1, ItemEquipment.WEAPON_TYPE_NAMES.size()):
		equipment_type_filter.add_item(ItemEquipment.weapon_type_name(weapon_type), WEAPON_FILTER_BASE + weapon_type)
	for equip_type in EQUIP_LAYOUT:
		if equip_type != ItemBase.EquipType.WEAPON:
			equipment_type_filter.add_item(ItemBase.equip_type_name(equip_type), equip_type)
	all_filter_button.pressed.connect(_set_filter.bind(FILTER_ALL))
	popup.about_to_popup.connect(func() -> void:
		if _active_filter == FILTER_ALL:
			_set_filter(FILTER_EQUIPMENT))
	equipment_type_filter.item_selected.connect(func(index: int) -> void:
		_set_filter(equipment_type_filter.get_item_id(index)))
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			popup.hide())
	_refresh_filter_buttons()


func _set_filter(filter: int) -> void:
	if not _slot_focus_enabled:
		return
	var changed := filter != _active_filter
	_active_filter = filter
	_refresh_filter_buttons()
	if changed:
		TooltipManager.hide_tip()
		_refresh_grid()
		scroll.scroll_vertical = 0
		filter_changed.emit()


func _refresh_filter_buttons() -> void:
	all_filter_button.set_pressed_no_signal(_active_filter == FILTER_ALL)
	var index := equipment_type_filter.get_item_index(maxi(FILTER_EQUIPMENT, _active_filter))
	equipment_type_filter.select(index)
	equipment_type_filter.text = "装备" if index == 0 else "装备 · %s" % equipment_type_filter.get_item_text(index)


func _matches_filter(item: ItemBase) -> bool:
	if _active_filter == FILTER_ALL:
		return true
	if item == null:
		return false
	var equip_type := item.get_equip_type()
	if _active_filter == FILTER_EQUIPMENT:
		return item.item_type == ItemBase.ItemType.EQUIPMENT or equip_type != ItemBase.EquipType.NONE
	if _active_filter >= WEAPON_FILTER_BASE:
		var equipment := item as ItemEquipment
		return (equip_type == ItemBase.EquipType.WEAPON and equipment != null
				and equipment.weapon_type == _active_filter - WEAPON_FILTER_BASE)
	return equip_type == _active_filter


func _refresh_grid() -> void:
	_slots.clear()
	# 筛选只改变展示顺序，点击时仍使用原背包下标（交易和穿戴都要精确定位）。
	var indices: Array[int] = []
	for index in _items.size():
		if _matches_filter(_items[index]):
			indices.append(index)
	for cell in grid.get_child_count():
		var bag_index := indices[cell] if cell < indices.size() else -1
		var item := _items[bag_index] if bag_index >= 0 else null
		_refresh_grid_slot(grid.get_child(cell) as Button, item, bag_index)


## 把"正在看谁"重置回主角（打开背包时调；买卖引起的重建不调）。
func reset_view() -> void:
	_view_index = _index_of_leader()
	_refresh_player_view()
	_refresh_equip_slots()


## 切到指定角色（不重建方格、不重置滚动）。WorldMap 在属性面板换人时调；不在名册里则忽略。
## 副作用：改 _view_index 并刷新形象 / 装备栏；刻意不 emit，避免两个面板互相弹。
func show_character(character: UnitStats) -> void:
	var index := _index_of(character)
	if index < 0 or index == _view_index:
		return
	_view_index = index
	_refresh_player_view()
	_refresh_equip_slots()


## 只刷新银两（比重建 120 格省）。参数 -1 表示读 Global.coins。
func refresh_coins(coins := -1) -> void:
	var amount: int = Global.coins if coins < 0 else coins
	var text := str(amount)
	var first_digit := 1 if amount < 0 else 0
	for index in range(text.length() - 3, first_digit, -3):
		text = text.insert(index, ",")
	coins_label.text = text
	var tier := 0
	for minimum in SILVER_TIER_MINIMUMS:
		if amount < minimum:
			break
		tier += 1
	var color := ItemBase.tier_color(tier)
	if tier == Global.UpgradeTier.RARE or tier == Global.UpgradeTier.EPIC:
		color = color.lightened(0.19)
	coins_label.add_theme_color_override("font_color", color)


## 开关背包格子与已穿装备栏的键盘焦点。交易确认框弹出时关掉（模态只留确定 / 取消），平时开着。
func set_slot_focus_enabled(enabled: bool) -> void:
	_slot_focus_enabled = enabled
	var mode := Control.FOCUS_ALL if enabled else Control.FOCUS_NONE
	for slot in _slots:
		(slot as Control).focus_mode = mode
	for slot in _equip_slots:
		(slot as Control).focus_mode = mode
	for button in [prev_button, next_button]:
		if button != null and not button.disabled:
			button.focus_mode = mode
	for button in [all_filter_button, equipment_type_filter]:
		button.disabled = not enabled
	if not enabled:
		equipment_type_filter.get_popup().hide()
	_refresh_sort_button()


func _refresh_sort_button() -> void:
	sort_button.disabled = not _slot_focus_enabled or _items.size() - _items.count(null) < 2


## 在信息行显示一句提示（留给卖出 / 合成）。


## 清空提示文字（WorldMap 每次打开时调）。


## 当前焦点环：有东西的背包格子 → 已穿装备栏 → 可用的切换箭头。W/S 走格只看 _slots。
func focus_ring() -> Array[Control]:
	var out: Array[Control] = _slots.duplicate()
	out.append_array(_equip_slots)
	for button in [prev_button, next_button]:
		if button != null and not button.disabled:
			out.append(button)
	if _slot_focus_enabled:
		out.append_array([all_filter_button, equipment_type_filter])
	if not sort_button.disabled:
		out.append(sort_button)
	return out


# ── 角色区（形象 + 左右各三个装备栏，每个角色各一套）──

## 造左右两排装备栏，只造一次。类型由 EQUIP_LAYOUT 决定，内容由 _refresh_equip_slots() 就地刷新。
## 缺容器时 push_warning 并跳过整块（场景可能被旧副本覆盖）。
func _build_equip_slots() -> void:
	if left_slots == null or right_slots == null:
		push_warning("BagPanel：场景里找不到 %LeftSlots / %RightSlots —— 已跳过装备栏那一块。"
				+ "请重新打开 scenes/ui/bag_panel/bag_panel.tscn")
		return
	var columns: Array[VBoxContainer] = [left_slots, right_slots]
	for col in columns.size():
		var container: VBoxContainer = columns[col]
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()
		for i in EQUIP_SLOTS_PER_SIDE:
			var layout_index := col * EQUIP_SLOTS_PER_SIDE + i
			var slot_type: int = EQUIP_LAYOUT[layout_index] if layout_index < EQUIP_LAYOUT.size() \
					else ItemBase.EquipType.NONE
			container.add_child(_make_equip_slot(slot_type))
	_refresh_equip_slots()


## 造装备栏格子的固定部分：尺寸、栏位名、事件接线。slot_type 写进 meta，刷新时靠它识别。
## 事件只接一次，内容变化不重连——这是"换角色不重建按钮"的关键。
func _make_equip_slot(slot_type: int) -> Button:
	var slot := Button.new()
	slot.name = "EquipSlot"
	slot.set_meta("slot_type", slot_type)
	slot.custom_minimum_size = Vector2(EQUIP_SLOT_SIZE, EQUIP_SLOT_SIZE)
	slot.expand_icon = true
	slot.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# 空栏位显示部位名。
	EquipmentSlot.add_type_label(slot, slot_type)
	# 点一下 = 请求脱下（能不能脱、脱到哪由 GameRoot.unequip_slot() 判定）
	slot.pressed.connect(func() -> void:
		if slot.has_meta(&"item"):
			unequip_requested.emit(slot_type))
	# 悬停 / 键盘焦点弹属性卡。⚠ 这里**不能**把 item 绑定进去：换角色/换装备后 item 会变，
	# 而事件只连一次 —— 所以用函数调用，在弹出那一刻现取。
	slot.mouse_entered.connect(func() -> void: _show_equip_tip(slot, slot_type))
	slot.mouse_exited.connect(TooltipManager.hide_tip)
	slot.focus_entered.connect(func() -> void: _show_equip_tip(slot, slot_type))
	slot.focus_exited.connect(_on_slot_focus_exited.bind(slot))
	return slot


## 按当前展示角色刷新 8 个装备栏（换人 / 穿 / 脱都走这里），并重建 _equip_slots 焦点环。
func _refresh_equip_slots() -> void:
	_equip_slots.clear()
	for container in [left_slots, right_slots]:
		if container == null:
			continue
		for child in container.get_children():
			var slot := child as Button
			if slot == null:
				continue
			_refresh_equip_slot(slot, int(slot.get_meta("slot_type", ItemBase.EquipType.NONE)))


## 刷新单个装备栏：空栏位清图标并 disabled、用原生 tooltip；有装备则画图标 + 稀有度描边 + 属性卡。
func _refresh_equip_slot(slot: Button, slot_type: int) -> void:
	var tag := slot.get_node_or_null("SlotTypeLabel") as Label
	var character := current_character()
	var item: ItemBase = GameRoot.equipment_in(character, slot_type)
	slot.set_meta(&"item", item)
	if tag != null:
		tag.visible = item == null

	if item == null:
		_style_empty_slot(slot)
		EquipmentSlot.update_type_label(tag, false)
		# 空栏位没有属性卡，用原生 tooltip 说明这个坑位怎么用（提到当前是谁的栏位）
		var who: String = character.name if character != null else "角色"
		slot.tooltip_text = "%s栏：把%s从背包里点一下就能给「%s」穿上" % [
			ItemBase.equip_type_name(slot_type), ItemBase.equip_type_name(slot_type), who]
		return

	# 有装备：图标 + 稀有度描边（与背包格子的配色一致）
	slot.icon = EquipmentSlot.icon_for(item.item_icon)
	slot.disabled = false
	slot.focus_mode = Control.FOCUS_ALL if _slot_focus_enabled else Control.FOCUS_NONE
	slot.tooltip_text = ""      # 有属性卡就不再设原生 tooltip，免得两个框叠一起
	EquipmentSlot.apply_quality_style(slot, item.item_tier)
	_equip_slots.append(slot)


## 悬停 / 聚焦装备栏时弹属性卡。item 必须现取（事件只连一次，换人 / 换装备后会变）。
func _show_equip_tip(slot: Control, slot_type: int) -> void:
	var item: ItemBase = GameRoot.equipment_in(current_character(), slot_type)
	if item != null:
		TooltipManager.show_for_control(slot, item)


## 当前展示的角色（团队为空时退回主角）。决定装备栏显示谁、点背包穿给谁；纯读。
func current_character() -> UnitStats:
	if _view_index >= 0 and _view_index < _party.size():
		var member: UnitStats = _party[_view_index]
		if member != null:
			return member
	return _default_character()


## 刷新形象 / 名字 / 箭头可用状态。
## 形象优先用 UnitStats.portrait（竖版全身立绘），没有就退回 icon（方头像）；不改任何游戏数据。
func _refresh_player_view() -> void:
	if player_view == null or player_fallback == null:
		return
	var stats := current_character()
	var art: Texture2D = null
	if stats != null:
		art = stats.portrait if stats.portrait != null else stats.icon
	player_view.texture = art
	player_view.visible = art != null
	player_fallback.visible = art == null
	player_fallback.text = "（团队里没有人）" if _party.is_empty() else "（未选角色）"
	if player_name != null:
		if stats != null and _party.size() > 1:
			player_name.text = "%s（%d/%d）" % [stats.name, _view_index + 1, _party.size()]
		else:
			player_name.text = stats.name if stats != null else ""
		player_name.visible = not player_name.text.is_empty()
	# 团队只有 1 个人（或没人）时没得切：箭头置灰（置灰按钮也不进焦点环）
	var switchable := _party.size() > 1
	if prev_button != null:
		prev_button.disabled = not switchable
	if next_button != null:
		next_button.disabled = not switchable


## ◀/▶ 回调：名册内前后翻（越界回卷）。副作用：改下标、播音效、刷新形象与装备栏、emit。
func _step_player(step: int) -> void:
	if _party.size() <= 1:
		return
	_view_index = wrapi(_view_index + step, 0, _party.size())
	SoundManager.play_sound(SoundManager.Sound.UI)
	_refresh_player_view()
	_refresh_equip_slots()
	TooltipManager.hide_tip()      # 换人了，上一位角色的属性卡不该留在屏幕上
	# 通知 WorldMap：让并排的角色属性面板也切到同一个人
	character_view_changed.emit(current_character())


# ── 全队头像选择器 ──

## 点形象框 → 弹出/收起全队头像选择器。
## 键盘聚焦在形象框上时，Enter / 空格 / E 同样能弹出（见 _unhandled_input）。
func _on_player_frame_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		if _picker != null and _picker.visible:
			_close_picker()
		else:
			_open_picker()
		accept_event()


## 形象框获得/失去键盘焦点：描一圈金边，让玩家看得到光标停在这儿。
func _on_player_frame_focus(focused: bool) -> void:
	if player_frame == null:
		return
	if focused:
		var style := Paper.THEME.get_stylebox(&"panel", &"PaperPortrait").duplicate() as StyleBoxFlat
		style.border_color = Paper.tone(Paper.VERMILION)
		style.set_border_width_all(3)
		player_frame.add_theme_stylebox_override("panel", style)
	else:
		player_frame.remove_theme_stylebox_override("panel")


## 造（只造一次）选择器：一个居中的面板 + 一排人像格。
## 用代码建而不是写进 .tscn，是为了让"队伍有几个人就排几个"完全跟着 _party 走。
func _ensure_picker() -> void:
	if _picker != null:
		return
	_picker = PanelContainer.new()
	_picker.name = "CharacterPicker"
	_picker.visible = false
	Paper.bind_panel(_picker, &"PanelContainer", Vector4(14, 12, 14, 12))
	_picker_grid = GridContainer.new()
	_picker_grid.name = "PickerGrid"
	_picker_grid.columns = 5
	_picker_grid.add_theme_constant_override("h_separation", 10)
	_picker_grid.add_theme_constant_override("v_separation", 10)
	_picker.add_child(_picker_grid)
	add_child(_picker)


## 打开选择器：按团队顺序铺头像，当前角色高亮。
## 位置：贴在**角色形象框正下方**，水平与形象框居中对齐（不是屏幕中央）。
func _open_picker() -> void:
	if _party.size() <= 1:
		return                       # 只有一个人，没什么可选的
	_ensure_picker()
	for child in _picker_grid.get_children():
		_picker_grid.remove_child(child)
		child.queue_free()
	var current := current_character()
	var focus_index := _view_index if _view_index >= 0 and _view_index < _party.size() else 0
	for i in _party.size():
		var slot := _make_picker_slot(i, _party[i], _party[i] == current)
		_picker_grid.add_child(slot)
		if i == focus_index:
			_picker_focus_target = slot
	_picker.reset_size()
	_place_picker_below_frame()
	_link_picker_focus()
	# 选择器开着时：焦点锁在人像格子里，方向键不会跑到背包方格上
	set_slot_focus_enabled(false)
	_picker.show()
	# grab_focus 对隐藏控件无效，必须 show() 之后再抓
	if _picker_focus_target != null and is_instance_valid(_picker_focus_target):
		_picker_focus_target.grab_focus()
	TooltipManager.hide_tip()


## 把选择器摆到角色形象框正下方：水平与形象框居中，下方空间不够就翻到形象框上方。
## 最后再夹进窗口，避免贴边时被切掉。
func _place_picker_below_frame() -> void:
	var view := get_viewport_rect().size
	var gap := 8.0
	if player_frame == null:
		_picker.global_position = ((view - _picker.size) * 0.5).floor()
		return
	var frame_rect := player_frame.get_global_rect()
	var x := frame_rect.position.x + (frame_rect.size.x - _picker.size.x) * 0.5
	var y := frame_rect.end.y + gap
	# 下方放不下就翻到形象框上方
	if y + _picker.size.y > view.y - gap:
		y = frame_rect.position.y - _picker.size.y - gap
	x = clampf(x, gap, maxf(gap, view.x - _picker.size.x - gap))
	y = clampf(y, gap, maxf(gap, view.y - _picker.size.y - gap))
	_picker.global_position = Vector2(x, y).floor()


## 把选择器里所有格子连成左右闭环、上下指回自己：
## 团队最多 5 人刚好一行，所以左右循环就够，上下不往外跳。
func _link_picker_focus() -> void:
	var slots: Array[Button] = []
	for child in _picker_grid.get_children():
		if child is Button:
			slots.append(child as Button)
	var n := slots.size()
	if n == 0:
		return
	for i in n:
		var slot := slots[i]
		slot.focus_neighbor_left = slot.get_path_to(slots[(i - 1 + n) % n])
		slot.focus_neighbor_right = slot.get_path_to(slots[(i + 1) % n])
		slot.focus_neighbor_top = slot.get_path_to(slot)
		slot.focus_neighbor_bottom = slot.get_path_to(slot)


## 一格人像：头像 + 名字，当前角色描金边。点击切过去。
func _make_picker_slot(index: int, stats: UnitStats, is_current: bool) -> Button:
	var button := Button.new()
	button.name = "PickerSlot_%d" % index
	button.custom_minimum_size = Vector2(PICKER_SLOT_SIZE, PICKER_SLOT_SIZE + 24.0)
	button.toggle_mode = false
	button.focus_mode = Control.FOCUS_ALL
	button.tooltip_text = stats.name
	button.add_theme_stylebox_override("normal",
			_equip_slot_style(PICKER_BG, PICKER_BORDER, 2 if is_current else 1))
	button.add_theme_stylebox_override("hover", _equip_slot_style(PICKER_BG_HOVER, PICKER_BORDER_HOVER, 2))
	button.add_theme_stylebox_override("pressed", _equip_slot_style(PICKER_BG_HOVER, PICKER_BORDER_HOVER, 2))
	button.add_theme_stylebox_override("focus", _equip_slot_style(PICKER_BG_HOVER, PICKER_BORDER_HOVER, 2))
	button.pressed.connect(_pick_character.bind(index))

	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.texture = stats.portrait if stats.portrait != null else stats.icon
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 6
	icon.offset_top = 6
	icon.offset_right = -6
	icon.offset_bottom = -24
	button.add_child(icon)

	var label := Label.new()
	label.name = "Name"
	label.text = stats.name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color",
			PICKER_BORDER_HOVER if is_current else PICKER_TEXT)
	label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -22
	label.offset_bottom = -2
	button.add_child(label)
	return button


## 选了某个人像：切过去、收起选择器、通知 WorldMap 让属性面板跟上。
func _pick_character(index: int) -> void:
	_close_picker()
	if index < 0 or index >= _party.size() or index == _view_index:
		_focus_player_frame()
		return
	_view_index = index
	SoundManager.play_sound(SoundManager.Sound.UI)
	_refresh_player_view()
	_refresh_equip_slots()
	TooltipManager.hide_tip()
	character_view_changed.emit(current_character())
	# ⚠ 必须最后再抓一次焦点：_refresh_equip_slots() 会重建装备栏，
	#   刚被销毁的节点上挂着焦点，重建后焦点就悬空了（表现就是"切换后失焦"）。
	_focus_player_frame()


## 把键盘焦点放回角色形象框 —— 选择器关掉之后光标应该回到这里，
## 按 Enter 可以再次弹出选择器，而不是掉到不知道哪儿去。
func _focus_player_frame() -> void:
	if player_frame != null and is_instance_valid(player_frame) and player_frame.is_visible_in_tree():
		player_frame.grab_focus()


func _close_picker() -> void:
	if _picker != null:
		_picker.hide()
	# 选择器关了，背包方格恢复可聚焦（键盘还能继续挑装备）
	set_slot_focus_enabled(true)
	# 光标回到角色形象框：不管是通过选中角色还是 Esc 退出，都不该失焦
	_focus_player_frame()


## 当前主角在名册里的下标；不在名册时返回 0（展示第一个人）。
func _index_of_leader() -> int:
	var index := _index_of(_default_character())
	return maxi(0, index)


## 角色在名册里的下标；引用相同或 resource_path 相同都算同一人，找不到返回 -1。
func _index_of(character: UnitStats) -> int:
	if character == null:
		return -1
	for i in _party.size():
		var member: UnitStats = _party[i]
		if member == character:
			return i
		# 资源可能被复制过（战斗里就是 duplicate 后再用的），所以再比一次路径
		if member != null and not member.resource_path.is_empty() \
				and member.resource_path == character.resource_path:
			return i
	return -1


# ── 窗口位置与尺寸（右下角，按视口自适应）──

## 摆到右下角并按内容算尺寸；视口不够高时先砍可见行数，避免标题被顶出屏幕。
## 副作用：改 scroll.custom_minimum_size.y 与 Panel 的 anchor/offset。
func _apply_window_geometry() -> void:
	var panel := get_node_or_null(^"Panel") as Panel
	if panel == null or scroll == null:
		return
	var view := get_viewport_rect().size
	# ① 先决定背包能显示几行：除了滚动区，其它部分（标题/角色区/信息行/边距）是固定高度
	var grid_chrome := grid_padding.get_combined_minimum_size().y - scroll.get_combined_minimum_size().y
	var fixed := TITLE_ROW_HEIGHT + PLAYER_ROW_HEIGHT + INFO_ROW_HEIGHT \
			+ SHORTCUT_HEIGHT + grid_chrome + VBOX_SEPARATION * 4.0 + WINDOW_PADDING_V * 2.0 + WINDOW_MARGIN * 2.0
	var row_height := SLOT_SIZE + GRID_SEPARATION
	var rows_budget := int(floor((view.y - fixed + GRID_SEPARATION) / row_height))
	var rows := clampi(rows_budget, 1, VISIBLE_ROWS)
	scroll.custom_minimum_size.y = rows * SLOT_SIZE + (rows - 1) * GRID_SEPARATION
	# ② 再按"最终内容"算窗口尺寸（宽 = 背包那 8 列 vs 角色区那一行，取大的那个）
	var bag_width := GRID_COLUMNS * SLOT_SIZE + (GRID_COLUMNS - 1) * GRID_SEPARATION + SCROLLBAR_ALLOWANCE
	# 角色区那一行：左 3 格 + ◀ + 形象 + ▶ + 右 3 格，中间 4 道间距（装备栏用 EQUIP_SLOT_SIZE）
	var row_width := EQUIP_SLOT_SIZE * 2.0 + PLAYER_FRAME_WIDTH + ARROW_WIDTH * 2.0 \
			+ PLAYER_ROW_SEPARATION * 4.0
	var panel_size := Vector2(
			maxf(bag_width, row_width) + WINDOW_PADDING * 2.0,
			fixed - WINDOW_MARGIN * 2.0 + scroll.custom_minimum_size.y)
	# ③ 锚到右下角：锚点全设 1，offset 用负值往左上"长"
	panel.anchor_left = 1.0
	panel.anchor_top = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = -(panel_size.x + WINDOW_MARGIN)
	panel.offset_right = -WINDOW_MARGIN
	panel.offset_top = -(panel_size.y + WINDOW_MARGIN)
	panel.offset_bottom = -WINDOW_MARGIN
	# ④ 背包方格比窗口窄时居中（角色区那一行通常在宽度上更宽，所以格子别贴左边）
	if scroll.size_flags_horizontal != Control.SIZE_SHRINK_CENTER:
		scroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER


func _style_grid_frame() -> void:
	%GridFrame.add_theme_stylebox_override("panel", EquipmentSlot.grid_frame())


# ── 格子 ──

## 当前窗口高度（像素），给并排的 StatsPanel 对齐用；未算过几何时返回 0。
func panel_height() -> float:
	var node := get_node_or_null(^"Panel") as Panel
	return node.size.y if node != null else 0.0


## 重算窗口尺寸并返回高度，不显示背包。属性面板单开时也能量到"背包该有的高度"。
func refresh_panel_height() -> float:
	_apply_window_geometry()
	return panel_height()


## 拿（必要时补）滚动层并配置：一屏 VISIBLE_ROWS 行、禁横向滚动、跟随焦点。
## %Scroll 缺失时就地 new 一个并 push_warning；创建与配置放同一处，兜底出来的也不会漏配。
func _ensure_scroll() -> void:
	scroll = get_node_or_null(^"%Scroll") as ScrollContainer
	if scroll == null:
		push_warning("BagPanel：场景里找不到 %Scroll —— 已在运行时临时补一个滚动层（功能可用，但请重新打开 "
				+ "scenes/ui/bag_panel/bag_panel.tscn：编辑器里的旧副本会覆盖磁盘文件）")
		var parent := grid.get_parent()
		var index := grid.get_index()
		scroll = ScrollContainer.new()
		scroll.name = "Scroll"
		parent.add_child(scroll)
		parent.move_child(scroll, index)
		grid.reparent(scroll)
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# 高度由 _apply_window_geometry() 按行数算，这里先给个 1 行的最小值免得首帧是 0
	scroll.custom_minimum_size.y = SLOT_SIZE


func _make_slot() -> Button:
	var slot := Button.new()
	slot.name = "Slot"
	slot.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
	slot.expand_icon = true
	slot.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	slot.mouse_entered.connect(_show_grid_tip.bind(slot))
	slot.mouse_exited.connect(TooltipManager.hide_tip)
	slot.focus_entered.connect(_show_grid_tip.bind(slot))
	slot.focus_exited.connect(_on_slot_focus_exited.bind(slot))
	slot.pressed.connect(_on_slot_pressed.bind(slot))
	return slot


func _refresh_grid_slot(slot: Button, item: ItemBase, bag_index: int) -> void:
	var previous := _slot_item(slot)
	slot.set_meta(&"item", item)
	slot.set_meta(&"bag_index", bag_index)
	if item == null:
		_style_empty_slot(slot)
	else:
		slot.icon = EquipmentSlot.icon_for(item.item_icon)
		slot.disabled = false
		slot.focus_mode = Control.FOCUS_ALL if _slot_focus_enabled else Control.FOCUS_NONE
		EquipmentSlot.apply_quality_style(slot, item.item_tier)
		_slots.append(slot)
	if slot.has_focus() and previous != item:
		_show_grid_tip(slot)


## 刚穿戴、脱下或卖掉物品时，空格保留焦点，移开后恢复为普通空位。
func _style_empty_slot(slot: Button) -> void:
	slot.icon = null
	var focused := slot.has_focus() and _slot_focus_enabled
	var empty := EquipmentSlot.style(Paper.PALE_EDGE, Paper.INSET)
	slot.add_theme_stylebox_override(&"disabled", empty)
	if focused:
		for state in [&"normal", &"hover", &"pressed", &"hover_pressed"]:
			slot.add_theme_stylebox_override(state, empty)
		slot.add_theme_stylebox_override(&"focus", EquipmentSlot.outline(Paper.VERMILION))
	else:
		slot.disabled = true
		slot.focus_mode = Control.FOCUS_NONE


func _slot_item(slot: Button) -> ItemBase:
	return slot.get_meta(&"item") as ItemBase if slot.has_meta(&"item") else null


func _show_grid_tip(slot: Button) -> void:
	TooltipManager.show_for_control(slot, _slot_item(slot))


func _on_slot_focus_exited(slot: Button) -> void:
	TooltipManager.hide_tip()
	if not slot.has_meta(&"item"):
		slot.disabled = true
		slot.focus_mode = Control.FOCUS_NONE


func _on_slot_pressed(slot: Button) -> void:
	var item := _slot_item(slot)
	if item == null or not _slot_focus_enabled:
		return
	slot.grab_focus()
	SoundManager.play_sound(SoundManager.Sound.UI)
	item_activated.emit(item, int(slot.get_meta(&"bag_index")))


## 头像选择器方格样式（可选描边宽度，用来把"当前角色"框加粗）。
func _equip_slot_style(bg: Color, border: Color, width := 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Paper.tone(bg)
	style.border_color = Paper.tone(border)
	style.set_border_width_all(width)
	style.set_corner_radius_all(10)
	return style


func _emit_close() -> void:
	close_requested.emit()


## W A S D 在方格上移动焦点（方向键交给 Godot 的几何导航）。
## 实现在 Global.grid_nav()，与商人货架共用；WorldMap 的线性焦点环在方格上会斜着走。
## 选择器开着时先处理 Esc（只收选择器）；形象框聚焦时 Enter/空格/E 弹选择器。
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if _picker != null and _picker.visible and event.is_action_pressed("ui_cancel"):
		_close_picker()
		get_viewport().set_input_as_handled()
		return
	# 焦点在形象框上：交互键 = 打开选择器
	if player_frame != null and player_frame.has_focus() and Global.is_interact_event(event):
		_open_picker()
		get_viewport().set_input_as_handled()
		return
	if Global.is_interact_event(event):
		var focused := get_viewport().gui_get_focus_owner()
		if focused == equipment_type_filter and not equipment_type_filter.disabled:
			equipment_type_filter.show_popup()
			get_viewport().set_input_as_handled()
			return
		if focused in [all_filter_button, sort_button] and Global.activate_focused(self):
			get_viewport().set_input_as_handled()
			return
	Global.grid_nav(event, self)

## 团队里默认展示的人：队长（上阵第一位）由 WorldMap 决定，背包这里拿不到上阵名单，
## 所以退回"团队第一位"；团队为空时再退回开局主角。
func _default_character() -> UnitStats:
	if not _party.is_empty() and _party[0] != null:
		return _party[0]
	return Global.main_player_selected


# ── 弹窗消息（和地图提示 / 团队面板 / 商人面板共用 UiToast 那一套）──

## 推一条提示；HOLD 秒后淡出释放。可以分多条（用换行分隔）。
func show_message(text: String) -> void:
	if toast_stack == null:
		return
	if text.strip_edges().is_empty():
		return
	for line in text.split("\n"):
		var one := line.strip_edges()
		if not one.is_empty():
			_add_toast_line(one)


func _add_toast_line(text: String) -> void:
	var box := UiToast.make_box(text)
	toast_stack.add_child(box)
	_layout_toast_stack()
	await get_tree().create_timer(UiToast.HOLD).timeout
	if not is_instance_valid(box):
		return
	var tween := create_tween()
	tween.tween_property(box, "modulate:a", 0.0, UiToast.FADE)
	await tween.finished
	if is_instance_valid(box):
		box.queue_free()
		_layout_toast_stack.call_deferred()


## 屏幕中央、整体上移 150px —— 和其他三处提示同一个落点。
func _layout_toast_stack() -> void:
	if toast_stack == null:
		return
	toast_stack.offset_left = -UiToast.WIDTH * 0.5
	toast_stack.offset_right = UiToast.WIDTH * 0.5
	toast_stack.offset_top = -TOAST_RISE
	toast_stack.offset_bottom = toast_stack.get_combined_minimum_size().y - TOAST_RISE


## 清掉还在的提示（关面板时调）。
func clear_message() -> void:
	if toast_stack == null:
		return
	for child in toast_stack.get_children():
		child.queue_free()
	_layout_toast_stack.call_deferred()
