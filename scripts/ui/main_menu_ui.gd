class_name MainMenuUI
extends Control

# ======================================================================
# SIGNALS
# ======================================================================
signal host_pressed(nickname: String, skin: String)
signal join_pressed(nickname: String, skin: String, address: String)
signal quit_pressed

# ======================================================================
# CONSTANTS
# ======================================================================
const SKIN_OPTIONS: Array[String] = ["Blue", "Yellow", "Green", "Red"]
const SKIN_COLORS:  Array[Color]  = [
	Color(0.35, 0.65, 1.00),
	Color(1.00, 0.85, 0.30),
	Color(0.35, 0.85, 0.45),
	Color(1.00, 0.40, 0.35),
]

const C_BG     := Color(0.055, 0.075, 0.130, 0.97)
const C_PANEL  := Color(0.09,  0.11,  0.19,  1.00)
const C_BORDER := Color(0.20,  0.90,  1.00,  0.35)
const C_CYAN   := Color(0.20,  0.90,  1.00,  1.00)
const C_GOLD   := Color(1.00,  0.85,  0.30,  1.00)
const C_WHITE  := Color(1.00,  1.00,  1.00,  1.00)
const C_GREY   := Color(0.55,  0.60,  0.70,  1.00)
const C_BTN_H  := Color(0.18,  0.80,  0.95,  1.00)
const C_BTN_J  := Color(1.00,  0.72,  0.10,  1.00)
const C_ERR    := Color(1.00,  0.35,  0.35,  1.00)

# ======================================================================
# LEGACY REFS (keep .tscn from crashing)
# ======================================================================
@onready var skin_input:     OptionButton  = $MainContainer/MainMenu/Option2/SkinInput
@onready var nick_input:     LineEdit      = $MainContainer/MainMenu/Option1/NickInput
@onready var address_input:  LineEdit      = $MainContainer/MainMenu/Option3/AddressInput
@onready var main_container: VBoxContainer = $MainContainer

# ======================================================================
# NEW UI REFS
# ======================================================================
var _nick_edit:      LineEdit
var _skin_sel:       int = 0
var _skin_btns:      Array[Button] = []
var _code_display:   Label
var _code_copy_btn:  Button
var _host_status:    Label
var _join_code_edit: LineEdit
var _join_error:     Label
var _join_btn:       Button
var _root_panel:     PanelContainer


# ======================================================================
# LIFECYCLE
# ======================================================================
func _ready() -> void:
	if main_container: main_container.hide()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	anchor_right  = 1.0
	anchor_bottom = 1.0
	_build_ui()


