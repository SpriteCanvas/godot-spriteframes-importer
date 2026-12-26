@tool
extends EditorPlugin

const ImporterDockScript := preload("res://addons/spritecanvas_importer/importer_dock.gd")

var _dock: Control


func _enter_tree() -> void:
	_dock = ImporterDockScript.new()
	add_control_to_dock(DOCK_SLOT_LEFT_UL, _dock)


func _exit_tree() -> void:
	if _dock != null:
		remove_control_from_docks(_dock)
		_dock.queue_free()
		_dock = null
