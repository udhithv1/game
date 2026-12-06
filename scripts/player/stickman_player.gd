class_name StickmanPlayer
extends CharacterBody3D

# ======================================================================
# SIGNALS
# ======================================================================
signal player_died(player_id: int)

# ======================================================================
# ENUMS & CONSTANTS
# ======================================================================
enum SkinColor { BLUE, YELLOW, GREEN, RED }
enum State { IDLE, WALKING, JUMPING, FALLING, SHIELDING, ATTACKING }

const NORMAL_SPEED:            float = 6.0
const SPRINT_SPEED:            float = 10.0
const AIR_SPEED:               float = 6.0
const JUMP_VELOCITY:           float = 7.5
const FALL_GRAVITY_MULTIPLIER: float = 1.6
const ROTATION_LERP:           float = 0.2
const SHIELD_DURATION:         float = 3.0
const SHIELD_COOLDOWN:         float = 7.0
const KNOCKBACK_DECAY:         float = 0.18
const POSITION_SYNC_RATE:      float = 0.05
const DEATH_Y:                 float = -12.0  ## Fall below this -> ring out

const COLOR_BY_SKIN := {
	SkinColor.BLUE:   Color(0.35, 0.65, 1.0),
	SkinColor.YELLOW: Color(1.0,  0.85, 0.30),
	SkinColor.GREEN:  Color(0.35, 0.85, 0.45),
	SkinColor.RED:    Color(1.0,  0.40, 0.35),
}

const SPEAR_VFX    := preload("res://scripts/vfx/spear_vfx.gd")
const HAMMER_VFX   := preload("res://scripts/vfx/hammer_vfx.gd")
const GAUNTLET_VFX := preload("res://scripts/vfx/gauntlet_vfx.gd")

const WEAPONS := {
	"spear": {
		"name": "Thunder Spear", "damage": 15.0, "knockback": 10.0,
		"scene_path": "res://assets/items/weapons/models/ThunderSpear.glb",
		"scale": Vector3(0.6, 0.6, 0.6), "rot": Vector3(90, 0, 0), "pos": Vector3.ZERO
	},
	"hammer": {
		"name": "Titan Hammer", "damage": 25.0, "knockback": 16.0,
		"scene_path": "res://assets/items/weapons/models/TitanHammer.glb",
		"scale": Vector3(0.4, 0.4, 0.4), "rot": Vector3(90, 0, 0), "pos": Vector3(0, 0, 0.1)
	},
	"gauntlets": {
		"name": "Magnetic Gauntlets", "damage": 10.0, "knockback": 7.0,
		"scene_path": "res://assets/items/weapons/models/MagneticGauntlets.glb",
		"scale": Vector3(1.0, 1.0, 1.0), "rot": Vector3.ZERO, "pos": Vector3.ZERO
	}
}

# ======================================================================
# STATE VARS
# ======================================================================
@export var skin_color: SkinColor = SkinColor.BLUE
@export_range(0.0, 4.0, 0.05) var nickname_clearance: float = 2.1

var state:              State   = State.IDLE
var gravity:            float   = ProjectSettings.get_setting("physics/3d/default_gravity")
var health:             float   = 100.0
var assigned_weapon_id: String  = ""
var is_alive:           bool    = true
var is_shielding:       bool    = false
var is_frozen:          bool    = false

var _shield_active_until:    float = 0.0
var _shield_cooldown_until:  float = 0.0
var _special_cooldown_until: float = 0.0
var _is_holding_s:           bool  = false
var _knockback_vel:          Vector3 = Vector3.ZERO
var _skin_material:          StandardMaterial3D

# Position sync throttle
var _pos_sync_timer: float = 0.0

