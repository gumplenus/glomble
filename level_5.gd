extends Node

@export var level_width: float = 2688.0
@export var level_height: float = 2304.0

var is_dragging_ball = false
var dragged_object: Node2D = null
var drag_offset_x: float = 0.0

var is_panning = false
var pan_start_screen = Vector2.ZERO
var pan_start_cam = Vector2.ZERO

var touches: Dictionary = {}
var pinch_start_dist: float = 0.0
var pinch_start_zoom: float = 1.0

var max_pull_distance = 200.0
var launch_power = 3.0
var has_launched = false
var check_timer = 0.0
var launch_elapsed = 0.0
var start_pos = Vector2.ZERO
var last_result_success = false
var robot_activated = false

var played_hits: Dictionary = {}
var last_beam_sfx_time: int = 0

@onready var ball = get_parent().get_node("Ball")
@onready var camera = get_parent().get_node_or_null("Camera2D")
@onready var hit_player = get_parent().get_node("HitSound")
@onready var fall_player = get_parent().get_node("FallSound")
@onready var power_bar = get_parent().get_node("CanvasLayer/PowerBarUI")
@onready var power_fill = power_bar.get_node("Fill")

@onready var robot = get_parent().get_node_or_null("Robot")
@onready var head_sprite = get_parent().get_node_or_null("Robot/RobotHead/HeadSprite")
@onready var left_leg = get_parent().get_node_or_null("Robot/LeftLeg")

var head_on_tex = preload("res://robot_head_on.png")
var head_off_tex = preload("res://robot_head_off.png")
var ind_on_tex = preload("res://indicator_on.png")
var ind_off_tex = preload("res://indicator_off.png")

var sfx_metal_ball = preload("res://sounds/metal_ball_hit.wav")
var sfx_metal_beam = preload("res://sounds/metal_beam_hit.wav")
var sfx_box_mech = preload("res://sounds/box_mechanism.wav")
var sfx_robot_kick = preload("res://sounds/robot_kick.wav")

var box_activated = false

var box2_activated = false

@onready var dispenser_box = get_parent().get_node_or_null("DispenserBox")
@onready var indicator_sprite = get_parent().get_node_or_null("DispenserBox/IndicatorSprite")
@onready var button_sprite = get_parent().get_node_or_null("DispenserBox/ButtonArea/ButtonSprite")

@onready var dispenser_box2 = get_parent().get_node_or_null("DispenserBox2")
@onready var indicator_sprite2 = get_parent().get_node_or_null("DispenserBox2/IndicatorSprite")
@onready var button_sprite2 = get_parent().get_node_or_null("DispenserBox2/ButtonArea/ButtonSprite")
@onready var spring_piston = get_parent().get_node_or_null("DispenserBox2/SpringPiston")

var stretch_player = AudioStreamPlayer.new()
var sound_length = 0.0
var launch_player = AudioStreamPlayer.new()
var ambient_player = AudioStreamPlayer.new()
var result_player = AudioStreamPlayer.new()

var result_screen_scene = preload("res://result_screen.tscn")
var result_screen_instance = null

func _ready():
	start_pos = ball.global_position
	if camera:
		camera.position = Vector2(960.0, 540.0)
		camera.zoom = Vector2.ONE
		_clamp_camera()

	if head_sprite and head_off_tex:
		head_sprite.texture = head_off_tex

	var saved = GameState.get_saved_objects("Level5")
	if not saved.is_empty():
		for node in get_tree().get_nodes_in_group("draggable"):
			if saved.has(node.name):
				if node is RigidBody2D:
					node.freeze = true
				node.global_position.x = saved[node.name]
		await get_tree().physics_frame
		for node in get_tree().get_nodes_in_group("draggable"):
			if saved.has(node.name):
				node.global_position.x = saved[node.name]
				if node is RigidBody2D:
					node.freeze = false

	add_child(stretch_player)
	stretch_player.stream = load("res://sounds/stretch.wav")
	sound_length = stretch_player.stream.get_length()
	if stretch_player.stream is AudioStreamWAV:
		stretch_player.stream.loop_mode = AudioStreamWAV.LOOP_DISABLED

	add_child(launch_player)
	launch_player.stream = load("res://sounds/launch.wav")

	add_child(ambient_player)
	var amb_stream = load("res://sounds/ambient_factory.wav")

	if amb_stream:
		if amb_stream is AudioStreamWAV:
			amb_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			amb_stream.loop_begin = 0
			amb_stream.loop_end = int(amb_stream.get_length() * amb_stream.mix_rate)
		ambient_player.stream = amb_stream
		ambient_player.volume_db = -7.0
		ambient_player.play()

	add_child(result_player)
	result_player.volume_db = -2.0
	power_bar.visible = false

	for child in get_parent().get_children():
		if child is RigidBody2D:
			child.contact_monitor = true
			child.max_contacts_reported = 4
			child.body_entered.connect(_on_rigid_body_collided.bind(child))
