"use strict";

// Geometry uses a 960 × 540 view box. Advance in small fixed steps so a dropped
// display callback cannot skip a pickup, a landing or the start of a hit.
function runnerSimulation(rules, emit) {
    const dt = 1 / 120;
    const state = { phase: "title", level: 0, lives: rules.lives, score: 0, stars: 0 };
    let accumulator = 0;
    function course() {
        const level = rules.levels[state.level];
        const beats = level.beats.map((kind, i) => ({
            kind, distance: 590 + 390 * i, hit: false, taken: false, cleared: false,
        }));
        Object.assign(state, {
            clock: 0, speed: level.speed, beats, length: beats.at(-1).distance + 460,
            distance: 0, height: 0, velocity: 0, slide: 0, grace: 0, streak: 0, buffer: 0,
        });
        accumulator = 0;
    }
    course();

    function phase(next) {
        state.phase = next;
        emit(next);
    }
    function action(name) {
        if (name === "restart") {
            Object.assign(state, { level: 0, lives: rules.lives, score: 0, stars: 0 });
            course();
            phase("running");
        } else if (name === "play") {
            if (state.phase === "paused") phase("running");
            else if (state.phase === "clear") {
                state.level++;
                state.lives = Math.min(rules.lives, state.lives + 1);
                course();
                phase("running");
            } else if (["title","lost","won"].includes(state.phase)) action("restart");
        } else if (name === "pause" && state.phase === "running") phase("paused");
        else if (state.phase === "running") {
            if (name === "jump") state.buffer = 0.1;
            else if (name === "slide") {
                state.buffer = 0;
                if (state.height > 0) state.velocity = Math.min(-850, state.velocity);
                state.slide = 0.78;
            }
        }
    }
    function step() {
        state.clock += dt;
        state.distance += state.speed * dt;
        state.grace = Math.max(0, state.grace - dt);
        state.slide = Math.max(0, state.slide - dt);
        if (state.buffer > 0 && state.height === 0) {
            state.buffer = state.slide = 0;
            state.velocity = 720;
            emit("jump");
        }
        state.buffer = Math.max(0, state.buffer - dt);
        state.velocity -= 1780 * dt;
        state.height = Math.max(0, state.height + state.velocity * dt);
        if (!state.height) state.velocity = 0;

        for (const item of state.beats) {
            if (item.cleared || item.kind === "rest") continue;
            const dx = item.distance - state.distance;
            if (dx > 54) break;
            const jumping = state.height >= 57;
            const sliding = state.slide > 0 && !state.height;
            const danger = (item.kind === "jump" && !jumping) || (item.kind === "slide" && !sliding);
            if (danger && dx <= 43 && dx >= -34 && !item.hit && !state.grace) {
                item.hit = true;
                state.lives--;
                state.streak = 0;
                state.grace = 0.8;
                emit("hit", item);
                if (state.lives === 0) {
                    phase("lost");
                    return;
                }
            }
            const canReach = item.kind === "jump" ? state.height >= 99 :
                item.kind === "slide" ? sliding : state.height < 82;
            if (dx <= 38 && dx >= -35 && !item.taken && !item.hit && canReach) {
                item.taken = true;
                state.stars++;
                state.streak++;
                const points = 100 + 10 * Math.min(10, state.streak - 1);
                state.score += points;
                emit("star", item, points);
            }
            if (dx < -46) {
                item.cleared = true;
                if (item.kind !== "star" && !item.hit) state.score += 50;
                if (!item.taken) state.streak = 0;
            }
        }
        if (state.distance >= state.length) {
            state.distance = state.length;
            state.score += 250 * state.lives;
            phase(state.level + 1 === rules.levels.length ? "won" : "clear");
        }
    }
    function advance(seconds) {
        if (state.phase !== "running" || !(seconds > 0) || !Number.isFinite(seconds)) return;
        accumulator += Math.min(10, seconds);
        while (state.phase === "running" && accumulator >= dt - 1e-10) {
            accumulator -= dt;
            step();
        }
    }
    function snapshot() {
        const { beats, ...values } = state;
        const next = beats.find(b => b.kind !== "rest" && !b.cleared && !b.hit && !b.taken);
        return Object.freeze({ ...values, next: next && next.kind, ahead: next && next.distance - state.distance });
    }
    return { state, snapshot, action, advance };
}

