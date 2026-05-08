extends Node3D
class_name Interactable

signal hover_started(by: Node)
signal hover_ended(by: Node)
signal interacted(by: Node)

@export var interaction_name: String = "Interact"
@export var enabled: bool = true


func can_interact(_by: Node) -> bool:
	return enabled


func get_interaction_text(_by: Node) -> String:
	if interaction_name.is_empty():
		return "Interact"
	return interaction_name


func on_hover_started(by: Node) -> void:
	hover_started.emit(by)


func on_hover_ended(by: Node) -> void:
	hover_ended.emit(by)


func interact(by: Node) -> void:
	if not can_interact(by):
		return

	interacted.emit(by)
