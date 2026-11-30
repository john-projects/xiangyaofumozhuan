## SkillSeq —— 技能序列帧特效（把技能视频转成的横向网格图集播一遍就自毁）
##
## 为什么用**加法混合**而不是抠 alpha：技能 VFX 是发光体，黑 = 加 0 = 天然透明；
## 抠 alpha 会把光晕的渐变切成硬边（和 scenes/effects/README.md 里的结论一致）。
##
## 两种接入方式：
##   ① 命中/增益特效：Battle 通过 SkillData.hit_effect_scene / target_effect_scene 实例化，
##      因为它实现了 play(tint, count)，Battle 走"程序化特效"那条分支（鸭子类型）→ 必须 autoplay = false；
##   ② 全屏动画：挂在 SkillData.screen_effect_scene，Battle 只 instantiate + add_child、**不会**调 play()，
##      所以那种场景要把 autoplay 打开（群星陨落 / 太虚封天 这类多目标技能只播一次全屏）。
##
## 素材：assets/sprites/skills/<key>_seq.png（8 列网格，RGB 无 alpha，暗部已压成纯黑）
## 生成脚本在 skillvfx/build_sheets.py，改帧数/尺寸要重新生成图集。
extends Node2D
class_name SkillSeq

## 一段动画播完（自毁之前）发一次。
signal finished

## 图集（8 列网格）。
@export var sheet: Texture2D
## 总帧数（最后一格可能不满，多余格子是黑的，不影响）。
@export var frames := 60
## 图集列数。
@export var cols := 8
## 图集**行数**。必须按图集的真实行数填，不能从 frames/cols 推算。
## ⚠ 坑：之前是 `vframes = ceil(frames/cols)`，一旦把 frames 截短（62→50），
##   推算出的行数会小于图集实际行数，每帧取到的区域整体错位 —— 画面变成乱切的碎片。
@export var rows := 8
## 播放帧率：素材按 12fps 抽帧、按 24fps 播放，等于 2 倍速（5 秒 → 2.5 秒）。
@export var fps := 24.0
## 整体缩放。384px 宽的帧 × 1.4 ≈ 540px，在 1680 宽的画布上刚好是"覆盖半个战场"。
@export var scale_mul := 1.4
## true = 一进场景树就自己播（给 screen_effect_scene 用，Battle 不会替它调 play()）。
@export var autoplay := false
## 帧图以目标阵型中心绘制，覆盖范围随在场人数调整。
@export var fit_formation := false
## 全屏播放时的最小覆盖半径（半宽、半高，像素）。
## 为什么需要：覆盖范围是"从锚点量到最远的单位"，而两个锚点在阵型里的纵向位置不同 ——
##   敌方锚点 Back2(-500,-350) 在阵型**最上面**，半高 = 350 + pad；
##   我方锚点 Front1(400,175)  在阵型**中间**，半高只有 175 + pad。
## 结果同一招打敌方是一屏大、打我方只剩 63% 大。这里兜一个下限，两边就一样了。
const MIN_COVER_HALF := Vector2(370.0, 470.0)
## 收尾淡出时长（秒）。
## 为什么需要：有些技能视频是**首尾相接的循环**（封灵诀：尾帧和首帧像素差只有 5，
## 其它技能都是 30+），整段播完会看到"效果散掉 → 又重新亮起来"，像放了两遍。
## 这些技能把 frames 截在效果散掉的那一帧，再靠这一段淡出，就不会有"重新亮起"。
const FADE_OUT := 0.3
## 段数：>1 时 play_segment(i) 只播第 i 段。
## 多段技能（太虚神剑 3 段 / 星罗魔爪 2 段）每一下打出去播一段不同的动画，
## 而不是同一段动画重复 N 次。
@export var segments := 1
## 手动分段边界（帧号，元素数 = 段数 + 1）。留空 = 按总帧数等分。
## 为什么要能手填：等分常常切在"过渡帧"上（比如 3 连斩的第三段只剩消散的火星）。
## 按招式真实节拍切才对得上"每一下都是一招"。
@export var seg_bounds: PackedInt32Array
## 画面整体旋转角度（度，**顺时针为正** —— Godot 2D 的 y 轴朝下，正角即顺时针）。
## 这是我方施法、特效铺在敌方阵地时的角度。
## 只转贴图、不转根节点：根节点还担着 fit_units() 算出来的位置与缩放，
## 转它会把"覆盖范围"一起转歪。
@export var rotation_deg := 0.0
## 敌方施法、特效铺在**我方阵地**时的旋转角度。
## 不写 -rotation_deg 是因为镜像角度要单独调（实测 -60 比 -120 顺眼）。
@export var rotation_deg_enemy := 0.0

