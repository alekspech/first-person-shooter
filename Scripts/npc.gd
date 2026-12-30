class_name Npc
extends CharacterBody3D
@onready var navigator = $NavigationAgent3D
var player: CharacterBody3D
@export var speed = 5.0
@onready var hp = $HealthComponent
@onready var hp_label = $HpLabel
var hp2show = -1


func _ready() -> void:
	hp.died.connect(_on_died)
	await get_tree().physics_frame
	player = get_tree().get_first_node_in_group("player") as CharacterBody3D
	navigator.target_position = player.global_position
	
func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity()*delta
	var direction = Vector3.ZERO
	if navigator.target_position.distance_squared_to(player.global_position) > 1.0:
		navigator.target_position = player.global_position
	if not navigator.is_navigation_finished():
		direction = navigator.get_next_path_position() - global_position
		direction.y = 0
		direction = direction.normalized()
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	move_and_slide()
	
		
func _on_died():
	queue_free()
func _process(delta: float) -> void:
	if hp2show != hp.current_hp:
		hp2show = hp.current_hp
		hp_label.text = "%d / %d hp" % [hp2show, hp.max_hp]
