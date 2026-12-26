class_name RenameDialog
extends Node

## Lets the player name a place or an institution, on a sheet like every other.
##
## Naming goes through NamingService rather than being written here: a screen may
## ask for a change, but it does not reach into the simulation to make one.

signal name_applied(subject_id: StringName)

var sheet: Sheet
var _subject_id: StringName = &""
var _is_settlement := false
var _field: LineEdit


func open_for_settlement(settlement_id: StringName, current_name: String) -> void:
	_is_settlement = true
	_open(settlement_id, "地名を改める", current_name)


func open_for_organization(org_id: StringName, current_name: String) -> void:
	_is_settlement = false
	_open(org_id, "名を改める", current_name)


func is_open() -> bool:
	return is_instance_valid(sheet) and sheet.is_in_group(Sheet.GROUP)


func _open(id: StringName, title: String, current_name: String) -> void:
	_subject_id = id
	# High on the screen: the keyboard takes the lower half of it.
	sheet = Sheet.open(get_parent() as Control, title, "これから先の記録は、新しい名で書かれる。")
	_field = WorldShelf.make_field("")
	_field.max_length = SimConfig.MAX_NAME_LENGTH
	_field.text = current_name
	_field.text_submitted.connect(func(_text: String) -> void: _confirm())
	sheet.body.add_child(_field)
	var answers := HBoxContainer.new()
	answers.add_theme_constant_override("separation", 10)
	sheet.body.add_child(answers)
	for entry: Array in [["やめる", false, sheet.close], ["この名にする", true, _confirm]]:
		var button := Button.new()
		button.text = entry[0]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Palette.style_action(button, entry[1])
		button.pressed.connect(entry[2])
		answers.add_child(button)
	_field.grab_focus()
	_field.select_all()


func _confirm() -> void:
	if _subject_id == &"":
		return
	var ok := NamingService.rename_settlement(_subject_id, _field.text) if _is_settlement \
		else NamingService.rename_organization(_subject_id, _field.text)
	if ok:
		name_applied.emit(_subject_id)
	sheet.close()
