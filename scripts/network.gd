extends Node
## Always loaded (an "autoload"). Connects computers together: one player
## hosts, everyone else joins the host's address. Also sets up the controls.

signal connected
signal connect_failed
signal server_lost

const DEFAULT_PORT := 24565
const MAX_PLAYERS := 8

## A message to show on the menu after returning to it (e.g. "host left").
var last_message := ""


func _ready() -> void:
	_setup_controls()
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func host_game(port: int = DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	return OK


## address can be "192.168.1.20" or "192.168.1.20:24565".
func join_game(address: String) -> Error:
	var host := address.strip_edges()
	var port := DEFAULT_PORT
	if host == "":
		host = "127.0.0.1"
	if host.count(":") == 1:
		var parts := host.split(":")
		host = parts[0]
		port = parts[1].to_int()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(host, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	return OK


func leave() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


## The host's IPv4 addresses on the local network, to tell friends.
func local_addresses() -> Array:
	var result := []
	for ip in IP.get_local_addresses():
		if ip.count(".") == 3 and not ip.begins_with("127.") and not ip.begins_with("169.254."):
			result.append(ip)
	return result


func _on_connected() -> void:
	connected.emit()


func _on_connection_failed() -> void:
	leave()
	connect_failed.emit()


func _on_server_disconnected() -> void:
	leave()
	server_lost.emit()


func _setup_controls() -> void:
	_key("move_forward", KEY_W)
	_key("move_back", KEY_S)
	_key("move_left", KEY_A)
	_key("move_right", KEY_D)
	_key("jump", KEY_SPACE)
	_key("sprint", KEY_SHIFT)
	_key("reload", KEY_R)
	_key("interact", KEY_E)
	_key("grenade", KEY_G)
	_key("melee", KEY_V)
	_key("flashlight", KEY_F)
	_key("scoreboard", KEY_TAB)
	_key("menu", KEY_ESCAPE)
	var number_keys := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6]
	for i in number_keys.size():
		_key("weapon_%d" % (i + 1), number_keys[i])
	_mouse("shoot", MOUSE_BUTTON_LEFT)
	_mouse("aim", MOUSE_BUTTON_RIGHT)
	_mouse("next_weapon", MOUSE_BUTTON_WHEEL_DOWN)
	_mouse("prev_weapon", MOUSE_BUTTON_WHEEL_UP)


func _key(action: String, keycode) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)


func _mouse(action: String, button) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
