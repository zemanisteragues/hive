// One cache per imported module. Each animated clip compiles its timelines once and
// reuses visible canvases as sources until their next paint. Each player owns
// its own clock and has independent pointer hit tests.
function createHiveCrowd() {
    const entries = new WeakMap();

    // The exporter emits a single animated transform per group. Read the
    // keyframes once, including the mirrored keys used for ping-pong playback.
    function animation(track) {
        const get = k => track.getAttribute(k);
        const type = get("type");
        const times = get("keyTimes").split(";").map(Number);
        const values = get("values").split(";").map(s => s.split(" ").map(Number));
        const curves = get("keySplines").split(";").map(s => s === "0 0 1 1" ? null : s.split(" ").map(Number));
        const radians = Math.PI / 180;
        return (ctx, phase) => {
            let lo = 0, hi = times.length - 1;
            while (hi - lo > 1) {
                const i = (lo + hi) >> 1;
                if (times[i] <= phase) lo = i; else hi = i;
            }
            let f = (phase - times[lo]) / (times[hi] - times[lo]);
            if (curves[lo]) f = ease(f, curves[lo]);
            const a = values[lo], b = values[hi];
            const x = a[0] + (b[0] - a[0]) * f;
            if (!type) return x;
            if (type === "rotate") return ctx.rotate(x * radians);
            if (type === "skewX") return ctx.transform(1, 0, Math.tan(x * radians), 1, 0, 0);
            const y = a[1] + (b[1] - a[1]) * f;
            if (type === "translate") ctx.translate(x, y); else ctx.scale(x, y);
        };
    }

    function ease(x, curve) {
        if (x <= 0 || x >= 1) return x;
        const a = curve[0], b = curve[2];
        let t = x, lo = 0, hi = 1;
        // Solve the cubic's x before sampling y. Bracketed Newton steps handle
        // flat derivatives and arbitrary custom control points in [0, 1].
        for (let i = 0; i < 48; i++) {
            const u = 1 - t;
            const e = 3*t*u*(u*a + t*b) + t*t*t - x;
            // Match HiveEngine's parameter tolerance near flat time tangents.
            const slope = 3*(u*u*a + 2*u*t*(b-a) + t*t*(1-b));
            if (e === 0 || Math.abs(e) <= slope * 1e-12 || hi - lo <= 1e-12) break;
            if (e < 0) lo = t; else hi = t;
            const next = slope > 1e-8 ? t - e / slope : lo;
            t = next > lo && next < hi ? next : (lo + hi) / 2;
        }
        return 3*t*(1-t)*((1-t)*curve[1] + t*curve[3]) + t*t*t;
    }

    function compile(svg, sampler) {
        const num = (node, name, initial = 0) => Number(node.getAttribute(name) ?? initial);
        const paints = new Map();
        for (const gradient of svg.querySelectorAll("linearGradient")) {
            const paint = sampler.createLinearGradient(...["x1","y1","x2","y2"].map(k => num(gradient, k)));
            for (const stop of gradient.children) paint.addColorStop(num(stop, "offset"), stop.getAttribute("stop-color"));
            paints.set("url(#" + gradient.id + ")", paint);
        }
        function build(node, parents) {
            if (node.getAttribute("display") === "none") return null;
            const index = node.getAttribute("data-hive-index");
            const ids = index === null ? parents : [Number(index), ...parents];
            const group = node.localName === "g" || node === svg;
            const children = group ? [...node.children].map(n => build(n, ids)).filter(Boolean) : null;
            let shape;
            if (node.localName === "path") shape = new Path2D(node.getAttribute("d"));
            else if (node.localName === "ellipse") {
                shape = new Path2D();
                shape.ellipse(0, 0, num(node, "rx"), num(node, "ry"), 0, 0, 2 * Math.PI);
            } else if (node.localName === "rect") {
                shape = new Path2D();
                const args = ["x","y","width","height"].map(k => num(node, k));
                if (num(node, "rx")) shape.roundRect(...args, num(node, "rx"));
                else shape.rect(...args);
            } else if (!group) return null;
            const fill = node.getAttribute("fill");
            const paint = paints.get(fill) ?? fill;
            const stroke = node.getAttribute("stroke");
            const lineWidth = num(node, "stroke-width");
            const lineCap = node.getAttribute("stroke-linecap");
            const lineJoin = node.getAttribute("stroke-linejoin");
            const rule = node.getAttribute("fill-rule") || "nonzero";
            const alpha = num(node, "fill-opacity", 1), edge = num(node, "stroke-opacity", 1);
            const child = node.firstElementChild;
            const motion = child?.localName === "animateTransform" ? animation(child) : null;
            const opacity = child?.localName === "animate" ? animation(child) : null;
            const m = !motion && node.hasAttribute("transform") ? node.transform.baseVal.getItem(0).matrix : null;
            const fixed = m && { a: m.a, b: m.b, c: m.c, d: m.d, e: m.e, f: m.f };
            return (ctx, hit, phase) => {
                const visibility = opacity ? Math.max(0, Math.min(1, opacity(ctx, phase))) : 1;
                if (!visibility) return;
                ctx.save();
                if (motion) motion(ctx, phase);
                else if (fixed) ctx.transform(fixed.a, fixed.b, fixed.c, fixed.d, fixed.e, fixed.f);
                if (group) {
                    for (const draw of children) draw(ctx, hit, phase);
                } else {
                    if (paint && paint !== "none") {
                        if (hit) {
                            if (ctx.isPointInPath(shape, hit.x, hit.y, rule)) hit.ids = ids;
                        } else {
                            ctx.globalAlpha = alpha * visibility;
                            ctx.fillStyle = paint;
                            ctx.fill(shape, rule);
                        }
                    }
                    if (stroke && stroke !== "none" && lineWidth > 0) {
                        ctx.lineWidth = lineWidth;
                        ctx.lineCap = lineCap;
                        ctx.lineJoin = lineJoin;
                        if (hit) {
                            if (ctx.isPointInStroke(shape, hit.x, hit.y)) hit.ids = ids;
                        } else {
                            ctx.globalAlpha = edge;
                            ctx.strokeStyle = stroke;
                            ctx.stroke(shape);
                        }
                    }
                }
                ctx.restore();
            };
        }
        const first = svg.querySelector("animateTransform, animate");
        const seconds = first ? parseFloat(first.getAttribute("dur")) : 1;
        const loop = first?.hasAttribute("repeatCount");
        const root = build(svg, []);
        return (ctx, hit, time) => {
            const progress = time / seconds;
            // E.g. 0.3 / 0.1 lands just below 3. Snap only round-off at a loop seam.
            let phase = loop ? progress - Math.floor(progress) : Math.min(progress, 1);
            if (loop && 1 - phase <= 8 * Number.EPSILON * Math.max(progress, 1)) phase = 0;
            root(ctx, hit, phase);
        };
    }

    function supported() {
        return typeof Path2D === "function" && Path2D.prototype.roundRect && window.ResizeObserver;
    }

    function prepare(clip) {
        const source = new DOMParser().parseFromString(clip.svg, "image/svg+xml");
        const svg = document.importNode(source.documentElement, true);
        // Opacity can be applied directly to a single fill. Groups or strokes
        // require compositing first and stay with the native SVG renderer.
        if (svg.querySelector("image, text, filter, clipPath, radialGradient, [style], [stop-opacity]"))
            return null;
        for (const node of svg.querySelectorAll("[opacity], animate")) {
            if (node.localName === "animate") {
                if (node.getAttribute("attributeName") !== "opacity" || !node.parentElement.hasAttribute("opacity"))
                    return null;
            } else if (!node.matches("path, ellipse, rect") || node.hasAttribute("stroke") ||
                node.firstElementChild?.localName !== "animate") return null;
        }
        const sampler = document.createElement("canvas").getContext("2d");
        if (!sampler) return null;
        const draw = compile(svg, sampler);
        const width = svg.viewBox.baseVal.width, height = svg.viewBox.baseVal.height;
        function render(ctx, w, h, t, hit) {
            const scale = Math.min(w / width, h / height);
            ctx.setTransform(scale, 0, 0, scale, (w - width * scale) / 2, (h - height * scale) / 2);
            draw(ctx, hit, t);
        }
        return { width, height, render };
    }

    // A document CSS canvas lets rapid peers display the same pixels without
    // issuing a separate GPU copy for each destination. The screen-facing
    // drawing gets only one update, after this animation callback's players
    // have chosen their poses. A leader always retains a real 2D bitmap.
    const minimumPeers = 16;
    const displayNames = new WeakMap();
    function sharedDisplay(clip, frames) {
        let getContext;
        try {
            if (!window.CSS?.supports("background-image", "-webkit-canvas(hive)")) return;
            getContext = document.getCSSCanvasContext?.bind(document);
            if (!getContext) return;
        } catch { return; }
        const pending = new Set(), visible = new Set();
        let source, time, display, background, failed = false;
        function release() {
            if (display && !visible.size) {
                display.canvas.width = 0;
                display = undefined;
            }
        }
        function remove(view) {
            const queued = pending.delete(view);
            if (!visible.delete(view)) return queued;
            view.ctx.canvas.style.background = "";
            release();
            return true;
        }
        function update() {
            if (pending.size < minimumPeers || frames.get(time) !== source) return false;
            try {
                const { width, height } = source;
                if (!display || display.canvas.width !== width || display.canvas.height !== height) {
                    // Names live in the document. Reuse one per exported clip,
                    // including across teardown and later remounts.
                    let name = displayNames.get(clip);
                    if (!name) {
                        name = "hive-" + crypto.getRandomValues(new Uint32Array(3)).join("-");
                        displayNames.set(clip, name);
                    }
                    display = getContext("2d", name, width, height);
                    display.globalCompositeOperation = "copy";
                    background = "center / 100% 100% no-repeat -webkit-canvas(" + name + ")";
                }
                display.drawImage(source, 0, 0);
                return true;
            } catch {
                failed = true;
                return false;
            }
        }
        function flush() {
            // Missing peers have paused or skipped this update under a
            // different cap. Restore their own pose before advancing the group.
            for (const view of visible) if (!pending.has(view)) {
                remove(view);
                view.draw();
            }
            if (update()) {
                for (const view of pending) if (!visible.has(view)) {
                    const ctx = view.ctx;
                    ctx.resetTransform();
                    ctx.clearRect(0, 0, ctx.canvas.width, ctx.canvas.height);
                    ctx.canvas.style.background = background;
                    visible.add(view);
                }
            } else {
                for (const view of pending) {
                    remove(view);
                    view.draw();
                }
            }
            pending.clear();
            source = undefined;
        }
        function share(view, candidate, t) {
            if (failed || source && source !== candidate) return false;
            if (!source) {
                source = candidate;
                time = t;
                queueMicrotask(flush);
            }
            pending.add(view);
            return true;
        }
        return { remove, share };
    }

    function surfaces({ render }, clip, entry) {
        // Never retain an extra bitmap per time. A visible canvas can be a
        // source for a peer only at its exact time and backing resolution.
        // Repainting, resizing and unmounting invalidate this reference.
        const frames = new Map();
        const display = sharedDisplay(clip, frames);
        return (root, host, defer) => {
            const canvas = document.createElement("canvas");
            const ctx = canvas.getContext("2d");
            if (!ctx) return null;
            canvas.style.cssText = "display:block;width:100%;height:100%";
            root.append(canvas);
            let time = 0, ratio, key;
            function forget() {
                if (frames.get(key) === canvas) frames.delete(key);
                key = undefined;
            }
            const view = { ctx, draw };
            function draw() {
                const w = canvas.width, h = canvas.height;
                ctx.resetTransform();
                ctx.clearRect(0, 0, w, h);
                const source = frames.get(time);
                if (source && source.width === w && source.height === h) {
                    ctx.drawImage(source, 0, 0);
                } else {
                    frames.set(time, canvas);
                    render(ctx, w, h, time);
                }
            }
            const paint = (t, hit, scheduled) => {
                time = t;
                if (ratio !== devicePixelRatio) resize();
                const w = canvas.width, h = canvas.height;
                if (!w || !h) return;
                if (!hit) {
                    if (key === t) {
                        // An explicit advance(0) must also materialize a CSS
                        // peer's pixels for synchronous canvas readback.
                        if (!scheduled && display?.remove(view)) draw();
                        return;
                    }
                    forget();
                    key = t;
                    if (display && scheduled && entry.users > minimumPeers) {
                        const source = frames.get(t);
                        if (source && source.width === w && source.height === h && display.share(view, source, t)) return;
                    }
                    display?.remove(view);
                    return draw();
                }
                render(ctx, w, h, t, hit);
            };
            const resize = () => {
                ratio = devicePixelRatio;
                const w = Math.round(host.clientWidth * ratio), h = Math.round(host.clientHeight * ratio);
                if (w === canvas.width && h === canvas.height) return;
                forget();
                display?.remove(view);
                canvas.width = w;
                canvas.height = h;
            };
            const observer = new ResizeObserver(() => {
                resize();
                if (key === undefined) paint(time);
            });
            observer.observe(host);
            // Avoid forcing layout between appends during a large autoplay
            // mount. Explicit steps and paused mounts still paint immediately.
            let closed = false;
            if (display && defer && entry.users >= minimumPeers) {
                queueMicrotask(() => { if (!closed && ratio === undefined) paint(time); });
            } else paint(0);
            return {
                paint,
                hit(event) {
                    // A host can dispatch a click in the mounting task, before
                    // the deferred first paint has sized the backing bitmap.
                    if (ratio !== devicePixelRatio) paint(time);
                    const r = canvas.getBoundingClientRect();
                    if (!r.width || !r.height) return [];
                    const hit = { ids: [], x: (event.clientX - r.left) * canvas.width / r.width,
                        y: (event.clientY - r.top) * canvas.height / r.height };
                    paint(time, hit);
                    return hit.ids;
                },
                close() {
                    forget();
                    closed = true;
                    display?.remove(view);
                    observer.disconnect();
                }
            };
        };
    }

    function attach(clip, root, host, preferCanvas, promote, autoplay) {
        if (!supported()) return null;
        let entry = entries.get(clip);
        if (!entry) {
            entry = { users: 0 };
            entries.set(clip, entry);
        }
        let view;
        function upgrade() {
            view = entry.mount(root, host);
            if (view) promote(view.paint);
        }
        if (preferCanvas || entry.users > 0) {
            if (entry.mount === undefined) {
                const pose = prepare(clip);
                entry.mount = pose && surfaces(pose, clip, entry);
            }
            view = entry.mount?.(root, host, autoplay);
            if (view && entry.upgrade) {
                entry.upgrade();
                entry.upgrade = undefined;
            }
        } else if (promote) {
            // A single auto player stays on SVG. Only replace its tree once
            // a second player has successfully mounted the same clip on Canvas.
            entry.upgrade = upgrade;
        }
        entry.users++;
        return {
            get paint() { return view?.paint; },
            get hit() { return view?.hit; },
            close() {
                if (entry.upgrade === upgrade) entry.upgrade = undefined;
                view?.close();
                if (--entry.users === 0) entries.delete(clip);
            }
        };
    }
    // For a synchronized, non-interactive crowd there is only one timeline
    // and one hit-free surface. Rasterize one tile and repeat it in two
    // rectangles at most, leaving unused cells in the last row transparent.
    attach.grid = (asset, container, { count, columns = Math.ceil(Math.sqrt(count)),
        clip, label, autoplay = true } = {}) => {
        if (!(container instanceof HTMLElement)) throw new TypeError("Pass a host element to mount.grid().");
        if (!Number.isSafeInteger(count) || !Number.isSafeInteger(columns) ||
            count < 1 || columns < 1 || columns > count) {
            throw new RangeError("Use positive integer count and columns, with columns no greater than count.");
        }
        // Bound the destination bitmap to 16 megapixels, even in a very
        // tall single-column layout or on a high-density display.
        const limit = 4096, rows = Math.ceil(count / columns), remainder = count % columns;
        if (columns > limit || rows > limit) throw new RangeError("A grid supports up to 4096 rows and columns.");
        const timeline = asset.timelines.find(t => clip === undefined ? t.id === asset.selected : t.name === clip);
        if (!timeline) throw new RangeError("Unknown grid clip.");
        const pose = supported() && prepare(timeline);
        const canvas = document.createElement("canvas"), tile = document.createElement("canvas");
        const ctx = canvas.getContext("2d"), stamp = tile.getContext("2d");
        if (!pose || !ctx || !stamp) throw new Error("This grid needs a Canvas-compatible clip and browser.");
        canvas.style.cssText = "display:block;width:100%;height:auto";
        canvas.style.aspectRatio = (columns * pose.width) + " / " + (rows * pose.height);
        canvas.setAttribute("role", "img");
        canvas.setAttribute("aria-label", label ?? timeline.name);
        let elapsed = 0, last, ratio, painted, paused = true, destroyed = false;

        function resize() {
            ratio = devicePixelRatio;
            const width = canvas.clientWidth, height = canvas.clientHeight;
            const scale = Math.min(ratio, limit / Math.max(1, width, height));
            const cell = (length, n) => length ?
                Math.min(Math.floor(limit / n), Math.max(1, Math.round(length * scale / n))) : 0;
            const w = cell(width, columns), h = cell(height, rows);
            if (tile.width === w && tile.height === h && painted !== undefined) return;
            // Integral cell dimensions avoid seams at fractional pixel ratios.
            tile.width = w;
            tile.height = h;
            canvas.width = w * columns;
            canvas.height = h * rows;
            painted = undefined;
        }
        function paint() {
            if (destroyed) return;
            if (ratio !== devicePixelRatio) resize();
            const w = tile.width, h = tile.height;
            if (!w || !h || painted === elapsed) return;
            stamp.resetTransform();
            stamp.clearRect(0, 0, w, h);
            pose.render(stamp, w, h, elapsed);
            ctx.clearRect(0, 0, canvas.width, canvas.height);
            ctx.fillStyle = ctx.createPattern(tile, "repeat");
            const fullHeight = Math.floor(count / columns) * h;
            ctx.fillRect(0, 0, canvas.width, fullHeight);
            if (remainder) ctx.fillRect(0, fullHeight, remainder * w, h);
            painted = elapsed;
        }
        function advance(dt) {
            if (destroyed || !Number.isFinite(dt) || dt < 0 || !Number.isFinite(elapsed + dt)) return;
            elapsed += dt;
            paint();
        }
        function tick(now) {
            if (last !== undefined) advance((now - last) / 1000);
            last = now;
        }
        function play() {
            if (!paused || destroyed) return;
            paused = false;
            last = undefined;
            hiveFrames.start(tick);
        }
        function pause() {
            paused = true;
            hiveFrames.stop(tick);
        }
        const observer = new ResizeObserver(() => {
            if (destroyed) return;
            resize();
            paint();
        });
        function destroy() {
            if (destroyed) return;
            destroyed = true;
            pause();
            observer.disconnect();
            canvas.remove();
            canvas.width = tile.width = 0;
        }
        container.append(canvas);
        try {
            paint();
            observer.observe(canvas);
            if (autoplay) play();
        } catch (error) {
            destroy();
            throw error;
        }
        return Object.freeze({
            renderer: "canvas", play, pause, advance, destroy,
            get paused() { return paused; },
            get time() { return elapsed; }
        });
    };
    return attach;
}
