// ---------------------------------------------------------------------------
// Guided demo (scenario V3): the server walks the table players and the VR
// players through the game, one step at a time. Each step sends instructions to
// every device (demo_step message: table, VR headsets, spectator screens) and
// moves on when the players have done the action. The presenter can skip a step
// (Skip button on the table, or "next" in the server console).
//
// During the demo the match timer is frozen and no item spawns on its own: the
// steps place the boxes and orbs right next to the VR players when they need them.
// Started by the table's Demo button (demo_start), ended by reset_game (Replay).
// ---------------------------------------------------------------------------

// A step never blocks the demo longer than this (players stuck, headset off...)
const STEP_TIMEOUT_MS = 90000;

/**
 * ctx: what the demo needs from server.js (see the call to createDemo there):
 *   clients(), stored, inventories, broadcast(), sendTo(), toRole(), resetGame(keepDemo),
 *   startCountdown(), setPhase(), placeItem(kind, pos), addToInventory(team, obstacle),
 *   setXp(team, value), clampToField(pos), obstacleKind
 */
export function createDemo(ctx) {
    let active = false;
    let index = -1;
    let step = null;   // state of the current step: { startedAt, done: {team: true}, ... }

    // --- Helpers ----------------------------------------------------------------
    const vrTeams = () => [...new Set([...ctx.clients()]
        .filter((c) => c.role === 'vr' && c.team).map((c) => c.team))];
    const tableConnected = () => [...ctx.clients()].some((c) => c.role === 'table');
    const allVrDone = () => vrTeams().every((team) => step.done[team]);
    const playerPos = (team) => ctx.stored.get(`player_state:${team}`)?.data;

    /** A spot a few meters in front of the team's VR player, toward the middle field. */
    function nearPlayer(team, sideOffset = 0) {
        const player = playerPos(team) ?? { x: team === 'blue' ? 0.92 : 0.08, y: 0.5 };
        const towardCenter = player.x < 0.5 ? 0.07 : -0.07;
        return ctx.clampToField({ x: player.x + towardCenter, y: player.y + sideOffset });
    }

    /** Marks a team's part of the step as done (shown as a check on its devices). */
    function done(team) {
        if (!team || step.done[team]) return;
        step.done[team] = true;
        announce();
    }

    /** The step is finished: move to the next one after `delayMs` (time to see the result). */
    function complete(delayMs = 0) {
        if (step.completing) return;
        step.completing = true;
        step.nextAt = Date.now() + delayMs;
        announce();
    }

    // --- Steps ------------------------------------------------------------------
    // Texts: `table` for the table (both ends), `vr` for the headsets, `spectator`
    // for the spectator screen. on(type, data, team) receives the game's events.
    const STEPS = [
        {
            id: 'welcome',
            title: 'Welcome to Neopong',
            table: 'Two teams, blue and red: two players at the table and one in VR per team. Waiting for the VR players...',
            vr: 'Welcome! You are in the 3D version of the table. Look around: your team\'s camp is around you.',
            spectator: 'The players are joining: the table and the VR headsets.',
            tick(now) {
                if (tableConnected() && vrTeams().length > 0 && now - step.startedAt > 4000) complete();
            },
        },
        {
            id: 'lobby',
            title: 'Get ready',
            table: 'Each team: put TWO FINGERS in your zone. A green line appears between them: it is your bouncer.',
            vr: 'Your table teammates are getting ready. Meanwhile, move with the LEFT JOYSTICK: the direction follows your head.',
            spectator: 'Each team puts two fingers on the table to get ready.',
            noTimeout: true,
            skip: () => ctx.startCountdown(),
            on(type, data) {
                if (type === 'phase' && data.phase === 'countdown') complete();
            },
        },
        {
            id: 'countdown',
            title: '3, 2, 1, GO!',
            table: 'Keep your fingers down: the ball starts after GO!',
            vr: 'The match starts: the ball is going to roll on the floor!',
            spectator: 'Countdown: the match starts.',
            noTimeout: true,
            skip: () => {},
            on(type, data) {
                if (type === 'phase' && data.phase === 'playing') complete();
            },
        },
        {
            id: 'ball',
            title: 'Ball and bouncers',
            table: 'Send the ball back with the line between your fingers. Spread them too far apart and the line breaks: put them down again!',
            vr: 'Walk around and AVOID THE BALL: it pushes you! Only your table teammates can hit it.',
            spectator: 'The table plays the ball, the VR players dodge it.',
            enter() {
                // Where each VR player stands when the step starts
                step.start = {};
                for (const team of vrTeams()) {
                    const pos = playerPos(team);
                    if (pos) step.start[team] = { x: pos.x, y: pos.y };
                }
            },
            on(type, data, team) {
                if (type !== 'player_state' || !team) return;
                step.start[team] ??= { x: data.x, y: data.y };
                const from = step.start[team];
                if (Math.hypot((data.x - from.x) * 128, (data.y - from.y) * 72) >= 8) done(team);
            },
            tick(now) {
                if (allVrDone() && now - step.startedAt >= 15000) complete();
            },
        },
        {
            id: 'goal_and_box',
            title: 'Goals and item boxes',
            table: 'Score a GOAL: send the ball into the other team\'s goal!',
            vr: 'A rainbow ? BOX appeared near you: walk into it! It goes into your inventory (top left).',
            spectator: 'The table tries to score while the VR players pick up item boxes.',
            enter() {
                for (const team of vrTeams()) ctx.placeItem('obstacle_box', nearPlayer(team));
            },
            on(type, data, team) {
                if (type === 'goal') { step.goal = true; announce(); }
                if (type === 'item_collected' && data.kind === 'obstacle_box') done(team);
                if (step.goal && allVrDone()) complete(1500);
            },
        },
        {
            id: 'obstacle',
            title: 'Placing a wall',
            table: 'Your VR teammate places a WALL on the field: the ball bounces on it. It breaks after 2 hits or 15 seconds.',
            vr: 'Hold the RIGHT GRIP: a green ghost shows where the wall goes. Release it to place the wall!',
            spectator: 'The VR players place walls: they appear on the table and deflect the ball.',
            enter() {
                // Everyone gets something to place, even if the box was skipped
                for (const team of vrTeams()) {
                    if (ctx.inventories[team].every((slot) => slot === null)) {
                        ctx.addToInventory(team, { kind: ctx.obstacleKind });
                    }
                }
            },
            on(type, data, team) {
                if (type === 'obstacle_placed') done(team);
                if (allVrDone()) complete(6000);
            },
        },
        {
            id: 'orbs',
            title: 'XP orbs',
            table: 'Watch your XP BAR (your team\'s zone): it fills by 10% each time your VR teammate grabs a green orb.',
            vr: 'Grab a GREEN ORB: it fills your team\'s XP bar (top right) by 10%.',
            spectator: 'The VR players collect XP orbs to fill their team\'s bar.',
            enter() {
                for (const team of vrTeams()) {
                    ctx.placeItem('exp_orb', nearPlayer(team, -0.06));
                    ctx.placeItem('exp_orb', nearPlayer(team, 0.06));
                }
            },
            on(type, data, team) {
                if (type === 'item_collected' && data.kind === 'exp_orb') done(team);
                if (allVrDone()) complete(2000);
            },
        },
        {
            id: 'slingshot',
            title: 'Slingshot (VR to table)',
            table: 'Your bar is half full: ask your VR teammate to press X! Then put 5 fingers on the slingshot and pull a 6th finger back to shoot.',
            vr: 'Your XP bar is half full: press X (LEFT hand) to give your table teammates the SLINGSHOT!',
            spectator: 'The VR player activates the slingshot, the table shoots it.',
            enter() {
                for (const team of ['blue', 'red']) ctx.setXp(team, 0.5);
            },
            on(type, data, team) {
                if (type === 'power_activate' && data.power === 'slingshot') {
                    done(data.team ?? team);
                    step.activatedAt ??= Date.now();
                }
                if (type === 'projectile_state') step.shot = true;
            },
            tick(now) {
                if (allVrDone() && (step.shot || now - (step.activatedAt ?? now) > 25000)) complete(2000);
            },
        },
        {
            id: 'boost',
            title: 'Boost (table to VR)',
            table: 'Your bar is FULL: press your BOOST button and tell your VR teammate to run!',
            vr: 'When your table teammates boost you, RUN: you are faster for 5 seconds!',
            spectator: 'The table gives its VR player a speed boost.',
            enter() {
                for (const team of ['blue', 'red']) ctx.setXp(team, 1);
            },
            on(type, data, team) {
                if (type === 'power_activate' && data.power === 'boost') done(data.team ?? team);
                if (allVrDone()) complete(6000);
            },
        },
        {
            id: 'end',
            title: 'Demo complete',
            table: 'That\'s Neopong! Press REPLAY to play a real match.',
            vr: 'That\'s Neopong! Thanks for playing.',
            spectator: 'End of the demo.',
            noTimeout: true,
            skip: () => {},
            enter() { ctx.setPhase('finished'); },
        },
    ];

    // --- Running the demo --------------------------------------------------------
    function message() {
        if (!active) return { active: false };
        const s = STEPS[index];
        return {
            active: true, index, total: STEPS.length, id: s.id, title: s.title,
            table: s.table, vr: s.vr, spectator: s.spectator,
            done: { ...step.done }, complete: !!step.completing, vr_teams: vrTeams(),
        };
    }

    function announce() {
        ctx.broadcast('demo_step', message());
    }

    function goTo(i) {
        index = Math.min(i, STEPS.length - 1);
        step = { startedAt: Date.now(), done: {} };
        console.log(`Demo step ${index + 1}/${STEPS.length}: ${STEPS[index].title}`);
        STEPS[index].enter?.();
        announce();
    }

    return {
        isActive: () => active,

        start() {
            ctx.resetGame(true);
            active = true;
            console.log('Demo started');
            goTo(0);
        },

        stop() {
            if (!active) return;
            active = false;
            console.log('Demo stopped');
            announce();
        },

        /** Presenter: skip the current step. */
        next() {
            if (!active) return;
            const s = STEPS[index];
            if (s.skip) s.skip();
            else if (index < STEPS.length - 1) goTo(index + 1);
        },

        /** Game events from server.js: phase, goal, item_collected, obstacle_placed, power_activate... */
        onEvent(type, data = {}, team = null) {
            if (!active || !step || step.completing) return;
            STEPS[index].on?.(type, data, team);
        },

        tick(now) {
            if (!active || !step) return;
            if (step.completing) {
                if (now >= step.nextAt && index < STEPS.length - 1) goTo(index + 1);
                return;
            }
            STEPS[index].tick?.(now);
            if (!STEPS[index].noTimeout && now - step.startedAt > STEP_TIMEOUT_MS) complete();
        },

        /** Sends the current step to a client that (re)connects. */
        catchUp(send) {
            if (active) send('demo_step', message());
        },
    };
}
