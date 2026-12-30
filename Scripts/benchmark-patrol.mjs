// Play the same complete round against the same nine character exports.
// The game owns UI, deadlines, decisions and scoring in all three cases.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { chromium, output, origin, pipEngines, server, processes, environment, smoke } from "./benchmark-common.mjs";
import { record } from "./pip-lab.mjs";

const { createCanvas, loadImage } = createRequire(output+"/package.json")("@napi-rs/canvas");
// Keep cross-engine runs uncapped. In a paired product comparison, opt in
// to the new game's 30/60 policy against the previous uncapped game.
const adaptive = process.argv.includes("--adaptive");
if (adaptive && !process.argv.includes("--paired")) throw Error("Use --adaptive with --paired");
const source = file => readFileSync("Examples/PipPatrol/"+file,"utf8");
const game = source("game.js").replace('import mountPip from "../Pip/Pip.js";', `
const mountPip = window.mountPip;
let sequence = 41;
const dealRandom = () => ((sequence = sequence * 16807 % 2147483647) / 2147483647);`).replaceAll("Math.random()", "dealRandom()");
const html = source("index.html").split("<body>")[1].split("<script")[0];

// Workload starts in Hello on every fresh mount. Initialize once per page,
// without rewinding or replacing already initialized players on Start.
async function prepare({engine, adaptive}) {
    const players = window.players = [];
    const loads = [];
    window.ready = async () => Promise.all(loads);
    if (engine === "hive" || engine === "baseline") {
        const mount = (await import(engine==="baseline"?"/previous.js":"/Pip.js")).default;
        window.mountPip = (host, options) => {
            const player = mount(host,options);
            players.push({clock:()=>player.time,state:()=>player.state,rate:()=>player.frameRate});
            return {
                get state() { return player.state; },
                play:player.play, pause:player.pause, set:player.set, fire:player.fire,
                setFrameRates:adaptive ? player.setFrameRates : undefined,
                advance:player.advance, reset() {},
            };
        };
        return;
    }
    const [file,wasm] = await Promise.all(["Pip.riv",engine+".wasm"].map(k=>fetch("/"+k).then(r=>r.arrayBuffer())));
    rive.RuntimeLoader.setWasmBinary(wasm);
    const riveFile = new rive.RiveFile({buffer:file});
    await riveFile.init();
    window.mountPip = host => {
        const canvas = host.appendChild(document.createElement("canvas"));
        canvas.style.cssText = "display:block;width:100%;height:100%";
        canvas.width = host.clientWidth;
        canvas.height = host.clientHeight;
        const track = {time:0};
        players.push({clock:()=>track.time,state:()=>track.state});
        let player, hover, jump, playing = true;
        loads.push(new Promise((resolve,reject)=>{
            player = new rive.Rive({
                canvas, riveFile, stateMachines:"State Machine", autoplay:true,
                useOffscreenRenderer:engine === "webgl2",
                onLoad() {
                    const inputs = player.stateMachineInputs("State Machine");
                    hover = inputs.find(i=>i.name==="Hover");
                    jump = inputs.find(i=>i.name==="Jump");
                    if (!hover || !jump) return reject(Error("Missing inputs"));
                    resolve();
                },
                onLoadError:e=>reject(Error(String(e.data))),
                onAdvance:e=>{if (e.data>0) track.time++},
                onStateChange:e=>{track.state=e.data.at(-1)}
            });
        }));
        return {
            get state() { return track.state; },
            set(k,v) { if (hover && k==="Hover") hover.value=v; },
            fire(k) { if (k==="Jump") jump.fire(); },
            play() { if (!playing) { player.play(); playing = true; } },
            pause() { if (playing) { player.pause(); playing = false; } },
            reset() {}, advance() {},
        };
    };
}

async function verifyMotion(page) {
    const bounds = await page.locator(".panda").evaluateAll(nodes=>nodes.map(el=>{
        const {x,y,width,height}=el.getBoundingClientRect();
        return [x,y,width,height].map(Math.floor);
    }));
    assert.equal(bounds.length,9);
    async function sample() {
        const image = await loadImage(await page.screenshot());
        const ctx = createCanvas(image.width,image.height).getContext("2d");
        ctx.drawImage(image,0,0);
        return bounds.map(rect=>ctx.getImageData(...rect).data);
    }
    const a=await sample();
    await page.waitForTimeout(530);
    const b=await sample();
    const delta = a.map((img,i)=>{
        let count=0;
        for (let p=0;p<img.length;p+=4) if (Math.abs(img[p]-b[i][p])>15) count++;
        return count;
    });
    assert(Math.min(...delta)>40, "Idle or blank tile " + delta.join());
    return {width:bounds[0][2],minChanged:Math.min(...delta)};
}

