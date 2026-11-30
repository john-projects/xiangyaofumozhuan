## Global —— 全局状态与全局资源表（autoload 单例，project.godot 里以脚本形式注册）。
## 职责：公共 preload / 稀有度配色与样式 / 金币与背包、装备等运行时状态 / 资源扫描 / UI 工具函数。
## ⚠ 状态跨场景存活：开新档必须像 GameRoot.start_new_game() 那样逐项手动清空。
## ⚠ preload 在编译期绑定，路径改名或删除会直接报错。
extends Node

const UiSkin := preload("res://styles/ui_skin.gd")

## 公共 preload 资源：脚本加载时绑定，运行期零查找；换美术只改 uid。
const FLOATING_TEXT_SCENE = preload("uid://btdihrlsugqm0")      # 飘字（FloatingText）。Battle.create_floating_text() 实例化它

## 稀有度样式（StyleBoxFlat），配 get_tier_style() 用；卡片侧 add_theme_stylebox_override("panel", ...)。
const COMMON_STYLE = preload("uid://c383vl8xrt17p")             # 普通（无描边）
const EPIC_STYLE = preload("uid://bvy27iuomo6rx")               # 优秀（紫）
const LEGENDARY_STYLE = preload("uid://v4id7ydojihc")           # 史诗（红）
const MYTHIC_STYLE = preload("res://styles/mythic_style.tres")  # 传说（橙）
const RARE_STYLE = preload("uid://5vcw7m8i2ilu")                # 精良（蓝）

## 道具稀有度。数值必须与 .tres 里存的整数一致，只能在末尾追加成员。
enum UpgradeTier{
	COMMON,     # 0：普通（白）
	RARE,       # 1：精良（蓝）
	EPIC,       # 2：优秀（紫）
	LEGENDARY,  # 3：史诗（红）
	MYTHIC      # 4：传说（橙）
}

## 五个门派的固定规则（id → 名字 / 收哪些种族 / 介绍）。门派是规则不是内容，放常量里只改一处。
## races 存 UnitStats.Race 枚举值；GameRoot、拜师面板、StatsPanel 都读这里。
const SECTS := {
	"taixu": {
		"name": "太虚剑宗",
		"races": [UnitStats.Race.HUMAN],
		"desc": "以剑入道，只收人族弟子。剑意凌厉，最重一口气。",
	},
	"piaomiao": {
		"name": "缥缈仙府",
		"races": [UnitStats.Race.HUMAN, UnitStats.Race.IMMORTAL],
		"desc": "云海之上的人仙双修之地，人族与仙族皆可入门。",
	},
	"zixiao": {
		"name": "紫霄神道教",
		"races": [UnitStats.Race.IMMORTAL],
		"desc": "仙族正统，执掌雷法，非仙族血脉不传。",
	},
	"wanyao": {
		"name": "万药谷",
		"races": [UnitStats.Race.IMMORTAL, UnitStats.Race.DEMON],
		"desc": "不问出身，只问药性；仙族与魔族在此共炼灵丹。",
	},
	"xingluo": {
		"name": "星罗教",
		"races": [UnitStats.Race.DEMON],
		"desc": "魔族秘教，以星象卜命，只纳魔族为徒。",
	},
}
## 门派的展示顺序（也是建邺城 NPC 的排列顺序）。
const SECT_ORDER := ["taixu", "piaomiao", "zixiao", "wanyao", "xingluo"]

