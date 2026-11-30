import { WebSocketServer, WebSocket } from 'ws';
import os from 'os';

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
    player_anim:        { from: ['vr'], to: 'other_vr' },    // ragdoll, walk, run, punch...

    // VR -> table
    power_gauge:        { from: ['vr'], to: 'table' },
    power_activate:     { from: ['vr'], to: 'table' },       // slingshot / vacuum
};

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

function resetGame() {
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
    /** First message of every client: { role: 'table' | 'vr', team?: 'blue' | 'red' } */
    hello(socket, { role, team }) {
        if (role !== 'table' && role !== 'vr') {
            return send(socket, 'error', { message: `Unknown role '${role}'` });
        }
        if (role === 'vr' && !TEAMS.includes(team)) {
            return send(socket, 'error', { message: "A VR client needs a team: 'blue' or 'red'" });
        }
        socket.role = role;
        socket.team = role === 'vr' ? team : null;
        console.log(`Client #${socket.id} is ${role}${socket.team ? ` (${socket.team})` : ''}`);

        send(socket, 'hello_ack', { id: socket.id, role, team: socket.team });
        // Catch-up so a client joining mid-game is in sync
        send(socket, 'game_state', gameStateMessage());
        if (role === 'vr') {
            for (const item of items.values()) send(socket, 'item_spawned', item);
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
        } else if (game.phase === 'countdown' && !(game.ready.blue && game.ready.red)) {
            setPhase('lobby');  // someone let go during the countdown
        } else {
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
        sendTo(targetFilter(route.to, socket), type, { ...data, from: socket.id, team: data.team ?? socket.team });
    });

    socket.on('close', () => {
        console.log(`Client #${socket.id} (${socket.role ?? 'unregistered'}) disconnected`);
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
