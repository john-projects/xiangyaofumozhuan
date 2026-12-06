extends Resource
class_name TrialLineup

@export var map_name := ""
@export var front_enemy: UnitStats
@export var back_enemy: UnitStats
@export var elite_enemy: UnitStats


func is_complete() -> bool:
	return front_enemy != null and back_enemy != null and elite_enemy != null


func description() -> String:
	return "%s · %s ×2、%s ×2、%s" % [map_name, front_enemy.name, back_enemy.name, elite_enemy.name]
