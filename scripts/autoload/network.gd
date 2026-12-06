extends Node

signal player_connected(peer_id, player_info)
signal server_disconnected
signal public_ip_ready(ip: String)

const SERVER_PORT: int = 8080
const MAX_PLAYERS: int = 2
const MAX_NICK_LENGTH := 24
const MAX_ADDRESS_LENGTH := 253

var players = {}
var player_info = {"nick": "Host", "skin": 0}
var _session_active := false
var _hosted_ip: String = ""
var _public_ip: String = ""     ## cached after first successful lookup


func _ready() -> void:
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.peer_disconnected.connect(_on_player_disconnected)
	multiplayer.peer_connected.connect(_on_player_connected)
	multiplayer.connected_to_server.connect(_on_connected_ok)


# ──────────────────────────────────────────────────────────────────────
# HOST / JOIN
# ──────────────────────────────────────────────────────────────────────

func start_host(nickname: String, skin_color_str: String) -> int:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(SERVER_PORT, MAX_PLAYERS)
	if error:
		return error

	peer.host.compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = peer
	_session_active = true

	player_info["nick"] = sanitize_nickname(nickname, "Host")
	player_info["skin"] = _skin_str_to_int(skin_color_str)

	# Cache local IP for room-code generation
	_hosted_ip = _get_local_ip()

	if DisplayServer.get_name() == "headless":
		return OK

	players[1] = player_info
	player_connected.emit(1, player_info)
	return OK


func join_game(nickname: String, skin_color_str: String,
		address: String = "127.0.0.1") -> int:
	var clean := sanitize_address(address)
	if clean.is_empty():
		return ERR_INVALID_PARAMETER

	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(clean, SERVER_PORT)
	if error:
		return error

	peer.host.compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = peer
	_session_active = true

	player_info["nick"] = sanitize_nickname(nickname, "Player")
	player_info["skin"] = _skin_str_to_int(skin_color_str)
	return OK


## Decode a 6-char room code then call join_game.
func join_via_room_code(nickname: String, skin_color_str: String,
		code: String) -> int:
	var ip := decode_room_code(code.strip_edges())
	if ip.is_empty():
		return ERR_INVALID_PARAMETER
	return join_game(nickname, skin_color_str, ip)


# ──────────────────────────────────────────────────────────────────────
# ROOM CODE  (base-64 IP encoding → 6-char alphanumeric)
# ──────────────────────────────────────────────────────────────────────

## Encode IPv4 to a 7-char uppercase room code (case-insensitive, unambiguous).
## Uses 32 chars (A-Z excluding I,O + 2-9 excluding 0,1) = 5 bits/char x 7 = 35 bits >= 32 bits.
func generate_room_code(ip: String) -> String:
	var parts := ip.split(".")
	if parts.size() != 4:
		return ""
	const ALPHA := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	var val: int = (int(parts[0]) << 24) | (int(parts[1]) << 16) \
				 | (int(parts[2]) << 8)  |  int(parts[3])
	# Store 32 bits in 7 base-32 characters (uses 35 bits; top 3 bits always 0)
	var code := ""
	for _i in 7:
		code = ALPHA[val & 0x1F] + code
		val >>= 5
	return code


## Decode a 7-char uppercase room code back to an IPv4 string.
func decode_room_code(code: String) -> String:
	const ALPHA := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	var upper := code.strip_edges().to_upper()
	if upper.length() != 7:
		return ""
	var val: int = 0
	for i in 7:
		var idx := ALPHA.find(upper[i])
		if idx < 0:
			return ""
		val = (val << 5) | idx
	# val now holds the 32-bit IP integer
	return "%d.%d.%d.%d" % [
		(val >> 24) & 0xFF,
		(val >> 16) & 0xFF,
		(val >> 8)  & 0xFF,
		 val        & 0xFF
	]


## Return the room code for the current hosted session (call after start_host).
func get_room_code() -> String:
	if _hosted_ip.is_empty():
		return ""
	var code := generate_room_code(_hosted_ip)
	print("[Network] Room code: ", code, " (encodes IP: ", _hosted_ip, ")")
	return code


## Return the room code using the public IP (empty until fetch_public_ip completes).
func get_public_room_code() -> String:
	if _public_ip.is_empty():
		return get_room_code()
	return generate_room_code(_public_ip)


## Async fetch of the machine's public IP via api.ipify.org.
## callback(ip: String) is called with the IP, or "" on failure.
## Safe to call even if hosting hasn't started — the IP is cached for reuse.
func fetch_public_ip(callback: Callable) -> void:
	# Return cached value immediately if available
	if not _public_ip.is_empty():
		callback.call(_public_ip)
		return

	var http := HTTPRequest.new()
	add_child(http)

	http.request_completed.connect(
		func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
			http.queue_free()
			if result == HTTPRequest.RESULT_SUCCESS and code == 200:
				var ip := body.get_string_from_utf8().strip_edges()
				# Basic IPv4 sanity check
				if ip.count(".") == 3:
					_public_ip = ip
					public_ip_ready.emit(ip)
					callback.call(ip)
					return
			callback.call("")
	)

	var req_err := http.request("https://api.ipify.org")
	if req_err != OK:
		http.queue_free()
		callback.call("")