## 门派技能表：太虚剑宗用 6 门技能 + 法术（skills），其余门派 2 被动 + 3 主动（passives/actives）。
## 拜入时全部学会 1 级，之后花经验 + 金币升级（上限 100）。
## 被动字段：stat（映射 UnitStats 的字段，*_pct / rate 均为百分比口径）/ per_level / desc。
## 主动字段：targets（按等级取"≤level 的最大档"，targets_all 表示全体）、damage / fixed_damage / hits、
##   seal / silence、heal / hot、buff（buff_per_level + buff_self / buff_all）。
## ⚠ 主动技能目前只有数据与说明，战斗里还不会自动释放。
const SECT_SKILLS := {
	"taixu": {
		"skills": [
			{
				"id": "taixu_yujian", "name": "御剑诀", "stat": "damage", "per_level": 4.0,
				"lore": "御剑之道，不在剑利，在剑快。快一分，便是生死。",
				"desc": "御剑淬锋：每级提升 4 点物攻。",
				"spells": [
					{"id": "sanchi_qingfeng", "name": "三尺青锋", "unlock": 1,
						"desc": "飞剑斩击单个敌人，造成 2.2 倍物攻伤害。",
						"lore": "剑出三尺，清风自随。"},
					{"id": "hengsao_qianjun", "name": "横扫千军", "unlock": 30,
						"desc": "对单个目标连续 3 次斩击，每段暴击率递增。",
						"lore": "一剑横扫，千军辟易。"},
				],
			},
			{
				"id": "taixu_jianzhen", "name": "太虚剑阵", "stat": "speed", "per_level": 0.8,
				"lore": "剑多不成阵，阵成则天罗地网。",
				"desc": "剑阵身法：每级提升 0.8 点速度。",
				"spells": [
					{"id": "jianyu", "name": "落英剑雨", "unlock": 1,
						"desc": "剑气攻击 3 个目标。",
						"lore": "剑落如雨，躲得开第一把，躲不开第三把。",
						"targets": [{"level": 1, "count": 3}]},
					{"id": "wanjian_guizong", "name": "万剑归宗", "unlock": 60,
						"desc": "攻击 4 个目标；主目标 130%，其余 3 个 70% 溅射。",
						"lore": "万剑归宗，一宗既出，再无余剑。",
						"targets": [{"level": 60, "count": 4}]},
				],
			},
			{
				"id": "taixu_xinjian", "name": "养剑心法", "stat": "health", "per_level": 12.0,
				"lore": "养剑先养气，气足剑自利。",
				"desc": "养剑蓄气：每级提升 12 点气血上限。",
				"spells": [
					{"id": "liejia_shi", "name": "破甲式", "unlock": 1,
						"desc": "攻击单体并降低其 150 点物防，3 回合。",
						"lore": "甲再厚，也厚不过一道裂缝。"},
					{"id": "xinjian_wuhen", "name": "心剑无痕", "unlock": 60,
						"desc": "点杀单体，无视 25% 物防。",
						"lore": "心剑无痕，出鞘无声，回鞘无血。"},
				],
			},
			{
				"id": "taixu_jianyi", "name": "淬锋诀", "stat": "defense", "per_level": 2.5,
				"lore": "锋从磨砺出，身从淬炼来。",
				"desc": "淬锋炼体：每级提升 2.5 点物防。",
				"spells": [
					{"id": "liuyun_bu", "name": "流云步", "unlock": 1,
						"desc": "提升自身速度与闪避率 3 回合。",
						"lore": "流云无定，步法无形。"},
					{"id": "yujian_qianli", "name": "御剑千里", "unlock": 30,
						"desc": "斩击单个敌人，下回合出手速度提高。",
						"lore": "御剑千里，一日看尽中州花。"},
				],
			},
			{
				"id": "taixu_shenfa", "name": "灵犀剑意", "stat": "mana", "per_level": 8.0,
				"lore": "剑意不是杀气，是不得不发。",
				"desc": "灵犀通玄：每级提升 8 点魔法上限。",
				"spells": [
					{"id": "renjian_heyi", "name": "人剑合一", "unlock": 1,
						"desc": "3 回合内提升物攻与暴击，期间剑法无视 15% 防御。",
						"lore": "剑即是我，我即是剑。"},
					{"id": "jianxin_tongming", "name": "剑心通明", "unlock": 60,
						"desc": "解除自身异常，并提升暴击伤害 3 回合。",
						"lore": "心若明镜，剑自来。"},
				],
			},
			{
				"id": "taixu_jiandian_gate", "name": "太虚剑典", "stat": "crit_rate", "per_level": 0.15,
				"lore": "太虚剑宗立派之本，一剑一世界。",
				"desc": "太虚剑典：每级提升 0.15% 暴击率。",
				"spells": [
					{"id": "taixu_shenjian", "name": "太虚神剑", "unlock": 90,
						"desc": "4 段斩击，目标已损气血越多伤害越高；击杀返还 50% 冷却（冷却 4）。",
						"lore": "一剑分四，四剑同至。"},
				],
			},
		],
	},

	"piaomiao": {
		"skills": [
			{
				"id": "piaomiao_yunhai", "name": "云海心法", "stat": "speed", "per_level": 1.2,
				"lore": "云海之上，脚不能重。",
				"desc": "云海吐纳：每级提升 1.2 点速度。",
				"spells": [
					{"id": "piaomiao_jianzhi", "name": "缥缈剑指", "unlock": 1,
						"desc": "固定伤害，攻击 2 个目标；30 级 3 个、60 级 4 个。",
						"lore": "真正的剑客，一根指头就够了。",
						"targets": [{"level": 1, "count": 2}, {"level": 30, "count": 3}, {"level": 60, "count": 4}]},
					{"id": "yunyong_fengqi", "name": "云涌风起", "unlock": 30,
						"desc": "对单体造成高额固定伤害，并降低其速度 2 回合。",
						"lore": "云涌风起，人未动，势已至。"},
				],
			},
			{
				"id": "piaomiao_jue", "name": "缥缈诀", "stat": "health", "per_level": 14.0,
				"lore": "身如云，心如水。",
				"desc": "缥缈诀：每级提升 14 点气血上限。",
				"spells": [
					{"id": "fengling_jue", "name": "封灵诀", "unlock": 1,
						"desc": "封印单个目标的法术，3 回合内无法施法。",
						"lore": "咒文断在喉咙里。"},
					{"id": "dingshen_fu", "name": "定身符", "unlock": 30,
						"desc": "封印单个目标的物理与法术，2 回合。",
						"lore": "一张符，定住一个人。"},
				],
			},
			{
				"id": "piaomiao_xianling", "name": "仙灵护体", "stat": "defense", "per_level": 2.5,
				"lore": "仙灵护体，百邪不侵。",
				"desc": "仙灵护体：每级提升 2.5 点物防。",
				"spells": [
					{"id": "shixin_zhou", "name": "失心咒", "unlock": 30,
						"desc": "封印单体法术，同时降低其物防与法防 3 回合。",
						"lore": "心一失，法就散了。"},
					{"id": "taixu_fengtian", "name": "太虚封天", "unlock": 60,
						"desc": "展开封印法阵，尝试封印全体敌人。",
						"lore": "一府之力封一城天。"},
				],
			},
			{
				"id": "piaomiao_xuanbing", "name": "玄冰心经", "stat": "spell_defense", "per_level": 2.5,
				"lore": "玄冰在心，万法不侵。",
				"desc": "玄冰心经：每级提升 2.5 点法防。",
				"spells": [
					{"id": "qingxin_zhou", "name": "清心咒", "unlock": 1,
						"desc": "解除单个队友的封印及所有负面状态。",
						"lore": "心清，则邪不近。"},
					{"id": "jinghua_shuiyue", "name": "镜花水月", "unlock": 60,
						"desc": "自身 2 回合内大幅提升法术躲避。",
						"lore": "镜中花，水中月，看得见，摸不着。"},
				],
			},
			{
				"id": "piaomiao_naqi", "name": "纳气吐纳", "stat": "mana", "per_level": 10.0,
				"lore": "纳天地之气，养一身之灵。",
				"desc": "纳气吐纳：每级提升 10 点魔法上限。",
				"spells": [
					{"id": "tayun_bu", "name": "踏云步", "unlock": 1,
						"desc": "为 3 个队友附加提速状态，持续 3 回合。",
						"lore": "云上走路，脚不能重。",
						"targets": [{"level": 1, "count": 3}]},
					{"id": "lingtai_qingming", "name": "灵台清明", "unlock": 30,
						"desc": "提升自身或单个队友的封印抵抗 4 回合。",
						"lore": "灵台清明，万念不侵。"},
				],
			},
			{
				"id": "piaomiao_xiandian", "name": "缥缈仙典", "stat": "seal_hit", "per_level": 0.2,
				"lore": "仙府立派之本，一府镇一城。",
				"desc": "缥缈仙典：每级提升 0.2% 封印命中。",
				"spells": [
					{"id": "xianfu_zhenhun", "name": "仙府镇魂", "unlock": 90,
						"desc": "必中强控：镇压单个敌人 2 回合，使其无法行动（无视抗封，冷却 5）。",
						"lore": "一府之力，镇一人之魂。"},
				],
			},
		],
	},

	"zixiao": {
		"skills": [
			{
				"id": "zixiao_leiti", "name": "紫霄雷体", "stat": "spell_damage", "per_level": 4.5,
				"lore": "紫霄的弟子入门要过雷池。过得去的叫体，过不去的叫命。",
				"desc": "雷法淬炼：每级提升 4.5 点法攻。",
				"spells": [
					{"id": "wulei_zhengfa", "name": "五雷正法", "unlock": 1,
						"desc": "召唤天雷轰击单个敌人，造成高额雷系法伤。",
						"lore": "五雷归一道，天罡正气落。"},
					{"id": "tianlei_yin", "name": "天雷引", "unlock": 30,
						"desc": "雷法轰击单体，45% 概率额外触发一次落雷追击。",
						"lore": "雷引雷，天引天。"},
				],
			},
			{
				"id": "zixiao_tianlei", "name": "天雷淬体", "stat": "defense", "per_level": 3.0,
				"lore": "别人怕雷，紫霄的弟子拿雷洗澡。",
				"desc": "雷劫炼体：每级提升 3 点物防。",
				"spells": [
					{"id": "leidong_jiutian", "name": "雷动九天", "unlock": 1,
						"desc": "群体雷法，1 级 3 个、30 级 4 个、60 级 5 个。",
						"lore": "雷一直动，天一直在抖。",
						"targets": [{"level": 1, "count": 3}, {"level": 30, "count": 4}, {"level": 60, "count": 5}]},
					{"id": "leiting_wanjun", "name": "雷霆万钧", "unlock": 60,
						"desc": "高耗蓝群体雷法，固定攻击 4 个目标，单目标伤害高于雷动九天。",
						"lore": "万钧雷霆，落下来就是一片焦土。",
						"targets": [{"level": 60, "count": 4}]},
				],
			},
			{
				"id": "zixiao_gangqi", "name": "罡气护身", "stat": "spell_defense", "per_level": 3.0,
				"lore": "罡气护身，万法不侵。",
				"desc": "罡气护身：每级提升 3 点法防。",
				"spells": [
					{"id": "wulei_huti", "name": "五雷护体", "unlock": 1,
						"desc": "自身 3 回合内附加雷罡护盾，受击时反弹部分雷系法伤。",
						"lore": "雷罡绕身，打我就是打雷。"},
					{"id": "pomo_leiyin", "name": "破魔雷印", "unlock": 30,
						"desc": "雷法攻击单体，并驱散目标 1 个增益状态。",
						"lore": "一印破魔，万法归虚。"},
				],
			},
			{
				"id": "zixiao_xuanyuan", "name": "玄元道心", "stat": "health", "per_level": 12.0,
				"lore": "道心玄元，雷打不动。",
				"desc": "玄元道心：每级提升 12 点气血上限。",
				"spells": [
					{"id": "leiguang_fuzu", "name": "雷光缚足", "unlock": 1,
						"desc": "雷电攻击 2 个目标，并降低其速度 2 回合。",
						"lore": "雷光缠足，寸步难行。",
						"targets": [{"level": 1, "count": 2}]},
					{"id": "tiangang_fadun", "name": "天罡法盾", "unlock": 60,
						"desc": "为全体队友提升法术防御 3 回合。",
						"lore": "天罡为盾，法不能伤。"},
				],
			},
			{
				"id": "zixiao_yinlei", "name": "引雷真诀", "stat": "mana", "per_level": 12.0,
				"lore": "引雷入体，纳雷为元。",
				"desc": "引雷真诀：每级提升 12 点魔法上限。",
				"spells": [
					{"id": "zixiao_ningshen", "name": "紫霄凝神", "unlock": 1,
						"desc": "3 回合内提升自身法攻与法术暴击。",
						"lore": "心聚一处，神凝一点。"},
					{"id": "leishen_jiangshi", "name": "雷神降世", "unlock": 60,
						"desc": "3 回合内大幅提升法术暴伤，但物防小幅降低。",
						"lore": "雷神降世，先伤己，再伤人。"},
				],
			},
			{
				"id": "zixiao_shendian", "name": "紫霄神典", "stat": "crit_rate", "per_level": 0.15,
				"lore": "紫霄立派之本，一雷一世界。",
				"desc": "紫霄神典：每级提升 0.15% 法术暴击。",
				"spells": [
					{"id": "jiuxiao_shenlei", "name": "九霄神雷劫", "unlock": 90,
						"desc": "引动九霄天劫轰击全体，造成巨额法伤并附加 2 回合「感电」持续掉血（冷却 4）。",
						"lore": "九霄之上，雷劫落下。"},
				],
			},
		],
	},

	"wanyao": {
		"skills": [
			{
				"id": "wanyao_baicao", "name": "百草心经", "stat": "spell_damage", "per_level": 3.5,
				"lore": "谷中弟子先学认草，再学辨毒，最后才学用药。认错一株草，可能就少一个同门。",
				"desc": "百草入药：每级提升 3.5 点法攻。",
				"spells": [
					{"id": "huichun_jue", "name": "回春诀", "unlock": 1,
						"desc": "为队友回复气血并附加持续回血；25/50/75 级目标数 3/4/5。",
						"lore": "一点青气入血肉，断骨能续，枯血能生。",
						"targets": [{"level": 1, "count": 2}, {"level": 25, "count": 3}, {"level": 50, "count": 4}, {"level": 75, "count": 5}]},
					{"id": "ganlu_shu", "name": "甘露术", "unlock": 30,
						"desc": "为单个队友恢复大量气血，目标当前血量越低治疗量越高。",
						"lore": "甘露一滴，枯木回春。"},
				],
			},
			{
				"id": "wanyao_yaowang", "name": "药王体魄", "stat": "health", "per_level": 16.0,
				"lore": "药王谷的祖师爷活了三百岁，临终只说了一句：药补不如食补，食补不如心宽。",
				"desc": "药王淬体：每级提升 16 点气血上限。",
				"spells": [
					{"id": "qisi_huisheng", "name": "起死回生", "unlock": 1,
						"desc": "复活一名倒地的队友，并为其恢复 30% 气血。",
						"lore": "阎王要人三更死，谷主留人到五更。"},
					{"id": "jinzhen_dujie", "name": "金针渡劫", "unlock": 60,
						"desc": "为全体队友回复少量气血，并随机解除 1 个负面状态。",
						"lore": "金针渡劫，一针一命。"},
				],
			},
			{
				"id": "wanyao_qingnang", "name": "青囊医术", "stat": "defense", "per_level": 2.8,
				"lore": "青囊所载，不只是药方，还有怎么在乱世里活下来。",
				"desc": "青囊医术：每级提升 2.8 点物防。",
				"spells": [
					{"id": "yaowu_miman", "name": "药雾弥漫", "unlock": 1,
						"desc": "释放药雾造成固定伤害，1 级 2 个、30 级 3 个、60 级 4 个。",
						"lore": "雾里有毒。谷里人自己闻不出来，外人一进去，眼泪先流。",
						"targets": [{"level": 1, "count": 2}, {"level": 30, "count": 3}, {"level": 60, "count": 4}]},
					{"id": "shigu_duzhang", "name": "蚀骨毒瘴", "unlock": 30,
						"desc": "使 3 个敌人中毒，每回合损失最大气血百分比，持续 3 回合。",
						"lore": "骨头先烂，人还站着。"},
				],
			},
			{
				"id": "wanyao_lingcao", "name": "灵草护心", "stat": "spell_defense", "per_level": 2.8,
				"lore": "灵草护心，百毒不侵。",
				"desc": "灵草护心：每级提升 2.8 点法防。",
				"spells": [
					{"id": "wanling_zhufu", "name": "万灵祝福", "unlock": 1,
						"desc": "为全体队友提升物攻与法攻 3 回合。",
						"lore": "草木有灵，人亦有。",
						"buff_all": true},
					{"id": "lingjia_huxin", "name": "灵甲护心", "unlock": 60,
						"desc": "为全体队友提升物防与法防 3 回合。",
						"lore": "灵甲加身，刀枪不入。"},
				],
			},
			{
				"id": "wanyao_danding", "name": "丹鼎吐纳", "stat": "mana", "per_level": 10.0,
				"lore": "丹鼎一开，纳气吐纳。",
				"desc": "丹鼎吐纳：每级提升 10 点魔法上限。",
				"spells": [
					{"id": "qingmu_shengji", "name": "青木生机", "unlock": 1,
						"desc": "为单个队友附加「生机」3 回合，受到致命伤害时保留 1 点气血（触发一次后消失）。",
						"lore": "青木不死，生机不绝。"},
					{"id": "huadu_guiyuan", "name": "化毒归元", "unlock": 30,
						"desc": "吸取单个敌人的部分魔法，转化为自身气血。",
						"lore": "毒能杀人，也能养人。"},
				],
			},
			{
				"id": "wanyao_shennong", "name": "神农本草经", "stat": "healing_pct", "per_level": 0.2,
				"lore": "神农尝百草，一日遇七十毒。",
				"desc": "神农本草经：每级提升 0.2% 治疗效果。",
				"spells": [
					{"id": "wanxiang_huichun", "name": "万象回春", "unlock": 90,
						"desc": "瞬间大幅恢复全体队友气血，并复活所有倒地队友（冷却 5）。",
						"lore": "万象回春，枯骨生肉。"},
				],
			},
		],
	},

	"xingluo": {
		"skills": [
			{
				"id": "xingluo_mogong", "name": "星象魔功", "stat": "damage", "per_level": 4.5,
				"lore": "抬头看星，低头看心。星罗教的功法就八个字，练多了，人会变得很像夜里的人。",
				"desc": "星象入魔：每级提升 4.5 点物攻。",
				"spells": [
					{"id": "xingluo_mozhua", "name": "星罗魔爪", "unlock": 1,
						"desc": "对单个目标连续攻击 2 次。",
						"lore": "爪出如星落，五指成阵。"},
					{"id": "shihun_lianzhan", "name": "噬魂连斩", "unlock": 30,
						"desc": "单体 2 连；目标带星蚀时追加 1 次带 50% 吸血的魔爪重击。",
						"lore": "魂被咬住的时候，人是不会喊的。"},
				],
			},
			{
				"id": "xingluo_moqu", "name": "魔躯淬炼", "stat": "health", "per_level": 15.0,
				"lore": "魔族天生血厚，星罗教把这副身子再往死里炼。",
				"desc": "魔躯淬炼：每级提升 15 点气血上限。",
				"spells": [
					{"id": "qunxing_yunluo", "name": "群星陨落", "unlock": 1,
						"desc": "攻击 3 个目标；30 级 4 个、60 级 5 个，60% 概率叠 1 层星蚀。",
						"lore": "天塌下来的样子，星罗教的人见过一次。",
						"targets": [{"level": 1, "count": 3}, {"level": 30, "count": 4}, {"level": 60, "count": 5}]},
					{"id": "xinghe_daojuan", "name": "星河倒卷", "unlock": 60,
						"desc": "对全体敌人造成物理伤害，自身当前气血越低伤害越高（最高 +60%）。",
						"lore": "星河倒卷，命也倒卷。"},
				],
			},
			{
				"id": "xingluo_yexing", "name": "夜行身法", "stat": "speed", "per_level": 0.8,
				"lore": "夜里走路，脚下不能有声音。",
				"desc": "夜行身法：每级提升 0.8 点速度。",
				"spells": [
					{"id": "xingxiang_eyun", "name": "星象厄运", "unlock": 1,
						"desc": "诅咒 3 个敌人，各叠 1 层星蚀（降 5% 双防，最多 3 层，持续 4 回合）。",
						"lore": "星象一乱，人的运也就乱了。",
						"targets": [{"level": 1, "count": 3}]},
					{"id": "duanhun_xingyin", "name": "断魂星印", "unlock": 30,
						"desc": "标记单个敌人 3 回合：受疗减半，且阵亡无法被复活。",
						"lore": "印一落，魂就断了归路。"},
				],
			},
			{
				"id": "xingluo_xingchen", "name": "星辰护体", "stat": "defense", "per_level": 2.2,
				"lore": "星辰护体，攻强守弱，以血换血。",
				"desc": "星辰护体：每级提升 2.2 点物防。",
				"spells": [
					{"id": "shixue_mozhua", "name": "嗜血魔爪", "unlock": 1,
						"desc": "物理攻击单体，35% 伤害转气血；打星蚀目标时吸血翻倍。",
						"lore": "血是最好的药，尤其是别人的。"},
					{"id": "anxing_hudun", "name": "暗星护盾", "unlock": 60,
						"desc": "自身获得暗星护盾 2 回合，受击时 30% 概率反击并叠 1 层星蚀。",
						"lore": "暗星不发光，但它一直在。"},
				],
			},
			{
				"id": "xingluo_youming", "name": "幽冥吐纳", "stat": "mana", "per_level": 8.0,
				"lore": "幽冥吐纳，以血为引。",
				"desc": "幽冥吐纳：每级提升 8 点魔法上限。",
				"spells": [
					{"id": "xingluo_shaji", "name": "星罗杀机", "unlock": 1,
						"desc": "消耗 15% 最大气血，3 回合内暴伤 +50%、全伤害吸血 +25%。",
						"lore": "杀机起于星象，落于一念。"},
					{"id": "tianmo_jiangshi", "name": "天魔降世", "unlock": 60,
						"desc": "3 回合内物攻大幅提升、免疫控制，但期间无法接受友方治疗。",
						"lore": "天魔降世，先断自己的退路。"},
				],
			},
			{
				"id": "xingluo_tianshu", "name": "星罗天书", "stat": "crit_damage_bonus", "per_level": 0.3,
				"lore": "星罗天书不记命，只记怎么改命。",
				"desc": "星罗天书：每级提升 0.3% 暴击伤害。",
				"spells": [
					{"id": "suixing_mieshi", "name": "碎星灭世诀", "unlock": 90,
						"desc": "引爆全场星蚀，对全体造成巨额物理伤害（每层 +30%），总伤害 20% 转护盾（冷却 4）。",
						"lore": "星碎了，天也就没了。"},
				],
			},
		],
	},

}
## 门派技能最高等级（与玩家等级上限一致）。
const SECT_SKILL_MAX_LEVEL := 100

