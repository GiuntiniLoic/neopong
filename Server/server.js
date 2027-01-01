import { WebSocketServer, WebSocket } from 'ws';
import os from 'os';
import readline from 'readline';
import dgram from 'dgram';
import { createDemo } from './demo.js';

// ---------------------------------------------------------------------------
// Configuration
// ---------------------------------------------------------------------------
const PORT = 8081;
// Discovery: the games broadcast "NEOPONG_DISCOVER" on this UDP port to find the
// server on the local network, so nobody has to type the PC's IP address anywhere.
const DISCOVERY_PORT = 8082;
const DISCOVERY_MESSAGE = 'NEOPONG_DISCOVER';
const GAME_DURATION_S = Number(process.env.GAME_DURATION ?? 180);     // 3 minutes, same as board.gd
const COUNTDOWN_S = 4;            // "3, 2, 1, GO!" on the table
const REPLAY_WINDOW_S = 5.0;      // seconds of gameplay replayed after a goal
const REPLAY_SPEED = 0.75;        // playback speed during goal replay
const REPLAY_PLAYBACK_S = REPLAY_WINDOW_S / REPLAY_SPEED;
const LAUNCH_DELAY_MS = 2500;     // delay after replay before scoring VR player can launch
const LAUNCH_BUTTON = 'by_button'; // B/Y button on VR controller to relaunch ball
const STATE_BROADCAST_MS = 1000;  // game_state sent every second while running
const SPAWN_INTERVAL_MS = Number(process.env.SPAWN_INTERVAL ?? 8000);  // delay between two spawns of a kind

// Board items spawned by the server (issue #7): item boxes (an obstacle for the inventory)
// and XP orbs (fill the team's XP bar on the table).
//   max:        how many of this kind can be on the board at the same time
//   intervalMs: delay between two spawns, and before a collected one comes back
const ITEM_RULES = {
    obstacle_box: { max: 2, intervalMs: SPAWN_INTERVAL_MS },
    exp_orb:      { max: 5, intervalMs: Number(process.env.ORB_INTERVAL ?? 3000) },
};

// XP orbs: picking one up adds ORB_XP_GAIN (fraction of the bar) to the team's XP bar on
// the table, which owns the bars (xp_gain message). A player whose bar is already full
// cannot pick one up: the orb stays for the other player.
const ORB_XP_GAIN = 0.1;
const XP_FULL = 0.999;   // power_gauge value (0..1, sent by the table) considered full
const FIRST_SPAWN_DELAY_MS = 3000;   // first items appear 3 s after "GO!"

// Inventories (issue #7, task 4.2): each VR team has INVENTORY_SLOTS slots, each
// holding one obstacle. Picking up an item box puts a random obstacle from
// OBSTACLE_KINDS in the first free slot; a full inventory refuses the box.
const INVENTORY_SLOTS = 2;
const OBSTACLE_KINDS = ['obstacle'];   // one generic kind until the obstacles are designed

// Obstacles placed by the VR players (issue #7, task 4.3). The server owns them: it checks
// the request, takes the obstacle out of the inventory, counts the ball's hits (reported by
// the table, which simulates the ball) and removes them after OBSTACLE_MAX_HITS hits or
// OBSTACLE_LIFETIME_MS, whichever comes first.
const OBSTACLE_MAX_HITS = 2;
const OBSTACLE_LIFETIME_MS = Number(process.env.OBSTACLE_LIFETIME ?? 15000);
// Square obstacles, axis-aligned. Keep in sync with the scenes:
// GODOT/3D/obstacles/obstacle_block.tscn (6 m) and GODOT/2D/Game/obstacle/obstacle_block_2d.tscn (60 px).
const OBSTACLE_SIZE_M = 6;
const OBSTACLE_AREA = { minX: 0.21, maxX: 0.79, minY: 0, maxY: 1 };  // middle field, between the camp walls
const OBSTACLE_MIN_GAP_M = 1;        // free space required between two obstacles
const BALL_RADIUS_M = 2.1;

// Where items can spawn, in board coordinates (0..1). x runs along the 128 m of the
// floor, y across its 72 m. The camps end at the walls in test-VR.tscn
// (x ~ 0.21 and x ~ 0.79): items stay in the middle field, a few meters away from them.
const SPAWN_AREA = { minX: 0.27, maxX: 0.73, minY: 0.12, maxY: 0.88 };
const BOARD_SIZE_M = { x: 128, y: 72 };
const MIN_ITEM_DISTANCE_M = 10;      // between two items (boxes and orbs)
const MIN_PLAYER_DISTANCE_M = 6;     // not right on top of a VR player
const TEAMS = ['blue', 'red'];

// ---------------------------------------------------------------------------
// Routing table: messages the server just relays, as described in the spec.
//   from: roles allowed to send it
//   to:   'vr' | 'table' | 'others' (everyone but the sender) | 'other_vr'
// Messages handled by the server itself are in HANDLERS further down.
// ---------------------------------------------------------------------------
const ROUTES = {
    // Table -> VR headsets
    ball_state:         { from: ['table'], to: 'vr' },       // position, velocity
    bouncer_state:      { from: ['table'], to: 'vr' },       // fingers of a rebondisseur
    projectile_state:   { from: ['table'], to: 'vr' },       // { id, x, y, vx, vy }
    projectile_removed: { from: ['table'], to: 'vr' },       // { id }

    // VR -> table + other headset
    player_state:       { from: ['vr'], to: 'others' },      // position, rotation, hands

    // VR -> other headset only
    player_input:       { from: ['vr'], to: 'other_vr' },    // move, look yaw, hand IK targets
    player_anim:        { from: ['vr'], to: 'other_vr' },    // ragdoll, walk, run, punch...

    // Table -> VR headsets (for now the table owns the powers, see PROTOCOL.md)
    power_gauge:        { from: ['table'], to: 'vr' },       // { team, value 0..1 }
    power_activate:     { from: ['table'], to: 'vr' },       // { team, power: slingshot | boost }
};

