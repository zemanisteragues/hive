// Compare small shared and independent canvases with a browser SVG control.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { chromium, origin, output, server } from "./benchmark-common.mjs";

const {createCanvas,loadImage} = createRequire(output+"/package.json")("@napi-rs/canvas");
const browser = await chromium.launch({channel:"chrome",headless:true});
try {
    const page = await browser.newPage({viewport:{width:1056,height:960}});
    const errors = [];
    page.on("pageerror", error => errors.push(String(error)));
    const images=[];
    await page.exposeFunction("compareTile",async (index)=>{
        const ctx=createCanvas(1056,960).getContext("2d");
        ctx.drawImage(await loadImage(await page.screenshot()),0,0);
        const tile=ctx.getImageData(index%10*96,Math.floor(index/10)*96,96,96).data;
        const svg=ctx.getImageData(960,0,96,96).data;
        const delta=tile.reduce((s,v,i)=>s+(i%4===3?0:Math.abs(v-svg[i])),0)/(96*96*3);
        images.push(delta);
        assert(delta<1.5,"Canvas and SVG diverged at tile "+index+": "+delta);
    });
    await page.goto(origin);
    const observed = await page.evaluate(async () => {
        const {default:mount} = await import("/Pip.js");
        document.body.style.cssText = "display:grid;grid-template-columns:repeat(10,96px);margin:0";
        const tiles = Array.from({length:100},()=>{
            const host = document.body.appendChild(document.createElement("div"));
            host.style.height = "96px";
            return {host,player:mount(host,{autoplay:false, renderer:"canvas"})};
        });
        const control=document.body.appendChild(document.createElement("div"));
        control.style.cssText="position:absolute;left:960px;top:0;width:96px;height:96px";
        const svg=mount(control,{renderer:"svg",autoplay:false});
        async function compare(i) {
            svg.reset();
            svg.advance(tiles[i].player.time);
            await window.compareTile(i);
        }
        function surface(tile) {
            return tile.host.firstElementChild.lastElementChild.shadowRoot.querySelector("canvas");
        }
        function state() {
            return new Set(tiles.map(t=>t.player.time)).size;
        }
        function advance(frames) {
            for (let i=0; i<frames; i++) for (const {player} of tiles) player.advance(1/60);
        }
        const starting = tiles.map(surface);
        advance(14);
        const synced = state();
        await compare(87);
        const stable = tiles.map(surface);
        advance(14);
        const same = tiles.every((t,i)=>stable[i] === surface(t));
        tiles.forEach(({player},i)=>player.advance(i/32));
        advance(14);
        const independent = state();
        await compare(34);
        const different = new Set(tiles.map(surface)).size;
        tiles.forEach(({player})=>player.reset());
        advance(14);
        const resynced = state();
        await compare(97);
        svg.destroy();
        const first = tiles[0];
        first.host.style.height = "230px";
        await new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done)));
        const resized = [surface(first).height, surface(tiles[1]).height];
        first.player.clip("Hop");
        const singleFill = Boolean(surface(first));
        first.player.clip("Listen");
        const strokeFallback = !surface(first);
        const replaced = tiles.filter((tile,i)=>!starting[i].isConnected).length;
        tiles.forEach(({player})=>player.destroy());
        return {synced,same,independent,different,resynced,resized,singleFill,strokeFallback,replaced,
            clean:tiles.every(t=>t.host.childElementCount===0)};
    });
    assert.deepEqual(errors,[]);
    assert.equal(images.length,3);
    console.log("Mean RGB errors against native SVG",images);
    assert.deepEqual(observed,{synced:1,same:true,independent:100,different:100,resynced:1,
        resized:[230,96],singleFill:true,strokeFallback:true,replaced:100,clean:true});
    console.log("Shared frames, independent clocks, size changes, opacity and teardown passed",observed);
} finally {
    await browser.close();
    server.close();
}