# ======================================================================
# NODE REFS
# ======================================================================
@onready var nickname:            Label3D          = $PlayerNick/Nickname
@onready var _spring_arm_offset:  Node3D           = $SpringArmOffset
@onready var _camera:             Camera3D         = $SpringArmOffset/SpringArm3D/Camera3D
@onready var _stickman_visual:    Node3D           = $Stickman
@onready var _health_bar:         ProgressBar      = $HUD/HealthBar
@onready var _shield_bar:         ProgressBar      = $HUD/ShieldBar
@onready var _weapon_label:       Label            = $HUD/WeaponLabel
@onready var _special_label:      Label            = $HUD/SpecialLabel
@onready var _weapon_anchor_r:    BoneAttachment3D = $Stickman/StickmanArmature/Skeleton3D/WeaponAnchorR
@onready var _weapon_anchor_l:    BoneAttachment3D = $Stickman/StickmanArmature/Skeleton3D/WeaponAnchorL
@onready var _combat:             CombatComponent  = $CombatComponent
@onready var _anim:               AnimationPlayer  = $Stickman/AnimationPlayer
@onready var _shield_vfx:         MeshInstance3D   = $ShieldVFX

var _mesh: MeshInstance3D

# ======================================================================
# LIFECYCLE
# ======================================================================
func _enter_tree() -> void:
	set_multiplayer_authority(str(name).to_int())


func _ready() -> void:
	add_to_group("Players")
	for c in _stickman_visual.find_children("*", "MeshInstance3D", true, false):
		_mesh = c
		break
	set_player_skin(skin_color)
	nickname.visible = true
	_set_nickname_height(nickname_clearance)
	var is_auth := is_multiplayer_authority()
	_camera.current          = is_auth
	_health_bar.visible      = is_auth
	_health_bar.value        = health
	_shield_bar.visible      = is_auth
	_weapon_label.visible    = is_auth
	_special_label.visible   = is_auth
	_shield_vfx.visible      = false
	_anim.play("Idle")
	# Disable camera input and spring arm processing on non-authority nodes
	# to save CPU - they don't control anything
	if not is_auth:
		_spring_arm_offset.set_process(false)
		_spring_arm_offset.set_process_unhandled_input(false)
		_camera.set_process(false)
		# HUD CanvasLayer is invisible for non-authority, so disable it
		var hud := get_node_or_null("HUD")
		if hud: hud.set_process(false)
	if multiplayer.is_server():
		call_deferred("_assign_weapon")


# ======================================================================
# WEAPON ASSIGNMENT
# ======================================================================
func _assign_weapon() -> void:
	var keys := WEAPONS.keys()
	assigned_weapon_id = keys[randi() % keys.size()]
	_apply_weapon(assigned_weapon_id)
	sync_weapon.rpc(assigned_weapon_id)


@rpc("any_peer", "call_local", "reliable")
func sync_weapon(w: String) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1: return
	assigned_weapon_id = w
	_apply_weapon(w)


func _apply_weapon(w_id: String) -> void:
	if not WEAPONS.has(w_id): return
	var w_data: Dictionary = WEAPONS[w_id]
	if _weapon_label:
		_weapon_label.text = w_data["name"]
	var data := WeaponData.new()
	data.id              = w_id
	data.display_name    = w_data["name"]
	data.damage          = w_data["damage"]
	data.knockback_force = w_data.get("knockback", 8.0)
	data.weapon_scene    = load(w_data["scene_path"])
	if _combat: _combat.set_weapon(data)
	if not _weapon_anchor_r or not _weapon_anchor_l:
		call_deferred("_attach_weapon_model", w_id, w_data)
		return
	_attach_weapon_model(w_id, w_data)


func _attach_weapon_model(w_id: String, w_data: Dictionary) -> void:
	if not _weapon_anchor_r or not _weapon_anchor_l: return
	for a in [_weapon_anchor_r, _weapon_anchor_l]:
		for c in a.get_children(): c.queue_free()
	if w_id == "gauntlets":
		_attach_gauntlets(w_data)
	else:
		var scene := load(w_data["scene_path"]) as PackedScene
		if scene:
			var wrapper := Node3D.new()
			wrapper.scale            = w_data["scale"]
			wrapper.rotation_degrees = w_data["rot"]
			wrapper.position         = w_data["pos"]
			wrapper.add_child(scene.instantiate())
			_weapon_anchor_r.add_child(wrapper)


func _attach_gauntlets(w_data: Dictionary) -> void:
	var scene := load(w_data["scene_path"]) as PackedScene
	if not scene: return
	var root := scene.instantiate()
	var meshes: Array = []
	_collect_meshes(root, meshes)
	for i in meshes.size():
		var m := meshes[i] as MeshInstance3D
		m.get_parent().remove_child(m)
		var wrapper := Node3D.new()
		wrapper.scale = w_data["scale"]
		wrapper.add_child(m)
		if i == 0: _weapon_anchor_r.add_child(wrapper)
		elif i == 1: _weapon_anchor_l.add_child(wrapper)
	root.queue_free()