func _play_sfx(stream: AudioStream, vol_db: float = 0.0):
	if not stream:
		return
	var p = AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = vol_db
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)

func _on_rigid_body_collided(other_body: Node, self_body: RigidBody2D):
	if not has_launched:
		return
	var a = self_body.name
	var b = other_body.name
	var is_a_ball = a.begins_with("Ball")
	var is_b_ball = b.begins_with("Ball")
	var is_a_domino = a.begins_with("Domino")
	var is_b_domino = b.begins_with("Domino")
	var is_a_env = a.begins_with("Floor") or a == "Robot" or a.begins_with("DispenserBox")
	var is_b_env = b.begins_with("Floor") or b == "Robot" or b.begins_with("DispenserBox")

	var key = (a + "_" + b) if a < b else (b + "_" + a)
	if played_hits.has(key):
		return

	if (is_a_ball and (is_b_domino or is_b_env or is_b_ball)) or (is_b_ball and (is_a_domino or is_a_env)):
		played_hits[key] = true
		_play_sfx(sfx_metal_ball, hit_player.volume_db)
	elif is_a_domino and is_b_domino:
		played_hits[key] = true
		var now = Time.get_ticks_msec()
		if now - last_beam_sfx_time > 140:
			last_beam_sfx_time = now
			_play_sfx(sfx_metal_beam, hit_player.volume_db - 2.0)

