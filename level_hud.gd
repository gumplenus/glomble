extends CanvasLayer

@onready var home_btn = $HomeButton
@onready var sound_btn = $SoundButton
@onready var return_btn = get_node_or_null("ReturnStartButton")
@onready var exit_dialog = $ExitDialog
@onready var yes_btn = $ExitDialog/Box/YesButton
@onready var no_btn = $ExitDialog/Box/NoButton

var tex_sound_on = preload("res://btn_sound_on.png")
var tex_sound_off = preload("res://btn_sound_off.png")

func _ready():
	exit_dialog.visible = false
	
	# Синхронизируем иконку звука
	var is_muted = AudioServer.is_bus_mute(0)
	sound_btn.texture_normal = tex_sound_off if is_muted else tex_sound_on
	
	home_btn.pressed.connect(_on_home_pressed)
	sound_btn.pressed.connect(_on_sound_pressed)
	yes_btn.pressed.connect(_on_yes_pressed)
	no_btn.pressed.connect(_on_no_pressed)
	
	if return_btn:
		var cam = get_parent().get_node_or_null("Camera2D")
		return_btn.visible = (cam != null)
		return_btn.pressed.connect(_on_return_start_pressed)

func _animate_press(btn: Control) -> Tween:
	btn.pivot_offset = btn.size / 2.0
	var tween = create_tween()
	tween.tween_property(btn, "scale", Vector2(0.85, 0.85), 0.07)
	tween.tween_property(btn, "scale", Vector2(1.0, 1.0), 0.07)
	return tween

func _on_return_start_pressed():
	if return_btn:
		_animate_press(return_btn)
	var cam = get_parent().get_node_or_null("Camera2D")
	var ball = get_parent().get_node_or_null("Ball")
	var slingshot = get_parent().get_node_or_null("Slingshot")
	if cam and ball:
		var vp_size = get_viewport().get_visible_rect().size
		var target_pos = Vector2(max(960.0, vp_size.x * 0.5), max(540.0, vp_size.y * 0.5))
		var tween = create_tween().set_parallel(true)
		tween.tween_property(cam, "zoom", Vector2.ONE, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(cam, "position", target_pos, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if slingshot and slingshot.has_method("_clamp_camera"):
			tween.finished.connect(slingshot._clamp_camera)

func _on_home_pressed():
	await _animate_press(home_btn).finished
	exit_dialog.visible = true

func _on_sound_pressed():
	_animate_press(sound_btn)
	var is_muted = not AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0, is_muted)
	sound_icon_update(is_muted)

func sound_icon_update(is_muted: bool):
	sound_btn.texture_normal = tex_sound_off if is_muted else tex_sound_on

func _on_yes_pressed():
	await _animate_press(yes_btn).finished
	get_tree().call_deferred("change_scene_to_file", "res://main_menu.tscn")

func _on_no_pressed():
	await _animate_press(no_btn).finished
	exit_dialog.visible = false
