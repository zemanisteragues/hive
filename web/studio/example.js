import { createProject, createLayer, setKey } from './model.js'

// Every part of the example is editable. Coordinates below are in artboard
// space, converted to centered paths so rotations use the artwork's center.
export function example() {
  const project = createProject('Alpine Drift', 960, 600, 30, 120)
  const board = project.boards[0], clip = board.clips[0]
  board.background = '#FFC585'
  function add(type, name, fill, attrs) {
    const layer = createLayer(type, { name, fill, ...attrs })
    board.layers.push(layer)
    return layer
  }
  function path(name, fill, data, attrs = {}) {
    const pairs = [...data.matchAll(/(-?[\d.]+) (-?[\d.]+)/g)]
    const xs = pairs.map(p => Number(p[1])), ys = pairs.map(p => Number(p[2]))
    const x = (Math.min(...xs) + Math.max(...xs)) / 2, y = (Math.min(...ys) + Math.max(...ys)) / 2
    const d = data.replace(/(-?[\d.]+) (-?[\d.]+)/g, (_, a, b) => (a - x) + ' ' + (b - y))
    return add('path', name, fill, { d, x, y, width: Math.max(...xs) - Math.min(...xs),
      height: Math.max(...ys) - Math.min(...ys), ...attrs })
  }
  function drift(layer, prop, ...values) {
    values.forEach((delta, index) => setKey(clip, layer.id, prop,
      Math.round(index * 120 / (values.length - 1)), layer[prop] + delta))
  }
  const gradient = {
    type: 'linear', x1: 0.5, y1: 0, x2: 0.5, y2: 1,
    stops: [[0, '#5442A6'], [0.28, '#C168AB'], [0.48, '#FF927C'], [0.65, '#FFCF8A'], [1, '#FFDEA0']]
      .map(([offset, color]) => ({ offset, color }))
  }
  add('rect', 'Twilight sky', '#FF987C', { x: 480, y: 300, width: 960, height: 600, gradient, locked: true })
  let seed = 7
  function random() { seed = (seed * 16807) % 2147483647; return seed / 2147483647 }
  const rnd = Math.round
  let dust = ''
  for (let i = 0; i < 68; i++) {
    const x = rnd(960 * random()), y = rnd(168 * random()), r = i % 9 === 0 ? 3 : 1
    dust += `M${x} ${y-r*2} L${x+1} ${y-1} L${x+r} ${y} L${x+1} ${y+1} L${x} ${y+r*2} L${x-1} ${y+1} L${x-r} ${y} L${x-1} ${y-1}Z`
  }
  path('Starlight', '#FFEED8', dust, { opacity: 0.66 })
  for (const [diameter,opacity] of [[306,0.09],[246,0.15],[188,1]]) {
    const sun = add('ellipse', diameter === 188 ? 'Sun' : 'Sun glow', '#FFF0AD',
      { x: 646, y: 284, width: diameter, height: diameter, opacity })
    drift(sun, 'y', 0, -36, 0)
  }
  const peaks = 'M-120 300 L60 246 L145 291 L200 280 L250 308 L388 255 L459 310 L511 322 L557 300 L638 345 L726 309 L766 282 L836 295 L980 205 L1000 624 L-120 624 Z'
  path('Distant peaks', '#DF738D', peaks)
  path('Rock faces', '#ED8190', 'M60 246 L145 291 L220 344 L125 321Z M388 255 L459 310 L511 322 L575 390 L413 309Z M766 282 L836 295 L845 377 L749 350 L788 311Z')
  path('Rose ridge', '#AD5692','M-15 247 L75 311 L147 326 L198 310 L332 356 L397 331 L514 371 L578 345 L665 365 L822 292 L846 291 L958 241 L990 260 L994 620 L-15 620Z')
  path('Purple hills', '#77468B','M-10 230 L42 258 L130 300 L219 366 L268 364 L487 414 L563 408 L678 430 L709 360 L804 346 L864 313 L968 303 L970 600 L-10 600Z')
  path('Valley', '#493474','M-10 278 L127 351 L211 385 L298 398 L479 462 L537 446 L644 421 L713 393 L759 381 L822 358 L853 358 L968 307 L978 602 L-10 602Z')
  function pine(x, y, h) {
    const points = [[0,-100],[7,-76],[4,-78],[12,-61],[7,-63],[16,-41],[10,-45],[21,-21],[13,-24],[24,-8],[3,-11],[3,0],[-3,0],[-3,-11],[-24,-8],[-15,-25],[-21,-21],[-10,-45],[-16,-41],[-7,-64],[-12,-61],[-4,-79],[-7,-76]]
    return 'M' + points.map(([dx,dy]) => rnd(x + dx*h/100) + ' ' + rnd(y + dy*h/100)).join(' L') + 'Z'
  }
  function woods(name, fill, line, spacing, height) {
    let forest = ''
    for (let i=1; i<line.length; i++) {
      const [x0,y0] = line[i-1], [x1,y1] = line[i]
      for (let x=x0; x<x1; x+=spacing) {
        const y = y0 + (x-x0)/(x1-x0)*(y1-y0)
        forest += pine(x,y + height/8, height*(0.36+random()*0.66))
      }
    }
    path(name, fill, forest + 'M' + line.map(p => p.join(' ')).join(' L') + ' L970 601 L-10 601Z')
  }
  woods('Far forest', '#342957', [[-10,356],[190,417],[450,488],[580,486],[787,406],[970,376]], 8, 42)
  const ink = '#1B1B3B'
  woods('Pine ridge', ink, [[-10,420],[174,400],[240,395],[333,409],[478,479],[635,552],[970,518]], 14, 64)
  // The lookout tower, its light and the rocky outcrop.
  path('Lookout', ink, 'M177 403 L207 271 L215 271 L190 405Z M278 410 L246 271 L254 271 L292 405Z M199 319 L263 319 L263 325 L199 325Z M188 367 L275 367 L275 373 L188 373Z M206 276 L266 318 L260 321 L203 279Z M253 276 L202 321 L198 319 L249 275Z M202 324 L281 369 L276 372 L198 326Z M263 323 L192 372 L189 369 L259 322Z M186 372 L277 403 L276 411 L186 377Z M275 373 L187 407 L184 402 L269 371Z M175 267 L284 267 L284 275 L175 275Z M191 270 L191 228 L268 228 L268 270Z M177 230 L228 202 L284 230Z M226 206 L226 164 L229 164 L229 206Z M253 220 L253 193 L260 193 L260 222Z M175 268 L175 250 L183 250 L183 252 L177 252 L177 268Z M282 268 L282 252 L266 252 L266 250 L284 250 L284 268Z')
  const light = path('Cabin glow', '#FFCF78', 'M198 233 L211 233 L211 250 L198 250Z M215 233 L228 233 L228 250 L215 250Z M232 233 L249 233 L249 250 L232 250Z M253 233 L263 233 L263 250 L253 250Z')
  drift(light,'opacity',0,-0.37,0,-0.18,0)
  const trees = pine(16,508,300)+pine(94,492,180)+pine(136,478,128)+pine(386,505,123)+pine(440,510,84)+pine(703,589,131)+pine(800,572,174)+pine(856,573,219)+pine(944,601,369)
  path('Evergreens', '#12132B', trees + 'M-20 440 L206 479 L365 525 L548 610 L681 544 L786 513 L971 423 L971 610 L-20 610Z')
  const mist = path('Clouds', '#FFB08D','M23 183 Q61 180 92 168 Q110 160 144 164 Q167 166 204 151 Q236 139 310 152 Q255 153 210 168 Q143 185 23 183Z M676 168 Q750 162 774 148 Q798 129 840 134 Q860 138 884 127 Q916 112 996 112 L996 130 Q945 124 880 150 Q826 172 676 168Z M684 173 Q756 170 825 171 Q731 181 684 173Z M32 199 L119 187 L141 191Z', { opacity:0.49 })
  drift(mist,'x',0,-48,0)
  const birds = path('Swifts', '#241D46', 'M388 178 Q409 175 418 188 Q427 174 450 170 Q431 179 419 197 Q405 182 388 178Z M455 145 Q469 144 475 151 Q482 141 498 139 Q483 145 476 158 Q466 149 455 145Z M457 205 Q469 200 480 207 Q484 198 497 194 Q487 200 482 215 Q470 205 457 205Z')
  drift(birds,'x',0,89,190,96,0)
  drift(birds,'y',0,-39,-53,-16,0)
  drift(birds,'rotation',0,-9,2,10,0)
  return project
}
