# WorldMap —— 可探索的世界地图屏幕：一张地图 = 一个"关卡外景"（scenes/world/world_map.tscn 的根脚本）。
# 职责：按 MapData 摆出地图/玩家/NPC；每帧驱动走动与最近 NPC 判定；NPC 对话面板与传送/招募/拜师按钮；
#       把界面动作翻译成 signal 交给 GameRoot。
# 约定：本节点是 Node2D 不是 Control，UI 全在子 CanvasLayer(UI) 下；setup() 先于 add_child，只存数据，
#       碰 @onready 变量会拿到 null，真正的搭建都在 _ready()。
# 坐标：MapSprite.centered = false，原点在图片左上角，world = normalized * _map_size（图片尺寸 × map_scale）。
# 坑：运行时 add_child 的 NPC/按钮 owner 为 null，只能自己 queue_free；对话面板按钮每次打开都新建。

class_name WorldMap
extends Node2D

const HeldWeaponFx := preload("res://scenes/characters/held_weapon_fx.gd")
const Paper := preload("res://styles/paper_ui.gd")

## 可探索的地图：底图等比放大成世界，玩家自由走动、相机跟随，与 NPC 对话后传送。
## 传送双向：哪张图能去哪张由各图 NPC 的 destinations 决定；从 A 到 B 会优先出现在 B 里"指回 A"的 NPC 旁。
## 扩展点：战斗遇敌改挂 NPC、走路动画换 AnimatedSprite2D、碰撞加 TileMapLayer + CharacterBody2D、
##   面板加商店/任务/选项分支。

# ── 对外信号（本文件唯一的输出口，全部由 GameRoot 订阅）──
## 请求进入战斗，并标记本次是否由自动巡逻移动触发。
signal battle_requested(from_patrol: bool)

## 试炼 NPC 选择一档固定阵容后请求开战。
signal trial_requested(stage: TrialStage)
## 暗雷遭遇：走**动**累计这么多秒后掷一次骰子（每次触发后重新掷一个 interval ± jitter 的值）。
## 调小 = 更频繁；现在是 2.2 秒。
@export var encounter_interval := 2.2
## 间隔抖动（秒）。2.2 ± 1.0 → 每次 1.2~3.2 秒之间随机。
@export var encounter_jitter := 1.0
## 掷骰命中率（0~1）。命中即进入战斗，命中后计时清零。
## 0.85 = 走几秒基本必打。
@export var encounter_chance := 0.85
## 进图后这么多秒内不判定，防止一落地就被打。
@export var encounter_grace := 1.2
## 停下多少秒内**保留**遇怪进度；超过才开始清空。
const STOP_KEEP := 3.0

## 自动巡逻：G 键开关。开启后队伍自己在野外乱走，靠现有的暗雷遇怪触发战斗。
## 左下角消息栏最多保留几条（可以往上滚）。
@export var msg_log_max := 300
## 每条消息在消息栏里停留多少秒（0 = 永不消失）。
@export var msg_log_hold := 12.0

@export var patrol_enabled_by_default := false
## 巡逻时每隔这么多秒换一次方向（再叠加 ±0.6 抖动）。
## 巡逻半径（像素）：以出生点为中心，超出就往回走，不会满地图乱跑。
@export var patrol_radius := 260.0
## 巡逻时每隔这么多秒换一次方向（再叠加 ±0.6 抖动）。
@export var patrol_turn_min := 1.0
@export var patrol_turn_max := 2.6


## 玩家在 NPC 面板里选了目的地。参数是目标地图 id（MapData.id）。
signal travel_requested(map_id: String)

## 玩家点了某个队友的「加入」。参数 stats：要招募的 UnitStats（资源，不是节点）。
## ⚠ 只请求，本文件不改队伍；GameRoot 判定后回调 notify_party_changed() 刷新面板。
signal recruit_requested(stats: UnitStats)

## 玩家点了「移出队伍」。参数 stats：要移出的 UnitStats。只请求，由 GameRoot 移除后回调刷新。
signal party_remove_requested(stats: UnitStats)

## 玩家点了「上阵」。参数 stats：要上阵的 UnitStats。只请求，GameRoot 判规则后回调刷新。
signal party_deploy_requested(stats: UnitStats)

## 玩家点了「下阵」。参数 stats：要下阵的 UnitStats。至少要留 1 人上阵。
signal party_undeploy_requested(stats: UnitStats)

## 玩家点了「设为队长」：把某个已上阵的成员挪到上阵名单第一位（队长 = 第一位）。
signal party_lead_requested(stats: UnitStats)

## 商人面板里点了「购买」。参数 item：要买的道具。只请求，GameRoot 判定后回调 notify_shop_changed()。
signal item_buy_requested(item: ItemBase)
## 交易时确认要卖背包里的东西。参数 item：要卖的道具。只请求，成功后回调 notify_shop_changed()。
signal item_sell_requested(item: ItemBase, bag_index: int)
## 没开商人时点了背包里的装备：穿到当前展示的角色身上。
## 参数 character：背包当前展示的成员；item：道具。只请求，成功后回调 notify_bag_changed()。
signal equip_requested(character: UnitStats, item: ItemBase, bag_index: int)
## 点了某角色已穿上的装备栏：脱下来放回背包。参数 slot_type：ItemBase.EquipType 成员值。
## 只请求，由 GameRoot.unequip_slot() 判定（角色为空/栏位空/背包满会拒绝）。
signal unequip_requested(character: UnitStats, slot_type: int)

## 拜师面板里点了某个队员。参数 character：该队员；sect_id：Global.SECTS 的键。
## 只请求，由 GameRoot.can_join_sect() 判定种族/已有门派，成功后回调 notify_sect_changed()。
signal sect_join_requested(character: UnitStats, sect_id: String)

## 玩家点了「返回主菜单」。GameRoot 收到后调 show_title()。
signal back_to_title_requested

# ── 常量 ──
## NPC 场景。preload：加载时解析，之后每次 _add_npc() 只 instantiate()。
## 统一的弹窗消息外观/时长（和团体面板提示共用一套）。
const UiToast := preload("res://scenes/shared/ui_toast.gd")

const NPC_SCENE := preload("res://scenes/world/world_npc.tscn")
## 传送光圈的脚本（纯代码绘制，没有 .tscn）。
const PORTAL_SCRIPT := preload("res://scenes/world/world_portal.gd")
## 操作菜单（Esc 唤出）。见 scenes/ui/pause_menu/。
const PAUSE_MENU_SCENE := preload("res://scenes/ui/pause_menu/pause_menu.tscn")
const AUTO_CAST_PANEL := preload("res://scenes/ui/pause_menu/auto_cast_panel.tscn")
const MSG_LOG_SCRIPT := preload("res://scenes/shared/msg_log.gd")
## 队伍管理二级页（操作菜单 →「队伍管理」）。见 scenes/ui/party_panel/。
const PARTY_PANEL_SCENE := preload("res://scenes/ui/party_panel/party_panel.tscn")
const PARTY_LINEUP_SCENE := preload("res://scenes/ui/party_panel/party_lineup.tscn")
## 商人面板（NPC 交互类型 SELL_WEAPONS，按 E 直接打开）。见 scenes/ui/merchant_panel/。
const MERCHANT_PANEL_SCENE := preload("res://scenes/ui/merchant_panel/merchant_panel.tscn")
## 背包（操作菜单的「背包」或地图上按 B）。见 scenes/ui/bag_panel/。
const BAG_PANEL_SCENE := preload("res://scenes/ui/bag_panel/bag_panel.tscn")
## 角色属性面板（操作菜单的「角色属性」或地图上按 C）。见 scenes/ui/stats_panel/。
const STATS_PANEL_SCENE := preload("res://scenes/ui/stats_panel/stats_panel.tscn")
const QUEST_PANEL_SCENE := preload("res://scenes/ui/quest_panel/quest_panel.tscn")
const MAP_PANEL_KEYS := {
	KEY_K: &"skills",
	KEY_T: &"party",
	KEY_Q: &"quests",
	KEY_Z: &"auto_cast",
}
## 拍地图截图（战斗背景）时最多等多少帧 frame_post_draw；headless / 最小化时渲染不推进，超时就放弃。
const PHOTO_WAIT_FRAMES := 20
## 对话卷轴锚定屏幕底边，选项内容太多时在面板内滚动。
const PANEL_MIN_HEIGHT := 240.0
const PANEL_BOTTOM_MARGIN := 24.0
const PANEL_OPTION_HEIGHT := 38.0
const PANEL_OPTION_FONT := 20

## 没有蒙层的地图保留画布边缘留白。有蒙层时以蒙层为边界。
const EDGE_MARGIN := 60.0
## 直行受阻时，在蒙层上寻找可以绕过小拐角的最近落脚点。
const WALK_CORNER_REACH := 12

# ── 跟随队伍的数值（只影响观感，不影响任何玩法数据）──
## 地图上角色（玩家 + 跟随队友）的**显示高度**（像素），与贴图分辨率无关。
## 立绘可能是 150px 的老头像，也可能是 320px 的新立绘；都按 tex_h 反推缩放，
## 保证屏幕上一样大 —— 提高素材分辨率只提升清晰度，不改地图布局。
func _unit_height() -> float:
	return _map.unit_height if _map != null and _map.unit_height > 0.0 else MapData.DEFAULT_UNIT_HEIGHT

## 立绘内容在贴图里距**底边**的留白比例（实测：动画帧 20/480=4.2%，静态头像 13/320=4.1%）。
## 脚底锚定要用它算 offset —— 直接把半高当偏移会让角色"陷进"地面前 8px。
const SPRITE_FEET_MARGIN := 0.042

# ── 姓名版（名字 + 血条 + 蓝条）──
# 配色：我方绿、NPC 金、可交互红（NPC 的红在 world_npc.gd 里切）。
const NAME_COLOR_ALLY := Color(0.45, 1.0, 0.55)

# 版式按"渲染像素"排布：_make_name_plate() 会插一个 scale = 1/父缩放 的中间节点，
# 让版式不受角色节点缩放影响（目前父节点都是 1.0，等于直出）。
# 标签按本图角色的实际显示高度定位，下沿在头顶上方 4 像素。
const NAME_PLATE_HEIGHT := 30.0     # 名字标签高度

## 队长每移动这么远，往轨迹里记一个点（像素）。越小越平滑，但轨迹数组涨得越快。
const TRAIL_SPACING := 2.0
## 轨迹最多保留多少个点（400 × 2px = 800px 的历史路径，够 4 个跟随者排在后面）。
const TRAIL_MAX := 400
## 每个跟随者落后多少个轨迹点（32 × 2px = 64px 一个人；3D 头像比原来的像素小人宽，间隔要放大）。
const TRAIL_STEP := 32
## 跟随者的"追上去"速度：每帧按 1 - exp(-speed × delta) 插值，越大跟得越紧（不至于瞬移）。
const COMPANION_FOLLOW_SPEED := 12.0

# ── 数值（可在检视面板里逐张地图微调，也可在专用子场景里覆盖）──
## 基础移动速度（像素/秒，世界坐标）。300 ≈ 2560 宽的地图 8.5 秒横穿。
## 清晰度相关：屏幕上一个贴图像素的放大倍数 = window/stretch/scale(0.8) × map_scale，
## 目前 0.8×1.25 = 1.0 = 1:1 不糊（桃花村那张小图是 1.5 → 1.2 倍，略软）。
@export var move_speed := 300.0
## 按住 dash 时的速度倍率（1.9 ≈ 722 px/s，够快但仍能看清沿途）。
@export var dash_multiplier := 1.9
## 交互判定半径（像素，世界坐标）。150 ≈ 3 个角色宽度，不用精确站到 NPC 身上。
@export var interact_radius := 150.0
## 战斗结算文案停留多久（秒）后开始淡出。默认 3.0：足够读完一行"战斗胜利 + 金币"。
@export var result_toast_time := 3.0
## 普通「一行弹窗」停留时间（秒）：扫一眼就走，不打断操作。
const TOAST_TIME := UiToast.HOLD
## 弹窗条的宽度上限（像素）。底板按内容收缩，超过这个宽度才换行。
const TOAST_WIDTH := 720.0
## 弹窗淡出动画时长（秒）。
## 弹窗整体上移的距离（像素）：屏幕正中会挡住角色，抬高一点更像"提示"而不是"对话框"。
const TOAST_RISE := 150.0
## 弹窗文字色：暖金，不刺眼。
## ⚠ 别直接调低文字 alpha —— 花纹地图上会糊掉，要"更淡"请调底板 alpha，文字靠黑色描边兜住。
## 弹窗文字描边（保证底板变透之后仍然清晰）。

# ── 运行时状态（换图 = 换节点，全部重新来）──
## 本屏幕要渲染的那张地图的配置。由 setup() 注入；_ready() 里若为 null 会直接 return。
var _map: MapData
## 团队大名单。本文件只展示/传递，不复制不修改；真正的副本化在 GameRoot._make_player_team()。
var _party: Array[UnitStats] = []
## 上阵名单（最多 5 人），GameRoot 在 add_child 之前用 `world.deployed = ...` 注入（引用语义，就地增删可见）。
## 本文件只读它来画「上阵/下阵」按钮的状态，从不修改。
var deployed: Array[UnitStats] = []
var auto_cast_plan: Dictionary = {}

# ── 队伍立绘：队长名字 + 上阵队友跟随（见 _setup_party_visuals / _rebuild_companions）──
## 队长头顶的名字 Label（运行时加到 Player 下面，跟着一起走）。
var _leader_name_label: Label = null
## 场上每个上阵队友的跟随小人（Node2D：Shadow + Sprite2D + 名字 Label）。
var _companions: Array[Node2D] = []
## 队长的面包屑轨迹：索引 0 = 最新。跟随者按固定间隔取点，于是自然排成一列而不是叠在一起。
var _trail: Array[Vector2] = []
## 每个跟随者连续多少秒没挪动（用于判定"卡住"并落回轨迹点）。
var _companion_stuck: Array[float] = []
## 上一个记录进轨迹的位置（避免原地抖动也一直塞点）。
var _last_trail_pos := Vector2.INF
## 顶部要飘的结算文案（例如"战斗胜利！获得 40 金币"）。空字符串 = 不显示。
var _result := ""
## "我是从哪张图走过来的"（地图 id）。用来决定在目标图里出生在哪个 NPC 旁边，双向传送不迷路。
var _from_map_id := ""
## map_id → 地图显示名 的字典，由 GameRoot 传入，用于把目的地 id 翻译成按钮上的中文。
var _map_names: Dictionary = {}

## GameRoot 可在 add_child 之前设：非 INF 时优先当出生点（归一化），实现"打完战斗回到原地"。
## ⚠ Vector2.INF 是"没设过"的哨兵，必须在 add_child 前赋值（_ready() 会立刻读它）。
var spawn_override := Vector2.INF
## 打完战斗回图时，优先恢复队员脚点和队长走过的路线。
var formation_override: Dictionary = {}

## 世界像素尺寸 = 图片尺寸 × map_scale，所有像素换算的唯一依据。ZERO = 没配图，_process 直接跳过。
var _map_size := Vector2.ZERO
## 可行走掩膜的像素图（从 MapData.walk_mask 取，缓存下来避免每帧 get_image）。
## 白(255) 可走、黑(0) 阻挡；null = 整张图都能走。
var _walk_image: Image = null
## 本次生成的 NPC 节点列表（运行时 add_child 进来的，owner 为 null）。
var _npcs: Array[WorldNPC] = []
## capture_map_photo() 等 frame_post_draw 用的标志（一次性信号回调置 true）。
var _photo_drawn := false
## 本图的地面传送光圈节点。
var _portals: Array[WorldPortal] = []
## 刚抵达后的冷却（秒）：防止一落地就被脚下的光圈弹走。
var _portal_cooldown := 0.0
## 暗雷计时（秒，仅在走动时累加）与宽限期剩余。
# ── 自动巡逻状态 ──
## 是否处于自动巡逻中。
var _patrol_on := false
## 当前巡逻方向（单位向量）；ZERO = 本帧不走。
var _patrol_dir := Vector2.ZERO
## 距离下次换方向还有几秒。
var _patrol_turn_left := 0.0
## 巡逻中心（开启巡逻那一刻的位置）。
var _patrol_anchor := Vector2.ZERO
## 锚点是否已经记录（开启巡逻后延迟一帧记）。
var _patrol_anchor_valid := false
## 连续走不动的累计时间（超过阈值就换方向脱困）。
var _patrol_stuck := 0.0
## 顶部居中的「开始巡逻 / 停止巡逻」按钮。
var _patrol_toggle: Button = null

