class_name WeaponData
extends Resource

@export var id: String = ""
@export var display_name: String = ""
@export var damage: float = 10.0
@export var knockback_force: float = 8.0

@export var windup_time: float = 0.12
@export var active_time: float = 0.3
@export var recovery_time: float = 0.25
@export var cooldown: float = 0.6

@export_group("Attachment")
@export var weapon_scene: PackedScene
@export var attach_position: Vector3 = Vector3.ZERO
@export var attach_rotation: Vector3 = Vector3.ZERO
@export var attach_scale: Vector3 = Vector3(0.5, 0.5, 0.5)
@export var is_dual_wield: bool = false