func _collect_meshes(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is MeshInstance3D: out.append(c)
		_collect_meshes(c, out)


# ======================================================================
# PHYSICS PROCESS
# ======================================================================
func _physics_process(delta: float) -> void:
	# NON-AUTHORITY: interpolate toward the last received position
	if multiplayer.has_multiplayer_peer() and not is_multiplayer_authority():
		_non_authority_physics(delta)
		return

	# AUTHORITY: run full physics, then broadcast state
	_authority_physics(delta)


func _non_authority_physics(delta: float) -> void:
	# Position is set directly by sync_state RPC.
	# Apply gravity locally so the opponent's body rests on the floor correctly.
	if not is_on_floor():
		velocity.y -= gravity * (FALL_GRAVITY_MULTIPLIER if velocity.y < 0.0 else 1.0) * delta
	else:
		velocity.y = 0.0
	move_and_slide()
	_update_animation(is_on_floor())


func _authority_physics(delta: float) -> void:
	# Ring-out: fell off the arena - instant death
	if multiplayer.is_server() and global_position.y < -8.0 and is_alive:
		# Notify all peers with a visual message before dying
		sync_ringout_msg.rpc(get_multiplayer_authority())
		take_damage(999.0, -1)
		return

	# Frozen during countdown / round-end
	if is_frozen:
		velocity.x = 0.0
		velocity.z = 0.0
		if is_on_floor(): velocity.y = 0.0
		else: velocity.y -= gravity * delta
		move_and_slide()
		_broadcast_state(delta)
		return

	var on_floor := is_on_floor()
	var now      := Time.get_ticks_msec() / 1000.0

	if is_shielding and now >= _shield_active_until:
		if multiplayer.is_server():
			_apply_shield_state(false, now + SHIELD_COOLDOWN)
		else:
			_is_holding_s = false

	if not on_floor:
		velocity.y -= gravity * (FALL_GRAVITY_MULTIPLIER if velocity.y < 0.0 else 1.0) * delta

	if on_floor and Input.is_action_just_pressed("jump") \
			and (not _combat or not _combat.is_attacking) and not is_shielding:
		velocity.y = JUMP_VELOCITY

	if Input.is_action_just_pressed("attack") \
			and (not _combat or not _combat.is_attacking) and not is_shielding:
		_start_attack()

	if Input.is_action_just_pressed("special_attack") \
			and (not _combat or not _combat.is_attacking) and not is_shielding:
		if now >= _special_cooldown_until:
			_start_special(now)

	_handle_shield_input(on_floor)
	_move(on_floor)

	# Apply knockback AFTER _move so velocity.x/z set by movement are not
	# overwritten - knockback is additive on top of movement, then decays.
	if _knockback_vel.length_squared() > 0.01:
		velocity += _knockback_vel
		_knockback_vel = _knockback_vel.lerp(Vector3.ZERO, KNOCKBACK_DECAY)
	else:
		_knockback_vel = Vector3.ZERO

	move_and_slide()
	_update_animation(on_floor)
	_update_hud(now)
	_broadcast_state(delta)

	# Ring-out: fell below the arena
	if global_position.y < DEATH_Y and is_alive and not is_frozen:
		if multiplayer.is_server():
			take_damage(999.0, -1)
		elif multiplayer.has_multiplayer_peer():
			trigger_ring_out.rpc_id(1)


@rpc("any_peer", "reliable")
func trigger_ring_out() -> void:
	if not multiplayer.is_server(): return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != get_multiplayer_authority(): return
	if is_alive:
		take_damage(999.0, sender)


func _broadcast_state(delta: float) -> void:
	if not multiplayer.has_multiplayer_peer(): return
	_pos_sync_timer += delta
	if _pos_sync_timer < POSITION_SYNC_RATE: return
	_pos_sync_timer = 0.0
	var anim_name: String = str(_anim.current_animation) if _anim else ""
	sync_state.rpc(global_position, velocity, _stickman_visual.rotation.y, anim_name)


@rpc("any_peer", "unreliable")
func sync_state(pos: Vector3, vel: Vector3, vis_rot_y: float, anim_name: String) -> void:
	var expected_auth: int = get_multiplayer_authority()
	var sender: int        = multiplayer.get_remote_sender_id()
	if sender != expected_auth: return
	global_position = pos
	velocity        = vel
	if _stickman_visual:
		_stickman_visual.rotation.y = vis_rot_y
	if _anim and not anim_name.is_empty() and _anim.current_animation != anim_name:
		if _anim.has_animation(anim_name):
			_anim.play(anim_name)


# ======================================================================
# SPECIAL ATTACKS
# ======================================================================
func _start_special(now: float) -> void:
	var cd := 10.0
	match assigned_weapon_id:
		"spear":     cd = 9.0
		"hammer":    cd = 12.0
		"gauntlets": cd = 11.0
	_special_cooldown_until = now + cd
	state = State.ATTACKING
	if _anim.has_animation("Special"): _anim.play("Special")
	AudioManager.play_special()
	var facing := -_stickman_visual.global_transform.basis.z
	if multiplayer.is_server():
		_execute_special_server(facing)
	elif multiplayer.has_multiplayer_peer():
		execute_special.rpc_id(1, facing)
	await get_tree().create_timer(0.9).timeout
	if is_instance_valid(self) and state == State.ATTACKING:
		state = State.IDLE


@rpc("any_peer", "reliable")
func execute_special(facing: Vector3) -> void:
	if not multiplayer.is_server(): return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 0 and sender != get_multiplayer_authority(): return
	_execute_special_server(facing)


func _execute_special_server(facing: Vector3) -> void:
	if not multiplayer.is_server(): return
	match assigned_weapon_id:
		"spear":
			var dir := facing.normalized()
			if dir.length_squared() < 0.01: dir = Vector3.FORWARD
			var start_pos := global_position
			var end_pos   := global_position + dir * 7.0
			end_pos.y     = global_position.y
			global_position = end_pos
			velocity        = dir * 20.0
			var auth_id: int = get_multiplayer_authority()
			if auth_id != multiplayer.get_unique_id():
				sync_position_warp.rpc_id(auth_id, end_pos)
			sync_special_vfx.rpc("spear_trail", start_pos, dir)
			await get_tree().create_timer(0.08).timeout
			if not is_inside_tree(): return
			for p: StickmanPlayer in _get_nearby_players(end_pos, 2.8):
				p.take_damage(20.0, get_multiplayer_authority())
				p.apply_knockback((p.global_position - end_pos).normalized(), 15.0)
		"hammer":
			sync_special_vfx.rpc("hammer", global_position, Vector3.ZERO)
			await get_tree().create_timer(0.3).timeout
			if not is_inside_tree(): return
			for p: StickmanPlayer in _get_nearby_players(global_position, 5.0):
				var kb := (p.global_position - global_position)
				kb.y = 0.0
				kb = kb.normalized()
				p.take_damage(28.0, get_multiplayer_authority())
				p.apply_knockback(kb, 20.0)
		"gauntlets":
			sync_special_vfx.rpc("gauntlets", global_position, Vector3.ZERO)
			for _tick in 3:
				await get_tree().create_timer(0.13).timeout
				if not is_inside_tree(): return
				for p: StickmanPlayer in _get_nearby_players(global_position, 8.0):
					var pull := (global_position - p.global_position)
					pull.y = 0.0
					if pull.length_squared() < 0.001: continue
					p.apply_knockback(pull.normalized(), 6.0)
					p.take_damage(8.0, get_multiplayer_authority())


@rpc("any_peer", "call_local", "reliable")
func sync_position_warp(pos: Vector3) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	global_position = pos
	velocity        = Vector3.ZERO
	_knockback_vel  = Vector3.ZERO


@rpc("any_peer", "call_local", "reliable")
func sync_special_vfx(vfx_type: String, pos: Vector3, _dir: Vector3) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	match vfx_type:
		"spear_trail": _spawn_vfx(SPEAR_VFX,    pos)
		"hammer":      _spawn_vfx(HAMMER_VFX,   pos)
		"gauntlets":   _spawn_vfx(GAUNTLET_VFX, pos)


func _spawn_vfx(vfx_script, pos: Vector3) -> void:
	if vfx_script == null: return
	var vfx: Node3D = vfx_script.new()
	var root := get_tree().current_scene
	if root == null: root = self
	root.add_child(vfx)
	vfx.global_position = pos


# ======================================================================
# KNOCKBACK
# ======================================================================
func apply_knockback(dir: Vector3, force: float) -> void:
	if not multiplayer.is_server(): return
	if is_shielding: return
	var impulse := dir.normalized() * force + Vector3.UP * force * 0.25
	sync_knockback.rpc(impulse)


@rpc("any_peer", "call_local", "reliable")
func sync_knockback(impulse: Vector3) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	_knockback_vel += impulse


# ======================================================================
# FREEZE
# ======================================================================
func freeze(frozen: bool) -> void:
	if not multiplayer.is_server(): return
	_apply_freeze(frozen)
	if multiplayer.has_multiplayer_peer():
		sync_freeze.rpc(frozen)


func _apply_freeze(frozen: bool) -> void:
	is_frozen = frozen
	if frozen:
		velocity       = Vector3.ZERO
		_knockback_vel = Vector3.ZERO


@rpc("any_peer", "reliable")
func sync_freeze(frozen: bool) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	_apply_freeze(frozen)


# ======================================================================
# RESPAWN
# ======================================================================
func respawn(spawn_pos: Vector3) -> void:
	if not multiplayer.is_server(): return
	health                  = 100.0
	is_alive                = true
	_shield_active_until    = 0.0
	_shield_cooldown_until  = 0.0
	_special_cooldown_until = 0.0
	if not assigned_weapon_id.is_empty():
		sync_weapon.rpc(assigned_weapon_id)
	_apply_respawn(spawn_pos)
	if multiplayer.has_multiplayer_peer():
		sync_respawn.rpc(spawn_pos)


func _apply_respawn(pos: Vector3) -> void:
	health           = 100.0
	is_alive         = true
	is_shielding     = false
	is_frozen        = false
	global_position  = pos
	velocity         = Vector3.ZERO
	_knockback_vel   = Vector3.ZERO
	_restore_skin()
	if _health_bar:  _health_bar.value  = 100.0
	if _shield_vfx:  _shield_vfx.visible = false
	if _anim:        _anim.play("Idle")


@rpc("any_peer", "reliable")
func sync_respawn(pos: Vector3) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	_apply_respawn(pos)


# ======================================================================
# DAMAGE & DEATH
# ======================================================================
func take_damage(amount: float, _attacker_id: int) -> void:
	if not multiplayer.is_server(): return
	if is_shielding or not is_alive: return
	health = clampf(health - amount, 0.0, 100.0)
	sync_health.rpc(health)
	if health <= 0.0 and is_alive:
		is_alive = false
		player_died.emit(get_multiplayer_authority())


@rpc("any_peer", "call_local", "reliable")
func sync_health(v: float) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	health = clampf(v, 0.0, 100.0)
	if _health_bar: _health_bar.value = health
	if health <= 0.0:
		_flash_death()
		AudioManager.play_hit()
		is_frozen      = true
		velocity       = Vector3.ZERO
		_knockback_vel = Vector3.ZERO
	else:
		_flash_hit()
		AudioManager.play_hit()


# ======================================================================
# SHIELD
# ======================================================================
func _handle_shield_input(on_floor: bool) -> void:
	if is_frozen: return
	var pressed := Input.is_action_pressed("move_backward")
	var now     := Time.get_ticks_msec() / 1000.0
	if pressed and on_floor and not _is_holding_s and (not _combat or not _combat.is_attacking):
		if now >= _shield_cooldown_until and not is_shielding:
			_is_holding_s = true
			if multiplayer.is_server():
				_apply_shield_state(true, now + SHIELD_DURATION)
			else:
				request_shield.rpc_id(1, true)
	elif (not pressed or not on_floor) and _is_holding_s:
		_is_holding_s = false
		if is_shielding:
			if multiplayer.is_server():
				_apply_shield_state(false, now + SHIELD_COOLDOWN)
			else:
				request_shield.rpc_id(1, false)


@rpc("any_peer", "reliable")
func request_shield(active: bool) -> void:
	if not multiplayer.is_server(): return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 0 and sender != get_multiplayer_authority(): return
	var now := Time.get_ticks_msec() / 1000.0
	if active:
		# Skip is_on_floor() - server never runs physics for client-authority
		# players, so it always returns false. The client already verified floor
		# contact before sending this RPC.
		if not is_shielding and now >= _shield_cooldown_until \
				and (not _combat or not _combat.is_attacking):
			_apply_shield_state(true, now + SHIELD_DURATION)
	else:
		if is_shielding:
			_apply_shield_state(false, now + SHIELD_COOLDOWN)


func _apply_shield_state(active: bool, time_val: float) -> void:
	is_shielding = active
	if active: _shield_active_until   = time_val
	else:      _shield_cooldown_until = time_val
	sync_shield_state.rpc(is_shielding, _shield_active_until, _shield_cooldown_until)


@rpc("any_peer", "call_local", "reliable")
func sync_shield_state(active: bool, active_until: float, cd_until: float) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	is_shielding           = active
	_shield_active_until   = active_until
	_shield_cooldown_until = cd_until
	if _shield_vfx: _shield_vfx.visible = is_shielding
	if is_shielding:
		AudioManager.play_shield()
		if _anim and _anim.has_animation("Block"): _anim.play("Block")
	elif _anim and _anim.current_animation == "Block":
		_anim.play("Idle")


# ======================================================================
# ATTACK
# ======================================================================
func _start_attack() -> void:
	state = State.ATTACKING
	play_attack_animation()
	# Broadcast attack animation reliably so all peers see the swing
	if multiplayer.has_multiplayer_peer():
		sync_attack_anim.rpc()
	if multiplayer.is_server():
		if _combat: _combat.try_attack()
	elif multiplayer.has_multiplayer_peer():
		request_attack.rpc_id(1)
	await get_tree().create_timer(0.6).timeout
	if is_instance_valid(self) and state == State.ATTACKING:
		state = State.IDLE


func play_attack_animation() -> void:
	if _anim and _anim.has_animation("Attack1"):
		_anim.play("Attack1")


@rpc("any_peer", "call_local", "reliable")
func sync_attack_anim() -> void:
	# Accept from the authority of this node only
	var sender: int = multiplayer.get_remote_sender_id()
	var auth: int = get_multiplayer_authority()
	if sender != auth and not (sender == 0): return
	play_attack_animation()


@rpc("any_peer", "reliable")
func request_attack() -> void:
	if not multiplayer.is_server(): return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 0 and sender != get_multiplayer_authority(): return
	if _combat: _combat.try_attack()


# ======================================================================
# MOVEMENT
# ======================================================================
func _move(on_floor: bool) -> void:
	var input_dir := Input.get_vector("move_right", "move_left", "move_forward", "move_backward")
	if on_floor and _is_holding_s and input_dir.y > 0: input_dir.y = 0.0

	var dir := Vector3(-input_dir.x, 0.0, input_dir.y)
	if dir.length() > 1.0: dir = dir.normalized()
	dir = dir.rotated(Vector3.UP, _spring_arm_offset.global_rotation.y)

	var speed := SPRINT_SPEED if (Input.is_action_pressed("shift") and on_floor and dir.length() > 0.05) \
				 else (NORMAL_SPEED if on_floor else AIR_SPEED)
	if state == State.ATTACKING or is_shielding: speed *= 0.5

	if dir.length() > 0.01:
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		_stickman_visual.rotation.y = lerp_angle(
			_stickman_visual.rotation.y, atan2(-dir.x, -dir.z), ROTATION_LERP)
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed)
		velocity.z = move_toward(velocity.z, 0.0, speed)