## 左下角常驻消息栏（共用组件）。
var _msg_log: MsgLog = null


## 已经站住不动多少秒（> STOP_KEEP 才开始清空遇怪进度）。
var _stop_idle := 0.0
var _encounter_timer := 0.0
## 本轮要累计到多少秒（每次触发后重新掷）。
var _encounter_target := 5.0
var _encounter_grace_left := 0.0
## 本帧玩家是否在移动（_move_player 里写，_update_encounter 里读）。
var _is_moving := false
var _moving_by_patrol := false
## 当前高亮的 NPC（离玩家最近且进入 interact_radius 的那个），没有则为 null。
var _nearest: WorldNPC = null
## 对话/传送面板是否打开。为 true 时 _process 不处理走动，避免"一边看对话一边飘走"。
var _panel_open := false

## 当前打开着面板的那个 NPC（null = 面板没开）。重建按钮区要靠它区分类型；关闭面板时置 null。
var _panel_npc: WorldNPC = null

## 各浮层开关。与 _panel_open 一起构成 _ui_open()：任一为 true 就冻住走动、输入走 UI 分支。
var _menu_open := false
## 分开存是为了 _unhandled_input 里按优先级分支（交易 > 属性 > 背包 > 队伍 > 菜单 > NPC 面板）。
var _party_open := false
var _shop_open := false
var _bag_open := false
## 角色属性面板开着吗（和背包一样是"普通二级页"，不跟商人交易共存）。
var _stats_open := false

## 这次背包是从操作菜单进来的吗（决定关背包时是回游戏还是退回菜单）。见 _open_bag/_close_bag。
var _bag_from_menu := false
## 背包是"商人交易"顺手打开的吗。true 时关交易会把背包一起收掉（见 _close_merchant）。
var _bag_with_shop := false

## 这次属性面板是从操作菜单进来的吗（关掉时退回菜单，语义同 _bag_from_menu）。
var _stats_from_menu := false
## 团队和自动施法共用同一返回路径，来源可能是操作菜单或地图入口。
var _subpanel_from_menu := false
var _party_from_lineup := false

## 当前商人的配置（开面板时记下，买完重建货架要用）。null = 商人面板没开。
## 商人**不走** NPC 对话面板，所以 _panel_npc 对商人一直是 null，得单独记。
var _merchant_data: MapNPC

## 当前浮层的焦点环（按视觉顺序）。W/S 用它循环；打开浮层/重建列表时填，关掉时清空。
var _focus_ring: Array[Control] = []

## UI 浮层节点（运行时实例化，见 _setup_overlays）。
var _pause_menu: PauseMenu
var _auto_cast_panel
var _party_panel: PartyPanel
var _party_lineup
var _merchant_panel: MerchantPanel
var _bag_panel: BagPanel
var _stats_panel: StatsPanel
var _quest_panel

# ── 场景节点引用（% = unique_name_in_owner）──
# @onready 变量在 _ready() 前一刻才赋值，所以 setup() 里读它们是 null。
## 地图底图。texture / scale / centered 都在 _ready() 里按 MapData 设置。
@onready var map_sprite: Sprite2D = %MapSprite
## 玩家容器节点（本文件直接改它的 position，不用 CharacterBody2D）。
@onready var player: Node2D = %Player
## 玩家贴图。有角色 icon 时显示它，没有时隐藏并显示下面的色块兜底。
@onready var player_sprite: Sprite2D = %PlayerSprite
## 玩家占位色块（Polygon2D）。仅在角色没配 icon 时可见。
@onready var player_fallback: Polygon2D = %PlayerFallback
## 队长的 8 方位帧动画控制器（只有配了 UnitStats.anim_dir 的角色才有，否则为 null）。
var _player_anim: CharAnim2D = null
## 当前队长的角色键（换队长时用它判断要不要重建地图立绘）。
var _leader_key := ""
## 相机。它是 Player 的**子节点**，所以只要玩家移动，相机天然跟随（省掉每帧同步）。
@onready var camera: Camera2D = %Camera
## 左上角地图名标签。
@onready var map_name_label: Label = %MapNameLabel
## 屏幕中央的「一行弹窗」栈（VBox）：结果提示、拜师/招募回执都往这里加。
@onready var toast_stack: VBoxContainer = %ToastStack
## 中央的 NPC 对话/传送面板（Panel）。默认隐藏。
@onready var panel: Panel = %TravelPanel
## UI 层（CanvasLayer）。操作菜单等浮层运行时挂到这里（见 _setup_overlays），不随相机移动、不参与 y_sort。
@onready var ui_layer: CanvasLayer = $UI
@onready var map_shortcuts = %MapShortcuts
@onready var quest_tracker: Label = %QuestTracker
## 右上角的伤害统计面板（和战斗里那块是同一个场景，数据都读 Global）。
## 它不在 _setup_overlays() 里创建，而是 world_map.tscn 直接摆好的常驻 HUD。
@onready var battle_stats: BattleStatsPanel = $UI/BattleStats
@onready var panel_name: Label = %PanelName
@onready var panel_dialogue: Label = %PanelDialogue
@onready var panel_content: HBoxContainer = %PanelContent
@onready var panel_portrait: Control = %PanelPortrait
@onready var portrait_art: TextureRect = %PortraitArt
## 面板里动态生成传送按钮的竖排容器（每次打开都会清空重建）。
@onready var panel_buttons: VBoxContainer = %PanelButtons
## 面板右下角的「再想想」按钮，等价于按 Esc 关闭。
@onready var close_button: Button = %CloseButton

## 只存数据，搭建留给 _ready()：GameRoot 是"先 setup 再 add_child"，此时 @onready 变量全是 null。
## 参数：p_map 本图配置；p_party 出战队伍（只保引用，不复制不修改）；result_text 顶部结算文案（空串 = 不飘）；
##   p_map_names map_id → 显示名；p_from_map_id 从哪张图来（决定出生点）。
## 副作用：只写私有字段，不 emit 信号、不碰 Global、不建节点。
func setup(p_map: MapData, p_party: Array[UnitStats], result_text: String,
		p_map_names: Dictionary, p_from_map_id := "") -> void:
	_map = p_map
	_party = p_party
	_result = result_text
	_map_names = p_map_names
	_from_map_id = p_from_map_id


## 进树时执行一次：按 _map 把整张地图搭出来（尺寸 → 玩家 → 相机 → 队伍立绘 → NPC → UI）。
## 副作用：改子节点与三个按钮的连接；_show_result() 里的 await 协程在节点释放后会因 is_instance_valid 安全退出。
func _ready() -> void:
	# 没拿到 MapData（GameRoot 忘了 setup）：直接返回，避免 _map.texture 空引用。
	if _map == null:
		push_warning("WorldMap: 没有拿到 MapData")
		return

	# ── 地图 ──
	# centered = false 是坐标约定的基石：原点回到左上角，"world = normalized × _map_size"才成立。
	map_sprite.texture = _map.texture
	map_sprite.centered = false
	map_sprite.scale = Vector2.ONE * _map.map_scale
	# 图片在编辑器里可能是 null（.tres 忘配图）：先判空再取尺寸，否则 get_size() 会报错。
	var tex_size := Vector2.ZERO
	if _map.texture != null:
		tex_size = Vector2(_map.texture.get_size())
	_map_size = tex_size * _map.map_scale
	# 尺寸为 0 时走不动也看不到东西，但不算致命错误 —— 只警告，继续跑完 UI 初始化。
	if _map_size == Vector2.ZERO:
		push_warning("WorldMap: %s 没配 texture，走不动也看不到东西" % _map.display_name)

	# 抵达后先给 0.8 秒冷却：万一落点仍在某个圈附近，也不会一进图就传走
	if not _from_map_id.is_empty():
		_portal_cooldown = 0.8
	# 暗雷宽限：进图后几秒内不判定遭遇
	# 恢复上次的巡逻状态（打完战斗回来会重建整张地图）
	_patrol_on = Global.patrol_on
	call_deferred("_ensure_patrol_toggle")
	if _patrol_on:
		_patrol_anchor_valid = false       # 下一帧由 _update_patrol 记录真正的中心
		_patrol_dir = _random_patrol_dir()
		_patrol_turn_left = randf_range(patrol_turn_min, patrol_turn_max)

	_encounter_grace_left = encounter_grace
	_encounter_target = maxf(0.5, encounter_interval + randf_range(-encounter_jitter, encounter_jitter))

	# ── 图层：物件 + 可行走掩膜 ──
	_spawn_props()
	_spawn_portals()
	_load_walk_mask()

	# ── 玩家 ──
	# 没选人时用场景里预置的蓝色方块占位，直接运行 world_map.tscn 调试也能看出玩家在哪。
	# 若队长的 UnitStats 配了 anim_dir，就用 8 方位帧动画代替静态立绘；
	# 没有（敌人、还没做动画的角色）则完全走原来的静态贴图逻辑。
	var stats := _leader_stats()
	_player_anim = null
	if stats != null and not stats.anim_dir.is_empty():
		var anim := CharAnim2D.new()
		anim.name = "CharAnim"
		player.add_child(anim)
		if anim.setup(player_sprite, stats.anim_dir):
			_player_anim = anim
			_player_anim.play("idle", "down")
		else:
			anim.queue_free()
	var icon := _player_icon()
	if _player_anim == null:
		player_sprite.texture = icon
	# 按地图配置的高度缩放，与贴图分辨率无关。
	# 动画模式下取的是条带图高度（480），region 高度一致，所以同一套公式照样成立。
	var tex := player_sprite.texture
	if tex != null:
		var denom := float(tex.get_height()) * player.scale.y
		if denom > 0.0:
			player_sprite.scale = Vector2.ONE * (_unit_height() / denom)
		_anchor_sprite_feet(player_sprite)     # 脚底落到原点（阴影就在脚下）
	_refresh_weapon_visuals()
	player_fallback.visible = icon == null and _player_anim == null
	var desired_position: Vector2 = formation_override.get("leader", _world_pos(_spawn_normalized()))
	player.position = _safe_spawn_position(desired_position)
	_style_party_shadow(player.get_node("Shadow") as Polygon2D)
	_leader_key = GameRoot.character_key(_leader_stats())

	# ── 相机（挂在玩家下面，自动跟随）──
	_setup_camera()

	# ── 队伍立绘：队长名字 + 上阵队友跟随 ──
	# 必须排在 player.position 设好之后：跟随者要靠轨迹排在队长身后。
	_setup_party_visuals()
	_refresh_initial_battle_stats()

	# ── NPC ──
	_spawn_npcs()

	# ── UI ──
	# 面板上的按钮只连一次 pressed；本节点随场景销毁，连接会自动断，不用手动 disconnect。
	close_button.pressed.connect(_close_panel)
	Paper.add_panel_pattern(panel)
	Paper.style_heading(panel_name, "话")
	Paper.add_portrait_wash(panel_portrait)
	panel_content.minimum_size_changed.connect(_fit_panel_height)
	get_viewport().size_changed.connect(_fit_panel_height)
	map_name_label.text = _map.display_name
	map_name_label.reset_size()
	# 初始没有最近 NPC，面板先藏起来。
	panel.hide()
	# 浮层放在 _map 已拿到之后：操作菜单要按 _map.battle_enabled 决定「进入战斗」灰不灰。
	_setup_overlays()
	map_shortcuts.shortcut_pressed.connect(_on_map_shortcut)
	toast_stack.minimum_size_changed.connect(_layout_toast_stack)
	get_viewport().size_changed.connect(_layout_toast_stack)
	_show_result()


## 取当前队长的头像（读 _leader_stats()，不要读 Global.main_player_selected）。
## ⚠ Global.main_player_selected 是“开局选的主角”，set_leader 只挪 deployed、不会改它；
##   读它会导致换队长后立绘仍是原来那个人。
## 返回 null 表示没选人（调用方据此显示占位色块）；返回的是共享 Resource 的贴图引用，只读。
func _player_icon() -> Texture2D:
	var stats := _leader_stats()
	return stats.icon if stats != null else null


## 把 Sprite2D 锚定成「脚底在原点」：中心绘制 + offset 上移（半高 − 底部留白）。
## 为什么必须做：脚下的 Shadow（椭圆）画在原点，精灵不锚定的话角色是"中心"对齐原点，
## 阴影就会跑到腰上；顺带 y_sort 也按脚底算才对（角色该站在地上，不是浮在地面下）。
## 参数 sprite：已经设好 texture 的精灵；texture 为空时直接返回（占位方块走原逻辑）。
func _anchor_sprite_feet(sprite: Sprite2D) -> void:
	if sprite.texture == null:
		return
	var h := float(sprite.texture.get_height())
	sprite.offset = Vector2(0.0, -(h * 0.5 - h * SPRITE_FEET_MARGIN))


## 地图结算沿用统一的逐条提示。
func _show_result() -> void:
	show_toast(_result, result_toast_time)


## 推一条或多条「一行弹窗」提示，屏幕中央居中、往下排。
## 参数 message 可用 \n 分多条（每条一个弹窗）；seconds 停留秒数（默认 TOAST_TIME）。
func show_toast(message: String, seconds := TOAST_TIME) -> void:
	if message.strip_edges().is_empty() or toast_stack == null:
		return
	for line in message.split("\n"):
		var text := line.strip_edges()
		if text.is_empty():
			continue
		_add_toast(text, seconds)
		_push_msg_log(text)          # 同时留一条在左下角消息栏


## 添加一张弹窗，seconds 秒后淡出移除。
## 外观与时长统一走 UiToast（团体面板用的是同一套，两处长得一模一样）。
## 坑：await 期间可能已换地图（本节点被 queue_free），所以每次都要 is_instance_valid。
func _add_toast(text: String, seconds: float) -> void:
	var box := UiToast.make_box(text)
	toast_stack.add_child(box)
	_layout_toast_stack()
	await get_tree().create_timer(seconds).timeout
	if not is_instance_valid(box):
		return
	var tween := create_tween()
	tween.tween_property(box, "modulate:a", 0.0, UiToast.FADE)
	await tween.finished
	if is_instance_valid(box):
		box.queue_free()
		_layout_toast_stack.call_deferred()


## 重排弹窗栈：水平居中，奖励较多时向上提，给底部留出空间。
## 坑：VBoxContainer 不会自己长高，必须先按内容算高度再撑开 rect，否则子节点被压成 0 高。
func _layout_toast_stack() -> void:
	if toast_stack == null:
		return
	toast_stack.offset_left = -TOAST_WIDTH * 0.5
	toast_stack.offset_right = TOAST_WIDTH * 0.5
	var height := toast_stack.get_combined_minimum_size().y
	var max_top := get_viewport_rect().size.y * 0.5 - height - 24.0
	toast_stack.offset_top = minf(-TOAST_RISE, max_top)
	toast_stack.offset_bottom = toast_stack.offset_top + height


func _world_pos(normalized: Vector2) -> Vector2:
	return normalized * _map_size


# ── 图层：物件 + 可行走掩膜 ──

