extends Node3D

# ======================================================================
# MATCH SYSTEM CONSTANTS
# ======================================================================
enum MatchState { WAITING, COUNTDOWN, FIGHTING, ROUND_OVER, MATCH_OVER }

const ROUNDS_TO_WIN  := 4
const TOTAL_ROUNDS   := 7
const COUNTDOWN_SECS := 3
const ROUND_END_PAUSE := 2.8
const RESPAWN_PAUSE   := 1.2

# ======================================================================
# CHAT / NICKNAME LIMITS
# ======================================================================
const MAX_CHAT_MESSAGE_LENGTH := 160
const MIN_NICKNAME_HEIGHT := 2.0
const MAX_NICKNAME_HEIGHT := 8.0

# ======================================================================
# MAP ROTATION
# ======================================================================
const MAP_SCENES: Array[String] = [
	"res://scenes/level/map_sky_arena.tscn",
	"res://scenes/level/map_sky_railway.tscn",
	"res://scenes/level/map_shattered_fortress.tscn",
]

# Shuffled order built at match start (server only), synced to client
var _map_order: Array[int]  = []
var _current_map_index: int = 0   # index into _map_order

# ======================================================================
# EXPORTS
# ======================================================================
@export var player_scene: PackedScene

# ======================================================================
# MATCH STATE  (server-authoritative)
# ======================================================================
var _match_state: MatchState = MatchState.WAITING
var _scores: Dictionary      = {}
var _current_round: int      = 0
var _player_ids: Array       = []

# ======================================================================
# UI STATE
# ======================================================================
var chat_visible := false
var inventory_visible := false
var player_list_visible := false
var _player_nickname_heights: Dictionary = {}
var _nickname_heights_requested := false
var _nickname_height_requesters: Dictionary = {}

# Match HUD nodes (created dynamically)
var _match_overlay: CanvasLayer
var _round_info_label: Label
var _countdown_label: Label
var _result_label: Label
var _room_code_label: Label

# ======================================================================
# NODE REFS
# ======================================================================
@onready var players_container: Node3D   = $PlayersContainer
@onready var main_menu: MainMenuUI       = $MainMenuUI
@onready var multiplayer_chat: MultiplayerChatUI = $MultiplayerChatUI
@onready var inventory_ui: InventoryUI   = $InventoryUI
@onready var player_list_ui: PlayerListUI = $PlayerListUI


# ======================================================================
# READY
# ======================================================================
func _ready() -> void:
	_create_match_hud()
	_resolve_local_ip()

	if DisplayServer.get_name() == "headless":
		Network.start_host("", "")

	main_menu.show_menu()
	multiplayer_chat.set_process_input(true)

	main_menu.host_pressed.connect(_on_host_pressed)
	main_menu.join_pressed.connect(_on_join_pressed)
	main_menu.quit_pressed.connect(_on_quit_pressed)

	if inventory_ui:
		inventory_ui.inventory_closed.connect(_on_inventory_closed)
	if multiplayer_chat:
		multiplayer_chat.message_sent.connect(_on_chat_message_sent)

	Network.server_disconnected.connect(_on_server_disconnected)
	Network.player_connected.connect(_on_player_connected)
	multiplayer.peer_disconnected.connect(_remove_player)

	players_container.child_entered_tree.connect(_on_spawned_player_entered)

	_update_mouse_mode()


func _on_spawned_player_entered(node: Node) -> void:
	var player := node as StickmanPlayer
	if not player: return
	if multiplayer.is_server():
		if not player.player_died.is_connected(_on_player_died):
			player.player_died.connect(_on_player_died)


