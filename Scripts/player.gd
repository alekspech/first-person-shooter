extends CharacterBody3D
const UNIT := 0.0254


const SPEED_KNIFE_C4 := 250.0  
const SPEED_PISTOL := 225.0     
const SPEED_AK47 := 215.0      
const SPEED_SNIPER := 200.0     
const CROUCH_SPEED_MULT := 0.34 
const CROUCH_ACCELERATE_MULT := 2.0 
const WALK_SPEED_MULT := 0.52   


const GROUND_ACCELERATE := 5.5
const AIR_ACCELERATE := 12.0
const AIR_SPEED_CAP := 30.0           
const FRICTION := 5.2
const STOP_SPEED := 80.0               
const CS_GRAVITY := 800.0 * UNIT       
const JUMP_VELOCITY := 301.993 * UNIT  

enum Posture { STAND, CROUCH_GROUND, CROUCH_AIR }
const CROUCH_SCALE := 0.75              
const CROUCH_HEADROOM_RAY_RADIUS := 0.25

const BASE_SPREAD_DEG := 0.35
const MOVE_SPREAD_MIN := 3.0           
const MOVE_SPREAD_MAX := 5.0           
const AIR_SPREAD_MULT := 5.0

const SENSETIVITY := 0.003
const FIRE_INTERVAL_AK47 := 0.1  
const FIRE_INTERVAL_USP := 0.25
const WEAPON_SWITCH_TIME := 0.25  
const BASE_FOV := 90

var fire_cooldown := 0.0
var fire_interval := FIRE_INTERVAL_USP
var weapon_speed_units := SPEED_PISTOL
var current_weapon_id := ""
var posture: int = Posture.STAND
@onready var gun_position = $Head/Camera3D/WeaponPosition
@onready var head = $Head
@onready var camera = $Head/Camera3D
@onready var ak_weapon: Node3D = $Head/Camera3D/WeaponPosition/AK47
@onready var usp_weapon: Node3D = $Head/Camera3D/WeaponPosition/USP
@onready var hp = $HealthComponent
var weapon_animation: AnimationPlayer
var weapon_barrel: RayCast3D
var _weapons: Dictionary = {}
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var player_mesh: MeshInstance3D = $MeshInstance3D

var bullet_scene = load("res://Scenes/bullet.tscn")
var bullet = load("res://Scenes/bullet.tscn")
var lift_scene = load("res://Scenes/lift.tscn")
var instance


var _stand_shape: ConvexPolygonShape3D
var _crouch_shape: ConvexPolygonShape3D
var _shape_base_y := 0.0
var _shape_min_y := 0.0
var _shape_max_y := 0.0
var _stand_bottom := 0.0
var _stand_top := 0.0
var _current_bottom := 0.0
var _current_top := 0.0
var _eye_below_top := 0.0
var _camera_local_y := 0.0


func _ready() -> void:
	hp.died.connect(_on_died)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_setup_collider()
	_setup_weapons()
	viewmodel_right_x = gun_position.position.x
	ak_right_x = ak_weapon.position.x
	_switch_weapon("ak47")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		head.rotate_y(-event.relative.x * SENSETIVITY)
		camera.rotate_x(-event.relative.y * SENSETIVITY)
		camera.rotation.x = clamp(camera.rotation.x, deg_to_rad(-90), deg_to_rad(90))


func _physics_process(delta: float) -> void:
	# --- Смена оружия: 1 — AK-47, 2 — пистолет USP ---
	if Input.is_action_just_pressed("weapon_1"):
		_switch_weapon("ak47")
	elif Input.is_action_just_pressed("weapon_2"):
		_switch_weapon("usp")

	_update_posture()

	var on_floor := is_on_floor()

	# --- Желаемое направление движения ---
	var input_vec := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish_dir := Vector3.ZERO
	var wishspeed := 0.0
	var input_len := minf(input_vec.length(), 1.0)
	if input_len > 0.001:
		wish_dir = head.transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)
		wish_dir.y = 0.0
		wish_dir = wish_dir.normalized()
		wishspeed = _get_max_speed_units() * UNIT * input_len

	# --- Горизонтальное движение: Source friction + accelerate ---
	if on_floor:
		if Input.is_action_pressed("jump"):
			# Прыжок (в т.ч. авто-банни-хоп при зажатом пробеле):
			# в кадр прыжка трение НЕ применяется, поэтому импульс сохраняется.
			velocity.y = JUMP_VELOCITY
			_air_accelerate(wish_dir, wishspeed, delta)
		else:
			_apply_friction(delta)
			var accel := GROUND_ACCELERATE
			if posture != Posture.STAND:
				accel *= CROUCH_ACCELERATE_MULT
			_accelerate(wish_dir, wishspeed, accel, delta)
	else:
		velocity.y -= CS_GRAVITY * delta
		_air_accelerate(wish_dir, wishspeed, delta)


	_update_head(delta)

	camera.fov = BASE_FOV

	fire_cooldown = maxf(0.0, fire_cooldown - delta)
	if Input.is_action_pressed("shoot") and fire_cooldown <= 0.0:
		# if !weapon_animation.is_playing():
		fire_cooldown = fire_interval
		weapon_animation.play("Shoot")
		bullet = bullet_scene.instantiate()
		bullet.position = weapon_barrel.global_position
		bullet.transform.basis = weapon_barrel.global_transform.basis * _get_spread_rotation()
		get_parent().add_child(bullet)

	move_and_slide()
	# [EDGE BUG] Здесь проверка бесшумного падения с края — см. блок в конце файла.
	# [RUN BOOST] Здесь проверка подсадок/ран-буста — см. блок в конце файла.