## 摆物件层。每个 MapProp 包成 "Node2D(接地点) + Sprite2D(贴图底部对齐原点)"：
## 这样 WorldMap 的 y_sort 会按**接地点**排序，人走到物件后面就被挡住、走到前面就挡住物件。
## sort_bias 只挪排序用的 y，不挪贴图（贴图用 offset 反向补偿回来）。
func _spawn_props() -> void:
	if _map == null or _map.props.is_empty() or _map_size == Vector2.ZERO:
		return
	for prop in _map.props:
		if prop == null:
			continue
		if not prop.map_cutouts.is_empty():
			_add_map_cutouts(prop)
			continue
		if prop.texture == null:
			continue
		var holder := Node2D.new()
		holder.name = "Prop_%s" % prop.texture.resource_path.get_file().get_basename()
		holder.position = prop.position * _map_size + Vector2(0.0, prop.sort_bias)
		var spr := Sprite2D.new()
		spr.texture = prop.texture
		spr.centered = true
		# 物件按"图片像素"作画：乘 map_scale 才和底图同比例（scale=1.0 ≈ 直接画进底图时那么大）
		var world_scale := prop.scale * maxf(_map.map_scale, 0.001)
		spr.scale = Vector2.ONE * world_scale
		spr.flip_h = prop.flip_h
		# 贴图底边对齐接地点；sort_bias 在图片上抵消掉，视觉不动、排序点变
		var tex_h := float(prop.texture.get_size().y)
		var safe_scale := maxf(world_scale, 0.001)
		spr.offset = Vector2(0.0, -tex_h * 0.5 - prop.sort_bias / safe_scale)
		holder.add_child(spr)
		add_child(holder)


## 用原图像素同时定义轮廓与 UV，前景在排序时移动层级，画面始终对齐底图。
func _add_map_cutouts(prop: MapProp) -> void:
	var holder := Node2D.new()
	holder.name = prop.resource_name if not prop.resource_name.is_empty() else "MapCutout"
	holder.position = prop.position * _map_size + Vector2(0.0, prop.sort_bias)
	for outline in prop.map_cutouts:
		if outline.size() < 3:
			continue
		var cutout := Polygon2D.new()
		var vertices := PackedVector2Array()
		for point in outline:
			vertices.append(point * _map.map_scale - holder.position)
		cutout.polygon = vertices
		cutout.uv = outline
		cutout.texture = _map.texture
		holder.add_child(cutout)
	add_child(holder)


## 载入并缓存掩膜像素（白=可走 / 黑=阻挡）。没有掩膜的图保持"全图可走"。
func _load_walk_mask() -> void:
	_walk_image = null
	if _map == null or _map.walk_mask == null:
		return
	_walk_image = _map.walk_mask.get_image()
	if _walk_image != null and _walk_image.is_compressed():
		_walk_image.decompress()


## 世界坐标能不能走。掩膜是"图片像素坐标系"的，所以要除以 map_scale。
func _is_walkable(world_pos: Vector2) -> bool:
	if _walk_image == null:
		return true
	var scale := maxf(_map.map_scale, 0.001)
	var px := Vector2i((world_pos / scale).floor())
	if px.x < 0 or px.y < 0 or px.x >= _walk_image.get_width() or px.y >= _walk_image.get_height():
		return false
	return _walk_image.get_pixelv(px).r > 0.5



## Keep old saved positions and portal arrivals from placing the player on a blocked pixel.
func _safe_spawn_position(desired: Vector2) -> Vector2:
	if _walk_image == null or _is_walkable(desired):
		return desired
	const SEARCH_STEP := 8.0
	for ring in range(1, 25):
		var distance := ring * SEARCH_STEP
		var samples := ceili(TAU * distance / SEARCH_STEP)
		for i in range(samples):
			var candidate := _clamp_to_map(desired + Vector2.from_angle(i * TAU / samples) * distance)
			if not _is_walkable(candidate):
				continue
			var at_portal := false
			for portal in _map.portals:
				if portal != null and candidate.distance_to(_world_pos(portal.position)) <= portal.radius + SEARCH_STEP:
					at_portal = true
					break
			if not at_portal:
				return candidate
	return _world_pos(_map.spawn_point)


func _clamp_to_map(pos: Vector2) -> Vector2:
	if _walk_image != null:
		return pos.clamp(Vector2.ZERO, (_map_size - Vector2.ONE * 0.01).max(Vector2.ZERO))
	var margin := Vector2.ONE * EDGE_MARGIN
	return pos.clamp(margin, (_map_size - margin).max(margin))


## Check intermediate pixels too, so a long frame or dash cannot skip a narrow barrier.
func _walk_destination(start: Vector2, motion: Vector2) -> Vector2:
	if _walk_image == null:
		return _clamp_to_map(start + motion)
	var pixel_size := maxf(_map.map_scale, 0.001)
	var steps := maxi(1, ceili(motion.length() / pixel_size))
	var step := motion / steps
	var pos := start
	for i in range(steps):
		var target := _clamp_to_map(pos + step)
		if target == pos:
			break
		var x_only := Vector2(target.x, pos.y)
		var y_only := Vector2(pos.x, target.y)
		var diagonal := target.x != pos.x and target.y != pos.y
		if not diagonal:
			if _is_walkable(target):
				pos = target
				continue
			var correction := _walk_corner_correction(pos, target - pos, pixel_size)
			if correction == Vector2.ZERO:
				break
			pos += correction
			continue
		var can_step_x := _is_walkable(x_only)
		var can_step_y := _is_walkable(y_only)
		if not can_step_x and not can_step_y:
			break
		if _is_walkable(target):
			pos = target
		elif can_step_x and (not can_step_y or absf(step.x) >= absf(step.y)):
			pos = x_only
		else:
			pos = y_only
	return pos


## 小拐角处只横移到最近的连续通路，每步仍按本帧的移动预算走。
func _walk_corner_correction(pos: Vector2, step: Vector2, pixel_size: float) -> Vector2:
	var forward := step.normalized() * pixel_size
	var side := forward.orthogonal()
	var nearest := WALK_CORNER_REACH + 1
	var correction := Vector2.ZERO
	for side_sign: int in [1, -1]:
		for distance in range(1, nearest):
			var probe := pos + side * side_sign * distance
			if not _is_walkable(probe):
				break
			if _is_walkable(probe + forward) and _is_walkable(probe + forward * 2.0):
				nearest = distance
				correction = side.normalized() * side_sign * step.length()
				break
	return correction


## 出生点（归一化），优先级：
##   spawn_override（战斗回原地）> 指回 _from_map_id 的**光圈**旁 > 指回 _from_map_id 的 NPC 旁 > _map.spawn_point。
## 光圈排在 NPC 前：光圈是"走进来"的入口，站在它旁边最符合玩家的空间记忆。
## 偏移量按图高算（0.05 ≈ 80~110 像素），既不会和光圈圆心重叠触发回传，
## 又能一眼看见"自己是从这个圈进来的"。
func _spawn_normalized() -> Vector2:
	if spawn_override != Vector2.INF:
		return spawn_override
	if not _from_map_id.is_empty():
		for portal in _map.portals:
			if portal != null and portal.target_map_id == _from_map_id:
				# 往地图中心方向让开 —— 偏移必须**大于光圈半径**，否则一落地就站在圈里，
				# 又会被判定为踩中弹回上一张图（来回死循环）。
				# 取 1.6 倍半径，留出余量。
				var inward := (Vector2(0.5, 0.5) - portal.position).normalized()
				if inward == Vector2.ZERO:
					inward = Vector2(0.0, 1.0)
				var away_px := maxf(portal.radius * 1.6, 140.0)
				var off_norm := inward * (away_px / maxf(_map_size.y, 1.0))
				# 别让落点跑出 [0.06, 0.94]
				return (portal.position + off_norm).clamp(Vector2(0.06, 0.06), Vector2(0.94, 0.94))
		for npc_data in _map.npcs:
			if npc_data != null and npc_data.destinations.has(_from_map_id):
				return npc_data.position + Vector2(0.0, 0.04)
	return _map.spawn_point


## 玩家当前位置（归一化），GameRoot 用它记住"离开这张图时站在哪"。_map_size 为 0 时返回 ZERO 防除零。
func player_normalized() -> Vector2:
	if _map_size == Vector2.ZERO:
		return Vector2.ZERO
	return player.position / _map_size


## 相机开平滑跟随，并在"地图比视口大"的方向上限制可视范围。
## 为什么加 if：limit 一旦设成 0..尺寸就把相机锁死，地图比视口小时镜头会歪在角落。
func _setup_camera() -> void:
	var view := get_viewport_rect().size
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 8.0
	if _map_size.x > view.x:
		camera.limit_left = 0
		camera.limit_right = int(_map_size.x)
	if _map_size.y > view.y:
		camera.limit_top = 0
		camera.limit_bottom = int(_map_size.y)


# ── NPC ──

## 按 MapNPC 列表生成 NPC；一个都没配时补一个"路牌"兜底（保流程能走到 next_id）。
## 兜底用的 MapNPC 是运行时 new 的临时资源，可放心就地改；.tres 里的共享资源改了会污染所有引用者。
func _spawn_npcs() -> void:
	for npc_data in _map.npcs:
		if npc_data != null:
			_add_npc(npc_data)

	# 兜底：这张图没配 NPC 时，自动放一个能去 next_id 的路牌，保证流程走得通
	if _npcs.is_empty() and not _map.next_id.is_empty():
		var fallback := MapNPC.new()
		fallback.id = "fallback_signpost"
		fallback.display_name = "路牌"
		fallback.dialogue = "（%s 还没配 NPC，先用路牌凑合）" % _map.display_name
		fallback.position = _map.exit_center
		# destinations 是 Array[String]，不能直接赋 [_map.next_id]（弱类型 Array 赋类型化数组会报错），先声明局部变量。
		var dests: Array[String] = [_map.next_id]
		fallback.destinations = dests
		fallback.teleport_label = "前往"
		_add_npc(fallback)


## 实例化 NPC 并摆到世界坐标，登记进 _npcs。
## 顺序：先 add_child 再 setup —— setup 要访问 @onready 变量（%Sprite 等），只有进树后才有。
func _add_npc(npc_data: MapNPC) -> void:
	var npc := NPC_SCENE.instantiate() as WorldNPC
	# 直接挂在 WorldMap 下（WorldMap 开了 y_sort，玩家才能绕到 NPC 身后/身前）
	add_child(npc)
	# 先把本图的角色高度告诉 NPC，setup() 里会据此把立绘归一并脚底锚定
	# ×1.1：NPC 立绘身形偏瘦，和玩家同高会显得小一号
	npc.display_height = _unit_height() * 1.1
	npc.setup(npc_data)
	npc.position = _world_pos(npc_data.position)
	_npcs.append(npc)


## 按 MapData.portals 摆光圈。半径用 portal.radius（世界像素）。
## 只生成"目标地图存在"的？不 —— 目标缺失也照画，踩上去提示"尚不可前往"，
## 这样地图上留的坑位是可见的，策划一眼能看出还没接哪张图。
func _spawn_portals() -> void:
	_portals.clear()
	if _map == null or _map.portals.is_empty() or _map_size == Vector2.ZERO:
		return
	for data in _map.portals:
		if data == null:
			continue
		var node := PORTAL_SCRIPT.new() as WorldPortal
		node.name = "Portal_%s" % (data.id if not data.id.is_empty() else data.target_map_id)
		add_child(node)
		var label := data.label
		if label.is_empty():
			label = _map_names.get(data.target_map_id, data.target_map_id)
		node.setup(data, data.radius, label)
		node.position = _world_pos(data.position)
		_portals.append(node)


## 玩家踩进可用光圈时请求切图，并返回 true 让本帧跳过遇敌判定。
## 两个保护：UI 打开时不触发（否则关面板瞬间会误传）；刚抵达后的 0.8 秒不触发
## （防止目标图的返回光圈就在脚下，一落地又被弹回去）。
func _check_portals(delta: float) -> bool:
	if _portal_cooldown > 0.0:
		_portal_cooldown -= delta
		return false
	if _portals.is_empty() or player == null:
		return false
	for node in _portals:
		if not is_instance_valid(node) or node.portal == null:
			continue
		if not node.contains(player.global_position):
			continue
		var target := node.portal.target_map_id
		if target.is_empty() or target == _map.id:
			return false
		# GameRoot 是 class_name 不是 autoload，get_map() 不能静态调用；
		# 用 GameRoot 注入的 _map_names（全地图 id → 显示名）判断目标是否存在。
		if not _map_names.has(target):
			show_toast("「%s」尚未开放" % node.display_label)
			_portal_cooldown = 2.0
			return false
		_portal_cooldown = 1.2
		travel_requested.emit(target)
		return true
	return false


## 暗雷遭遇（暗雷模式：野外走动随机遇敌，站着不动不遇）。
## 只有 battle_enabled 且敌人池非空的地图才判；UI 打开时 _process 已提前 return，
## 所以开面板时也不会被偷袭。
func _update_encounter(delta: float) -> void:
	if _map == null or not _map.battle_enabled:
		return
	# 只看本图自己的敌人池：GameRoot 是 class_name 不是 autoload，读它的实例属性会编译不过。
	# 所有野外图都显式配了 enemy_pool，纯城镇图则 battle_enabled = false。
	if _map.enemy_pool.is_empty():
		return
	if _encounter_grace_left > 0.0:
		_encounter_grace_left -= delta
		return
	if not _is_moving:
		# 站着不动：先宽限 STOP_KEEP 秒（保留进度），超过之后才开始快速清空
		_stop_idle += delta
		if _stop_idle > STOP_KEEP:
			_encounter_timer = maxf(0.0, _encounter_timer - delta * 2.5)
		return
	_stop_idle = 0.0
	_encounter_timer += delta
	if _encounter_timer < _encounter_target:
		return
	_encounter_timer = 0.0
	_encounter_target = maxf(0.5, encounter_interval + randf_range(-encounter_jitter, encounter_jitter))
	if randf() <= encounter_chance:
		battle_requested.emit(_moving_by_patrol)


## 每帧找"最近且在 interact_radius 内"的 NPC，维护高亮与底部提示。
## best_distance 初值取半径，距离必须严格小于半径才入选（正好等于不算），边界才不抖。
## 只在 _nearest 真变化时才碰高亮，否则每帧新建 tween 会堆积。
func _update_nearest() -> void:
	var best: WorldNPC = null
	var best_distance := interact_radius
	for npc in _npcs:
		# 列表里的节点可能已经被清掉（理论上本文件不会），判一下更稳。
		if not is_instance_valid(npc):
			continue
		var distance := npc.position.distance_to(player.position)
		if distance < best_distance:
			best_distance = distance
			best = npc

	if best != _nearest:
		if _nearest != null and is_instance_valid(_nearest):
			_nearest.set_highlight(false)
		_nearest = best
		if _nearest != null:
			_nearest.set_highlight(true)
	# 不再显示"按 E 与 xxx 交谈"的底部提示：靠近 NPC 时靠人物高亮 + 头顶名字表达，
	# 操作提示类文案已按需求全部移除。


# ── 每帧：走动 ──

## 每帧驱动：走动 → 轨迹 → 队友跟随 → 最近 NPC 判定（顺序不能反）。
## 提前返回：_map_size 为 ZERO（没配图）或 _ui_open()（看面板/菜单时冻住，否则 WASD 会边选边跑）。
func _process(delta: float) -> void:
	# 浮层开关会改面板可见性，所以在提前返回之前先同步一次（否则开着背包就再也不会更新）。
	_sync_map_hud_visibility()
	if _map_size == Vector2.ZERO or _ui_open():
		return
	_move_player(delta)
	# 走动之后：记轨迹 → 队友沿着轨迹跟上（顺序不能反，否则队友永远慢一帧的位置）
	_update_trail()
	_update_companions(delta)
	_update_nearest()
	if _check_portals(delta):
		return
	_update_patrol(delta)
	_update_encounter(delta)