func _on_robot_head_body_entered(body: Node2D):
	if not has_launched or robot_activated:
		return
	if body.name.begins_with("Ball"):
		robot_activated = true
		_play_sfx(sfx_metal_ball, hit_player.volume_db)
		if head_sprite:
			if head_on_tex:
				head_sprite.texture = head_on_tex
			var start_y = head_sprite.position.y
			var head_tween = create_tween()
			head_tween.tween_property(head_sprite, "position:y", start_y + 14.0, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			head_tween.tween_property(head_sprite, "position:y", start_y, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if left_leg:
			var leg_tween = create_tween()
			leg_tween.tween_property(left_leg, "rotation_degrees", 75.0, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
			leg_tween.tween_interval(0.2)
			leg_tween.tween_property(left_leg, "rotation_degrees", 0.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		var ball3 = get_parent().get_node_or_null("Ball3")
		if ball3 and robot:
			var dist_x = robot.global_position.x - ball3.global_position.x
			var dist_y = abs(robot.global_position.y - ball3.global_position.y)
			if dist_x > 20.0 and dist_x < 320.0 and dist_y < 180.0:
				await get_tree().create_timer(0.12).timeout
				_play_sfx(sfx_robot_kick, hit_player.volume_db)
				ball3.apply_central_impulse(Vector2(-850.0, -160.0))

				
				ball3.apply_central_impulse(Vector2(-850.0, -160.0))
				
func _on_box_button_body_entered(body: Node2D):
	if not has_launched or box_activated:
		return
	if body.name.begins_with("Domino") or body.name.begins_with("Ball"):
		box_activated = true
		_play_sfx(sfx_box_mech, hit_player.volume_db)

		if indicator_sprite and ind_on_tex:
			indicator_sprite.texture = ind_on_tex
		if button_sprite:
			var start_x = button_sprite.position.x
			var btn_tween = create_tween()
			btn_tween.tween_property(button_sprite, "position:x", start_x - 10.0, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			btn_tween.tween_property(button_sprite, "position:x", start_x, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		var btn_solid = get_parent().get_node_or_null("DispenserBox/ButtonSolidCollider")
		if btn_solid:
			var solid_start_x = btn_solid.position.x
			var solid_tween = create_tween()
			solid_tween.tween_property(btn_solid, "position:x", solid_start_x - 10.0, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			solid_tween.tween_property(btn_solid, "position:x", solid_start_x, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		var ball4 = get_parent().get_node_or_null("Ball4")
		if ball4:
			if dispenser_box:
				ball4.add_collision_exception_with(dispenser_box)
			ball4.visible = true
			ball4.set_deferred("freeze", false)
			ball4.set_deferred("sleeping", false)
			await get_tree().physics_frame
			await get_tree().physics_frame
			ball4.linear_velocity = Vector2(0.0, 120.0)

func _on_box2_button_body_entered(body: Node2D):
	if not has_launched or box2_activated:
		return
	if body.name.begins_with("Ball") or body.name.begins_with("Domino"):
		box2_activated = true
		_play_sfx(sfx_box_mech, hit_player.volume_db)

		if indicator_sprite2 and ind_on_tex:
			indicator_sprite2.texture = ind_on_tex
		if button_sprite2:
			var start_y = button_sprite2.position.y
			var btn_tween = create_tween()
			btn_tween.tween_property(button_sprite2, "position:y", start_y + 10.0, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			btn_tween.tween_property(button_sprite2, "position:y", start_y, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		var btn_solid2 = get_parent().get_node_or_null("DispenserBox2/ButtonSolidCollider")
		if btn_solid2:
			var solid_start_y = btn_solid2.position.y
			var solid_tween = create_tween()
			solid_tween.tween_property(btn_solid2, "position:y", solid_start_y + 10.0, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			solid_tween.tween_property(btn_solid2, "position:y", solid_start_y, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if spring_piston:
			var start_sx = spring_piston.scale.x
			var spring_tween = create_tween()
			spring_tween.tween_property(spring_piston, "scale:x", start_sx * 2.8, 0.1).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
			spring_tween.tween_interval(0.25)
			spring_tween.tween_property(spring_piston, "scale:x", start_sx, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		var ball5 = get_parent().get_node_or_null("Ball5")
		if ball5 and dispenser_box2:
			var dist_x = ball5.global_position.x - dispenser_box2.global_position.x
			var dist_y = abs(ball5.global_position.y - dispenser_box2.global_position.y)
			if dist_x > 40.0 and dist_x < 340.0 and dist_y < 160.0:
				await get_tree().create_timer(0.05).timeout
				ball5.apply_central_impulse(Vector2(920.0, -90.0))

func _get_min_zoom() -> float:

	var vp_size = get_viewport().get_visible_rect().size
	if vp_size.x <= 0 or level_width <= 0:
		return 0.55
	return clamp(vp_size.x / level_width, 0.5, 1.0)

func _clamp_camera():
	if not camera:
		return
	var vp_size = get_viewport().get_visible_rect().size
	var z = clamp(camera.zoom.x, _get_min_zoom(), 1.0)
	camera.zoom = Vector2(z, z)
	var half_w = (vp_size.x * 0.5) / z
	var half_h = (vp_size.y * 0.5) / z
	var min_x = half_w
	var max_x = max(min_x, level_width - half_w)
	camera.position.x = clamp(camera.position.x, min_x, max_x)
	var min_y = half_h
	var max_y = max(min_y, level_height - half_h)
	camera.position.y = clamp(camera.position.y, min_y, max_y)

func _find_draggable_at(world_pos: Vector2) -> Node2D:
	for node in get_tree().get_nodes_in_group("draggable"):
		if node is Node2D:
			var rx = 65.0
			var ry = 65.0
			var center_pos = node.global_position
			if node.name == "Robot":
				rx = 95.0
				ry = 130.0
			elif node.name.begins_with("Domino"):
				var col = node.get_node_or_null("CollisionShape2D")
				if col and col.shape is RectangleShape2D:
					var half_ext = (col.shape.size * col.global_scale) * 0.5
					rx = half_ext.x + 28.0
					ry = half_ext.y + 8.0
					center_pos = col.global_position
				else:
					rx = 55.0
					ry = 220.0
			if abs(world_pos.x - center_pos.x) < rx and abs(world_pos.y - center_pos.y) < ry:
				return node
	return null
func _input(event):
	if camera and event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera.zoom *= 1.08
			_clamp_camera()
			return
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera.zoom *= 0.92
			_clamp_camera()
			return

	if camera and event is InputEventScreenTouch:
		if event.pressed:
			touches[event.index] = event.position
			if touches.size() == 2:
				is_dragging_ball = false
				is_panning = false
				if dragged_object:
					if dragged_object is RigidBody2D:
						dragged_object.freeze = false
					dragged_object = null
				var pts = touches.values()
				pinch_start_dist = pts.front().distance_to(pts.back())
				pinch_start_zoom = camera.zoom.x
		else:
			touches.erase(event.index)
			if touches.size() < 2:
				pinch_start_dist = 0.0

	if camera and event is InputEventScreenDrag and touches.size() == 2:
		touches[event.index] = event.position
		var pts = touches.values()
		var current_dist = pts.front().distance_to(pts.back())
		if pinch_start_dist > 10.0:
			var factor = current_dist / pinch_start_dist
			var new_z = clamp(pinch_start_zoom * factor, _get_min_zoom(), 1.0)
			camera.zoom = Vector2(new_z, new_z)
			_clamp_camera()
		return

	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
			return
		if event.pressed:
			if touches.size() >= 2:
				return
			var world_pos = ball.get_global_mouse_position()
			if not has_launched:
				var hit_obj = _find_draggable_at(world_pos)
				if hit_obj:
					dragged_object = hit_obj
					drag_offset_x = hit_obj.global_position.x - world_pos.x
					if hit_obj is RigidBody2D:
						hit_obj.freeze = true
					return
			if world_pos.distance_to(ball.global_position) < 160.0 and not has_launched:
				start_pos = ball.global_position
				is_dragging_ball = true
				is_panning = false
				ball.gravity_scale = 0
				stretch_player.play()
				stretch_player.stream_paused = true
				power_bar.visible = true
				power_fill.size.x = 0
				return
			if camera:
				is_panning = true
				pan_start_screen = event.position
				pan_start_cam = camera.position
		else:
			is_panning = false
			if dragged_object:
				if dragged_object is RigidBody2D:
					dragged_object.freeze = false
				dragged_object = null
			if is_dragging_ball:
				is_dragging_ball = false
				ball.gravity_scale = 1
				stretch_player.stop()
				power_bar.visible = false
				var pull_distance = clamp(start_pos.x - ball.global_position.x, 0.0, max_pull_distance)
				if pull_distance > 10.0:
					launch_player.play()
					var force = pull_distance * launch_power
					ball.linear_velocity = Vector2(force, 0)
					ball.angular_velocity = force * 0.05
					has_launched = true
					check_timer = 0.0
					launch_elapsed = 0.0

	if event is InputEventScreenDrag or event is InputEventMouseMotion:
		if is_panning and camera and touches.size() <= 1:
			var delta_screen = event.position - pan_start_screen
			camera.position.x = pan_start_cam.x - (delta_screen.x / camera.zoom.x)
			camera.position.y = pan_start_cam.y - (delta_screen.y / camera.zoom.y)
			_clamp_camera()
			return
		if is_dragging_ball:
			var world_pos = ball.get_global_mouse_position()
			var new_x = clamp(world_pos.x, start_pos.x - max_pull_distance, start_pos.x)
			var pull_ratio = (start_pos.x - new_x) / max_pull_distance
			stretch_player.seek(pull_ratio * sound_length)
			if pull_ratio > 0.0:
				stretch_player.stream_paused = false
				stretch_player.pitch_scale = 0.8 + (pull_ratio * 0.5)
			else:
				stretch_player.stream_paused = true
			power_fill.size.x = pull_ratio * 200.0
			power_fill.color = Color(1.0, 1.0 - pull_ratio, 0.0)

func _process(delta):
	if dragged_object:
		var target_x = ball.get_global_mouse_position().x + drag_offset_x
		if dragged_object.name == "Robot":
			target_x = clamp(target_x, 1320.0, 2550.0)
		elif dragged_object.name == "Ball3":
			target_x = clamp(target_x, 820.0, 2450.0)
		elif dragged_object.name == "Ball5":
			target_x = clamp(target_x, 340.0, 2450.0)

		dragged_object.global_position.x = target_x
		GameState.save_object_x("Level5", dragged_object.name, dragged_object.global_position.x)

	if is_dragging_ball:
		var world_pos = ball.get_global_mouse_position()
		var new_x = clamp(world_pos.x, start_pos.x - max_pull_distance, start_pos.x)
		ball.global_position = Vector2(lerp(ball.global_position.x, new_x, 20.0 * delta), start_pos.y)
		ball.linear_velocity = Vector2.ZERO
		ball.angular_velocity = 0
		if camera:
			camera.zoom = camera.zoom.lerp(Vector2.ONE, 8.0 * delta)
			_clamp_camera()

	if camera and has_launched and not is_panning and touches.size() < 2:
		var focus_pos = ball.global_position
		for child in get_parent().get_children():
			if child.name.begins_with("Domino") and (child.linear_velocity.length() > 15.0 or abs(child.angular_velocity) > 0.35):
				focus_pos = child.global_position
		var ball2 = get_parent().get_node_or_null("Ball2")
		if ball2 and ball2.linear_velocity.length() > 15.0:
			focus_pos = ball2.global_position
		var ball3 = get_parent().get_node_or_null("Ball3")
		if ball3 and (ball3.linear_velocity.length() > 15.0 or robot_activated):
			focus_pos = ball3.global_position
		var ball4 = get_parent().get_node_or_null("Ball4")
		if ball4 and box_activated:
			focus_pos = ball4.global_position
		var ball5 = get_parent().get_node_or_null("Ball5")
		if ball5 and (ball5.linear_velocity.length() > 15.0 or box2_activated):
			focus_pos = ball5.global_position
		camera.position = camera.position.lerp(focus_pos + Vector2(80.0, 40.0), 5.0 * delta)
		_clamp_camera()

func _physics_process(delta):
	if has_launched and not is_dragging_ball and result_screen_instance == null:
		launch_elapsed += delta
		if launch_elapsed < 1.5:
			return
		var chain_active = false
		for child in get_parent().get_children():
			if child.name.begins_with("Domino"):
				if child.linear_velocity.length() > 8.0 or abs(child.angular_velocity) > 0.25:
					chain_active = true
			elif child is RigidBody2D and not child.freeze:
				if child.linear_velocity.length() > 10.0 or abs(child.angular_velocity) > 0.3:
					chain_active = true
		if not chain_active:
			check_timer += delta
			if check_timer > 2.0:
				check_timer = 0.0
				show_result(false)
		else:
			check_timer = 1.0

func show_result(is_success):
	if result_screen_instance != null:
		return
	last_result_success = is_success
	var res_stream = load("res://sounds/win.wav") if is_success else load("res://sounds/lose.wav")
	if res_stream:
		result_player.stream = res_stream
		result_player.play()
	result_screen_instance = result_screen_scene.instantiate()
	get_parent().add_child(result_screen_instance)
	if camera:
		var z = camera.zoom.x
		result_screen_instance.scale = Vector2(0.7 / z, 0.7 / z)
		result_screen_instance.position = camera.position - Vector2(10.0 / z, 240.0 / z)
		var dim = result_screen_instance.get_node_or_null("Dim")
		if dim:
			dim.size = Vector2(6000.0, 4000.0)
			dim.position = Vector2(-2000.0, -1500.0)
	result_screen_instance.setup(is_success)
	result_screen_instance.ok_pressed.connect(_on_result_ok_pressed)

func _on_result_ok_pressed():
	if last_result_success:
		GameState.clear_level_objects("Level5")
		GameState.save_progress(5)
		get_tree().call_deferred("change_scene_to_file", "res://main.tscn")
	else:
		get_tree().call_deferred("reload_current_scene")

func _on_fall_zone_body_entered(body):
	if body.name == "Domino8" and has_launched and result_screen_instance == null:
		if not fall_player.playing:
			fall_player.play()
		show_result(true)