func _enter_tree() -> void:
	add_to_group("player")

func _setup_weapons() -> void:
	_weapons = {
		"ak47": {
			"node": ak_weapon,
			"animation": ak_weapon.get_node("AnimationPlayer"),
			"barrel": ak_weapon.get_node("RayCast3D"),
			"speed_units": SPEED_AK47,
			"fire_interval": FIRE_INTERVAL_AK47,
		},
		"usp": {
			"node": usp_weapon,
			"animation": usp_weapon.get_node("AnimationPlayer"),
			"barrel": usp_weapon.get_node("RayCast3D"),
			"speed_units": SPEED_PISTOL,
			"fire_interval": FIRE_INTERVAL_USP,
		},
	}


func _switch_weapon(weapon_id: String) -> void:
	if weapon_id == current_weapon_id or not _weapons.has(weapon_id):
		return
	current_weapon_id = weapon_id
	for id in _weapons:
		var w: Dictionary = _weapons[id]
		(w["node"] as Node3D).visible = id == weapon_id
		(w["animation"] as AnimationPlayer).stop()
	var weapon: Dictionary = _weapons[weapon_id]
	weapon_animation = weapon["animation"]
	weapon_barrel = weapon["barrel"]
	weapon_speed_units = weapon["speed_units"]
	fire_interval = weapon["fire_interval"]
	fire_cooldown = maxf(fire_cooldown, WEAPON_SWITCH_TIME)


func _get_weapon_speed_units() -> float:
	return weapon_speed_units


func _get_max_speed_units() -> float:
	var speed_units := _get_weapon_speed_units()
	if posture != Posture.STAND:
		speed_units *= CROUCH_SPEED_MULT
	# Тихий шаг (Shift) — ПОКА ЗАКОММЕНТИРОВАНО, см. конец файла:
	# if Input.is_action_pressed("walk"):
	#     speed_units *= WALK_SPEED_MULT
	return speed_units


func _apply_friction(delta: float) -> void:
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	if horiz_speed < 0.0001:
		return
	var control := maxf(horiz_speed, STOP_SPEED * UNIT)
	var drop := control * FRICTION * delta
	var new_speed := maxf(horiz_speed - drop, 0.0)
	var scale := new_speed / horiz_speed
	velocity.x *= scale
	velocity.z *= scale


func _accelerate(wish_dir: Vector3, wishspeed: float, accel: float, delta: float) -> void:
	if wish_dir == Vector3.ZERO:
		return
	var current_speed := velocity.x * wish_dir.x + velocity.z * wish_dir.z
	var add_speed := wishspeed - current_speed
	if add_speed <= 0.0:
		return
	var accel_speed := minf(accel * wishspeed * delta, add_speed)
	velocity.x += wish_dir.x * accel_speed
	velocity.z += wish_dir.z * accel_speed


func _air_accelerate(wish_dir: Vector3, wishspeed: float, delta: float) -> void:
	if wish_dir == Vector3.ZERO:
		return
	var air_wishspeed := minf(wishspeed, AIR_SPEED_CAP * UNIT)
	var current_speed := velocity.x * wish_dir.x + velocity.z * wish_dir.z
	var add_speed := air_wishspeed - current_speed
	if add_speed <= 0.0:
		return
	var accel_speed := minf(AIR_ACCELERATE * wishspeed * delta, add_speed)
	velocity.x += wish_dir.x * accel_speed
	velocity.z += wish_dir.z * accel_speed

