extends CharacterBody2D
# The frog: walking, jumping, falling, landing and attacking.

const SPEED := 300.0
const ACCEL := 2400.0
const FRICTION := 2800.0
const JUMP_VELOCITY := -550.0
const MAX_FALL_SPEED := 900.0
const COYOTE_TIME := 0.08       # can still jump for a moment after walking off a ledge
const FRAME_SCALE := 0.3        # how big the frog is drawn

# How big everything looks on screen (the camera zoom). Smaller number = smaller frog, more of the world visible.
# 1.5 = current look, 1.2 = 20% smaller, 1.0 = a third smaller, 0.8 = about half
const CAMERA_ZOOM := 1.0

# --- attack settings (change these numbers to tune the fight) ---
const MELEE_RANGE := 110.0      # anything this close -> hand attack
const TONGUE_RANGE := 340.0     # an enemy farther than that, but inside this -> tongue
const MELEE_DAMAGE := 1
const TONGUE_DAMAGE := 1
const ATTACK_MOVE_FACTOR := 0.3 # the frog walks slower while attacking
const MOUTH_GROUND := Vector2(66.0, -26.0)   # where the tongue starts, inside the mouth (facing right)
const MOUTH_AIR := Vector2(65.0, -56.0)      # same, for the in-the-air attack pose

# --- dash (an unlockable move: set has_dash to false to lock it) ---
@export var has_dash := true
const DASH_SPEED := 1200.0
const DASH_TIME := 0.20         # how long the dash lasts (seconds). Distance = DASH_SPEED x DASH_TIME
const DASH_ANIM_LENGTH := 0.18  # how long the 3 dash pictures take at normal speed (leave this alone)
const DASH_COOLDOWN := 0.6      # wait this long before you can dash again
const DASH_DAMAGE := 1
const GHOST_EVERY := 0.035      # how often a fading "paper copy" is left behind

# --- glide (an unlockable move: set has_glide to false to lock it) ---
# Tap jump while falling, then HOLD it: the frog folds into a paper plane and floats down slowly.
@export var has_glide := true
const GLIDE_FALL_SPEED := 90.0   # how fast the plane sinks (small = floatier)
const GLIDE_SPEED := 380.0       # how fast it flies sideways
const GLIDE_FALL_ACCEL := 700.0  # how quickly the fall slows down when the plane opens

# --- wall jump (an unlockable move: set has_wall_jump to false to lock it) ---
# In the air, walk into a wall to cling to it. Press jump to kick off it. Press away from the wall to let go.
@export var has_wall_jump := true
const WALL_SLIDE_SPEED := 70.0     # how fast the frog slides down a wall
const WALL_JUMP_VELOCITY := -570.0 # how high the kick sends the frog (-570 gives the same height as the ground jump)
const WALL_KICK_SPEED := 380.0     # how hard it is pushed away from the wall
const WALL_KICK_LOCK := 0.18       # steering is off for this long after a kick, so the kick carries

# --- Paper Ripper (the late-game move: set has_ripper to false until the player earns it) ---
# Press Q on the ground: the frog tears the paper world open in front of it. Everything inside the rift is hit hard.
@export var has_ripper := true
const RIPPER_DAMAGE := 8
const RIPPER_COOLDOWN := 10.0     # seconds before it can be used again
const RIPPER_RANGE := 560.0       # the rift opens on the nearest enemy in front of the frog, up to this far away
const RIPPER_DEFAULT_REACH := 300.0 # if no enemy is in range, the rift opens this far in front
const RIFT_HIT_HALF_WIDTH := 170.0  # everything this close to the middle of the rift is hit
const RIPPER_ZONE_HEIGHT := 280.0   # ...and this high up and down
const RIFT_TEXTURE: Texture2D = preload("res://Frog_art/rip_tear.png")
const SCRAP_TEXTURE: Texture2D = preload("res://Frog_art/paper_scrap.png")