var _sprite: Sprite2D
var _t := 0.0
var _frame := -1
var _playing := false
## 当前播放的帧区间：从 _from 播到 _to（不含 _to）。
var _from := 0
## 帧推进的节奏曲线。1.0 = 线性；< 1 = 前段快后段慢；
## > 1 = 前段慢后段快。三尺青锋用它做"剑飞得快、莲花开得慢"。
@export var speed_curve := 1.0

## 把精灵整体往上抬多少（按帧高的比例）。0 = 帧中心贴地；
## 0.5 = 帧底边贴地（特效从脚下往上长）。缥缈剑指用 0.45。
@export var ground_offset := 0.0

## true = 按「施法者 → 目标」的方向旋转、并从施法者身上滑向目标（三尺青锋）；
## false = 原地播放，不旋转也不滑行（缥缈剑指这种「就在脚下开一朵」的特效）。
## 默认 false：其它序列帧技能原本就是原地播，别因为新增这个接口被带偏。
@export var fly_from_caster := false

## 命中特效在帧内的横向位置（0~1）。三尺青锋的素材里莲花约在 88% 处，
## 用它把「莲花中心」而不是「精灵中心」对准目标。
@export var impact_anchor := 0.88

## 从中心滑向目标的那条 tween（重复调用时先 kill 掉旧的）
var _fly_tween: Tween = null
var _to := 0


func _ready() -> void:
	set_process(false)
	if sheet == null:
		queue_free()
		return
	var rows_total := maxi(1, rows)
	_sprite = Sprite2D.new()
	_sprite.texture = sheet
	_sprite.hframes = cols
	_sprite.vframes = rows_total
	_sprite.frame = 0
	_sprite.scale = Vector2.ONE * scale_mul
	_sprite.rotation = deg_to_rad(rotation_deg)
	# 加色混合：黑像素 = 不发光 = 不可见，所以不需要 alpha。
	# additive = false 时不设材质，走普通 alpha 混合（素材已经烘过 alpha）。
	if additive:
		_sprite.material = EffectTex.additive()
	# 全屏模式要盖住所有单位（默认 z=1 会被立绘挡住）。
	_sprite.z_index = 60 if autoplay else 1
	add_child(_sprite)
	if ground_offset != 0.0:
		var fh := float(sheet.get_height()) / float(maxi(1, rows))
		_sprite.position.y = -fh * scale_mul * ground_offset
	visible = false
	if autoplay:
		play()


## Battle 的鸭子类型入口（和 burst_effect.tscn 的 play(tint, count) 同签名）。
## tint 不拿来染整段动画 —— 视频素材本身已经上过色，再乘一层会脏。
func play(tint: Color = Color.WHITE, count: int = -1) -> void:
	_start(0, frames)


## 多段技能入口：Battle._spawn_per_hit_effect() 每打一下调一次，index 从 0 开始。
## 把总帧数等分成 segments 段，第 index 段播完就自毁（不等整段动画结束）。
func play_segment(index: int, tint: Color = Color.WHITE) -> void:
	# 手填了边界就按边界切（边界是闭开区间：第 i 段 = seg_bounds[i] 到 seg_bounds[i+1]）
	if seg_bounds.size() >= 2:
		var k := clampi(index, 0, seg_bounds.size() - 2)
		_start(seg_bounds[k], seg_bounds[k + 1])
		return
	var n := maxi(1, segments)
	var i := clampi(index, 0, n - 1)
	_start(int(round(float(frames) * i / float(n))),
			int(round(float(frames) * (i + 1) / float(n))))


