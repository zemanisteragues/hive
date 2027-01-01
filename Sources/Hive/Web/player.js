"use strict";
// All instances of this export share one display callback. Each tick still
// owns its time origin, so resuming one player never advances its neighbors.
const hiveFrames = (() => {
    const active = new Set();
    let frame, origin, previous;
    function render(now) {
        frame = requestAnimationFrame(render);
        origin ??= now;
        // Cap gaps between browser callbacks, before individual players skip
        // frames. Even a 1 Hz player must advance a full second per update.
        if (previous !== undefined) origin += Math.max(0, now - previous - 250);
        previous = now;
        for (const tick of active) {
            try { tick(now - origin); }
            catch (error) {
                // Isolate failed players just as separate browser callbacks do.
                stop(tick);
                queueMicrotask(() => { throw error; });
            }
        }
    }
    function start(tick) {
        if (!active.size) {
            origin = previous = undefined;
            frame = requestAnimationFrame(render);
        }
        active.add(tick);
    }
    function stop(tick) {
        if (active.delete(tick) && !active.size) cancelAnimationFrame(frame);
    }
    return { start, stop };
})();

// One observer reports visibility for every player and grid in this module.
// The margin starts drawing shortly before a scrolled stage reaches the screen.
const hiveVisibility = (() => {
    const watchers = new WeakMap();
    let observer;
    return (target, change) => {
        if (typeof IntersectionObserver !== "function") return () => {};
        observer ??= new IntersectionObserver(entries => {
            for (const entry of entries) watchers.get(entry.target)?.(entry.isIntersecting);
        }, { rootMargin: "100px" });
        watchers.set(target, change);
        observer.observe(target);
        return () => {
            watchers.delete(target);
            observer.unobserve(target);
        };
    };
})();