// Every visible actor is a group in the editable Hive board. Reuse template
// groups for each encounter and keep game transforms outside the authored pose.
function runnerView(root, data) {
    const doc = new DOMParser().parseFromString(data.svg, "image/svg+xml");
    const svg = document.importNode(doc.documentElement, true);
    root.querySelector(".art").append(svg);
    const nodes = new Map();
    for (const el of svg.querySelectorAll("[data-i]")) {
        nodes.set(data.ids[Number(el.dataset.i)], el);
    }
    function element(tag, parent) {
        const el = document.createElementNS("http://www.w3.org/2000/svg", tag);
        parent.appendChild(el);
        return el;
    }
    function wrap(el) {
        const group = element("g", svg);
        el.before(group);
        group.append(el);
        return group;
    }
    function move(el, transform) {
        if (el.getAttribute("transform") !== transform) el.setAttribute("transform", transform);
    }
    const translate = (x,y=0) => "translate(" + x + " " + y + ")";
    const hero = wrap(nodes.get("runner")), pursuer = wrap(nodes.get("zombie"));
    const ground = nodes.get("r-floor"), back = nodes.get("z-floor");
    const planes = [];
    for (const [id, factor] of [["ridge",.032],["downs",.11],["grove",.23],["chapel",.5],["ground",1]]) {
        const node = nodes.get("bg-" + id);
        if (!node?.transform.baseVal.numberOfItems) continue;
        const group = wrap(node);
        // Reflect every other tile to keep both ends of the terrain continuous.
        const width = Math.floor(node.transform.baseVal.getItem(0).matrix.e * 2) - 15;
        if (width < 960) continue;
        // Reference one copy of the authored paths. Each game has its own
        // shadow root, so local fragment IDs are isolated from other mounts.
        node.id = "lane-" + id;
        const mirror = element("use",group), right = element("use",group);
        mirror.setAttribute("href","#" + node.id);
        right.setAttribute("href","#" + node.id);
        move(mirror, translate(2*width) + " scale(-1 1)");
        move(right, translate(2*width));
        planes.push({group,width,factor});
    }

    const items = element("g",svg);
    const templates = {};
    for (const name of ["bat","pumpkin","token"]) {
        const node = nodes.get(name);
        node.remove();
        templates[name] = node;
    }
    const pools = {bat:[],pumpkin:[],token:[]};
    const count = {};
    function object(name,x,y,angle,time) {
        const i = count[name]++;
        const pool = pools[name];
        if (!pool[i]) {
            const el = templates[name].cloneNode(true);
            items.append(el);
            const wings = name !== "bat" ? [] : ["wing-r","wing-l"].map(key => {
                const wing = el.querySelector('[data-i="' + data.ids.indexOf(key) + '"]');
                if (wing) return { wing, base: wing.getAttribute("transform") };
            });
            pool.push({ el, wings });
        }
        const { el, wings } = pool[i];
        if (el.style.visibility !== "visible") el.style.visibility = "visible";
        move(el, translate(x,y) + " rotate(" + angle + ")");
        if (name === "bat") {
            for (const side of wings) if (side) move(side.wing, side.base + " rotate(" + Math.sin(time*17)*24 + ")");
        }
    }
    const finish = element("g",svg);
    for (let j=0; j<2; j++) for (let i=0; i<11; i++) {
        const flag = element("rect",finish);
        flag.setAttribute("x", j*14);
        flag.setAttribute("y", i*14 + 283);
        flag.setAttribute("width", 14);
        flag.setAttribute("height", 14);
        flag.setAttribute("fill",(i+j)%2 ? "#FFF8D7" : "#423361");
    }
    const mot = Object.fromEntries(Object.entries(data.motions).map(([name,m]) => {
        const targets = m.ids.map(id=>nodes.get(id));
        const parts = m.indices.map(indices=>indices.map(index=>m.channels[index]));
        const frames = Array.from({length:m.count}, (_,frame)=>parts.map(channels=>{
            const values = channels.map(column=>column[frame] ?? column[0]);
            return ["matrix("+values.slice(0,6).join(" ")+")", values[6]];
        }));
        return [name,{targets, frames, overrides:new Set(targets)}];
    }));
    // Restore channels present only in a special pose (for example, the
    // zombie's closed eyes) before the next run or a different action.
    const extras = [...new Set(Object.values(mot).flatMap(m => m.targets))]
        .filter(el => el && !mot.run.targets.includes(el))
        .map(el => ({el, transform: el.getAttribute("transform"), opacity: el.getAttribute("opacity")}));
    let lastPose, lastRun, lastSpecial, finaleTime = 0;
    function restore(special) {
        if (lastPose && lastPose !== special) {
            for (const {el,transform,opacity} of extras) {
                if (transform === null) el.removeAttribute("transform"); else move(el,transform);
                if (opacity === null) el.removeAttribute("opacity"); else el.setAttribute("opacity",opacity);
            }
        }
        lastPose = special;
    }
    function apply(targets, frame, overrides) {
        for (let i=0; i<targets.length; i++) {
            const el = targets[i];
            if (!el || overrides?.has(el)) continue;
            const [matrix,opacity] = frame[i];
            move(el,matrix);
            const current = el.getAttribute("opacity");
            if ((current !== null || opacity !== 1) && current !== String(opacity)) el.setAttribute("opacity",opacity);
        }
    }
    // The simulation advances at 120 Hz, but an authored pose often spans
    // several display frames. Never write an overridden run pose to the DOM.
    function pose(runCycle, special, cycle) {
        const run = mot.run;
        const frame = run.frames[Math.floor(runCycle*run.frames.length)];
        const overlay = mot[special];
        const changed = lastPose !== special;
        if (changed) restore(special);
        if (changed || frame !== lastRun) {
            apply(run.targets,frame,overlay?.overrides);
            lastRun = frame;
        }
        if (overlay) {
            const key = overlay.frames[Math.min(Math.floor(cycle*overlay.frames.length),overlay.frames.length-1)];
            if (changed || key !== lastSpecial) apply(overlay.targets,key);
            lastSpecial = key;
        }
    }
    const tokenY = kind => kind === "jump" ? 220 : kind === "slide" ? 393 : 351;
    const particles = [];
    function burst(kind, item, points) {
        if (kind !== "hit" && kind !== "star") return;
        const hit = kind === "hit", y = hit ? item.kind === "slide" ? 299 : 399 : tokenY(item.kind);
        for (let i=0; i<10; i++) {
            const text = i===0;
            const node = element(text ? "text" : "circle",svg);
            node.setAttribute("fill",hit ? "#FF7353" : "#FFF281");
            if (text) {
                node.textContent = hit ? "OUCH!" : "+" + points;
                node.setAttribute("class","pop");
            } else node.setAttribute("r",2+i%4);
            particles.push({node, y, dx:text?0:Math.cos(i*1.9)*109, dy:text?-145:-135+Math.sin(i*1.9)*176, text, age:0});
        }
    }
    function reset() {
        for (const p of particles) p.node.remove();
        particles.length = 0;
    }
    function paint(state, titleClock, elapsed) {
        const title = state.phase === "title";
        const finishRun = state.phase === "won" || state.phase === "clear";
        const caught = state.phase === "lost";
        const end = finishRun || caught;
        if (!end) finaleTime = 0;
        const time = title ? titleClock : state.clock + finaleTime;
        const d = title ? time*95 : state.distance;
        for (const {group,width,factor} of planes) move(group, translate(-(d*factor % (2*width))));
        for (const name in pools) count[name]=0;
        const hx = title || end ? 809 : 300;
        const zx = title ? 570 : caught ? 661 : finishRun ? 507 + 67*Math.min(1,finaleTime/.7) :
            106 + (data.rules.lives - state.lives)*13 + Math.sin(time*2)*8;
        const size = title || end ? 1.47 : 1;
        const h = end ? 0 : state.height;
        const run = title ? (time*1.45)%1 : caught ? .32 : finishRun ? .08 : (d/130)%1;
        if (finishRun) pose(run,"fall",Math.min(1,finaleTime/1.2));
        else if (h>0) pose(run,"jump",Math.min(.99,Math.max(0,(720-state.velocity)/1440)));
        else if (!end && state.slide>0) pose(run,"slide",1-state.slide/.78);
        else pose(run,"",0);
        move(hero,translate(hx,440-h) + " scale("+size+") translate(-300 -440)");
        const opacity = !end && state.grace>0 && Math.cos(time*31)>0 ? "0.55" : "1";
        if (hero.style.opacity !== opacity) hero.style.opacity = opacity;
        let hop = 0;
        if (title || end) {
            if (!caught) object("token", 921, 151+Math.sin(time*2)*6, -9, time);
            if (!caught) object("pumpkin", title ? 458 : 488, 415, -5, time);
            if (end && particles.length) reset();
        } else {
            for (const b of state.beats) {
                if (b.kind==="rest") continue;
                const x=300+b.distance-d;
                if (x < -75 || x>1035) continue;
                if (b.kind==="jump") {
                    if (!b.hit) object("pumpkin",x,413,Math.sin(time*4)*4,time);
                    if (Math.abs(x-zx)<112) hop=94*(1-((x-zx)/112)**2);
                } else if (b.kind==="slide" && !b.hit) {
                    object("bat",x,301+Math.sin(time*6)*8,Math.sin(time*3)*9,time);
                }
                if (!b.taken && !b.hit) object("token",x,tokenY(b.kind)+Math.sin(time*5)*4,Math.sin(time*3)*9,time);
            }
        }
        for (const name in pools) {
            for (let i=count[name]; i<pools[name].length; i++) {
                const style = pools[name][i].el.style;
                if (style.visibility !== "hidden") style.visibility = "hidden";
            }
        }
        move(pursuer,translate(zx,440-hop) + " scale("+size+") translate(-106 -440)");
        if (ground) move(ground,translate(hx,441)+" scale("+(size-h*.0025)+" 1)");
        if (back) move(back,translate(zx,441)+" scale("+(size-hop*.0025)+" 1)");
        move(finish,translate(title || end ? -100 : state.length - d + 300));
        if (end) finaleTime += elapsed;
        for (let i=particles.length-1;i>=0;i--) {
            const p=particles[i];
            p.age+=elapsed;
            if (p.age>.55) { p.node.remove(); particles.splice(i,1); continue; }
            move(p.node,translate((p.text ? 421 : 326)+p.dx*p.age,p.y+p.dy*p.age+(p.text?0:470*p.age*p.age)));
            p.node.style.opacity=Math.min(1,(.55-p.age)*5);
        }
    }
    return { paint, burst, reset };
}