func _update_animation(on_floor: bool) -> void:
	if state == State.ATTACKING or is_shielding: return
	if not on_floor:
		if _anim:
			if velocity.y < 0.0 and _anim.has_animation("Fall"):
				_anim.play("Fall")
			elif _anim.has_animation("Jump"):
				_anim.play("Jump")
	elif velocity.length() > 0.3:
		if _anim and _anim.has_animation("Run"): _anim.play("Run")
	else:
		if _anim and _anim.has_animation("Idle"): _anim.play("Idle")


# ======================================================================
# HUD
# ======================================================================
func _update_hud(now: float) -> void:
	if not is_multiplayer_authority(): return
	if _shield_bar:
		if is_shielding:
			_shield_bar.value    = ((_shield_active_until - now) / SHIELD_DURATION) * 100.0
			_shield_bar.modulate = Color(0.2, 0.8, 1.0)
		elif now < _shield_cooldown_until:
			_shield_bar.value    = (1.0 - ((_shield_cooldown_until - now) / SHIELD_COOLDOWN)) * 100.0
			_shield_bar.modulate = Color(0.5, 0.5, 0.5)
		else:
			_shield_bar.value    = 100.0
			_shield_bar.modulate = Color(0.2, 0.8, 1.0)
	if _special_label:
		if now >= _special_cooldown_until:
			_special_label.text     = "Special Ready [Q]"
			_special_label.modulate = Color(1.0, 0.9, 0.4)
		else:
			_special_label.text     = "Q: %ds" % int(ceil(_special_cooldown_until - now))
			_special_label.modulate = Color(0.5, 0.5, 0.5)