// Offline Hive player. SVG animation clocks are sampled explicitly so the
// transition graph, pause, seek and the displayed pose share one time source.
function createHivePlayer(stage, data, autoplay = true, crowd, preferCanvas = false) {
    const events = new AbortController();
    const listen = (event, handler) => stage.addEventListener(event, handler, { signal: events.signal });
    const graph = data.machine;
    const states = new Map(graph.states.map(s => [s.id, s]));
    const clips = new Map(data.timelines.map(t => [t.id, t]));
    const inputs = new Map(graph.inputs.map(i => [i.id, i.type === "Trigger" ? 0 : i.initial]));
    const bound = [];
    let byInput, pending = false;
    if (graph.bindings.length) {
        const layerIndex = new Map(data.layers.map((id, i) => [id, i]));
        const targets = new Map();
        // Index the final writer of each property before grouping by input.
        // An earlier writer must never override it on a partial update.
        for (const b of graph.bindings) {
            const index = layerIndex.get(b.layerId), key = index + "." + b.prop;
            targets.set(key, { ...b, index, key });
        }
        byInput = new Map();
        for (const b of targets.values()) {
            bound.push(b);
            if (!byInput.has(b.inputId)) byInput.set(b.inputId, []);
            byInput.get(b.inputId).push(b);
        }
    }
    let current, prior, fade, state, paused = !autoplay, last;
    let destroyed = false;
    let idleHz = 0, activeHz = 0, inputChanged = false, updates = 0;
    let hovered = [];
    // Automatic playback keeps its clock and graph running off screen, and
    // draws the pose again when the stage comes back into view.
    let visible = true, stale = false;

    function update(id, value) {
        const input = graph.inputs.find(i => i.id === id);
        if (destroyed || !input || !Number.isFinite(value)) return false;
        const next = input.type === "Number" ? value : Number(value !== 0);
        if (inputs.get(id) === next && !pending) return true;
        inputs.set(id, next);
        inputChanged = true;
        const changed = byInput?.get(id);
        if (paused) {
            // A play → set → pause sequence can precede the next frame.
            // Flush those deferred inputs on the first paused write.
            const targets = pending ? bound : changed;
            if (targets) {
                bind(current, targets);
                if (prior) bind(prior, targets);
            }
            pending = false;
        } else if (changed) {
            pending = true;
        }
        return true;
    }

    function bind(view, bindings = bound) {
        for (const b of bindings) {
            const raw = inputs.get(b.inputId) * b.multiplier + b.offset;
            if (!Number.isFinite(raw)) continue;
            const value = Math.max(-1e9, Math.min(1e9, raw));
            const node = view.nodes.get(b.index);
            if (!node) continue;
            const shape = node.dataset.group ? null : node.localName === "g" ? node.firstElementChild : node;
            const dimension = Math.max(0, value);
            switch (b.prop) {
                case "opacity": node.setAttribute("opacity", Math.max(0, Math.min(1, value))); break;
                case "radius": if (shape?.localName === "rect") shape.setAttribute("rx", dimension); break;
                case "blur": view.svg.querySelector("#blur" + b.index + " feDropShadow")?.setAttribute("stdDeviation", dimension / 2); break;
                case "strokeWidth": shape?.setAttribute("stroke-width", dimension); break;
                case "width": case "height": {
                    const x = b.prop === "width";
                    const clip = view.svg.querySelector("#clip" + b.index + " rect");
                    if (clip) {
                        clip.setAttribute(b.prop, dimension);
                        clip.setAttribute(x ? "x" : "y", -dimension / 2);
                    }
                    if (shape?.localName === "ellipse") shape.setAttribute(x ? "rx" : "ry", dimension / 2);
                    else if (["rect", "image"].includes(shape?.localName)) {
                        shape.setAttribute(b.prop, dimension);
                        shape.setAttribute(x ? "x" : "y", -dimension / 2);
                    }
                    break;
                }
                default:
                    for (const g of view.transforms.get(b.key) || []) {
                        const n = g.dataset.inverse ? -value : value;
                        let transform;
                        switch (b.prop) {
                            case "x": case "pivotX": transform = `translate(${n} 0)`; break;
                            case "y": case "pivotY": transform = `translate(0 ${n})`; break;
                            case "scaleX": transform = `scale(${n} 1)`; break;
                            case "scaleY": transform = `scale(1 ${n})`; break;
                            case "rotation": transform = `rotate(${n})`; break;
                            case "skewX": transform = `skewX(${n})`; break;
                            default: continue;
                        }
                        g.setAttribute("transform", transform);
                    }
            }
        }
    }

    function mount(clip) {
        // Isolate gradient, clip-path and filter IDs across two overlapping SVG trees.
        const host = document.createElement("div");
        host.style.cssText = "position:absolute;inset:0";
        const root = host.attachShadow({ mode: "open" });
        stage.append(host);
        const view = { host, clip, elapsed: 0 };
        // A compatible peer can arrive after this player has already advanced.
        // Keep the host, clock, input state and any in-progress fade intact.
        view.shared = crowd?.(clip, root, host, preferCanvas, paint => {
            paint(view.elapsed);
            view.svg.remove();
            view.svg = undefined;
            view.paint = paint;
        });
        if (view.shared?.paint) {
            view.paint = view.shared.paint;
            return view;
        }
        const source = new DOMParser().parseFromString(clip.svg, "image/svg+xml");
        const svg = document.importNode(source.documentElement, true);
        svg.style.cssText = "display:block;width:100%;height:100%";
        root.append(svg);
        svg.pauseAnimations();
        svg.setCurrentTime(0);
        const nodes = new Map(), transforms = new Map();
        if (bound.length) {
            for (const element of svg.querySelectorAll("[data-hive-index]")) {
                nodes.set(Number(element.dataset.hiveIndex), element);
            }
            for (const element of svg.querySelectorAll("[data-binding]")) {
                const key = element.dataset.binding;
                if (!transforms.has(key)) transforms.set(key, []);
                transforms.get(key).push(element);
            }
        }
        Object.assign(view, { svg, nodes, transforms, paint: t => view.svg.setCurrentTime(t) });
        bind(view);
        return view;
    }

    function unmount(view) {
        view.shared?.close();
        view.host.remove();
    }

    function switchTo(next, duration = 0, clip = next.clipId) {
        if (prior) unmount(prior);
        prior = current;
        if (prior && duration > 0) {
            prior.host.style.pointerEvents = "none";
            prior.host.style.opacity = 1;
            prior.host.style.mixBlendMode = "normal";
        } else {
            if (prior) unmount(prior);
            prior = undefined;
        }
        state = next;
        current = mount(clips.get(clip));
        if (!prior) pending = false;
        fade = duration / 1000;
        current.host.style.opacity = prior ? 0 : 1;
        if (prior) current.host.style.mixBlendMode = "plus-lighter";
    }

    function satisfied(test) {
        const a = inputs.get(test.inputId), b = test.value;
        switch (test.comparison) {
            case "=": return a === b;
            case "≠": return a !== b;
            case "<": return a < b;
            case ">": return a > b;
            case "≤": return a <= b;
            case "≥": return a >= b;
            default: return false;
        }
    }

    function draw() {
        stale = false;
        if (prior) prior.paint(prior.elapsed);
        current.paint(current.elapsed);
        if (bound.length) bind(current);
        if (!prior) pending = false;
    }

    // An explicit advance() always draws, so a host can step a hidden player.
    function advance(dt, show = true) {
        if (destroyed || !Number.isFinite(dt) || dt < 0) return;
        inputChanged = false;
        updates++;
        current.elapsed += dt;
        if (prior) prior.elapsed += dt;
        const edge = state && graph.transitions.find(e => e.from === state.id
            && current.elapsed / current.clip.seconds + 1e-9 >= e.exit && e.conditions.every(satisfied));
        if (edge) switchTo(states.get(edge.to), edge.duration);
        for (const input of graph.inputs) if (input.type === "Trigger") inputs.set(input.id, 0);
        if (prior) {
            const mix = Math.min(1, current.elapsed / fade);
            current.host.style.opacity = mix;
            prior.host.style.opacity = 1 - mix;
            if (mix === 1) {
                current.host.style.mixBlendMode = "normal";
                unmount(prior);
                prior = undefined;
            }
        }
        if (show) draw();
        else stale = true;
    }

    function dispatch(event, ids, boundary = false) {
        for (const listener of graph.listeners) {
            if (listener.event !== event) continue;
            if (listener.layerId != null ? !ids.includes(listener.layerId) : boundary) continue;
            update(listener.inputId, listener.toggle ? Number(!inputs.get(listener.inputId)) : listener.value);
        }
    }
    function hit(e) {
        if (current.shared?.hit) return current.shared.hit(e).map(i => data.layers[i]);
        const svg = current.svg;
        function targets(node) {
            const ids = [];
            for (; node && node !== svg; node = node.parentElement) {
                // SVG still routes pointer events through fully transparent
                // fills and groups. Computed opacity includes SMIL and bindings.
                if (node.hasAttribute("opacity") && Number(getComputedStyle(node).opacity) <= 0) return null;
                if (node.dataset.hiveIndex != null) ids.push(data.layers[Number(node.dataset.hiveIndex)]);
            }
            return ids;
        }
        const first = e.composedPath()[0];
        if (!svg.contains(first)) return [];
        const ids = targets(first);
        if (ids) return ids;
        // Only an invisible hit needs a second hit test. Keep the search
        // inside this clip's shadow root, even during crossfades.
        for (const node of svg.getRootNode().elementsFromPoint(e.clientX, e.clientY)) {
            if (node === first || !svg.contains(node)) continue;
            const next = targets(node);
            if (next) return next;
        }
        return [];
    }
    function move(next) {
        dispatch("Pointer leave", hovered.filter(id => !next.includes(id)), true);
        dispatch("Pointer enter", next.filter(id => !hovered.includes(id)), true);
        hovered = next;
    }
    listen("pointerenter", () => dispatch("Pointer enter", []));
    listen("pointermove", e => move(hit(e)));
    listen("pointerleave", () => { move([]); dispatch("Pointer leave", []); });
    // A transition may replace the pressed SVG or canvas before release.
    // Listen outside the stage only for the lifetime of an active press.
    const pressed = new Map();
    let tracking, released;
    function clearPresses() {
        tracking?.abort();
        tracking = released = undefined;
        pressed.clear();
    }
    function finishPress(e) {
        const down = pressed.get(e.pointerId);
        if (!down) return;
        pressed.delete(e.pointerId);
        if (!pressed.size) clearPresses();
        if (e.type === "pointerup") released = down;
        dispatch("Pointer up", down.ids);
    }
    listen("pointerdown", e => {
        if (!tracking) {
            tracking = new AbortController();
            const options = { capture: true, signal: tracking.signal };
            const win = stage.ownerDocument.defaultView;
            win.addEventListener("pointerup", finishPress, options);
            win.addEventListener("pointercancel", finishPress, options);
            win.addEventListener("blur", () => {
                for (const down of pressed.values()) dispatch("Pointer up", down.ids);
                clearPresses();
            }, { signal: tracking.signal });
        }
        released = undefined;
        const ids = hit(e);
        pressed.set(e.pointerId, { ids, x: e.clientX, y: e.clientY, pointerId: e.pointerId });
        dispatch("Pointer down", ids);
    });
    listen("click", e => {
        const down = released;
        released = undefined;
        let ids = hit(e);
        if (down && e.detail && (e.pointerId == null || e.pointerId === down.pointerId)) {
            if (Math.hypot(e.clientX - down.x, e.clientY - down.y) >= 6) return;
            ids = ids.filter(id => down.ids.includes(id));
        }
        dispatch("Click", ids);
    });

    function reset() {
        if (destroyed) return;
        for (const i of graph.inputs) inputs.set(i.id, i.type === "Trigger" ? 0 : i.initial);
        clearPresses();
        hovered = [];
        const entry = states.get(graph.entry);
        switchTo(entry, 0, entry?.clipId ?? data.selected);
    }
    reset();
    // Optional caps. Keep the original display cadence unless the host opts in.
    // States other than the entry state and crossfades get the interaction rate.
    function frameRate() {
        return inputChanged || prior || (state && state.id !== graph.entry) ? activeHz : idleHz;
    }
    function tick(now) {
        if (paused || destroyed) return;
        if (last !== undefined) {
            // Align players to shared time slots even if they became visible on
            // different frames. Never round the actual time fed to the clip.
            const rate = frameRate();
            if (rate && !inputChanged && Math.floor((now + 0.5) * rate / 1000)
                === Math.floor((last + 0.5) * rate / 1000)) return;
            advance((now - last) / 1000, visible);
        }
        last = now;
    }
    // Only automatic playback is observed. Assume the stage is visible until
    // the first observation arrives, and leave a paused player on its true pose.
    let unwatch;
    function start() {
        unwatch ??= hiveVisibility(stage, shown => {
            visible = shown;
            if (visible && stale && !destroyed) draw();
        });
        hiveFrames.start(tick);
    }
    function stop() {
        hiveFrames.stop(tick);
        unwatch?.();
        unwatch = undefined;
        visible = true;
        if (stale && !destroyed) draw();
    }
    if (!paused) start();
    return Object.freeze({
        get state() { return state?.name ?? current.clip.name; },
        get time() { return current.elapsed; },
        get updates() { return updates; },
        get frameRate() { return paused ? 0 : frameRate(); },
        get renderer() { return current.svg ? "svg" : "canvas"; },
        setFrameRates(idle, active = idle) {
            if (destroyed || !Number.isFinite(idle) || !Number.isFinite(active) || idle < 0 || active < 0)
                return false;
            idleHz = idle;
            activeHz = active;
            return true;
        },
        get paused() { return paused; },
        get clips() { return data.timelines.map(t => t.name); },
        get inputs() { return graph.inputs.map(i => i.name); },
        set(name, value) { return update(graph.inputs.find(i => i.name === name)?.id, Number(value)); },
        fire(name) { return update(graph.inputs.find(i => i.name === name && i.type === "Trigger")?.id, 1); },
        pause() { paused = true; stop(); },
        play() {
            if (destroyed || !paused) return;
            paused = false;
            last = undefined;
            start();
        },
        clip(name) {
            if (destroyed) return false;
            const clip = data.timelines.find(t => t.name === name);
            if (clip) switchTo(undefined, 0, clip.id);
            return Boolean(clip);
        },
        destroy() {
            if (destroyed) return;
            destroyed = true;
            paused = true;
            stop();
            events.abort();
            clearPresses();
            if (prior) unmount(prior);
            unmount(current);
            stage.remove();
            prior = undefined;
            // Preserve the public read-only state without retaining detached SVG trees.
            current = { clip: current.clip, elapsed: current.elapsed };
            stage.replaceChildren();
        },
        reset, advance(seconds) { advance(seconds); }
    });
}
