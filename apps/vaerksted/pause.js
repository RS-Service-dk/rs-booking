// Pauseskærm til værkstedsskærmen, bygget over Dannies LED-banner:
// kulfiber, motorlogo med lyn og et brændende hjul, der kører teksten frem.
// Styres fra index.html: RSPause.start() og RSPause.stop(). Viser med vilje ingen navne eller nummerplader.
window.RSPause = (() => {
  const OR = '#F2AA47', W = 1920, H = 1080, R = 92, TY = 690, CX = W / 2;
  const TXT = ['DIT Autoværksted i Silkeborg', 'alle former for reparationer på din bil', 'www.rs-service.nu'];
  const RUL = 1500, HOLD = 5200;                       // ms hjulet ruller, og ms teksten står
  const DAG = ['søndag','mandag','tirsdag','onsdag','torsdag','fredag','lørdag'], MD = ['januar','februar','marts','april','maj','juni','juli','august','september','oktober','november','december'];
  let el, cv, c, raf = 0, t0 = 0, last = 0, P = [], lines = [], rim, ild, roeg, hvid, slaaet = 0, lyn = null, nextLyn = 0, tick = 0;
  const rnd = (a, b) => a + Math.random() * (b - a), lave = (w, h) => Object.assign(document.createElement('canvas'), {width:w, height:h});
  const font = s => `700 ${s}px Play, Outfit, sans-serif`;

  function plet(stops){ const k = lave(128, 128), x = k.getContext('2d'), g = x.createRadialGradient(64, 64, 0, 64, 64, 64); stops.forEach(s => g.addColorStop(s[0], s[1])); x.fillStyle = g; x.fillRect(0, 0, 128, 128); return k; }
  function hjul(){
    const s = R * 2 + 8, k = lave(s, s), x = k.getContext('2d'); x.translate(s / 2, s / 2);
    let g = x.createRadialGradient(0, 0, R * .66, 0, 0, R); g.addColorStop(0, '#050505'); g.addColorStop(.35, '#2b2b2b'); g.addColorStop(.7, '#151515'); g.addColorStop(1, '#000');
    x.fillStyle = g; x.beginPath(); x.arc(0, 0, R, 0, 7); x.fill();
    x.strokeStyle = '#3c3c3c'; x.lineWidth = 2; for (let i = 0; i < 40; i++){ const a = i * Math.PI / 20; x.beginPath(); x.moveTo(Math.cos(a) * R * .93, Math.sin(a) * R * .93); x.lineTo(Math.cos(a + .05) * R, Math.sin(a + .05) * R); x.stroke(); }
    x.fillStyle = '#0c0c0c'; x.beginPath(); x.arc(0, 0, R * .7, 0, 7); x.fill();
    g = x.createLinearGradient(-R, -R, R, R); g.addColorStop(0, '#fff'); g.addColorStop(.45, '#a9adb3'); g.addColorStop(.6, '#e9ebee'); g.addColorStop(1, '#777c84');
    x.strokeStyle = g; x.lineWidth = R * .075; x.beginPath(); x.arc(0, 0, R * .69, 0, 7); x.stroke();
    x.fillStyle = g; for (let i = 0; i < 5; i++){ x.save(); x.rotate(i * Math.PI * 2 / 5); x.beginPath(); x.moveTo(-R * .1, 0); x.lineTo(-R * .17, -R * .67); x.lineTo(R * .17, -R * .67); x.lineTo(R * .1, 0); x.fill();
      x.fillStyle = '#55595f'; x.beginPath(); x.moveTo(-R * .02, -R * .22); x.lineTo(-R * .06, -R * .6); x.lineTo(R * .06, -R * .6); x.lineTo(R * .02, -R * .22); x.fill(); x.fillStyle = g; x.restore(); }
    x.beginPath(); x.arc(0, 0, R * .19, 0, 7); x.fill(); x.fillStyle = '#33363b'; x.beginPath(); x.arc(0, 0, R * .09, 0, 7); x.fill();
    return k;
  }
  function linje(s){
    let z = 128; c.font = font(z); while (c.measureText(s).width > W - 300) c.font = font(z -= 2);
    const w = c.measureText(s).width, x0 = CX - w / 2;
    return {s, z, x0, w, b:[...s].map((ch, i) => ({ch, x:x0 + c.measureText(s.slice(0, i)).width, w:c.measureText(ch).width}))};
  }
  // Dannies logo, tegnet nøjagtigt efter filen på rs-service.nu
  const lynet = new Path2D('M361 36.5L357.5 39L262.5 142L263 144.5L309 144.5L310 146L274 183L247.5 184L231.5 245L232 247.5L236 246.5L328 189.5L329.5 188L328 186.5L313.5 186L392.5 117L391 115.5L352 115L430 38L430 37Z'), motor = new Path2D('M152 37.5L151 55L152 70L209 70.5L210.5 73L210.5 86L209 87.5L112 87.5L110.5 90L110.5 158L109 159.5L90 159.5L88.5 158L88 95.5L85 94.5L72 94.5L57.5 108L56.5 112L56.5 167L67.5 180L67.5 258L69 259.5L90.5 259L90.5 196L94 194L104 193.5L108.5 195L108.5 258L110 259.5L170 259.5L215 298.5L220 302.5L223 303.5L383 303.5L385.5 302L386 269L387 267.5L390 267.5L402 267.5L404 269L405 297L405.5 302L407 303.5L446 303.5L472 278L472.5 167L454.5 133L451 129.5L404 129.5L403 132L402 166.5L392 167.5L387 166L386.5 148L385 146.5L367.5 163L366.5 165L366.5 181L368 189.5L419 190L423 188.5L427.5 182L428 158L429 156.5L434 156.5L439 164L441.5 171L441.5 268L440.5 271L433 279.5L426 280L423.5 279L422.5 248L422 246.5L420 245.5L368 245.5L366 246.5L364.5 250L364.5 270L363 271.5L229 272.5L224 270L183 233.5L136 233.5L135 216L134.5 129L134.5 116L136 113.5L271 113.5L293.5 90L294 88L245 87.5L243.5 84L243.5 75L245 71L304 70.5L305.5 68L305.5 39L304 37.5Z'), navn = new Path2D('M537 103.5L535 105L534.5 109L535 220.5L536 221.5L558 221.5L560.5 220L560.5 180L562 177.5L565 177.5L566 178.5L592 178.5L599 180.5L605 186L608.5 192L610.5 200L612.5 219L614 221L641.5 221L642.5 216L640.5 211L640.5 199L639.5 198L638.5 189L633.5 179L629 174.5L622.5 171L633.5 163L637.5 157L640.5 149L640.5 128L639.5 127L639.5 124L634.5 116L627 109.5L620 106.5L611 104.5L599 104.5L597 103.5ZM914 104L905 104.5L896 107.5L891.5 110L883.5 119L878.5 132L878.5 144L883 157L891 166.5L899 170.5L909 172.5L943 173L952 174.5L958.5 181L959.5 189L958.5 192L954 196.5L948 198.5L889 198.5L886 199.5L884.5 201L884.5 221L957 221.5L969 219.5L975 216.5L980 212L984.5 206L989.5 191L988.5 177L983.5 164L977 157.5L967 152.5L949 150.5L920 150.5L915 149.5L909.5 145L907.5 138L908.5 137L908.5 133L913 128.5L920 126.5L978 126.5L981 125.5L982.5 124L982.5 106L981.5 104ZM1279 104L1276 104.5L1274.5 106L1274.5 125L1275.5 127L1294 128L1298.5 127L1299.5 123L1298.5 105L1295 103.5ZM561.5 127L565 126L601 126.5L604 127.5L608.5 130L611.5 135L612 142L610 149L605 153.5L597 155L562 155L561 149ZM674 135.5L669 136.5L663 139.5L658.5 144L654.5 152L653.5 164L657.5 175L663 182L671 186.5L676 187.5L709 188.5L713.5 193L713.5 198L711 200.5L708 201.5L678 201.5L677 202.5L657 201.5L654.5 204L654.5 217L655.5 221L715 221.5L721 220.5L728 217.5L735.5 209L738.5 201L738.5 188L735.5 180L729 173.5L719 169.5L704 169.5L703 168.5L687 168.5L684 167.5L680.5 164L680.5 159L685 155.5L733 155.5L734.5 154L734.5 138L733.5 136ZM1033 136L1027 136.5L1015 141.5L1007.5 149L1001.5 160L1001.5 163L999.5 167L999.5 173L998.5 174L998.5 182L999.5 183L999.5 189L1004.5 203L1014 213.5L1026 219.5L1034 221.5L1075 221.5L1076.5 218L1076.5 207L1075 202.5L1041 201.5L1040 200.5L1037 200.5L1033 199L1030.5 197L1028 193L1027.5 190L1028 188.5L1074 188L1075.5 187L1076.5 184L1075.5 170L1071 168.5L1029 168.5L1027.5 167L1029.5 160L1036 155.5L1075 154.5L1076.5 150L1075.5 136ZM1095 135.5L1092.5 139L1092.5 217L1095 221.5L1117 221.5L1118.5 220L1118.5 158L1119.5 156L1130 155.5L1133 156.5L1137.5 162L1139 174.5L1163 174.5L1163.5 158L1162.5 157L1162.5 152L1160.5 146L1157 141.5L1153 138.5L1146 136.5L1134 135.5ZM1167 135.5L1166.5 140L1168.5 143L1169.5 148L1172.5 153L1175.5 163L1184.5 183L1195.5 213L1200 221L1226 221.5L1227.5 220L1247 174L1249.5 171L1249.5 169L1252.5 164L1255.5 155L1259.5 148L1259.5 146L1262.5 140L1262.5 136L1240 135.5L1237 136L1232.5 144L1232.5 146L1227.5 156L1226.5 161L1221.5 171L1220.5 176L1218.5 178L1217.5 183L1214 190.5L1193.5 137L1191 135.5ZM1276 135.5L1274.5 138L1274.5 220L1276 221.5L1298 221.5L1299.5 220L1299.5 138L1298 135.5ZM1348 136L1335 138.5L1330 141.5L1322.5 149L1318.5 156L1315.5 170L1315.5 186L1318 196L1317.5 197L1321.5 205L1323.5 208L1333 216.5L1345 220.5L1350 221.5L1392 221.5L1393.5 220L1393.5 203L1392 201.5L1367 202.5L1357 201.5L1352 199.5L1347 196L1342.5 190L1341 182L1340.5 176L1343 165L1345.5 161L1350 157.5L1355 155.5L1362 154.5L1391 155.5L1393 154.5L1393 136ZM1438 135.5L1423 139.5L1411.5 150L1408.5 155L1409.5 156L1407.5 159L1403.5 173L1403.5 183L1408.5 201L1411.5 206L1420 214.5L1431 219.5L1440 221.5L1480 221.5L1481 218L1481 206L1480 202.5L1453 202.5L1442 201L1435.5 197L1432.5 191L1433 188.5L1478 188.5L1480 187.5L1481 184L1481 172L1480 169L1434 168.5L1432.5 167L1434.5 160L1441 155.5L1451 154.5L1480 154.5L1481 147L1480.5 136ZM789 165L787.5 168L787.5 174L787.5 183L789 186.5L826 187L829 186L830.5 184L830.5 169L828 164.5Z');
  // Som i Dannies video: motoren popper frem, navnet drejer ind, og lynet skyder ned oppefra og ind i motoren
  const kurve = (t, ...p) => { if (t <= p[0][0]) return p[0][1]; for (let i = 1; i < p.length; i++) if (t < p[i][0]){ const q = (t - p[i-1][0]) / (p[i][0] - p[i-1][0]); return p[i-1][1] + (p[i][1] - p[i-1][1]) * (q * q * (3 - 2 * q)); } return p[p.length-1][1]; };
  const SLAG = 2080;                                   // her rammer lynet
  function del(sti, mx, my, k, r){ if (k <= 0) return; c.save(); c.translate(mx, my); c.rotate(r); c.scale(k, k); c.translate(-mx, -my); c.fill(sti, 'evenodd'); c.restore(); }
  function logo(t){
    const b = 1200, k = b / 1426, x0 = CX - b / 2, ryst = t > SLAG && t < SLAG + 260 ? (1 - (t - SLAG) / 260) * 14 : 0;
    c.save(); c.translate(x0 + rnd(-ryst, ryst), 215 + rnd(-ryst, ryst)); c.scale(k, k); c.translate(-56, -36); c.fillStyle = OR;
    del(motor, 264, 170, kurve(t, [0, 0], [330, 1.42], [700, .97], [820, 1]), 0);
    del(navn, 1008, 163, kurve(t, [850, 0], [1250, 1.14], [1450, .97], [1560, 1]), kurve(t, [850, 1.1], [1060, -.32], [1290, .1], [1450, -.03], [1560, 0]));
    if (t > SLAG - 210){ const q = Math.min(1, (t - SLAG + 210) / 210), a = 1 - q * q; c.save(); c.translate(560 * a, -692 * a); c.fill(lynet); c.restore(); }
    if (t > SLAG && t < SLAG + 450){ const a = 1 - (t - SLAG) / 450; c.globalCompositeOperation = 'lighter'; c.globalAlpha = a; c.drawImage(hvid, 300 - 430, 150 - 430, 860, 860); c.globalAlpha = a * .9; c.fillStyle = '#fff'; c.fill(lynet); }
    c.restore(); return x0;
  }
  function nytLyn(x0){
    const gren = (x, y, l, b) => { const p = [[x, y]]; while (l > 0){ const d = rnd(18, 46); x += d; y += rnd(-24, 24); l -= d; p.push([x, y]); if (b && Math.random() < .16) grene.push(gren(x, y, rnd(80, 240), 0)); } return p; };
    const grene = []; grene.push(gren(x0 + 230, rnd(270, 330), rnd(800, 1300), 1)); return {grene, t:performance.now()};
  }
  function tegnLyn(now){
    const a = now - lyn.t; if (a > 420){ lyn = null; return; }
    const f0 = (1 - a / 420) * (Math.floor(a / 60) % 2 ? .35 : 1);
    c.save(); c.globalCompositeOperation = 'lighter'; c.globalAlpha = f0 * .3; for (const g of lyn.grene) for (let i = 0; i < g.length; i += 4) c.drawImage(hvid, g[i][0] - 120, g[i][1] - 90, 240, 180); c.restore();
    c.save(); c.globalAlpha = f0; c.lineJoin = 'round';
    for (const [w, f] of [[9, 'rgba(150,190,255,.25)'], [2.5, '#eef4ff']]){ c.lineWidth = w; c.strokeStyle = f; for (const g of lyn.grene){ c.beginPath(); g.forEach((p, i) => i ? c.lineTo(p[0], p[1]) : c.moveTo(p[0], p[1])); c.stroke(); } }
    c.restore();
  }
  function partikler(dt){
    for (const p of P){ p.l -= dt; p.x += p.vx * dt; p.y += p.vy * dt; p.s += p.g * dt; } P = P.filter(p => p.l > 0);
    for (const p of P){ const a = p.l / p.m; c.globalCompositeOperation = p.r ? 'source-over' : 'lighter'; c.globalAlpha = p.r ? a * .22 : a * .75; c.drawImage(p.r ? roeg : ild, p.x - p.s, p.y - p.s * .7, p.s * 2, p.s * 1.4); }
    c.globalCompositeOperation = 'source-over'; c.globalAlpha = 1;
  }
  function tekst(L, fra, til, krymp){             // bogstaver mellem fra og til; krymp = afstand hvor de bliver små foran hjulet
    c.fillStyle = OR; c.textBaseline = 'alphabetic'; c.font = font(L.z);
    if (!krymp){ c.save(); c.beginPath(); c.rect(fra, TY - 200, til - fra, 300); c.clip(); c.fillText(L.s, L.x0, TY); c.restore(); return; }
    for (const b of L.b){ const m = b.x + b.w / 2; if (m < fra) continue; const k = Math.min(1, (m - fra) / krymp); if (k < .06) continue;
      c.save(); c.globalAlpha = Math.min(1, k * 1.5); c.translate(m, TY); c.scale(k, k); c.fillText(b.ch, -b.w / 2, 0); c.restore(); }
  }
  function frame(now){
    raf = requestAnimationFrame(frame);
    if (now - tick > 1000){ tick = now; bund(); }
    const rund = RUL + HOLD, INTRO = 2700, SLUT = INTRO + rund * TXT.length;
    if (now - t0 > SLUT + 500){ t0 = now; slaaet = 0; P = []; lyn = null; nextLyn = now + 1e4; }      // forfra med logoet, ligesom videoen
    const t = now - t0, u = t - INTRO, i = Math.min(TXT.length - 1, Math.floor(u / rund)), f = u - i * rund, ud = Math.max(0, Math.min(1, (t - SLUT) / 400));
    const rolig = u > 0 && f > RUL + 900 && !lyn && !P.length && !ud && t < SLUT - 260;
    if (now - last < (rolig ? 250 : 31)) { if (!(rolig && now > nextLyn)) return; }          // højst ca. 30 billeder i sekundet, og næsten intet når alt står stille
    const dt = Math.min(60, now - last); last = now;
    c.setTransform(cv.width / W, 0, 0, cv.height / H, 0, 0); c.clearRect(0, 0, W, H);
    c.translate(Math.sin(now / 41000) * 26, Math.cos(now / 53000) * 18);                      // hele billedet flytter sig langsomt, så intet brænder fast
    c.globalAlpha = 1; const x0 = logo(t);
    if (slaaet < 2 && t > (slaaet ? 1900 : 1680)){ slaaet++; lyn = nytLyn(x0); nextLyn = now + rnd(7000, 14000); }
    if (now > nextLyn && u > 0 && t < SLUT - 600){ lyn = nytLyn(x0); nextLyn = now + rnd(7000, 14000); }
    if (lyn) tegnLyn(now);
    if (u > 0){
      const ny = lines[i % 3], gl = i ? lines[(i - 1) % 3] : null, q = Math.min(1, f / RUL), hx = -R * 3 + (W + R * 9) * q;
      if (f < RUL){
        tekst(ny, -100, Math.max(-100, hx - 40)); if (gl) tekst(gl, hx + 10, W, 380);
        const vy = TY - 44; for (let n = 0; n < 5; n++) P.push({x:hx - R * .7 + rnd(-14, 14), y:vy + rnd(-34, 40), vx:rnd(-.5, .15), vy:rnd(-.09, .03), s:rnd(30, 58), g:-.02, l:rnd(180, 460), m:460});
        if (Math.random() < .6) P.push({r:1, x:hx - R * 1.6, y:vy + rnd(-20, 40), vx:rnd(-.12, .05), vy:rnd(-.1, -.02), s:rnd(40, 70), g:.07, l:rnd(500, 1100), m:1100});
        partikler(dt); c.save(); c.translate(hx, vy); c.rotate(hx / R); c.drawImage(rim, -rim.width / 2, -rim.height / 2); c.restore();
      } else { tekst(ny, -100, W + 100); partikler(dt); }
    }
    if (ud){ c.setTransform(1, 0, 0, 1, 0, 0); c.globalCompositeOperation = 'destination-out'; c.globalAlpha = ud; c.fillRect(0, 0, cv.width, cv.height); c.globalCompositeOperation = 'source-over'; c.globalAlpha = 1; }
  }
  function bund(){
    const d = new Date(), z = n => String(n).padStart(2, '0');
    el.querySelector('.pu').textContent = `${z(d.getHours())}:${z(d.getMinutes())}`;
    el.querySelector('.pd').textContent = `${DAG[d.getDay()]} ${d.getDate()}. ${MD[d.getMonth()]}`;
    el.querySelector('.pb').style.transform = `translate(${Math.sin(Date.now() / 41000) * 20}px,${Math.cos(Date.now() / 53000) * 12}px)`;
  }
  function byg(){
    const st = document.createElement('style');
    st.textContent = `@font-face{font-family:Play;src:url(../fonts/play-latin-700-normal.woff2) format("woff2");font-weight:700}
#pause{position:fixed;inset:0;z-index:60;color:#fff;background-color:#0a0a0a;background-image:radial-gradient(ellipse at 50% 45%,transparent 25%,rgba(0,0,0,.88) 85%),linear-gradient(45deg,#1d1d1d 25%,transparent 25% 75%,#1d1d1d 75%),linear-gradient(45deg,#1d1d1d 25%,#0d0d0d 25% 75%,#1d1d1d 75%);background-size:100% 100%,36px 20px,36px 20px;background-position:0 0,0 0,18px 10px;animation:pin .8s ease}
@keyframes pin{from{opacity:0}}#pause canvas{position:absolute;inset:0;width:100%;height:100%}
#pause .pb{position:absolute;left:4.5vw;right:4.5vw;bottom:5vh;display:flex;align-items:flex-end;gap:3vw;font-family:Play,Outfit,sans-serif;font-weight:700}
#pause .pu{font-size:5vw;line-height:.9}#pause .pd{font-size:1.5vw;color:#bbb;margin-top:.7vw}`;
    document.head.append(st);
    el = document.createElement('div'); el.id = 'pause'; el.innerHTML = '<canvas></canvas><div class="pb"><div><div class="pu"></div><div class="pd"></div></div></div>';
    // Trykket vækker kun skærmen; det rammer ikke knappen nedenunder
    el.addEventListener('click', e => { e.stopPropagation(); stop(); });
    cv = el.querySelector('canvas'); c = cv.getContext('2d');
    ild = plet([[0, 'rgba(255,240,190,1)'], [.25, 'rgba(255,170,50,.85)'], [.6, 'rgba(230,80,10,.35)'], [1, 'rgba(120,20,0,0)']]); roeg = plet([[0, 'rgba(170,165,160,.8)'], [1, 'rgba(90,90,90,0)']]); rim = hjul();
    hvid = plet([[0, 'rgba(255,255,255,.95)'], [.3, 'rgba(205,222,255,.45)'], [1, 'rgba(120,150,255,0)']]);
  }
  async function start(){
    if (el?.isConnected) return; if (!el) byg();
    document.body.append(el); bund();
    try { await document.fonts.load(font(100), 'Dæå'); } catch(e) {}
    if (!el.isConnected) return;
    cv.width = Math.min(1920, innerWidth); cv.height = Math.round(cv.width * innerHeight / innerWidth); lines = TXT.map(linje); P = []; lyn = null;
    t0 = last = performance.now(); nextLyn = t0 + 1e4; slaaet = 0; raf = requestAnimationFrame(frame);
  }
  function stop(){ cancelAnimationFrame(raf); el?.remove(); }
  return {start, stop, get on(){ return !!el?.isConnected; }};
})();
