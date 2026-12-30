import mountChase from "../Chase/Chase.js";
import mountPip from "../Pip/Pip.js";
import mountKite from "../Kite/Kite.js";

const byId = id => document.getElementById(id);
const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");
const autoplay = !reducedMotion.matches;
const chase = mountChase(byId("chase"), {
    autoplay, label: "Midnight Sprint. A zombie chases a runner and trips over a pumpkin."
});
const pip = mountPip(byId("pip"), { autoplay, label: "Pip the red panda" });
const kite = mountKite(byId("kite"), { autoplay, label: "Breezy the kite" });
const players = { chase, pip, kite };
const all = byId("all");
const timeline = byId("timeline");
const fps = 30;
const frameCount = Number(timeline.max) + 1;
const duration = frameCount / fps;
let clock;
let lastFrame = -1;

function updatePosition() {
    const frame = Math.floor((chase.time % duration) * fps + 1e-6) % frameCount;
    if (frame !== lastFrame) {
        lastFrame = frame;
        const seconds = (frame / fps).toFixed(2);
        timeline.value = frame;
        timeline.style.setProperty("--filled", 100 * frame / (frameCount - 1) + "%");
        timeline.setAttribute("aria-valuetext", `Frame ${frame}, ${seconds} seconds`);
        byId("elapsed").textContent = seconds;
    }
    if (!chase.paused) clock = requestAnimationFrame(updatePosition);
}

function refresh() {
    for (const [id, player] of Object.entries(players)) {
        const button = byId(id + "-toggle");
        button.textContent = player.paused ? "Play" : "Pause";
        button.toggleAttribute("data-paused", player.paused);
    }
    const paused = Object.values(players).every(player => player.paused);
    all.textContent = paused ? "Play all" : "Pause all";
    all.toggleAttribute("data-paused", paused);
    cancelAnimationFrame(clock);
    updatePosition();
}

function toggle(player) {
    if (player.paused) player.play();
    else player.pause();
    refresh();
}

for (const [id, player] of Object.entries(players)) {
    byId(id + "-toggle").addEventListener("click", () => toggle(player));
}
function playAll(playing) {
    for (const player of Object.values(players)) {
        if (playing) player.play();
        else player.pause();
    }
    refresh();
}
all.addEventListener("click", () => playAll(Object.values(players).every(player => player.paused)));
function preferenceChanged(event) {
    if (event.matches) playAll(false);
}
reducedMotion.addEventListener("change", preferenceChanged);

function restart(player) {
    player.reset();
    player.play();
    refresh();
}
byId("chase").addEventListener("click", () => toggle(chase));
byId("chase-restart").addEventListener("click", () => restart(chase));
timeline.addEventListener("input", () => {
    chase.pause();
    // The chase loops. Seek backwards by advancing across its seam without
    // rebuilding the SVG tree every time the pointer moves.
    const target = timeline.valueAsNumber / fps;
    const delta = target - chase.time % duration;
    chase.advance(delta < 0 ? delta + duration : delta);
    refresh();
});

function playPip() {
    pip.play();
    refresh();
}
byId("jump").addEventListener("click", () => {
    pip.fire("Jump");
    playPip();
});
// Pip already handles clicks through its own exported state machine.
byId("pip").addEventListener("click", playPip);
byId("restart").addEventListener("click", () => restart(kite));
byId("kite").addEventListener("click", () => restart(kite));
refresh();
// Leave setup instructions visible if a module fails to load or mount.
byId("setup").hidden = true;
byId("players").hidden = false;
all.hidden = false;

window.addEventListener("pagehide", event => {
    if (event.persisted) return;
    cancelAnimationFrame(clock);
    reducedMotion.removeEventListener("change", preferenceChanged);
    for (const player of Object.values(players)) player.destroy();
});