// Relayed messages whose last value is stored, so a client that (re)connects
// mid-game receives the current state. One value per key (e.g. per team).
const STORED = {
    ball_state:    () => 'ball',
    bouncer_state: (d) => d.team,
    player_state:  (d) => d.team,
    player_input:  (d) => d.team,
    player_anim:   (d) => d.team,
    power_gauge:   (d) => d.team,
};
const stored = new Map();         // "type:key" -> { type, data, sender }
const placedObstacles = new Map(); // obstacle id -> { id, team, kind, x, y, hp, expiresAt }
let nextObstacleId = 1;

// ---------------------------------------------------------------------------
// Server-owned state: game (timer, scores, phase) and board items (spawning)
// ---------------------------------------------------------------------------
const game = {
    phase: 'lobby',               // lobby -> countdown -> playing -> goal_replay -> awaiting_launch -> finished
    endsAt: 0,                    // timestamp (ms) at which the current phase ends
    scores: { blue: 0, red: 0 },
    ready: { blue: false, red: false },
    scoringTeam: null,
    pausedTimeLeftMs: 0,
    pausedAt: 0,
    launchReadyAt: 0,
    launchReadySent: false,
};
const items = new Map();          // id -> { id, kind, x, y }
let nextItemId = 1;
let nextClientId = 1;
let nextPingId = 1;
const pendingPings = new Map();   // ping id -> timestamp, for the console "ping" command
const inventories = {};               // team -> array of INVENTORY_SLOTS slots: { kind } or null
const vrSessions = new Map();     // token -> { id, team, socket } for reconnect identity preservation

const server = new WebSocketServer({ port: PORT, host: '0.0.0.0' });

// ---------------------------------------------------------------------------
// Sending helpers
// ---------------------------------------------------------------------------
function send(socket, type, data = {}) {
    if (socket.readyState === WebSocket.OPEN) {
        socket.send(JSON.stringify({ type, data }));
    }
}

/** Sends to every client matching `filter(client)`. */
function sendTo(filter, type, data = {}) {
    for (const client of server.clients) {
        if (filter(client)) send(client, type, data);
    }
}

const broadcast = (type, data) => sendTo(() => true, type, data);
const toRole = (role) => (c) => c.role === role;

// Spectator screens (role "spectator", GODOT/spectator/) show the VR side: they receive
// everything the headsets receive, but cannot send anything that changes the game.
const isViewer = (c) => c.role === 'vr' || c.role === 'spectator';

function targetFilter(target, sender) {
    switch (target) {
        case 'vr':       return isViewer;
        case 'table':    return (c) => c.role === 'table';
        case 'other_vr': return (c) => (c.role === 'vr' && c !== sender) || c.role === 'spectator';
        case 'others':   return (c) => c.role && c !== sender;
    }
}

// ---------------------------------------------------------------------------
// Game logic
// ---------------------------------------------------------------------------
function timeLeft() {
    if (game.phase === 'goal_replay' || game.phase === 'awaiting_launch') {
        return Math.max(0, Math.ceil(game.pausedTimeLeftMs / 1000));
    }
    return Math.max(0, Math.ceil((game.endsAt - Date.now()) / 1000));
}

function gameStateMessage() {
    return {
        phase: game.phase,
        time_left: game.phase === 'lobby' ? GAME_DURATION_S : timeLeft(),
        duration: GAME_DURATION_S,
        scores: game.scores,
        ready: game.ready,
        scoring_team: game.scoringTeam,
        can_launch: game.phase === 'awaiting_launch' && Date.now() >= game.launchReadyAt,
    };
}

const broadcastGameState = () => broadcast('game_state', gameStateMessage());

function setPhase(phase, durationS = 0) {
    game.phase = phase;
    game.endsAt = Date.now() + durationS * 1000;
    console.log(`Phase -> ${phase}`);
    if (phase === 'lobby' || phase === 'finished') {
        clearItems();
        clearObstacles();
    }
    broadcastGameState();
    demo.onEvent('phase', { phase });
}

function startGoalReplay(team) {
    const now = Date.now();
    game.pausedAt = now;
    game.pausedTimeLeftMs = Math.max(0, game.endsAt - now);
    game.scoringTeam = team;
    game.launchReadyAt = 0;
    game.launchReadySent = false;
    setPhase('goal_replay', REPLAY_PLAYBACK_S);
}