## 高窗展开时收起地图题牌和巡逻入口，避免与面板标题抢占空间。
func _sync_map_hud_visibility() -> void:
	var show_hud := not _ui_open()
	if battle_stats != null:
		battle_stats.visible = show_hud
	map_shortcuts.visible = show_hud
	quest_tracker.visible = show_hud and not quest_tracker.text.is_empty()
	var show_badges := not (_stats_open or _bag_open or _shop_open)
	map_name_label.visible = show_badges
	if _patrol_toggle != null:
		_patrol_toggle.visible = show_badges


## 按输入向量移动玩家并夹在地图内；dash 按住即持续冲刺，flip_h 只在 |dir.x| > 0.01 时更新以免朝向抖动。
## 配了帧动画时改用 8 方位朝向（不再靠 flip_h 镜像），并把动作切成 run / idle。
func _move_player(delta: float) -> void:
	# 巡逻中：用巡逻方向顶替玩家输入（没有输入时才算）
	var dir := _read_move_input()
	_moving_by_patrol = dir == Vector2.ZERO and _patrol_on
	if _moving_by_patrol:
		dir = _patrol_dir
	_is_moving = dir != Vector2.ZERO
	if dir == Vector2.ZERO:
		if _player_anim != null:
			_player_anim.play("idle")
		return
	# 贴图朝向：移动仍是 8 向，但只取 4 个斜向（见 FACE_ONLY_DIAGONAL）。
	var face_dir := _facing_dir(dir)
	var speed := move_speed * (dash_multiplier if Input.is_action_pressed("dash") else 1.0)
	var start := player.position
	player.position = _walk_destination(start, dir * speed * delta)
	_is_moving = not player.position.is_equal_approx(start)
	if _patrol_on:
		if _is_moving:
			_patrol_stuck = 0.0
		else:
			_patrol_stuck += delta
			if _patrol_stuck > 0.35:
				_patrol_bump()      # 撞墙了，换个方向
				_patrol_stuck = 0.0
	if _player_anim != null:
		_player_anim.set_facing(_player_anim.facing_from_vector(face_dir))
		_player_anim.play("run" if _is_moving else "idle")
	elif absf(dir.x) > 0.01:
		player_sprite.flip_h = dir.x < 0.0


## 实验开关：**移动仍然自由 8 向**，但角色的贴图朝向只取 4 个斜向（正45/背45 + 镜像）。
## true  = 只用 4 套斜向动画（省 3/4 资源，走直线时人物会斜着）
## false = 恢复 8 方位朝向
## ⚠ 只影响朝向，不动移动方向和任何动画资源。
const FACE_ONLY_DIAGONAL := true
## 吸附朝向时，纯上/下输入要靠记忆补左右；纯左/右输入要靠记忆补上下，否则会抖。
var _face_x_sign := 1.0
var _face_y_sign := 1.0


## 把移动方向转成「贴图朝向」：开 FACE_ONLY_DIAGONAL 时压成 4 个斜向之一。
## 位移仍用原始 dir，所以轨迹是直的，只是人物斜着走。
func _facing_dir(v: Vector2) -> Vector2:
	if not FACE_ONLY_DIAGONAL:
		return v
	if absf(v.x) > 0.01:
		_face_x_sign = signf(v.x)
	if absf(v.y) > 0.01:
		_face_y_sign = signf(v.y)
	return Vector2(_face_x_sign, _face_y_sign)


## 读移动输入：WASD（move_*）+ 方向键（left/right/up/down）。
## ⚠ 项目里方向键是单独定义的 left/right/up/down 动作，没有用引擎自带的 ui_*，
## 所以只用 Input.get_vector("move_*") 的话方向键是没反应的。
func _read_move_input() -> Vector2:
	var x := 0.0
	var y := 0.0
	if _pressed("move_left") or _pressed("left"):
		x -= 1.0
	if _pressed("move_right") or _pressed("right"):
		x += 1.0
	if _pressed("move_up") or _pressed("up"):
		y -= 1.0
	if _pressed("move_down") or _pressed("down"):
		y += 1.0
	return Vector2(x, y)


## 动作不存在时不报错（有些场景/分支没配同一套动作）。
func _pressed(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_pressed(action)


# ── 队伍立绘：队长名字 + 上阵队友跟随 ──
# 名字 Label 挂在角色节点下（跟着变换，不用每帧同步）；跟随用面包屑轨迹而不是固定偏移，
# 队长拐弯时队友沿走过的路跟来，不斜穿墙角也不会叠在一点。

## 建队长名字 + 队友小人（_ready 调一次；队伍变化时走 _rebuild_companions）。
func _setup_party_visuals() -> void:
	if _leader_name_label == null:
		_leader_name_label = _make_name_plate(player, 18, NAME_COLOR_ALLY, _leader_stats())
	_update_leader_name()
	_rebuild_companions(formation_override)
	formation_override = {}


## 队长换人后重建地图上的玩家立绘：3D 头像 / 8 方位帧动画 / 静态贴图三选一。
## 由 notify_party_changed() 检测到队长变化时 deferred 调用（不能在同一帧里 free 正在发信号的节点）。
func _refresh_player_avatar() -> void:
	if _player_anim != null and is_instance_valid(_player_anim):
		_player_anim.set_process(false)
		_player_anim.queue_free()
	_player_anim = null
	player_sprite.visible = true
	# 上一位队长可能走的是帧动画（region_enabled = true）：不清掉 region，
	# 静态贴图会被裁成动画帧大小，看起来还是旧形象或残缺。
	player_sprite.region_enabled = false
	player_sprite.region_rect = Rect2()

	var stats := _leader_stats()
	if stats != null and not stats.anim_dir.is_empty():
		var anim := CharAnim2D.new()
		anim.name = "CharAnim"
		player.add_child(anim)
		if anim.setup(player_sprite, stats.anim_dir):
			_player_anim = anim
			_player_anim.play("idle", "down")
		else:
			anim.queue_free()

	var icon := _player_icon()
	if _player_anim == null:
		player_sprite.texture = icon
		var tex := player_sprite.texture
		if tex != null:
			var denom := float(tex.get_height()) * player.scale.y
			if denom > 0.0:
				player_sprite.scale = Vector2.ONE * (_unit_height() / denom)
			_anchor_sprite_feet(player_sprite)
	player_fallback.visible = icon == null and _player_anim == null
	_update_leader_name()
	# 队长换了，手里的武器也要跟着换（旧队长的武器不能留在新队长身上）。
	_refresh_weapon_visuals()


## 刷新队长头顶的名字（队长换人/改名时调；平时只在 _setup_party_visuals 里调一次）。
func _update_leader_name() -> void:
	if _leader_name_label == null:
		return
	var leader := _leader_stats()
	_leader_name_label.text = leader.name if leader != null else ""
	_leader_name_label.visible = leader != null


## 当前"队长"（地图上那个能操控的 Player）——就是选人时定下的主角。
## 队长 = 上阵名单第一位（GameRoot 注入的 deployed 是同一个数组引用）；
## 没上阵时退回团队第一位，再没有就退回开局主角。地图上操控的就是他。
func _leader_stats() -> UnitStats:
	if not deployed.is_empty() and deployed[0] != null:
		return deployed[0]
	if not _party.is_empty() and _party[0] != null:
		return _party[0]
	return Global.main_player_selected


## 两个 UnitStats 是否同一人。用 character_key 比：资源可能被重新加载成新实例，只比引用会漏。
func _same_character(a: UnitStats, b: UnitStats) -> bool:
	if a == null or b == null:
		return a == b
	return GameRoot.character_key(a) == GameRoot.character_key(b)


## 离开地图前复制队员脚点和轨迹。用角色键匹配成员，重建节点后也能恢复对应位置。
func capture_party_formation() -> Dictionary:
	var positions := {}
	for node in _companions:
		if is_instance_valid(node):
			var key := GameRoot.character_key(node.get_meta("character") as UnitStats)
			positions[key] = node.position
	return {"leader": player.position, "companions": positions, "trail": _trail.duplicate()}


func _can_place_companion(pos: Vector2) -> bool:
	return _clamp_to_map(pos).is_equal_approx(pos) and _is_walkable(pos)


## 按 deployed 重建跟随者。回图和队伍变化时优先沿用当前地图上有效的站位。
func _rebuild_companions(formation: Dictionary = {}) -> void:
	var saved := capture_party_formation() if formation.is_empty() else formation
	for node in _companions:
		if is_instance_valid(node):
			node.queue_free()
	_companions.clear()
	_companion_stuck.clear()

	var positions: Dictionary = {}
	var previous_leader: Vector2 = saved.get("leader", Vector2.INF)
	_trail.clear()
	if previous_leader.is_equal_approx(player.position):
		positions = saved.get("companions", {})
		for point: Vector2 in saved.get("trail", []):
			if _can_place_companion(point):
				_trail.append(point)

	var leader := _leader_stats()
	var followers: Array[UnitStats] = []
	for stats in deployed:
		if stats != null and not _same_character(stats, leader):
			followers.append(stats)
	if _trail.is_empty():
		_seed_companion_trail(followers.size())
	_last_trail_pos = _trail[0]

	for i in followers.size():
		var stats := followers[i]
		var node := _make_companion(stats)
		var target := _trail[mini((i + 1) * TRAIL_STEP, _trail.size() - 1)]
		var saved_pos: Vector2 = positions.get(GameRoot.character_key(stats), target)
		node.position = saved_pos if _can_place_companion(saved_pos) else target
		_companions.append(node)


## 首次进图时还没有脚印，沿可走区域预填。窄路放不下整队时缩短间距。
func _seed_companion_trail(follower_count: int) -> void:
	var steps := follower_count * TRAIL_STEP
	var longest: Array[Vector2] = [player.position]
	for direction in 8:
		var step := Vector2.LEFT.rotated(direction * TAU / 8.0) * TRAIL_SPACING
		var path: Array[Vector2] = [player.position]
		for i in steps:
			var previous: Vector2 = path.back()
			var next := previous + step
			if not _can_place_companion(next) or not _walk_destination(previous, step).is_equal_approx(next):
				break
			path.append(next)
		if path.size() > longest.size():
			longest = path
		if longest.size() == steps + 1:
			break

	var stride := float(longest.size() - 1) / maxi(1, steps)
	for i in range(steps + 1):
		_trail.append(longest[roundi(i * stride)])


## 给某个立绘精灵挂上「手持武器」+ 光效。
## 队长（PlayerSprite）和队友（Companion/Sprite）共用这一个入口。
func _attach_held_weapon(body: Sprite2D, stats: UnitStats) -> void:
	if body == null or stats == null:
		return
	# 先清掉旧的，这样重复调用不会叠出一堆武器
	for c in body.get_children():
		if c.name == "WeaponPivot":
			body.remove_child(c)
			c.queue_free()

	var item = GameRoot.equipment_in(stats, ItemBase.EquipType.WEAPON)
	if item == null or item.item_icon == null:
		return

	var pivot := Node2D.new()
	pivot.name = "WeaponPivot"
	pivot.show_behind_parent = true
	pivot.position = HeldWeaponFx.weapon_hand_position(
			body, weapon_hand_offset, HeldWeaponFx.HAND_INSET_PIXELS)
	pivot.rotation = deg_to_rad(_weapon_angle_for(item))
	body.add_child(pivot)

	var spr := Sprite2D.new()
	spr.name = "Weapon"
	spr.centered = false
	spr.z_index = 0
	var tex := HeldWeaponFx.held_texture(item)
	spr.texture = tex
	# 长度按「角色立绘高度 × 比例」算（立绘本地像素，不受整体缩放影响）
	var body_h := float(body.texture.get_height()) if body.texture != null else 670.0
	var target_h := body_h * HeldWeaponFx.held_ratio(item)
	var k := target_h / maxf(1.0, float(tex.get_height()))
	spr.set_meta("target_h", target_h)
	spr.scale = Vector2(k, k)
	spr.position = -HeldWeaponFx.HELD_GRIP * k
	pivot.add_child(spr)

	HeldWeaponFx.apply(spr, int(item.item_tier), item)


## 造一个跟随小人：影子 + 立绘 + 名字（结构同 Player，只是不带相机）。
func _make_companion(stats: UnitStats) -> Node2D:
	var node := Node2D.new()
	node.set_meta("character", stats)
	node.name = "Companion"
	add_child(node)
	var shadow := Polygon2D.new()
	shadow.name = "Shadow"
	node.add_child(shadow)
	_style_party_shadow(shadow)
	var sprite := Sprite2D.new()
	sprite.name = "Sprite"
	sprite.texture = stats.icon
	# 队友沿用地图配置的显示高度，精灵没有父级缩放。
	sprite.scale = Vector2(1.3, 1.3)      # 贴图为空时的兜底
	if stats.icon != null and stats.icon.get_height() > 0:
		sprite.scale = Vector2.ONE * (_unit_height() / float(stats.icon.get_height()))
	_anchor_sprite_feet(sprite)            # 和玩家一样脚底锚定，否则阴影在腰上
	node.add_child(sprite)
	_attach_held_weapon(sprite, stats)     # 队友也拿武器
	var label := _make_name_plate(node, 16, NAME_COLOR_ALLY, stats)
	label.text = stats.name
	return node


## 造一整块"姓名版"：名字 + 血条 + 蓝条，挂在角色节点下。
## 内部的 Plate 节点把父节点缩放抵消掉（scale = 1/父缩放），让版式固定为"渲染像素"：
## 目前队长和队友的角色节点都是 1.0（那个 1.3 在 PlayerSprite 上，不是节点），
## 所以这一步现在等于没放大 —— 留着是为了以后万一给角色节点加缩放，姓名版也不会跟着错位。
## 返回值：名字 Label（调用方自己填 text）。
func _make_name_plate(parent: Node2D, font_size: int, color: Color, stats: UnitStats) -> Label:
	var plate := Node2D.new()
	plate.name = "Plate"
	var s := parent.scale.y
	if absf(s) < 0.001:
		s = 1.0
	plate.scale = Vector2.ONE / s
	parent.add_child(plate)
	var label := _make_name_label(font_size, color)
	plate.add_child(label)
	# 非战斗状态只显示名字：血条/蓝条只在战斗里才有意义（见 battle_unit.tscn）。
	return label


## 造"头顶名字"标签（黑描边，压在地图上也看得清）。参数 font_size：队长 18、队友 16。
## 参数 color：名字颜色（我方绿；NPC 的金/红在 world_npc.gd 里自己管）。
func _make_name_label(font_size: int, color: Color = NAME_COLOR_ALLY) -> Label:
	var label := Label.new()
	label.name = "NameLabel"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE   # 别挡住底下的点击
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 5)
	label.size = Vector2(220, NAME_PLATE_HEIGHT)
	label.position = Vector2(-110, -_unit_height() - NAME_PLATE_HEIGHT - 4.0)
	return label


## 同一套脚底软阴影用于队长和队友；尺寸跟随本图角色高度。
func _style_party_shadow(shadow: Polygon2D) -> void:
	shadow.color = Color(0.10, 0.075, 0.065, 0.055)
	var ellipse := PackedVector2Array()
	for i in 48:
		var angle := TAU * float(i) / 48.0
		ellipse.append(Vector2(cos(angle) * _unit_height() * 0.16,
				sin(angle) * _unit_height() * 0.045))
	shadow.polygon = ellipse
	for index in 2:
		var inner := Polygon2D.new()
		inner.polygon = ellipse
		inner.scale = Vector2.ONE * (0.78 if index == 0 else 0.52)
		inner.color = Color(0.10, 0.075, 0.065, 0.07 if index == 0 else 0.12)
		shadow.add_child(inner)



