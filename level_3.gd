extends Node

@export var level_width: float = 3600.0
@export var level_height: float = 1080.0

var is_dragging_ball = false
var dragged_object: RigidBody2D = null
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

var creak_cooldown: float = 0.0
var creaked_seesaws: Dictionary = {}
var creak_stop_timer: float = 0.0
var hit_cooldown: float = 0.0
var last_domino_fallen_sound_played: bool = false

@onready var ball = get_parent().get_node("Ball")
@onready var camera = get_parent().get_node_or_null("Camera2D")
@onready var canvas_layer = get_parent().get_node("CanvasLayer")
@onready var hit_player = get_parent().get_node("HitSound")
@onready var fall_player = get_parent().get_node("FallSound")
@onready var power_bar = get_parent().get_node("CanvasLayer/PowerBarUI")
@onready var power_fill = power_bar.get_node("Fill")

var stretch_player = AudioStreamPlayer.new()
var sound_length = 0.0
var launch_player = AudioStreamPlayer.new()
var ambient_player = AudioStreamPlayer.new()
var result_player = AudioStreamPlayer.new()
var creak_player = AudioStreamPlayer.new()

var result_screen_scene = preload("res://result_screen.tscn")
var result_screen_instance = null

func _ready():
	start_pos = ball.global_position
	if camera:
		camera.position = Vector2(960.0, 540.0)
		camera.zoom = Vector2.ONE

	add_child(stretch_player)
	stretch_player.stream = load("res://sounds/stretch.wav")
	sound_length = stretch_player.stream.get_length()
	if stretch_player.stream is AudioStreamWAV:
		stretch_player.stream.loop_mode = AudioStreamWAV.LOOP_DISABLED

	add_child(launch_player)
	launch_player.stream = load("res://sounds/launch.wav")

	add_child(creak_player)
	var creak_stream = load("res://sounds/seesaw_creak.wav")
	if creak_stream:
		if creak_stream is AudioStreamWAV:
			creak_stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
		creak_player.stream = creak_stream
		creak_player.volume_db = -3.0

	add_child(ambient_player)
	var amb_stream = load("res://sounds/ambient_nature.wav")
	if amb_stream:
		if amb_stream is AudioStreamWAV:
			amb_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			amb_stream.loop_begin = 0
			amb_stream.loop_end = int(amb_stream.get_length() * amb_stream.mix_rate)
		ambient_player.stream = amb_stream
		ambient_player.volume_db = -16.0
		ambient_player.play()

	add_child(result_player)
	result_player.volume_db = -2.0
	power_bar.visible = false

	# Подключаем обработку столкновений ко всем физическим телам уровня
	for child in get_parent().get_children():
		if child is RigidBody2D:
			child.contact_monitor = true
			child.max_contacts_reported = 4
			child.body_entered.connect(_on_rigid_body_collided.bind(child))

	var fall_zone = get_parent().get_node_or_null("FallZone")
	if fall_zone:
		fall_zone.body_entered.connect(_on_fall_zone_body_entered)

var played_hits: Dictionary = {}


func _play_hit_sound():
	var p = AudioStreamPlayer.new()
	p.stream = hit_player.stream
	p.volume_db = hit_player.volume_db
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)

func _on_rigid_body_collided(other_body: Node, self_body: RigidBody2D):
	if not has_launched:
		return
	if other_body is RigidBody2D:
		var a = self_body.name
		var b = other_body.name
		if (a.begins_with("Domino") or a.begins_with("Ball")) and (b.begins_with("Domino") or b.begins_with("Ball")):
			var key = (a + "_" + b) if a < b else (b + "_" + a)
			if not played_hits.has(key):
				played_hits[key] = true
				_play_hit_sound()
	if not last_domino_fallen_sound_played and (other_body.name == "Ground" or other_body.name == "Domino4"):
		if self_body.name == "Domino5" and abs(self_body.rotation_degrees) > 20.0:
			last_domino_fallen_sound_played = true
			if not fall_player.playing:
				fall_player.play()

func _get_min_zoom() -> float:
	var vp_size = get_viewport().get_visible_rect().size
	if vp_size.x <= 0:
		return 0.65
	# Подбираем зум так, чтобы ширина экрана охватывала ~2950 px (от шара до 5-й доминошки с отступами как на скриншоте 2)
	var target_span = 2950.0
	return clamp(vp_size.x / target_span, 0.62, 1.0)