function mountRunner(host, data, options = {}) {
    const stage = document.createElement("div");
    stage.style.cssText = "display:block;width:100%;aspect-ratio:16/9;container-type:inline-size";
    const root = stage.attachShadow({mode: "open"});
    const style = document.createElement("style");
    style.textContent = data.style;
    const board = document.createElement("div");
    board.className = "board";
    board.tabIndex = 0;
    board.setAttribute("aria-label", data.title);
    board.innerHTML = `
        <div class="art" aria-hidden="true"></div>
        <div class="hud" hidden>
            <div class="stats"><span class="lives"></span><span class="stars"></span><b class="score"></b></div>
            <div class="course"><b></b><div class="track"><i></i></div></div>
            <button data-action="pause" aria-label="Pause game">Ⅱ</button>
            <button class="control" data-action="jump">↑&nbsp; Jump</button>
            <button class="control" data-action="slide">↓&nbsp; Slide</button>
        </div>
        <div class="shade">
            <div class="panel" aria-live="polite">
                <div class="eyebrow"></div>
                <h1></h1>
                <p></p>
                <div class="buttons">
                    <button class="primary" data-action="play"></button>
                    <button data-action="restart">Restart</button>
                </div>
                <div class="instructions"><span><kbd>Space</kbd> Jump pumpkins</span><span><kbd>↓</kbd> Slide under bats</span></div>
            </div>
        </div>`;
    root.append(style, board);
    host.append(stage);
    const ui = new Map();
    const $ = selector => {
        if (!ui.has(selector)) ui.set(selector, board.querySelector(selector));
        return ui.get(selector);
    };
    const view = runnerView(board, data);
    const events = [];
    const sim = runnerSimulation(data.rules, (type, item, points) => {
        view.burst(type, item, points);
        if (type === "running" && sim.state.clock === 0) view.reset();
        if (options.onEvent) events.push({ type, points, state: sim.snapshot() });
    });
    const listeners = new AbortController();
    const listen = (el, type, fn) => el.addEventListener(type, fn, {signal: listeners.signal});
    let last = 0, anim = 0, clock = 0, closed = false;
    let previous = "", best = 0;
    const key = "hive.dash.best." + JSON.stringify(data.rules);
    try { best = Number(localStorage.getItem(key)) || 0; } catch {}
    function set(selector, value) {
        const el = $(selector);
        if (el.textContent !== value) el.textContent = value;
    }
    function draw(elapsed = 0) {
        const s = sim.state;
        const {level, lives, phase, score, stars} = s;
        const levels = data.rules.levels;
        if (previous !== phase) {
            const course = (level+1) + " / " + levels.length + "   ·   " + levels[level].name;
            previous = phase;
            if (phase !== "title") clock = 0;
            board.dataset.phase = phase;
            $(".hud").hidden = phase !== "running";
            $(".shade").hidden = phase === "running";
            if (phase === "running") {
                set(".course b", course);
            } else {
                const title = phase === "title";
                const over = phase === "won" || phase === "lost";
                if (over && score > best) {
                    best = score;
                    try { localStorage.setItem(key, best); } catch {}
                }
                const [heading, action] = {
                    title: [data.title, "Play"],
                    clear: ["Stage clear", "Next stage"],
                    paused: ["Paused", "Resume"],
                    lost: ["Caught!", "Try again"],
                    won: ["You escaped!", "Play again"],
                }[phase];
                const h1 = $("h1");
                const words = heading.trim().split(/\s+/);
                const strong = document.createElement("strong");
                strong.textContent = words.pop();
                h1.replaceChildren(document.createTextNode(words.join(" ")), strong);
                h1.classList.toggle("long", heading.length > 18 || (title && strong.textContent.length > 6));
                set(".eyebrow", title ? "★   Midnight Sprint   ★" : course);
                set("p", title ? (best ? "Best score   " + best : "") :
                    "★ " + stars + "   ·   " + score + " points" + (over ? "   ·   Best " + best : ""));
                set(".primary", action);
                $('[data-action=restart]').hidden = !["paused","clear"].includes(phase);
                $(".instructions").hidden = over;
            }
        }
        if (phase === "running") {
            set(".lives","♥".repeat(lives) + "♡".repeat(data.rules.lives-lives));
            set(".stars","★ " + stars);
            set(".score",String(score).padStart(5,"0"));
            $(".track i").style.transform = "scaleX(" + (s.distance/s.length) + ")";
        }
        view.paint(s,clock,elapsed);
        if (events.length) for (const event of events.splice(0)) if (!closed) options.onEvent(event);
    }
    function action(name) {
        if (closed) return;
        const before = sim.state.phase;
        sim.action(name);
        if (before !== sim.state.phase) last = 0;
        draw();
        schedule();
    }
    function advance(seconds) {
        if (closed || !Number.isFinite(seconds) || seconds <= 0) return;
        if (sim.state.phase === "title") clock += seconds;
        if (sim.state.phase === "paused") return;
        if (["won","clear"].includes(sim.state.phase)) {
            if (clock < 1.3) {
                clock += seconds;
                draw(seconds);
            }
            return;
        }
        if (sim.state.phase === "lost") return;
        sim.advance(seconds);
        draw(seconds);
    }
    // Paused and settled end screens resume on an action, so there is
    // no reason to keep a display callback alive while the game is idle.
    function schedule() {
        if (closed || anim || options.manual) return;
        const phase = sim.state.phase;
        if (phase === "title" || phase === "running" ||
            ((phase === "won" || phase === "clear") && clock < 1.3)) anim = requestAnimationFrame(frame);
    }
    function frame(now) {
        anim = 0;
        if (closed) return;
        if (last) advance(Math.min((now-last)/1000,.1));
        last = now;
        schedule();
    }
    listen(board, "pointerdown", e => {
        if (e.button !== 0) return;
        const command = e.target.closest("button")?.dataset.action;
        if (sim.state.phase === "running" && command !== "pause") {
            e.preventDefault();
            board.focus({preventScroll:true});
            action(command || "jump");
        }
    });
    listen(board, "click", e => {
        const name = e.target.closest("button")?.dataset.action;
        if (name && (!["jump","slide"].includes(name) || !e.detail)) {
            board.focus({preventScroll:true});
            action(name);
        }
    });
    listen(options.keyboard ? window : board, "keydown", e => {
        if (e.metaKey || e.ctrlKey || e.altKey || e.defaultPrevented) return;
        if (e.target.closest?.("input, textarea, select, [contenteditable]")) return;
        if (root.activeElement?.matches("button") && ["Space","Enter"].includes(e.code)) return;
        const phase = sim.state.phase;
        const name = {
            Space: phase === "running" ? "jump" : "play", Enter: "play",
            ArrowUp:"jump", KeyW:"jump", ArrowDown:"slide", KeyS:"slide",
            Escape:phase === "paused" ? "play":"pause",
            KeyP:phase === "paused" ? "play":"pause", KeyR:"restart",
        }[e.code];
        if (!name) return;
        e.preventDefault();
        if (!e.repeat) action(name);
    });
    function pause() {
        if (sim.state.phase === "running") action("pause");
    }
    listen(document,"visibilitychange",()=>{ if (document.hidden) pause(); });
    listen(window,"blur",pause);
    draw();
    schedule();
    return {
        action, advance,
        get state() { return sim.snapshot(); },
        destroy() {
            closed = true;
            listeners.abort();
            cancelAnimationFrame(anim);
            stage.remove();
        },
    };
}