## 地图（非战斗）不画血条/蓝条：只在战斗单位上显示（见 battle_unit.tscn 的 HealthBar/ManaBar）。

## 记录队长轨迹：沿"上一记录点 → 当前位置"每 TRAIL_SPACING 像素插一个点。
## 为什么不按帧塞点：每帧位移随帧率/冲刺变化，固定像素间隔才能让队友间距稳定。
func _update_trail() -> void:
	if _last_trail_pos == Vector2.INF:
		_last_trail_pos = player.position
		return
	var delta := player.position - _last_trail_pos
	var dist := delta.length()
	if dist < TRAIL_SPACING:
		return
	var steps := int(dist / TRAIL_SPACING)
	var step_vec := delta / float(steps)
	var pos := _last_trail_pos
	for i in steps:
		pos += step_vec
		if _can_place_companion(pos):
			_trail.push_front(pos)
	_last_trail_pos = player.position
	if _trail.size() > TRAIL_MAX:
		_trail.resize(TRAIL_MAX)


## 每帧把队友朝"轨迹上属于他的点"插值挪过去（直接赋值会瞬移，插值才像"跟"上来）。
## 朝向：3D 头像直接转模型（face_from_vector），2D 立绘靠 Sprite.flip_h 镜像。
## 副作用：改小人 position、Model3D 的旋转/动作、Sprite.flip_h。
func _update_companions(delta: float) -> void:
	if _companions.is_empty() or _trail.is_empty():
		return
	var weight := 1.0 - exp(-COMPANION_FOLLOW_SPEED * delta)
	if _companion_stuck.size() != _companions.size():
		_companion_stuck.resize(_companions.size())
		_companion_stuck.fill(0.0)
	for i in _companions.size():
		var node := _companions[i]
		if not is_instance_valid(node):
			continue
		var target: Vector2 = _trail[mini((i + 1) * TRAIL_STEP, _trail.size() - 1)]
		var before := node.position
		var moved := false
		if _can_place_companion(before):
			var step_vec := (target - before) * weight
			var next := _walk_destination(before, step_vec)
			if _can_place_companion(next) and not next.is_equal_approx(before):
				node.position = next
				moved = true
			elif before.distance_to(target) > 6.0:
				# 直线被石头/栅栏挡住：向四周探一步，挑一个离目标更近且能走的方向。
				# 只靠 _walk_destination 的轴滑动绕不过大块障碍，会让队友原地踏步。
				var probe := _steer_companion(before, target, maxf(4.0, step_vec.length()))
				if not probe.is_equal_approx(before):
					node.position = probe
					moved = true
		else:
			# 已经站进障碍里（换图/读档）：直接落回轨迹点。
			node.position = target
			moved = true
		if moved:
			_companion_stuck[i] = 0.0
		elif before.distance_to(target) <= 6.0:
			# 已经站在目标点上（只是没动），不算卡住。
			_companion_stuck[i] = 0.0
		else:
			_companion_stuck[i] += delta
			# 绕不出去就落回队长走过的点（轨迹点一定可走），避免永久卡死。
			if _companion_stuck[i] > 0.6 and before.distance_to(target) > 6.0:
				node.position = target
				_companion_stuck[i] = 0.0
		var moved_vec := node.position - before
		var sprite := node.get_node_or_null(^"Sprite") as Sprite2D
		if sprite != null and sprite.visible and absf(moved_vec.x) > 0.05:
			sprite.flip_h = moved_vec.x < 0.0


## 跟随者被挡住时的"绕行探测"：16 个方向各走一小步，取离目标最近的一步。
## 只接受比原地更接近目标的候选，避免在障碍前左右抖。
func _steer_companion(start: Vector2, target: Vector2, step_len: float) -> Vector2:
	var best := start
	var best_dist := start.distance_to(target)
	for i in 16:
		var direction := Vector2.from_angle(i * TAU / 16.0)
		var candidate := _walk_destination(start, direction * step_len)
		if candidate.is_equal_approx(start) or not _can_place_companion(candidate):
			continue
		var dist := candidate.distance_to(target)
		if dist < best_dist - 0.01:
			best = candidate
			best_dist = dist
	return best


# ── 交互 ──

## 未被子控件消费的输入在这里处理（按钮/面板控件会先吃掉自己的事件）。
## 分支顺序即优先级，不要调换：F1 调试 > 交易 > 属性 > 背包 > 队伍管理 > 操作菜单 > NPC 面板 > 游戏。
## 交易时背包是配件，所以交易那支排在背包前面（两个开关都 true 时谁在前谁说了算）。
## 背包/交易的 WASD 交给面板自己（方格语义），这里只处理 Esc / B / E / C。
## F1 在任何状态下都先响应，不因浮层打开被吞。
## 副作用：开关浮层、移动焦点、按下焦点按钮，并 set_input_as_handled() 阻止继续冒泡。
## 坑：必须过滤 event.echo，否则按住键会一秒开几十次面板。
## 说明：方向键 / Enter / 空格被 GUI 焦点系统更早消费，走不到这里。
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		_debug_print_normalized()
		get_viewport().set_input_as_handled()
		return

	# G：自动巡逻开关（只在地图上、没开面板时有效）
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		if not _ui_open():
			toggle_patrol()
			get_viewport().set_input_as_handled()
			return

	var shortcut := _map_panel_shortcut(event)
	if _shop_open:
		# 交易窗口：方格货架的 WASD 交给 MerchantPanel（Global.grid_nav），这里只接 Esc / B / E。
		# Esc = 先关确认框、再关整个交易；B = 收摊（顺手的背包一起收）；E = 按下焦点那一格。
		# 这一支必须排在 _bag_open 前面：交易时两个开关都 true，交易是主窗口、背包是配件。
		if event.is_action_pressed("ui_cancel"):
			if not _merchant_panel.cancel_confirm():
				_close_merchant()
			get_viewport().set_input_as_handled()
		elif _is_bag_key(event):
			_close_merchant()
			get_viewport().set_input_as_handled()
		elif _is_interact_event(event) and Global.activate_focused(self):
			get_viewport().set_input_as_handled()
		return

	if _stats_open:
		var skills_open := _stats_panel.is_skill_panel_open()
		if event.is_action_pressed("ui_cancel") and skills_open:
			_stats_panel.close_skill_panel()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_cancel") or _is_stats_key(event):
			_close_stats()
			get_viewport().set_input_as_handled()
		elif shortcut == &"skills":
			_stats_panel.toggle_skill_panel()
			get_viewport().set_input_as_handled()
		elif _is_bag_key(event):
			_toggle_bag_with_stats()
			get_viewport().set_input_as_handled()
		elif skills_open and _overlay_nav(event):
			get_viewport().set_input_as_handled()
		return

	if _bag_open:
		# 背包的 WASD 交给 BagPanel（上下要跳一整行），这里不能调 _overlay_nav()，否则 WASD 被吃掉。
		if event.is_action_pressed("ui_cancel") or _is_bag_key(event):
			_close_bag()
			get_viewport().set_input_as_handled()
		elif _is_stats_key(event):
			_open_stats()          # 背包开着时按 C：属性面板叠在旁边，并对齐到同一个人
			get_viewport().set_input_as_handled()
		elif shortcut == &"skills":
			_open_stats(false, true)
			get_viewport().set_input_as_handled()
		return

	if _party_open:
		if event.is_action_pressed("ui_cancel"):
			_back_from_party_panel()
			get_viewport().set_input_as_handled()
		elif _overlay_nav(event):
			get_viewport().set_input_as_handled()
		return

	if _party_lineup != null and _party_lineup.visible:
		if event.is_action_pressed("ui_cancel") or shortcut == &"party":
			_close_party_lineup()
			get_viewport().set_input_as_handled()
		elif _overlay_nav(event):
			get_viewport().set_input_as_handled()
		return

	if _auto_cast_panel != null and _auto_cast_panel.visible:
		if event.is_action_pressed("ui_cancel") or shortcut == &"auto_cast":
			_back_from_auto_cast_panel()
			get_viewport().set_input_as_handled()
		elif _overlay_nav(event):
			get_viewport().set_input_as_handled()
		return

	if _quest_panel != null and _quest_panel.visible:
		if event.is_action_pressed("ui_cancel"):
			_quest_panel.go_back()
			get_viewport().set_input_as_handled()
		elif not _quest_panel.is_editing():
			if shortcut == &"quests":
				_quest_panel.go_back()
				get_viewport().set_input_as_handled()
			elif _is_interact_event(event):
				_quest_panel.activate_focused()
				get_viewport().set_input_as_handled()
			elif _overlay_nav(event):
				get_viewport().set_input_as_handled()
		return


	if _menu_open:
		if event.is_action_pressed("ui_cancel"):
			_close_pause_menu()
			get_viewport().set_input_as_handled()
		elif _overlay_nav(event):
			get_viewport().set_input_as_handled()
		return

	if _panel_open:
		if event.is_action_pressed("ui_cancel"):
			_close_panel()
			get_viewport().set_input_as_handled()
		elif _overlay_nav(event):
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("ui_cancel"):
		_open_pause_menu()
		get_viewport().set_input_as_handled()
		return

	if _is_bag_key(event):
		_open_bag()
		get_viewport().set_input_as_handled()
		return

	if _is_stats_key(event):
		_open_stats()
		get_viewport().set_input_as_handled()
		return

	if shortcut != &"":
		_on_map_shortcut(shortcut)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var world_point: Vector2 = get_canvas_transform().affine_inverse() * event.position
		var trial_npc := _trial_npc_at(world_point)
		if trial_npc != null:
			_open_panel(trial_npc)
			get_viewport().set_input_as_handled()
			return

	if _nearest != null and _is_interact_event(event):
		_open_panel(_nearest)
		get_viewport().set_input_as_handled()


## 事件是不是"开/关背包"的 B 键。
## 硬编码 KEY_B 而不配 InputMap：界面快捷键统一这么写（F1 也是）；必须过滤 pressed/echo，否则按住会狂开关。
func _is_bag_key(event: InputEvent) -> bool:
	return event is InputEventKey and event.pressed and not event.echo \
		and event.keycode == KEY_B


## 事件是不是"开/关角色属性"的 C 键（写法同 _is_bag_key）。
func _is_stats_key(event: InputEvent) -> bool:
	return event is InputEventKey and event.pressed and not event.echo \
		and event.keycode == KEY_C


func _map_panel_shortcut(event: InputEvent) -> StringName:
	if event is InputEventKey and event.pressed and not event.echo \
			and not (event.ctrl_pressed or event.alt_pressed or event.meta_pressed):
		return MAP_PANEL_KEYS.get(event.keycode, &"")
	return &""


## 支持"配了 interact 动作就用它"，没配则用 E / Enter。实现在 Global，主菜单共用。
func _is_interact_event(event: InputEvent) -> bool:
	return Global.is_interact_event(event)


# ── UI 浮层：操作菜单 / 队伍管理 / 商人 / 背包 / 键盘焦点 ──

## 有没有任何挡住走动的 UI 开着（对话面板 / 菜单 / 队伍 / 商人 / 背包 / 属性）。
func _ui_open() -> bool:
	return (_panel_open or _menu_open or _party_open or _shop_open or _bag_open or _stats_open
			or (_party_lineup != null and _party_lineup.visible)
			or (_auto_cast_panel != null and _auto_cast_panel.visible)
			or (_quest_panel != null and _quest_panel.visible))


## 实例化 UI 浮层并接好信号（_ready 调一次）。挂 UI(CanvasLayer) 下：不随相机、不参与 y_sort。
## 为什么代码接线：这些场景是运行时 instantiate 的，编辑器里连不了信号。
func _setup_overlays() -> void:
	_pause_menu = PAUSE_MENU_SCENE.instantiate() as PauseMenu
	ui_layer.add_child(_pause_menu)
	_pause_menu.resume_requested.connect(_close_pause_menu)
	_pause_menu.party_requested.connect(_open_party_panel)
	_pause_menu.bag_requested.connect(_on_menu_bag_requested)
	_pause_menu.stats_requested.connect(_on_menu_stats_requested)
	_pause_menu.battle_requested.connect(_on_battle_pressed)
	_pause_menu.title_requested.connect(_on_back_pressed)
	_pause_menu.auto_cast_requested.connect(_open_auto_cast_panel)
	_auto_cast_panel = AUTO_CAST_PANEL.instantiate()
	ui_layer.add_child(_auto_cast_panel)
	_auto_cast_panel.back_requested.connect(_back_from_auto_cast_panel)
	_auto_cast_panel.focusables_changed.connect(func(): _set_focus_ring(_auto_cast_panel.focus_ring(), false))

	_party_panel = PARTY_PANEL_SCENE.instantiate() as PartyPanel
	ui_layer.add_child(_party_panel)
	_party_panel.close_requested.connect(_back_from_party_panel)
	_party_panel.deploy_requested.connect(_on_party_deploy_requested)
	_party_panel.undeploy_requested.connect(_on_party_undeploy_requested)
	_party_panel.remove_requested.connect(_on_party_remove_requested)
	_party_panel.lead_requested.connect(_on_party_lead_requested)

	_party_lineup = PARTY_LINEUP_SCENE.instantiate()
	ui_layer.add_child(_party_lineup)
	_party_lineup.close_requested.connect(_close_party_lineup)
	_party_lineup.team_requested.connect(_open_party_panel.bind(true))

	_bag_panel = BAG_PANEL_SCENE.instantiate() as BagPanel
	ui_layer.add_child(_bag_panel)
	# 背包现在没有「关闭」按钮，这条连接留给以后；关背包只有 Esc / B 两条路。
	_bag_panel.close_requested.connect(_close_bag)
	# 点背包格子 = "这个格子被点了"：交易界面开着就是卖，否则就是穿（见 _on_bag_item_activated）
	_bag_panel.item_activated.connect(_on_bag_item_activated)
	_bag_panel.sort_requested.connect(_on_bag_sort_requested)
	_bag_panel.filter_changed.connect(_sync_bag_focus)
	# 点已穿上的装备栏 = 脱下来放回背包
	_bag_panel.unequip_requested.connect(_on_bag_unequip_requested)
	# 背包换了"看谁" → 并排的属性面板跟着切（反之亦然，见 _on_stats_character_view_changed）
	_bag_panel.character_view_changed.connect(_on_bag_character_view_changed)

	# 属性面板贴左下角、背包贴右下角，所以两者可以同屏、各自都能点。
	_stats_panel = STATS_PANEL_SCENE.instantiate() as StatsPanel
	ui_layer.add_child(_stats_panel)
	_stats_panel.set_bag_frame(_bag_panel.get_node(^"Panel") as Control)
	_stats_panel.character_view_changed.connect(_on_stats_character_view_changed)
	# 点「＋」加属性点：只重设焦点环（点数花完后「＋」置灰、要退出环），不抢焦点
	_stats_panel.points_spent.connect(_on_stats_points_spent)
	_stats_panel.skill_panel_changed.connect(_on_stats_skill_panel_changed)
	# 手动升级（面板里点「升级」）→ 顶部弹一条提示
	_stats_panel.level_up_reported.connect(show_toast)
	# 属性面板上半部分点已穿的装备栏 = 脱下。和背包同一个人（两边同步），所以直接复用那条通路。
	_stats_panel.unequip_requested.connect(_on_bag_unequip_requested)

	_merchant_panel = MERCHANT_PANEL_SCENE.instantiate() as MerchantPanel
	ui_layer.add_child(_merchant_panel)
	_merchant_panel.close_requested.connect(_close_merchant)
	_merchant_panel.buy_requested.connect(_on_item_buy_requested)
	# 卖出：确认框点「确定」后走到这里
	_merchant_panel.sell_requested.connect(_on_item_sell_requested)
	# 确认框开关 → 同步背包格子的键盘焦点（模态期间不让方向键跑到背包上按 E）
	_merchant_panel.confirm_changed.connect(_on_merchant_confirm_changed)

	_quest_panel = QUEST_PANEL_SCENE.instantiate()
	ui_layer.add_child(_quest_panel)
	_quest_panel.close_requested.connect(_close_quest_panel)
	_quest_panel.focusables_changed.connect(func(): _set_focus_ring(_quest_panel.focus_ring(), false))
	_quest_panel.tracking_changed.connect(_refresh_quest_tracker)
	_refresh_quest_tracker()

	# 弹窗栈永远画最上层：浮层都是后加的，不把它挪到最后，弹窗会被面板挡住。
	ui_layer.move_child(toast_stack, -1)


