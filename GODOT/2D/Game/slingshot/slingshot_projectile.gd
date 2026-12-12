extends CharacterBody2D
class_name SlingshotProjectile
## 2D slingshot projectile: moves linearly, enforces a minimum speed, and bounces cleanly.

## Minimum launch speed (pixels/s) so short pulls never produce nearly static projectiles.
@export var min_speed: float = 100.0
## Safety cap on wall/paddle bounces before the projectile despawns.
@export var max_bounces: int = 4

## Assigned by TableSync when online so the server/VR can track this projectile.
var projectile_id: int = -1
var _bounces: int = 0

	
## Sets the initial velocity, clamping up to `min_speed` if the pull was too weak.
func launch(initial_velocity: Vector2) -> void:
	if initial_velocity.length_squared() < 0.0001:
		velocity = Vector2.RIGHT * min_speed
	elif initial_velocity.length() < min_speed:
		velocity = initial_velocity.normalized() * min_speed
	else:
		velocity = initial_velocity


func _physics_process(delta: float) -> void:
	var collision := move_and_collide(velocity * delta)
	if collision:
		# Reflect cleanly off the hit surface while preserving speed
		velocity = velocity.bounce(collision.get_normal())
		_bounces += 1
		if _bounces > max_bounces:
			queue_free()