# ======================================================================
# SKIN / FLASH
# ======================================================================
func set_player_skin(color_int: int) -> void:
	skin_color = color_int as SkinColor
	if _mesh and _mesh.mesh:
		var mat := StandardMaterial3D.new()
		mat.albedo_color    = COLOR_BY_SKIN.get(skin_color, COLOR_BY_SKIN[SkinColor.BLUE])
		_mesh.material_override = mat
		_skin_material = mat


func _flash_hit() -> void:
	if not _skin_material: return
	var base: Color = COLOR_BY_SKIN.get(skin_color, COLOR_BY_SKIN[SkinColor.BLUE])
	var tw := create_tween()
	tw.tween_property(_skin_material, "albedo_color", Color(1.0, 0.15, 0.15), 0.05)
	tw.tween_property(_skin_material, "albedo_color", base, 0.25)


func _flash_death() -> void:
	if not _skin_material: return
	var tw := create_tween()
	tw.tween_property(_skin_material, "albedo_color", Color(0.15, 0.15, 0.15, 0.6), 0.4)
	if _stickman_visual:
		tw.parallel().tween_property(_stickman_visual, "rotation_degrees",
			Vector3(0.0, _stickman_visual.rotation_degrees.y, 85.0), 0.5)


func _restore_skin() -> void:
	if _skin_material:
		_skin_material.albedo_color = COLOR_BY_SKIN.get(skin_color, COLOR_BY_SKIN[SkinColor.BLUE])
	if _stickman_visual:
		_stickman_visual.rotation_degrees = Vector3(0.0, _stickman_visual.rotation_degrees.y, 0.0)


