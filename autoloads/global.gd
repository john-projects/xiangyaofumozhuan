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
const LEGENDARY_STYLE = preload("uid://v4id7ydojihc")           # 传说（红）
const MYTHIC_STYLE = preload("res://styles/mythic_style.tres")  # 史诗（橙）
const RARE_STYLE = preload("uid://5vcw7m8i2ilu")                # 精良（蓝）

## 道具稀有度。数值必须与 .tres 里存的整数一致，只能在末尾追加成员。
enum UpgradeTier{
	COMMON,     # 0：普通（白）
	RARE,       # 1：精良（蓝）
	EPIC,       # 2：优秀（紫）
	LEGENDARY,  # 3：传说（红）
	MYTHIC      # 4：史诗（橙）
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
				"lore": "开派祖师陆太虚在东海观潮，见浪头碎于礁石而剑意自生，归来立下御剑一脉。此法看似只练臂力，实为万剑之根，太虚弟子终身不离。",
				"desc": "御剑淬锋，每级增物攻四点，满阶四百。剑修诸法皆以物攻为基，此技当先。",
				"effect": "每级物攻 +4，满级 +400。",
				"spells": [
					{"id": "sanchi_qingfeng", "name": "三尺青锋", "unlock": 1,
						"desc": "单体一剑，倍率二点二。耗蓝甚微，不涉冷却，最宜起手试探、补刀收命。",
						"effect": "单体物理，2.2 倍物攻；耗蓝 6，无冷却。",
						"lore": "太虚入门第一式，传自山门守剑人。剑只出三尺，不求远，只求快；新弟子用它练胆，老弟子用它收命。"},
					{"id": "hengsao_qianjun", "name": "横扫千军", "unlock": 30,
						"desc": "自损一成气血，连斩三段，暴击逐段而增；斩毕力竭，虚弱一回合。",
						"effect": "单体 3 段斩击，每段 0.8/1.0/1.2 倍物攻；暴击率逐段 +10%/+20%/+30%；消耗自身 10% 气血，用后虚弱 1 回合；冷却 2。",
						"lore": "一位太虚师兄在乱军中剑折，以断剑横扫三匝，竟杀出重围。后人补全成三连斩，威力极大，但用后会脱力一息。"},
				],
			},
			{
				"id": "taixu_jianzhen", "name": "太虚剑阵", "stat": "speed", "per_level": 0.8,
				"lore": "三代掌门柳氏好棋，从棋局连环劫里悟出剑阵站位，从此太虚弟子结阵而行。阵成之后同门进退有据，最宜群战。",
				"desc": "剑阵身法，每级增速度零点八，满阶八十。点杀之位，贵在抢先。",
				"effect": "每级速度 +0.8，满级 +80。",
				"spells": [
					{"id": "jianyu", "name": "落英剑雨", "unlock": 1,
						"desc": "剑气化雨，覆盖三敌。清剿群小之主力，敌愈众，总伤愈厚。",
						"effect": "群体物理，攻击 3 个目标，每目标 1.2 倍物攻；耗蓝 10，冷却 1。",
						"lore": "太虚后山有片桃林，某代弟子见落花被剑气卷起，悟出以气驭剑、覆盖多敌之法。清小怪最省力。",
						"targets": [{"level": 1, "count": 3}]},
					{"id": "wanjian_guizong", "name": "万剑归宗", "unlock": 60,
						"desc": "四敌同伐，主目标受十成三，余者各受七成。先斩关键，再收残局。",
						"effect": "攻击 4 个目标；主目标 1.3 倍物攻，其余 3 个 0.91 倍；耗蓝 16，冷却 3；击杀任一目标清空冷却。",
						"lore": "太虚剑冢中万剑同鸣，四代宗主从中听出归宗二字，遂创此式。主目标受创最重，余者被剑气波及，适合先斩关键。",
						"targets": [{"level": 60, "count": 4}]},
				],
			},
			{
				"id": "taixu_xinjian", "name": "养剑心法", "stat": "health", "per_level": 12.0,
				"lore": "传自一位守剑庐的老仆，他三十年只做一件事：替弟子养剑。后来弟子才发现，养剑先养气，气足则剑不折。",
				"desc": "养剑蓄气，每级增气血十二，满阶一千二百。身板不厚，剑再快也站不住。",
				"effect": "每级气血上限 +12，满级 +1200。",
				"spells": [
					{"id": "liejia_shi", "name": "破甲式", "unlock": 1,
						"desc": "一剑裂甲，削敌物防一百五十，持续三回合。甲裂之后，同门物理皆得其利。",
						"effect": "单体 1.2 倍物攻；降低目标 150 物防，持续 3 回合；耗蓝 6。",
						"lore": "一位外门弟子在矿场做工，看匠人凿石先找裂缝，回山后悟出寻甲之隙。此式不重杀伤，重在让同门后续剑招吃得进去。"},
					{"id": "xinjian_wuhen", "name": "心剑无痕", "unlock": 60,
						"desc": "心剑无形，穿透二成五物防。甲厚如石者，此剑尤利。",
						"effect": "单体 2.6 倍物攻；无视 25% 物防；耗蓝 12，冷却 2。",
						"lore": "太虚有位从不带剑的长老，只以指代剑。他说剑在心里，甲再厚也挡不住心念。此式专破高防之敌。"},
				],
			},
			{
				"id": "taixu_jianyi", "name": "淬锋诀", "stat": "defense", "per_level": 2.5,
				"lore": "二代长老以肉身试剑，被劈出七道旧伤后写下这部炼体法。太虚剑修身板不厚，此法补的就是近身那一口气。",
				"desc": "淬锋炼体，每级增物防二点五，满阶二百五十。皮肉如铁，方敢近身。",
				"effect": "每级物防 +2.5，满级 +250。",
				"spells": [
					{"id": "liuyun_bu", "name": "流云步", "unlock": 1,
						"desc": "流云三步，自身速度增三十、闪避增一成五，持续三回合。先手与保命，皆在一瞬。",
						"effect": "自身速度 +30、闪避 +15%，持续 3 回合；耗蓝 8，冷却 2。",
						"lore": "采自山间流云，某代女弟子观云影移步而创。步法轻，先手快，遇到躲不开的杀招也能侧身避过。"},
					{"id": "yujian_qianli", "name": "御剑千里", "unlock": 30,
						"desc": "御剑千里，本回合速度增五十。抢一速点杀，或脱身于集火之外。",
						"effect": "自身速度 +50，持续 1 回合；耗蓝 10，冷却 3。",
						"lore": "太虚弟子下山历练，被仇家围于断桥，情急之下以剑御风、一瞬千里。此法只求一回合的极速，抢杀或脱身都极好用。"},
				],
			},
			{
				"id": "taixu_shenfa", "name": "灵犀剑意", "stat": "mana", "per_level": 8.0,
				"lore": "某代弟子在灵犀潭边静坐七日，忽觉水中倒影比本尊先动，遂悟意先于剑。此法练的是剑路长短，不是蛮力。",
				"desc": "灵犀通玄，每级增魔法八点，满阶八百。剑气绵长，方能连招。",
				"effect": "每级魔法上限 +8，满级 +800。",
				"spells": [
					{"id": "renjian_heyi", "name": "人剑合一", "unlock": 1,
						"desc": "人剑合一，三回合内伤害增一成五，且剑法无视一成五防御。太虚爆发之枢。",
						"effect": "自身伤害 +15%，剑法无视 15% 防御，持续 3 回合；耗蓝 5，无冷却。",
						"lore": "太虚剑冢守墓人一生未娶，与剑同眠，临终前将人即是剑的心得刻在石壁上。此法一开，剑势陡增，连护体罡气都能削开一线。"},
					{"id": "jianxin_tongming", "name": "剑心通明", "unlock": 60,
						"desc": "剑心通明，解自身一负面，暴伤增四成，持续三回合。心明则剑利。",
						"effect": "解除自身 1 个负面；暴击伤害 +40%，持续 3 回合；耗蓝 8，冷却 2。",
						"lore": "某代宗主被心魔所困，于雷雨中静坐一夜，天明时心魔自散，留下心明则剑利的批注。此法能解自身负面，也能让暴伤更上一层。"},
				],
			},
			{
				"id": "taixu_jiandian", "name": "太虚剑典", "stat": "crit_rate", "per_level": 0.15,
				"lore": "太虚祖师飞升前留下一页残章，历代宗主只敢续写，不敢改字。典中无招，只论何时出剑，是太虚弟子的最后一道门槛。",
				"desc": "太虚剑典，每级增暴击零点一五成，满阶一成五。剑出见血，此技定生死。",
				"effect": "每级暴击率 +0.15%，满级 +15%。",
				"spells": [
					{"id": "taixu_shenjian", "name": "太虚神剑", "unlock": 90,
						"desc": "四段斩首，目标气血愈残，其伤愈重；击杀返还半数冷却（冷却四回合）。",
						"effect": "单体 4 段斩击，每段 0.6/0.7/0.8/0.9 倍物攻；目标每损失 1% 气血，伤害 +0.5%（最多 +50%）；耗蓝 5，冷却 4；击杀返还 50% 冷却。",
						"lore": "太虚祖师飞升前最后一战，一剑化四影，斩尽来犯之敌。此式是太虚镇派绝技，目标越残，剑势越重；若一剑建功，冷却也能回转。"},
				],
			},
		],
	},

	"piaomiao": {
		"skills": [
			{
				"id": "piaomiao_yunhai", "name": "云海心法", "stat": "speed", "per_level": 1.2,
				"lore": "缥缈开府祖师本是采药人，在云海迷路七日，靠听风辨路走出，遂悟身轻如云。此法是缥缈一切身法的根，练成后出手总比旁人快半拍。",
				"desc": "云海吐纳，每级增速度一点二，满阶一百二。五派之中，身法第一。",
				"effect": "每级速度 +1.2，满级 +120。",
				"spells": [
					{"id": "piaomiao_jianzhi", "name": "缥缈剑指", "unlock": 1,
						"desc": "固定伤害，初击二敌，三十级三敌，六十级四敌。无视防御，甲厚亦难挡。",
						"effect": "固定伤害；伤害 12 + 1.6×等级；耗蓝 5。",
						"lore": "仙府有位不佩剑的先生，以指代剑教弟子点穴。后来弟子才知道，指上凝的是剑气，不是指力。此法无视防御，打高防怪最稳。",
						"targets": [{"level": 1, "count": 2}, {"level": 30, "count": 3}, {"level": 60, "count": 4}]},
					{"id": "yunyong_fengqi", "name": "云涌风起", "unlock": 30,
						"desc": "单体固定重创，并削敌速度五十，持续两回合。先压其速，再夺其序。",
						"effect": "单体固定伤害 24 + 2.2×等级；降低目标速度 50，持续 2 回合；耗蓝 10。",
						"lore": "某代府主在海上遇飓风，借风势打出一道云气，把追兵吹得阵脚大乱。此法伤高，还能压住对方速度，先手争夺时极好用。"},
				],
			},
			{
				"id": "piaomiao_jue", "name": "缥缈诀", "stat": "health", "per_level": 14.0,
				"lore": "二代府主见云海聚散无常，悟出身可散、气不可散的养气法。封系最怕被人集火，此法补的就是站场的底气。",
				"desc": "缥缈诀，每级增气血十四，满阶一千四。封系易遭集火，血厚方能立阵。",
				"effect": "每级气血上限 +14，满级 +1400。",
				"spells": [
					{"id": "fengling_jue", "name": "封灵诀", "unlock": 1,
						"desc": "封敌法术三回合，使其不能施法。法系头领遇此，如剑折锋。",
						"effect": "封印单体法术 3 回合；基础命中 75%；耗蓝 5。",
						"lore": "传自仙府禁地的一卷残符，符上只有半句咒文。历代弟子补全后才发现，这半句足以让一个法修三息之内无咒可念。"},
					{"id": "dingshen_fu", "name": "定身符", "unlock": 30,
						"desc": "封敌物理与法术二回合。一符落定，两息安宁。",
						"effect": "封印单体物理与法术 2 回合；基础命中 75%；耗蓝 10，冷却 3。",
						"lore": "一位符师在闹市见卖艺者点穴定人，回去琢磨三年，把点穴换成了符。此符一落，目标物理法术皆封，给队伍两回合喘息。"},
				],
			},
			{
				"id": "piaomiao_xianling", "name": "仙灵护体", "stat": "defense", "per_level": 2.5,
				"lore": "一位守府仙鹤化形报恩，将翎羽炼成护体法门传给府主。此法不主动伤人，却能让近身的刀剑慢上三分。",
				"desc": "仙灵护体，每级增物防二点五，满阶二百五。剑来不惊，方为封家。",
				"effect": "每级物防 +2.5，满级 +250。",
				"spells": [
					{"id": "shixin_zhou", "name": "失心咒", "unlock": 30,
						"desc": "封敌法术三回合，并削其物防、法防各一百二。法散则身亦虚。",
						"effect": "封印单体法术 3 回合（80%）；降低其物防、法防各 120，持续 3 回合；耗蓝 10，冷却 3。",
						"lore": "仙府叛徒带走的半部咒书，后来被追回时只剩失心一篇。此咒封法之余还能削防，法系队友接上就见效。"},
					{"id": "taixu_fengtian", "name": "太虚封天", "unlock": 60,
						"desc": "群体封印，对全体敌人各判一次（基础五成）。清场之前，先封其天。",
						"effect": "群体封印，对全体敌人各判定一次，基础命中 50%；耗蓝 5。",
						"lore": "仙府与太虚剑宗交好时，两派掌门合力推演出的群封法阵。此法覆盖全体，命中不算高，但一旦落成，清场就只是时间问题。"},
				],
			},
			{
				"id": "piaomiao_xuanbing", "name": "玄冰心经", "stat": "spell_defense", "per_level": 2.5,
				"lore": "玄冰洞中有一汪千年不化的寒潭，某代弟子在潭底石壁发现前人刻下的吐纳法。此法专御法潮，法系对轰时最见功效。",
				"desc": "玄冰心经，每级增法防二点五，满阶二百五。法潮汹涌，冰心不动。",
				"effect": "每级法防 +2.5，满级 +250。",
				"spells": [
					{"id": "qingxin_zhou", "name": "清心咒", "unlock": 1,
						"desc": "解单个队友之封印及一切负面。心清则邪退。",
						"effect": "解除单个队友的封印及所有负面状态；耗蓝 8，冷却 2。",
						"lore": "一位医修在瘟疫中为救人，把解封与解毒合为一咒。此咒能解队友封印与所有负面，是封系对局里的救命符。"},
					{"id": "jinghua_shuiyue", "name": "镜花水月", "unlock": 60,
						"desc": "镜花水月，自身两回合内法术躲避增四成。法潮加身，亦可全身。",
						"effect": "自身法术躲避 +40%，持续 2 回合；耗蓝 10，冷却 3。",
						"lore": "仙府镜池旁常有水雾，某代弟子观水中月影悟出以虚避实。此法一开，法术难沾身，硬吃群秒时最划算。"},
				],
			},
			{
				"id": "piaomiao_naqi", "name": "纳气吐纳", "stat": "mana", "per_level": 10.0,
				"lore": "缥缈弟子每日在云海吐纳，久而久之发现气长则法长。此法练的是蓝量，封印、解封、群控都能多放几轮。",
				"desc": "纳气吐纳，每级增魔法十点，满阶一千。气长则控长，气竭则法断。",
				"effect": "每级魔法上限 +10，满级 +1000。",
				"spells": [
					{"id": "tayun_bu", "name": "踏云步", "unlock": 1,
						"desc": "踏云三步，为三名队友增速三十，持续三回合。云路既开，全队先行。",
						"effect": "为 3 个队友速度 +30，持续 3 回合；耗蓝 10，冷却 2。",
						"lore": "采自仙府迎客的云路，三位弟子同行时悟出云可载众。此法能给三名队友提速，全队抢在敌人之前动手。",
						"targets": [{"level": 1, "count": 3}]},
					{"id": "lingtai_qingming", "name": "灵台清明", "unlock": 30,
						"desc": "灵台清明，使自身或单个队友抗封增三成，持续四回合。符未落，心先定。",
						"effect": "自身或单个队友封印抵抗 +30%，持续 4 回合；耗蓝 8，冷却 2。",
						"lore": "一位被封印困了半生的长老，临终前把如何不被封写成此法。符未落下，心先定了，封印自然难中。"},
				],
			},
			{
				"id": "piaomiao_xiandian", "name": "缥缈仙典", "stat": "seal_hit", "per_level": 0.2,
				"lore": "仙府初立时，第一任府主以自身封印心得写成三卷，后世只续不改。典中讲的是如何让符落得准，是封系压箱底的传承。",
				"desc": "缥缈仙典，每级增封印命中零点二成，满阶二成。抗性愈高，愈见此法之贵。",
				"effect": "每级封印命中 +0.2%，满级 +20%。",
				"spells": [
					{"id": "xianfu_zhenhun", "name": "仙府镇魂", "unlock": 90,
						"desc": "必中强控，封印单体两回合，无视抗封与抗封状态（冷却五回合）。镇其魂，锁其身。",
						"effect": "必中封印单体 2 回合，无视抗封；耗蓝 20，冷却 5。",
						"lore": "仙府开府祖师留下的最后一道禁术，非府主不得修。此法不讲命中，只讲结果：被镇者两回合内，什么也做不了。"},
				],
			},
		],
	},

	"zixiao": {
		"skills": [
			{
				"id": "zixiao_leiti", "name": "紫霄雷体", "stat": "spell_damage", "per_level": 4.5,
				"lore": "紫霄开山真人本是个铁匠，日日以雷火淬剑，后来索性以雷淬身。此法是紫霄雷法的根，法攻越高，雷越重。",
				"desc": "雷法淬炼，每级增法攻四点五，满阶四百五。紫霄诸雷，皆以此为基。",
				"effect": "每级法攻 +4.5，满级 +450。",
				"spells": [
					{"id": "wulei_zhengfa", "name": "五雷正法", "unlock": 1,
						"desc": "单体雷伤，倍率二点四。紫霄最稳之单点，宜开局压血。",
						"effect": "单体雷系法伤，2.4 倍法攻；耗蓝 5。",
						"lore": "紫霄最正统的入门雷法，传自道家五雷法脉。此法单点最稳，耗蓝不高，开局压血线最合适。"},
					{"id": "tianlei_yin", "name": "天雷引", "unlock": 30,
						"desc": "单体雷法，倍率一点六；四成五概率再落一雷（零点八倍）。雷引雷，天引天。",
						"effect": "单体雷法 1.6 倍法攻；45% 概率追加一次 0.8 倍落雷；耗蓝 8，冷却 1。",
						"lore": "一位弟子在雷雨天被两道雷同时劈中，醒来后悟出雷可引雷。此法有几率再落一雷，运气好时单体爆发极高。"},
				],
			},
			{
				"id": "zixiao_tianlei", "name": "天雷淬体", "stat": "defense", "per_level": 3.0,
				"lore": "二代掌门渡劫失败，半边身子被雷劈焦，却活了下来。此后他把雷劫炼体的法门传给弟子，紫霄法修从此不再一味怕近身。",
				"desc": "雷劫炼体，每级增物防三点，满阶三百。法修身薄，此为第一重甲。",
				"effect": "每级物防 +3，满级 +300。",
				"spells": [
					{"id": "leidong_jiutian", "name": "雷动九天", "unlock": 1,
						"desc": "群体雷法，初击三敌，三十级四敌，六十级五敌。紫霄日常清场之术。",
						"effect": "群体雷法；每目标 1.3 倍法攻；耗蓝 5。",
						"lore": "紫霄开山真人渡劫时，九道天雷同时落下，把整座山头犁了一遍。后人依样画符，成了紫霄最常用的群雷。",
						"targets": [{"level": 1, "count": 3}, {"level": 30, "count": 4}, {"level": 60, "count": 5}]},
					{"id": "leiting_wanjun", "name": "雷霆万钧", "unlock": 60,
						"desc": "高耗蓝群雷，固定四敌，单体之伤高于雷动九天。蓝足则换此术。",
						"effect": "群体雷法，固定 4 目标，每目标 1.6 倍法攻；耗蓝 14，冷却 2。",
						"lore": "三代掌门嫌雷动九天不够重，闭关三年，把四道雷压成一道。此法耗蓝极凶，但单目标之伤远胜寻常群雷。",
						"targets": [{"level": 60, "count": 4}]},
				],
			},
			{
				"id": "zixiao_gangqi", "name": "罡气护身", "stat": "spell_defense", "per_level": 3.0,
				"lore": "一位长老在雷池边打坐，雷火绕身不散，遂悟出罡气护体。此法专御法术，同门斗法时罡气厚的一方总能多站一息。",
				"desc": "罡气护身，每级增法防三点，满阶三百。同门斗法，罡气厚者先立。",
				"effect": "每级法防 +3，满级 +300。",
				"spells": [
					{"id": "wulei_huti", "name": "五雷护体", "unlock": 1,
						"desc": "自身三回合内得雷罡护盾，受击反弹三成雷系法伤。近战愈众，反噬愈重。",
						"effect": "自身获得雷罡护盾：受击反弹 30% 雷系法伤，持续 3 回合；耗蓝 8，冷却 3。",
						"lore": "一位雷修被仇家近身围杀，情急之下把雷罡布满全身，伤他的人反被雷火灼伤。此法专克近战，敌人越密，反噬越重。"},
					{"id": "pomo_leiyin", "name": "破魔雷印", "unlock": 30,
						"desc": "单体雷法，倍率一点二，并驱散目标一个增益。带盾之敌，一印破之。",
						"effect": "单体雷法 1.2 倍法攻；驱散目标 1 个增益；耗蓝 8，冷却 2。",
						"lore": "紫霄与魔道交手时，常被对方的护身增益拖住。一位长老遂创此印，一印落下，先破增益，再谈杀伤。"},
				],
			},
			{
				"id": "zixiao_xuanyuan", "name": "玄元道心", "stat": "health", "per_level": 12.0,
				"lore": "紫霄弟子入门要在雷声中静坐，坐得住才传此法。道心定，气血稳，连续引雷也不至于被反噬。",
				"desc": "玄元道心，每级增气血十二，满阶一千二。心定，方引第二道天雷。",
				"effect": "每级气血上限 +12，满级 +1200。",
				"spells": [
					{"id": "leiguang_fuzu", "name": "雷光缚足", "unlock": 1,
						"desc": "雷击二敌，并削其速度四十，持续两回合。雷光缚足，群敌难行。",
						"effect": "雷击 2 个目标，每目标 0.9 倍法攻；降低其速度 40，持续 2 回合；耗蓝 10，冷却 1。",
						"lore": "某代弟子追敌不下，便把雷光缠在对方脚踝上。此法伤不算高，但能压住两个目标的速度，群战里很实用。",
						"targets": [{"level": 1, "count": 2}]},
					{"id": "tiangang_fadun", "name": "天罡法盾", "unlock": 60,
						"desc": "为全体队友增法防一百，持续三回合。天罡为盾，法潮不侵。",
						"effect": "全体队友法防 +100，持续 3 回合；耗蓝 12，冷却 3。",
						"lore": "紫霄与仙府论道时，对方群法厉害，紫霄长老便以天罡之气结盾。此法覆盖全队，法潮涌来时最见功效。"},
				],
			},
			{
				"id": "zixiao_yinlei", "name": "引雷真诀", "stat": "mana", "per_level": 12.0,
				"lore": "紫霄后山有一道终年不散的雷柱，某代弟子以身为引，把雷气纳入经脉。此法练的是蓝量，紫霄群雷连绵不绝，靠的就是这一口雷元。",
				"desc": "引雷真诀，每级增魔法十二，满阶一千二。五派蓝量之最，群雷连绵不绝。",
				"effect": "每级魔法上限 +12，满级 +1200。",
				"spells": [
					{"id": "zixiao_ningshen", "name": "紫霄凝神", "unlock": 1,
						"desc": "自身法攻增二十、法术暴击增一成，持续三回合。群雷之前，先凝其神。",
						"effect": "自身法攻 +20、法术暴击 +10%，持续 3 回合；耗蓝 5。",
						"lore": "一位弟子在雷暴中凝神不散，发现神聚则雷聚。此法能同时提法攻与法暴，是群雷前的标准起手。"},
					{"id": "leishen_jiangshi", "name": "雷神降世", "unlock": 60,
						"desc": "自身暴伤增五成，物防减一百，持续三回合。先伤己，再伤人。",
						"effect": "自身暴击伤害 +50%、物防 -100，持续 3 回合；耗蓝 12，冷却 3。",
						"lore": "紫霄禁术之一，以自身物防为代价换雷神附体。此法暴伤极高，但身板会变脆，适合已经压住场面时收尾。"},
				],
			},
			{
				"id": "zixiao_shendian", "name": "紫霄神典", "stat": "crit_rate", "per_level": 0.15,
				"lore": "开派真人飞升前把毕生雷法写成一典，最后一页只有一个暴字。后世弟子参悟多年，才知那是雷法暴击的门槛。",
				"desc": "紫霄神典，每级增法术暴击零点一五成，满阶一成五。雷落成劫，一念清场。",
				"effect": "每级法术暴击 +0.15%，满级 +15%。",
				"spells": [
					{"id": "jiuxiao_shenlei", "name": "九霄神雷劫", "unlock": 90,
						"desc": "全体雷伤，倍率一点四，附「感电」两回合（每回合损最大气血半成），冷却四回合。",
						"effect": "全体雷系法伤 1.4 倍法攻；附加「感电」2 回合，每回合损失 5% 最大气血；耗蓝 20，冷却 4。",
						"lore": "紫霄开派祖师引九霄天劫未成，留下一道劫雷种子。后世只有宗主能引动，雷落之后还会附感电，是紫霄的镇派收场。"},
				],
			},
		],
	},

	"wanyao": {
		"skills": [
			{
				"id": "wanyao_baicao", "name": "百草心经", "stat": "spell_damage", "per_level": 3.5,
				"lore": "万药谷开谷祖师本是个走方郎中，尝遍百草后写下这部心经。此法既是疗愈之基，也是毒术之源，谷中弟子人人要背。",
				"desc": "百草入药，每级增法攻三点五，满阶三百五。疗愈与毒伤，皆出此技。",
				"effect": "每级法攻 +3.5，满级 +350。",
				"spells": [
					{"id": "huichun_jue", "name": "回春诀", "unlock": 1,
						"desc": "为队友回血并附持续回春；二十五、五十、七十五级目标增至三、四、五。",
						"effect": "为队友回复气血（治疗量 ×1.0）并附加持续回血（每回合 ×0.35，3 回合）；耗蓝 5。",
						"lore": "万药谷最普通的入门治疗术，传自那位走方郎中。此法能同时照顾多名队友，还能留下持续回血，日常刷怪最省心。",
						"targets": [{"level": 1, "count": 2}, {"level": 25, "count": 3}, {"level": 50, "count": 4}, {"level": 75, "count": 5}]},
					{"id": "ganlu_shu", "name": "甘露术", "unlock": 30,
						"desc": "单体大疗，目标气血愈低，其疗愈高（至多加一倍）。急救残躯，一滴回春。",
						"effect": "单体回复气血（治疗量 ×3.0）；目标每损失 1% 气血，治疗 +1%（最多 +100%）；耗蓝 10，冷却 1。",
						"lore": "一位医修在战场上找不到干净水，便以药气凝成甘露喂给重伤的同门。此法血越低奶越多，专门用来急救。"},
				],
			},
			{
				"id": "wanyao_yaowang", "name": "药王体魄", "stat": "health", "per_level": 16.0,
				"lore": "药王谷第三代谷主天生体弱，便以药汤洗骨、以药气养身，活到一百二十岁。此法练的是血厚，医者要最后一个倒下。",
				"desc": "药王淬体，每级增气血十六，满阶一千六。五派血厚之最，医者当最后倒下。",
				"effect": "每级气血上限 +16，满级 +1600。",
				"spells": [
					{"id": "qisi_huisheng", "name": "起死回生", "unlock": 1,
						"desc": "复活一名倒地队友，复其三成气血。魂未远者，可唤而归。",
						"effect": "复活 1 名倒地队友，恢复其 30% 气血；耗蓝 20，冷却 3。",
						"lore": "万药谷禁术之一，据说是某代谷主为救爱徒，在阎王殿前守了一夜换来的。此法能拉回一名倒地队友，但耗蓝极重。"},
					{"id": "jinzhen_dujie", "name": "金针渡劫", "unlock": 60,
						"desc": "全体队友少量回血，并随机解一负面。金针落处，劫数自消。",
						"effect": "全体队友回复少量气血（治疗量 ×0.8），并随机解除 1 个负面；耗蓝 16，冷却 3。",
						"lore": "一位针师在瘟疫里用金针封住病人穴道，硬生生把人从鬼门关拖回来。此法群体小疗兼净化，队伍被控时很好用。"},
				],
			},
			{
				"id": "wanyao_qingnang", "name": "青囊医术", "stat": "defense", "per_level": 2.8,
				"lore": "传自一位游方医者，他背着一只旧青囊走遍乱世，临终把囊中笔记留在谷口。此法讲的是医者如何自保，物防就是这么来的。",
				"desc": "青囊医术，每级增物防二点八，满阶二百八。医者被围，此为护身之术。",
				"effect": "每级物防 +2.8，满级 +280。",
				"spells": [
					{"id": "yaowu_miman", "name": "药雾弥漫", "unlock": 1,
						"desc": "药雾化毒，固定伤害；初击二敌，三十级三敌，六十级四敌，并附中毒。",
						"effect": "固定伤害；伤害 10 + 1.3×等级；附加中毒 3 回合，每回合 5% 最大气血；耗蓝 5。",
						"lore": "谷中药圃起雾时，虫蚁成片落地，弟子才发现雾里有毒。此法固定伤害，清小怪很稳，还会留下中毒。",
						"targets": [{"level": 1, "count": 2}, {"level": 30, "count": 3}, {"level": 60, "count": 4}]},
					{"id": "shigu_duzhang", "name": "蚀骨毒瘴", "unlock": 30,
						"desc": "使三敌中毒，每回合损最大气血半成，持续三回合。骨先朽，人犹立。",
						"effect": "使 3 个敌人中毒 3 回合，每回合损失 4% 最大气血；耗蓝 12，冷却 2。",
						"lore": "万药谷后山有一片毒瘴，连骨头都能化掉。某代长老取瘴气炼成此法，专用来磨高血头领。"},
				],
			},
			{
				"id": "wanyao_lingcao", "name": "灵草护心", "stat": "spell_defense", "per_level": 2.8,
				"lore": "谷中有一片灵草地，常年有瘴气，守草人却从不生病。后来弟子发现，他贴身带着一株护心草。此法练的是法防。",
				"desc": "灵草护心，每级增法防二点八，满阶二百八。双防均衡，方立中军。",
				"effect": "每级法防 +2.8，满级 +280。",
				"spells": [
					{"id": "wanling_zhufu", "name": "万灵祝福", "unlock": 1,
						"desc": "全体队友伤害增一成五，持续三回合。草木有灵，分而愈盛。",
						"effect": "全体队友伤害 +15%，持续 3 回合；耗蓝 5。",
						"lore": "谷中弟子相信草木有灵，便把灵草之气分给队友。此法能提升全队伤害，物理法系都吃，开团先挂最划算。",
						"buff_all": true},
					{"id": "lingjia_huxin", "name": "灵甲护心", "unlock": 60,
						"desc": "全体队友物防、法防各增一百，持续三回合。灵甲加身，刀兵难入。",
						"effect": "全体队友物防 +100、法防 +100，持续 3 回合；耗蓝 12，冷却 3。",
						"lore": "一位药农把灵草编成甲衣，穿它进山采药，几十年没被野兽咬伤。此法给全队加双防，扛群攻时很实在。"},
				],
			},
			{
				"id": "wanyao_danding", "name": "丹鼎吐纳", "stat": "mana", "per_level": 10.0,
				"lore": "万药谷丹房有一口老鼎，鼎下火候全靠吐纳控制。此法练的是蓝量，群疗、复活、净化都靠这口气撑着。",
				"desc": "丹鼎吐纳，每级增魔法十点，满阶一千。群疗、复活、净化，皆赖此气。",
				"effect": "每级魔法上限 +10，满级 +1000。",
				"spells": [
					{"id": "qingmu_shengji", "name": "青木生机", "unlock": 1,
						"desc": "为单个队友附「生机」三回合：受致命伤时留一气（触发一次）。青木不死，生机不绝。",
						"effect": "为单个队友附加「生机」3 回合：受到致命伤时保留 1 点气血，触发 1 次后消失；耗蓝 10，冷却 3。",
						"lore": "谷中有一棵千年青木，雷劈三次都没死。某代谷主从树心取出一缕生机，炼成保命之法。此法能挡一次致命伤。"},
					{"id": "huadu_guiyuan", "name": "化毒归元", "unlock": 30,
						"desc": "吸敌二成五最大魔法，化为自身气血。以毒养身，以敌养我。",
						"effect": "吸取单个敌人 25% 最大魔法，并按 1:1 转化为自身气血；耗蓝 8，冷却 2。",
						"lore": "一位毒师被仇家断粮，靠吸敌人法力续命，后来把这法子写进了谷中秘录。此法能抽蓝回血，打蓝多的法系头领很赚。"},
				],
			},
			{
				"id": "wanyao_shennong", "name": "神农本草经", "stat": "healing_pct", "per_level": 0.2,
				"lore": "谷中供着一部残经，据说是神农氏留下的。经中不讲药方，只讲何药治何症，后世医修的治疗效果都从这里来。",
				"desc": "神农本草经，每级增治疗效果零点二成，满阶二成。一草一木，皆成药力。",
				"effect": "每级治疗效果 +0.2%，满级 +20%。",
				"spells": [
					{"id": "wanxiang_huichun", "name": "万象回春", "unlock": 90,
						"desc": "全体大幅回血，并复活所有倒地队友（冷却五回合）。万象回春，枯骨生肉。",
						"effect": "全体队友回复大量气血（治疗量 ×2.5），并复活所有倒地队友（30% 气血）；耗蓝 30，冷却 5。",
						"lore": "万药谷镇谷绝技，传自开谷祖师。祖师说，医者最后的本事不是治伤，是把已经走的人叫回来。此法能全队大疗并复活所有倒地队友。"},
				],
			},
		],
	},

	"xingluo": {
		"skills": [
			{
				"id": "xingluo_mogong", "name": "星象魔功", "stat": "damage", "per_level": 4.5,
				"lore": "星罗教开教教主在魔渊观星三十年，从星象起落里悟出以星力淬体的法门。此法练的是物攻，星罗一切杀招都从这里起。",
				"desc": "星象入魔，每级增物攻四点五，满阶四百五。五派物攻之最，星罗诸术皆本于此。",
				"effect": "每级物攻 +4.5，满级 +450。",
				"spells": [
					{"id": "xingluo_mozhua", "name": "星罗魔爪", "unlock": 1,
						"desc": "单体二连。星罗起手之式，先叠星蚀，再续后招。",
						"effect": "单体 2 连击，每段 1.05 倍物攻；耗蓝 5。",
						"lore": "星罗教最基础的爪法，传自开教教主。爪出如星落，先叠星蚀，后续招式才吃得进去。"},
					{"id": "shihun_lianzhan", "name": "噬魂连斩", "unlock": 30,
						"desc": "单体二连；目标带星蚀时追加一记零点八倍重击，并附五成吸血。",
						"effect": "单体 2 连击，每段 1.0 倍物攻；目标带星蚀时追加 1 次 0.8 倍重击，附带 50% 吸血；耗蓝 10，冷却 1。",
						"lore": "一位星罗弟子被仇家追杀，情急之下连挥两爪，又在对方星蚀处补了一记重击，竟然反杀。此法带吸血，打带星蚀的目标最凶。"},
				],
			},
			{
				"id": "xingluo_moqu", "name": "魔躯淬炼", "stat": "health", "per_level": 15.0,
				"lore": "二代教主被正道围剿，身上中了十七刀仍能站着，靠的就是这副炼过的魔躯。此法练气血，耗血狂暴的前提是血够厚。",
				"desc": "魔躯淬炼，每级增气血十五，满阶一千五。以血换血，先须血厚。",
				"effect": "每级气血上限 +15，满级 +1500。",
				"spells": [
					{"id": "qunxing_yunluo", "name": "群星陨落", "unlock": 1,
						"desc": "初击三敌（三十级四敌、六十级五敌），各六成概率叠一层星蚀。群战叠印之本。",
						"effect": "群体物理，每目标 1.1 倍物攻；60% 概率各叠 1 层星蚀；耗蓝 5。",
						"lore": "星罗教在星陨之夜见过天石落地，教主便照着那个样子创了群攻爪法。此法能同时叠星蚀，是群战起手。",
						"targets": [{"level": 1, "count": 3}, {"level": 30, "count": 4}, {"level": 60, "count": 5}]},
					{"id": "xinghe_daojuan", "name": "星河倒卷", "unlock": 60,
						"desc": "全体物理伤害，自身气血愈低，其伤愈重（至多加六成）。残躯反噬，最是凶险。",
						"effect": "全体物理伤害，每目标 1.2 倍物攻；自身每损失 1% 气血，伤害 +0.6%（最多 +60%）；耗蓝 16，冷却 3。",
						"lore": "一位护法在重伤时被逼到绝路，索性把残余气血全灌进一爪，打出了远超平时的伤害。此法血越低越重，残血时最危险。"},
				],
			},
			{
				"id": "xingluo_yexing", "name": "夜行身法", "stat": "speed", "per_level": 0.8,
				"lore": "星罗教众多在夜里行动，某代护法观夜猫捕鼠，悟出无声步。此法练速度，先手贴脸是星罗的起手式。",
				"desc": "夜行身法，每级增速度零点八，满阶八十。夜行无声，先手贴面。",
				"effect": "每级速度 +0.8，满级 +80。",
				"spells": [
					{"id": "xingxiang_eyun", "name": "星象厄运", "unlock": 1,
						"desc": "诅咒三敌，各叠一层星蚀（每层降双防半成，至多三层，持续四回合）。战前先布星痕。",
						"effect": "诅咒 3 个敌人，各叠 1 层星蚀（每层降 5% 双防，最多 3 层，持续 4 回合）；耗蓝 10，冷却 2。",
						"lore": "星罗教观星卜命，最擅长把厄运引到别人头上。此法直接给三个敌人叠星蚀，开团先布星痕。",
						"targets": [{"level": 1, "count": 3}]},
					{"id": "duanhun_xingyin", "name": "断魂星印", "unlock": 30,
						"desc": "标记单体三回合：受疗减半，阵亡不可复活。专断医者与招魂之术。",
						"effect": "标记单体 3 回合：受疗减半，且无法被复活；耗蓝 10，冷却 3。",
						"lore": "星罗教对付医修的手段，印一落，受疗减半，死了也拉不回来。此法专断治疗与复活。"},
				],
			},
			{
				"id": "xingluo_xingchen", "name": "星辰护体", "stat": "defense", "per_level": 2.2,
				"lore": "一位星罗长老在星陨之地闭关，以星尘淬皮，刀剑难入。此法练物防，攻强守弱的星罗靠它多扛几下。",
				"desc": "星辰护体，每级增物防二点二，满阶二百二。攻强守弱，以战养战。",
				"effect": "每级物防 +2.2，满级 +220。",
				"spells": [
					{"id": "shixue_mozhua", "name": "嗜血魔爪", "unlock": 1,
						"desc": "单体物理，倍率一点四，三成五伤害化血；目标带星蚀时吸血翻倍。",
						"effect": "单体物理 1.4 倍物攻；35% 伤害转化为自身气血；目标带星蚀时吸血翻倍（70%）；耗蓝 8。",
						"lore": "星罗教在北地缺粮时，靠吸敌人气血撑过整个冬天。此法把伤害转成气血，打带星蚀的目标吸血翻倍。"},
					{"id": "anxing_hudun", "name": "暗星护盾", "unlock": 60,
						"desc": "自身得二百护盾两回合，受击三成概率反击并叠一层星蚀。暗星不耀，其势常在。",
						"effect": "自身获得 200 点护盾，持续 2 回合；受击时 30% 概率反击（20% 伤害）并叠 1 层星蚀；耗蓝 10，冷却 3。",
						"lore": "一位星罗长老把暗星之力凝成护盾，受击时会自行反击。此法能扛能打，近战贴脸时最划算。"},
				],
			},
			{
				"id": "xingluo_youming", "name": "幽冥吐纳", "stat": "mana", "per_level": 8.0,
				"lore": "星罗教有一口幽冥井，井底寒气能养魔息。某代弟子在井底坐了一夜，悟出这套吐纳法。此法练蓝量，诅咒与连击都靠它。",
				"desc": "幽冥吐纳，每级增魔法八点，满阶八百。诅咒、连击、护盾，皆耗此气。",
				"effect": "每级魔法上限 +8，满级 +800。",
				"spells": [
					{"id": "xingluo_shaji", "name": "星罗杀机", "unlock": 1,
						"desc": "耗一成五最大气血，三回合内暴伤增五成、全伤吸血增二成五。杀机既起，先祭己血。",
						"effect": "消耗 15% 最大气血；3 回合内暴击伤害 +50%、全伤害吸血 +25%；耗蓝 5。",
						"lore": "星罗教禁术，以自身气血为祭，换来三回合的暴伤与吸血。此法伤己在先，爆发在后，适合拼命时开。"},
					{"id": "tianmo_jiangshi", "name": "天魔降世", "unlock": 60,
						"desc": "三回合内伤害增四成、免疫控制，然不受友方疗愈。断退路，方成魔。",
						"effect": "3 回合内伤害 +40%、免疫控制，但无法接受友方治疗；耗蓝 12，冷却 3。",
						"lore": "星罗教镇教魔功，引天魔附体，换来极强的攻杀与免控，但期间无法接受队友治疗。此法断了自己的退路，只能往前杀。"},
				],
			},
			{
				"id": "xingluo_tianshu", "name": "星罗天书", "stat": "crit_damage_bonus", "per_level": 0.3,
				"lore": "星罗教供奉的一部无字天书，历代教主以血为墨，在书页上写下自己的杀招。此法练暴伤，配合星蚀减防，打出的数字最高。",
				"desc": "星罗天书，每级增暴伤零点三成，满阶三成。星蚀减防，此技增伤，合为绝杀。",
				"effect": "每级暴击伤害 +0.3%，满级 +30%。",
				"spells": [
					{"id": "suixing_mieshi", "name": "碎星灭世诀", "unlock": 90,
						"desc": "引爆全场星蚀，对全体造成一点五倍物理伤害（每层增三成），并将两成伤害化为护盾（冷却四回合）。",
						"effect": "引爆全场星蚀，对全体造成 1.5 倍物理伤害（每层 +30%），并将 20% 伤害转化为护盾；耗蓝 20，冷却 4。",
						"lore": "星罗教教主在星台自爆一颗本命星，换来一击灭世。此法引爆全场星蚀，层数越多伤越重，还会把伤害转成护盾。"},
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

## 当前一局的自定义任务及追踪位置，换地图时保留。
var custom_tasks: Array[Dictionary] = []
var tracked_task_index := -1

## 每个角色各自的等级（键 = GameRoot.character_key()，缺键 = 1 级）。经验按人发，板凳不涨。
## 唯一写入点：GameRoot.add_exp() 与 start_new_game()。
var level_by_character: Dictionary = {}
## 每个角色当前等级内已攒的经验（缺键 = 0）；升级扣 need，满级后固定 0。
var exp_by_character: Dictionary = {}

var main_player_selected: UnitStats                   # 当前主角的角色数据（GameRoot.start_game_with_defaults 写入）。只是 Resource，没有实例化成节点

## 背包内容（全队共用，ItemBase 数组）。穿在身上的不在这里；卖出 / 穿戴由 GameRoot 增删。
## 背包格位。数组中的 null 表示原位置留空。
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
	if sect_uses_skills(sect_id):
		for skill_def in sect_skills(sect_id):
			out.append(String(skill_def["name"]))
		return out
	for skill in sect_passives(sect_id):
		out.append(String(skill["name"]))
	for skill in sect_actives(sect_id):
		out.append(String(skill["name"]))
	return out


## ── 6 技能结构（太虚剑宗先转，其余门派仍用 passives/actives）──

## 这个门派是否使用"6 个技能 + 法术"结构。
func sect_uses_skills(sect_id: String) -> bool:
	return sect_skill_table(sect_id).has("skills")


## 6 个技能（技能定义数组）。
func sect_skills(sect_id: String) -> Array:
	return sect_skill_table(sect_id).get("skills", [])


## 按 id 找一个技能（找不到返回空字典）。
func sect_skill(sect_id: String, skill_id: String) -> Dictionary:
	for skill_def in sect_skills(sect_id):
		if String(skill_def.get("id", "")) == skill_id:
			return skill_def
	return {}


## 一个技能下的法术数组。
func sect_skill_spells(skill_def: Dictionary) -> Array:
	return skill_def.get("spells", [])


## 按 id 找法术定义（返回副本，附 skill_id / skill_name）。
func sect_spell_def(sect_id: String, spell_id: String) -> Dictionary:
	for skill_def in sect_skills(sect_id):
		for spell in sect_skill_spells(skill_def):
			if String(spell.get("id", "")) == spell_id:
				var out: Dictionary = spell.duplicate()
				out["skill_id"] = String(skill_def.get("id", ""))
				out["skill_name"] = String(skill_def.get("name", ""))
				return out
	return {}


## 6 技能结构下：法术 .tres 路径。优先 spell_<id>.tres，兼容旧的 skill_<id>.tres。
func sect_spell_scene_path(sect_id: String, spell_id: String) -> String:
	var base := "res://resources/skills/sect_skills/%s/" % sect_id
	var path := base + "spell_%s.tres" % spell_id
	if ResourceLoader.exists(path):
		return path
	path = base + "skill_%s.tres" % spell_id
	if ResourceLoader.exists(path):
		return path
	return ""


## 6 技能结构下：加载法术的 SkillData（带缓存；找不到返回 null）。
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
# 被动技能不需要资源（只是属性加成，见 GameRoot.derived_stats() 的第 ⑥ 步）。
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
## 兜底：没匹配上的值（含非法整数）返回红色传说样式。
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