enum State { NORMAL, CROUCHING, LANDING, ATTACKING, DASHING, GLIDING, WALLCLING, RIPPING }
var state: State = State.NORMAL

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")
var coyote := 0.0
var facing := 1.0
var was_on_floor := true
var fall_speed := 0.0

var attack_kind := ""           # "hand" or "tongue"
var attack_target: Node2D = null
var attack_queued := false      # you clicked again during an attack: start the next one right after
var attack_in_air := false      # which version of the attack animation is playing
var attack_count := 0
var tongue_tween: Tween = null

var dash_timer := 0.0
var dash_cooldown := 0.0
var dash_dir := 1.0
var dash_hit: Array = []         # things already damaged by this dash
var air_dash_used := false       # one dash per trip through the air
var ghost_timer := 0.0

var ripper_cooldown := 0.0
var ripper_fired := false
var shake_strength := 0.0

var wall_side := 1.0              # which side the wall is on (1 = right, -1 = left)
var wall_lock := 0.0
var wall_kick_rising := false     # a wall kick always goes its full height, even if you only tap the key

var glide_exiting := false       # true while the plane is folding back into a frog
var no_fall_damage := false      # true after a glide, so a future health system can skip fall damage

@onready var anim: AnimatedSprite2D = $AnimatedSprite2D
@onready var body_shape: CollisionShape2D = $CollisionShape2D
@onready var cling_shape: CollisionShape2D = $ClingShape
@onready var camera: Camera2D = $Camera2D
@onready var tongue: Node2D = $Tongue
@onready var tongue_body: Sprite2D = $Tongue/Body
@onready var tongue_tip: Sprite2D = $Tongue/Tip

func _ready() -> void:
	camera.zoom = Vector2(CAMERA_ZOOM, CAMERA_ZOOM)
	_setup_keys()
	anim.animation_finished.connect(_on_animation_finished)
	anim.frame_changed.connect(_on_frame_changed)
	anim.play("idle")

# Creates the keys if the project doesn't have them yet.
# (Anything you set up yourself in Project Settings > Input Map is left alone.)
func _setup_keys() -> void:
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
	_add_key_action("jump", [KEY_SPACE, KEY_W, KEY_UP])
	_add_key_action("dash", [KEY_SHIFT])
	_add_key_action("ripper", [KEY_Q])
	if not InputMap.has_action("attack"):
		InputMap.add_action("attack")
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("attack", click)

func _add_key_action(action_name: StringName, keys: Array) -> void:
	if InputMap.has_action(action_name):
		return
	InputMap.add_action(action_name)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		InputMap.action_add_event(action_name, event)