## 打开背包。参数 from_menu：从操作菜单进来（关背包退回菜单，否则回游戏）。
## 参数 as_companion：商人交易顺手打开（关交易时一起收掉，见 _close_merchant）。
## 副作用：重建方格、重置视角到队长、格子可聚焦、聚焦第一格（焦点落上去 TooltipManager 就会弹属性卡）。
## 每次都重建：背包随时可能被商人改动，现取最不容易看到旧内容。
func _open_bag(from_menu := false, as_companion := false) -> void:
	_bag_open = true
	_bag_from_menu = from_menu
	_bag_with_shop = as_companion
	if from_menu:
		_pause_menu.hide()
		_menu_open = false        # 菜单确实不显示了，状态位要跟着诚实（关闭时由 _close_bag 再弹回来）
	_bag_panel.clear_message()
	# 单独开背包（非交易）时点格子是穿装备，把这条提示写在信息行。
	# 不再显示"点装备即可穿上 / ◀▶ 换人 / 点栏位可脱下"这类操作提示（已按需求移除）
	_bag_panel.reset_view()       # 重新打开时先看队长（买卖引起的重建不会重置，见 show_bag 说明）
	_bag_panel.set_slot_focus_enabled(true)
	_rebuild_bag()
	# 属性面板已打开时，背包沿用当前展示的角色。
	if _stats_open:
		_bag_panel.show_character(_stats_panel.current_character())
	_set_focus_ring(_combined_ring())


## 操作菜单里点了「背包」。不能把信号直连 _open_bag：信号无参，from_menu 会丢成 false。
func _on_menu_bag_requested() -> void:
	_open_bag(true)


## 关闭背包回游戏（Esc / B 都走这里）。属性面板若还开着保持原样，焦点环回到它。
## 若这次是从菜单进来的，顺手把菜单弹回来（逐级返回）。
func _close_bag() -> void:
	_bag_open = false
	_bag_with_shop = false
	TooltipManager.hide_tip()
	_bag_panel.hide()
	_set_focus_ring(_combined_ring())
	if _bag_from_menu:
		_bag_from_menu = false
		_open_pause_menu()


## 打开角色属性面板。参数 from_menu 语义同 _open_bag（关掉时退回菜单）。
## C 只打开属性面板，若背包已经打开则同步展示的角色。
func _open_stats(from_menu := false, with_skills := false) -> void:
	_stats_open = true
	_stats_from_menu = from_menu
	if from_menu:
		_pause_menu.hide()
		_menu_open = false        # 菜单确实不显示了，状态位要跟着诚实（关闭时由 _close_stats 再弹回来）
	_stats_panel.show_stats(_party)
	if _bag_open:
		# 背包先开着的话，属性面板跟着它看同一个人
		_stats_panel.show_character(_bag_panel.current_character())
	if with_skills:
		_stats_panel.toggle_skill_panel(false)
	_set_focus_ring(_combined_ring())


## 属性面板开着时按 B：单独开关背包，不动属性面板。
func _toggle_bag_with_stats() -> void:
	if _bag_open:
		_close_bag()
	else:
		_open_bag()


## 属性面板（和一起开的背包）的焦点环。两个面板同屏都能点，只设一个环另一个就永远走不到。
## 顺序：背包格子在前（主操作），属性面板的 ◀ ▶ /「＋」在后。
func _combined_ring() -> Array[Control]:
	var out: Array[Control] = []
	if _bag_open and _bag_panel != null:
		out.append_array(_bag_panel.focus_ring())
	if _stats_open and _stats_panel != null:
		out.append_array(_stats_panel.focus_ring())
	return out


## 操作菜单里点了「角色属性」（同样为了保住 from_menu 才包一层）。
func _on_menu_stats_requested() -> void:
	_open_stats(true)


## 关闭属性面板回游戏（Esc / C 都走这里）。背包若还开着就留着，两个窗口独立。
## 若这次是从菜单进来的，顺手把菜单弹回来。
func _close_stats() -> void:
	_stats_open = false
	_stats_panel.close_skill_panel()
	TooltipManager.hide_tip()
	_stats_panel.hide()
	_set_focus_ring(_combined_ring())
	if _stats_from_menu:
		_stats_from_menu = false
		_open_pause_menu()


## 背包换了"看谁"（◀ / ▶）→ 属性面板跟着切到同一个人。
func _on_bag_character_view_changed(character: UnitStats) -> void:
	if _stats_open:
		_stats_panel.show_character(character)
		_set_focus_ring(_combined_ring(), false)


## 属性面板换了"看谁" → 背包跟着切，保证"看谁"和"穿给谁"永远同一个人。
func _on_stats_character_view_changed(character: UnitStats) -> void:
	if _bag_open:
		_bag_panel.show_character(character)
	_set_focus_ring(_combined_ring(), false)


## 属性面板点了一次「＋」：只更新焦点环数组，不 grab 焦点（否则每点一下焦点就跳回 ◀，没法连点）。
## 用 _combined_ring()：背包还开着，格子也得留在环里。
func _on_stats_points_spent() -> void:
	if _stats_open and _stats_panel != null:
		_focus_ring = _combined_ring()


func _on_stats_skill_panel_changed() -> void:
	_set_focus_ring(_combined_ring(), false)
	if _bag_open:
		_bag_panel.refresh_coins()


## 打开背包或背包内容变化时刷新格位。
func _rebuild_bag() -> void:
	if _bag_open:
		_bag_panel.show_bag(Global.equipped_weapons, GameRoot.BAG_SLOTS, _party)


func _on_bag_sort_requested() -> void:
	if not _bag_open or (_shop_open and _merchant_panel.is_confirm_open()):
		return
	GameRoot.sort_bag(Global.equipped_weapons)
	TooltipManager.hide_tip()
	_rebuild_bag()
	if not _shop_open:
		_set_focus_ring(_combined_ring(), false)
	SoundManager.play_sound(SoundManager.Sound.UI)


## Esc：打开操作菜单。按本图 battle_enabled 决定「进入战斗」是否置灰，并禁用地图上两个常驻按钮的焦点。
func _open_pause_menu() -> void:
	_menu_open = true
	_pause_menu.open(_map.battle_enabled)
	_set_focus_ring(_pause_menu.focus_ring())


## 关闭操作菜单，回到游戏。
func _close_pause_menu() -> void:
	_menu_open = false
	_pause_menu.hide()
	_focus_ring.clear()


func _on_map_shortcut(action: StringName) -> void:
	if _ui_open():
		return
	SoundManager.play_sound(SoundManager.Sound.UI)
	match action:
		&"bag":
			_open_bag()
		&"stats":
			_open_stats()
		&"skills":
			_open_stats(false, true)
		&"quests":
			_quest_panel.open()
			_set_focus_ring(_quest_panel.focus_ring(), false)
		&"party":
			_open_party_lineup()
		&"auto_cast":
			_open_auto_cast_panel()
		&"skin":
			Paper.UiSkin.cycle()
		&"system":
			_open_pause_menu()


func _close_quest_panel() -> void:
	_quest_panel.hide()
	_focus_ring.clear()
	_sync_map_hud_visibility()


func _refresh_quest_tracker() -> void:
	var index := Global.tracked_task_index
	quest_tracker.text = ""
	if index >= 0 and index < Global.custom_tasks.size():
		quest_tracker.text = "追踪任务　%s" % Global.custom_tasks[index]["title"]
	quest_tracker.visible = not _ui_open() and not quest_tracker.text.is_empty()


func _open_auto_cast_panel() -> void:
	_subpanel_from_menu = _menu_open
	_close_pause_menu()
	_auto_cast_panel.open(deployed, auto_cast_plan)
	_set_focus_ring(_auto_cast_panel.focus_ring())


func _back_from_auto_cast_panel() -> void:
	_auto_cast_panel.hide()
	_return_from_menu_panel()



func _open_party_lineup() -> void:
	_party_lineup.refresh(deployed)
	_party_lineup.show()
	_set_focus_ring(_collect_focusable(_party_lineup))
	_sync_map_hud_visibility()


func _close_party_lineup() -> void:
	_party_lineup.hide()
	_focus_ring.clear()
	_sync_map_hud_visibility()


## 打开团队管理，关闭后回到原入口。
func _open_party_panel(from_lineup := false) -> void:
	_party_from_lineup = from_lineup
	if from_lineup:
		_party_lineup.hide()
	_subpanel_from_menu = _menu_open
	_party_open = true
	_pause_menu.hide()
	_menu_open = false            # 菜单确实不显示了，状态位要跟着诚实（退回时由 _back_from_party_panel 再弹回来）
	_party_panel.clear_message()
	_party_panel.show_party(_party, deployed)
	_set_focus_ring(_party_panel.focus_ring())


## Esc /「返回」：回到进入团队页前的界面。
func _back_from_party_panel() -> void:
	_party_open = false
	_party_panel.hide()
	if _party_from_lineup:
		_party_from_lineup = false
		_open_party_lineup()
	else:
		_return_from_menu_panel()


func _refresh_party_panel() -> void:
	if _party_open:
		_party_panel.show_party(_party, deployed)
		_set_focus_ring(_party_panel.focus_ring())


func _return_from_menu_panel() -> void:
	_focus_ring.clear()
	if _subpanel_from_menu:
		_subpanel_from_menu = false
		_open_pause_menu()


## 点了「上阵」：只把请求转给 GameRoot。
func _on_party_deploy_requested(stats: UnitStats) -> void:
	party_deploy_requested.emit(stats)


## 点了「下阵」：同上，只转请求。
func _on_party_undeploy_requested(stats: UnitStats) -> void:
	party_undeploy_requested.emit(stats)


## 点了「移出团队」：同上，只转请求。
func _on_party_remove_requested(stats: UnitStats) -> void:
	party_remove_requested.emit(stats)


## 点了「设为队长」：同上，只转请求（GameRoot.set_leader 负责挪位置）。
func _on_party_lead_requested(stats: UnitStats) -> void:
	party_lead_requested.emit(stats)


# ── 商人面板（NPC 交互类型 SELL_WEAPONS）──

## 打开商人面板：记下 _merchant_data（买完重建货架要用），按货架/金币/已持有重建，**同时打开背包**。
## ⚠ 交易时背包保持可交互（点格子 = 卖给商人），所以不要 set_slot_focus_enabled(false)；
##   只在确认框弹出时临时收焦点（见 _on_merchant_confirm_changed）。
## 注意它不置 _panel_open：商人不用小对话框面板（_open_panel 在分流处直接 return）。
func _open_merchant(data: MapNPC) -> void:
	_shop_open = true
	_merchant_data = data
	_merchant_panel.buy_label = data.shop_label
	_merchant_panel.clear_message()
	_rebuild_merchant()
	# 同时开背包（as_companion = true：关交易时会一起收掉）
	_open_bag(false, true)
	_bag_panel.set_slot_focus_enabled(true)     # 交易时背包也要能点/能键盘选（要卖东西）
	_set_focus_ring(_merchant_panel.focus_ring())


## 关闭商人面板回游戏。背包若是交易顺手打开的，一起收掉。
func _close_merchant() -> void:
	_shop_open = false
	_merchant_data = null
	_merchant_panel.hide()
	if _bag_with_shop:
		_close_bag()               # 交易结束，配件背包一起收（_bag_with_shop 由它清掉）
	_bag_panel.set_slot_focus_enabled(true)
	_focus_ring.clear()


## 重建货架：sell_pool 优先，留空用 Global.get_all_equipment()。
## 传当前金币与已持有：买不起的格子自动置灰，不需要手动 disabled。
func _rebuild_merchant() -> void:
	if _merchant_data == null:
		return
	var items: Array[ItemBase] = _merchant_data.sell_pool if not _merchant_data.sell_pool.is_empty() \
			else Global.get_all_equipment()
	# 按 sell_types 过滤：商店只上架自己那一类（空 = 不过滤）
	if not _merchant_data.sell_types.is_empty():
		var filtered: Array[ItemBase] = []
		for item in items:
			var eq := item as ItemEquipment
			if eq != null and _merchant_data.sell_types.has(int(eq.equip_type)):
				filtered.append(item)
		items = filtered
	# coins 仍要传：面板靠它判定哪些格子买不起（只是不显示金币）。
	_merchant_panel.show_shop(_merchant_data.display_name, items, Global.coins,
			Global.equipped_weapons)


## 点了「购买」：只把请求转给 GameRoot。
func _on_item_buy_requested(item: ItemBase) -> void:
	item_buy_requested.emit(item)


## 背包格子被点：开了商人就卖（_sell_bag_item），否则穿到背包当前展示的角色身上。
## 分流放在这里而不是 BagPanel："现在是在交易还是换装"是业务状态，界面只负责发请求。
func _on_bag_item_activated(item: ItemBase, bag_index: int) -> void:
	if _shop_open:
		_sell_bag_item(item, bag_index)
		return
	equip_requested.emit(_bag_panel.current_character(), item, bag_index)


## 把背包里的一件东西卖给商人。先让交易面板弹确认框（写清卖价），确认后才走 GameRoot.sell_item()。
## 已有确认框时直接忽略（否则连点两件会把待确认的悄悄换掉）；卖不了只在信息行说原因。
func _sell_bag_item(item: ItemBase, bag_index: int) -> void:
	if _merchant_panel.is_confirm_open():
		return
	var why := GameRoot.item_can_sell(item, Global.equipped_weapons)
	if not why.is_empty():
		_bag_panel.show_message("（%s）" % why)
		return
	_merchant_panel.ask_sell(item, GameRoot.item_sell_price(item), bag_index)


## 点了已穿装备栏：把脱装备请求转给 GameRoot（目标角色 = 背包当前展示的人）。
## 能不能脱由 GameRoot.unequip_slot() 判，成功后回调 notify_bag_changed()。
func _on_bag_unequip_requested(slot_type: int) -> void:
	unequip_requested.emit(_bag_panel.current_character(), slot_type)


## 卖出确认框点了「确定」：转给 GameRoot。
func _on_item_sell_requested(item: ItemBase, bag_index: int) -> void:
	item_sell_requested.emit(item, bag_index)


## 确认框开关 → 同步背包格子的键盘焦点（模态期间不让方向键跑到背包上按 E）。
func _on_merchant_confirm_changed(open: bool) -> void:
	_bag_panel.set_slot_focus_enabled(not open)


## 金币/背包变化后刷新（GameRoot 买卖成功后调用；失败也调，用来显示原因）。
## 参数 message：非空时写进商人面板提示行。
## 为什么 deferred 重建：调用链多半来自按钮 pressed，立刻 remove_child 会把正在发信号的按钮摘掉。
## ⚠ 交易中不要同步背包焦点（_sync_bag_focus）：焦点归交易窗口，否则玩家挑货时焦点乱飞。
func notify_shop_changed(message := "") -> void:
	refresh_coins()
	if _bag_open:
		_rebuild_bag.call_deferred()
		if not _shop_open:
			_sync_bag_focus.call_deferred()
	if not _shop_open:
		return                       # 商人面板没开就只刷新金币，消息没地方显示（丢掉）
	if not message.is_empty():
		_merchant_panel.show_message(message)
	_rebuild_merchant.call_deferred()
	_sync_merchant_focus.call_deferred()


