extends Node3D
const SPEED = 1400.0
@onready var mesh = $MeshInstance3D
@onready var ray = $RayCast3D
@onready var particles = $GPUParticles3D
@export var damage = 40

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _physics_process(delta: float) -> void:
	var direction = Vector3(0,0,-SPEED) * delta
	var movement = transform.basis * direction 
	ray.target_position = direction 
	ray.force_raycast_update()
	if ray.is_colliding():
		set_physics_process(false)
		var hit_point = ray.get_collision_point()
		var collider = ray.get_collider() as Node
		if collider != null:
			var hp = collider.get_node_or_null("HealthComponent") as HealthComponent
			if hp != null:
				hp.take_damage(damage)
		particles.global_position = hit_point
		mesh.visible = false
		particles.emitting = true
		await get_tree().create_timer(1.0).timeout
		queue_free()
	position += movement  
func _on_timer_timeout() -> void:
	queue_free()