function resumeFromGoal() {
    const now = Date.now();
    const pausedDuration = game.pausedAt > 0 ? Math.max(0, now - game.pausedAt) : 0;
    for (const obstacle of placedObstacles.values()) {
        obstacle.expiresAt += pausedDuration;
    }
    for (const kind of Object.keys(nextSpawnAt)) {
        nextSpawnAt[kind] += pausedDuration;
    }
    const team = game.scoringTeam;
    game.phase = 'playing';
    game.endsAt = now + game.pausedTimeLeftMs;
    game.scoringTeam = null;
    game.pausedTimeLeftMs = 0;
    game.pausedAt = 0;
    game.launchReadyAt = 0;
    game.launchReadySent = false;
    console.log(`Phase -> playing (ball relaunched by ${team})`);
    broadcast('ball_relaunch', { team });
    broadcastGameState();
}

function clearStoredState() {
    stored.clear();
}

/** Stores a relayed message (see STORED). */
function storeRelayed(type, data, sender) {
    if (STORED[type]) {
        stored.set(`${type}:${STORED[type](data)}`, { type, data, sender });
    }
}

/** Sends the stored state to a client that just registered, following the routes. */
function sendStoredState(socket) {
    for (const { type, data, sender } of stored.values()) {
        if (sender !== socket && targetFilter(ROUTES[type].to, sender)(socket)) send(socket, type, data);
    }
    for (const obstacle of placedObstacles.values()) send(socket, 'obstacle_placed', obstacleMessage(obstacle));
}

/** Forgets what a disconnected client sent (its player, its bouncers...). */
function forgetSender(socket) {
    for (const [key, entry] of stored) {
        if (entry.sender === socket) stored.delete(key);
    }
}

// ---------------------------------------------------------------------------
// Obstacles (task 4.3)
// ---------------------------------------------------------------------------
function obstacleMessage(obstacle) {
    return {
        id: obstacle.id, team: obstacle.team, kind: obstacle.kind,
        x: obstacle.x, y: obstacle.y, size_m: OBSTACLE_SIZE_M,
        hp: obstacle.hp, max_hp: OBSTACLE_MAX_HITS,
        lifetime_ms: OBSTACLE_LIFETIME_MS,
        remaining_ms: Math.max(0, obstacle.expiresAt - Date.now()),
    };
}

/** Moves a requested position inside OBSTACLE_AREA, so the whole box stays in the field. */
function clampObstaclePosition(x, y) {
    const halfX = OBSTACLE_SIZE_M / 2 / BOARD_SIZE_M.x;
    const halfY = OBSTACLE_SIZE_M / 2 / BOARD_SIZE_M.y;
    const clamp = (v, min, max) => Math.min(max, Math.max(min, v));
    return {
        x: +clamp(x, OBSTACLE_AREA.minX + halfX, OBSTACLE_AREA.maxX - halfX).toFixed(3),
        y: +clamp(y, OBSTACLE_AREA.minY + halfY, OBSTACLE_AREA.maxY - halfY).toFixed(3),
    };
}

/** Distance in meters from a board point to the edge of an obstacle placed at `pos` (0 inside). */
function distanceToObstacleM(pos, point) {
    const half = OBSTACLE_SIZE_M / 2;
    const dx = Math.max(Math.abs(point.x - pos.x) * BOARD_SIZE_M.x - half, 0);
    const dy = Math.max(Math.abs(point.y - pos.y) * BOARD_SIZE_M.y - half, 0);
    return Math.hypot(dx, dy);
}

/** Why an obstacle cannot be placed at `pos`, or null if it can. */
function obstaclePlacementProblem(pos) {
    for (const other of placedObstacles.values()) {
        const apart = OBSTACLE_SIZE_M + OBSTACLE_MIN_GAP_M;
        if (Math.abs(other.x - pos.x) * BOARD_SIZE_M.x < apart && Math.abs(other.y - pos.y) * BOARD_SIZE_M.y < apart) {
            return 'too_close_to_obstacle';
        }
    }
    const ball = stored.get('ball_state:ball')?.data;
    // Margin: the ball moves ~1.5 m between two ball_state updates
    if (ball && distanceToObstacleM(pos, ball) < BALL_RADIUS_M + 3) return 'ball_in_the_way';
    for (const [key, entry] of stored) {
        if (key.startsWith('player_state:') && distanceToObstacleM(pos, entry.data) < 0.5) return 'player_in_the_way';
    }
    return null;
}

function createObstacle(team, kind, pos) {
    const obstacle = {
        id: nextObstacleId++, team, kind, x: pos.x, y: pos.y,
        hp: OBSTACLE_MAX_HITS, expiresAt: Date.now() + OBSTACLE_LIFETIME_MS,
    };
    placedObstacles.set(obstacle.id, obstacle);
    broadcast('obstacle_placed', obstacleMessage(obstacle));
    console.log(`${team} placed obstacle #${obstacle.id} at (${pos.x}, ${pos.y})`);
    demo.onEvent('obstacle_placed', {}, team);
    return obstacle;
}

/** reason: 'hits' (ball), 'expired' (lifetime over) or 'cleared' (match over / reset). */
function destroyObstacle(id, reason) {
    if (!placedObstacles.delete(id)) return;
    broadcast('obstacle_destroyed', { id, reason });
    if (reason !== 'cleared') console.log(`Obstacle #${id} destroyed (${reason})`);
}

function clearObstacles() {
    for (const id of [...placedObstacles.keys()]) destroyObstacle(id, 'cleared');
}

function expireObstacles(now) {
    for (const obstacle of [...placedObstacles.values()]) {
        if (now >= obstacle.expiresAt) destroyObstacle(obstacle.id, 'expired');
    }
}

