extends Resource
class_name TrialStage

## 阵容末尾留给头领。其余四只依序对应前排两侧和后排。
const ENEMY_SLOTS: Array[NodePath] = [^"Front1", ^"Front3", ^"Back1", ^"Back2", ^"Front2"]
const DUMMY_COUNT := 5
const DUMMY_HP_PER_LEVEL := 10_000
## 0~100 级成长曲线：所有属性统一用 pow(progress, 1.5)，前期压平、后期拉满。
const GROWTH_EXP := 1.5
## 100 级气血/防御的终局校准：4.1k 毕业面板下，怪物气血/防御取旧 cap 的 40%。
const ENDGAME_HEALTH_SCALE := 0.4
const ENDGAME_DEFENSE_SCALE := 0.4

## 100 级物理毕业（4 条固定伤害 ×300）面板约 4.1k；试炼不再用伤害倍率，直接按真实面板打。
const TRIAL_DAMAGE_TAKEN_MULTIPLIER := 1.0

@export_range(0, 100, 10) var level := 0
@export var lineups: Array[TrialLineup] = []
## 独立木桩练习由单个木桩模板生成。
@export var enemies: Array[UnitStats] = []
## 气血与输出的整档倍率。
@export_range(0.1, 2.0, 0.01) var strength_scale := 1.0
## 头领采用现有门派技能。留空时只保留怪物自带技能。
@export var boss_sect := ""


func is_dummy_practice() -> bool:
	return enemies.size() == 1 and enemies[0] != null and enemies[0].training_dummy


func option_text() -> String:
	if is_dummy_practice():
		return "%d级木桩" % level
	return "0级试炼" if level == 0 else "%d级试炼木桩" % level


func has_lineup() -> bool:
	return is_dummy_practice() or not _complete_lineups().is_empty()


func lineup_text() -> String:
	if is_dummy_practice():
		return "%d 个木桩，每个气血上限 %d" % [DUMMY_COUNT, level * DUMMY_HP_PER_LEVEL]
	var formations: PackedStringArray = []
	for lineup in _complete_lineups():
		formations.append(lineup.description())
	return "\n".join(formations)


func _complete_lineups() -> Array[TrialLineup]:
	return lineups.filter(func(lineup: TrialLineup) -> bool:
		return lineup != null and lineup.is_complete())


func make_enemy_team(max_count: int) -> Array[UnitStats]:
	if is_dummy_practice():
		var dummies: Array[UnitStats] = []
		for i in mini(DUMMY_COUNT, max_count):
			var dummy := enemies[0].duplicate() as UnitStats
			dummy.name = option_text()
			dummy.health = float(level * DUMMY_HP_PER_LEVEL)
			dummy.set_meta("level", level)
			dummies.append(dummy)
		return dummies

	var options := _complete_lineups()
	if options.is_empty() or max_count < ENEMY_SLOTS.size():
		return []
	var lineup := options.pick_random() as TrialLineup
	var enemies: Array[UnitStats] = []
	for base in [lineup.front_enemy, lineup.front_enemy, lineup.back_enemy, lineup.back_enemy]:
		enemies.append(_scale_enemy(base, false))
	enemies.append(_scale_enemy(lineup.elite_enemy, true))
	return enemies


func _scale_enemy(base: UnitStats, elite: bool) -> UnitStats:
	var enemy := base.duplicate() as UnitStats
	var grade := float(level)
	var progress := clampf(grade / 100.0, 0.0, 1.0)
	# 统一成长曲线：0 级取 entry，100 级取 cap，中间按 pow(progress, 1.5) 分配。
	var growth := pow(progress, GROWTH_EXP)

	var entry_health := base.attr_con * (4.5 if elite else 1.3) * TRIAL_DAMAGE_TAKEN_MULTIPLIER
	var cap_health := (65_000.0 + base.attr_con * 500.0 if elite else 26_000.0 + base.attr_con * 300.0) * ENDGAME_HEALTH_SCALE
	var entry_attack_ratio := 0.85 if elite else 0.26
	var cap_attack := (1000.0 if elite else 800.0) + base.attr_str * 50.0
	var cap_spell_attack := (800.0 if elite else 650.0) + base.attr_mag * 35.0
	var cap_defense := ((500.0 if elite else 400.0) + base.attr_end * (6.0 if elite else 7.0)) * ENDGAME_DEFENSE_SCALE
	var cap_spell_defense := ((405.0 if elite else 340.0) + base.attr_end * 6.0 + base.attr_mag * 2.0) * ENDGAME_DEFENSE_SCALE

	# 速度/魔法/治疗/躲避/封印也走同一条曲线：entry = 0 级，cap = 100 级。
	var entry_speed := 3.0 + base.attr_agi * 0.7
	var cap_speed := entry_speed + 70.0
	var entry_mana := base.attr_mag * 3.0
	var cap_mana := entry_mana + 150.0
	var entry_healing := base.attr_mag * 0.6
	var cap_healing := entry_healing + 110.0
	var entry_dodge := base.attr_agi
	var cap_dodge := entry_dodge + 45.0
	var entry_seal_hit := base.attr_mag * 0.15
	var cap_seal_hit := entry_seal_hit + 12.0
	var entry_seal_resist := base.attr_end * 0.1
	var cap_seal_resist := entry_seal_resist + 12.0

	enemy.health = roundf(lerpf(entry_health, cap_health, growth) * strength_scale)
	enemy.damage = roundf(lerpf(base.attr_str * entry_attack_ratio, cap_attack, growth) * strength_scale)
	enemy.spell_damage = roundf(lerpf(base.attr_mag * entry_attack_ratio, cap_spell_attack, growth) * strength_scale)
	enemy.defense = roundf(lerpf(base.attr_end * 0.5, cap_defense, growth))
	enemy.spell_defense = roundf(lerpf(base.attr_end * 0.4 + base.attr_mag * 0.2, cap_spell_defense, growth))
	enemy.speed = roundf(lerpf(entry_speed, cap_speed, growth))
	enemy.mana = roundf(lerpf(entry_mana, cap_mana, growth))
	enemy.healing = lerpf(entry_healing, cap_healing, growth)
	enemy.dodge = lerpf(entry_dodge, cap_dodge, growth)
	enemy.seal_hit = lerpf(entry_seal_hit, cap_seal_hit, growth)
	enemy.seal_resist = lerpf(entry_seal_resist, cap_seal_resist, growth)
	enemy.damage_taken_multiplier = TRIAL_DAMAGE_TAKEN_MULTIPLIER
	enemy.is_elite = elite
	enemy.drop_chance = 0.0
	enemy.set_meta("level", maxi(1, level))
	return enemy