func _physics_process(delta: float) -> void:
	dash_cooldown -= delta
	wall_lock -= delta
	ripper_cooldown -= delta
	if is_on_floor():
		air_dash_used = false
	if state == State.DASHING:
		_process_dash(delta)
		return
	if state == State.GLIDING:
		_process_glide(delta)
		return
	if state == State.WALLCLING:
		_process_wall_cling(delta)
		return
	if state == State.RIPPING:
		_process_ripper(delta)
		return

	# gravity
	if not is_on_floor():
		velocity.y = min(velocity.y + gravity * delta, MAX_FALL_SPEED)
	coyote = COYOTE_TIME if is_on_floor() else coyote - delta

	# left / right (frozen while bending down to jump, slower while attacking)
	var dir := Input.get_axis("move_left", "move_right")
	if state == State.CROUCHING:
		dir = 0.0
	elif state == State.ATTACKING and is_on_floor():
		dir *= ATTACK_MOVE_FACTOR
	var rate := ACCEL if dir != 0.0 else FRICTION
	if wall_lock <= 0.0:   # (right after a wall kick the steering is switched off for a moment)
		velocity.x = move_toward(velocity.x, dir * SPEED, rate * delta)
	if dir != 0.0 and state != State.ATTACKING and wall_lock <= 0.0:
		facing = signf(dir)
		anim.scale.x = FRAME_SCALE * facing
		body_shape.position.x = 20.0 * facing   # the collision box follows the frog's head

	# Paper Ripper (Q), on the ground only
	if Input.is_action_just_pressed("ripper") and has_ripper and ripper_cooldown <= 0.0 \
			and is_on_floor() and (state == State.NORMAL or state == State.LANDING):
		_start_ripper()
		return

	# dash (Left Shift)
	if Input.is_action_just_pressed("dash") and has_dash and dash_cooldown <= 0.0 \
			and (state == State.NORMAL or state == State.LANDING) \
			and (is_on_floor() or not air_dash_used):
		_start_dash()
		return

	# glide: tap jump again while falling (and not just walked off a ledge)
	if Input.is_action_just_pressed("jump") and has_glide and state == State.NORMAL \
			and not is_on_floor() and coyote <= 0.0 and velocity.y > 0.0:
		_start_glide()
		return

	# start a jump: the frog bends down first, the jump happens when that animation ends
	if Input.is_action_just_pressed("jump") and (state == State.NORMAL or state == State.LANDING) and coyote > 0.0:
		state = State.CROUCHING
		coyote = 0.0
		anim.play("jump_crouch")

	# let go of the jump key early = smaller jump (but not for a wall kick: that is always full height)
	if wall_kick_rising and (velocity.y >= 0.0 or is_on_floor()):
		wall_kick_rising = false
	if Input.is_action_just_released("jump") and velocity.y < 0.0 and not wall_kick_rising:
		velocity.y *= 0.5

	# attack (left mouse button). Clicking during an attack queues the next one.
	if Input.is_action_just_pressed("attack"):
		if state == State.ATTACKING:
			attack_queued = true
		elif state == State.NORMAL or state == State.LANDING:
			_start_attack()

	fall_speed = velocity.y
	move_and_slide()

	# landing
	var on_floor := is_on_floor()
	if on_floor and not was_on_floor and fall_speed > 250.0 and state == State.NORMAL:
		state = State.LANDING
		anim.play("land")
	was_on_floor = on_floor

	# cling to a wall: in the air, pressing into a wall, not shooting upwards
	if state == State.NORMAL and has_wall_jump and not on_floor and is_on_wall() and velocity.y > -50.0:
		var wall_n := get_wall_normal()
		if dir * -wall_n.x > 0.0:
			_start_wall_cling(-wall_n.x)

	if state == State.ATTACKING:
		_sync_attack_variant()
		if attack_kind == "tongue":
			_aim_tongue()
	_update_animation(dir)

func _update_animation(dir: float) -> void:
	if state == State.CROUCHING or state == State.ATTACKING or state == State.DASHING or state == State.GLIDING or state == State.WALLCLING or state == State.RIPPING:
		return
	if state == State.LANDING:
		if dir == 0.0:
			return            # let the landing animation finish
		state = State.NORMAL  # walking away cancels the landing pose
	if is_on_floor():
		_play("walk" if absf(velocity.x) > 20.0 else "idle")
	else:
		if (anim.animation == "jump_launch" or anim.animation == "wall_kick") and anim.is_playing() and velocity.y < 0.0:
			return            # let the launch / kick pictures show for a moment
		if velocity.y < -60.0:
			_play("jump_rise")
		elif velocity.y < 160.0:
			_play("fall_start")
		else:
			_play("fall")

func _play(anim_name: StringName) -> void:
	if anim.animation != anim_name or not anim.is_playing():
		anim.play(anim_name)

# ------------------------------------------------------------------ Paper Ripper

func _start_ripper() -> void:
	state = State.RIPPING
	ripper_cooldown = RIPPER_COOLDOWN
	ripper_fired = false
	attack_queued = false
	velocity.x = 0.0
	anim.play("ripper")

func _process_ripper(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, FRICTION * delta)
	velocity.y = min(velocity.y + gravity * delta, MAX_FALL_SPEED)
	move_and_slide()