# ======================================================================
# MATCH HUD  (created programmatically)
# ======================================================================
func _create_match_hud() -> void:
	_match_overlay = CanvasLayer.new()
	_match_overlay.name  = "MatchHUD"
	_match_overlay.layer = 10
	add_child(_match_overlay)

	_round_info_label = Label.new()
	_round_info_label.name = "RoundInfo"
	_round_info_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_round_info_label.offset_top    = 12.0
	_round_info_label.offset_bottom = 56.0
	_round_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_round_info_label.add_theme_font_size_override("font_size", 24)
	_round_info_label.add_theme_color_override("font_color",        Color.WHITE)
	_round_info_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_round_info_label.add_theme_constant_override("shadow_offset_x", 2)
	_round_info_label.add_theme_constant_override("shadow_offset_y", 2)
	_round_info_label.text    = ""
	_round_info_label.visible = false
	_match_overlay.add_child(_round_info_label)

	_countdown_label = Label.new()
	_countdown_label.name = "Countdown"
	_countdown_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_label.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	_countdown_label.add_theme_font_size_override("font_size", 112)
	_countdown_label.add_theme_color_override("font_color",        Color.WHITE)
	_countdown_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_countdown_label.add_theme_constant_override("shadow_offset_x", 4)
	_countdown_label.add_theme_constant_override("shadow_offset_y", 4)
	_countdown_label.text    = ""
	_countdown_label.visible = false
	_match_overlay.add_child(_countdown_label)

	_result_label = Label.new()
	_result_label.name = "Result"
	_result_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_label.offset_top    = 100.0
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_label.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	_result_label.add_theme_font_size_override("font_size", 52)
	_result_label.add_theme_color_override("font_color",        Color(1.0, 0.85, 0.2))
	_result_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_result_label.add_theme_constant_override("shadow_offset_x", 3)
	_result_label.add_theme_constant_override("shadow_offset_y", 3)
	_result_label.text    = ""
	_result_label.visible = false
	_match_overlay.add_child(_result_label)

	_room_code_label = Label.new()
	_room_code_label.name = "RoomCode"
	_room_code_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_room_code_label.offset_left   = -310.0
	_room_code_label.offset_top    = 12.0
	_room_code_label.offset_bottom = 70.0
	_room_code_label.offset_right  = -12.0
	_room_code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_room_code_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_room_code_label.add_theme_font_size_override("font_size", 18)
	_room_code_label.add_theme_color_override("font_color",        Color(0.7, 1.0, 0.7))
	_room_code_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_room_code_label.add_theme_constant_override("shadow_offset_x", 2)
	_room_code_label.add_theme_constant_override("shadow_offset_y", 2)
	_room_code_label.text    = ""
	_room_code_label.visible = false
	_match_overlay.add_child(_room_code_label)


# ======================================================================
# PROCESS
# ======================================================================
func _process(_delta: float) -> void:
	var can_list := (
		not main_menu.is_menu_visible()
		and multiplayer.has_multiplayer_peer()
	)
	if Input.is_key_pressed(KEY_TAB) and can_list:
		if not player_list_visible: _show_player_list()
	elif player_list_visible:
		_hide_player_list()


# ======================================================================
# HOST / JOIN HANDLERS
# ======================================================================
func _on_host_pressed(nickname: String, skin: String) -> void:
	var error := Network.start_host(nickname, skin)
	if error:
		push_warning("Host failed: " + str(error))
		main_menu.show_menu()
		_update_mouse_mode()
		return
	main_menu.hide_menu()
	_update_mouse_mode()

	# Show LAN room code immediately in HUD
	var lan_code := Network.get_room_code()
	if not lan_code.is_empty():
		_room_code_label.text    = "Code: " + lan_code
		_room_code_label.visible = true

	# When public IP resolves, show that code too
	Network.fetch_public_ip(func(ip: String) -> void:
		if ip.is_empty():
			return
		var pub_code := Network.generate_room_code(ip)
		if is_instance_valid(_room_code_label):
			if lan_code == pub_code:
				_room_code_label.text = "Code: " + pub_code
			else:
				_room_code_label.text = "Online: " + pub_code + "\nLAN: " + lan_code
	)


func _on_join_pressed(nickname: String, skin: String, address: String) -> void:
	var clean := address.strip_edges()
	var error: int
	# Looks like a room code (alphanumeric, no dots, 4-8 chars)
	var is_code := clean.length() >= 6 and clean.length() <= 8 and not clean.contains(".")
	if is_code:
		var decoded := Network.decode_room_code(clean)
		print("[Level] Code '%s' -> IP '%s'" % [clean, decoded])
		if decoded.is_empty() or decoded == "0.0.0.0":
			# Couldn't decode — show error
			main_menu.show_menu()
			if main_menu.has_method("show_join_error"):
				main_menu.show_join_error("Invalid room code. Ask the host to share again.")
			_update_mouse_mode()
			return
		error = Network.join_game(nickname, skin, decoded)
	else:
		# Raw IP address
		error = Network.join_game(nickname, skin, clean)

	if error:
		push_warning("Join failed: " + str(error))
		main_menu.show_menu()
		if main_menu.has_method("show_join_error"):
			main_menu.show_join_error("Could not connect to host.\nMake sure the host has started the game and port 8080 UDP is open.\n(Error %d)" % error)
		_update_mouse_mode()
		return
	main_menu.hide_menu()
	_update_mouse_mode()


