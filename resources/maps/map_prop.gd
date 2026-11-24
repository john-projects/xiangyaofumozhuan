## MapProp —— 地图上的一个"物件"（房子/树/桥/摊位…），供 MapData.props 使用。
##
## 为什么用它：不再把整张地图烤成一张图，而是"地表图 + 一堆可复用物件"。
## 位置用**归一化坐标**（和 spawn_point / NPC 一样），锚点是物件的**接地点**（脚底/落地处），
## 运行时由 WorldMap 按接地点的 Y 坐标排序。
extends Resource
class_name MapProp

## 物件贴图。建议 PNG 带透明通道，尺寸按 2:1 等距视角画。
@export var texture: Texture2D
## 接地点（归一化 0~1，相对地图图片左上角）。不是贴图中心，是"东西踩在地上的那个点"。
@export var position := Vector2(0.5, 0.5)
## 缩放（1.0 = 原图像素）。世界坐标 = 图片像素 × map_scale，所以这里一般填 1.0 即可。
@export var scale := 1.0
@export var flip_h := false
## 排序微调：有的物件视觉上应该"更靠后/更靠前"，用它加减几十像素。
@export var sort_bias := 0.0
## 从本图底图裁出的遮挡轮廓。每个多边形使用底图原始像素坐标，可分开描出栏杆横梁和立柱。
## 配置后，position 和 sort_bias 只决定前后排序，裁片始终与原图对齐。
@export var map_cutouts: Array[PackedVector2Array] = []
