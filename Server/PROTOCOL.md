# Neopong network protocol

One Node.js WebSocket server (`server.js`), three clients: the **table** (2D, touch)
and two **VR headsets** (blue and red team).

Every message is JSON: `{ "type": "<name>", "data": { ... } }`.
In Godot: `Network.send_message(type, data)` and the `Network.message_received(type, data)` signal.

## Who owns what

| Owner  | Data | Why |
|--------|------|-----|
| Table  | Ball (physics), rebondisseurs (fingers), goal detection | The ball bounces on the players' fingers: simulating it anywhere else adds network latency between the finger and the bounce. The table just reports the result. |
| VR     | Players (pose, animation), item collection | Each headset knows best what its own player does. |
| Server | Placed obstacles (hits, 15 s lifetime) | Requested by a headset, hit by the table's ball: the server checks the inventory and counts the hits. |
| Table (for now) | Power gauge, power activation | Temporary: the document gives the powers to VR, but the table keeps them until the VR side is ready. The table sends them to the headsets so they can show them. |
| Server | Phase, timer, scores, board items (spawn + who collected it first) | Shared state that two clients could disagree on: the server is the referee. |

The server also **stores the last value** of what it relays (ball, bouncers, players,
animations, gauges) and sends it to a client that (re)connects mid-game.
It forgets a player when its headset disconnects, and everything on `reset_game`.

The **ball is simulated by the table**, not the server. The table sends
`ball_state` ~20 times per second, and the headsets interpolate between two
updates (the velocity lets them predict where the ball goes in between).

## Coordinates

Everything on the board uses **normalized coordinates**: `x` and `y` from 0 to 1
(0,0 = top-left of the board, 1,1 = bottom-right), whatever the table's screen
resolution. Each VR scene maps that to its 3D board (e.g. `x -> X`, `y -> Z`).
Velocities use the same unit per second. Rotations (`rot`) are in radians, around the
vertical axis (0 = facing the top of the board).

## Finding the server (no IP to type)

The games find the server by themselves on the local network: while `server_url` is empty
(the default), `network.gd` broadcasts `NEOPONG_DISCOVER` on **UDP port 8082** about once
a second, and `server.js` answers `{ "service": "neopong", "port": 8081 }`. The game then
connects to the address the answer came from. If that server stops answering (3 failed
connections), the game searches again. To force a server anyway: `--server=ws://IP:8081`
on the command line, or `server_url` on a `NetworkTest` node.

## Guided demo (`Server/demo.js`)

The table's **Demo** button opens the board with `demo_mode`; once registered, the table
sends `demo_start` (a normal board sends `demo_stop` instead, which ends a demo still
running). The server then walks everyone through the game, one step at a time
(scenario V3): welcome, get ready (two fingers), countdown, ball and bouncers, goal +
item box, placing a wall, XP orbs, slingshot (VR to table), boost (table to VR), end.

Each step is sent to every client as
`demo_step { active, index, total, id, title, table, vr, spectator, done: {team: true}, complete, vr_teams }`
(`active: false` when the demo ends). The table, the headsets and the spectator screens
show the text meant for them. A step moves on when the players did the action (the
server watches its usual events: phase, goal, item_collected, obstacle placed,
power_activate, projectile_state, player_state), never later than 90 s. The presenter
skips a step with the table's Skip button (`demo_next`) or `next` in the console.

During the demo the timer is frozen and nothing spawns on its own: the steps place the
boxes and orbs next to each VR player, and set the XP bars on the table
(`demo_set_xp { team, value }`: 0.5 for the slingshot step, 1 for the boost step).
The last step ends the match (`finished`): Replay (`reset_game`) ends the demo.
Console: `demo` starts it, `next` skips a step.

## Spectator screen