function play() {
    return new Promise((resolve,reject)=>{
        const mode = ()=>document.body.dataset.mode;
        const answers=[],gaps=[],confirmations=[];
        let start, last, prompt, waiting=false;
        const clocks = players.map(p=>p.clock()), changes=clocks.map(()=>0);
        function frame(t) {
            start ??= t;
            if (t-start>26000 || mode()==="lost") return reject(Error("Failed game"));
            if (last !== undefined) gaps.push(t-last);
            last=t;
            players.forEach((p,i)=>{
                const c=p.clock();
                if (clocks[i]!==c) changes[i]++;
                clocks[i]=c;
            });
            if (waiting && players[answers.at(-1)].state()==="Hop") {
                confirmations.push(t-waiting);
                waiting=false;
            }
            if (mode()==="playing") {
                prompt ??= t;
                if (t-prompt>=625) {
                    const badge=document.querySelector("#sample use").getAttribute("href");
                    const targets=[...document.querySelectorAll(".badge use")];
                    const i=targets.findIndex(el=>el.getAttribute("href")===badge);
                    if (i<0) return reject(Error("Unsolvable turn"));
                    if (players[i].state() !== "Hello") return reject(Error("Unexpected state before jump"));
                    answers.push(i);
                    waiting=t;
                    document.dispatchEvent(new KeyboardEvent("keydown",{key:String(i+1),bubbles:true}));
                    prompt=undefined;
                }
            }
            if (mode()==="won") {
                const seconds=(t-start)/1000;
                gaps.sort((a,b)=>a-b);
                resolve({seconds,answers,score:Number(document.querySelector("#score").textContent),
                    confirmations,slowestClock:Math.min(...changes)/seconds,
                    p95:gaps[Math.ceil(gaps.length*.95)-1],over25ms:gaps.filter(g=>g>25).length});
                return;
            }
            requestAnimationFrame(frame);
        }
        document.querySelector("#start").click();
        requestAnimationFrame(frame);
    });
}

async function run(engine,round) {
    const browser = await chromium.launch({channel:"chrome",headless:true});
    try {
        const session=await browser.newBrowserCDPSession();
        environment.chrome=browser.version();
        const page=await browser.newPage({viewport:{width:1080,height:850},deviceScaleFactor:1});
        const errors=[];
        page.on("pageerror",e=>errors.push(String(e)));
        await page.goto(origin);
        await page.mouse.move(1077,847);
        await page.waitForTimeout(200);
        const blank=await processes(session);
        await page.evaluate(markup=>{document.body.innerHTML=markup},html);
        await page.addStyleTag({content:source("style.css")});
        if (engine!=="hive" && engine!=="baseline") await page.addScriptTag({url:"/"+engine+".js"});
        const capped = adaptive && engine === "hive";
        await page.evaluate(prepare,{engine,adaptive:capped});
        await page.addScriptTag({type:"module",content:game});
        await page.waitForFunction(()=>window.players.length===9,null,{timeout:4500});
        await page.evaluate(()=>window.ready());
        await page.waitForFunction(()=>players.every(p=>p.clock()>0 && p.state()==="Hello"),null,{timeout:4500});
        if (capped) assert(await page.evaluate(()=>players.every(p=>p.rate()===30)));
        const visible=await verifyMotion(page);
        assert.deepEqual(errors,[]);
        const before=await processes(session);
        const result=await page.evaluate(play);
        const after=await processes(session);
        assert.deepEqual(errors,[]);
        assert.equal(after.renderers,blank.renderers);
        assert.equal(after.gpu,before.gpu);
        assert.equal(result.score,2400);
        assert.equal(result.confirmations.length,12,JSON.stringify(result));
        assert(result.slowestClock > 5);
        const cpu = Object.keys(after.cpu).reduce((s,k)=>s+after.cpu[k]-(before.cpu[k]??0),0);
        return {engine,round,ratePolicy:capped?"30 idle / 60 active":"native",...visible,...result,rssDelta:after.rssMiB-blank.rssMiB,
            gpuProcessCpuMsPerSec:(after.cpu[after.gpu]-before.cpu[before.gpu])*1e6/(after.stamp-before.stamp),
            cpuMsPerSec:cpu*1e6/(after.stamp-before.stamp)};
    } finally { await browser.close(); }
}
const runs=[];
try {
    for (let r=0;r<(smoke?1:3);r++) for (let i=0;i<pipEngines.length;i++) {
        const row=await run(pipEngines[(i+r)%pipEngines.length],r+1);
        if (runs.length) assert.deepEqual(row.answers,runs[0].answers);
        console.log(JSON.stringify(row));
        runs.push(row);
        record(adaptive ? "patrol-adaptive" : "patrol",{runs});
    }
} finally {server.close();}
