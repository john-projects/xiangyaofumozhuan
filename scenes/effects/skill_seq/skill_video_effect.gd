extends SkillSeq

## 在视频图集的命中拍上补少量光点。每招只配置颜色、位置和节奏。
@export var accent_origins: PackedVector2Array
@export var accent_color := Color(0.92, 0.78, 0.42)
@export var accent_start := 0.39
@export var segment_accents: PackedFloat32Array
@export var accent_stagger := 0.0
@export var accent_spread := Vector2(42, 25)
@export var accent_drift := Vector2(0, -24)
@export var accent_sparks := 8
## 原视频从左往右出剑。近战和横斩按施法方向镜像。
@export var face_strike := false
## 阵型较紧或目标较少时，图集在战场上的最小高度（像素）。0 保持按阵型自适应。
@export var formation_min_height := 0.0

var _accents: Node2D


func _ready() -> void:
	super._ready()
	_accents = Node2D.new()
	_accents.z_index = 61 if autoplay else 2
	_accents.material = EffectTex.additive()
	_accents.draw.connect(_draw_accents)
	add_child(_accents)


func _process(delta: float) -> void:
	super._process(delta)
	_accents.queue_redraw()


func fit_units(units: Array, anchor := Vector2.INF, pad := 120.0) -> void:
	super.fit_units(units, anchor, pad)
	if not fit_formation or formation_min_height <= 0.0 or sheet == null or units.is_empty():
		return
	var frame_height := float(sheet.get_height()) / float(rows) * scale_mul
	scale = Vector2.ONE * maxf(scale.x, formation_min_height / frame_height)


func set_impact_direction(dir: Vector2) -> void:
	super.set_impact_direction(dir)
	_face_strike(dir)


func set_attack_direction(dir: Vector2) -> void:
	_face_strike(dir)


func _face_strike(dir: Vector2) -> void:
	if not face_strike or is_zero_approx(dir.x):
		return
	_sprite.flip_h = dir.x < 0.0
	_accents.scale.x = -1.0 if _sprite.flip_h else 1.0


func _draw_accents() -> void:
	if not _playing:
		return
	var progress := _t / duration()
	var cue := accent_start
	if not segment_accents.is_empty():
		var segment := seg_bounds.find(_from)
		if segment >= 0 and segment < segment_accents.size():
			cue = segment_accents[segment]
	var glow := EffectTex.glow()
	var spark := EffectTex.dot()
	for lane in accent_origins.size():
		var age := progress - cue - accent_stagger * lane
		if age < 0.0 or age > 0.34:
			continue
		var origin := accent_origins[lane]
		var flash := 1.0 - smoothstep(0.0, 0.095, age)
		var flash_radius := 11.0 + age * 100.0
		_accents.draw_texture_rect(glow, Rect2(origin - Vector2.ONE * flash_radius,
			Vector2.ONE * flash_radius * 2.0), false, Color(accent_color, flash * 0.35))
		for i in accent_sparks:
			var phase := (i % 4) * 0.015
			var life := clampf((age - phase) / 0.29, 0.0, 1.0)
			var opacity := smoothstep(0.0, 0.12, life) * (1.0 - life) * 0.78
			var ray := Vector2.from_angle(i * 2.399963 + lane * 0.61)
			var spark_position := origin + ray * accent_spread * (0.25 + life)
			spark_position += accent_drift * life
			var radius := (2.0 + float(i % 3)) * (1.0 - life * 0.55)
			_accents.draw_texture_rect(spark, Rect2(spark_position - Vector2.ONE * radius,
				Vector2.ONE * radius * 2.0), false, Color(accent_color, opacity))