func _start(from: int, to: int) -> void:
	if sheet == null:
		queue_free()
		return
	visible = true
	_t = 0.0
	_frame = -1
	_from = maxi(0, from)
	_to = clampi(to, _from + 1, frames)
	_playing = true
	set_process(true)


## 让全屏动画正好盖住这批单位（多目标技能专用）。
## 参数 units：要覆盖的单位；anchor：原点（世界坐标），传 INF 则取包围盒中点。
##   实际用法是传敌方/我方阵型的 **Back2** 站位 —— 动画从这个角起、往外铺满整队。
## 参数 pad：覆盖范围外再留多少余量（像素）。
##   ⚠ 这个值直接决定**屏上尺寸**：屏宽 = 2×(离原点最远的单位偏移 + pad)，
##     和素材分辨率、scale_mul 都无关。260 会让动画撑到 2168px（比 1680 的视口还宽），
##     既过大又把图拉 5.6 倍显得糊，所以收到 120：
##     敌阵最远的单位距 Back2 约 (250, 350) → 覆盖半径 (370, 470) → 屏上约 1671×940，
##     正好铺满一屏，边缘单位落在羽化起点（半径 0.7）之外一点点，还能看见。
func fit_units(units: Array, anchor := Vector2.INF, pad := 120.0) -> void:
	if _sprite == null or units.is_empty():
		return
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	var n := 0
	for u in units:
		if not is_instance_valid(u):
			continue
		var p: Vector2 = (u as Node2D).global_position
		mn = mn.min(p)
		mx = mx.max(p)
		n += 1
	if n == 0:
		return

	if fit_formation:
		global_position = (mn + mx) * 0.5 - Vector2(0, 56)
		var frame_size := Vector2(sheet.get_size()) / Vector2(cols, rows) * scale_mul
		var coverage := mx - mn + Vector2(300, 230)
		scale = Vector2.ONE * maxf(1.1, maxf(coverage.x / frame_size.x, coverage.y / frame_size.y))
		return

	# 原点：优先用传进来的锚点（Back2），否则退回阵型中心
	var origin := (mn + mx) * 0.5
	if anchor != Vector2.INF:
		origin = anchor
	global_position = origin

	# 尺寸：按"离原点最远的那个单位"算半宽半高 —— 锚点不在中心时要更大才盖得住
	var half := Vector2.ZERO
	for u in units:
		if not is_instance_valid(u):
			continue
		var d: Vector2 = (u as Node2D).global_position - origin
		half.x = maxf(half.x, absf(d.x))
		half.y = maxf(half.y, absf(d.y))
	half += Vector2(pad, pad)
	# 兜底下限：保证同一招无论打敌方还是打我方，屏上尺寸一致（见 MIN_COVER_HALF 注释）。
	half = half.max(MIN_COVER_HALF)

	var fw := float(_sprite.texture.get_width()) / float(cols) * scale_mul
	var fh := float(_sprite.texture.get_height()) / float(_sprite.vframes) * scale_mul
	if fw <= 0.0 or fh <= 0.0:
		return
	scale = Vector2.ONE * maxf(half.x / (fw * 0.5), half.y / (fh * 0.5))


## 当前播放段的总时长。Battle 在开播时用它对齐受击反馈。
## 还没开播时返回整段长度（按当前 segments/seg_bounds 推断）。
func duration() -> float:
	var n := _to - _from
	if n <= 0:
		if seg_bounds.size() >= 2:
			n = seg_bounds[1] - seg_bounds[0]
		elif segments > 1:
			n = int(round(float(frames) / float(maxi(1, segments))))
		else:
			n = frames
	return float(maxi(n, 1)) / maxf(fps, 1.0)


## true = 加色混合（默认，适合黑底发光素材）；
## false = 普通混合，靠 alpha 叠加 —— 素材本身是浅色/粉色时用它，
## 否则加色会把 RGB 三通道一起顶满，粉色变纯白（缥缈剑指踩过这个坑）。
@export var additive := true