func _build_ui() -> void:
	# Full-screen dark background
	var bg := ColorRect.new()
	bg.color = C_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	add_child(bg)

	# Centre panel using CenterContainer so layout engine handles sizing
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.anchor_right  = 1.0
	centre.anchor_bottom = 1.0
	add_child(centre)

	_root_panel = PanelContainer.new()
	_root_panel.custom_minimum_size = Vector2(680, 0)
	_style_panel(_root_panel, C_PANEL, C_BORDER, 2.0, 16.0)
	centre.add_child(_root_panel)

	var margin := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + s, 32)
	_root_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	margin.add_child(vbox)

	# Title
	var title_lbl := _lbl("POLY STICK", 54, C_CYAN, true)
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_constant_override("shadow_offset_x", 3)
	title_lbl.add_theme_constant_override("shadow_offset_y", 3)
	title_lbl.add_theme_color_override("font_shadow_color", Color(0, 0.5, 0.9, 0.7))
	vbox.add_child(title_lbl)

	var tagline := _lbl("1v1 Online Stickman Fighter  -  Knock your opponent off the arena!", 14, C_GREY)
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(tagline)

	_separator(vbox)

	# Player setup row
	var setup_hbox := HBoxContainer.new()
	setup_hbox.add_theme_constant_override("separation", 24)
	vbox.add_child(setup_hbox)

	# Nickname column
	var nick_col := _vbox_col()
	nick_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	setup_hbox.add_child(nick_col)
	nick_col.add_child(_lbl("Nickname", 13, C_GREY))
	_nick_edit = LineEdit.new()
	_nick_edit.placeholder_text = "Enter your name..."
	_nick_edit.max_length = 20
	_nick_edit.custom_minimum_size = Vector2(0, 42)
	_style_lineedit(_nick_edit)
	nick_col.add_child(_nick_edit)

	# Color column
	var color_col := _vbox_col()
	setup_hbox.add_child(color_col)
	color_col.add_child(_lbl("Color", 13, C_GREY))
	var color_hbox := HBoxContainer.new()
	color_hbox.add_theme_constant_override("separation", 6)
	color_col.add_child(color_hbox)
	for i in SKIN_OPTIONS.size():
		var btn := Button.new()
		btn.text = SKIN_OPTIONS[i]
		btn.custom_minimum_size = Vector2(72, 42)
		btn.add_theme_color_override("font_color", SKIN_COLORS[i])
		btn.add_theme_color_override("font_hover_color", SKIN_COLORS[i].lightened(0.3))
		_style_btn_flat(btn)
		btn.pressed.connect(_on_skin_selected.bind(i))
		color_hbox.add_child(btn)
		_skin_btns.append(btn)
	_on_skin_selected(0)

	_separator(vbox)

	# HOST / JOIN columns
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	vbox.add_child(cols)

	# HOST card
	var host_panel := _card_panel()
	host_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(host_panel)
	var host_vb := _card_vbox(host_panel)

	host_vb.add_child(_lbl("HOST GAME", 18, C_CYAN, true))
	host_vb.add_child(_lbl("Start a match and share\nyour room code.", 12, C_GREY))
	_add_space(host_vb, 6)

	var host_btn := _action_btn("HOST", C_BTN_H)
	host_btn.pressed.connect(_on_host_btn_pressed)
	host_vb.add_child(host_btn)

	_host_status = _lbl("", 12, C_GREY)
	_host_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host_vb.add_child(_host_status)

	_code_display = _lbl("", 32, C_GOLD, true)
	_code_display.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code_display.visible = false
	host_vb.add_child(_code_display)

	_code_copy_btn = _action_btn("Copy Code", C_GOLD)
	_code_copy_btn.custom_minimum_size = Vector2(0, 36)
	_code_copy_btn.visible = false
	_code_copy_btn.pressed.connect(_on_copy_code)
	host_vb.add_child(_code_copy_btn)

	var net_note := _lbl("Note: For cross-network play, forward port 8080 UDP on your router.", 10, Color(0.9, 0.8, 0.4))
	net_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host_vb.add_child(net_note)

	# JOIN card
	var join_panel := _card_panel()
	join_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(join_panel)
	var join_vb := _card_vbox(join_panel)

	join_vb.add_child(_lbl("JOIN GAME", 18, C_BTN_J, true))
	join_vb.add_child(_lbl("Enter the 6-letter room code\nyour friend shared.", 12, C_GREY))
	_add_space(join_vb, 6)

	join_vb.add_child(_lbl("Room Code", 13, C_GREY))
	_join_code_edit = LineEdit.new()
	_join_code_edit.placeholder_text = "e.g. AB3CD5E"
	_join_code_edit.max_length = 7
	_join_code_edit.custom_minimum_size = Vector2(0, 54)
	_join_code_edit.add_theme_font_size_override("font_size", 28)
	_join_code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_lineedit(_join_code_edit, C_BTN_J)
	_join_code_edit.text_submitted.connect(func(_t: String): _on_join_btn_pressed())
	join_vb.add_child(_join_code_edit)

	_join_btn = _action_btn("JOIN", C_BTN_J)
	_join_btn.pressed.connect(_on_join_btn_pressed)
	join_vb.add_child(_join_btn)

	_join_error = _lbl("", 12, C_ERR)
	_join_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_join_error.visible = false
	join_vb.add_child(_join_error)

	var ip_note := _lbl("Case-sensitive! Type exactly as shown.\nOr type IP directly: 192.168.x.x", 10, C_GREY)
	ip_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	join_vb.add_child(ip_note)

	# Controls bar
	_separator(vbox)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	vbox.add_child(bottom)

	var ctrl_lbl := _lbl(
		"WASD: Move   Space: Jump   LClick: Attack   Q: Special   S(hold): Shield   ESC: Cursor",
		11, C_GREY)
	ctrl_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bottom.add_child(ctrl_lbl)

	var quit_btn := Button.new()
	quit_btn.text = "Quit"
	quit_btn.custom_minimum_size = Vector2(72, 34)
	_style_btn_flat(quit_btn, C_ERR)
	quit_btn.pressed.connect(func(): quit_pressed.emit())
	bottom.add_child(quit_btn)