func _setup_collider() -> void:
	_stand_shape = collision_shape.shape as ConvexPolygonShape3D
	_shape_base_y = collision_shape.position.y

	_shape_min_y = INF
	_shape_max_y = -INF
	for p in _stand_shape.points:
		_shape_min_y = minf(_shape_min_y, p.y)
		_shape_max_y = maxf(_shape_max_y, p.y)

	_stand_bottom = _shape_base_y + _shape_min_y
	_stand_top = _shape_base_y + _shape_max_y

	var crouch_points := PackedVector3Array()
	for p in _stand_shape.points:
		crouch_points.append(Vector3(p.x, p.y * CROUCH_SCALE, p.z))
	_crouch_shape = ConvexPolygonShape3D.new()
	_crouch_shape.points = crouch_points

	_current_bottom = _stand_bottom
	_current_top = _stand_top

	
	_camera_local_y = camera.position.y
	_eye_below_top = _stand_top - (head.position.y + _camera_local_y)


func _update_head(delta: float) -> void:
	var target_y := _current_top - _eye_below_top - _camera_local_y
	head.position.y = lerpf(head.position.y, target_y, 1.0 - exp(-14.0 * delta))


func _update_posture() -> void:
	var on_floor := is_on_floor()

	if posture == Posture.CROUCH_AIR and on_floor:
		var tuck_delta := (_stand_top - _stand_bottom) * (1.0 - CROUCH_SCALE)
		_shift_origin_up(tuck_delta)
		_apply_collider(Posture.CROUCH_GROUND)
	elif posture == Posture.CROUCH_GROUND and not on_floor:
		_apply_collider(Posture.CROUCH_AIR)

	var crouch_held := Input.is_action_pressed("crouch")
	if crouch_held and posture == Posture.STAND:
		_apply_collider(Posture.CROUCH_GROUND if on_floor else Posture.CROUCH_AIR)
	elif not crouch_held and posture != Posture.STAND:
		_try_stand()


func _try_stand() -> void:
	var height := _stand_top - _stand_bottom
	var crouch_delta := height * (1.0 - CROUCH_SCALE)

	if posture == Posture.CROUCH_GROUND:
		if test_move(global_transform, Vector3.UP * crouch_delta):
			return
		_apply_collider(Posture.STAND)
		return

	if posture == Posture.CROUCH_AIR:
		if _has_surface_below_tuck(crouch_delta):
			if test_move(global_transform, Vector3.UP * crouch_delta):
				return
			_shift_origin_up(crouch_delta)
			_apply_collider(Posture.STAND)
		else:
			_apply_collider(Posture.STAND)


func _has_surface_below_tuck(depth: float) -> bool:
	var space := get_world_3d().direct_space_state
	var bottom_world_y := global_position.y + _current_bottom
	var from_y := bottom_world_y + 0.05
	var to_y := bottom_world_y - depth - 0.02
	var offsets: Array[Vector3] = [
		Vector3.ZERO,
		Vector3(CROUCH_HEADROOM_RAY_RADIUS, 0.0, 0.0),
		Vector3(-CROUCH_HEADROOM_RAY_RADIUS, 0.0, 0.0),
		Vector3(0.0, 0.0, CROUCH_HEADROOM_RAY_RADIUS),
		Vector3(0.0, 0.0, -CROUCH_HEADROOM_RAY_RADIUS),
	]
	for offset: Vector3 in offsets:
		var from_pos: Vector3 = Vector3(global_position.x, from_y, global_position.z) + offset
		var to_pos: Vector3 = Vector3(global_position.x, to_y, global_position.z) + offset
		var query := PhysicsRayQueryParameters3D.create(from_pos, to_pos)
		query.exclude = [get_rid()]
		query.collide_with_bodies = true
		if not space.intersect_ray(query).is_empty():
			return true
	return false


func _shift_origin_up(shift: float) -> void:
	global_position.y += shift
	head.position.y -= shift


func _apply_collider(new_posture: int) -> void:
	posture = new_posture
	var height := _stand_top - _stand_bottom

	match posture:
		Posture.STAND:
			collision_shape.shape = _stand_shape
			collision_shape.position.y = _shape_base_y
			_current_bottom = _stand_bottom
			_current_top = _stand_top
		Posture.CROUCH_GROUND:
			collision_shape.shape = _crouch_shape
			_current_bottom = _stand_bottom
			_current_top = _stand_bottom + height * CROUCH_SCALE
			collision_shape.position.y = _current_top - _shape_max_y * CROUCH_SCALE
		Posture.CROUCH_AIR:
			collision_shape.shape = _crouch_shape
			_current_bottom = _stand_top - height * CROUCH_SCALE
			_current_top = _stand_top
			collision_shape.position.y = _current_top - _shape_max_y * CROUCH_SCALE

	var mesh_height := _current_top - _current_bottom
	player_mesh.scale.y = mesh_height / 2.0
	player_mesh.position.y = (_current_bottom + _current_top) * 0.5