# picture 3 of the animation is the moment of the rip
func _on_frame_changed() -> void:
	if state == State.RIPPING and anim.animation == "ripper" and anim.frame == 2 and not ripper_fired:
		ripper_fired = true
		_ripper_climax()

func _ripper_climax() -> void:
	# the rift opens ON the nearest enemy in front of the frog (or straight ahead if there is none)
	var target := _nearest_in_front("enemy", RIPPER_RANGE)
	var base := Vector2(global_position.x + facing * RIPPER_DEFAULT_REACH, global_position.y + 10.0)
	if target != null:
		base = Vector2(target.global_position.x, target.global_position.y + 10.0)
	# everything inside the rift is hit very hard (so enemies standing together are all caught)
	for group_name in ["enemy", "breakable"]:
		for n in get_tree().get_nodes_in_group(group_name):
			var node := n as Node2D
			if node == null or not node.has_method("take_damage"):
				continue
			var spot := _aim_point(node)
			if absf(spot.x - base.x) < RIFT_HIT_HALF_WIDTH and absf(spot.y - base.y) < RIPPER_ZONE_HEIGHT:
				node.take_damage(RIPPER_DAMAGE)
	_spawn_rift(base)
	_scrap_burst(base + Vector2(0.0, -120.0))
	_flash_screen()
	_shake(16.0, 0.45)
	_hit_stop(0.1)

# the torn gash in the paper world
func _spawn_rift(base: Vector2) -> void:
	var rift := Sprite2D.new()
	rift.texture = RIFT_TEXTURE
	rift.offset = Vector2(0.0, -RIFT_TEXTURE.get_height() / 2.0)   # pivot at the bottom
	rift.scale = Vector2(0.55, 0.01)
	var parent := get_parent()
	parent.add_child(rift)
	parent.move_child(rift, get_index())                           # drawn just behind the frog
	rift.global_position = base
	var tween := rift.create_tween()
	tween.tween_property(rift, "scale:y", 0.55, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.5)
	tween.tween_property(rift, "scale:x", 0.0, 0.25).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(rift, "modulate:a", 0.0, 0.25)
	tween.tween_callback(rift.queue_free)

# a burst of torn paper
func _scrap_burst(pos: Vector2) -> void:
	var scraps := CPUParticles2D.new()
	scraps.texture = SCRAP_TEXTURE
	scraps.one_shot = true
	scraps.amount = 40
	scraps.lifetime = 1.0
	scraps.explosiveness = 0.95
	scraps.direction = Vector2(facing, -0.5)
	scraps.spread = 70.0
	scraps.initial_velocity_min = 220.0
	scraps.initial_velocity_max = 560.0
	scraps.gravity = Vector2(0.0, 700.0)
	scraps.angular_velocity_min = -500.0
	scraps.angular_velocity_max = 500.0
	scraps.scale_amount_min = 0.5
	scraps.scale_amount_max = 1.0
	var parent := get_parent()
	parent.add_child(scraps)
	parent.move_child(scraps, get_index())
	scraps.global_position = pos
	scraps.emitting = true
	get_tree().create_timer(1.6).timeout.connect(scraps.queue_free)

# a quick white flash over the whole screen
func _flash_screen() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 80
	var rect := ColorRect.new()
	rect.color = Color(1.0, 0.97, 0.9, 0.8)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(rect)
	get_parent().add_child(layer)
	var tween := rect.create_tween()
	tween.tween_property(rect, "color:a", 0.0, 0.4)
	tween.tween_callback(layer.queue_free)

func _shake(strength: float, duration: float) -> void:
	shake_strength = strength
	var tween := create_tween()
	tween.tween_method(_apply_shake, 0.0, 1.0, duration)
	tween.tween_callback(_stop_shake)

func _apply_shake(t: float) -> void:
	camera.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * shake_strength * (1.0 - t)

