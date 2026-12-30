class_name HealthComponent
extends Node

@export var max_hp = 100
var current_hp: int 

signal hp_changed(current,maximum)
signal died

func _ready() -> void:
	current_hp = max_hp 

func take_damage(amount):
	if current_hp <= 0:
		return
	current_hp = maxi(current_hp - amount, 0)
	hp_changed.emit(current_hp, max_hp)
	if current_hp == 0:
		died.emit()