## ── 运行时状态（跨场景存活，新档需手动清空）──
var coins: int = 1000                                  # 金币（单位：枚，整数）。默认 500 与 GameRoot.starting_coins 一致；开新档时会被 start_new_game() 重置回那个值

## 自动巡逻开关（跨场景保留：打完一场回来还在巡逻）。
var patrol_on := false

## 每个角色各自的等级（键 = GameRoot.character_key()，缺键 = 1 级）。经验按人发，板凳不涨。
## 唯一写入点：GameRoot.add_exp() 与 start_new_game()。
var level_by_character: Dictionary = {}
## 每个角色当前等级内已攒的经验（缺键 = 0）；升级扣 need，满级后固定 0。
var exp_by_character: Dictionary = {}

var main_player_selected: UnitStats                   # 当前主角的角色数据（GameRoot.start_game_with_defaults 写入）。只是 Resource，没有实例化成节点

## 背包内容（全队共用，ItemBase 数组）。穿在身上的不在这里；卖出 / 穿戴由 GameRoot 增删。
var equipped_weapons: Array[ItemBase]

## 每个角色各自的装备：角色键 → { ItemBase.EquipType: ItemBase }。用 resource_path 作键，重载后仍能对上。
## 唯一写入点：GameRoot.equip_item / unequip_slot；BagPanel 按当前展示角色读。
## ⚠ 角色离队时装备留在他名下，重新招募会带回来；空栏位就是没有这个 key。
var equipment_by_character: Dictionary = {}