func _stop_shake() -> void:
	camera.offset = Vector2.ZERO

# the whole game freezes for a split second, for weight
func _hit_stop(seconds: float) -> void:
	Engine.time_scale = 0.05
	await get_tree().create_timer(seconds, true, false, true).timeout
	Engine.time_scale = 1.0

# ------------------------------------------------------------------ wall jump

func _start_wall_cling(side: float) -> void:
	state = State.WALLCLING
	wall_side = side
	facing = side
	anim.scale.x = FRAME_SCALE * facing
	body_shape.set_deferred("disabled", true)        # swap to the upright collision box
	cling_shape.position.x = 50.0 * facing
	cling_shape.set_deferred("disabled", false)
	air_dash_used = false                            # touching a wall refills the air dash
	wall_kick_rising = false
	attack_queued = false
	velocity = Vector2(side * 30.0, 0.0)
	anim.play("wall_cling")

func _process_wall_cling(delta: float) -> void:
	var dir := Input.get_axis("move_left", "move_right")
	if Input.is_action_just_pressed("jump"):
		_wall_kick()
		return
	velocity.y = move_toward(velocity.y, WALL_SLIDE_SPEED, 900.0 * delta)   # slide down slowly
	velocity.x = wall_side * 40.0                                            # keep pressing into the wall
	move_and_slide()
	if is_on_floor() or not is_on_wall() or dir * wall_side < 0.0:           # reached the ground, wall ended, or pressed away
		_end_wall_cling()

func _wall_kick() -> void:
	facing = -wall_side                                # turn away from the wall
	anim.scale.x = FRAME_SCALE * facing
	velocity = Vector2(facing * WALL_KICK_SPEED, WALL_JUMP_VELOCITY)
	wall_lock = WALL_KICK_LOCK
	wall_kick_rising = true
	_end_wall_cling()
	anim.play("wall_kick")

func _end_wall_cling() -> void:
	state = State.NORMAL
	was_on_floor = is_on_floor()
	body_shape.position.x = 20.0 * facing
	body_shape.set_deferred("disabled", false)         # back to the normal collision box
	cling_shape.set_deferred("disabled", true)

# ------------------------------------------------------------------ gliding

func _start_glide() -> void:
	state = State.GLIDING
	glide_exiting = false
	attack_queued = false
	anim.play("glide_enter")       # the 4 folding pictures; then glide_loop takes over

func _process_glide(delta: float) -> void:
	var dir := Input.get_axis("move_left", "move_right")
	if dir != 0.0:
		facing = signf(dir)
		anim.scale.x = FRAME_SCALE * facing
	if glide_exiting:
		# the plane is unfolding: normal gravity and normal controls
		velocity.y = min(velocity.y + gravity * delta, MAX_FALL_SPEED)
		velocity.x = move_toward(velocity.x, dir * SPEED, ACCEL * delta)
	else:
		velocity.y = move_toward(velocity.y, GLIDE_FALL_SPEED, GLIDE_FALL_ACCEL * delta)
		var target := (dir if dir != 0.0 else facing * 0.6) * GLIDE_SPEED   # drifts forward by itself
		velocity.x = move_toward(velocity.x, target, ACCEL * delta)
		if not Input.is_action_pressed("jump"):
			glide_exiting = true
			anim.play("glide_exit")     # the same 4 pictures, played backwards
	move_and_slide()
	if is_on_floor():
		# soft landing: no fall damage after a glide
		no_fall_damage = true
		glide_exiting = false
		state = State.LANDING
		was_on_floor = true
		anim.play("land")

# ------------------------------------------------------------------ dashing

