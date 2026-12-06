class_name CombatComponent
extends Node

signal attack_started
signal attack_ended

var current_weapon: WeaponData
var is_attacking := false
var _attack_id := 0
var _hit_targets: Array = []

@onready var _player: StickmanPlayer = get_parent()
@onready var _hitbox: Area3D = _player.get_node("Hitbox")


func set_weapon(data: WeaponData) -> void:
	current_weapon = data
	_update_hitbox_size()


func _update_hitbox_size() -> void:
	if not _hitbox or not current_weapon:
		return
	var shape := SphereShape3D.new()
	match current_weapon.id:
		"spear":    shape.radius = 2.2
		"hammer":   shape.radius = 2.0
		_:          shape.radius = 1.4   # gauntlets
	_hitbox.get_node("CollisionShape3D").shape = shape


func try_attack() -> void:
	if is_attacking or not current_weapon:
		return
	is_attacking = true
	_hit_targets.clear()
	_attack_id += 1
	attack_started.emit()

	_player.play_attack_animation()

	# Windup before the hit window opens
	await get_tree().create_timer(current_weapon.windup_time).timeout
	if not is_attacking:
		return

	# Hit window — check every physics frame using distance detection
	if multiplayer.is_server():
		var end_time := Time.get_ticks_msec() / 1000.0 + current_weapon.active_time
		while is_attacking and Time.get_ticks_msec() / 1000.0 < end_time:
			await get_tree().physics_frame
			_server_check_hits(_attack_id)
	else:
		await get_tree().create_timer(current_weapon.active_time).timeout

	await get_tree().create_timer(current_weapon.recovery_time).timeout
	if is_attacking:
		is_attacking = false
		attack_ended.emit()


func _server_check_hits(attack_id: int) -> void:
	if _attack_id != attack_id:
		return
	# Use distance-based detection — more reliable than physics overlap in multiplayer
	# since positions are synced via RPC and may lag behind physics engine state.
	var attack_range: float
	if current_weapon:
		match current_weapon.id:
			"spear":    attack_range = 2.5
			"hammer":   attack_range = 2.2
			_:          attack_range = 1.8
	else:
		attack_range = 1.8

	# Check all players in the scene
	for node in _player.get_tree().get_nodes_in_group("Players"):
		var target := node as StickmanPlayer
		if target == null or target == _player or _hit_targets.has(target):
			continue
		var dist := _player.global_position.distance_to(target.global_position)
		if dist <= attack_range:
			_hit_targets.append(target)
			var attacker_id: int = _player.get_multiplayer_authority()
			target.take_damage(current_weapon.damage, attacker_id)
			var kb_dir := (target.global_position - _player.global_position)
			kb_dir.y = 0.0
			if kb_dir.length_squared() < 0.001:
				kb_dir = -_player.global_transform.basis.z
			target.apply_knockback(kb_dir.normalized(), current_weapon.knockback_force)