func _clamp_camera():
	if not camera:
		return
	var vp_size = get_viewport().get_visible_rect().size
	var z = clamp(camera.zoom.x, _get_min_zoom(), 1.0)
	camera.zoom = Vector2(z, z)
	var half_w = (vp_size.x * 0.5) / z
	var half_h = (vp_size.y * 0.5) / z
	
	# Не даём камере уходить левее левого края земли и правее 2950 px
	var min_x = half_w
	var max_x = max(min_x, 2950.0 - half_w)
	camera.position.x = clamp(camera.position.x, min_x, max_x)
	
	# Удерживаем низ земли строго у нижнего края экрана без зелёного зазора снизу
	var target_y = 1080.0 - half_h
	camera.position.y = clamp(target_y, 200.0, 540.0)

func _find_draggable_at(world_pos: Vector2) -> RigidBody2D:
	for node in get_tree().get_nodes_in_group("draggable"):
		if node is RigidBody2D:
			if abs(world_pos.x - node.global_position.x) < 75.0 and abs(world_pos.y - node.global_position.y) < 150.0:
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
					hit_obj.freeze = true
					return
			if world_pos.distance_to(ball.global_position) < 160.0 and not has_launched:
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
	if hit_cooldown > 0.0:
		hit_cooldown -= delta
	if creak_cooldown > 0.0:
		creak_cooldown -= delta
	if creak_stop_timer > 0.0:
		creak_stop_timer -= delta
		if creak_stop_timer <= 0.0 and creak_player.playing:
			creak_player.stop()

	if dragged_object:
		dragged_object.global_position.x = ball.get_global_mouse_position().x + drag_offset_x

	if is_dragging_ball:
		var world_pos = ball.get_global_mouse_position()
		var new_x = clamp(world_pos.x, start_pos.x - max_pull_distance, start_pos.x)
		ball.global_position = Vector2(lerp(ball.global_position.x, new_x, 20.0 * delta), start_pos.y)
		ball.linear_velocity = Vector2.ZERO
		ball.angular_velocity = 0
		if camera:
			camera.zoom = camera.zoom.lerp(Vector2.ONE, 8.0 * delta)
			camera.position.x = lerp(camera.position.x, 960.0, 8.0 * delta)
			_clamp_camera()

		# Звук скрипа качелей — строго 1 раз на каждые качели
	if has_launched and creak_player.stream:
		for child in get_parent().get_children():
			if child.name.begins_with("SeesawBoard") and child is RigidBody2D:
				if not creaked_seesaws.has(child.name) and abs(child.angular_velocity) > 0.25:
					creaked_seesaws[child.name] = true
					creak_player.play(5.677)
					creak_stop_timer = 0.738
					break

	# Звук падения последней доминошки (Domino5) на траву
	if has_launched and not last_domino_fallen_sound_played:
		var d5 = get_parent().get_node_or_null("Domino5")
		if d5 and abs(d5.rotation_degrees) > 55.0:
			last_domino_fallen_sound_played = true
			if not fall_player.playing:
				fall_player.play()


	if camera and has_launched and not is_panning and touches.size() < 2:
		var chain_focus_x = -1.0
		for child in get_parent().get_children():
			if child is RigidBody2D and child != ball:
				var is_active = child.linear_velocity.length() > 18.0 or abs(child.angular_velocity) > 0.35 or abs(child.rotation_degrees) > 10.0
				if is_active and child.global_position.x > chain_focus_x:
					chain_focus_x = child.global_position.x
		var focus_x = chain_focus_x if chain_focus_x > 0.0 else ball.global_position.x
		camera.position.x = lerp(camera.position.x, focus_x + 220.0, 5.0 * delta)
		_clamp_camera()

func _physics_process(delta):
	if has_launched and not is_dragging_ball and result_screen_instance == null:
		launch_elapsed += delta
		if launch_elapsed < 0.8:
			return
		var all_fallen = true
		var objects_moving = false
		for child in get_parent().get_children():
			if child.name.begins_with("Domino"):
				if abs(child.rotation_degrees) < 45.0:
					all_fallen = false
				if child.linear_velocity.length() > 10.0 or abs(child.angular_velocity) > 0.25:
					objects_moving = true
			elif child is RigidBody2D and child != ball:
				if child.linear_velocity.length() > 25.0 or abs(child.angular_velocity) > 0.4:
					objects_moving = true
		if not objects_moving:
			check_timer += delta
			if check_timer > 0.65:
				check_timer = 0.0
				show_result(all_fallen)
		else:
			check_timer = 0.0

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
		get_tree().call_deferred("change_scene_to_file", "res://level_4.tscn")
	else:
		get_tree().call_deferred("reload_current_scene")

func _on_hit_area_body_entered(body):
	if body is RigidBody2D and body != ball and not hit_player.playing:
		hit_player.play()
		
func _on_fall_zone_body_entered(body):
	if body.name == "Domino5":
		if not fall_player.playing:
			fall_player.play()