func _on_quit_pressed() -> void:
	Network.leave_game()
	get_tree().quit()


# ======================================================================
# MAP ROTATION
# ======================================================================

## Build a shuffled random order of all map indices, then cycle through it.
## Called once at match start on the server.
func _build_map_order() -> void:
	_map_order.clear()
	for i in MAP_SCENES.size():
		_map_order.append(i)
	# Fisher-Yates shuffle
	for i in range(_map_order.size() - 1, 0, -1):
		var j := randi() % (i + 1)
		var tmp: int = _map_order[i]
		_map_order[i] = _map_order[j]
		_map_order[j] = tmp
	_current_map_index = 0


## Returns the map index for the current round (wraps after all maps shown).
func _next_map_idx() -> int:
	if _map_order.is_empty():
		_build_map_order()
	var idx: int = _map_order[_current_map_index % _map_order.size()]
	_current_map_index += 1
	return idx


## Swap the arena to a new map. Server calls this, broadcasts scene path to clients.
func _load_map(map_idx: int) -> void:
	var env := get_node_or_null("Environment")
	if not env:
		return

	# Remove old arena and wait for it to actually be freed
	var old := get_node_or_null("Environment/Arena")
	if is_instance_valid(old):
		old.get_parent().remove_child(old)   # remove immediately (not deferred)
		old.queue_free()                      # free memory next frame

	# Load + instantiate synchronously
	var path: String = MAP_SCENES[map_idx]
	var packed := load(path) as PackedScene
	if not packed:
		push_error("Failed to load map: " + path)
		return
	var arena := packed.instantiate()
	arena.name = "Arena"
	# Add directly — old is already detached from the tree
	env.add_child(arena)


