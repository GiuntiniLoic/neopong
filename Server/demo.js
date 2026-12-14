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
            title: "Bienvenue dans Neopong",
            table: "Deux équipes, bleue et rouge : deux joueurs à la table et un en VR par équipe. En attente des joueurs VR...",
            vr: "Bienvenue ! Tu es dans la version 3D de la table. Regarde autour de toi : le camp de ton équipe est ici.",
            spectator: "Les joueurs arrivent : la table et les casques VR.",
            tick(now) {
                if (tableConnected() && vrTeams().length > 0 && now - step.startedAt > 4000) complete();
            },
        },
        {
            id: 'lobby',
            title: "Préparez-vous",
            table: "Chaque équipe : posez DEUX DOIGTS dans votre zone. Une ligne verte apparaît entre eux : c'est votre rebondisseur.",
            vr: "Tes coéquipiers de la table se préparent. En attendant, déplace-toi avec le JOYSTICK GAUCHE : la direction suit ta tête.",
            spectator: "Chaque équipe pose deux doigts sur la table pour se préparer.",
            noTimeout: true,
            skip: () => ctx.startCountdown(),
            on(type, data) {
                if (type === 'phase' && data.phase === 'countdown') complete();
            },
        },
        {
            id: 'countdown',
            title: "3, 2, 1, GO!",
            table: "Gardez vos doigts posés : la balle part après le GO !",
            vr: "La partie commence : la balle va rouler sur le sol !",
            spectator: "Compte à rebours : la partie commence.",
            noTimeout: true,
            skip: () => {},
            on(type, data) {
                if (type === 'phase' && data.phase === 'playing') complete();
            },
        },
        {
            id: 'ball',
            title: "Balle et rebondisseurs",
            table: "Renvoyez la balle avec la ligne entre vos doigts. Si vous les écartez trop, la ligne casse : reposez-les !",
            vr: "Déplace-toi et ÉVITE LA BALLE : elle te pousse ! Seuls tes coéquipiers de la table peuvent la frapper.",
            spectator: "La table joue la balle, les joueurs VR l'esquivent.",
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
            title: "Buts et boîtes à objets",
            table: "Marquez un BUT : envoyez la balle dans le but de l'équipe adverse !",
            vr: "Une BOÎTE arc-en-ciel « ? » est apparue près de toi : marche dessus ! Elle va dans ton inventaire (en haut à gauche).",
            spectator: "La table essaie de marquer pendant que les joueurs VR ramassent des boîtes.",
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
            title: "Poser un mur",
            table: "Votre coéquipier VR pose un MUR sur le terrain : la balle rebondit dessus. Il casse après 2 coups ou 15 secondes.",
            vr: "Maintiens la GÂCHETTE GRIP DROITE : un fantôme vert montre où ira le mur. Relâche pour le poser !",
            spectator: "Les joueurs VR posent des murs : ils apparaissent sur la table et dévient la balle.",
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
            title: "Orbes d'XP",
            table: "Regardez votre BARRE D'XP (la zone de votre équipe) : elle monte de 10 % chaque fois que votre coéquipier VR attrape un orbe vert.",
            vr: "Attrape un ORBE VERT : il remplit la barre d'XP de ton équipe (en haut à droite) de 10 %.",
            spectator: "Les joueurs VR ramassent des orbes d'XP pour remplir la barre de leur équipe.",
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
            title: "Fronde (VR vers table)",
            table: "Votre barre est à moitié pleine : demandez à votre coéquipier VR d'appuyer sur X ! Puis posez 5 doigts sur la fronde et tirez un 6e doigt en arrière pour tirer.",
            vr: "Ta barre d'XP est à moitié pleine : appuie sur X (main GAUCHE) pour donner la FRONDE à tes coéquipiers de la table !",
            spectator: "Le joueur VR active la fronde, la table la tire.",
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
            title: "Boost (table vers VR)",
            table: "Votre barre est PLEINE : appuyez sur votre bouton BOOST et dites à votre coéquipier VR de courir !",
            vr: "Quand tes coéquipiers de la table te boostent, COURS : tu vas plus vite pendant 5 secondes !",
            spectator: "La table donne un boost de vitesse à son joueur VR.",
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
            title: "Démo terminée",
            table: "Voilà Neopong ! Appuyez sur REJOUER pour lancer une vraie partie.",
            vr: "Voilà Neopong ! Merci d'avoir joué.",
            spectator: "Fin de la démo.",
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
