extends RefCounted

const Catalog := preload("res://scenes/effects/sect/sect_visual_catalog.gd")
const STAR_MARK := "星罗_星蚀印记_三层共用"
const REFUND := "太虚_太虚神剑_击杀返还冷却"
const PRIORITY := "太虚_御剑千里_当回合先手"
const DEATH_SAVE := "万药_青木生机_挡下致命伤"
const REVIVE := "万药_复活成功_共用"
const SOUL_DENIAL := "星罗_断魂星印_疗效压缩与拒绝复活"
const DEMON_IMMUNITY := "星罗_天魔降世_免控与拒疗反馈"
const LIFESTEAL := "星罗_吸血回流_共用"
const EXORCISM := "缥缈_灵台清明_成功抵抗"
const DETONATE := "星罗_碎星灭世诀_引爆并消耗星蚀"

const STATUS_BY_SKILL := {
	"hengsao_qianjun": "太虚_横扫千军_虚弱",
	"liejia_shi": "太虚_破甲式_物防降低",
	"liuyun_bu": "太虚_流云步_提速与闪避",
	"renjian_heyi": "太虚_人剑合一_锐度姿态",
	"jianxin_tongming": "太虚_剑心通明_暴击伤害提升",
	"yunyong_fengqi": "缥缈_云涌风起_减速",
	"fengling_jue": "缥缈_禁法_共用",
	"dingshen_fu": "缥缈_定身符_物法双封",
	"taixu_fengtian": "缥缈_太虚封天_封印",
	"jinghua_shuiyue": "缥缈_镜花水月_隐身与法术躲避",
	"tayun_bu": "缥缈_踏云步_队友提速",
	"lingtai_qingming": "缥缈_灵台清明_抗封提升",
	"xianfu_zhenhun": "缥缈_仙府镇魂_强控",
	"huichun_jue": "万药_回春诀_持续回血",
	"shigu_duzhang": "万药_蚀骨毒瘴_中毒与伤害跳点",
	"wanling_zhufu": "万药_万灵祝福_物攻与法攻提升",
	"lingjia_huxin": "万药_灵甲护心_物防与法防提升",
	"qingmu_shengji": "万药_青木生机_致命伤保命待触发",
	"duanhun_xingyin": "星罗_断魂星印_治疗减半与禁止复活",
	"anxing_hudun": "星罗_暗星护盾_护盾常驻",
	"xingluo_shaji": "星罗_星罗杀机_暴伤与吸血姿态",
	"tianmo_jiangshi": "星罗_天魔降世_狂暴与禁受治疗",
	"suixing_mieshi": "星罗_碎星灭世诀_伤害转化护盾",
	"wulei_huti": "紫霄_五雷护体_雷罡护盾",
	"leiguang_fuzu": "紫霄_雷光缚足_减速",
	"tiangang_fadun": "紫霄_天罡法盾_法术防御提升",
	"zixiao_ningshen": "紫霄_紫霄凝神_法攻与法暴提升",
	"leishen_jiangshi": "紫霄_雷神降世_法暴伤提升与物防降低",
	"jiuxiao_shenlei": "紫霄_九霄神雷劫_感电",
}
const CLEANSE := {
	"qingxin_zhou": "缥缈_清心咒_解封与净化",
	"jianxin_tongming": "太虚_剑心通明_净化",
	"jinzhen_dujie": "万药_金针渡劫_净化一项",
}


static func status_key(stat: String, skill_id: String, stacks := 1) -> String:
	if stat == "star_mark" and stacks > 0:
		return "%s_%d层" % [STAR_MARK, stacks]
	if skill_id == "shixin_zhou":
		return "缥缈_禁法_共用" if stat == "silence" else "缥缈_失心咒_双防降低"
	return STATUS_BY_SKILL.get(skill_id, "")


static func icon(key: String) -> Texture2D:
	var entry: Array = Catalog.ART.get(key, [])
	if entry.is_empty() or String(entry[1]).is_empty():
		return null
	return load(entry[1]) as Texture2D


static func sprite(key: String, at: Vector2, size: float) -> AnimatedSprite2D:
	var entry: Array = Catalog.ART.get(key, [])
	if entry.is_empty():
		return null
	var effect := AnimatedSprite2D.new()
	effect.sprite_frames = load(entry[0]) as SpriteFrames
	effect.scale = Vector2.ONE * size
	effect.position = at + Vector2(0, (138.5 - float(entry[2])) * size)
	effect.z_index = 3
	return effect


static func play(parent: Node, key: String, at: Vector2, size := 0.7,
		clip: StringName = &"default") -> AnimatedSprite2D:
	var effect := sprite(key, at, size)
	if effect == null:
		return null
	if not effect.sprite_frames.has_animation(clip):
		effect.free()
		return null
	parent.add_child(effect)
	effect.animation_finished.connect(effect.queue_free)
	effect.play(clip)
	return effect
