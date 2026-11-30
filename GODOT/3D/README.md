# Intégration des inputs XR → serveur (Neopong)

## Objectif

Remonter au serveur les actions faites avec les controllers XR (boutons, gâchette, grip), sans dépendre du protocole choisi. Le côté jeu est prêt : il reste à remplir **une seule méthode** (`_transmit`) dans `network_bridge.gd` et à appeler `_on_raw_message_received` à la réception.

## Résumé des changements

| Fichier | Action | Rôle |
|---|---|---|
| `res://3D/xr_input_reporter.gd` | **Nouveau** | Écoute les signaux des deux controllers et les convertit en un signal unique `input_event` |
| `res://network/network_bridge.gd` | **Nouveau (autoload)** | Couche d'abstraction entre le jeu et le serveur |
| `project.godot` | Modifié | Déclaration de l'autoload `NetworkBridge` |
| `res://3D/test-VR.tscn` | Modifié | Ajout du nœud `XRInputReporter` |
| `res://3D/test_vr.gd` | Inchangé | Déplacement et rotation locaux |

## Ce qu'il reste à faire côté serveur

1. Dans `network_bridge.gd`, remplir `_transmit(json: String)` pour envoyer la chaîne JSON (WebSocket, REST, SSE...).
2. À chaque message reçu du serveur, appeler `_on_raw_message_received(raw: String)`.
3. Côté jeu, écouter `NetworkBridge.server_message_received(message: Dictionary)` pour réagir (activation d'un pouvoir, état de la partie, etc.).
4. Remplacer `player_id` (défini dans l'inspecteur) par l'identifiant attribué par le serveur si besoin.

## Format des messages sortants

```json
{
  "player_id": "player_1",
  "hand": "right",
  "input": "ax_button",
  "type": "pressed",
  "value": true,
  "timestamp_ms": 12345
}
```

| Champ | Valeurs |
|---|---|
| `hand` | `"left"` ou `"right"` |
| `input` | Nom de l'action dans l'action map : `ax_button`, `by_button`, `menu_button`, `trigger`, `trigger_click`, `grip`, `grip_click`, `primary_click`... |
| `type` | `"pressed"`, `"released"`, `"float"`, `"vector2"` |
| `value` | `true`/`false` (pressed/released), nombre 0..1 (float), `[x, y]` (vector2) |
| `timestamp_ms` | `Time.get_ticks_msec()` côté client (temps local, pas synchronisé) |

### Notes sur les inputs

- A et X sont tous deux `ax_button` ; B et Y sont tous deux `by_button`. Le champ `hand` permet de les distinguer (droite = A/B, gauche = X/Y).
- La gâchette envoie deux familles d'événements : `trigger` (float) et `trigger_click` (pressed/released). Idem pour `grip` et `grip_click`. Pour n'en garder qu'un, ajouter `"trigger"` et `"grip"` à `ignored_inputs`.
- Le joystick (`primary`) est ignoré par défaut, car il sert au déplacement local. Il faut le retirer de `ignored_inputs` pour le remonter.
- Les valeurs analogiques sont filtrées : écart minimum `float_threshold` (0.05) et délai minimum `float_min_interval_ms` (50 ms). Les valeurs extrêmes (0 et 1) sont toujours envoyées.

## Code

### `res://3D/xr_input_reporter.gd`

```gdscript
class_name XRInputReporter
extends Node

## Unified signal emitted for every XR input worth reporting.
## type: "pressed" | "released" | "float" | "vector2"
signal input_event(hand: String, input_name: String, type: String, value: Variant)

@export var player_id: String = "player_1"
@export var left_controller: XRController3D
@export var right_controller: XRController3D

## If true, events are also sent to the NetworkBridge autoload
@export var forward_to_network: bool = true
## Prints every event in the console (useful to test without a server)
@export var debug_print: bool = false

## Minimum change of an analog value before it is reported again
@export var float_threshold: float = 0.05
## Minimum delay between two reports of the same analog input
@export var float_min_interval_ms: int = 50
## Inputs that are never reported (joysticks are already used for local movement)
@export var ignored_inputs: PackedStringArray = ["primary"]

# Last reported value and timestamp, indexed by "hand:input"
var _last_values: Dictionary = {}
var _last_times: Dictionary = {}


func _ready() -> void:
	_connect_controller(left_controller, "left")
	_connect_controller(right_controller, "right")


func _connect_controller(controller: XRController3D, hand: String) -> void:
	if controller == null:
		push_warning("XRInputReporter: missing controller for hand '%s'" % hand)
		return
	# Bound arguments are appended after the signal arguments
	controller.button_pressed.connect(_on_button_pressed.bind(hand))
	controller.button_released.connect(_on_button_released.bind(hand))
	controller.input_float_changed.connect(_on_float_changed.bind(hand))
	controller.input_vector2_changed.connect(_on_vector2_changed.bind(hand))


func _on_button_pressed(input_name: String, hand: String) -> void:
	if input_name in ignored_inputs:
		return
	_report(hand, input_name, "pressed", true)


func _on_button_released(input_name: String, hand: String) -> void:
	if input_name in ignored_inputs:
		return
	_report(hand, input_name, "released", false)


func _on_float_changed(input_name: String, value: float, hand: String) -> void:
	if input_name in ignored_inputs:
		return

	var key := "%s:%s" % [hand, input_name]
	var now := Time.get_ticks_msec()
	var last_value: float = _last_values.get(key, 0.0)
	var last_time: int = _last_times.get(key, 0)

	# Always report the "edges" (fully released / fully pressed), otherwise throttle
	var is_edge := (is_zero_approx(value) or is_equal_approx(value, 1.0)) \
			and not is_equal_approx(value, last_value)
	var is_significant := absf(value - last_value) >= float_threshold \
			and (now - last_time) >= float_min_interval_ms

	if not (is_edge or is_significant):
		return

	_last_values[key] = value
	_last_times[key] = now
	_report(hand, input_name, "float", snappedf(value, 0.01))


func _on_vector2_changed(input_name: String, value: Vector2, hand: String) -> void:
	if input_name in ignored_inputs:
		return

	var key := "%s:%s" % [hand, input_name]
	var now := Time.get_ticks_msec()
	var last_value: Vector2 = _last_values.get(key, Vector2.ZERO)
	var last_time: int = _last_times.get(key, 0)

	var is_edge := value == Vector2.ZERO and last_value != Vector2.ZERO
	var is_significant := value.distance_to(last_value) >= float_threshold \
			and (now - last_time) >= float_min_interval_ms

	if not (is_edge or is_significant):
		return

	_last_values[key] = value
	_last_times[key] = now
	_report(hand, input_name, "vector2", [snappedf(value.x, 0.01), snappedf(value.y, 0.01)])


func _report(hand: String, input_name: String, type: String, value: Variant) -> void:
	input_event.emit(hand, input_name, type, value)

	if debug_print:
		print("[XRInput] %s | %s | %s | %s" % [hand, input_name, type, str(value)])

	if not forward_to_network:
		return

	var bridge := get_node_or_null("/root/NetworkBridge")
	if bridge == null:
		return

	bridge.send_event({
		"player_id": player_id,
		"hand": hand,
		"input": input_name,
		"type": type,
		"value": value,
		"timestamp_ms": Time.get_ticks_msec(),
	})
```

### `res://network/network_bridge.gd` (autoload)

```gdscript
extends Node
## Abstraction layer between the game and the server.
## The server developer only has to fill _transmit() and call
## _on_raw_message_received() when data arrives.

## Emitted when the server sends a message (already parsed as a Dictionary)
signal server_message_received(message: Dictionary)

var debug_print: bool = false


## Called by the game to send an event to the server.
func send_event(payload: Dictionary) -> void:
	var json := JSON.stringify(payload)
	if debug_print:
		print("[NetworkBridge] OUT: ", json)
	_transmit(json)


## TODO (server side): send the JSON string through WebSocket / REST / SSE.
func _transmit(_json: String) -> void:
	pass


## TODO (server side): call this with every raw message received from the server.
func _on_raw_message_received(raw: String) -> void:
	if debug_print:
		print("[NetworkBridge] IN: ", raw)
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		server_message_received.emit(parsed)
	else:
		push_warning("NetworkBridge: invalid message received: %s" % raw)
```

### `project.godot` (section `[autoload]`)

```ini
[autoload]

Scores="*uid://du65i3g87b4f7"
XRToolsUserSettings="*uid://bqgb8i74tm0t"
XRToolsRumbleManager="*uid://by853dk86g1qw"
NetworkBridge="*res://network/network_bridge.gd"
```

## Scène 3D complète

### Arbre des nœuds

```
TestVr (Node3D)                      ← test_vr.gd
├── XROrigin3D
│   ├── XRCamera3D                   (position 0, 1.5, -5)
│   ├── LeftHandController           (tracker: left_hand)
│   └── RightHandController          (tracker: right_hand)
├── CSGBox3D                         sol, 72 × 0 × 128, texture board_not_debug.png
├── DirectionalLight3D
├── CSGBox3D2                        mur du bas (z = 0), 72 × 3 × 1
├── CSGBox3D3                        mur du haut (z = -128), 72 × 3 × 1
├── CSGBox3D4                        mur droit (x = 36), 1 × 3 × 128
├── CSGBox3D5                        mur gauche (x = -36), 1 × 3 × 128
└── XRInputReporter (Node)           ← xr_input_reporter.gd  (NOUVEAU)
```

### `res://3D/test-VR.tscn` (version complète, avec le reporter)

```ini
[gd_scene format=3 uid="uid://bekteucf7vcx1"]

[ext_resource type="Script" uid="uid://e81yg3x7vqgd" path="res://3D/test_vr.gd" id="1_76d64"]
[ext_resource type="Texture2D" uid="uid://djpdjlgfrloo3" path="res://3D/Assets/Materials/board_not_debug.png" id="2_lbaqn"]
[ext_resource type="Script" path="res://3D/xr_input_reporter.gd" id="3_reporter"]

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_6ivru"]
albedo_texture = ExtResource("2_lbaqn")

[node name="TestVr" type="Node3D" unique_id=917648901]
script = ExtResource("1_76d64")

[node name="XROrigin3D" type="XROrigin3D" parent="." unique_id=1767127143]

[node name="XRCamera3D" type="XRCamera3D"