# ======================================================================
# BUTTON HANDLERS
# ======================================================================
func _on_skin_selected(idx: int) -> void:
	_skin_sel = idx
	for i in _skin_btns.size():
		var b := _skin_btns[i]
		if i == idx:
			b.modulate = Color.WHITE
			_style_btn_active(b, SKIN_COLORS[idx])
		else:
			b.modulate = Color(0.7, 0.7, 0.7)
			_style_btn_flat(b)


func _on_host_btn_pressed() -> void:
	var nick := _get_nick()
	_host_status.text = "Getting room code..."
	_code_display.visible = false
	_code_copy_btn.visible = false
	_host_status.modulate = Color.WHITE
	host_pressed.emit(nick, _get_skin())
	_host_status.text = "Hosting! Fetching public IP..."
	Network.fetch_public_ip(func(ip: String) -> void:
		if ip.is_empty(): return
		var code := Network.generate_room_code(ip)
		_show_room_code(code, ip)
	)


func _on_join_btn_pressed() -> void:
	# Do NOT uppercase — room codes are case-sensitive (base64 encoding)
	var code := _join_code_edit.text.strip_edges()
	if code.length() < 4:
		_set_join_error("Enter a valid room code (6 chars) or IP address.")
		return
	_join_error.visible = false
	_join_btn.text = "Connecting..."
	_join_btn.disabled = true
	join_pressed.emit(_get_nick(), _get_skin(), code)
	await get_tree().create_timer(5.0).timeout
	if is_instance_valid(_join_btn):
		_join_btn.text = "JOIN"
		_join_btn.disabled = false


func _on_copy_code() -> void:
	if not _code_display.text.is_empty():
		DisplayServer.clipboard_set(_code_display.text)
		_code_copy_btn.text = "Copied!"
		await get_tree().create_timer(1.5).timeout
		if is_instance_valid(_code_copy_btn):
			_code_copy_btn.text = "Copy Code"


func _show_room_code(code: String, ip: String) -> void:
	_host_status.text = "Hosting on %s\nShare this code:" % ip
	_code_display.text = code
	_code_display.visible = true
	_code_copy_btn.visible = true


# ======================================================================
# PUBLIC API
# ======================================================================
func show_menu() -> void:
	show()
	_reset_state()


func hide_menu() -> void:
	hide()


func is_menu_visible() -> bool:
	return visible


func get_skin() -> String:
	return SKIN_OPTIONS[_skin_sel].to_lower()


func show_join_error(msg: String) -> void:
	_set_join_error(msg)
	if is_instance_valid(_join_btn):
		_join_btn.text = "JOIN"
		_join_btn.disabled = false


# ======================================================================
# INTERNAL HELPERS
# ======================================================================
func _get_nick() -> String:
	var n := _nick_edit.text.strip_edges() if _nick_edit else ""
	return n if not n.is_empty() else "Player"


func _get_skin() -> String:
	return SKIN_OPTIONS[_skin_sel].to_lower()


func _set_join_error(msg: String) -> void:
	if _join_error:
		_join_error.text = msg
		_join_error.visible = not msg.is_empty()
	if _join_btn:
		_join_btn.text = "JOIN"
		_join_btn.disabled = false


func _reset_state() -> void:
	if _code_display:   _code_display.visible  = false
	if _code_copy_btn:  _code_copy_btn.visible = false
	if _host_status:    _host_status.text      = ""
	if _join_error:     _join_error.visible    = false
	if _join_btn:
		_join_btn.text     = "JOIN"
		_join_btn.disabled = false


# ======================================================================
# STYLE / WIDGET FACTORIES
# ======================================================================
func _lbl(text: String, font_sz: int, color: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_sz)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_color_override("font_shadow_color", color.darkened(0.6))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 1)
	return l


