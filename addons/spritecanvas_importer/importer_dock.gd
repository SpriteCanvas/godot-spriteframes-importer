@tool
extends VBoxContainer

const AtlasParser := preload("res://addons/spritecanvas_importer/atlas_parser.gd")
const TresWriter := preload("res://addons/spritecanvas_importer/tres_writer.gd")

var _json_edit: LineEdit
var _png_edit: LineEdit
var _out_edit: LineEdit
var _anim_name_edit: LineEdit
var _loop_check: CheckBox
var _pixel_art_check: CheckBox
var _write_tscn_check: CheckBox
var _overwrite_check: CheckBox
var _import_btn: Button
var _status_label: RichTextLabel
var _file_dialog: EditorFileDialog
var _active_target: LineEdit
var _last_auto_out_path: String = ""


func _ready() -> void:
	name = "SpriteFrames Importer"
	custom_minimum_size = Vector2(260, 0)
	_build_ui()


func _build_ui() -> void:
	var title := Label.new()
	title.text = "SpriteCanvas SpriteFrames Importer"
	add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Phaser 3 Hash / TP & Aseprite Array / SpriteCanvas JSON"
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(subtitle)

	add_child(HSeparator.new())

	_json_edit = _add_file_row("JSON Atlas:", "res://path/to/atlas.json", PackedStringArray(["*.json ; JSON Atlas"]))
	_json_edit.text_changed.connect(_on_json_path_changed)

	_png_edit = _add_file_row("PNG Sheet (optional):", "Auto-detected from JSON", PackedStringArray(["*.png ; PNG Sprite Sheet"]))
	_out_edit = _add_file_row("Output .tres:", "res://path/to/output.tres", PackedStringArray(["*.tres ; SpriteFrames Resource"]), true)

	var anim_label := Label.new()
	anim_label.text = "Default Animation Name (optional):"
	add_child(anim_label)
	_anim_name_edit = LineEdit.new()
	_anim_name_edit.placeholder_text = "Derived from JSON or filename"
	add_child(_anim_name_edit)

	_loop_check = CheckBox.new()
	_loop_check.text = "Loop animations"
	_loop_check.button_pressed = true
	add_child(_loop_check)

	_pixel_art_check = CheckBox.new()
	_pixel_art_check.text = "Pixel-art preset (TEXTURE_FILTER_NEAREST)"
	_pixel_art_check.button_pressed = true
	add_child(_pixel_art_check)

	_write_tscn_check = CheckBox.new()
	_write_tscn_check.text = "Also write AnimatedSprite2D .tscn (foot-pivot)"
	_write_tscn_check.button_pressed = true
	add_child(_write_tscn_check)

	_overwrite_check = CheckBox.new()
	_overwrite_check.text = "Overwrite existing .tres / .tscn files"
	_overwrite_check.button_pressed = false
	add_child(_overwrite_check)

	_import_btn = Button.new()
	_import_btn.text = "Import to SpriteFrames (.tres)"
	_import_btn.pressed.connect(_on_import_pressed)
	add_child(_import_btn)

	_status_label = RichTextLabel.new()
	_status_label.fit_content = true
	_status_label.custom_minimum_size = Vector2(0, 72)
	_status_label.add_text("Ready. Select a JSON atlas to import.")
	add_child(_status_label)

	_file_dialog = EditorFileDialog.new()
	_file_dialog.access = EditorFileDialog.ACCESS_RESOURCES
	_file_dialog.file_selected.connect(_on_file_selected)
	add_child(_file_dialog)


func _add_file_row(label_text: String, placeholder: String, filters: PackedStringArray, is_save: bool = false) -> LineEdit:
	var lbl := Label.new()
	lbl.text = label_text
	add_child(lbl)

	var row := HBoxContainer.new()
	add_child(row)

	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(edit)

	var browse := Button.new()
	browse.text = "..."
	browse.pressed.connect(_open_dialog.bind(edit, filters, is_save))
	row.add_child(browse)

	return edit