func _get_spread_degrees() -> float:
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var max_speed := _get_weapon_speed_units() * UNIT
	var move_ratio := clampf(horizontal_speed / max_speed, 0.0, 1.0)

	var mult := 1.0
	if move_ratio > 0.05:
		mult = lerpf(MOVE_SPREAD_MIN, MOVE_SPREAD_MAX, move_ratio)
	if not is_on_floor():
		mult = maxf(mult, AIR_SPREAD_MULT)

	return BASE_SPREAD_DEG * mult


func _get_spread_rotation() -> Basis:
	var spread_rad := deg_to_rad(_get_spread_degrees())
	var angle := randf() * TAU
	var radius := sqrt(randf()) * spread_rad
	return Basis.from_euler(Vector3(sin(angle) * radius, cos(angle) * radius, 0.0))

# ----------------------------------------------------------------------------
#  1) ТИХИЙ ШАГ (Shift) И ПРИСЕД (Ctrl): звук шагов и бонус точности
#     Где: Shift — действие "walk" (настроено в Project Settings -> Input Map),
#     Ctrl — действие "crouch".
#     Сам присед (коллайдер/камера/crouch jump) работает — он нужен для
#     прыжка с приседом. Здесь закомментированы только:
#       - замедление и отсутствие звука шагов при зажатом Shift;
#       - сохранение точности в приседе.
#     Чтобы включить:
#       а) в _get_max_speed_units() раскомментировать блок с "walk";
#       б) в _get_spread_degrees() раскомментировать блок с posture;
#       в) раскомментировать _on_footstep() и вызывать его при шагах на земле.
# ----------------------------------------------------------------------------
# func _footstep_is_silent() -> bool:
#     # Shift — тихий шаг: звука шагов нет.
#     return Input.is_action_pressed("walk") or posture != Posture.STAND
#
# func _on_footstep() -> void:
#     if _footstep_is_silent():
#         return
#     # Здесь будет проигрывание звука шага (AudioStreamPlayer3D).


# ----------------------------------------------------------------------------
#  2) СЁРФ (Surf) И СКОЛЬЖЕНИЕ ПО РАМПАМ — ПОКА ЗАКОММЕНТИРОВАНО
#     Где это: в _physics_process(), в ветке "в воздухе" (else после on_floor),
#     ПЕРЕД _air_accelerate(...). Нужно заменить гравитацию на:
#         if not _try_surf(delta, wish_dir):
#             velocity.y -= CS_GRAVITY * delta
#             _air_accelerate(wish_dir, wishspeed, delta)
#     Суть: если игрок касается наклонной поверхности (нормаль между полом и
#     стеной), скорость разгоняется вдоль рампы вниз, W не нужен — держим A/D
#     в сторону рампы и плавно ведём мышь, как в воздушном стрейфе.
# ----------------------------------------------------------------------------
# const SURF_MIN_NORMAL_Y := 0.05   # почти вертикальная стена
# const SURF_MAX_NORMAL_Y := 0.70   # уже не пол
# const SURF_ACCELERATE := 4.0
# const SURF_MAX_SPEED := 2100.0 * UNIT  # ~53 м/с — как sv_maxvelocity в CS
#
# func _try_surf(delta: float, wish_dir: Vector3) -> bool:
#     if get_slide_collision_count() == 0:
#         return false
#     var col := get_slide_collision(0)
#     var normal := col.get_normal()
#     if absf(normal.y) > SURF_MAX_NORMAL_Y or absf(normal.y) < SURF_MIN_NORMAL_Y:
#         return false
#     # Направление вниз по склону = проекция гравитации на плоскость рампы.
#     var down_slope := (Vector3.DOWN - normal * Vector3.DOWN.dot(normal)).normalized()
#     velocity += down_slope * SURF_ACCELERATE * delta
#     # Воздушный стрейф вдоль рампы (A/D + мышь, без W):
#     _air_accelerate(wish_dir, _get_max_speed_units() * UNIT, delta)
#     # Убираем составляющую скорости в поверхность, чтобы не прижимало:
#     var into_surface := velocity.dot(normal)
#     if into_surface < 0.0:
#         velocity -= normal * into_surface
#     # Ограничение максимальной скорости:
#     var horizontal := Vector2(velocity.x, velocity.z).length()
#     if horizontal > SURF_MAX_SPEED:
#         var k := SURF_MAX_SPEED / horizontal
#         velocity.x *= k
#         velocity.z *= k
#     return true