## 刷新商店后更新焦点环，保持玩家现在选中的控件。
func _sync_merchant_focus() -> void:
	if _shop_open and _merchant_panel != null:
		_set_focus_ring(_merchant_panel.focus_ring(), false)


## 背包/装备变化后刷新（GameRoot 穿脱装备后调用；失败也调，用来显示原因）。
## 参数 message：非空时写进背包信息行。
## 副作用：余额；背包开着则重建方格/装备栏并同步焦点环；属性面板开着也刷新（装备加成要跟着变）。
func notify_bag_changed(message := "") -> void:
	refresh_coins()
	_refresh_weapon_visuals()
	if _stats_open:
		# 属性面板直接读 GameRoot/UnitStats，数据已经变了，重建一次就能看到新装备
		_stats_panel.refresh.call_deferred()
	if not _bag_open:
		return
	if not message.is_empty():
		_bag_panel.show_message(message)
	_rebuild_bag.call_deferred()
	if _shop_open:
		# 交易时也能脱下（脱下来就能卖）：货架的"持×n"要跟着变，所以货架也重建
		_rebuild_merchant.call_deferred()
	else:
		_sync_bag_focus.call_deferred()


## 装备/卸下后就地更新外观，不重建角色，不打断跑步或改变站位。
## 手持武器：挂在立绘 Sprite2D 下，坐标用**立绘本地像素**，
## 所以立绘整体缩放时武器自动跟着走，位置不会跑。
var _weapon_spr: Sprite2D = null
var _weapon_pivot: Node2D = null
## 手持武器在立绘上的位置（立绘本地像素，原点 = 贴图中心）。
## 减小横向偏移可让握把靠近角色身体。
## ⚠ 手持图已经把「握把」对齐到枢轴，所以这里只要填手心位置，不要再加偏移。
@export var weapon_hand_offset := Vector2(110, -5)
## 武器倾斜角度（度）。正数=向右倒，负数=向左倒。
## 武器绕**握把**旋转，所以负角度会把刀尖甩到角色左边，看起来像武器在左边。
@export var weapon_angle_deg := -30.0
## 武器缩放（256 图标 × 这个值）
@export var weapon_scale := 2.5


func _refresh_weapon_visuals() -> void:
	# 地图上的队友独立刷新，不受队长是否有武器影响。
	for companion in _companions:
		if not is_instance_valid(companion):
			continue
		var companion_body := companion.get_node_or_null("Sprite") as Sprite2D
		var cs: UnitStats = companion.get_meta("character") if companion.has_meta("character") else null
		if companion_body != null and cs != null:
			_attach_held_weapon(companion_body, cs)
	var leader := _leader_stats()
	var item = null
	if leader != null:
		item = GameRoot.equipment_in(leader, ItemBase.EquipType.WEAPON)
	if item == null or item.item_icon == null:
		HeldWeaponFx.hide_weapon(_weapon_spr)
		return
	# 枢轴放在手心：转枢轴 = 绕握把转，握把永远在手上
	if _weapon_pivot == null:
		_weapon_pivot = Node2D.new()
		_weapon_pivot.name = "WeaponPivot"
		# 手心在贴图像素 (352, 330)，贴图 403x670 → 相对中心 (150, -5)
		player_sprite.add_child(_weapon_pivot)
	if _weapon_spr == null:
		_weapon_spr = Sprite2D.new()
		_weapon_spr.name = "Weapon"
		_weapon_spr.centered = false
		_weapon_spr.z_index = 0
		_weapon_pivot.add_child(_weapon_spr)
	# ⚠ 每次刷新都要重设：枢轴节点是复用的，只在创建时设的话改参数不生效
	_weapon_pivot.show_behind_parent = true
	_weapon_pivot.position = HeldWeaponFx.weapon_hand_position(
			player_sprite, weapon_hand_offset, HeldWeaponFx.HAND_INSET_PIXELS)
	_weapon_pivot.rotation = deg_to_rad(_weapon_angle_for(item))

	var tex2 := HeldWeaponFx.held_texture(item)
	_weapon_spr.texture = tex2
	# 按「手持图的握把点」对位 + 长度 = 立绘高 × 类型比例
	var body_h2 := float(player_sprite.texture.get_height()) if player_sprite.texture != null else 670.0
	var th := body_h2 * HeldWeaponFx.held_ratio(item)
	var kk := th / maxf(1.0, float(tex2.get_height()))
	_weapon_spr.set_meta("target_h", th)
	_weapon_spr.scale = Vector2(kk, kk)
	_weapon_spr.position = -HeldWeaponFx.HELD_GRIP * kk
	_weapon_spr.visible = true
	# 按品质套光效（外发光 + 5 帧光环 + 粒子）
	HeldWeaponFx.apply(_weapon_spr, int(item.item_tier), item)



## 刷新背包及属性面板的焦点环，保持玩家现在选中的控件。
func _sync_bag_focus() -> void:
	if _bag_open and not _shop_open and _bag_panel != null:
		_set_focus_ring(_combined_ring(), false)


## 用 Global.coins 刷新金币显示。⚠ 地图上没有金币标签了，这里只同步背包信息行；金币真值始终在 Global.coins。
func refresh_coins() -> void:
	if _bag_panel != null:
		_bag_panel.refresh_coins()


## 设置焦点环并聚焦第一个。⚠ 调用前浮层必须已经 show()：grab_focus() 对隐藏控件静默失败，键盘会整片失灵。
## 更新键盘焦点环（W/S 循环切换用）。
## 参数 grab：是否立刻把焦点抓到环里第一个控件。
##   ⚠ 商人面板买完东西重建货架时要用 grab = false —— 面板自己会把焦点
##     抓回"刚才买的那件商品"（见 MerchantPanel._restore_focus），
##     这里再抓一次就会把它覆盖成第一格，看起来就是"买完光标跳回最前面"。
func _set_focus_ring(controls: Array[Control], grab := true) -> void:
	_focus_ring = controls
	if grab and not _focus_ring.is_empty():
		_focus_ring[0].grab_focus()


## 在焦点环里前后循环（W/S）。实现在 Global.step_focus()，与主菜单共用。
func _step_focus(step: int) -> void:
	Global.step_focus(self, _focus_ring, step)


## 按下焦点上的按钮（E）。实现在 Global.activate_focused()。
func _activate_focused() -> void:
	Global.activate_focused(self)


## 浮层键盘操作：W/S 换焦点、E 确认。返回 true = 事件已被消费（调用方要 set_input_as_handled）。
## 方向键/Enter/空格在更早的 GUI 阶段就被焦点系统吃掉，这里收不到，也不会"按一次跳两格"。
func _overlay_nav(event: InputEvent) -> bool:
	if event.is_action_pressed("move_up"):
		_step_focus(-1)
		return true
	if event.is_action_pressed("move_down"):
		_step_focus(1)
		return true
	if _is_interact_event(event):
		_activate_focused()
		return true
	return false


## 收集容器里所有可点按钮（按视觉顺序），实现在 Global.collect_focusable()（与主菜单共用，置灰的不进环）。
func _collect_focusable(root: Node) -> Array[Control]:
	return Global.collect_focusable(root)


## 打开某个 NPC 的对话/传送面板（调用方保证 npc 非 null）。
## 副作用：_panel_open = true（冻住走动）；按 resolve_action() 铺按钮；panel.show() 后设焦点。
## 坑：grab_focus() 对隐藏控件无效，所以必须先 show() 再设焦点，否则键盘整片失灵且无报错。
## 坑：remove_child 后 queue_free 是刻意的 —— 只 queue_free 节点会活到帧末，布局这一帧还看得到。
func _open_panel(npc: WorldNPC) -> void:
	# 商人不用小对话框：44 件武器塞不进 600×460，直接开带滚动的大面板，且**不置 _panel_open**。
	# 分流放这里：_unhandled_input 只管"按 E 交互"，用哪种面板是交互类型的事。
	if resolve_action(npc.data) == MapNPC.Action.SELL_WEAPONS:
		_open_merchant(npc.data)
		return

	_panel_open = true
	_panel_npc = npc
	panel_name.text = npc.data.display_name
	portrait_art.texture = npc.data.texture
	panel_portrait.visible = portrait_art.texture != null
	panel_dialogue.text = npc.data.dialogue
	_rebuild_panel_buttons()
	# 顺序很重要：先 show() 再设焦点（grab_focus 对隐藏控件静默失败，键盘会失灵且无报错）。
	panel.show()
	_set_focus_ring(_collect_focusable(panel_buttons))


## 按当前 NPC 的交互类型重建按钮区（每次打开面板、招募成功后都调）。
## 一个按钮都不铺也是合法状态（TALK），面板只显示台词，靠「再想想」关闭。
func _rebuild_panel_buttons() -> void:
	for child in panel_buttons.get_children():
		panel_buttons.remove_child(child)
		child.queue_free()
	if _panel_npc == null:
		return
	match resolve_action(_panel_npc.data):
		MapNPC.Action.RECRUIT_PARTY:
			_build_recruit_buttons(_panel_npc.data)
		MapNPC.Action.JOIN_SECT:
			_build_sect_buttons(_panel_npc.data)
		MapNPC.Action.TELEPORT:
			_build_teleport_buttons(_panel_npc.data)
		MapNPC.Action.TRIAL:
			_build_trial_buttons(_panel_npc.data)
		_:
			# SELL_WEAPONS 正常走不到这里（商人在 _open_panel() 就分流了）；
			# 剩下的都是纯对话 NPC，不需要额外的操作说明。
			pass
	for child in panel_buttons.get_children():
		if child is Button:
			var button := child as Button
			button.size_flags_horizontal = Control.SIZE_FILL
			button.custom_minimum_size = Vector2(0, PANEL_OPTION_HEIGHT)
			button.add_theme_font_size_override("font_size", PANEL_OPTION_FONT)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.theme_type_variation = &"PaperPrimary"
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_fit_panel_height()


## 限制卷轴高度，长台词和选项在 ScrollContainer 内仍可访问。
func _fit_panel_height() -> void:
	if not _panel_open:
		return
	var margin := panel.get_node(^"Margin") as MarginContainer
	var column := margin.get_node(^"VBox") as VBoxContainer
	var chrome := float(margin.get_theme_constant("margin_top") + margin.get_theme_constant("margin_bottom"))
	chrome += close_button.get_combined_minimum_size().y + column.get_theme_constant("separation")
	var available := get_viewport_rect().size.y * 0.85
	var total := clampf(panel_content.get_combined_minimum_size().y + chrome,
			minf(PANEL_MIN_HEIGHT, available), available)
	panel.offset_top = -(total + PANEL_BOTTOM_MARGIN)
	panel.offset_bottom = -PANEL_BOTTOM_MARGIN


## 把 MapNPC.Action.AUTO 解析成"具体会干什么"：有 destinations 就是 TELEPORT，否则 TALK。
## 静态函数："这条老规则"只写在这里一份，老的 .tres 不用改就能继续用。
static func resolve_action(data: MapNPC) -> MapNPC.Action:
	if data == null:
		return MapNPC.Action.TALK
	if data.action != MapNPC.Action.AUTO:
		return data.action
	return MapNPC.Action.TELEPORT if not data.destinations.is_empty() else MapNPC.Action.TALK


## 试炼 NPC 的点击区域跟随立绘位置与地图缩放。
func _trial_npc_at(world_point: Vector2) -> WorldNPC:
	for npc in _npcs:
		if not is_instance_valid(npc) or not npc.is_visible_in_tree() or npc.data.action != MapNPC.Action.TRIAL:
			continue
		var sprite := npc.sprite
		if sprite.visible and sprite.get_rect().has_point(sprite.to_local(world_point)):
			return npc
	return null


func _build_trial_buttons(data: MapNPC) -> void:
	var has_party := GameRoot.deployed_count(deployed) > 0
	if not has_party:
		_add_panel_note("请先在队伍中安排出战成员。")
	var buttons: Container = panel_buttons
	if data.trial_stages.any(func(stage: TrialStage): return stage != null and stage.is_dummy_practice()):
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override(&"h_separation", 8)
		grid.add_theme_constant_override(&"v_separation", 6)
		panel_buttons.add_child(grid)
		buttons = grid
	for stage in data.trial_stages:
		if stage == null:
			continue
		var button := Button.new()
		button.text = stage.option_text()
		button.tooltip_text = stage.lineup_text()
		button.disabled = not has_party or not stage.has_lineup()
		button.pressed.connect(_on_trial_pressed.bind(stage))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(button)


func _on_trial_pressed(stage: TrialStage) -> void:
	SoundManager.play_sound(SoundManager.Sound.UI)
	_close_panel()
	trial_requested.emit(stage)


## 铺传送按钮。
func _build_teleport_buttons(data: MapNPC) -> void:
	if data.destinations.is_empty():
		_add_panel_note("（这个 NPC 目前不送人去别处）")
		return
	for dest_id in data.destinations:
		var button := Button.new()
		# 显示名优先查 _map_names；查不到（例如指向了一张没进 main.tscn 的地图）就退化成 id 本身。
		button.text = "%s %s" % [data.teleport_label, _map_names.get(dest_id, dest_id)]
		button.pressed.connect(_on_destination_pressed.bind(dest_id))
		panel_buttons.add_child(button)


## 铺招募按钮：每人一个，已在团队/团队已满的置灰。底部补一行团队摘要。
## 候选来源 recruit_pool 优先，留空问 Global 要目录扫描结果。
## 招募是往**团队**里加人（上阵由队伍管理面板决定），所以这里判的是"已在团队中"。
func _build_recruit_buttons(data: MapNPC) -> void:
	var candidates := _recruit_candidates(data)
	if candidates.is_empty():
		_add_panel_note("（没有可招募的队友：Global.RECRUIT_DIR 里没扫到 UnitStats）")
		return
	var count := GameRoot.party_count(_party)
	var team_full := GameRoot.MAX_TEAM_SIZE > 0 and count >= GameRoot.MAX_TEAM_SIZE
	for stats in candidates:
		var joined := GameRoot.party_has(_party, stats)
		var button := Button.new()
		if joined:
			button.text = "%s（已在团队中）" % stats.name
		elif team_full:
			button.text = "%s（团队已满 %d/%d）" % [stats.name, count, GameRoot.MAX_TEAM_SIZE]
		else:
			button.text = "%s %s   %s" % [data.recruit_label, stats.name, _stats_digest(stats)]
		button.tooltip_text = "%s（%s）\n%s" % [
			stats.name, stats.race_name(), _stats_detail(stats)]
		button.disabled = joined or team_full
		if not button.disabled:
			button.pressed.connect(_on_recruit_pressed.bind(stats))
		panel_buttons.add_child(button)
	_add_panel_note(_party_summary())


## 候选队友：显式 recruit_pool 优先，否则用 Global 的目录扫描（Global 那边有缓存）。
func _recruit_candidates(data: MapNPC) -> Array[UnitStats]:
	if not data.recruit_pool.is_empty():
		return data.recruit_pool
	return Global.get_recruitable_players()


## 一行属性摘要（招募按钮用）：种族 + 最影响选择的 3 项，避免按钮文字过长。
## 数值格式化统一走 Global.format_stat()，和队伍管理面板显示一致。
func _stats_digest(stats: UnitStats) -> String:
	var d := GameRoot.derived_stats(stats)
	return "%s · HP %s · 攻 %s · 速 %s" % [
		stats.race_name(),
		Global.format_stat(d["hp"]),
		Global.format_stat(d["damage"]),
		Global.format_stat(d["speed"]),
	]