function emptyInventories() {
    for (const team of TEAMS) inventories[team] = new Array(INVENTORY_SLOTS).fill(null);
}
emptyInventories();

const inventoryMessage = (team) => ({ team, slots: inventories[team] });
const broadcastInventory = (team) => broadcast('inventory', inventoryMessage(team));

/** Puts an obstacle in the team's first free slot. Returns false if the inventory is full. */
function addToInventory(team, obstacle) {
    const slot = inventories[team].indexOf(null);
    if (slot === -1) return false;
    inventories[team][slot] = obstacle;
    broadcastInventory(team);
    return true;
}

/** New match: empty inventories, then the countdown. */
function startCountdown() {
    if (game.phase !== 'lobby') return;
    emptyInventories();
    for (const team of TEAMS) broadcastInventory(team);
    setPhase('countdown', COUNTDOWN_S);
}

/** keepDemo: true when the demo itself resets the game to start (see demo.js). */
function resetGame(keepDemo = false) {
    if (!keepDemo) demo.stop();
    clearStoredState();
    emptyInventories();
    for (const team of TEAMS) broadcastInventory(team);
    for (const [token, session] of vrSessions) {
        if (!session.socket) vrSessions.delete(token);
    }
    game.scores = { blue: 0, red: 0 };
    game.ready = { blue: false, red: false };
    game.scoringTeam = null;
    game.pausedTimeLeftMs = 0;
    game.pausedAt = 0;
    game.launchReadyAt = 0;
    game.launchReadySent = false;
    setPhase('lobby');
}

function clearItems() {
    for (const id of items.keys()) broadcast('item_removed', { id });
    items.clear();
}

/** Distance in meters between two board positions (0..1). */
function boardDistanceM(a, b) {
    return Math.hypot((a.x - b.x) * BOARD_SIZE_M.x, (a.y - b.y) * BOARD_SIZE_M.y);
}

function countItems(kind) {
    let n = 0;
    for (const item of items.values()) if (item.kind === kind) n++;
    return n;
}

/** A random free position in SPAWN_AREA, or null if none was found. */
function findSpawnPosition() {
    const players = [...stored.entries()]
        .filter(([key]) => key.startsWith('player_state:'))
        .map(([, entry]) => entry.data);
    for (let attempt = 0; attempt < 30; attempt++) {
        const pos = {
            x: SPAWN_AREA.minX + Math.random() * (SPAWN_AREA.maxX - SPAWN_AREA.minX),
            y: SPAWN_AREA.minY + Math.random() * (SPAWN_AREA.maxY - SPAWN_AREA.minY),
        };
        const nearItem = [...items.values()].some((item) => boardDistanceM(pos, item) < MIN_ITEM_DISTANCE_M);
        const nearPlayer = players.some((p) => boardDistanceM(pos, p) < MIN_PLAYER_DISTANCE_M);
        if (!nearItem && !nearPlayer) return pos;
    }
    return null;
}

/** Spawns one item of `kind` if there is room. Returns true if it did. */
function spawnItem(kind) {
    if (countItems(kind) >= ITEM_RULES[kind].max) return false;
    const pos = findSpawnPosition();
    if (!pos) return false;
    placeItem(kind, pos);
    return true;
}

/** Puts an item at a given board position (no limit, no spacing check: used by the demo). */
function placeItem(kind, pos) {
    const item = { id: nextItemId++, kind, x: +pos.x.toFixed(3), y: +pos.y.toFixed(3) };
    items.set(item.id, item);
    sendTo(isViewer, 'item_spawned', item);
    console.log(`Spawned ${kind} #${item.id} at (${item.x}, ${item.y})`);
    return item;
}

const nextSpawnAt = {};   // kind -> timestamp of its next spawn attempt

function scheduleFirstSpawns(now) {
    for (const kind of Object.keys(ITEM_RULES)) nextSpawnAt[kind] = now + FIRST_SPAWN_DELAY_MS;
}

function updateSpawns(now) {
    for (const [kind, rule] of Object.entries(ITEM_RULES)) {
        if (now < nextSpawnAt[kind] || countItems(kind) >= rule.max) continue;
        // Spawned: wait the interval. No free spot (players everywhere?): retry in 1 s.
        nextSpawnAt[kind] = now + (spawnItem(kind) ? rule.intervalMs : 1000);
    }
}

// Main loop: phase transitions, periodic game_state, item spawning
let lastStateBroadcast = 0;
// Guided demo (demo.js): gets the game's helpers it needs
const demo = createDemo({
    clients: () => server.clients,
    stored,
    inventories,
    broadcast,
    sendTo,
    toRole,
    resetGame,
    startCountdown,
    setPhase,
    placeItem,
    addToInventory,
    setXp: (team, value) => sendTo(toRole('table'), 'demo_set_xp', { team, value }),
    clampToField: (pos) => ({
        x: Math.min(SPAWN_AREA.maxX, Math.max(SPAWN_AREA.minX, pos.x)),
        y: Math.min(SPAWN_AREA.maxY, Math.max(SPAWN_AREA.minY, pos.y)),
    }),
    obstacleKind: OBSTACLE_KINDS[0],
});