func _start_dash() -> void:
	var raw := Input.get_axis("move_left", "move_right")
	if raw != 0.0:
		facing = signf(raw)
		anim.scale.x = FRAME_SCALE * facing
	dash_dir = facing
	dash_timer = DASH_TIME
	dash_cooldown = DASH_COOLDOWN
	dash_hit.clear()
	ghost_timer = 0.0
	if not is_on_floor():
		air_dash_used = true
	state = State.DASHING
	attack_queued = false
	anim.speed_scale = DASH_ANIM_LENGTH / DASH_TIME   # stretch the 3 pictures over the whole dash
	anim.play("dash")

func _process_dash(delta: float) -> void:
	dash_timer -= delta
	velocity = Vector2(dash_dir * DASH_SPEED, 0.0)   # straight ahead, gravity switched off
	move_and_slide()
	_dash_hit_check()
	ghost_timer -= delta
	if ghost_timer <= 0.0:
		ghost_timer = GHOST_EVERY
		_spawn_ghost()
	if dash_timer <= 0.0 or is_on_wall():
		anim.speed_scale = 1.0
		velocity.x = dash_dir * SPEED * 0.5          # keep a little speed afterwards
		state = State.NORMAL
		was_on_floor = is_on_floor()

# anything the frog bumps into while dashing gets hurt (once per dash)
func _dash_hit_check() -> void:
	for group_name in ["enemy", "breakable"]:
		for n in get_tree().get_nodes_in_group(group_name):
			var node := n as Node2D
			if node == null or not node.has_method("take_damage") or dash_hit.has(node):
				continue
			var to := _aim_point(node) - _chest()
			var ahead := to.x * dash_dir
			if ahead > -30.0 and ahead < 80.0 and absf(to.y) < 70.0:
				dash_hit.append(node)
				node.take_damage(DASH_DAMAGE)

# a fading paper copy of the frog, left behind in the world
func _spawn_ghost() -> void:
	var tex := anim.sprite_frames.get_frame_texture(anim.animation, anim.frame)
	if tex == null:
		return
	var ghost := Sprite2D.new()
	ghost.texture = tex
	ghost.offset = anim.offset
	ghost.scale = anim.scale
	ghost.modulate = Color(1.0, 1.0, 1.0, 0.45)
	var parent := get_parent()
	parent.add_child(ghost)
	parent.move_child(ghost, get_index())            # draw it just behind the frog
	ghost.global_position = global_position
	var tween := ghost.create_tween()
	tween.tween_property(ghost, "modulate:a", 0.0, 0.25)
	tween.tween_callback(ghost.queue_free)

# ------------------------------------------------------------------ attacking

func _chest() -> Vector2:
	return global_position + Vector2(0.0, -25.0)

func _mouth() -> Vector2:
	var m := MOUTH_AIR if attack_in_air else MOUTH_GROUND
	return global_position + Vector2(m.x * facing, m.y)

func _aim_point(node: Node2D) -> Vector2:
	if node.has_method("hit_point"):
		return node.hit_point()
	return node.global_position

# the closest thing in a group that is in front of the frog and inside max_dist
func _nearest_in_front(group_name: String, max_dist: float) -> Node2D:
	var best: Node2D = null
	var best_dist := max_dist
	for n in get_tree().get_nodes_in_group(group_name):
		var node := n as Node2D
		if node == null or not node.has_method("take_damage"):
			continue
		var to := _aim_point(node) - _chest()
		if to.x * facing < -15.0 or absf(to.y) > 140.0:
			continue
		if to.length() < best_dist:
			best_dist = to.length()
			best = node
	return best

func _start_attack() -> void:
	var close_enemy := _nearest_in_front("enemy", MELEE_RANGE)
	var close_object := _nearest_in_front("breakable", MELEE_RANGE)
	var far_enemy := _nearest_in_front("enemy", TONGUE_RANGE)
	state = State.ATTACKING
	attack_queued = false
	attack_in_air = not is_on_floor()
	if close_enemy == null and close_object == null and far_enemy != null:
		attack_kind = "tongue"           # an enemy in range, but not very close
		attack_target = far_enemy
		anim.play(_attack_anim_name())
		_shoot_tongue(far_enemy)
	else:
		attack_kind = "hand"             # very close (enemy or object), or nothing in range
		attack_target = null
		anim.play(_attack_anim_name())

