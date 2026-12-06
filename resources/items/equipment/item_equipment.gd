## ItemEquipment —— 装备道具（头盔 / 武器 / 腰带 / 项链 / 衣服 / 鞋子）
##
## ItemBase 的子类：只读数据，字段在 resources/items/equipment/**/item_*.tres 里烘好（资源级随机，不是运行期随机）。
## 读它的人：BagPanel（背包/装备栏）、MerchantPanel（货架价）、hover_item_card（get_description）、GameRoot.equip_item。
## 「谁穿着什么」不在本类里：存在 Global.equipment_by_character（每个角色一套），背包内容在 Global.equipped_weapons。
## equip_type 从 ItemBase 继承，每个 .tres 必须填对（NONE = 不能装备，equip_item() 会拒绝）。
## 属性口径与 UnitStats 一致：attack / defense / health / speed 是整数直接加；crit_chance 是**百分数语义**（5 = +5%）。
## **已接入**：GameRoot.derived_stats() 会把身上所有装备累加进派生值（面板与战斗都读它）。
##   物伤（attack）只加「伤害」一栏，法伤（spell_damage）只加「法伤」一栏 —— 两者各自独立，
##   不再 1:1 双加（武器两栏的数值都按「总伤区间」给的，双加会直接翻倍）。
##   defense/health/speed/crit_chance 各加各的。
##   加新字段时：ItemEquipment 加 @export + derived_stats() 里对应叠加 + equipment_bonus() 里累加，三处都要改。
extends ItemBase
class_name ItemEquipment

const MAIN_STAT_COLOR := "#e5ee4c"
const BASE_STAT_COLOR := "#53a6cf"
const AFFIX_COLOR := "#cd81c8"

## 各部位的固定主属性字段（预览时只有这些是确定的，其余都算随机词条）。
const SLOT_MAINS := {
	1: ["defense", "mana"],                    # 头盔
	5: ["defense", "health"],                  # 衣服
	3: ["health", "defense"],                  # 腰带
	6: ["speed", "defense"],                   # 鞋子
	7: ["attack", "spell_damage"],             # 戒指
	4: ["attack", "spell_damage"],             # 项链
	8: ["attack", "spell_damage"],             # 耳饰
	2: ["attack", "spell_damage"],             # 武器
}

## 各部位的稀有词条池（购买时从这里随机抽）。
## 攻击位（武器 / 项链 / 戒指 / 耳饰）只出攻击类；防御位（头盔 / 衣服 / 腰带 / 鞋子）只出防御类。
const RARE_POOL := {
	1: ["affix_health", "affix_mana", "affix_defense", "affix_spell_defense",
			"affix_dodge", "health_pct", "mana_pct", "defense_pct",
			"spell_defense_pct", "dodge_pct", "crit_resist",
			"crit_damage_resist", "seal_resist", "block_value"],             # 头盔
	5: ["affix_health", "affix_defense", "affix_spell_defense", "affix_dodge",
			"health_pct", "mana_pct", "defense_pct", "spell_defense_pct",
			"dodge_pct", "block_value", "crit_damage_resist",
			"crit_resist", "seal_resist"],                                    # 衣服
	3: ["affix_health", "affix_mana", "affix_defense", "affix_spell_defense",
			"affix_dodge", "health_pct", "mana_pct", "defense_pct",
			"spell_defense_pct", "dodge_pct", "block_value",
			"crit_resist"],                                                   # 腰带
	6: ["affix_defense", "affix_speed", "affix_dodge", "speed_pct",
			"dodge", "dodge_pct", "defense_pct", "crit_resist"],              # 鞋子
	7: ["affix_attack", "affix_spell_damage", "affix_speed", "physical_pct",
			"spell_pct", "speed_pct", "crit_chance", "crit_damage_bonus",
			"seal_hit", "healing", "healing_pct"],                           # 戒指
	4: ["affix_attack", "affix_spell_damage", "affix_speed", "physical_pct",
			"spell_pct", "speed_pct", "crit_chance", "crit_damage_bonus",
			"seal_hit", "healing", "healing_pct"],                           # 项链
	8: ["affix_attack", "affix_spell_damage", "affix_speed", "physical_pct",
			"spell_pct", "speed_pct", "crit_chance", "crit_damage_bonus",
			"seal_hit", "healing", "healing_pct"],                           # 耳饰
	2: ["affix_attack", "affix_spell_damage", "affix_speed", "physical_pct",
			"spell_pct", "speed_pct", "crit_chance", "crit_damage_bonus",
			"seal_hit", "healing", "healing_pct"],                           # 武器
}
## 只收「纯稀有词条」：不含 attack/spell_damage/mana/spell_defense/speed，
## 那几个是别部位的固定主属性，混进词条池会和主属性重复计算。
## 平坦类词条（其余按百分比处理）；带 affix_ 前缀的是图片里的“固定数值”词条。
const RARE_FLAT := ["block_value", "dodge", "healing",
		"affix_attack", "affix_spell_damage", "affix_speed",
		"affix_health", "affix_mana", "affix_defense",
		"affix_spell_defense", "affix_dodge", "affix_block"]



