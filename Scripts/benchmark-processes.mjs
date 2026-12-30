// CPU time for Playwright's Firefox and WebKit on macOS. Track only the
// browser's own processes. WebKit launches its three helpers via launchd.
import { execFileSync } from "node:child_process";
import { dirname } from "node:path";

function snapshot() {
    const start = performance.now();
    const output = execFileSync("/bin/ps", ["-axww", "-o", "pid=,ppid=,time=,comm="],
        { encoding: "utf8", maxBuffer: 8 * 1024 * 1024 });
    const stamp = (start + performance.now()) / 2;
    const list = [];
    for (const line of output.split("\n")) {
        const m = line.trim().match(/^(\d+)\s+(\d+)\s+([\d:.]+)\s+(.+)$/);
        if (!m) continue;
        const seconds = m[3].split(":").reduce((time, part) => time * 60 + Number(part), 0);
        list.push({ pid: Number(m[1]), parent: Number(m[2]), seconds, path: m[4] });
    }
    return { stamp, list };
}

export async function launchWithCounters(driver) {
    const webkit = driver.name() === "webkit";
    const folder = dirname(driver.executablePath()) + "/";
    const helpers = ({ list }) => list.filter(p => p.path.startsWith(folder) && p.path.includes(".xpc/"));
    // Wait briefly for helpers from the preceding trial to exit. Never
    // attribute a concurrent browser's work to the current measurement.
    if (webkit) {
        for (let i = 0; i < 8 && helpers(snapshot()).length; i++) {
            await new Promise(done => setTimeout(done, 250));
        }
        if (helpers(snapshot()).length) throw Error("Close other Playwright WebKit sessions first");
    }
    const server = await driver.launchServer({ headless: true });
    const root = server.process().pid;
    function sample() {
        const current = snapshot();
        const ids = new Set([root]);
        if (webkit) {
            const services = helpers(current);
            const roles = ["GPU", "WebContent", "Networking"];
            if (services.length !== roles.length || !roles.every(role =>
                services.some(p => p.path.endsWith("." + role + ".Development")))) {
                throw Error("Cannot isolate the WebKit GPU, networking and content helpers");
            }
            for (const service of services) ids.add(service.pid);
        }
        let size;
        do {
            size = ids.size;
            for (const p of current.list) if (ids.has(p.parent)) ids.add(p.pid);
        } while (size !== ids.size);
        const cpu = {};
        for (const p of current.list) if (ids.has(p.pid)) cpu[p.pid] = p.seconds;
        if (cpu[root] === undefined || ids.size < 3) throw Error("Incomplete browser process tree");
        return { stamp: current.stamp, cpu };
    }
    try {
        const browser = await driver.connect(server.wsEndpoint());
        return { browser, sample, close: () => server.close() };
    } catch (error) {
        await server.close();
        throw error;
    }
}
