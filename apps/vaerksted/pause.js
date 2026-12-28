// Pauseskærm til værkstedsskærmen, bygget over Dannies LED-banner:
// kulfiber, motorlogo med lyn og et brændende hjul, der kører teksten frem.
// Styres fra index.html: RSPause.start(() => [[navn, nummerplade, tid], …]) og RSPause.stop()
window.RSPause = (() => {
  const OR = '#F2AA47', W = 1920, H = 1080, R = 92, TY = 690, CX = W / 2;
  const TXT = ['DIT Autoværksted i Silkeborg', 'alle former for reparationer på din bil', 'www.rs-service.nu'];
  const RUL = 1500, HOLD = 5200;                       // ms hjulet ruller, og ms teksten står
  const DAG = ['søndag','mandag','tirsdag','onsdag','torsdag','fredag','lørdag'], MD = ['januar','februar','marts','april','maj','juni','juli','august','september','oktober','november','december'];
  let el, cv, c, raf = 0, t0 = 0, last = 0, status = () => [], P = [], lines = [], rim, ild, roeg, lyn = null, nextLyn = 0, tick = 0;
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
  const pic1 = new Path2D('M10 9h22l4 5h5v4h4v-4M10 9v4H6v6H2M10 9V5h12M41 26v-8M6 19v6h4l4 6h20l7-5'), pic2 = new Path2D('M26 11l-6 9h6l-3 7');
  function logo(t){
    c.save(); c.font = font(150); const tw = c.measureText('Rs - Service').width, iw = 330, x0 = CX - (tw + iw + 50) / 2, k = iw / 48;
    c.save(); c.translate(x0, 230); c.scale(k, k); c.strokeStyle = OR; c.lineJoin = 'round'; c.lineWidth = 3.2; c.setLineDash([140, 140]); c.lineDashOffset = 140 * (1 - Math.min(1, t / 900)); c.stroke(pic1); c.setLineDash([]);
    if (t > 1300 || (t > 900 && Math.floor(t / 70) % 2)){ c.lineWidth = 2.8; c.stroke(pic2); } c.restore();
    c.globalAlpha = Math.max(0, Math.min(1, (t - 700) / 600)); c.fillStyle = OR; c.textBaseline = 'alphabetic'; c.fillText('Rs - Service', x0 + iw + 50, 410); c.restore();
    return x0;
  }
  function nytLyn(x0){
    const gren = (x, y, l, b) => { const p = [[x, y]]; while (l > 0){ const d = rnd(18, 46); x += d; y += rnd(-24, 24); l -= d; p.push([x, y]); if (b && Math.random() < .16) grene.push(gren(x, y, rnd(80, 240), 0)); } return p; };
    const grene = []; grene.push(gren(x0 + 170, rnd(320, 390), rnd(700, 1300), 1)); return {grene, t:performance.now()};
  }
  function tegnLyn(now){
    const a = now - lyn.t; if (a > 420){ lyn = null; return; }
    c.save(); c.globalAlpha = (1 - a / 420) * (Math.floor(a / 60) % 2 ? .35 : 1); c.lineJoin = 'round';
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
    const t = now - t0, rund = RUL + HOLD, u = t - 1600, i = Math.floor(u / rund), f = u - i * rund;
    const rolig = u > 0 && f > RUL + 900 && !lyn && !P.length;
    if (now - last < (rolig ? 250 : 31)) { if (!(rolig && now > nextLyn)) return; }          // højst ca. 30 billeder i sekundet, og næsten intet når alt står stille
    const dt = Math.min(60, now - last); last = now;
    c.setTransform(cv.width / W, 0, 0, cv.height / H, 0, 0); c.clearRect(0, 0, W, H);
    c.translate(Math.sin(now / 41000) * 26, Math.cos(now / 53000) * 18);                      // hele billedet flytter sig langsomt, så intet brænder fast
    const x0 = logo(t);
    if (now > nextLyn && t > 1300){ lyn = nytLyn(x0); nextLyn = now + rnd(7000, 14000); }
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
  }
  function bund(){
    const d = new Date(), z = n => String(n).padStart(2, '0'), e = s => String(s ?? '').replace(/[&<>"]/g, x => '&#' + x.charCodeAt(0) + ';');
    el.querySelector('.pu').textContent = `${z(d.getHours())}:${z(d.getMinutes())}`;
    el.querySelector('.pd').textContent = `${DAG[d.getDay()]} ${d.getDate()}. ${MD[d.getMonth()]}`;
    const s = status().slice(0, 4), h = s.map(x => `<span><i></i><b>${e(x[0])}</b> ${e(x[1])} · ${e(x[2])}</span>`).join('');
    const p = el.querySelector('.ps'); if (p.innerHTML !== h) p.innerHTML = h;
    el.querySelector('.pb').style.transform = `translate(${Math.sin(Date.now() / 41000) * 20}px,${Math.cos(Date.now() / 53000) * 12}px)`;
  }
  function byg(){
    const st = document.createElement('style');
    st.textContent = `@font-face{font-family:Play;src:url(../fonts/play-latin-700-normal.woff2) format("woff2");font-weight:700}
#pause{position:fixed;inset:0;z-index:60;color:#fff;background-color:#0a0a0a;background-image:radial-gradient(ellipse at 50% 45%,transparent 25%,rgba(0,0,0,.88) 85%),linear-gradient(45deg,#1d1d1d 25%,transparent 25% 75%,#1d1d1d 75%),linear-gradient(45deg,#1d1d1d 25%,#0d0d0d 25% 75%,#1d1d1d 75%);background-size:100% 100%,36px 20px,36px 20px;background-position:0 0,0 0,18px 10px;animation:pin .8s ease}
@keyframes pin{from{opacity:0}}#pause canvas{position:absolute;inset:0;width:100%;height:100%}
#pause .pb{position:absolute;left:4.5vw;right:4.5vw;bottom:5vh;display:flex;align-items:flex-end;gap:3vw;font-family:Play,Outfit,sans-serif;font-weight:700}
#pause .pu{font-size:5vw;line-height:.9}#pause .pd{font-size:1.5vw;color:#bbb;margin-top:.7vw}
#pause .ps{margin-left:auto;display:grid;gap:.5vw;font-size:1.45vw;color:#ddd;justify-items:end}#pause .ps b{color:${OR}}
#pause .ps i{display:inline-block;width:.8vw;height:.8vw;border-radius:50%;background:#e74c3c;margin-right:.7vw}`;
    document.head.append(st);
    el = document.createElement('div'); el.id = 'pause'; el.innerHTML = '<canvas></canvas><div class="pb"><div><div class="pu"></div><div class="pd"></div></div><div class="ps"></div></div>';
    // Trykket vækker kun skærmen; det rammer ikke knappen nedenunder
    el.addEventListener('click', e => { e.stopPropagation(); stop(); });
    cv = el.querySelector('canvas'); c = cv.getContext('2d');
    ild = plet([[0, 'rgba(255,240,190,1)'], [.25, 'rgba(255,170,50,.85)'], [.6, 'rgba(230,80,10,.35)'], [1, 'rgba(120,20,0,0)']]); roeg = plet([[0, 'rgba(170,165,160,.8)'], [1, 'rgba(90,90,90,0)']]); rim = hjul();
  }
  async function start(fn){
    if (el?.isConnected) return; status = fn || status; if (!el) byg();
    document.body.append(el); bund();
    try { await document.fonts.load(font(100), 'Dæå'); } catch(e) {}
    if (!el.isConnected) return;
    cv.width = Math.min(1920, innerWidth); cv.height = Math.round(cv.width * innerHeight / innerWidth); lines = TXT.map(linje); P = []; lyn = null;
    t0 = last = performance.now(); nextLyn = t0 + 1000; raf = requestAnimationFrame(frame);
  }
  function stop(){ cancelAnimationFrame(raf); el?.remove(); }
  return {start, stop, get on(){ return !!el?.isConnected; }};
})();
