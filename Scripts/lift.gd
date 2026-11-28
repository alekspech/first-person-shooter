extends CSGBox3D
var speed = 10
var max_height = 100
var direction = 1
var start_position_y = 0

func _ready():
	start_position_y = position.y
	
func _physics_process(delta):
	position.y += speed * direction * delta
	
	if position.y >= start_position_y + max_height:
		direction = -1
	else:
		direction = 1	
	
		
	