## 按「施法者 → 目标」的方向旋转精灵。由 Battle._spawn_hit_burst() 调用。
## 素材本身是「剑在左、莲在右」（指向右），所以直接取 dir.angle() 即可：
##   我方在右打左边敌人 → dir 指向左 → 旋转 180° → 剑从右往左扎
##   敌人在左打我方向右 → dir 指向右 → 旋转 0° → 剑从左往右扎
## 这样同一个素材两边都能用，不需要 rotation_deg_enemy 那种双套配置。
func set_impact_direction(dir: Vector2) -> void:
	if _sprite == null or dir.length() < 0.01:
		return
	if not fly_from_caster:
		return      # 原地播放的特效：不转、不滑，保持原样
	var d := dir.normalized()
	var dist := dir.length()
	_sprite.rotation = d.angle()
	# 素材里「剑在左、莲在右」，所以旋转后 +X 指向目标。
	# 终点：把精灵按「莲花在帧内的位置」往后挪，让莲花中心压在节点原点（= 目标）。
	# 起点：再往施法者方向退 dist×0.45（≈ 战场中心），然后滑到终点 ——
	#   观感就是「剑从场地中央飞出来，落到目标身上」。
	var frame_w := float(_sprite.texture.get_width()) / float(maxi(1, cols))
	# 帧内莲花在 impact_anchor 处（0.88），精灵中心在 0.5，差多少就退多少，
	# 这样「莲花中心」正好落在节点原点（= 目标身体中心）上。
	var shift := float(impact_anchor) - 0.5
	var frame_h := float(sheet.get_height()) / float(maxi(1, rows))
	var end_pos := -d * frame_w * scale_mul * shift \
			+ Vector2(0, -frame_h * scale_mul * ground_offset)
	# 起点：让精灵的**左端（剑尾）**正好落在施法者身体中心。
	# 精灵中心在 p 时，左端在 p - d × 半宽；要它等于 -d × dist（施法者位置，相对目标）
	#   → p = -d × (dist - 半宽)
	var half := frame_w * scale_mul * 0.5
	var start_pos := -d * maxf(0.0, dist - half) \
			+ Vector2(0, -frame_h * scale_mul * ground_offset)
	_sprite.position = start_pos
	if _fly_tween != null and _fly_tween.is_valid():
		_fly_tween.kill()
	var fly := create_tween()
	_fly_tween = fly
	fly.tween_property(_sprite, "position", end_pos, maxf(0.18, duration() * 0.30)) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## 全屏播放时，如果特效铺在**我方**阵地上（= 敌方放的技能），换成敌方专用的角度。
## 为什么不是简单的镜像：镜像角度（-rotation_deg）实测不如单独调好看，
## 所以给一个独立的 rotation_deg_enemy，两边各调各的。
## 必须在 _ready() 之后再调（_sprite 那时才建好）。
func set_on_player_side(is_player_side: bool) -> void:
	if _sprite == null:
		return
	_sprite.rotation = deg_to_rad(rotation_deg_enemy if is_player_side else rotation_deg)


func _process(delta: float) -> void:
	if not _playing:
		return
	_t += delta
	# 按 speed_curve 做一次幂变换：curve < 1 时前段帧推进得快、后段慢。
	# 三段都用同一个 p，保证最后一帧仍然落在 duration() 上（时长不变）。
	var p := clampf(_t / maxf(0.001, duration()), 0.0, 1.0)
	var f := _from + int(pow(p, speed_curve) * float(_to - _from))
	if f >= _to:
		_playing = false
		finished.emit()
		queue_free()
		return
	# 收尾淡出：剩下的帧不足 fade 秒就按比例降 alpha，避免最后一帧"啪"地消失。
	# fade 取 0.3 秒和"总时长 1/4"里较小的那个 —— 短特效（三尺青锋只有 0.75 秒）
	# 用满 0.3 秒会把最亮的绽放段整个压暗。
	var fade := minf(FADE_OUT, duration() * 0.25)
	var left := float(_to - f) / maxf(fps, 1.0)
	if fade > 0.0 and left < fade:
		_sprite.modulate.a = clampf(left / fade, 0.0, 1.0)
	if f != _frame:
		_frame = f
		_sprite.frame = f