A third kind of client, `hello { role: "spectator" }` (`GODOT/spectator/`, exported as its own
Windows app): it receives everything the headsets receive (players' inputs and positions,
ball, bouncers, projectiles, items, obstacles, inventories, game state), including the
`player_input` of both players, and the `client_joined` of the VR players already connected.
It cannot send anything that changes the game, and does not take a VR player's slot.
Several spectator screens can be connected at once.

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
| `players_ready` | `{ team, ready }` | Both teams ready in lobby -> countdown. Once the countdown has started the match is committed (letting go does not cancel it, like on the table before). |
| `goal` | `{ team }` (team that gets the point) | Server adds the point, broadcasts `goal { team, scores }` + `game_state`. |
| `ball_state` | `{ x, y, vx, vy }` | Relayed to VR. ~20 Hz while the ball moves. |
| `bouncer_state` | `{ team, active, broken, p1: [x, y], p2: [x, y] }` | Relayed to VR. ~20 Hz while active or broken, once when it disappears. `broken: true` = the line just broke (red on the table for 0.4 s): `p1`/`p2` keep the position of the break. The VR box is stretched between `p1` and `p2`. |
| `power_gauge` | `{ team, value }` (0..1) | Relayed to VR, ~4 Hz when it changes. |
| `power_activate` | `{ team, power: "slingshot" \| "boost" }` | Relayed to VR when a power is activated (X on headset = slingshot, boost button on 2D table = boost). |

### VR -> others

| Type | Data | Goes to |
|------|------|---------|
| `player_state` | `{ x, y, height, rot, left_hand?, right_hand? }` | table + other VR, ~20 Hz |
| `player_anim` | `{ state: "normal" \| "walk" \| "run" \| "punch" \| "ragdoll" }` | other VR, on change |
| `obstacle_place_request` | `{ x, y }` | server, see "Obstacles" below |
| `item_collected` | `{ id }` | server (first one wins) -> `item_removed` to everyone |
| `xr_input` | `{ player_id, hand, input, type, value, timestamp_ms }` (sent by `XRInputReporter` via `NetworkBridge`) | relayed to table + other VR. **The table uses it:** left-hand `ax_button` (X) activates slingshot (gauge at least half full). **The server uses it:** during `awaiting_launch`, `by_button` (B/Y) from the scoring VR team relaunches the ball after the 2.5 s delay. |
| `server_ping_ack` | `{ id }` | server (answer to `server_ping`, logs the round-trip time) |

### Server -> clients

| Type | Data | Goes to |
|------|------|---------|
| `game_state` | `{ phase, time_left, duration, scores: {blue, red}, ready: {blue, red}, scoring_team?, can_launch? }` | everyone, on change + every second |
| `goal` | `{ team, scores }` | everyone |
| `launch_ready` | `{ team }` | everyone, 2.5 s after `goal_replay` ends |
| `ball_relaunch` | `{ team }` | everyone, when the scoring VR player presses B/Y to resume |
| `item_spawned` | `{ id, kind: "obstacle_box" \| "exp_orb", x, y }` | VR + spectators |
| `item_removed` | `{ id, kind?, team? }` (`team` = who collected it, absent if cleared) | everyone |
| `error` | `{ message }` | the sender of an invalid message |
| `server_ping` | `{ id, message }` | VR, when `ping` is typed in the server console |

`phase` is `lobby` -> `countdown` (4 s) -> `playing` (180 s) -> `finished` (with `goal_replay` (~6.67 s at 0.75x) -> `awaiting_launch` (2.5 s delay, then scoring VR player presses B/Y) on goals, pausing the match timer).
Anyone can send `reset_game` to go back to `lobby` with scores at 0.

## Table behaviour (`2D/Game/board/board.gd`, `table_sync.gd`)

In a normal game (Play button) the table follows the server: the countdown starts on
`countdown`, the ball is launched on `playing`, the clock follows `time_left`, the end
screen shows on `finished`, and goals are only displayed once the server confirms them.
A "Waiting for the server" message is shown while it is unreachable. The demo mode
stays fully local and works without a server. VR players are drawn on the
table as placeholders (colored circles and grey squares).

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