setInterval(() => {
    const now = Date.now();
    if (game.phase === 'countdown' && now >= game.endsAt) {
        setPhase('playing', GAME_DURATION_S);
        scheduleFirstSpawns(now);
    } else if (game.phase === 'goal_replay' && now >= game.endsAt) {
        game.launchReadyAt = now + LAUNCH_DELAY_MS;
        game.launchReadySent = false;
        setPhase('awaiting_launch', 0);
    } else if (game.phase === 'awaiting_launch' && !game.launchReadySent && now >= game.launchReadyAt) {
        game.launchReadySent = true;
        broadcast('launch_ready', { team: game.scoringTeam });
        broadcastGameState();
    } else if (game.phase === 'playing' && demo.isActive()) {
        game.endsAt = now + GAME_DURATION_S * 1000;   // demo: the timer is frozen
    } else if (game.phase === 'playing' && now >= game.endsAt) {
        setPhase('finished');
    }

    if ((game.phase === 'countdown' || game.phase === 'playing')
        && now - lastStateBroadcast >= STATE_BROADCAST_MS) {
        lastStateBroadcast = now;
        broadcastGameState();
    }

    if (game.phase === 'playing' && !demo.isActive()) {
        updateSpawns(now);   // during the demo, the steps place the items themselves
    }
    if (game.phase === 'playing') {
        expireObstacles(now);
    }
    demo.tick(now);
}, 100);

