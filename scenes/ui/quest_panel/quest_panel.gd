extends Control

signal close_requested
signal focusables_changed
signal tracking_changed

const Paper := preload("res://styles/paper_ui.gd")

@onready var _accepted: Button = %Accepted
@onready var _instances: Button = %Instances
@onready var _tasks: VBoxContainer = %Tasks
@onready var _details: Label = %Details
@onready var _detail_scroll: ScrollContainer = %DetailScroll
@onready var _tracking: CheckBox = %Tracking
@onready var _add: Button = %Add
@onready var _editor: VBoxContainer = %Editor
@onready var _task_title: LineEdit = %TaskTitle
@onready var _task_detail: TextEdit = %TaskDetail
@onready var _save_button: Button = %Save

var _selected := -1
var _show_instances := false


func _ready() -> void:
	Paper.add_panel_pattern($Frame)
	Paper.style_heading(%Title, "务")
	for card in [%ListCard, %DetailCard]:
		Paper.bind_panel(card, &"PanelContainer", Vector4(14, 12, 14, 12))
	%Close.pressed.connect(close_requested.emit)
	_accepted.pressed.connect(_switch_tab.bind(false))
	_instances.pressed.connect(_switch_tab.bind(true))
	_tracking.toggled.connect(_set_tracking)
	_add.pressed.connect(_add_task)
	%Cancel.pressed.connect(_cancel_edit)
	_save_button.pressed.connect(_save_task)
	_task_title.text_changed.connect(func(text: String): _save_button.disabled = text.strip_edges().is_empty())
	_task_title.text_submitted.connect(func(_text: String): _save_task())


func open() -> void:
	_show_instances = false
	_selected = Global.tracked_task_index if Global.tracked_task_index >= 0 else 0
	show()
	_rebuild_list()
	_accepted.grab_focus()


func is_editing() -> bool:
	return _editor.visible


func go_back() -> void:
	if is_editing():
		_cancel_edit()
	else:
		close_requested.emit()


func focus_ring() -> Array[Control]:
	return Global.collect_focusable(self).filter(func(button: Control) -> bool:
		return button.is_visible_in_tree())


func activate_focused() -> void:
	if _tracking.has_focus() and not _tracking.disabled:
		_tracking.button_pressed = not _tracking.button_pressed
	else:
		Global.activate_focused(self)


func _switch_tab(show_instances: bool) -> void:
	_show_instances = show_instances
	SoundManager.play_sound(SoundManager.Sound.UI)
	_rebuild_list()


func _rebuild_list() -> void:
	_accepted.button_pressed = not _show_instances
	_instances.button_pressed = _show_instances
	_editor.hide()
	_detail_scroll.show()
	_add.disabled = _show_instances
	for child in _tasks.get_children():
		_tasks.remove_child(child)
		child.queue_free()
	if _show_instances or Global.custom_tasks.is_empty():
		var empty := Label.new()
		empty.text = "暂无副本资料" if _show_instances else "暂无已接任务"
		_tasks.add_child(empty)
	else:
		_selected = clampi(_selected, 0, Global.custom_tasks.size() - 1)
		var group := ButtonGroup.new()
		for index in Global.custom_tasks.size():
			var button := Button.new()
			button.text = String(Global.custom_tasks[index]["title"])
			button.tooltip_text = button.text
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			button.custom_minimum_size.y = 42.0
			button.toggle_mode = true
			button.button_group = group
			button.button_pressed = index == _selected
			button.pressed.connect(_select_task.bind(index))
			_tasks.add_child(button)
	_render_details()
	focusables_changed.emit()


func _select_task(index: int) -> void:
	_selected = index
	(_tasks.get_child(index) as Button).button_pressed = true
	_cancel_edit()


func _render_details() -> void:
	var has_task := not _show_instances and _selected >= 0 and _selected < Global.custom_tasks.size()
	_tracking.disabled = not has_task or is_editing()
	_tracking.set_pressed_no_signal(has_task and Global.tracked_task_index == _selected)
	_detail_scroll.scroll_vertical = 0
	if not has_task:
		_details.text = ""
		return
	var task := Global.custom_tasks[_selected]
	_details.text = String(task["title"])
	var description := String(task["description"])
	if not description.is_empty():
		_details.text += "\n\n" + description


func _set_tracking(pressed: bool) -> void:
	if _tracking.disabled:
		return
	Global.tracked_task_index = _selected if pressed else -1
	tracking_changed.emit()


func _add_task() -> void:
	if _show_instances:
		return
	_task_title.clear()
	_task_detail.clear()
	_save_button.disabled = true
	_detail_scroll.hide()
	_editor.show()
	_add.disabled = true
	_tracking.disabled = true
	_task_title.grab_focus()
	focusables_changed.emit()


func _cancel_edit() -> void:
	var was_editing := is_editing()
	_editor.hide()
	_detail_scroll.show()
	_add.disabled = _show_instances
	_render_details()
	if was_editing:
		_add.grab_focus()
		focusables_changed.emit()


func _save_task() -> void:
	var title := _task_title.text.strip_edges()
	if title.is_empty() or not is_editing():
		return
	Global.custom_tasks.append({"title": title, "description": _task_detail.text.strip_edges()})
	_selected = Global.custom_tasks.size() - 1
	_rebuild_list()
	(_tasks.get_child(_selected) as Button).grab_focus()
