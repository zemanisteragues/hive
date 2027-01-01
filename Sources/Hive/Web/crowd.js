// One cache per imported module. Each animated clip compiles its timelines once and
// reuses visible canvases as sources until their next paint. Each player owns
// its own clock and has independent pointer hit tests.
function createHiveCrowd() {
    const entries = new WeakMap();

    // Canvas state calls dominate a frame with many small groups. Keep the
    // current matrix in a flat stack, six numbers per depth, and hand a leaf
    // its finished matrix in one call. A node reads its parent at `p` and
    // writes its own matrix at `p + 6`.
    function inherit(m, p) {
        m[p+6] = m[p]; m[p+7] = m[p+1]; m[p+8] = m[p+2];
        m[p+9] = m[p+3]; m[p+10] = m[p+4]; m[p+11] = m[p+5];
    }

    // The exporter emits a single animated transform per group. Read the
    // keyframes once, including the mirrored keys used for ping-pong playback.
    function animation(track) {
        const get = k => track.getAttribute(k);
        const type = get("type");
        const times = get("keyTimes").split(";").map(Number);
        const values = get("values").split(";").map(s => s.split(" ").map(Number));
        const curves = get("keySplines").split(";").map(s => s === "0 0 1 1" ? null : s.split(" ").map(Number));
        const radians = Math.PI / 180;
        return (phase, m, p) => {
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
            // Canvas ignores a nonfinite transform. Keep the parent matrix.
            inherit(m, p);
            const pa = m[p], pb = m[p+1], pc = m[p+2], pd = m[p+3];
            if (type === "rotate" || type === "skewX") {
                if (!Number.isFinite(x)) return;
                if (type === "rotate") {
                    const cos = Math.cos(x * radians), sin = Math.sin(x * radians);
                    m[p+6] = pa*cos + pc*sin; m[p+7] = pb*cos + pd*sin;
                    m[p+8] = pc*cos - pa*sin; m[p+9] = pd*cos - pb*sin;
                } else {
                    const skew = Math.tan(x * radians);
                    m[p+8] = pa*skew + pc; m[p+9] = pb*skew + pd;
                }
                return;
            }
            const y = a[1] + (b[1] - a[1]) * f;
            if (!Number.isFinite(x) || !Number.isFinite(y)) return;
            if (type === "translate") {
                m[p+10] += pa*x + pc*y; m[p+11] += pb*x + pd*y;
            } else {
                m[p+6] = pa*x; m[p+7] = pb*x; m[p+8] = pc*y; m[p+9] = pd*y;
            }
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
        let levels = 1;
        function build(node, parents, depth) {
            if (node.getAttribute("display") === "none") return null;
            levels = Math.max(levels, depth + 2);
            const index = node.getAttribute("data-hive-index");
            const ids = index === null ? parents : [Number(index), ...parents];
            const group = node.localName === "g" || node === svg;
            const children = group ? [...node.children].map(n => build(n, ids, depth + 1)).filter(Boolean) : null;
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
            // Nothing restores the context between shapes, so name the defaults.
            const lineCap = node.getAttribute("stroke-linecap") || "butt";
            const lineJoin = node.getAttribute("stroke-linejoin") || "miter";
            const rule = node.getAttribute("fill-rule") || "nonzero";
            const alpha = num(node, "fill-opacity", 1), edge = num(node, "stroke-opacity", 1);
            const child = node.firstElementChild;
            const motion = child?.localName === "animateTransform" ? animation(child) : null;
            const opacity = child?.localName === "animate" ? animation(child) : null;
            const base = !motion && node.hasAttribute("transform") ? node.transform.baseVal.getItem(0).matrix : null;
            const fixed = base && { a: base.a, b: base.b, c: base.c, d: base.d, e: base.e, f: base.f };
            const fills = paint && paint !== "none", strokes = stroke && stroke !== "none" && lineWidth > 0;
            return (ctx, hit, phase, m, p) => {
                const visibility = opacity ? Math.max(0, Math.min(1, opacity(phase))) : 1;
                if (!visibility) return;
                let at = p;
                if (motion) {
                    motion(phase, m, p);
                    at = p + 6;
                } else if (fixed) {
                    const pa = m[p], pb = m[p+1], pc = m[p+2], pd = m[p+3];
                    m[p+6] = pa*fixed.a + pc*fixed.b; m[p+7] = pb*fixed.a + pd*fixed.b;
                    m[p+8] = pa*fixed.c + pc*fixed.d; m[p+9] = pb*fixed.c + pd*fixed.d;
                    m[p+10] = pa*fixed.e + pc*fixed.f + m[p+4]; m[p+11] = pb*fixed.e + pd*fixed.f + m[p+5];
                    at = p + 6;
                }
                if (group) {
                    for (const draw of children) draw(ctx, hit, phase, m, at);
                } else if (fills || strokes) {
                    ctx.setTransform(m[at], m[at+1], m[at+2], m[at+3], m[at+4], m[at+5]);
                    if (fills) {
                        if (hit) {
                            if (ctx.isPointInPath(shape, hit.x, hit.y, rule)) hit.ids = ids;
                        } else {
                            ctx.globalAlpha = alpha * visibility;
                            ctx.fillStyle = paint;
                            ctx.fill(shape, rule);
                        }
                    }
                    if (strokes) {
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
            };
        }
        const first = svg.querySelector("animateTransform, animate");
        const seconds = first ? parseFloat(first.getAttribute("dur")) : 1;
        const loop = first?.hasAttribute("repeatCount");
        const root = build(svg, [], 0);
        const matrices = new Float64Array(6 * levels);
        // The caller supplies the fitted artboard matrix in the first slot.
        return (ctx, hit, time, a, d, e, f) => {
            const progress = time / seconds;
            // E.g. 0.3 / 0.1 lands just below 3. Snap only round-off at a loop seam.
            let phase = loop ? progress - Math.floor(progress) : Math.min(progress, 1);
            if (loop && 1 - phase <= 8 * Number.EPSILON * Math.max(progress, 1)) phase = 0;
            matrices[0] = a; matrices[1] = 0; matrices[2] = 0;
            matrices[3] = d; matrices[4] = e; matrices[5] = f;
            root(ctx, hit, phase, matrices, 0);
            // A later copy from a peer canvas must stay opaque.
            if (!hit) ctx.globalAlpha = 1;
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
            draw(ctx, hit, t, scale, scale, (w - width * scale) / 2, (h - height * scale) / 2);
        }
        return { width, height, render };
    }

    function surfaces({ render }) {
        // Never retain an extra bitmap per time. A visible canvas can be a
        // source for a peer only at its exact time and backing resolution.
        // Repainting, resizing and unmounting invalidate this reference.
        const frames = new Map();
        return (root, host) => {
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
            const paint = (t, hit) => {
                time = t;
                if (ratio !== devicePixelRatio) resize();
                const w = canvas.width, h = canvas.height;
                if (!w || !h) return;
                if (!hit) {
                    if (key === t) return;
                    forget();
                    key = t;
                    const source = frames.get(t);
                    ctx.resetTransform();
                    ctx.clearRect(0, 0, w, h);
                    if (source && source.width === w && source.height === h) {
                        ctx.drawImage(source, 0, 0);
                        return;
                    }
                    frames.set(t, canvas);
                }
                render(ctx, w, h, t, hit);
            };
            const resize = () => {
                ratio = devicePixelRatio;
                const w = Math.round(host.clientWidth * ratio), h = Math.round(host.clientHeight * ratio);
                if (w === canvas.width && h === canvas.height) return;
                forget();
                canvas.width = w;
                canvas.height = h;
            };
            const observer = new ResizeObserver(() => { resize(); paint(time); });
            observer.observe(host);
            paint(0);
            return {
                paint,
                hit(event) {
                    const r = canvas.getBoundingClientRect();
                    const hit = { ids: [], x: (event.clientX - r.left) * canvas.width / r.width,
                        y: (event.clientY - r.top) * canvas.height / r.height };
                    paint(time, hit);
                    return hit.ids;
                },
                close() {
                    forget();
                    observer.disconnect();
                }
            };
        };
    }

    function attach(clip, root, host, preferCanvas, promote) {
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
                entry.mount = pose && surfaces(pose);
            }
            view = entry.mount?.(root, host);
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
        // Automatic playback keeps its time off screen and draws on return.
        let visible = true, unwatch;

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
        function advance(dt, show = true) {
            if (destroyed || !Number.isFinite(dt) || dt < 0 || !Number.isFinite(elapsed + dt)) return;
            elapsed += dt;
            if (show) paint();
        }
        function tick(now) {
            if (last !== undefined) advance((now - last) / 1000, visible);
            last = now;
        }
        function play() {
            if (!paused || destroyed) return;
            paused = false;
            last = undefined;
            unwatch ??= hiveVisibility(canvas, shown => {
                visible = shown;
                if (visible) paint();
            });
            hiveFrames.start(tick);
        }
        // Only automatic playback is observed. A paused grid shows its true pose.
        function pause() {
            paused = true;
            hiveFrames.stop(tick);
            unwatch?.();
            unwatch = undefined;
            visible = true;
            paint();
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
            renderer: "canvas", play, pause, destroy,
            advance(seconds) { advance(seconds); },
            get paused() { return paused; },
            get time() { return elapsed; }
        });
    };
    return attach;
}