## 每个角色拜入的门派 id（SECTS 的键，空 = 无门派）。写入点：GameRoot.join_sect()；新档 clear()。
var sect_by_character: Dictionary = {}

## 每个角色的门派技能等级：角色键 → { 技能 id: 等级 }（缺 id = 未学，拜入时 5 个各设 1）。
## 写入点：GameRoot.join_sect() / upgrade_sect_skill()；上限 SECT_SKILL_MAX_LEVEL。
var sect_skill_levels_by_character: Dictionary = {}

## 每个角色手动分配的五项属性点（Array[int]，顺序同 GameRoot.ATTR_KEYS）；自动成长按等级现算。
var attr_alloc_by_character: Dictionary = {}

# ── 战斗伤害统计（战斗里右上角的面板，地图上是同一块面板）──
# 数据放 Global 而不是面板自己身上：面板是场景的一部分，打完仗跟着场景一起销毁，
# 而「总计」要跨战斗、「上场战斗」回到地图上还要能看，所以两份数据都必须活过场景切换。
#
# 两个维度共用一份记录格式：键 = 角色**显示名**（UnitStats.name），
# 值 = {"damage": float, "healing": float, "taken": float}。
# 为什么用名字当键：战斗里跑的是 GameRoot._make_player_team() duplicate() 出来的副本，
# resource_path 为空，只有名字能跨场对上（Global 里用名字当键的选人表是同一个理由）。
#
# 写入：Battle 从 BattleUnit 的 damaged/healed 信号转发到这里的 record_battle_*()；
# 清零：reset_battle_stats()（每场开打）/ clear_battle_stats()（开新档）。全部在内存里，不落盘。

