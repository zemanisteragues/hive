import mountPip from "../Pip/Pip.js";

const get = id => document.getElementById(id);
const board = get("board"), start = get("start"), pause = get("pause");
const badges = ["Berry", "Star", "Leaf", "Moon", "Drop", "Flower"];
const limits = [5000, 3500, 2300], perWave = 4, total = perWave * limits.length;
const icon = name => '<svg aria-hidden="true"><use href="#' + name.toLowerCase() + '"/></svg>';
const draw = list => list[Math.floor(Math.random() * list.length)];
const tiles = Array.from({ length: 9 }, (_, index) => {
    const button = document.createElement("button");
    button.className = "tile";
    button.innerHTML = '<span class="panda"></span><span class="badge"></span><b>' + (index + 1) + '</b>';
    board.append(button);
    const player = mountPip(button.firstElementChild, { label: "Pip " + (index + 1), renderer: "canvas" });
    // The player wakes on input and uses the active rate through transitions.
    // The optional call keeps alternate benchmark players on their native clock.
    player.setFrameRates?.(30, 60);
    button.addEventListener("click", () => choose(index));
    for (const type of ["pointerenter", "focus"]) {
        button.addEventListener(type, () => {
            if (mode === "playing") player.set("Hover", true);
        });
    }
    for (const type of ["pointerleave", "blur"]) {
        button.addEventListener(type, () => player.set("Hover", false));
    }
    return { button, player };
});

let mode, previous, target, symbol, score, lives, found, deadline, left, feedback;
let timerFrame;
const wave = () => Math.min(limits.length - 1, Math.floor(found / perWave));
const playing = () => mode === "playing" || mode === "feedback";

function show() {
    const paused = mode === "paused";
    scheduleTimer();
    const copy = {
        ready: ["Find the", symbol, "Match the badge. Find 12 to win."],
        playing: ["Find the", symbol, "Pick the matching panda."],
        feedback: ["Patrol report", feedback, found + " of " + total + " found"],
        paused: ["Time stopped", "Paused", "Your patrol is on hold."],
        won: ["All 12 found", "You win!", "Perfect spotting, ranger!"],
        lost: ["Out of lives", "Game over", found + " of " + total + " found"]
    }[mode];
    [get("prompt").textContent, get("name").textContent, get("info").textContent] = copy;
    get("sample").innerHTML = icon(symbol);
    get("score").textContent = String(score).padStart(4, "0");
    get("lives").innerHTML = "♥".repeat(lives) + "<i>" + "♥".repeat(3 - lives) + "</i>";
    get("lives").setAttribute("aria-label", lives + " lives");
    get("wave").textContent = "Wave " + (wave() + 1) + " / 3";
    get("progress").textContent = found + " / " + total;
    get("status").textContent = copy.join(" ") + ". " + lives + " lives.";
    document.body.dataset.mode = mode;
    start.hidden = playing();
    start.textContent = mode === "ready" ? "Start patrol" : paused ? "Resume" : "Play again";
    pause.disabled = !playing() && !paused;
    pause.textContent = paused ? "▶" : "Ⅱ";
    pause.setAttribute("aria-label", paused ? "Resume game" : "Pause game");
    for (const { button, player } of tiles) {
        button.disabled = mode !== "playing";
        if (paused || mode === "lost" || mode === "won") player.pause();
        else player.play();
    }
}

function timer(fraction) {
    get("timer").style.transform = "scaleX(" + fraction + ")";
    get("timer").classList.toggle("low", fraction < 0.3);
}

function deal(ready = false) {
    target = draw(tiles.map((_, i) => i).filter(i => i !== target));
    symbol = draw(badges.filter(badge => badge !== symbol));
    const others = badges.filter(badge => badge !== symbol);
    tiles.forEach(({ button, player }, i) => {
        const marker = i === target ? symbol : draw(others);
        button.className = "tile";
        button.querySelector(".badge").innerHTML = icon(marker);
        button.setAttribute("aria-label", (i + 1) + ". " + marker);
        player.set("Hover", false);
    });
    mode = ready ? "ready" : "playing";
    timer(1);
    show();
    deadline = performance.now() + limits[wave()];
}

function reset(ready = false) {
    score = found = 0;
    lives = 3;
    for (const { player } of tiles) player.reset();
    deal(ready);
}

function choose(index) {
    if (mode !== "playing") return;
    const now = performance.now();
    if (now >= deadline) index = -1;
    mode = "feedback";
    const answer = tiles[target];
    answer.button.classList.add("good");
    if (index === target) {
        const points = (wave() + 1) * 100;
        feedback = "+" + points;
        score += points;
        found++;
        if (answer.player.state === "Hop") answer.player.reset();
        answer.player.fire("Jump");
        answer.player.advance(0);
    } else {
        lives--;
        feedback = index === -1 ? "Time’s up!" : "Oops!";
        if (index !== -1) tiles[index].button.classList.add("bad");
        answer.player.set("Hover", true);
    }
    deadline = now + 550;
    show();
}

// The countdown has no work while the board is waiting, paused or finished.
function scheduleTimer() {
    if (playing()) {
        timerFrame ??= requestAnimationFrame(tick);
    } else if (timerFrame !== undefined) {
        cancelAnimationFrame(timerFrame);
        timerFrame = undefined;
    }
}

function tick(now) {
    timerFrame = undefined;
    if (mode === "playing") {
        timer(Math.min(1, Math.max(0, (deadline - now) / limits[wave()])));
        if (now >= deadline) choose(-1);
    } else if (mode === "feedback" && now >= deadline) {
        if (lives === 0 || found === total) {
            mode = lives === 0 ? "lost" : "won";
            timer(lives === 0 ? 0 : 1);
            show();
            start.focus({ preventScroll: true });
        } else deal();
    }
    scheduleTimer();
}

function togglePause() {
    if (playing()) {
        previous = mode;
        left = Math.max(0, deadline - performance.now());
        mode = "paused";
    } else if (mode === "paused") {
        mode = previous;
        deadline = performance.now() + left;
    } else return;
    show();
}

start.onclick = () => mode === "paused" ? togglePause() : reset();
pause.onclick = togglePause;
document.addEventListener("visibilitychange", () => {
    if (document.hidden && playing()) togglePause();
});
document.addEventListener("keydown", event => {
    if (event.repeat || event.ctrlKey || event.altKey || event.metaKey) return;
    if (/^[1-9]$/.test(event.key)) choose(Number(event.key) - 1);
    else if (event.key.toLowerCase() === "p" || event.key === "Escape") togglePause();
    else if (event.key === "Enter" && !start.hidden) {
        event.preventDefault();
        start.click();
    }
});
reset(true);