# ground or air version of the current attack animation
func _attack_anim_name() -> String:
	var base := "attack_tongue" if attack_kind == "tongue" else "attack_hand"
	return base + ("_air" if attack_in_air else "")

# If the frog lands (or steps off a ledge) during an attack, swap to the matching
# version of the animation and keep the same frame, so nothing jumps or restarts.
func _sync_attack_variant() -> void:
	var in_air := not is_on_floor()
	if in_air == attack_in_air:
		return
	attack_in_air = in_air
	var frame := anim.frame
	var progress := anim.frame_progress
	anim.play(_attack_anim_name())
	anim.set_frame_and_progress(frame, progress)

func _shoot_tongue(target: Node2D) -> void:
	tongue.visible = true
	_set_tongue_length(0.0)
	_aim_tongue()
	# the tongue only stretches as far as the enemy, not its full size
	var length := clampf(_mouth().distance_to(_aim_point(target)) - 12.0, 20.0, TONGUE_RANGE)
	if tongue_tween:
		tongue_tween.kill()
	tongue_tween = create_tween()
	tongue_tween.tween_interval(0.06)   # mouth opens
	tongue_tween.tween_method(_set_tongue_length, 0.0, length, 0.12).set_ease(Tween.EASE_OUT)
	tongue_tween.tween_interval(0.04)
	tongue_tween.tween_method(_set_tongue_length, length, 0.0, 0.12).set_ease(Tween.EASE_IN)
	tongue_tween.tween_callback(func() -> void: tongue.visible = false)

func _aim_tongue() -> void:
	tongue.global_position = _mouth()
	if is_instance_valid(attack_target):
		tongue.global_rotation = (_aim_point(attack_target) - _mouth()).angle()
	else:
		tongue.global_rotation = 0.0 if facing > 0.0 else PI

func _set_tongue_length(length: float) -> void:
	tongue_body.scale = Vector2(maxf(length, 0.01) / 128.0, 0.26)
	tongue_tip.position.x = length
	tongue_tip.visible = length > 1.0

# The damage counts only now, when the whole attack animation has finished.
func _finish_attack() -> void:
	if attack_kind == "hand":
		for group_name in ["enemy", "breakable"]:
			for n in get_tree().get_nodes_in_group(group_name):
				var node := n as Node2D
				if node == null or not node.has_method("take_damage"):
					continue
				var to := _aim_point(node) - _chest()
				if to.x * facing > -15.0 and to.length() <= MELEE_RANGE + 30.0:
					node.take_damage(MELEE_DAMAGE)
	elif attack_kind == "tongue":
		if is_instance_valid(attack_target):
			if (_aim_point(attack_target) - _chest()).length() <= TONGUE_RANGE + 60.0:
				attack_target.take_damage(TONGUE_DAMAGE)
	if tongue_tween:
		tongue_tween.kill()
	tongue.visible = false
	attack_target = null
	attack_count += 1
	state = State.NORMAL
	if attack_queued:     # you clicked again during the attack: go again
		_start_attack()

func _on_animation_finished() -> void:
	match anim.animation:
		"jump_crouch":
			# the bend-down is over: launch! (tap = small hop, hold = full jump)
			velocity.y = JUMP_VELOCITY if Input.is_action_pressed("jump") else JUMP_VELOCITY * 0.6
			state = State.NORMAL
			anim.play("jump_launch")
		"land":
			state = State.NORMAL
		"glide_enter":
			if state == State.GLIDING and not glide_exiting:
				anim.play("glide_loop")
		"glide_exit":
			if state == State.GLIDING:
				state = State.NORMAL
		"ripper":
			state = State.NORMAL
		"attack_hand", "attack_tongue", "attack_hand_air", "attack_tongue_air":
			_finish_attack()