## 招募按钮的 tooltip：完整一点的派生数值（都用 GameRoot.derived_stats 的口径）。
func _stats_detail(stats: UnitStats) -> String:
	var d := GameRoot.derived_stats(stats)
	return "HP %s / 伤害 %s / 防御 %s / 速度 %s / 格挡值 %s" % [
		Global.format_stat(d["hp"]),
		Global.format_stat(d["damage"]),
		Global.format_stat(d["defense"]),
		Global.format_stat(d["speed"]),
		Global.format_stat(d["block_value"]),
	]


## 面板底部摘要：团队人数 + 上阵人数 + 成员名单（让"团队很多人、只上阵 5 个"在招募时也可见）。
func _party_summary() -> String:
	var names := GameRoot.party_names_of(_party)
	var body := "、".join(names) if not names.is_empty() else "（空）"
	return "团队 %d 人（上阵 %d/%d）：%s" % [
		GameRoot.party_count(_party), GameRoot.party_count(deployed),
		GameRoot.MAX_DEPLOYED, body]


## 往按钮区加一行不可点击的说明文字。
## ⚠ 不要开 autowrap：Label 拿到真实宽度前算最小尺寸会按"每个字一行"报巨大高度，
##   而 _fit_panel_height() 正是按最小高度撑面板的，会被假高度带跑（实测能撑到 1013px）。
func _add_panel_note(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 18)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = true
	panel_buttons.add_child(label)


## 招募按钮回调：播 UI 音效 + emit recruit_requested，只发请求，判定在 GameRoot。
## 刻意不关面板：玩家要能连着招第二个，也才能看到按钮变成"已在队伍中"。
func _on_recruit_pressed(stats: UnitStats) -> void:
	SoundManager.play_sound(SoundManager.Sound.UI)
	recruit_requested.emit(stats)


## 铺拜师按钮：团队名册每人一行，按"种族能不能拜 / 是否已有门派"决定是否可点。
## 整支团队都铺出来（而不是只铺能拜的）：玩家需要看见"为什么他不能拜"。
## 规则委托给 GameRoot.can_join_sect()，这里不自己判种族。
func _build_sect_buttons(data: MapNPC) -> void:
	var sect_id := data.sect_id
	if not Global.is_sect(sect_id):
		_add_panel_note("（这个掌门没配门派：MapNPC.sect_id 要填 Global.SECTS 的键）")
		return
	var sect_name := Global.sect_name(sect_id)
	# 不再重复门派介绍和"团队 X 人"：台词行已是掌门的话，下面直接是每个队员的按钮。
	if _party.is_empty():
		_add_panel_note("（团队里还没有人，先去招募队友）")
		return
	for member in _party:
		if member == null:
			continue
		var current := GameRoot.sect_of(member)
		var why := GameRoot.can_join_sect(member, sect_id)
		var button := Button.new()
		if not current.is_empty():
			# 已经有门派（含"已经是本门"）：置灰，写明他现在归谁
			button.text = "%s（%s）· 已入%s" % [member.name, member.race_name(),
					Global.sect_name(current)]
		elif not why.is_empty():
			# 种族不符：置灰，直接写在按钮上（完整理由在 tooltip 里）
			button.text = "%s（%s）· %s不收%s" % [member.name, member.race_name(),
					sect_name, member.race_name()]
		else:
			button.text = "拜入%s · %s（%s）" % [sect_name, member.name, member.race_name()]
		button.tooltip_text = why if not why.is_empty() else "%s拜入%s" % [member.name, sect_name]
		button.disabled = not why.is_empty()
		if not button.disabled:
			button.pressed.connect(_on_sect_join_pressed.bind(member, sect_id))
		panel_buttons.add_child(button)


## 拜师按钮回调：播 UI 音效 + emit sect_join_requested，只发请求（能不能拜由 GameRoot 判）。
## 不关面板：玩家要看到按钮变成"已入 XX"，也可能接着给另一个人拜同门。
func _on_sect_join_pressed(character: UnitStats, sect_id: String) -> void:
	SoundManager.play_sound(SoundManager.Sound.UI)
	sect_join_requested.emit(character, sect_id)


## 拍一张"只有地图"的画面，给战斗当背景：临时隐藏 NPC / 玩家 / 整个 UI 层，抓完立刻恢复。
## 返回值：viewport 截图（Image）；headless / 拿不到画面时返回 null（调用方退回绿底）。
## 坑：必须等 frame_post_draw 才抓，否则抓到的是"还没隐藏"的上一帧；恢复用同一份列表，别漏。
## 为什么不用裸 `await RenderingServer.frame_post_draw`：headless / 最小化时可能永远不触发，会卡住进战斗。
##   这里挂一次性连接 + 最多等 PHOTO_WAIT_FRAMES 帧兜底。
func capture_map_photo() -> Image:
	# headless（--headless 跑测试）没有渲染设备，读 viewport 贴图会报 "Parameter t is null"：直接放弃。
	if DisplayServer.get_name() == "headless":
		return null
	# CanvasLayer 不是 CanvasItem，不能塞进同一个类型数组；UI 层单独记。
	var hidden: Array[CanvasItem] = []
	var hidden_layer: CanvasLayer = null
	for npc in _npcs:
		if is_instance_valid(npc) and npc.visible:
			npc.visible = false
			hidden.append(npc)
	if player != null and player.visible:
		player.visible = false
		hidden.append(player)
	# 跟随的队友小人（_companions）不是 Player 的子节点，必须单独隐藏，否则会留在战斗背景里。
	for companion in _companions:
		if is_instance_valid(companion) and companion.visible:
			companion.visible = false
			hidden.append(companion)
	# 传送光圈同理：它是 WorldMap 的直接子节点，不是 NPC/玩家，漏掉就会被拍进战斗背景。
	for portal in _portals:
		if is_instance_valid(portal) and portal.visible:
			portal.visible = false
			hidden.append(portal)
	if ui_layer != null and ui_layer.visible:
		ui_layer.visible = false
		hidden_layer = ui_layer

	_photo_drawn = false
	RenderingServer.frame_post_draw.connect(_on_photo_drawn, CONNECT_ONE_SHOT)
	for i in PHOTO_WAIT_FRAMES:
		if _photo_drawn:
			break
		await get_tree().process_frame
	if RenderingServer.frame_post_draw.is_connected(_on_photo_drawn):
		RenderingServer.frame_post_draw.disconnect(_on_photo_drawn)

	var texture := get_viewport().get_texture()
	var img: Image = texture.get_image() if texture != null else null
	for node in hidden:
		if is_instance_valid(node):
			node.visible = true
	if hidden_layer != null:
		hidden_layer.visible = true
	if img == null or img.is_empty():
		return null
	return img


## frame_post_draw 的一次性回调（只置标志，真正的截图在 capture_map_photo 里做）。
func _on_photo_drawn() -> void:
	_photo_drawn = true


## 门派变化后刷新（GameRoot 拜师成功/失败后调用）。参数 message 非空时走顶部一行弹窗。
## 副作用：NPC 面板开着 → 重建按钮区与焦点环；属性面板开着 → 刷新（种族 · 门派那行要变）。
func notify_sect_changed(message := "") -> void:
	if _panel_open:
		_rebuild_panel_buttons()
		_set_focus_ring(_collect_focusable(panel_buttons))
	if not message.is_empty():
		show_toast(message)
	if _stats_open:
		_stats_panel.refresh.call_deferred()


## 队伍变化后刷新（GameRoot 招募/移除成功后调用；失败也调，用来显示原因）。
## 参数 message 非空时：NPC 面板开着走 show_toast，队伍面板开着写进它的提示行，都没开则丢掉。
## 为什么两个面板都管：招募在 NPC 面板、移除在队伍面板，但数据只有 GameRoot 一份，刷新点也只有一个。
## 为什么 deferred：整条链从按钮 pressed 发起，立刻 remove_child 会摘掉正在发信号的按钮。
func notify_party_changed(message := "") -> void:
	if _panel_open:
		_rebuild_panel_buttons()
		# 重建后按钮是新节点，焦点环必须跟着换（否则 W/S 会在已释放的旧按钮上打转）。
		_set_focus_ring(_collect_focusable(panel_buttons))
	# 结果回执统一走顶部一行弹窗（1.5s 淡出），不写进 NPC 台词行、也不打扰队伍管理面板
	if not message.is_empty() and not _party_open:
		show_toast(message)
	if _party_open:
		if not message.is_empty():
			_party_panel.show_message(message)
		_refresh_party_panel.call_deferred()
	elif _party_lineup != null and _party_lineup.visible:
		_party_lineup.refresh(deployed)
	# 上阵名单变了 → 地图上的跟随队伍跟着变；deferred 理由同上。
	_rebuild_companions.call_deferred()
	_refresh_initial_battle_stats()
	# 队长（上阵第一位）换人 → 地图上操控的立绘/3D 头像也要跟着换。
	var new_leader := _leader_stats()
	var new_key := GameRoot.character_key(new_leader) if new_leader != null else ""
	if new_key != _leader_key:
		_leader_key = new_key
		_refresh_player_avatar.call_deferred()

func _refresh_initial_battle_stats() -> void:
	var names := GameRoot.party_names_of(deployed)
	if names.is_empty():
		var leader := _leader_stats()
		if leader != null:
			names.append(leader.name)
	battle_stats.set_initial_roster(names)


## 关闭对话面板（「再想想」按钮与 Esc 都走这里）。
## 不清理 panel_buttons：下次 _open_panel() 会重建，且隐藏父节点下的旧按钮不可见也不接收输入。
func _close_panel() -> void:
	_panel_open = false
	_panel_npc = null
	_focus_ring.clear()
	panel.hide()


## 选了传送目的地：播 UI 音效、关面板、emit travel_requested。
## 本节点不切场景：切场景/淡入淡出/记住位置都是 GameRoot 的活。
func _on_destination_pressed(map_id: String) -> void:
	SoundManager.play_sound(SoundManager.Sound.UI)
	_close_panel()
	travel_requested.emit(map_id)


## 「进入战斗」：播 UI 音效 + emit battle_requested。
func _on_battle_pressed() -> void:
	SoundManager.play_sound(SoundManager.Sound.UI)
	battle_requested.emit(false)


## 「返回主菜单」：播 UI 音效 + emit back_to_title_requested。
func _on_back_pressed() -> void:
	SoundManager.play_sound(SoundManager.Sound.UI)
	back_to_title_requested.emit()


## 调试（F1）：把鼠标位置换算成地图归一化坐标打出来，填 spawn_point / NPC.position 用。
## ⚠ 依赖本节点无位移/缩放；若以后给 WorldMap 加 position/scale，这里要先转回本地坐标。
func _debug_print_normalized() -> void:
	if _map_size == Vector2.ZERO:
		return
	var normalized := get_global_mouse_position() / _map_size
	print("[WorldMap] %s 鼠标归一化坐标: Vector2(%.3f, %.3f)" % [_map.display_name, normalized.x, normalized.y])


## 按武器类型决定装备时的旋转角。
## 爪（6）和扇（3）的图标本身就是最终朝向，转了反而歪，所以保持 0°。
func _weapon_angle_for(item) -> float:
	if item == null:
		return weapon_angle_deg
	var wt := int(item.weapon_type)
	if wt == 3 or wt == 6:
		return 0.0
	return weapon_angle_deg


## 按武器类型决定显示倍率。枪更长，单独放大。
func _weapon_scale_for(item) -> float:
	if item == null:
		return weapon_scale
	if int(item.weapon_type) == 4:      # 枪
		return weapon_scale * 1.25
	return weapon_scale


# ── 自动巡逻 ──

## G 键：开关巡逻。关掉时清掉方向，角色立刻停下。
func toggle_patrol() -> void:
	_patrol_on = not _patrol_on
	Global.patrol_on = _patrol_on      # 存到全局：换图/打完战斗重建也不丢
	# 开/关都弹一条 + 记进消息栏
	if _patrol_on:
		show_toast("开始自动巡逻")
	else:
		show_toast("停止自动巡逻")
	if _patrol_on:
		_patrol_dir = _random_patrol_dir()
		_patrol_turn_left = randf_range(patrol_turn_min, patrol_turn_max)
	else:
		_patrol_dir = Vector2.ZERO
	_refresh_patrol_toggle()


func is_patrolling() -> bool:
	return _patrol_on


func _random_patrol_dir() -> Vector2:
	var choices := [
		Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN,
		Vector2(1, 1).normalized(), Vector2(-1, 1).normalized(),
		Vector2(1, -1).normalized(), Vector2(-1, -1).normalized(),
	]
	return choices[randi() % choices.size()]


## 每帧驱动：换方向 + 把方向交给现有的移动逻辑。
func _update_patrol(delta: float) -> void:
	if not _patrol_on:
		return
	# 锚点迟到一帧记录：toggle 那一刻 player 可能还没摆好
	if not _patrol_anchor_valid:
		if player != null:
			_patrol_anchor = player.position
			_patrol_anchor_valid = true
			_patrol_stuck = 0.0
	# 打开任何面板就自动退出，避免和面板抢输入
	if _ui_open():
		_patrol_on = false
		_patrol_dir = Vector2.ZERO
		_refresh_patrol_toggle()
		return
	_patrol_turn_left -= delta

	if player != null:
		var off := player.position - _patrol_anchor
		# 超出半径：**平滑**朝中心走（用 lerp 而不是每帧直接覆盖），避免方向抖动
		if off.length() > patrol_radius and _patrol_stuck < 0.4:
			_patrol_dir = _patrol_dir.lerp((-off).normalized(), 0.15).normalized()
			_patrol_turn_left = maxf(_patrol_turn_left, 0.4)
			return
		# 已经在半径外、又顶着墙走不动 → 随机换个方向脱困
		if off.length() > patrol_radius:
			_patrol_dir = _random_patrol_dir()
			_patrol_turn_left = randf_range(patrol_turn_min, patrol_turn_max)
			_patrol_stuck = 0.0
			return

	if _patrol_turn_left <= 0.0:
		_patrol_dir = _random_patrol_dir()
		_patrol_turn_left = randf_range(patrol_turn_min, patrol_turn_max)
		_patrol_stuck = 0.0


## 巡逻时想让角色往哪走（ZERO = 交给玩家输入）。_move_player 开头读它。
func _patrol_input() -> Vector2:
	return _patrol_dir if _patrol_on else Vector2.ZERO


## 撞墙检测：位置几乎没变就立刻换方向。
func _patrol_bump() -> void:
	if _patrol_on:
		_patrol_dir = _random_patrol_dir()
		_patrol_turn_left = randf_range(patrol_turn_min, patrol_turn_max)


# ── 顶部提示条 ──

func _ensure_patrol_toggle() -> void:
	if _patrol_toggle != null:
		return
	var btn := Button.new()
	btn.name = "PatrolToggle"
	btn.text = "开始巡逻  G"
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.anchor_left = 0.5
	btn.anchor_right = 0.5
	btn.anchor_top = 0.0
	btn.anchor_bottom = 0.0
	btn.offset_left = -95.0
	btn.offset_right = 95.0
	btn.offset_top = 16.0
	btn.offset_bottom = 64.0

	btn.theme = Paper.THEME
	btn.theme_type_variation = &"PaperPatrol"
	btn.add_theme_font_size_override("font_size", 18)
	btn.pressed.connect(_on_patrol_toggle_pressed)

	ui_layer.add_child(btn)
	_patrol_toggle = btn
	_refresh_patrol_toggle()


## 在同一个按钮上显示巡逻状态和 G 键入口。
func _refresh_patrol_toggle() -> void:
	if _patrol_toggle == null:
		return
	_patrol_toggle.text = "停止巡逻  G" if _patrol_on else "开始巡逻  G"
	_patrol_toggle.theme_type_variation = &"PaperPatrolActive" if _patrol_on else &"PaperPatrol"


func _on_patrol_toggle_pressed() -> void:
	toggle_patrol()




## 往左下角消息栏推一条（全局唯一一份，挂在 Global 上）。
func _push_msg_log(text: String) -> void:
	Global.push_log(text)