func _action_btn(text: String, color: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 44)
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_color_override("font_color",         Color.WHITE)
	b.add_theme_color_override("font_hover_color",   Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	var ns := StyleBoxFlat.new()
	ns.bg_color = color
	ns.set_corner_radius_all(10)
	ns.set_border_width_all(0)
	var hs := ns.duplicate() as StyleBoxFlat
	hs.bg_color = color.lightened(0.2)
	var ps := ns.duplicate() as StyleBoxFlat
	ps.bg_color = color.darkened(0.2)
	b.add_theme_stylebox_override("normal",   ns)
	b.add_theme_stylebox_override("hover",    hs)
	b.add_theme_stylebox_override("pressed",  ps)
	b.add_theme_stylebox_override("disabled", _flat_sb(Color(0.3, 0.3, 0.3), 10))
	return b


func _style_btn_flat(btn: Button, color: Color = C_BORDER) -> void:
	var ns := StyleBoxFlat.new()
	ns.bg_color = Color(color.r, color.g, color.b, 0.12)
	ns.set_corner_radius_all(8)
	ns.set_border_width_all(1)
	ns.border_color = Color(color.r, color.g, color.b, 0.4)
	var hs := ns.duplicate() as StyleBoxFlat
	hs.bg_color = Color(color.r, color.g, color.b, 0.25)
	btn.add_theme_stylebox_override("normal",  ns)
	btn.add_theme_stylebox_override("hover",   hs)
	btn.add_theme_stylebox_override("pressed", _flat_sb(color.darkened(0.3), 8))


func _style_btn_active(btn: Button, color: Color) -> void:
	var ns := StyleBoxFlat.new()
	ns.bg_color = Color(color.r, color.g, color.b, 0.28)
	ns.set_corner_radius_all(8)
	ns.set_border_width_all(2)
	ns.border_color = color
	btn.add_theme_stylebox_override("normal",  ns)
	btn.add_theme_stylebox_override("hover",   ns)
	btn.add_theme_stylebox_override("pressed", ns)


func _style_lineedit(le: LineEdit, accent: Color = C_CYAN) -> void:
	var ns := StyleBoxFlat.new()
	ns.bg_color = Color(0.07, 0.09, 0.15)
	ns.set_corner_radius_all(8)
	ns.set_border_width_all(1)
	ns.border_color = Color(accent.r, accent.g, accent.b, 0.4)
	ns.set_content_margin_all(10)
	var fs := ns.duplicate() as StyleBoxFlat
	fs.border_color = accent
	fs.set_border_width_all(2)
	le.add_theme_stylebox_override("normal", ns)
	le.add_theme_stylebox_override("focus",  fs)
	le.add_theme_color_override("font_color",             Color.WHITE)
	le.add_theme_color_override("font_placeholder_color", C_GREY)
	le.add_theme_color_override("caret_color",            accent)
	le.add_theme_color_override("selection_color", Color(accent.r, accent.g, accent.b, 0.35))
	le.add_theme_font_size_override("font_size", 15)


func _style_panel(pc: PanelContainer, bg: Color, border: Color,
		border_w: float, radius: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(int(radius))
	sb.set_border_width_all(int(border_w))
	sb.border_color = border
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size  = 8
	pc.add_theme_stylebox_override("panel", sb)


func _card_panel() -> PanelContainer:
	var pc := PanelContainer.new()
	_style_panel(pc, Color(0.07, 0.09, 0.16), C_BORDER, 1.0, 12.0)
	return pc


func _card_vbox(parent: PanelContainer) -> VBoxContainer:
	var margin := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + s, 18)
	parent.add_child(margin)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	margin.add_child(vb)
	return vb


func _vbox_col() -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	return vb


func _separator(parent: Control) -> void:
	var sep := HSeparator.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_BORDER
	sb.set_content_margin_all(0)
	sep.add_theme_stylebox_override("separator", sb)
	parent.add_child(sep)


func _add_space(parent: Control, px: int) -> void:
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, px)
	parent.add_child(sp)


func _flat_sb(color: Color, radius: float) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(int(radius))
	return s