func _open_dialog(target: LineEdit, filters: PackedStringArray, is_save: bool) -> void:
	_active_target = target
	_file_dialog.filters = filters
	_file_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE if is_save else EditorFileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.popup_centered_ratio(0.6)


func _on_file_selected(path: String) -> void:
	if _active_target != null:
		_active_target.text = path
		if _active_target == _json_edit:
			_on_json_path_changed(path)


func _on_json_path_changed(new_path: String) -> void:
	var trimmed: String = new_path.strip_edges()
	var current_out: String = _out_edit.text.strip_edges()
	if not trimmed.is_empty() and (current_out.is_empty() or current_out == _last_auto_out_path):
		var derived: String = trimmed.get_basename() + ".tres"
		_out_edit.text = derived
		_last_auto_out_path = derived


func _on_import_pressed() -> void:
	var json_path: String = _json_edit.text.strip_edges()
	var png_path: String = _png_edit.text.strip_edges()
	var out_path: String = _out_edit.text.strip_edges()
	if out_path.is_empty() and not json_path.is_empty():
		out_path = json_path.get_basename() + ".tres"
		_out_edit.text = out_path

	if out_path.is_empty():
		_set_error("Output .tres path is required.")
		return

	var loop_mode: int = 1 if _loop_check.button_pressed else 0
	var parsed: Dictionary = AtlasParser.parse_file(json_path, png_path, _anim_name_edit.text, loop_mode)
	if not parsed.get("ok", false):
		_set_error(str(parsed.get("error", "Unknown parse error.")))
		return

	var allow_overwrite: bool = _overwrite_check.button_pressed
	var tscn_path: String = out_path.get_basename() + ".tscn"
	if not allow_overwrite:
		if FileAccess.file_exists(out_path):
			_set_error("Output file already exists: %s. Enable 'Overwrite existing .tres / .tscn files' or choose another path." % out_path)
			return
		if _write_tscn_check.button_pressed and FileAccess.file_exists(tscn_path):
			_set_error("Companion scene already exists: %s. Enable 'Overwrite existing .tres / .tscn files' or uncheck .tscn export." % tscn_path)
			return

	var resolved_png: String = str(parsed.get("png_path", ""))
	var tres_content: String = TresWriter.build_sprite_frames_tres(parsed, resolved_png)
	var write_res: Dictionary = TresWriter.write_text_file(out_path, tres_content, allow_overwrite)
	if not write_res.get("ok", false):
		_set_error(str(write_res.get("error", "Failed to write .tres file.")))
		return

	var summary_parts: PackedStringArray = PackedStringArray()
	var anims: Array = parsed.get("animations", [])
	var total_frames: int = 0
	for anim_v: Variant in anims:
		var anim: Dictionary = anim_v
		total_frames += (anim.get("frames", []) as Array).size()

	var offset: Vector2 = parsed.get("offset", Vector2.ZERO)
	summary_parts.append("Imported %d animation(s), %d frame(s) [%s]" % [anims.size(), total_frames, str(parsed.get("schema", ""))])
	summary_parts.append("Saved: %s" % out_path)
	summary_parts.append("Foot-pivot offset: Vector2(%s, %s)" % [str(offset.x), str(offset.y)])

	if _write_tscn_check.button_pressed:
		var tscn_content: String = TresWriter.build_animated_sprite_tscn(out_path, parsed, _pixel_art_check.button_pressed)
		var tscn_res: Dictionary = TresWriter.write_text_file(tscn_path, tscn_content, allow_overwrite)
		if not tscn_res.get("ok", false):
			_set_error(str(tscn_res.get("error", "Failed to write .tscn file.")))
			return
		summary_parts.append("Scene: %s" % tscn_path)

	if Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().scan()

	_status_label.clear()
	_status_label.add_text("\n".join(summary_parts))


func _set_error(message: String) -> void:
	_status_label.clear()
	_status_label.push_color(Color.INDIAN_RED)
	_status_label.add_text("Error: ")
	_status_label.pop()
	_status_label.add_text(message)
