class_name Hud
extends CanvasLayer
## Stage 1 debug HUD: map mode buttons, selected province info, FPS.

signal mode_requested(mode: int)

var _info: Label
var _fps: Label
var _status: Label
var _mode_buttons: Array[Button] = []


func _ready() -> void:
	var top := HBoxContainer.new()
	top.position = Vector2(12, 12)
	top.add_theme_constant_override("separation", 6)
	add_child(top)
	var labels := ["정치 지도 [1]", "지형 지도 [2]", "프로빈스 [3]"]
	for i in labels.size():
		var b := Button.new()
		b.text = labels[i]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func(): mode_requested.emit(i))
		top.add_child(b)
		_mode_buttons.append(b)

	_fps = Label.new()
	_place(_fps, Control.PRESET_TOP_RIGHT, -300, 12, -12, 72)
	_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_add_shadow(_fps)
	add_child(_fps)

	var panel := PanelContainer.new()
	_place(panel, Control.PRESET_BOTTOM_LEFT, 12, -220, 372, -48)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(panel)
	_info = Label.new()
	_info.text = "프로빈스를 클릭하세요"
	panel.add_child(_info)

	_status = Label.new()
	_place(_status, Control.PRESET_BOTTOM_WIDE, 12, -34, -12, -10)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.text = "휠: 확대/축소 · 우클릭 드래그/WASD: 이동 · 좌클릭: 선택 · N: 선택 프로빈스 분리(시험) · F3: 성능 측정"
	_add_shadow(_status)
	add_child(_status)


func _place(c: Control, preset: Control.LayoutPreset, l: float, t: float, r: float, b: float) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = l
	c.offset_top = t
	c.offset_right = r
	c.offset_bottom = b


func _add_shadow(l: Label) -> void:
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)


func set_mode(mode: int) -> void:
	for i in _mode_buttons.size():
		_mode_buttons[i].button_pressed = i == mode


func set_fps_text(text: String) -> void:
	_fps.text = text


func set_status(text: String) -> void:
	_status.text = text


func show_province(p: Dictionary, terrain: Dictionary, nation: NationRegistry.Nation) -> void:
	if p.is_empty():
		_info.text = "프로빈스를 클릭하세요"
		return
	var lines := PackedStringArray()
	lines.append("%s  (%s)" % [p["name"], p["name_en"]])
	lines.append("ID %d · 지역: %s" % [p["id"], p["region"]])
	lines.append("소유국: %s" % (nation.name if nation != null else "없음"))
	lines.append("지형: %s" % terrain.get("name", "?"))
	lines.append("면적: %s km²" % _thousands(p["area_km2"]))
	lines.append("해안: %s · 이웃 프로빈스: %d" % ["예" if p["coastal"] else "아니오", p["neighbors"].size()])
	_info.text = "\n".join(lines)


func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out