### Headset <-> server

1. `npm start`, then launch `res://3D/test-VR.tscn`. A panel in front of the eyes shows the
   connection (orange = connecting, green = registered).
2. **Server -> headset**: type `ping` (or `ping some text`) in the server terminal. Both
   controllers vibrate, the panel shows the text, and the server prints `answered ping #1 in X ms`.

### Item boxes (issue #7, task 4.1)

While a match is playing, the server spawns the item boxes (`ITEM_RULES` in `server.js`):
at most 2 at a time, one every 8 s, only in the middle field between the two camp walls,
at least 15 m from each other and 6 m from a VR player. A collected box comes back 8 s later.
The headsets show them with `3D/items/board_items.gd` (Mario Kart Wii style boxes,
`item_box.gd`). Without a match, type `box` in the server console to spawn one, `items` to
list them.

### XP orbs

The XP bars on the table no longer fill over time: they gain XP from goals (as before) and
from XP orbs. While a match is playing, the server spawns an orb every 3 s, up to 5 at a
time, in the middle field (`ITEM_RULES.exp_orb` in `server.js`). A VR player picks one up
by walking into it (`item_collected`, like the boxes): the server removes it and sends
`xp_gain { team, amount: 0.1 }` to the table, which adds 10% to that team's bar
(`PowerBar.add_xp`). If that team's bar is already full (last `power_gauge` from the table),
the orb stays and the headset gets `item_collect_refused { id, reason: "xp_full" }`.
Console: `orb` spawns one.

### Picking up boxes and inventory (issue #7, task 4.2)

A VR player picks up a box by walking into it: the headset sends `item_collected { id }`.
The server puts an obstacle in the first free slot of that team's inventory (2 slots, one
obstacle each), removes the box (`item_removed` to everyone) and sends
`inventory { team, slots: [ { kind } | null, ... ] }` to everyone. If the inventory is
full, the box stays and only that headset gets `item_collect_refused { id, reason }`.
Inventories are emptied when a match starts, and sent again when a headset (re)connects
or asks with `inventory_request`. Console: `inventory`, `give blue|red`, `empty`.

### Obstacles (issue #7, task 4.3)

A VR player holds the right grip button to aim (a ghost shows the spot, 8 m ahead) and releases
it to send `obstacle_place_request { x, y }`. The server takes the obstacle from the last
filled inventory slot, moves the position inside the middle field if needed, and sends
`obstacle_placed { id, team, kind, x, y, size_m, hp, max_hp, lifetime_ms, remaining_ms }`
to everyone. It refuses with `obstacle_place_refused { reason }` (to that headset only, the
obstacle stays in the inventory): `empty_inventory`, `too_close_to_obstacle`,
`ball_in_the_way`, `player_in_the_way`.

The obstacles are 6 m squares (60 px on the table), axis-aligned. The table's ball bounces
on them; each time it touches one the table sends `obstacle_hit { id }`. The server
answers `obstacle_hit { id, hp, max_hp }` to everyone, or `obstacle_destroyed { id, reason }`
after 2 hits (`hits`), after 15 s (`expired`), or when the match ends (`cleared`).
Rules in `server.js` (`OBSTACLE_*`). Console: `place blue 0.5 0.3`, `hit <id>`, `obstacles`.

### Ball in VR

The VR scene shows the table's ball (`3D/remote_ball.gd`), placed on the floor by
`3D/board_mapping.gd`. Without the table, `ball demo` in the server console bounces a ball
for 15 s, and `ball 0 0` puts it where the top-left corner of the table screen is: use it
to check the orientation, and fix it with the flip options of the `BoardMapping` node.

Other console commands: `clients`, `reset`, `help`.

### Short games

`npm start` runs the server. Short games for testing:
`GAME_DURATION=20 SPAWN_INTERVAL=2000 npm start` (PowerShell: `$env:GAME_DURATION=20; npm start`).
