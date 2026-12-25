extends Node2D
# Something the frog can hit: an enemy, or a breakable object.
# Put the node's position at the FEET (ground contact) of the thing.

@export var is_breakable := false   # true = only the hand attack can reach it
@export var max_health := 5
@export var hit_height := 45.0      # how high above its feet the tongue aims

var health := 0

@onready var sprite: Sprite2D = $Sprite2D

func _ready() -> void:
	health = max_health
	add_to_group("breakable" if is_breakable else "enemy")

func hit_point() -> Vector2:
	return global_position + Vector2(0.0, -hit_height)

func take_damage(amount: int) -> void:
	if health <= 0:
		return
	health -= amount
	print(name, " was hit for ", amount, " (health left: ", health, ")")
	# flash white and wobble
	sprite.modulate = Color(1.8, 1.8, 1.8)
	sprite.rotation = 0.14 * (1.0 if randf() > 0.5 else -1.0)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(sprite, "modulate", Color.WHITE, 0.18)
	tween.tween_property(sprite, "rotation", 0.0, 0.3).set_trans(Tween.TRANS_ELASTIC)
	if health <= 0:
		_die()

func _die() -> void:
	remove_from_group("enemy")
	remove_from_group("breakable")
	var tween := create_tween().set_parallel(true)
	tween.tween_property(self, "scale", Vector2(0.0, 0.0), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_property(self, "modulate:a", 0.0, 0.35)
	tween.chain().tween_callback(queue_free)