# ----------------------------------------------------------------------------
#  3) EDGE BUG (бесшумное падение с края) — ПОКА ЗАКОММЕНТИРОВАНО
#     Где это: в _physics_process() ПОСЛЕ move_and_slide(),
#     строка "[EDGE BUG] Здесь проверка...".
#     Суть: если игрок в момент приземления соскользнул с самого края уступа
#     (в последнем кадре полёта было касание почти вертикальной грани с нулевым
#     проникновением), урон от падения и звук приземления полностью отменяются.
# ----------------------------------------------------------------------------
# var _was_on_floor := false
# var _fall_speed_before_landing := 0.0
#
# func _try_edge_bug() -> void:
#     var now_on_floor := is_on_floor()
#     if not _was_on_floor and not now_on_floor:
#         _fall_speed_before_landing = maxf(_fall_speed_before_landing, -velocity.y)
#     if not _was_on_floor and now_on_floor:
#         var edge_slide := false
#         for i in get_slide_collision_count():
#             var col := get_slide_collision(i)
#             var n := col.get_normal()
#             # Касание боковой грани уступа на самом краю:
#             if absf(n.y) < 0.2 and col.get_depth() < 0.001:
#                 edge_slide = true
#                 break
#         if edge_slide and _fall_speed_before_landing > 10.0 * UNIT:
#             # Отменяем урон от падения и звук приземления:
#             velocity.y = 0.0
#             _fall_speed_before_landing = 0.0
#             # emit_signal("landed", 0.0, true)  # 0 урона, бесшумно
#         else:
#             # Обычное приземление: урон/звук по _fall_speed_before_landing.
#             pass
#         _fall_speed_before_landing = 0.0
#     _was_on_floor = now_on_floor


# ----------------------------------------------------------------------------
#  4) ПОДСАДКИ И РАН-БУСТ (Run Boost) — ПОКА ЗАКОММЕНТИРОВАНО
#     Где это: в _physics_process() ПОСЛЕ move_and_slide(),
#     строка "[RUN BOOST] Здесь проверка подсадок/ран-буста".
#     Суть:
#       - подсадка: игрок запрыгивает на голову/плечи тиммейта и стоит на нём,
#         чтобы занять нестандартную позицию;
#       - ран-буст: двое синхронно бегут, верхний прыгает на нижнего в момент
#         разбега и получает резкое ускорение вперёд/вверх.
# ----------------------------------------------------------------------------
# func _apply_run_boost(delta: float) -> void:
#     for i in get_slide_collision_count():
#         var col := get_slide_collision(i)
#         var other := col.get_collider()
#         if not (other is CharacterBody3D) or other == self:
#             continue
#         if not other.is_in_group("player") and not other.is_in_group("npc"):
#             continue
#         var n := col.get_normal()
#         var other_vel: Vector3 = other.velocity
#         # Стоим/идём по тиммейту как по платформе:
#         if n.y < -0.5:
#             global_position += Vector3(other_vel.x, 0.0, other_vel.z) * delta
#         # Ран-буст: верхний игрок касается нижнего и движется вперёд быстрее него:
#         var wish := Vector2(velocity.x, velocity.z)
#         if wish.length() > _get_weapon_speed_units() * UNIT * 0.8:
#             var boost_dir := (global_position - other.global_position)
#             boost_dir.y = 0.0
#             if boost_dir.length() < 1.2 and boost_dir.length() > 0.01 and n.y < -0.5:
#                 boost_dir = boost_dir.normalized()
#                 velocity.x += boost_dir.x * RUN_BOOST_IMPULSE * UNIT
#                 velocity.z += boost_dir.z * RUN_BOOST_IMPULSE * UNIT
#                 velocity.y = maxf(velocity.y, RUN_BOOST_JUMP * UNIT)
#
# const RUN_BOOST_IMPULSE := 60.0   # добавочный импульс верхнему игроку, ед/с
# const RUN_BOOST_JUMP := 80.0      # добавочный подброс вверх, ед/с
var right_hand = true
var viewmodel_right_x = 0.0
var ak_right_x = 0.0

func _process(delta):
	if Input.is_action_just_pressed("switchhands"):
		right_hand = not right_hand
		if right_hand: 
			gun_position.position.x = viewmodel_right_x
			ak_weapon.position.x = ak_right_x
		else:
			gun_position.position.x = -viewmodel_right_x
			ak_weapon.position.x = -ak_right_x
			
func _on_died():
	queue_free()