@rpc("any_peer", "call_local", "reliable")
func sync_load_map(map_idx: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	_load_map(map_idx)


# ======================================================================
# PLAYER SPAWNING
# ======================================================================
func _on_player_connected(peer_id: int, player_info: Dictionary) -> void:
	var player := _add_player(peer_id, player_info)
	if multiplayer.is_server() and player:
		player.call_deferred("_sync_inventory_to_owner")
	if multiplayer.is_server():
		if peer_id != 1:
			call_deferred("_sync_nickname_heights_to_peer", peer_id)
	elif not _nickname_heights_requested:
		_nickname_heights_requested = true
		call_deferred("_request_nickname_heights")
	_refresh_player_list()

	if multiplayer.is_server():
		call_deferred("_try_start_match")


func _add_player(id: int, player_info: Dictionary) -> StickmanPlayer:
	if DisplayServer.get_name() == "headless" and id == 1:
		return null
	if players_container.has_node(str(id)):
		return players_container.get_node(str(id)) as StickmanPlayer

	var player: StickmanPlayer = player_scene.instantiate()
	player.name     = str(id)
	player.position = get_spawn_point(id)
	# MultiplayerSpawner replicates this add_child to all connected peers automatically
	players_container.add_child(player, true)

	# Apply nick + skin after _ready() has run (deferred)
	var nick := Network.sanitize_nickname(str(player_info.get("nick", "")), "Player_" + str(id))
	var skin := Network.sanitize_skin_value(player_info.get("skin", 0))
	call_deferred("_init_player_appearance", player, nick, skin)

	_apply_player_nickname_height(id)
	return player


func _init_player_appearance(player: StickmanPlayer, nick: String, skin: int) -> void:
	if not is_instance_valid(player): return
	if player.nickname:
		player.nickname.text = nick
	player.set_player_skin(skin)
	# Broadcast nick+skin to all clients so they see it on the replicated node
	if multiplayer.is_server():
		sync_player_appearance.rpc(str(player.name).to_int(), nick, skin)


@rpc("authority", "call_local", "reliable")
func sync_player_appearance(id: int, nick: String, skin: int) -> void:
	await get_tree().process_frame  # ensure node is ready on client
	var p := players_container.get_node_or_null(str(id)) as StickmanPlayer
	if not p: return
	if p.nickname:
		p.nickname.text = nick
	p.set_player_skin(skin)


func get_spawn_point(id: int) -> Vector3:
	var arena := get_node_or_null("Environment/Arena")
	if arena:
		var marker_name := "Spawn_Player_1" if id == 1 else "Spawn_Player_2"
		var marker := arena.find_child(marker_name, true, false)
		if marker and marker is Node3D:
			return (marker as Node3D).global_position + Vector3(0, 0.5, 0)
	# Fallback: safe height above flat floor at Y=0
	return Vector3(-8.0 if id == 1 else 8.0, 2.0, 0.0)


func _remove_player(id: int) -> void:
	_player_nickname_heights.erase(id)
	if players_container.has_node(str(id)):
		players_container.get_node(str(id)).queue_free()
	call_deferred("_refresh_player_list")

	if multiplayer.is_server() and _match_state != MatchState.WAITING:
		_reset_match()
		sync_match_hud.rpc("", "", false)


func _on_server_disconnected() -> void:
	_reset_match()
	_reset_session_ui()


# ======================================================================
# MATCH SYSTEM  (server-authoritative)
# ======================================================================
func _try_start_match() -> void:
	if not multiplayer.is_server(): return
	if _match_state != MatchState.WAITING: return
	if players_container.get_child_count() < 2: return

	_player_ids.clear()
	for child in players_container.get_children():
		_player_ids.append(str(child.name).to_int())
	if _player_ids.size() < 2: return

	for pid in _player_ids:
		_scores[pid] = 0

	_current_round = 0
	_build_map_order()

	# Short delay so all player _ready() calls and weapon assignments complete
	await get_tree().create_timer(0.5).timeout
	if not is_inside_tree(): return
	if players_container.get_child_count() < 2: return  # player left during wait
	_start_round()


func _start_round() -> void:
	if not multiplayer.is_server(): return
	_match_state  = MatchState.COUNTDOWN
	_current_round += 1

	# Pick and broadcast the next map
	var map_idx := _next_map_idx()
	sync_load_map.rpc(map_idx)
	# Wait for map to load (ShatteredFortress is ~930KB, give it enough time)
	await get_tree().create_timer(0.6).timeout
	if not is_inside_tree(): return

	for pid in _player_ids:
		var p := _get_player(int(pid))
		if p:
			p.respawn(get_spawn_point(int(pid)))
			p.freeze(true)

	var score_str := _build_score_string()
	sync_match_hud.rpc(score_str, "", true)

	# Countdown 3 - 2 - 1 - FIGHT
	for n: int in range(COUNTDOWN_SECS, 0, -1):
		sync_countdown_text.rpc(str(n), Color.WHITE)
		sync_beep.rpc(false)
		await get_tree().create_timer(1.0).timeout
		if not is_inside_tree(): return

	sync_countdown_text.rpc("FIGHT!", Color(0.3, 1.0, 0.4))
	sync_beep.rpc(true)
	await get_tree().create_timer(0.6).timeout
	if not is_inside_tree(): return

	_match_state = MatchState.FIGHTING
	for pid in _player_ids:
		var p := _get_player(int(pid))
		if p: p.freeze(false)

	sync_countdown_text.rpc("", Color.WHITE)


func _on_player_died(dead_player_id: int) -> void:
	if not multiplayer.is_server(): return
	if _match_state != MatchState.FIGHTING: return

	_match_state = MatchState.ROUND_OVER

	var winner_id := -1
	for pid in _player_ids:
		if int(pid) != dead_player_id:
			winner_id = int(pid)
			break
	if winner_id == -1:
		return

	_scores[winner_id] = int(_scores.get(winner_id, 0)) + 1

	var w_nick  := _get_nick(winner_id)
	var score_s := _build_score_string()

	for pid in _player_ids:
		var p := _get_player(int(pid))
		if p: p.freeze(true)

	if int(_scores.get(winner_id, 0)) >= ROUNDS_TO_WIN or _current_round >= TOTAL_ROUNDS:
		# MATCH OVER
		_match_state = MatchState.MATCH_OVER
		var result_line := w_nick + " wins the match!  " + score_s
		sync_match_over_display.rpc(score_s, result_line)
		sync_play_audio.rpc("match_win")

		await get_tree().create_timer(5.0).timeout
		if not is_inside_tree(): return
		_reset_match()
		_do_server_reset_session()
	else:
		# ROUND OVER - continue
		var round_line := "Round %d -> %s wins!" % [_current_round, w_nick]
		sync_round_result.rpc(score_s, round_line)
		sync_play_audio.rpc("round_win")

		await get_tree().create_timer(ROUND_END_PAUSE).timeout
		if not is_inside_tree(): return
		_start_round()


func _reset_match() -> void:
	_match_state  = MatchState.WAITING
	_scores.clear()
	_current_round = 0
	_player_ids.clear()
	_map_order.clear()
	_current_map_index = 0


# ======================================================================
# MATCH HUD RPCs  (server -> all clients)
# ======================================================================
@rpc("any_peer", "call_local", "reliable")
func sync_match_hud(score_text: String, _unused: String, visible_flag: bool) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	if _round_info_label:
		_round_info_label.text    = score_text
		_round_info_label.visible = visible_flag
	if _result_label:
		_result_label.visible = false


@rpc("any_peer", "call_local", "reliable")
func sync_countdown_text(text: String, color: Color) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	if _countdown_label:
		_countdown_label.text     = text
		_countdown_label.modulate = color
		_countdown_label.visible  = not text.is_empty()


@rpc("any_peer", "call_local", "reliable")
func sync_round_result(score_text: String, result_text: String) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	if _round_info_label:
		_round_info_label.text = score_text
	if _result_label:
		_result_label.text     = result_text
		_result_label.modulate = Color(1.0, 0.85, 0.2)
		_result_label.visible  = true
	await get_tree().create_timer(ROUND_END_PAUSE - 0.3).timeout
	if _result_label: _result_label.visible = false


@rpc("any_peer", "call_local", "reliable")
func sync_match_over_display(score_text: String, result_text: String) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	if _round_info_label:
		_round_info_label.text    = score_text
		_round_info_label.visible = true
	if _countdown_label:
		_countdown_label.text    = ""
		_countdown_label.visible = false
	if _result_label:
		_result_label.text     = result_text
		_result_label.modulate = Color(1.0, 0.9, 0.2)
		_result_label.add_theme_font_size_override("font_size", 44)
		_result_label.visible  = true


# ======================================================================
# AUDIO RPCs
# ======================================================================
@rpc("any_peer", "call_local", "reliable")
func sync_play_audio(sound: String) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	match sound:
		"round_win":  AudioManager.play_round_win()
		"match_win":  AudioManager.play_match_win()
		"round_start": AudioManager.play_round_start()


@rpc("any_peer", "call_local", "reliable")
func sync_beep(is_fight: bool) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 1 and not (sender == 0 and multiplayer.is_server()): return
	AudioManager.play_countdown_beep(is_fight)


# ======================================================================
# SESSION HELPERS
# ======================================================================
func _resolve_local_ip() -> void:
	var ip_address := ""
	if OS.has_feature("windows") and OS.has_environment("COMPUTERNAME"):
		ip_address = IP.resolve_hostname(OS.get_environment("COMPUTERNAME"), IP.TYPE_IPV4)
	elif OS.has_environment("HOSTNAME"):
		ip_address = IP.resolve_hostname(OS.get_environment("HOSTNAME"), IP.TYPE_IPV4)
	if main_menu.has_node("address_input"):
		main_menu.address_input.text = ip_address


func _reset_session_ui() -> void:
	for child in players_container.get_children():
		child.queue_free()
	var loot_root := get_node_or_null("Environment/ItemContainer")
	if loot_root:
		for child in loot_root.get_children(): child.queue_free()

	chat_visible = false
	inventory_visible = false
	_hide_player_list()
	_player_nickname_heights.clear()
	_nickname_heights_requested = false
	_nickname_height_requesters.clear()
	multiplayer_chat.close_chat()
	multiplayer_chat.clear_chat()
	if inventory_ui:
		inventory_ui.close_inventory()
		inventory_ui.current_player = null

	if _round_info_label: _round_info_label.visible  = false
	if _countdown_label:  _countdown_label.visible   = false
	if _result_label:     _result_label.visible      = false
	if _room_code_label:  _room_code_label.visible   = false

	main_menu.show_menu()
	_update_mouse_mode()


func _do_server_reset_session() -> void:
	Network.leave_game()
	_reset_session_ui()


# ======================================================================
# CHAT
# ======================================================================
func _on_chat_message_sent(message_text: String) -> void:
	chat_visible = multiplayer_chat.is_chat_visible()
	_update_mouse_mode()
	var trimmed := _sanitize_chat_message(message_text)
	if trimmed.is_empty(): return
	if multiplayer.is_server():
		_broadcast_chat_message(multiplayer.get_unique_id(), trimmed)
	else:
		submit_chat_message.rpc_id(1, trimmed)


@rpc("any_peer", "reliable")
func submit_chat_message(message_text: String) -> void:
	if not multiplayer.is_server(): return
	var trimmed := _sanitize_chat_message(message_text)
	if trimmed.is_empty(): return
	_broadcast_chat_message(multiplayer.get_remote_sender_id(), trimmed)


func _broadcast_chat_message(sender_id: int, message_text: String) -> void:
	var info: Dictionary = Network.players.get(sender_id, {})
	var nick := Network.sanitize_nickname(str(info.get("nick", "")), "Player_" + str(sender_id))
	show_chat_message.rpc(nick, message_text)


@rpc("authority", "call_local", "reliable")
func show_chat_message(nick: String, msg: String) -> void:
	multiplayer_chat.add_message(nick, msg)


func _sanitize_chat_message(text: String) -> String:
	var clean := text.strip_edges()
	if clean.length() > MAX_CHAT_MESSAGE_LENGTH:
		clean = clean.substr(0, MAX_CHAT_MESSAGE_LENGTH)
	return clean


# ======================================================================
# INVENTORY (kept for compatibility)
# ======================================================================
func toggle_inventory() -> void:
	if main_menu.is_menu_visible() or is_gameplay_input_blocked(): return
	var local_player := _get_local_player()
	if not local_player: return
	inventory_visible = !inventory_visible
	if inventory_visible: inventory_ui.open_inventory(local_player)
	else:                 inventory_ui.close_inventory()
	_update_mouse_mode()

func _on_inventory_closed() -> void:
	inventory_visible = false
	_update_mouse_mode()

func update_local_inventory_display() -> void:
	if inventory_ui: inventory_ui.refresh_display()


# ======================================================================
# PLAYER LIST
# ======================================================================
func _show_player_list() -> void:
	if main_menu.is_menu_visible(): return
	player_list_visible = true
	player_list_ui.show_players(Network.players, multiplayer.get_unique_id())

func _hide_player_list() -> void:
	player_list_visible = false
	if player_list_ui: player_list_ui.hide_players()

func _refresh_player_list() -> void:
	if player_list_visible and player_list_ui:
		player_list_ui.refresh_players(Network.players, multiplayer.get_unique_id())


# ======================================================================
# NICKNAME HEIGHTS
# ======================================================================
func register_player_nickname_height(player_id: int, height: float) -> void:
	if not multiplayer.is_server() or player_id <= 0: return
	var h := _normalize_nickname_height(height)
	_store_and_apply_player_nickname_height(player_id, h)
	sync_player_nickname_height.rpc(player_id, h)

@rpc("authority", "reliable")
func sync_player_nickname_height(player_id: int, height: float) -> void:
	if multiplayer.get_remote_sender_id() != 1: return
	_store_and_apply_player_nickname_height(player_id, _normalize_nickname_height(height))

func _request_nickname_heights() -> void:
	if multiplayer.is_server() or not multiplayer.has_multiplayer_peer(): return
	request_nickname_heights.rpc_id(1)

@rpc("any_peer", "reliable")
func request_nickname_heights() -> void:
	if not multiplayer.is_server(): return
	var req: int = multiplayer.get_remote_sender_id()
	if req <= 0 or _nickname_height_requesters.has(req): return
	_nickname_height_requesters[req] = true
	_sync_nickname_heights_to_peer(req)

func _sync_nickname_heights_to_peer(peer_id: int) -> void:
	if not multiplayer.is_server() or peer_id <= 0: return
	for child in players_container.get_children():
		var player := child as StickmanPlayer
		if not player: continue
		var pid    := str(player.name).to_int()
		var height := float(_player_nickname_heights.get(pid, player.get_current_nickname_height()))
		sync_player_nickname_height.rpc_id(peer_id, pid, _normalize_nickname_height(height))

func _store_and_apply_player_nickname_height(player_id: int, height: float) -> void:
	if player_id <= 0: return
	_player_nickname_heights[player_id] = height
	_apply_player_nickname_height(player_id)

func _apply_player_nickname_height(player_id: int) -> void:
	if not _player_nickname_heights.has(player_id): return
	var player := players_container.get_node_or_null(str(player_id)) as StickmanPlayer
	if player:
		player.apply_synced_nickname_height(float(_player_nickname_heights[player_id]))

func _normalize_nickname_height(height: float) -> float:
	if is_nan(height) or is_inf(height): return MIN_NICKNAME_HEIGHT
	return clampf(height, MIN_NICKNAME_HEIGHT, MAX_NICKNAME_HEIGHT)


# ======================================================================
# INPUT & PAUSE
# ======================================================================
func _input(event: InputEvent) -> void:
	# Left-click on game window while cursor is free - recapture mouse
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT \
			and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE \
			and multiplayer.has_multiplayer_peer() \
			and not main_menu.is_menu_visible() \
			and not inventory_visible \
			and not multiplayer_chat.is_chat_visible():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
		return

	# ESC: close chat/inventory if open, otherwise toggle mouse capture
	if event.is_action_pressed("pause"):
		if multiplayer_chat.is_chat_visible():
			_close_chat()
		elif inventory_visible:
			_close_inventory()
		else:
			# Toggle mouse capture so player can alt-tab or quit
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			elif multiplayer.has_multiplayer_peer() and not main_menu.is_menu_visible():
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
		return
	if main_menu.is_menu_visible(): return
	if event.is_action_pressed("toggle_chat"):
		toggle_chat()
	elif event.is_action_pressed("inventory"):
		toggle_inventory()
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_F1: _debug_add_item()
			KEY_F2: _debug_print_inventory()

func toggle_chat() -> void:
	if main_menu.is_menu_visible(): return
	multiplayer_chat.toggle_chat()
	chat_visible = multiplayer_chat.is_chat_visible()
	_update_mouse_mode()

func _close_chat() -> void:
	multiplayer_chat.close_chat()
	chat_visible = false
	_update_mouse_mode()

func _close_inventory() -> void:
	inventory_ui.close_inventory()
	inventory_visible = false
	_update_mouse_mode()

func is_chat_visible() -> bool: return multiplayer_chat.is_chat_visible()
func is_inventory_visible() -> bool: return inventory_visible

func is_gameplay_input_blocked() -> bool:
	return false   # no pause in multiplayer

func is_camera_input_blocked() -> bool:
	return inventory_visible or multiplayer_chat.is_chat_visible()

func _update_mouse_mode() -> void:
	if DisplayServer.get_name() == "headless": return
	# When showing main menu or not connected, always show cursor
	if main_menu.is_menu_visible() or not multiplayer.has_multiplayer_peer():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	# When inventory is open, show cursor (but don't recapture if player freed it with ESC)
	if inventory_visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ======================================================================
# UTILITY HELPERS
# ======================================================================
func _get_player(pid: int) -> StickmanPlayer:
	return players_container.get_node_or_null(str(pid)) as StickmanPlayer

func _get_local_player() -> StickmanPlayer:
	return _get_player(multiplayer.get_unique_id())

func _get_nick(pid: int) -> String:
	var info: Dictionary = Network.players.get(pid, {})
	return Network.sanitize_nickname(str(info.get("nick", "")), "Player_" + str(pid))

func _build_score_string() -> String:
	if _player_ids.size() < 2:
		return ""
	var id1: int = int(_player_ids[0])
	var id2: int = int(_player_ids[1])
	var n1: String = _get_nick(id1)
	var n2: String = _get_nick(id2)
	var w1: int = int(_scores.get(id1, 0))
	var w2: int = int(_scores.get(id2, 0))
	return "Round %d / %d    %s  %d - %d  %s" % [
		_current_round, TOTAL_ROUNDS, n1, w1, w2, n2
	]


# ======================================================================
# DEBUG HELPERS
# ======================================================================
func _debug_add_item() -> void:
	if not OS.is_debug_build() or not multiplayer.is_server(): return
	var local := _get_local_player()
	if local:
		var items: Array[String] = []
		for item_id in ItemDatabase.get_all_items():
			items.append(str(item_id))
		if items.is_empty(): return
		local.request_add_item.rpc_id(1, items[randi() % items.size()], 1)

func _debug_print_inventory() -> void:
	var local := _get_local_player()
	if not local:
		return
	var inv = local.get_inventory()
	if not inv:
		return
	print("=== Inventory ===")
	for i in inv.slots.size():
		var slot = inv.get_slot(i)
		if slot and not slot.is_empty():
			print("Slot ", i, ": ", slot.item_id, " x", slot.quantity)
	print("=================")