## 武器类型：0=不是武器，1 剑 / 2 刀 / 3 扇 / 4 枪 / 5 杖 / 6 爪。
## 商人面板按它给武器再分一次页签；非武器保持 0。
@export var weapon_type := 0

## 武器类型名（页签与提示卡用）。0 返回空串。
const WEAPON_TYPE_NAMES := ["", "剑", "刀", "扇", "枪", "杖", "爪"]


## 武器类型值 → 中文名；0 或越界返回空串。
static func weapon_type_name(value: int) -> String:
	if value <= 0 or value >= WEAPON_TYPE_NAMES.size():
		return ""
	return WEAPON_TYPE_NAMES[value]

## 装备条件：穿戴所需等级（提示卡上显示为「等级 X」）。
@export var req_level := 0
## 装备角色：限定可穿戴的角色名，逗号分隔；空串 = 不限（只有武器会填）。
@export var req_characters := ""

## 是否已经掷过骰。false = 商店里的模板，属性卡显示区间；true = 已入包的实物。
@export var rolled := false

## 攻击（整数，加到 UnitStats.damage 上的点数）。
@export var attack := 0
## 防御（整数，减伤用；Battle 还没有减伤公式，先作为展示/预留字段）。
@export var defense := 0
## 生命上限（整数，加到 UnitStats.health 上的点数）。
@export var health := 0
## 暴击率加成，**百分数语义**（5 表示 +5%）。
@export var crit_chance := 0.0
## 速度（整数，加到 UnitStats.speed 上的点数）。
@export var speed := 0

# ── 白品质固定主属性（按部位在生成时填入）──
## 法伤（整数）。attack 走「伤害+法伤双加」，这个只加法伤一栏。
@export var spell_damage := 0
## 法防（整数）。
@export var spell_defense := 0
## 魔法上限（整数）。
@export var mana := 0

# ── 蓝品质双加：五项基础属性（加到角色的基础属性点里）──
@export var attr_con := 0
@export var attr_mag := 0
@export var attr_str := 0
@export var attr_end := 0
@export var attr_agi := 0

# ── 高级稀有词条（紫/粉/橙品质逐级追加）──
## 躲避。
@export var dodge := 0.0
## 格挡值。
@export var block_value := 0.0
## 封印命中率，百分数语义。
@export var seal_hit := 0.0
## 抵抗封印，百分数语义。
@export var seal_resist := 0.0
## 抗暴率，百分数语义。
@export var crit_resist := 0.0
## 暴击伤害加成，百分数语义。
@export var crit_damage_bonus := 0.0
## 爆伤减免，百分数语义。
@export var crit_damage_resist := 0.0
## 治疗量。
@export var healing := 0.0
## 治疗量百分比。
@export var healing_pct := 0.0
## 魔法上限百分比。
@export var mana_pct := 0.0
## 法防百分比。
@export var spell_defense_pct := 0.0
## 躲避百分比。
@export var dodge_pct := 0.0

# ── 图片里的“固定数值”词条（affix_ 前缀，和主属性分开，避免 roll 时清掉主属性）──
## 伤害增加固定数值（只加物理伤害）。
@export var affix_attack := 0
## 法伤增加固定数值。
@export var affix_spell_damage := 0
## 速度增加固定数值。
@export var affix_speed := 0
## 气血增加固定数值。
@export var affix_health := 0
## 魔法增加固定数值。
@export var affix_mana := 0
## 防御增加固定数值。
@export var affix_defense := 0
## 法防增加固定数值。
@export var affix_spell_defense := 0
## 躲避增加固定数值。
@export var affix_dodge := 0
## 格挡值增加固定数值。
@export var affix_block := 0

# ── 百分比词条（对派生值做乘算，百分数语义）──
## 气血上限百分比。
@export var health_pct := 0.0
## 防御百分比。
@export var defense_pct := 0.0
## 速度百分比。
@export var speed_pct := 0.0
## 物伤百分比。
@export var physical_pct := 0.0
## 法伤百分比。
@export var spell_pct := 0.0

@export_group("3D 武器外观")
## 武器场景以握柄为原点，局部 +Y 指向剑尖；不配置时不显示手持模型。
@export var weapon_scene: PackedScene
## 相对右手骨骼的握点、旋转及缩放，用于校准武器美术资源。
@export var weapon_position := Vector3.ZERO
@export var weapon_rotation_degrees := Vector3.ZERO
@export var weapon_scale := 1.0


## 生成属性卡上的 BBCode 富文本：只列**非 0** 项，六项全 0 时返回一句占位，保证卡片不空。
## 参数：无（读自身字段）。返回值：BBCode 字符串，hover_item_card 直接丢给 RichTextLabel；纯函数无副作用。
## 属性卡开头的「装备说明」段：文案 + 空行 + 分隔线。已掷骰与未掷骰共用。
## 返回：RichTextLabel 用的 BBCode 行数组；没有文案时只有分隔线。
func _flavor_lines() -> Array[String]:
	var lines: Array[String] = []
	if not item_flavor.is_empty():
		lines.append("[color=white]%s[/color]" % item_flavor)
		lines.append("")
	lines.append("[color=#6b6152]────────────────[/color]")
	return lines


