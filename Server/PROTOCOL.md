# Neopong network protocol

One Node.js WebSocket server (`server.js`), three clients: the **table** (2D, touch)
and two **VR headsets** (blue and red team).

Every message is JSON: `{ "type": "<name>", "data": { ... } }`.
In Godot: `Network.send_message(type, data)` and the `Network.message_received(type, data)` signal.

## Who owns what

| Owner  | Data | Why |
|--------|------|-----|
| Table  | Ball (physics), rebondisseurs (fingers), goal detection | The ball bounces on the players' fingers: simulating it anywhere else adds network latency between the finger and the bounce. The table just reports the result. |
| VR     | Players (pose, animation), obstacles, power gauge, power activation | Each headset knows best what its own player does. |
| Server | Phase, timer, scores, board items (spawn + who collected it first) | Shared state that two clients could disagree on: the server is the referee. |

The **ball is simulated by the table**, not the server. The table sends
`ball_state` ~20 times per second, and the headsets interpolate between two
updates (the velocity lets them predict where the ball goes in between).

## Coordinates

Everything on the board uses **normalized coordinates**: `x` and `y` from 0 to 1
(0,0 = top-left of the board, 1,1 = bottom-right), whatever the table's screen
resolution. Each VR scene maps that to its 3D board (e.g. `x -> X`, `y -> Z`).
Velocities use the same unit per second.

## Connection

1. Server -> client: `welcome { id }`
2. Client -> server: `hello { role: "table" | "vr", team?: "blue" | "red" }` (sent automatically by `network.gd`)
3. Server -> client: `hello_ack { id, role, team }`, then the current `game_state` (and, for VR, the board items already spawned)
4. Others receive `client_joined { id, role, team }`, and `client_left` when it disconnects.

## Messages

`from` and `team` (sender's team) are added by the server on relayed messages.

### Table -> server

| Type | Data | Effect |
|------|------|--------|
| `players_ready` | `{ team, ready }` | Both teams ready in lobby -> countdown. Someone lets go -> back to lobby. |
| `goal` | `{ team }` (team that gets the point) | Server adds the point, broadcasts `goal { team, scores }` + `game_state`. |
| `ball_state` | `{ x, y, vx, vy }` | Relayed to VR. ~20 Hz while the ball moves. |
| `bouncer_state` | `{ team, active, p1: [x, y], p2: [x, y] }` | Relayed to VR. ~20 Hz while active, once when it becomes inactive. |

### VR -> others

| Type | Data | Goes to |
|------|------|---------|
| `player_state` | `{ x, y, height, rot, left_hand?, right_hand? }` | table + other VR, ~20 Hz |
| `player_anim` | `{ state: "normal" \| "walk" \| "run" \| "punch" \| "ragdoll" }` | other VR, on change |
| `obstacle_placed` | `{ id, x, y, rot }` | table + other VR |
| `obstacle_moved` | `{ id, x, y, rot }` | table + other VR |
| `obstacle_destroyed` | `{ id }` | table + other VR |
| `power_gauge` | `{ value }` (0..1) | table, on change |
| `power_activate` | `{ power: "slingshot" \| "vacuum" }` | table |
| `item_collected` | `{ id }` | server (first one wins) -> `item_removed` to everyone |

### Server -> clients

| Type | Data | Goes to |
|------|------|---------|
| `game_state` | `{ phase, time_left, duration, scores: {blue, red}, ready: {blue, red} }` | everyone, on change + every second |
| `goal` | `{ team, scores }` | everyone |
| `item_spawned` | `{ id, kind: "exp_orb" \| "obstacle_box", x, y }` | VR |
| `item_removed` | `{ id, kind?, team? }` (`team` = who collected it, absent if cleared) | everyone |
| `error` | `{ message }` | the sender of an invalid message |

`phase` is `lobby` -> `countdown` (4 s) -> `playing` (180 s) -> `finished`.
Anyone can send `reset_game` to go back to `lobby` with scores at 0.

## Why WebSockets (and not REST or SSE)

- **REST** is request/response: a client only gets data when it asks for it. The
  headsets would have to poll the server dozens of times per second for the ball,
  and the server could never push a goal or an item spawn by itself.
- **Server-Sent Events** only go server -> client. The table and headsets also need
  to send 20 updates/s, so they'd need REST for that direction, and Godot has no
  built-in SSE client.
- **WebSockets** keep one open, two-way connection per client: low latency in both
  directions, server can push at any time, and Godot has `WebSocketPeer` built in.

## Testing

`npm start` runs the server. Short games for testing:
`GAME_DURATION=20 SPAWN_INTERVAL=2000 npm start` (PowerShell: `$env:GAME_DURATION=20; npm start`).
