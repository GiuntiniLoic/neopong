import { WebSocketServer, WebSocket } from 'ws';
import os from 'os';
import readline from 'readline';

// ---------------------------------------------------------------------------
// Configuration
// ---------------------------------------------------------------------------
const PORT = 8081;
const GAME_DURATION_S = Number(process.env.GAME_DURATION ?? 180);     // 3 minutes, same as board.gd
const COUNTDOWN_S = 4;            // "3, 2, 1, GO!" on the table
const STATE_BROADCAST_MS = 1000;  // game_state sent every second while running
const SPAWN_INTERVAL_MS = Number(process.env.SPAWN_INTERVAL ?? 8000);  // a new board item every 8 s while playing
const MAX_ITEMS = 6;
const ITEM_KINDS = ['exp_orb', 'obstacle_box'];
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

    // VR -> table + other headset
    player_state:       { from: ['vr'], to: 'others' },      // position, rotation, hands
    obstacle_placed:    { from: ['vr'], to: 'others' },
    obstacle_moved:     { from: ['vr'], to: 'others' },
    obstacle_destroyed: { from: ['vr'], to: 'others' },

    // VR -> other headset only
    player_input:       { from: ['vr'], to: 'other_vr' },    // move, look yaw, hand IK targets
    player_anim:        { from: ['vr'], to: 'other_vr' },    // ragdoll, walk, run, punch...

    // Table -> VR headsets (for now the table owns the powers, see PROTOCOL.md)
    power_gauge:        { from: ['table'], to: 'vr' },       // { team, value 0..1 }
    power_activate:     { from: ['table'], to: 'vr' },       // { team, power: slingshot | vacuum }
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
const obstacles = new Map();      // obstacle id -> { data, sender }

// ---------------------------------------------------------------------------
// Server-owned state: game (timer, scores, phase) and board items (spawning)
// ---------------------------------------------------------------------------
const game = {
    phase: 'lobby',               // lobby -> countdown -> playing -> finished
    endsAt: 0,                    // timestamp (ms) at which the current phase ends
    scores: { blue: 0, red: 0 },
    ready: { blue: false, red: false },
};
const items = new Map();          // id -> { id, kind, x, y }
let nextItemId = 1;
let nextClientId = 1;
let nextPingId = 1;
const pendingPings = new Map();   // ping id -> timestamp, for the console "ping" command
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

function targetFilter(target, sender) {
    switch (target) {
        case 'vr':       return (c) => c.role === 'vr';
        case 'table':    return (c) => c.role === 'table';
        case 'other_vr': return (c) => c.role === 'vr' && c !== sender;
        case 'others':   return (c) => c.role && c !== sender;
    }
}

// ---------------------------------------------------------------------------
// Game logic
// ---------------------------------------------------------------------------
function timeLeft() {
    return Math.max(0, Math.ceil((game.endsAt - Date.now()) / 1000));
}

function gameStateMessage() {
    return {
        phase: game.phase,
        time_left: game.phase === 'lobby' ? GAME_DURATION_S : timeLeft(),
        duration: GAME_DURATION_S,
        scores: game.scores,
        ready: game.ready,
    };
}

const broadcastGameState = () => broadcast('game_state', gameStateMessage());

function setPhase(phase, durationS = 0) {
    game.phase = phase;
    game.endsAt = Date.now() + durationS * 1000;
    console.log(`Phase -> ${phase}`);
    if (phase !== 'playing') clearItems();
    broadcastGameState();
}

function clearStoredState() {
    stored.clear();
    obstacles.clear();
}

/** Stores a relayed message (see STORED) or updates the obstacle list. */
function storeRelayed(type, data, sender) {
    if (STORED[type]) {
        stored.set(`${type}:${STORED[type](data)}`, { type, data, sender });
    } else if (type === 'obstacle_placed' || type === 'obstacle_moved') {
        const previous = obstacles.get(data.id)?.data ?? {};
        obstacles.set(data.id, { data: { ...previous, ...data }, sender });
    } else if (type === 'obstacle_destroyed') {
        obstacles.delete(data.id);
    }
}

/** Sends the stored state to a client that just registered, following the routes. */
function sendStoredState(socket) {
    for (const { type, data, sender } of stored.values()) {
        if (sender !== socket && targetFilter(ROUTES[type].to, sender)(socket)) send(socket, type, data);
    }
    for (const { data, sender } of obstacles.values()) {
        if (sender !== socket && targetFilter(ROUTES.obstacle_placed.to, sender)(socket)) {
            send(socket, 'obstacle_placed', data);
        }
    }
}

/** Forgets what a disconnected client sent (its player, its bouncers...). */
function forgetSender(socket) {
    for (const [key, entry] of stored) {
        if (entry.sender === socket) stored.delete(key);
    }
}