// ---------------------------------------------------------------------------
// Messages handled by the server itself
// ---------------------------------------------------------------------------
const HANDLERS = {
    /** First message of every client: { role: 'table' | 'vr' | 'spectator', token?: string } */
    hello(socket, { role, token }) {
        if (role !== 'table' && role !== 'vr' && role !== 'spectator') {
            return send(socket, 'error', { message: `Unknown role '${role}'` });
        }

        let assignedTeam = null;
        if (role === 'vr') {
            const sessionToken = typeof token === 'string' && token.length > 0 ? token : `anon-${socket.id}`;
            const existing = vrSessions.get(sessionToken);

            if (existing) {
                // Reconnecting player: preserve their original id and team.
                if (existing.socket && existing.socket !== socket) {
                    existing.socket.replaced = true;
                    forgetSender(existing.socket);
                    existing.socket.close(1000, 'Replaced by reconnect');
                }
                socket.id = existing.id;
                assignedTeam = existing.team;
                existing.socket = socket;
                socket.vrToken = sessionToken;
            } else {
                // New VR player: max 2 connected VR players at a time.
                const connectedTeams = new Set(
                    [...vrSessions.values()].filter((s) => s.socket !== null).map((s) => s.team)
                );
                if (connectedTeams.size >= TEAMS.length) {
                    return send(socket, 'error', { message: 'Les deux équipes VR (bleue et rouge) sont déjà prises' });
                }

                // Prefer a completely unreserved team; otherwise reclaim a disconnected slot.
                const reservedTeams = new Set([...vrSessions.values()].map((s) => s.team));
                assignedTeam = TEAMS.find((t) => !reservedTeams.has(t))
                    ?? TEAMS.find((t) => !connectedTeams.has(t));

                for (const [oldToken, session] of vrSessions) {
                    if (session.team === assignedTeam && session.socket === null) {
                        vrSessions.delete(oldToken);
                    }
                }

                vrSessions.set(sessionToken, { id: socket.id, team: assignedTeam, socket });
                socket.vrToken = sessionToken;
            }
        }

        socket.role = role;
        socket.team = assignedTeam;
        console.log(`Client #${socket.id} is ${role}${socket.team ? ` (${socket.team})` : ''}`);

        send(socket, 'hello_ack', { id: socket.id, role, team: socket.team });
        // Catch-up so a client joining mid-game is in sync
        send(socket, 'game_state', gameStateMessage());
        if (role === 'vr' || role === 'spectator') {
            for (const item of items.values()) send(socket, 'item_spawned', item);
        }
        sendStoredState(socket);
        demo.catchUp((type, data) => send(socket, type, data));
        for (const team of TEAMS) send(socket, 'inventory', inventoryMessage(team));

        // Notify the new client about already-connected VR players, and vice versa
        for (const client of server.clients) {
            if (client !== socket && client.role === 'vr') {
                send(socket, 'client_joined', { id: client.id, role: client.role, team: client.team });
            }
        }
        sendTo((c) => c !== socket, 'client_joined', { id: socket.id, role, team: socket.team });
    },

    ping(socket, data) {
        send(socket, 'pong', data);
    },

    /** Table: a team holds (or releases) its rebondisseur before the match. */
    players_ready(socket, { team, ready }) {
        if (socket.role !== 'table' || !TEAMS.includes(team)) return;
        if (game.ready[team] === Boolean(ready)) return;
        game.ready[team] = Boolean(ready);

        if (game.phase === 'lobby' && game.ready.blue && game.ready.red) {
            startCountdown();
        } else {
            // Once the countdown has started the match is committed, like on the table
            broadcastGameState();
        }
    },

    /** Table: the ball entered a goal zone. `team` is the team that gets the point. */
    goal(socket, { team }) {
        if (socket.role !== 'table' || game.phase !== 'playing' || !TEAMS.includes(team)) return;
        game.scores[team] += 1;
        console.log(`Goal for ${team}: blue ${game.scores.blue} - red ${game.scores.red}`);
        broadcast('goal', { team, scores: game.scores });
        if (demo.isActive()) {
            broadcastGameState();
        } else {
            startGoalReplay(team);
        }
        demo.onEvent('goal', { team });
    },

    /** VR: a player grabbed a board item. First one wins if both grab it. */
    item_collected(socket, { id }) {
        if (socket.role !== 'vr') return;
        const item = items.get(id);
        if (!item) return;  // already taken by the other player
        if (item.kind === 'exp_orb') {
            const gauge = stored.get(`power_gauge:${socket.team}`)?.data?.value ?? 0;
            if (gauge >= XP_FULL) {
                // Full bar: the orb stays on the field for the other player
                return send(socket, 'item_collect_refused', { id, reason: 'xp_full' });
            }
            sendTo(toRole('table'), 'xp_gain', { team: socket.team, amount: ORB_XP_GAIN });
        }
        if (item.kind === 'obstacle_box') {
            const obstacle = { kind: OBSTACLE_KINDS[Math.floor(Math.random() * OBSTACLE_KINDS.length)] };
            if (!addToInventory(socket.team, obstacle)) {
                // Full: the box stays on the board, the headset shows it
                return send(socket, 'item_collect_refused', { id, reason: 'inventory_full' });
            }
        }
        items.delete(id);
        broadcast('item_removed', { id, kind: item.kind, team: socket.team });
        console.log(`${socket.team} collected ${item.kind} #${id}`);
        demo.onEvent('item_collected', { kind: item.kind }, socket.team);
        // The freed slot is refilled after the usual interval, not instantly
        const rule = ITEM_RULES[item.kind];
        if (rule) nextSpawnAt[item.kind] = Math.max(nextSpawnAt[item.kind] ?? 0, Date.now() + rule.intervalMs);
    },

    /**
     * VR: a controller event from XRInputReporter
     * { player_id, hand, input, type: pressed|released|float|vector2, value, timestamp_ms }.
     * Relayed to the other clients (the table uses it, see board.gd).
     */
    xr_input(socket, data) {
        if (socket.role !== 'vr') return;
        sendTo((c) => c.role && c !== socket, 'xr_input', { ...data, from: socket.id, team: socket.team });
        if (game.phase === 'awaiting_launch'
            && socket.team === game.scoringTeam
            && data.input === LAUNCH_BUTTON
            && data.type === 'pressed'
            && Date.now() >= game.launchReadyAt) {
            resumeFromGoal();
        }
    },

    /** VR: answer to a server_ping sent from the console (round-trip test). */
    server_ping_ack(socket, { id }) {
        const sentAt = pendingPings.get(id);
        const delay = sentAt ? ` in ${Date.now() - sentAt} ms` : '';
        console.log(`[VR ${socket.team ?? '?'}] answered ping #${id}${delay}`);
    },

    /**
     * VR: places an obstacle from its inventory at a board position { x, y } (0..1).
     * The position is moved inside the middle field if needed. Refused (the obstacle
     * stays in the inventory) if it would overlap another obstacle, the ball or a player.
     */
    obstacle_place_request(socket, { x, y }) {
        if (socket.role !== 'vr') return;
        const refuse = (reason) => send(socket, 'obstacle_place_refused', { reason });
        const slots = inventories[socket.team];
        const slot = slots.findLastIndex((content) => content !== null);
        if (slot === -1) return refuse('empty_inventory');
        if (!Number.isFinite(x) || !Number.isFinite(y)) return refuse('bad_position');

        const pos = clampObstaclePosition(x, y);
        const problem = obstaclePlacementProblem(pos);
        if (problem) return refuse(problem);

        const { kind } = slots[slot];
        slots[slot] = null;           // the last filled slot is used first
        broadcastInventory(socket.team);
        createObstacle(socket.team, kind, pos);
    },

    /** Table: the ball hit an obstacle (the table simulates the ball). */
    obstacle_hit(socket, { id }) {
        if (socket.role !== 'table') return;
        const obstacle = placedObstacles.get(id);
        if (!obstacle) return;
        obstacle.hp -= 1;
        demo.onEvent('obstacle_hit', { id });
        if (obstacle.hp <= 0) return destroyObstacle(id, 'hits');
        broadcast('obstacle_hit', { id, hp: obstacle.hp, max_hp: OBSTACLE_MAX_HITS });
    },

    /** VR: asks for the inventories again (the inventory display was just created). */
    inventory_request(socket) {
        for (const team of TEAMS) send(socket, 'inventory', inventoryMessage(team));
    },

    /** Anyone: back to the lobby (replay button, debug...). Ends the demo. */
    reset_game() {
        resetGame();
    },

    /** Table: the Demo button of the title screen starts the guided demo (demo.js). */
    demo_start(socket) {
        if (socket.role === 'table') demo.start();
    },

    /** Table: the presenter skips the current demo step. */
    demo_next(socket) {
        if (socket.role === 'table') demo.next();
    },

    /** Table: a normal match was opened (Play button): end a demo still running. */
    demo_stop(socket) {
        if (socket.role === 'table' && demo.isActive()) resetGame();
    },
};