## 任意一笔统计变化都会发（开新战斗、一次伤害、一次治疗）。战斗内和地图上的面板都靠它刷新。
signal battle_stats_changed

## 参战名单（显示名，按上场顺序）。面板按这个顺序排序（同数值时不来回跳）。
var battle_stats_roster: Array[String] = []
## 「上场战斗」：战斗中实时刷新，打完之后保留下来当作"上一场"给地图上的面板看。
var battle_stats_last: Dictionary = {}
## 「总计」：所有战斗的累计。
var battle_stats_total: Dictionary = {}

## 三个统计字段名（同时是上面两个字典里的键）。
const STAT_DAMAGE := "damage"
const STAT_HEALING := "healing"
const STAT_TAKEN := "taken"

## 构成字段名：面板悬停时弹出的明细表读这三份（和 STAT_* 一一对应）。
const PARTS_DAMAGE := "damage_parts"
const PARTS_HEALING := "healing_parts"
const PARTS_TAKEN := "taken_parts"

## 伤害/治疗的来源大类。明细的第一层是它，第二层是具体名字（技能名 / dot 名）。
## 普攻和"其他"没有第二层（名字就是大类名），技能/dot/持续回血才有。
const SOURCE_ATTACK := "attack"     # 普通攻击
const SOURCE_SKILL := "skill"       # 主动技能（含法术）
const SOURCE_DOT := "dot"           # 持续伤害（回合开始结算的掉血）
const SOURCE_HOT := "hot"           # 持续回血（回合开始结算的回血）
const SOURCE_OTHER := "other"       # 来源不明（道具、反伤、脚本直调…）


## 一条零值记录（字典是引用类型，各角色各存一份，不能共享同一个对象）。
## 构成结构：
##   damage_parts  = { 来源大类: { 名字: 数值 } }
##   healing_parts = { 来源大类: { 名字: 数值 } }
##   taken_parts   = { 造成者名字: 数值 }   ← 承伤没有二级，直接按"谁打的"分
func _empty_stat_row() -> Dictionary:
	return {
		STAT_DAMAGE: 0.0, STAT_HEALING: 0.0, STAT_TAKEN: 0.0,
		PARTS_DAMAGE: {}, PARTS_HEALING: {}, PARTS_TAKEN: {},
	}


## 取某个角色的**跨场累计**统计（没有就现建一条零值记录）。
## 返回的是存进 battle_stats_total 的字典本体（引用），调用方可以直接改字段。
## 空名字返回一条临时记录 —— 调用方不会把空名字写进总计。
func battle_stat_of(character_name: String) -> Dictionary:
	if character_name.is_empty():
		return _empty_stat_row()
	if not battle_stats_total.has(character_name):
		battle_stats_total[character_name] = _empty_stat_row()
	return battle_stats_total[character_name]


## 开一场新战斗：清空「上场战斗」并记下参战名单（没出手的人也留在榜上显示 0）。
## 参数 names：我方角色显示名（可以重复/含空串，这里会去重去空）。
## 副作用：重写 roster/last、给总计补零值记录，最后 emit battle_stats_changed。
func reset_battle_stats(names: Array) -> void:
	battle_stats_roster.clear()
	battle_stats_last.clear()
	for entry in names:
		var who := String(entry)
		if who.is_empty() or battle_stats_roster.has(who):
			continue
		battle_stats_roster.append(who)
		battle_stats_last[who] = _empty_stat_row()
		battle_stat_of(who)
	battle_stats_changed.emit()


## 开新档：三份统计全清（面板回到「暂无统计」）。
func clear_battle_stats() -> void:
	battle_stats_roster.clear()
	battle_stats_last.clear()
	battle_stats_total.clear()
	battle_stats_changed.emit()


## 记一笔伤害：source_name 造成、target_name 承受，两边各记一笔（同一份数据里）。
## 参数 kind / label：来源大类（SOURCE_*）与具体名字（技能名；普攻传"普通攻击"）。
## 名字不在参战名单里（敌方）的那一笔自动丢掉；amount 是**实际扣血量**。
func record_battle_damage(source_name: String, target_name: String, amount: float,
		kind := SOURCE_OTHER, label := "") -> void:
	if amount <= 0.0:
		return
	var changed := false
	if _add_battle_stat(source_name, STAT_DAMAGE, amount):
		_add_source_part(source_name, PARTS_DAMAGE, kind, label, amount)
		changed = true
	if _add_battle_stat(target_name, STAT_TAKEN, amount):
		_add_taken_part(target_name, source_name, amount)
		changed = true
	if changed:
		battle_stats_changed.emit()


## 记一笔治疗：只记**施法者**（治疗量记在"谁奶的"头上，不看被治疗者）。
## kind 用 SOURCE_SKILL（直接治疗）/ SOURCE_HOT（持续回血）。
func record_battle_heal(source_name: String, amount: float,
		kind := SOURCE_OTHER, label := "") -> void:
	if amount <= 0.0:
		return
	if _add_battle_stat(source_name, STAT_HEALING, amount):
		_add_source_part(source_name, PARTS_HEALING, kind, label, amount)
		battle_stats_changed.emit()