# ──────────────────────────────────────────────────────────────────────
# INTERNAL CALLBACKS
# ──────────────────────────────────────────────────────────────────────

func _on_connected_ok() -> void:
	var peer_id := multiplayer.get_unique_id()
	players[peer_id] = player_info
	player_connected.emit(peer_id, player_info)
	_register_player.rpc_id(1, player_info)


func _on_player_connected(id: int) -> void:
	if not multiplayer.is_server():
		return
	for peer_id in players:
		_sync_registered_player.rpc_id(id, peer_id, players[peer_id])


@rpc("any_peer", "reliable")
func _register_player(new_player_info: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var new_id: int = multiplayer.get_remote_sender_id()
	if new_id == 0 or players.has(new_id):
		return
	var info := _sanitize_player_info(new_player_info, "Player_" + str(new_id))
	players[new_id] = info
	player_connected.emit(new_id, info)
	_sync_registered_player.rpc(new_id, info)


func _on_player_disconnected(id: int) -> void:
	players.erase(id)


func _on_connection_failed() -> void:
	_finish_session()


func _on_server_disconnected() -> void:
	_finish_session()


@rpc("authority", "reliable")
func _sync_registered_player(peer_id: int, info: Dictionary) -> void:
	if multiplayer.is_server() or players.has(peer_id):
		return
	var clean := _sanitize_player_info(info, "Player_" + str(peer_id))
	players[peer_id] = clean
	player_connected.emit(peer_id, clean)


func leave_game() -> void:
	var peer := multiplayer.multiplayer_peer
	if peer:
		peer.close()
	_finish_session()


func _finish_session() -> void:
	var had := _session_active or multiplayer.multiplayer_peer != null or not players.is_empty()
	_session_active = false
	_hosted_ip = ""
	multiplayer.multiplayer_peer = null
	players.clear()
	if had:
		server_disconnected.emit()


# ──────────────────────────────────────────────────────────────────────
# SANITIZE HELPERS
# ──────────────────────────────────────────────────────────────────────

func sanitize_nickname(nickname: String, fallback: String) -> String:
	var clean := ""
	var last_space := false
	for i in range(nickname.length()):
		var cp := nickname.unicode_at(i)
		if cp <= 31 or cp == 127:
			if not last_space:
				clean += " "; last_space = true
			continue
		var ch := nickname.substr(i, 1)
		if ch == " ":
			if last_space: continue
			last_space = true
		else:
			last_space = false
		clean += ch
	clean = clean.strip_edges()
	if clean.is_empty(): clean = fallback.strip_edges()
	if clean.length() > MAX_NICK_LENGTH:
		clean = clean.substr(0, MAX_NICK_LENGTH).strip_edges()
	if clean.is_empty(): clean = "Player"
	return clean


func sanitize_address(address: String) -> String:
	var clean := address.strip_edges()
	if clean.is_empty():
		return "127.0.0.1"
	if clean.length() > MAX_ADDRESS_LENGTH:
		return ""
	# Reject URLs / paths but allow plain IPv4
	if clean.contains("://") or clean.contains("/") or clean.contains("\\"):
		return ""
	# Strip optional :port suffix
	if clean.contains(":"):
		clean = clean.split(":")[0]
	return clean


func sanitize_skin_value(value) -> int:
	if value is int and value >= 0 and value <= 3:
		return value
	return _skin_str_to_int(str(value))


func _sanitize_player_info(info: Dictionary, fallback_nick: String) -> Dictionary:
	return {
		"nick": sanitize_nickname(str(info.get("nick", "")), fallback_nick),
		"skin": sanitize_skin_value(info.get("skin", 0))
	}


func _skin_str_to_int(s: String) -> int:
	match s.strip_edges().to_lower():
		"yellow": return 1
		"green":  return 2
		"red":    return 3
		_:        return 0  # blue default


func skin_str_to_e(s) -> int:
	return _skin_str_to_int(str(s))


# ──────────────────────────────────────────────────────────────────────
# UTILITY
# ──────────────────────────────────────────────────────────────────────

func _get_local_ip() -> String:
	for addr in IP.get_local_addresses():
		if addr.begins_with("192.") or addr.begins_with("10.") \
		or addr.begins_with("172."):
			return addr
	# Fallback: first non-loopback address
	for addr in IP.get_local_addresses():
		if not addr.begins_with("127.") and not addr.contains(":"):
			return addr
	return "127.0.0.1"