func get_description() -> String:
	return get_equipment_description()


func get_equipment_description(stat_font_size: int = 0) -> String:
	# 商店里的模板没掷过骰，显示区间；已入包的实物显示真实数值
	var lines: Array[String] = _flavor_lines()
	var stats := _rolled_stat_lines() if rolled else _preview_stat_lines()
	if stats.is_empty():
		lines.append("[color=gray]（这件装备没有属性加成）[/color]")
	else:
		var stat_text := "[b]%s[/b]" % "\n".join(stats)
		if stat_font_size > 0:
			stat_text = "[font_size=%d]%s[/font_size]" % [stat_font_size, stat_text]
		lines.append(stat_text)
	return "\n".join(lines)


func _rolled_stat_lines() -> Array[String]:
	var lines: Array[String] = []

	# ① 固定主属性
	for entry in [[attack, "物伤", ""], [spell_damage, "法伤", ""], [defense, "防御", ""],
			[spell_defense, "法防", ""], [health, "气血", ""], [mana, "魔法", ""], [speed, "速度", ""]]:
		if int(entry[0]) != 0:
			lines.append("[color=%s]%s +%d[/color]" % [MAIN_STAT_COLOR, entry[1], int(entry[0])])

	# ② 蓝品质双加基础属性
	for pair in [[attr_con, "体质"], [attr_mag, "魔力"], [attr_str, "力量"],
			[attr_end, "耐力"], [attr_agi, "敏捷"]]:
		if int(pair[0]) != 0:
			lines.append("[color=%s]%s +%d[/color]" % [BASE_STAT_COLOR, pair[1], int(pair[0])])

	# ③ 紫/红/橙 稀有词条
	for entry in [
		[affix_attack, "伤害", ""],
		[affix_spell_damage, "法伤", ""],
		[affix_speed, "速度", ""],
		[affix_health, "气血", ""],
		[affix_mana, "魔法", ""],
		[affix_defense, "防御", ""],
		[affix_spell_defense, "法防", ""],
		[affix_dodge, "躲避", ""],
		[affix_block, "格挡值", ""],
		[crit_chance, "暴击率", "%"],
		[crit_damage_bonus, "暴击伤害", "%"],
		[dodge, "躲避", ""],
		[block_value, "格挡值", ""],
		[crit_resist, "抗暴率", "%"],
		[crit_damage_resist, "爆伤减免", "%"],
		[seal_hit, "封印命中", "%"],
		[seal_resist, "抵抗封印", "%"],
		[healing, "治疗量", ""],
		[healing_pct, "治疗量", "%"],
		[health_pct, "气血", "%"],
		[mana_pct, "魔法", "%"],
		[defense_pct, "防御", "%"],
		[spell_defense_pct, "法防", "%"],
		[speed_pct, "速度", "%"],
		[dodge_pct, "躲避", "%"],
		[physical_pct, "物伤", "%"],
		[spell_pct, "法伤", "%"],
	]:
		if float(entry[0]) != 0.0:
			lines.append("[color=%s]%s +%s%s[/color]" % [
				AFFIX_COLOR, entry[1], _num(float(entry[0])), entry[2]])

	return lines


## 未掷骰时的预览：主属性固定照常显示，基础属性和稀有词条显示随机区间。
func _preview_stat_lines() -> Array[String]:
	var lines: Array[String] = []

	# ① 主属性：只显示该部位的固定项，且按品质算好、不随机
	var main_fields: Array = SLOT_MAINS.get(int(equip_type), [])
	for key in main_fields:
		var v := int(get(key))
		if v != 0:
			lines.append("[color=%s]%s +%d[/color]" % [MAIN_STAT_COLOR, _stat_name(key), v])

	# ② 蓝品质双加：随机 2 项，数值按装备等级线性（100 级中值 50）
	if int(item_tier) >= 1:
		var mid := 5.0 + float(req_level) * 0.95
		var lo := maxi(1, int(round(mid * 0.8)))
		var hi := maxi(lo, int(round(mid * 1.2)))
		lines.append("[color=%s]随机双加属性 ×2（%d~%d）[/color]" % [BASE_STAT_COLOR, lo, hi])

	# ③ 稀有词条：条数由品质决定（紫 1 / 红 2 / 橙 3），种类与数值都随机
	var rare_count := maxi(0, int(item_tier) - 1)
	for i in rare_count:
		lines.append("[color=%s]随机词条[/color]" % AFFIX_COLOR)

	return lines


## 属性字段 → 中文名（预览用）。
static func _stat_name(key) -> String:
	match key:
		"attack": return "物伤"
		"spell_damage": return "法伤"
		"defense": return "防御"
		"spell_defense": return "法防"
		"health": return "气血"
		"mana": return "魔法"
		"speed": return "速度"
	return key


static func _num(v: float) -> String:
	return str(int(roundf(v)))