function resetGame() {
    clearStoredState();
    for (const [token, session] of vrSessions) {
        if (!session.socket) vrSessions.delete(token);
    }
    game.scores = { blue: 0, red: 0 };
    game.ready = { blue: false, red: false };
    setPhase('lobby');
}

function clearItems() {
    for (const id of items.keys()) broadcast('item_removed', { id });
    items.clear();
}

function spawnItem() {
    if (items.size >= MAX_ITEMS) return;
    const item = {
        id: nextItemId++,
        kind: ITEM_KINDS[Math.floor(Math.random() * ITEM_KINDS.length)],
        // Normalized board coordinates (0..1), with a margin so items aren't on the edges
        x: 0.1 + Math.random() * 0.8,
        y: 0.1 + Math.random() * 0.8,
    };
    items.set(item.id, item);
    sendTo(toRole('vr'), 'item_spawned', item);
}

// Main loop: phase transitions, periodic game_state, item spawning
let lastStateBroadcast = 0;
let lastSpawn = 0;
setInterval(() => {
    const now = Date.now();
    if (game.phase === 'countdown' && now >= game.endsAt) {
        setPhase('playing', GAME_DURATION_S);
        lastSpawn = now;
    } else if (game.phase === 'playing' && now >= game.endsAt) {
        setPhase('finished');
    }

    if ((game.phase === 'countdown' || game.phase === 'playing')
        && now - lastStateBroadcast >= STATE_BROADCAST_MS) {
        lastStateBroadcast = now;
        broadcastGameState();
    }

    if (game.phase === 'playing' && now - lastSpawn >= SPAWN_INTERVAL_MS) {
        lastSpawn = now;
        spawnItem();
    }
}, 100);

// ---------------------------------------------------------------------------
// Messages handled by the server itself
// ---------------------------------------------------------------------------
const HANDLERS = {
    /** First message of every client: { role: 'table' | 'vr', team?: 'blue' | 'red', token?: string } */
    hello(socket, { role, token }) {
        if (role !== 'table' && role !== 'vr') {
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
                    return send(socket, 'error', { message: 'Both VR teams (blue and red) are already taken' });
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
        if (role === 'vr') {
            for (const item of items.values()) send(socket, 'item_spawned', item);
        }
        sendStoredState(socket);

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
            setPhase('countdown', COUNTDOWN_S);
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
        broadcastGameState();
    },

    /** VR: a player grabbed a board item. First one wins if both grab it. */
    item_collected(socket, { id }) {
        if (socket.role !== 'vr') return;
        const item = items.get(id);
        if (!item) return;  // already taken by the other player
        items.delete(id);
        broadcast('item_removed', { id, kind: item.kind, team: socket.team });
    },

    /**
     * VR: a controller event from XRInputReporter
     * { player_id, hand, input, type: pressed|released|float|vector2, value, timestamp_ms }.
     * Button presses/releases are logged and acknowledged (the headset vibrates),
     * analog values are only relayed. Everything is relayed to the other clients.
     */
    xr_input(socket, data) {
        if (socket.role !== 'vr') return;
        if (data.type === 'pressed' || data.type === 'released') {
            console.log(`[VR ${socket.team}] ${data.hand} ${data.input} ${data.type}`);
            send(socket, 'xr_input_ack', { hand: data.hand, input: data.input, type: data.type });
        }
        sendTo((c) => c.role && c !== socket, 'xr_input', { ...data, from: socket.id, team: socket.team });
    },

    /** VR: answer to a server_ping sent from the console (round-trip test). */
    server_ping_ack(socket, { id }) {
        const sentAt = pendingPings.get(id);
        const delay = sentAt ? ` in ${Date.now() - sentAt} ms` : '';
        console.log(`[VR ${socket.team ?? '?'}] answered ping #${id}${delay}`);
    },

    /** Anyone: back to the lobby (replay button, debug...). */
    reset_game() {
        resetGame();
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

console.log(`WebSocket server running on port ${PORT}`);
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
        sendTo(toRole('vr'), 'ball_state', { x, y, vx: 0, vy: 0 });
        console.log(`Ball placed at (${x}, ${y})`);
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
};

function startBallDemo() {
    const RATE_HZ = 20, DURATION_S = 15;
    let x = 0.5, y = 0.5, vx = 0.35, vy = 0.25, ticks = 0;
    const timer = setInterval(() => {
        x += vx / RATE_HZ; y += vy / RATE_HZ;
        if (x < 0 || x > 1) { vx = -vx; x = Math.min(1, Math.max(0, x)); }
        if (y < 0 || y > 1) { vy = -vy; y = Math.min(1, Math.max(0, y)); }
        sendTo(toRole('vr'), 'ball_state', { x, y, vx, vy });
        if (++ticks >= RATE_HZ * DURATION_S) {
            clearInterval(timer);
            sendTo(toRole('vr'), 'ball_state', { x: 0.5, y: 0.5, vx: 0, vy: 0 });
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
