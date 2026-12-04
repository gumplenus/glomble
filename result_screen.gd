extends Control

@onready var bubble = $Bubble
@onready var btn_frame = $ButtonContainer/BtnFrame
@onready var btn_inner = $ButtonContainer/BtnInner

# Сигнал, который сообщит игре, что кнопка нажата
signal ok_pressed

var is_pressed = false
var inner_start_y = 0.0

func _ready():
	# Запоминаем начальную позицию внутренней части кнопки
	inner_start_y = btn_inner.position.y
	# Подключаем клик мыши к функции нажатия
	btn_inner.gui_input.connect(_on_btn_inner_gui_input)

func _is_factory_theme() -> bool:
	var root = get_parent()
	if root and root.name.begins_with("Level"):
		var num_str = root.name.trim_prefix("Level")
		if num_str.is_valid_int() and int(num_str) >= 5:
			return true
	return GameState.current_level >= 5

func setup(is_success: bool):
	var factory = _is_factory_theme()
	if factory:
		bubble.texture = load("res://bubble_factory_success.png" if is_success else "res://bubble_factory_fail.png")
		bubble.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bubble.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		bubble.size = Vector2(760.0, 440.0)
		bubble.position = Vector2(-380.0, -290.0)
		if btn_frame:
			btn_frame.texture = load("res://btn_factory_frame.png")
		if btn_inner:
			btn_inner.texture = load("res://btn_factory_inner.png")
		var btn_cont = get_node_or_null("ButtonContainer")
		if btn_cont:
			btn_cont.position.y = 175.0
	else:
		bubble.texture = load("res://bubble_success.png" if is_success else "res://bubble_fail.png")


func _on_btn_inner_gui_input(event):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not is_pressed:
			is_pressed = true
			# Визуально утапливаем кнопку
			btn_inner.position.y = inner_start_y + 5
			btn_inner.modulate = Color(0.8, 0.8, 0.8) # Делаем чуть темнее
			
			# Ждем 0.1 секунды и возвращаем кнопку обратно
			await get_tree().create_timer(0.1).timeout
			btn_inner.position.y = inner_start_y
			btn_inner.modulate = Color(1, 1, 1)
			is_pressed = false
			
			# Сообщаем игре, что кнопка нажата
			ok_pressed.emit()
