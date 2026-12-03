extends Control

signal close_requested
signal team_requested

const Paper := preload("res://styles/paper_ui.gd")
const CARD := preload("res://scenes/ui/party_panel/party_lineup_card.tscn")
const HeldWeaponFx := preload("res://scenes/characters/held_weapon_fx.gd")

@onready var roster: HBoxContainer = %Roster


func _ready() -> void:
	Paper.add_panel_pattern($Frame)
	Paper.style_heading(%Title, "伍")
	%Team.pressed.connect(func(): team_requested.emit())
	%Close.pressed.connect(func(): close_requested.emit())
	visibility_changed.connect(_sync_processing)
	_sync_processing()
	for index in GameRoot.MAX_DEPLOYED:
		var card := CARD.instantiate()
		roster.add_child(card)
		card.get_node("%Position").text = str(index + 1)
		var portrait := card.get_node("%Portrait") as Control
		var artwork := card.get_node("%Artwork") as Sprite2D
		portrait.resized.connect(_fit_artwork.bind(portrait, artwork))
		Paper.add_portrait_wash(portrait)
		for path in ["%CharacterName", "%Sect", "%Level"]:
			var field := card.get_node(path) as Label
			Paper.bind(field, func(): field.add_theme_font_override("font", Paper.THEME.default_font))
		var empty := card.get_node("%Empty") as Label
		Paper.bind(empty, func(): empty.add_theme_color_override("font_color", Paper.tone(Paper.SOFT_INK)))


func refresh(deployed: Array[UnitStats]) -> void:
	for index in roster.get_child_count():
		var member := deployed[index] if index < deployed.size() else null
		var card := roster.get_child(index) as Control
		var portrait := card.get_node("%Portrait") as Control
		var artwork := card.get_node("%Artwork") as Sprite2D
		var character_name := card.get_node("%CharacterName") as Label
		var sect := card.get_node("%Sect") as Label
		var character_level := card.get_node("%Level") as Label
		var leader := card.get_node("%Leader") as Label
		var empty := card.get_node("%Empty") as Label
		var weapon := GameRoot.equipment_in(member, ItemBase.EquipType.WEAPON) as ItemEquipment if member != null else null
		artwork.texture = null if member == null else (member.portrait if member.portrait != null else member.icon)
		_fit_artwork(portrait, artwork)
		_refresh_weapon(artwork, card.get_node("%WeaponArtwork"), weapon)
		leader.visible = index == 0 and member != null
		empty.visible = member == null
		if member == null:
			character_name.text = ""
			sect.text = ""
			character_level.text = ""
			card.tooltip_text = ""
			continue
		var sect_name := Global.sect_name(GameRoot.sect_of(member))
		character_name.text = member.name
		sect.text = sect_name if not sect_name.is_empty() else "无门派"
		character_level.text = "%d级" % GameRoot.level_of(member)
		card.tooltip_text = "%s · %s · %s" % [character_name.text, sect.text, character_level.text]
		if weapon != null:
			card.tooltip_text += "\n" + weapon.item_name


func _sync_processing() -> void:
	process_mode = Node.PROCESS_MODE_INHERIT if is_visible_in_tree() else Node.PROCESS_MODE_DISABLED


func _fit_artwork(portrait: Control, artwork: Sprite2D) -> void:
	artwork.position = portrait.size * 0.5
	if artwork.texture == null:
		return
	var source_size := artwork.texture.get_size()
	var available := portrait.size * Vector2(0.90, 0.72)
	artwork.scale = Vector2.ONE * minf(available.x / source_size.x, available.y / source_size.y)


func _refresh_weapon(artwork: Sprite2D, sprite: Sprite2D, weapon: ItemEquipment) -> void:
	if weapon == null or artwork.texture == null:
		HeldWeaponFx.hide_weapon(sprite)
		sprite.texture = null
		return
	var texture := HeldWeaponFx.held_texture(weapon)
	if texture == null:
		HeldWeaponFx.hide_weapon(sprite)
		sprite.texture = null
		return

	var pivot := sprite.get_parent() as Node2D
	pivot.position = HeldWeaponFx.weapon_hand_position(artwork, Vector2(-20.0, -5.0))
	pivot.rotation_degrees = 0.0 if weapon.weapon_type in [3, 6] else -30.0
	# 与战斗共用各类型的高度比例和手持动画，立绘大小变化时两者一起缩放。
	var target_height := artwork.texture.get_height() * HeldWeaponFx.held_ratio(weapon)
	var factor := target_height / float(texture.get_height())
	sprite.texture = texture
	sprite.scale = Vector2.ONE * factor
	sprite.position = -HeldWeaponFx.HELD_GRIP * factor
	sprite.set_meta("target_h", target_height)
	HeldWeaponFx.apply(sprite, int(weapon.item_tier), weapon)