# ======================================================================
# NICKNAME HEIGHT
# ======================================================================
func _set_nickname_height(h: float) -> void:
	if nickname: nickname.position.y = h

func get_current_nickname_height() -> float:
	return nickname.position.y if nickname else nickname_clearance

func apply_synced_nickname_height(h: float) -> void:
	_set_nickname_height(h)


# ======================================================================
# STUBS
# ======================================================================
func _sync_inventory_to_owner() -> void: pass
func get_inventory(): return null

@rpc("any_peer", "reliable")
func request_add_item(_i, _q) -> void: pass


# ======================================================================
# HELPERS
# ======================================================================
func _get_nearby_players(pos: Vector3, radius: float) -> Array[StickmanPlayer]:
	var result: Array[StickmanPlayer] = []
	for node in get_tree().get_nodes_in_group("Players"):
		var p := node as StickmanPlayer
		if p == null or p == self: continue
		if p.global_position.distance_to(pos) <= radius:
			result.append(p)
	return result


@rpc("any_peer", "call_local", "reliable")
func sync_ringout_msg(fell_peer_id: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	# Show a brief "fell off!" label in the world if this is the local player
	if fell_peer_id == multiplayer.get_unique_id() and _health_bar:
		# Flash screen red briefly
		var overlay := ColorRect.new()
		overlay.color = Color(1, 0, 0, 0.35)
		overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var hud := get_node_or_null("HUD") as CanvasLayer
		if hud:
			hud.add_child(overlay)
			var tw := create_tween()
			tw.tween_property(overlay, "color:a", 0.0, 0.5)
			tw.tween_callback(overlay.queue_free)