// ---------------------------------------------------------------------------
// Connections
// ---------------------------------------------------------------------------
server.on('connection', (socket, request) => {
    socket.id = nextClientId++;
    socket.role = null;
    console.log(`Client #${socket.id} connected from ${request.socket.remoteAddress}`);
    send(socket, 'welcome', { id: socket.id });

    socket.on('message', (raw) => {
        let message;
        try {
            message = JSON.parse(raw.toString());
        } catch {
            return console.warn(`Client #${socket.id} sent non-JSON data: ${raw}`);
        }
        const { type, data = {} } = message;

        if (HANDLERS[type]) {
            return HANDLERS[type](socket, data);
        }

        const route = ROUTES[type];
        if (!route) {
            return send(socket, 'error', { message: `Unknown message type '${type}'` });
        }
        if (!route.from.includes(socket.role)) {
            return send(socket, 'error', {
                message: `'${type}' can only be sent by: ${route.from.join(', ')} (you are: ${socket.role ?? 'unregistered, send hello first'})`,
            });
        }
        const relayed = { ...data, from: socket.id, team: data.team ?? socket.team };
        storeRelayed(type, relayed, socket);
        sendTo(targetFilter(route.to, socket), type, relayed);
        demo.onEvent(type, relayed, socket.team);
    });

    socket.on('close', () => {
        if (socket.replaced) return;
        console.log(`Client #${socket.id} (${socket.role ?? 'unregistered'}) disconnected`);
        if (socket.vrToken && vrSessions.has(socket.vrToken)) {
            const session = vrSessions.get(socket.vrToken);
            if (session.socket === socket) session.socket = null;
        }
        forgetSender(socket);
        if (socket.role) broadcast('client_left', { id: socket.id, role: socket.role, team: socket.team });
    });

    socket.on('error', (err) => console.error(`Client #${socket.id} error:`, err.message));
});

// ---------------------------------------------------------------------------
// Discovery (UDP): answers the games looking for the server
// ---------------------------------------------------------------------------
const discovery = dgram.createSocket({ type: 'udp4', reuseAddr: true });
const discoveredBy = new Set();   // addresses already logged, to avoid one line per second
discovery.on('message', (message, remote) => {
    if (message.toString().trim() !== DISCOVERY_MESSAGE) return;
    const reply = Buffer.from(JSON.stringify({ service: 'neopong', port: PORT }));
    discovery.send(reply, remote.port, remote.address);
    if (!discoveredBy.has(remote.address)) {
        discoveredBy.add(remote.address);
        console.log(`Found by a game at ${remote.address}`);
    }
});
discovery.on('error', (err) => {
    console.warn(`Discovery disabled (${err.message}): games must be given the address by hand`);
    discovery.close();
});
discovery.bind(DISCOVERY_PORT, '0.0.0.0');

console.log(`WebSocket server running on port ${PORT} (games find it automatically on UDP ${DISCOVERY_PORT})`);
console.log(`  This computer:   ws://localhost:${PORT}`);
for (const nets of Object.values(os.networkInterfaces())) {
    for (const net of nets ?? []) {
        if (net.family === 'IPv4' && !net.internal) {
            console.log(`  Other devices:   ws://${net.address}:${PORT}`);
        }
    }
}