## 本场 + 总计各加一笔；名字不在参战名单里返回 false（敌方不记账）。
func _add_battle_stat(who: String, field: String, amount: float) -> bool:
	if amount <= 0.0 or who.is_empty() or not battle_stats_last.has(who):
		return false
	var row: Dictionary = battle_stats_last[who]
	row[field] = float(row.get(field, 0.0)) + amount
	# battle_stat_of() 返回的是存起来的字典本体，直接改就是改总计。
	var total := battle_stat_of(who)
	total[field] = float(total.get(field, 0.0)) + amount
	return true


## 「本场 + 总计」两条记录（面板明细要同时写这两份）。
func _stat_rows(who: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if battle_stats_last.has(who):
		out.append(battle_stats_last[who])
	if battle_stats_total.has(who):
		out.append(battle_stats_total[who])
	return out


## 给伤害/治疗构成加一笔：parts[大类][名字] += amount（本场和总计同时加）。
## 名字为空时退回用大类名，免得明细里出现空键。
func _add_source_part(who: String, parts_key: String, kind: String, label: String,
		amount: float) -> void:
	var text := label if not label.is_empty() else kind
	for row in _stat_rows(who):
		var parts: Dictionary = row.get(parts_key, {})
		var group: Dictionary = parts.get(kind, {})
		group[text] = float(group.get(text, 0.0)) + amount
		parts[kind] = group
		row[parts_key] = parts


## 给承伤构成加一笔：taken_parts[造成者名字] += amount（本场和总计同时加）。
func _add_taken_part(who: String, attacker_name: String, amount: float) -> void:
	var text := attacker_name if not attacker_name.is_empty() else "未知来源"
	for row in _stat_rows(who):
		var parts: Dictionary = row.get(PARTS_TAKEN, {})
		parts[text] = float(parts.get(text, 0.0)) + amount
		row[PARTS_TAKEN] = parts


## 以 chance（0~1，不是百分数）返回是否成功；>=1 必成，0 必败。
## 副作用：推进全局 RNG 状态，会影响后续随机序列（不是 bug）。
func get_chance_success(chance: float) -> bool:
	var random := randf_range(0, 1.0)
	if random < chance:
		return true
	return false

# ── 可招募队友（队伍系统）──

## 可招募队友目录：每个 UnitStats 资源都是一个可加入的角色。MapNPC.recruit_pool 留空时扫这里。
const RECRUIT_DIR := "res://resources/units/players/"

## 上次扫描的缓存（运行期资源不变，反复读盘没意义）。
var _recruit_cache: Array[UnitStats] = []


## 扫描 RECRUIT_DIR，按 resource_path 排序返回（顺序稳定，UI 不乱跳）。refresh = 忽略缓存。
## 坑：.tres/.res 都收（导出后可能变 .res）；非 UnitStats 静默跳过；要万无一失就显式填 recruit_pool。
func get_recruitable_players(refresh := false) -> Array[UnitStats]:
	if not refresh and not _recruit_cache.is_empty():
		return _recruit_cache
	var dir := DirAccess.open(RECRUIT_DIR)
	if dir == null:
		push_warning("Global: 打不开可招募队友目录 %s" % RECRUIT_DIR)
		return _recruit_cache
	var found: Array[UnitStats] = []
	for file_name in dir.get_files():
		if not (file_name.ends_with(".tres") or file_name.ends_with(".res")):
			continue
		var res := ResourceLoader.load(RECRUIT_DIR + file_name)
		if res is UnitStats:
			found.append(res)
	found.sort_custom(func(a: UnitStats, b: UnitStats) -> bool:
		return a.resource_path < b.resource_path)
	_recruit_cache = found
	return _recruit_cache


## 装备根目录（equipment/<类型>/item_*.tres）。MapNPC.sell_pool 留空时扫这里，新 .tres 自动上架。
const EQUIPMENT_DIR := "res://resources/items/equipment/"

## 装备扫描缓存（理由同 _recruit_cache）。
var _equipment_cache: Array[ItemBase] = []


## 货架排序键：等级下限 → 品质 → 名字。
## 只按价格排会让不同套的装备交错（低套高品比高套低品还贵），看起来一片乱。
static func equip_sort_less(a: ItemBase, b: ItemBase) -> bool:
	var ea := a as ItemEquipment
	var eb := b as ItemEquipment
	var la: int = ea.req_level if ea != null else 0
	var lb: int = eb.req_level if eb != null else 0
	if la != lb:
		return la < lb
	if a.item_tier != b.item_tier:
		return a.item_tier < b.item_tier
	return a.item_name < b.item_name

## 递归扫描 EQUIPMENT_DIR，按"栏位 → 价格 → 名字"排序返回。refresh = 忽略缓存。
## 排序是为了货架顺序稳定（买完不会整排挪位），且按栏位分组与背包 6 个装备栏对应。
## 只收 item_ 前缀，同目录的其他资源不会被当商品。
func get_all_equipment(refresh := false) -> Array[ItemBase]:
	if not refresh and not _equipment_cache.is_empty():
		return _equipment_cache
	var found: Array[ItemBase] = []
	_collect_equipment(EQUIPMENT_DIR, found)
	found.sort_custom(func(a: ItemBase, b: ItemBase) -> bool:
		if a.get_equip_type() != b.get_equip_type():
			return a.get_equip_type() < b.get_equip_type()
		return equip_sort_less(a, b))
	if found.is_empty():
		push_warning("Global: %s 里没扫到任何装备（目录结构应为 <类型>/item_*.tres）" % EQUIPMENT_DIR)
	_equipment_cache = found
	return _equipment_cache


## 递归收集 dir_path（末尾要带斜杠）下的 ItemEquipment。子目录打不开时静默返回。
func _collect_equipment(dir_path: String, out: Array[ItemBase]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file_name in dir.get_files():
		if not (file_name.ends_with(".tres") or file_name.ends_with(".res")):
			continue
		if not file_name.begins_with("item_"):
			continue
		var res := ResourceLoader.load(dir_path + file_name)
		if res is ItemEquipment:
			out.append(res)
	for sub_dir in dir.get_directories():
		_collect_equipment(dir_path + sub_dir + "/", out)


# ── 门派（SECTS 表的小工具）──

## 这个 id 是否是合法门派。
func is_sect(sect_id: String) -> bool:
	return SECTS.has(sect_id)


## 门派中文名；id 不存在时原样返回，便于日志排查。
func sect_name(sect_id: String) -> String:
	if not SECTS.has(sect_id):
		return sect_id
	return String(SECTS[sect_id]["name"])


## 门派介绍。⚠ 拜师面板已不显示它，留给门派图鉴 / 任务文本。
func sect_desc(sect_id: String) -> String:
	if not SECTS.has(sect_id):
		return ""
	return String(SECTS[sect_id]["desc"])


## 门派收哪些种族（UnitStats.Race 枚举值，按 UI 展示顺序）。
func sect_races(sect_id: String) -> Array:
	if not SECTS.has(sect_id):
		return []
	return SECTS[sect_id]["races"]


## 该门派是否收某个种族（race 是枚举值，不是中文名）。
func sect_accepts(sect_id: String, race: int) -> bool:
	return sect_races(sect_id).has(race)


## 种族限制文本，如"人族、仙族"。拜师按钮与 join_sect() 的拒绝理由共用。
func sect_races_text(sect_id: String) -> String:
	var parts: Array[String] = []
	for race_value in sect_races(sect_id):
		parts.append(UnitStats.race_display_name(int(race_value)))
	return "、".join(parts)


## ── 门派技能（SECT_SKILLS 的小工具）──

## 门派的技能表（passives / actives），没有则返回空字典。
func sect_skill_table(sect_id: String) -> Dictionary:
	if not SECT_SKILLS.has(sect_id):
		return {}
	return SECT_SKILLS[sect_id]


## 门派的被动技能数组（{id,name,stat,per_level,desc}）。
func sect_passives(sect_id: String) -> Array:
	return sect_skill_table(sect_id).get("passives", [])


## 门派的主动技能数组（{id,name,desc,...效果参数}）。
func sect_actives(sect_id: String) -> Array:
	return sect_skill_table(sect_id).get("actives", [])


## 全部技能的显示名（被动在前、主动在后）。
func sect_skill_names(sect_id: String) -> Array[String]:
	var out: Array[String] = []
	if sect_uses_gates(sect_id):
		for gate in sect_gates(sect_id):
			out.append(String(gate["name"]))
		return out
	for skill in sect_passives(sect_id):
		out.append(String(skill["name"]))
	for skill in sect_actives(sect_id):
		out.append(String(skill["name"]))
	return out


## ── 6 门技能结构（太虚剑宗先转，其余门派仍用 passives/actives）──

## 这个门派是否使用"6 门技能 + 法术"结构。
func sect_uses_gates(sect_id: String) -> bool:
	return sect_skill_table(sect_id).has("skills")


## 6 门技能数组。
func sect_gates(sect_id: String) -> Array:
	return sect_skill_table(sect_id).get("skills", [])


## 按 id 找一门技能（找不到返回空字典）。
func sect_gate(sect_id: String, gate_id: String) -> Dictionary:
	for gate in sect_gates(sect_id):
		if String(gate.get("id", "")) == gate_id:
			return gate
	return {}


## 一门技能下的法术数组。
func sect_gate_spells(gate: Dictionary) -> Array:
	return gate.get("spells", [])


## 按 id 找法术定义（返回副本，附 gate_id / gate_name）。
func sect_spell_def(sect_id: String, spell_id: String) -> Dictionary:
	for gate in sect_gates(sect_id):
		for spell in sect_gate_spells(gate):
			if String(spell.get("id", "")) == spell_id:
				var out: Dictionary = spell.duplicate()
				out["gate_id"] = String(gate.get("id", ""))
				out["gate_name"] = String(gate.get("name", ""))
				return out
	return {}


## 6 门结构下：法术 .tres 路径。优先 spell_<id>.tres，兼容旧的 skill_<id>.tres。
func sect_spell_scene_path(sect_id: String, spell_id: String) -> String:
	var base := "res://resources/skills/sect_skills/%s/" % sect_id
	var path := base + "spell_%s.tres" % spell_id
	if ResourceLoader.exists(path):
		return path
	path = base + "skill_%s.tres" % spell_id
	if ResourceLoader.exists(path):
		return path
	return ""


## 6 门结构下：加载法术的 SkillData（带缓存；找不到返回 null）。
func sect_spell_resource(sect_id: String, spell_id: String) -> SkillData:
	var key := "%s/%s" % [sect_id, spell_id]
	if _sect_skill_cache.has(key):
		return _sect_skill_cache[key]
	var path := sect_spell_scene_path(sect_id, spell_id)
	if path.is_empty():
		return null
	var res := load(path) as SkillData
	_sect_skill_cache[key] = res
	return res


## 主动技能在 level 级的目标数：取 targets 里"≤level 的最大档"；targets_all 返回 -1（显示"全体"）。
func sect_skill_targets(skill: Dictionary, level: int) -> int:
	if bool(skill.get("targets_all", false)):
		return -1
	var best := 1
	for entry in skill.get("targets", []):
		if level >= int(entry.get("level", 1)):
			best = maxi(best, int(entry.get("count", 1)))
	return best


## 目标数的显示文本（"全体" / "3 个"）。
func sect_skill_targets_text(skill: Dictionary, level: int) -> String:
	var count := sect_skill_targets(skill, level)
	if count < 0:
		return "全体"
	return "%d 个" % count


# ── 门派技能的 SkillData 资源（resources/skills/sect_skills/）──
# 约定：每个**主动**技能一份 .tres，路径 = resources/skills/sect_skills/<门派>/skill_<技能 id>.tres；
# 被动技能不需要资源（只是属性加成，见 GameRoot._apply_sect_passives）。
# 等级相关的东西（目标数阈值、每级加成、当前等级）仍在 SECT_SKILLS 表 + GameRoot.sect_skill_level()，
# 战斗开始时会把这些"烤"进技能的副本（见 GameRoot._make_player_team）。

var _sect_skill_cache: Dictionary = {}


## 技能 id 属于哪个门派（扫 SECT_SKILLS；找不到返回 ""）。
func sect_of_skill(skill_id: String) -> String:
	for sect_id in SECT_ORDER:
		for skill in sect_actives(sect_id):
			if String(skill["id"]) == skill_id:
				return sect_id
	return ""


## 门派技能的 .tres 路径（约定见上；技能不存在时返回 ""）。
func sect_skill_scene_path(skill_id: String) -> String:
	var sect_id := sect_of_skill(skill_id)
	if sect_id.is_empty():
		return ""
	return "res://resources/skills/sect_skills/%s/skill_%s.tres" % [sect_id, skill_id]


## 加载门派技能的 SkillData（带缓存；找不到返回 null，调用方自行兜底）。
func sect_skill_resource(skill_id: String) -> SkillData:
	if _sect_skill_cache.has(skill_id):
		return _sect_skill_cache[skill_id] as SkillData
	var path := sect_skill_scene_path(skill_id)
	if path.is_empty() or not ResourceLoader.exists(path):
		_sect_skill_cache[skill_id] = null
		return null
	var skill := load(path) as SkillData
	_sect_skill_cache[skill_id] = skill
	return skill


## 清空门派技能资源缓存（换了 .tres 想立刻生效时调；正常游戏流程用不到）。
func clear_sect_skill_cache() -> void:
	_sect_skill_cache.clear()


# ── UI 文本工具 ──

## 属性数值转 UI 文本：**一律显示整数**（四舍五入），内部计算仍然用 float。
## 例：43.375 → "43"，1.5 → "2"，0.4 → "1"（非 0 的值不会显示成 0，否则"暴击 +0%"看着像没生效）。
## ⚠ 故意不写 static：调用点都走 autoload 实例，static 被实例调用会刷 static_called_on_instance。
func format_stat(value) -> String:
	var f := float(value)
	var n := int(roundf(f))
	if n == 0 and not is_zero_approx(f):
		n = 1 if f > 0.0 else -1
	return str(n)


# ── UI 键盘焦点工具（主菜单 / 世界地图共用）──
## ↑↓/Enter/空格 交给 Godot 的 ui_*；W/S/E 是工程自定义动作，由各屏幕 _unhandled_input 调这里补上。
## E 不能靠 Input 模拟 ui_accept，这里直接 emit 按钮的 pressed（效果与点一下相同）。
## ⚠ 这几个函数故意不写 static，理由同 format_stat。

## 控件现在能否被键盘选中：可见、未禁用、focus_mode != NONE（null 返回 false）。
func can_focus(control: Control) -> bool:
	if control == null or not control.visible:
		return false
	if control is Button and (control as Button).disabled:
		return false
	return control.focus_mode != Control.FOCUS_NONE


## 递归收集容器里所有可按的 Button（树的顺序 = 视觉顺序）。只认 Button，避免容器自己成为焦点停靠点。
func collect_focusable(root: Node) -> Array[Control]:
	var out: Array[Control] = []
	for child in root.get_children():
		if child is Button and can_focus(child as Control):
			out.append(child as Control)
		out.append_array(collect_focusable(child))
	return out


## 在焦点环里前后循环（step ±1）。当前焦点不在环里时从第一个开始，保证 W/S 总能接手。
func step_focus(context: Node, ring: Array[Control], step: int) -> void:
	if ring.is_empty():
		return
	var current := context.get_viewport().gui_get_focus_owner()
	var index := ring.find(current)
	index = 0 if index < 0 else wrapi(index + step, 0, ring.size())
	ring[index].grab_focus()


## 按下当前焦点按钮（给 E 键用）。返回是否真的按到了（没焦点或置灰 = false）。
func activate_focused(context: Node) -> bool:
	var current := context.get_viewport().gui_get_focus_owner()
	if current is Button and not (current as Button).disabled:
		(current as Button).pressed.emit()
		return true
	return false


## 是否是交互事件（E / Enter / 空格）：优先 InputMap 的 interact 动作，没配则回落到硬编码按键。
## 空格也接受，是因为"空格 = 确认/交互"是大多数玩家的肌肉记忆；
##   keycode 在非 QWERTY 布局下可能是 0，所以同时看 physical_keycode 兜底。
func is_interact_event(event: InputEvent) -> bool:
	if InputMap.has_action(&"interact") and event.is_action_pressed(&"interact"):
		return true
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return false
	var code: int = event.keycode if event.keycode != 0 else event.physical_keycode
	return code == KEY_E or code == KEY_ENTER or code == KEY_KP_ENTER or code == KEY_SPACE


## 方格布局用 W A S D 移动焦点（背包格子、商人货架共用）。返回是否消费了事件。
## 用 find_valid_focus_neighbor 按几何位置找邻居，而不是环里 ±columns：空格 / 买不起的货不进环，
## 线性偏移会错位；几何查找还会自动跳过不可聚焦控件。
func grid_nav(event: InputEvent, context: Node) -> bool:
	var side := -1
	if event.is_action_pressed("move_up"):
		side = SIDE_TOP
	elif event.is_action_pressed("move_down"):
		side = SIDE_BOTTOM
	elif event.is_action_pressed("move_left"):
		side = SIDE_LEFT
	elif event.is_action_pressed("move_right"):
		side = SIDE_RIGHT
	if side < 0:
		return false
	var viewport := context.get_viewport()
	# 变量别叫 owner：那是 Node.owner 的同名属性，编辑器会报 shadowing 警告
	var focus_owner := viewport.gui_get_focus_owner()
	# 焦点还不在方格上时（例如刚打开面板）先不动，交给 _set_focus_ring() 的初始聚焦
	if focus_owner != null:
		var neighbor := focus_owner.find_valid_focus_neighbor(side)
		if neighbor != null:
			neighbor.grab_focus()
	viewport.set_input_as_handled()
	return true


## 稀有度 → 卡片样式（StyleBoxFlat），给 add_theme_stylebox_override("panel", ...) 用。
## ⚠ 返回的是共享 const 本体，不是副本：只能读，改属性会污染全局所有同稀有度卡片。
## 兜底：没匹配上的值（含非法整数）返回红色史诗样式。
func get_tier_style(tier: UpgradeTier) -> StyleBoxFlat:
	match tier:
		UpgradeTier.COMMON:
			return COMMON_STYLE
		UpgradeTier.RARE:
			return RARE_STYLE
		UpgradeTier.EPIC:
			return EPIC_STYLE
		UpgradeTier.MYTHIC:
			return MYTHIC_STYLE
		_:
			return LEGENDARY_STYLE


# ── 全局消息栏（左下角，地图 / 战斗共用一份）──

## 挂在 autoload 上，所以切场景不会被销毁。
var msg_log: Control = null
## 最多保留多少行。
var msg_log_max := 300

## 画在地图之上、游戏 UI 之下：低于世界/战斗/主界面的 UI 层（10），
## 商店、属性、背包等面板打开时才能盖住它，不再挡住按钮。
const MSG_LOG_LAYER := 5


func _ready() -> void:
	UiSkin.load_preference()
	_ensure_msg_log()
	_add_screen_frame()


## 细边沿整个视口伸缩，中央留空。地图、战斗与菜单共用这一层。
func _add_screen_frame() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ScreenFrameLayer"
	layer.layer = 90
	add_child(layer)

	var frame := NinePatchRect.new()
	frame.name = "ScreenFrame"
	UiSkin.refresh_screen_frame(frame)
	UiSkin.changed().connect(UiSkin.refresh_screen_frame.bind(frame))
	frame.draw_center = false
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.patch_margin_left = 54
	frame.patch_margin_top = 54
	frame.patch_margin_right = 54
	frame.patch_margin_bottom = 54
	layer.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ensure_msg_log() -> void:
	# 先清掉同名旧层，保证全局只有一份（防止热重载/重复调用堆出两层）
	var stale := get_node_or_null("GlobalMsgLog")
	if stale != null and stale != (msg_log.get_parent() if msg_log != null else null):
		stale.queue_free()
		stale = null
	if msg_log != null and is_instance_valid(msg_log):
		return
	var layer := CanvasLayer.new()
	layer.name = "GlobalMsgLog"
	layer.layer = MSG_LOG_LAYER
	add_child(layer)
	msg_log = load("res://scenes/shared/msg_log.gd").new()
	msg_log.name = "MsgLog"
	layer.add_child(msg_log)
	msg_log.setup(msg_log_max)
	print("[GlobalMsgLog] 创建消息栏 layer=%d" % MSG_LOG_LAYER)


## 往全局消息栏推一条。任何场景都可以直接调 Global.push_log("...").
func push_log(text: String) -> void:
	if String(text).strip_edges().is_empty():
		return
	_ensure_msg_log()
	if msg_log != null:
		msg_log.push(text)


## 清空（开新档时调）。
func clear_log() -> void:
	if msg_log != null:
		msg_log.clear()