// ---------------------------------------------------------------------------
// Console commands (type them in the terminal running the server)
// ---------------------------------------------------------------------------
const COMMANDS = {
    help() {
        console.log('Commands:');
        console.log('  ping [message]  send server_ping to every VR headset (they vibrate and answer)');
        console.log('  ball <x> <y>    put the ball at a board position (0..1) on the headsets');
        console.log('  ball demo       a ball bouncing around the board for 15 s');
        console.log('  box             spawn an item box now (max 2), to test in VR');
        console.log('  orb             spawn an XP orb now (max 5), to test in VR');
        console.log('  items           list the items on the board');
        console.log('  inventory       show both teams\' inventories');
        console.log('  give <team>     put an obstacle in a team\'s inventory');
        console.log('  empty           empty both inventories');
        console.log('  place <team> <x> <y>  place an obstacle (0..1) without the inventory');
        console.log('  hit <id>        as if the ball hit obstacle <id>');
        console.log('  obstacles       list the placed obstacles');
        console.log('  demo            start the guided demo');
        console.log('  next            skip the current demo step');
        console.log('  clients         list connected clients');
        console.log('  reset           back to the lobby, scores at 0');
    },
    ping(message = 'Hello from the server!') {
        const headsets = [...server.clients].filter((c) => c.role === 'vr');
        if (headsets.length === 0) return console.log('No VR headset connected.');
        const id = nextPingId++;
        pendingPings.set(id, Date.now());
        sendTo(toRole('vr'), 'server_ping', { id, message });
        console.log(`Ping #${id} sent to ${headsets.length} headset(s)`);
    },
    /**
     * ball <x> <y>   puts the ball at a board position (0..1) on every headset
     * ball demo      a ball bouncing around the board for 15 s
     * Useful to check the 3D ball without the table (stop the table first,
     * otherwise its own ball_state messages win).
     */
    ball(args = '') {
        const [a, b] = args.split(' ');
        if (a === 'demo') return startBallDemo();
        const x = Number(a), y = Number(b);
        if (Number.isNaN(x) || Number.isNaN(y)) return console.log('Usage: ball <x> <y> (0..1) or ball demo');
        sendTo(isViewer, 'ball_state', { x, y, vx: 0, vy: 0 });
        console.log(`Ball placed at (${x}, ${y})`);
    },
    /** box: spawns an item box now (any phase, ignores the timer), to test in VR. */
    box() {
        if (!spawnItem('obstacle_box')) console.log(`No box spawned: already ${ITEM_RULES.obstacle_box.max} on the board, or no free spot.`);
    },
    /** orb: spawns an XP orb now (any phase, ignores the timer), to test in VR. */
    orb() {
        if (!spawnItem('exp_orb')) console.log(`No orb spawned: already ${ITEM_RULES.exp_orb.max} on the board, or no free spot.`);
    },
    /** items: lists the items on the board. */
    items() {
        if (items.size === 0) return console.log('No item on the board.');
        for (const item of items.values()) console.log(`  #${item.id} ${item.kind} at (${item.x}, ${item.y})`);
    },
    /** inventory: shows both teams' inventories. */
    inventory() {
        for (const team of TEAMS) {
            console.log(`  ${team}: [${inventories[team].map((s) => (s ? s.kind : '-')).join(', ')}]`);
        }
    },
    /** give <team>: puts an obstacle in a team's inventory, as if it picked up a box. */
    give(team = '') {
        if (!TEAMS.includes(team)) return console.log('Usage: give blue|red');
        console.log(addToInventory(team, { kind: OBSTACLE_KINDS[0] }) ? `Obstacle given to ${team}` : `${team} inventory is full`);
    },
    /** empty: empties both inventories. */
    empty() {
        emptyInventories();
        for (const team of TEAMS) broadcastInventory(team);
        console.log('Inventories emptied');
    },
    /** place <team> <x> <y>: places an obstacle without using the inventory, to test. */
    place(args = '') {
        const [team, a, b] = args.split(' ');
        const x = Number(a), y = Number(b);
        if (!TEAMS.includes(team) || Number.isNaN(x) || Number.isNaN(y)) return console.log('Usage: place blue|red <x> <y> (0..1)');
        const pos = clampObstaclePosition(x, y);
        const problem = obstaclePlacementProblem(pos);
        if (problem) return console.log(`Not placed: ${problem}`);
        createObstacle(team, OBSTACLE_KINDS[0], pos);
    },
    /** hit <id>: as if the ball hit obstacle <id>. */
    hit(args = '') {
        const id = Number(args);
        const obstacle = placedObstacles.get(id);
        if (!obstacle) return console.log(`No obstacle #${args}`);
        obstacle.hp -= 1;
        if (obstacle.hp <= 0) destroyObstacle(id, 'hits');
        else broadcast('obstacle_hit', { id, hp: obstacle.hp, max_hp: OBSTACLE_MAX_HITS });
    },
    /** obstacles: lists the placed obstacles. */
    obstacles() {
        if (placedObstacles.size === 0) return console.log('No obstacle on the board.');
        for (const o of placedObstacles.values()) {
            console.log(`  #${o.id} ${o.team} at (${o.x}, ${o.y}) hp ${o.hp}/${OBSTACLE_MAX_HITS}, ${Math.ceil((o.expiresAt - Date.now()) / 1000)} s left`);
        }
    },
    /** demo: starts the guided demo (like the table's Demo button). */
    demo() {
        demo.start();
    },
    /** next: skips the current demo step. */
    next() {
        if (!demo.isActive()) return console.log('No demo running (type "demo" to start one).');
        demo.next();
    },
    clients() {
        if (server.clients.size === 0) return console.log('No client connected.');
        for (const c of server.clients) {
            console.log(`  #${c.id} ${c.role ?? 'unregistered'}${c.team ? ` (${c.team})` : ''}`);
        }
    },
    reset() {
        resetGame();
    },
    /** goal <blue|red>: simulates a goal for testing replay & relaunch. */
    goal(team = '') {
        if (game.phase !== 'playing' || !TEAMS.includes(team)) {
            return console.log('Usage: goal blue|red (while playing)');
        }
        game.scores[team] += 1;
        console.log(`Goal (console) for ${team}: blue ${game.scores.blue} - red ${game.scores.red}`);
        broadcast('goal', { team, scores: game.scores });
        startGoalReplay(team);
    },
};

function startBallDemo() {
    const RATE_HZ = 20, DURATION_S = 15;
    let x = 0.5, y = 0.5, vx = 0.35, vy = 0.25, ticks = 0;
    const timer = setInterval(() => {
        x += vx / RATE_HZ; y += vy / RATE_HZ;
        if (x < 0 || x > 1) { vx = -vx; x = Math.min(1, Math.max(0, x)); }
        if (y < 0 || y > 1) { vy = -vy; y = Math.min(1, Math.max(0, y)); }
        sendTo(isViewer, 'ball_state', { x, y, vx, vy });
        if (++ticks >= RATE_HZ * DURATION_S) {
            clearInterval(timer);
            sendTo(isViewer, 'ball_state', { x: 0.5, y: 0.5, vx: 0, vy: 0 });
            console.log('Ball demo finished');
        }
    }, 1000 / RATE_HZ);
    console.log(`Ball demo: bouncing for ${DURATION_S} s`);
}

{
    console.log('Type "help" for the list of commands.');
    readline.createInterface({ input: process.stdin }).on('line', (line) => {
        const [command, ...args] = line.trim().split(/\s+/);
        if (!command) return;
        if (COMMANDS[command]) COMMANDS[command](args.join(' ') || undefined);
        else console.log(`Unknown command "${command}", type "help".`);
    });
}
