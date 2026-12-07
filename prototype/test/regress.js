// Behavior checks for prototype/draw.html.
//
// This is the body of an async function. It expects two names in scope:
//   browser  a Puppeteer-style handle with getPage(name)
//   PROTO    the absolute path of draw.html
// It drives the page with real mouse and key events and returns one
// PASS or FAIL line per case. The Swift port reproduces these cases in
// SynthonCoreTests.
const p = await browser.getPage("main");
await p.setViewport({width: 760, height: 620});
await p.goto("file://" + PROTO);
const errs = []; p.on('pageerror', e => errs.push(String(e)));
const box = await p.evaluate(() => { const r = document.getElementById('cv').getBoundingClientRect(); return {x:r.left,y:r.top}; });
const raw = () => p.evaluate(() => window.__proto.state());
const move = async (x,y,steps=1) => p.mouse.move(box.x+x, box.y+y, {steps});
const click = async (x,y) => { await move(x,y); await p.mouse.down(); await p.mouse.up(); };
const keys = async (list) => { for (const k of list) { if (k === ' ') await p.keyboard.press('Space'); else if (k.length === 1) await p.keyboard.type(k); else await p.keyboard.press(k); } };
const undo = async () => { await p.keyboard.down('Meta'); await p.keyboard.press('z'); await p.keyboard.up('Meta'); };
const clear = async () => { await p.click('#clear'); };
const ang = (a,b) => Math.round(Math.atan2(b.y-a.y,b.x-a.x)*180/Math.PI);
const lab = s => s.atoms.filter(a=>a.label!=='C').map(a=>a.label+':'+a.deg).sort().join(' ');
const shift = async (k) => { await p.keyboard.down('Shift'); await p.keyboard.press(k); await p.keyboard.up('Shift'); };
const nbs = (s, id) => s.bonds.filter(b=>b.a===id||b.b===id).map(b=>b.a===id?b.b:b.a);
const shape = s => s.atoms.map(a => a.label + a.x + ',' + a.y).sort().join(' ');
const placeBond = async (x=200, y=200) => {
  await clear(); await move(x,y); await keys(['1']); await click(x,y); s = await raw(); return s.atoms[0];
};
const fresh = async (x=200, y=200) => {
  const g0 = await placeBond(x,y); await click(g0.x,g0.y); s = await raw(); return { g0, gf: s.caret };
};
const reachFrom = async (startId) => {
  const seen = new Set([startId]), queue = [startId];
  while (queue.length) {
    const id = queue.pop();
    const st = await raw(), a = st.atoms.find(q => q.id === id);
    if (!a) continue;
    for (const code of ['ArrowLeft','ArrowRight','ArrowUp','ArrowDown']) {
      await click(a.x,a.y); await p.keyboard.press(code);
      const t = (await raw()).caret;
      if (t != null && !seen.has(t)) { seen.add(t); queue.push(t); }
    }
  }
  return seen.size;
};
// A page error thrown since the previous case fails this case.
const res = []; let errSeen = 0;
const ok = (name, cond, got) => {
  const thrown = errs.slice(errSeen); errSeen = errs.length;
  const pass = cond && !thrown.length;
  res.push((pass ? 'PASS ' : 'FAIL ') + name + (pass ? '' : ' got ' + JSON.stringify(thrown.length ? { got, thrown } : got)));
};
const inked = () => p.evaluate(() => { const c = document.getElementById('cv'), d = c.getContext('2d').getImageData(0,0,c.width,c.height).data; let n = 0; for (let i=3;i<d.length;i+=4) if (d[i]) n++; return n; });
let s;
try {
// A0 placement setting
await clear();
await click(200,200); s = await raw();
ok('default click places one single bond', s.atoms.length===2 && s.bonds.length===1 && s.bonds[0].order===1 && Math.round(s.bonds[0].len)===34, [s.atoms.length,s.bonds.length,s.bonds.map(b=>b.order)]);
ok('default bond points 30 degrees above horizontal', ang(s.atoms[0],s.atoms[1])===-30 && Math.abs(s.atoms[0].x-200)<1 && Math.abs(s.atoms[0].y-200)<1, [s.atoms[0],s.atoms[1]]);
await clear(); await move(200,200); await keys(['2']); await click(200,200); s = await raw();
ok('2 then click places a double bond', s.atoms.length===2 && s.bonds.length===1 && s.bonds[0].order===2, s.bonds.map(b=>b.order));
await clear(); await move(200,200); await keys(['6']); await click(200,200); s = await raw();
ok('6 once places cyclohexane', s.atoms.length===6 && s.rings.join()==='6' && s.bonds.every(b=>b.order===1), [s.atoms.length,s.rings,s.bonds.map(b=>b.order)]);
await clear(); await move(200,200); await keys(['1','6','6']); await click(200,200); s = await raw();
ok('6 twice places benzene', s.atoms.length===6 && s.rings.join()==='6' && s.bonds.filter(b=>b.order===2).length===3, [s.atoms.length,s.rings,s.bonds.map(b=>b.order)]);
{ const n0 = s.atoms.length, b0 = s.bonds[0];
  const e0 = s.atoms.find(a=>a.id===b0.a), e1 = s.atoms.find(a=>a.id===b0.b);
  const cx = s.atoms.reduce((t,a)=>t+a.x,0)/s.atoms.length, cy = s.atoms.reduce((t,a)=>t+a.y,0)/s.atoms.length;
  const mx = (e0.x+e1.x)/2, my = (e0.y+e1.y)/2, len = Math.hypot(e1.x-e0.x,e1.y-e0.y);
  let nx = -(e1.y-e0.y)/len, ny = (e1.x-e0.x)/len;
  if ((mx-cx)*nx+(my-cy)*ny < 0) { nx = -nx; ny = -ny; }
  const px = mx+nx*14, py = my+ny*14;
  await keys(['1']); await move(px,py); s = await raw();
  ok('bond setting shows no preview beside a bond', s.hover==='none', s.hover);
  await click(px,py); s = await raw();
  ok('bond setting click beside a bond does nothing', s.atoms.length===n0, s.atoms.length);
}
await clear(); await move(200,200); await keys(['1','6']); await click(200,200); s = await raw(); const hoverIn = s.hover;
await click(200,200); s = await raw(); const on = s.bonds.map(b=>b.order).join();
await click(200,200); s = await raw();
ok('click inside a ring toggles the alternating double bonds', hoverIn==='ring' && on==='1,2,1,2,1,2' && s.bonds.every(b=>b.order===1) && s.atoms.length===6, [hoverIn,on,s.bonds.map(b=>b.order)]);
await keys(['1']);
// A place
await clear(); await move(150,200); await keys(['6','6']); await click(150,200); s = await raw(); ok('click places benzene', s.atoms.length===6 && s.rings.join()==='6' && s.bonds.filter(b=>b.order===2).length===3, s.rings);
const maxx = Math.max(...s.atoms.map(a=>a.x));
await move(maxx+18,200); await keys(['5']); await p.mouse.down(); await p.mouse.up(); s = await raw();
ok('5 then click fuses a five-ring', s.atoms.length===9 && s.rings.join()==='6,5', s.rings);
const five = s.atoms.slice(6), low = five.reduce((a,b)=>a.y>b.y?a:b);
await move(low.x,low.y); await keys(['n','Enter']); s = await raw(); ok('n replaces the atom', lab(s)==='N:2' && s.atoms.length===9, lab(s));
const top6 = s.atoms.slice(0,6).reduce((a,b)=>a.y<b.y?a:b);
// B pull then type replaces the tip
await move(top6.x,top6.y); await p.mouse.down(); await move(top6.x,top6.y-26,6); await p.mouse.up(); await keys(['o','m','e','Enter']); s = await raw();
ok('pull then type replaces the tip', lab(s)==='N:2 OMe:1' && s.atoms.length===10, lab(s));
await move(330,330); await p.mouse.down(); await move(330+30*5.2,332,40); await p.mouse.up(); s = await raw();
ok('drag lays a zigzag chain', s.atoms.length===16 && [...new Set(s.bonds.map(b=>b.len))].join()==='34', s.atoms.length);
const chain = s.atoms.slice(10).sort((a,b)=>a.x-b.x);
// C typing grammar
const mid = chain[2];
await click(mid.x,mid.y); await keys(['=','o','Enter']); s = await raw(); ok('=o adds a carbonyl', lab(s).includes('O:1') && s.bonds.filter(b=>b.order===2).length===4, lab(s));
const end = chain[chain.length-1];
await click(end.x,end.y); await keys([' ','#','n','Enter']); s = await raw(); ok('space #n adds C then N triple', s.atoms.length===19 && s.bonds.some(b=>b.order===3), s.atoms.length);
await move(chain[4].x,chain[4].y); await keys(['-','Escape']); s = await raw(); ok('- no longer starts a bond', s.atoms.length===19 && s.typing===null, [s.atoms.length,s.typing]);
await move(chain[4].x,chain[4].y); await keys([' ',' ','o','h','Enter']); s = await raw(); ok('two spaces then oh', s.atoms.length===21 && lab(s).split(' ').filter(x=>x==='O:1').length===2, lab(s));
await click(chain[3].x,chain[3].y); await keys([' ',' ','Backspace','Enter']); s = await raw(); ok('backspace removes one bond', s.atoms.length===22, s.atoms.length);
// D enter only
await click(chain[1].x,chain[1].y); await keys([' ']); await new Promise(r=>setTimeout(r,2600)); s = await raw(); ok('waiting does not commit', s.atoms.length===22 && s.typing!==null, [s.atoms.length,s.typing]);
await keys(['Enter']); s = await raw(); ok('Enter commits', s.atoms.length===23, s.atoms.length);
await keys(['Escape']); await move(chain[1].x,chain[1].y); await keys([' ','o','m','e']); s = await raw(); const onHover = s.typing;
await click(640,80); s = await raw(); ok('click elsewhere drops unconfirmed typing', onHover!==null && !lab(s).includes('OMe:1 OMe:1') && s.typing===null, [onHover,lab(s),s.typing]);
// E erase
await undo(); const before = (await raw()).atoms.length;
await keys(['Escape']); await move(mid.x,mid.y); await p.mouse.down({button:'right'}); await p.mouse.up({button:'right'}); ok('right-click does not erase', (await raw()).atoms.length===before, null);
await move(mid.x,mid.y); await keys(['Delete']); s = await raw(); ok('Delete erases the hovered atom', s.atoms.length<before, s.atoms.length); await undo();
// F mirrored second substituent + arrows
await clear(); await move(200,200); await keys(['6']); await p.mouse.down(); await p.mouse.up(); s = await raw();
const top = s.atoms.reduce((a,b)=>a.y<b.y?a:b);
await move(top.x,top.y); await keys([' ','Comma','Enter']); s = await raw(); const a1 = ang(top, s.atoms[6]);
await click(top.x,top.y); await keys([' ','Enter']); s = await raw(); const a2 = ang(top, s.atoms[7]);
ok('second substituent mirrors the first', a1===-120 && a2===-60, [a1,a2]);
// G duplicate and move
const n0 = s.atoms.length, c0 = s.atoms[2];
await move(c0.x,c0.y); await p.keyboard.down('Alt'); await p.mouse.down(); await move(c0.x+200,c0.y+60,10); await p.mouse.up(); await p.keyboard.up('Alt'); s = await raw();
ok('alt-drag duplicates the molecule', s.atoms.length===2*n0 && s.bonds.length===2*8 && s.rings.join()==='6,6', [s.atoms.length,s.bonds.length]);
const moved0 = s.atoms[n0];
await move(moved0.x,moved0.y); await p.keyboard.down('Meta'); await p.mouse.down(); await move(moved0.x+50,moved0.y+100,10); await p.mouse.up(); await p.keyboard.up('Meta'); s = await raw();
ok('cmd-drag moves the molecule', s.atoms.length===2*n0 && Math.abs(s.atoms[n0].x-moved0.x-50)<=1 && Math.abs(s.atoms[n0].y-moved0.y-100)<=1 && s.atoms[0].x===top.x, [s.atoms[n0].x-moved0.x, s.atoms[n0].y-moved0.y]);
await undo(); await undo(); s = await raw(); ok('undo restores before duplicate', s.atoms.length===n0, s.atoms.length);
// H skeleton by name
await keys(['Escape']); await move(560,400); await keys(['i','n','d','o','l','e']); await p.mouse.down(); await p.mouse.up(); s = await raw();
ok('typed indole places the skeleton', s.atoms.length===n0+9 && lab(s)==='N:2', lab(s));
{ const mean = st => [st.atoms.reduce((t,a)=>t+a.px,0)/st.atoms.length, st.atoms.reduce((t,a)=>t+a.py,0)/st.atoms.length];
  const dragRing = async (mod) => { await clear(); await move(200,200); await keys(['1','6']); await click(200,200);
    await p.keyboard.down(mod); await p.mouse.down(); await move(320,230,24); await p.mouse.up(); await p.keyboard.up(mod); return raw(); };
  s = await dragRing('Alt');
  ok('alt-drag from inside a ring duplicates the ring', s.atoms.length===12 && s.bonds.length===12 && s.rings.join()==='6,6' && s.caret===null, [s.atoms.length,s.bonds.length,s.rings,s.caret]);
  s = await dragRing('Meta'); const [mx,my] = mean(s);
  ok('cmd-drag from inside a ring moves the ring', s.atoms.length===6 && s.bonds.length===6 && Math.abs(mx-320)<1 && Math.abs(my-230)<1 && s.caret===null, [s.atoms.length,s.bonds.length,mx,my,s.caret]); }
// I skeleton on an atom
await clear(); await move(200,200); await keys(['6','6']); await p.mouse.down(); await p.mouse.up(); s = await raw();
{ const tp = s.atoms.reduce((a,b)=>a.y<b.y?a:b);
  await move(tp.x,tp.y); await keys([' ','o','h','Enter']); s = await raw();
  const o = s.atoms[s.atoms.length-1];
  // J skeleton on an atom
  const bt = s.atoms.slice(0,6).reduce((a,b)=>a.y>b.y?a:b), n1 = s.atoms.length;
  await click(bt.x,bt.y); await keys([' ','p','y','Enter']); s = await raw();
  ok('space py attaches pyridine by one bond', s.atoms.length===n1+6 && s.rings.join()==='6,6' && lab(s).includes('N:2') && [...new Set(s.bonds.map(b=>b.len))].join()==='34', [s.atoms.length,s.rings,lab(s)]);
  const nA = s.atoms.find(a=>a.label==='N'); await undo();
  await click(bt.x,bt.y); await keys([' ','p','y','Tab','Enter']); s = await raw(); const nB = s.atoms.find(a=>a.label==='N');
  ok('Tab changes the attachment atom', s.atoms.length===n1+6 && (nA.x!==nB.x || nA.y!==nB.y), [nA,nB]);
  await click(o.x,o.y); await keys(['Delete']); await click(tp.x,tp.y); await keys([' ','Enter']); s = await raw(); const me = s.atoms[s.atoms.length-1], n2 = s.atoms.length;
  await click(me.x,me.y); await keys(['i','n','d','o','l','e','Enter']); s = await raw();
  ok('a name alone turns the atom into a skeleton atom', s.atoms.length===n2+8 && s.rings.slice().sort().join()==='5,6,6,6', [s.atoms.length,s.rings]);
}
// K adjust a drawn bond
await clear(); await move(200,300); await p.mouse.down(); await move(200+30*5.2,302,40); await p.mouse.up(); s = await raw();
{ const byId = st => new Map(st.atoms.map(a=>[a.id,a])), ids = s.atoms.slice().sort((a,b)=>a.x-b.x).map(a=>a.id);
  const P = (st,i) => byId(st).get(ids[i]), D = (a,b) => Math.hypot(a.px-b.px,a.py-b.py), AN = (a,b) => Math.atan2(b.py-a.py,b.px-a.px)*180/Math.PI;
  const same = (s1,s2,i) => Math.abs(P(s1,i).px-P(s2,i).px)<0.01 && Math.abs(P(s1,i).py-P(s2,i).py)<0.01;
  const near = (v,w,tol) => Math.abs(((v-w+540)%360)-180) <= tol;
  const grabAt = (st,i,j) => [P(st,i).px+(P(st,j).px-P(st,i).px)*0.62, P(st,i).py+(P(st,j).py-P(st,i).py)*0.62];
  const dragBond = async (st,i,j,dx,dy) => { const [x,y] = grabAt(st,i,j); await move(x,y); await p.mouse.down(); await move(x+dx,y+dy,10); await p.mouse.up(); };
  const s0 = s; ok('chain for adjusting', ids.length===6, ids.length);
  await dragBond(s0,4,5,6,-22); let s1 = await raw();
  ok('dragging an end bond moves only the end atom', !same(s0,s1,5) && [0,1,2,3,4].every(i=>same(s0,s1,i)), [P(s1,5).px,P(s1,5).py]);
  await undo();
  await dragBond(s0,2,3,4,-26); s1 = await raw();
  ok('rigid: atoms beyond move, the rest stay', [3,4,5].every(i=>!same(s0,s1,i)) && [0,1,2].every(i=>same(s0,s1,i)), null);
  ok('rigid: lengths beyond are kept', Math.abs(D(P(s1,3),P(s1,4))-34)<0.01 && Math.abs(D(P(s1,4),P(s1,5))-34)<0.01, [D(P(s1,3),P(s1,4)),D(P(s1,4),P(s1,5))]);
  ok('rigid: the angle at the moved atom is kept', near(AN(P(s1,3),P(s1,4))-AN(P(s1,2),P(s1,3)), AN(P(s0,3),P(s0,4))-AN(P(s0,2),P(s0,3)), 0.01), null);
  await undo();
  await p.keyboard.down('Shift'); await dragBond(s0,2,3,4,-26); await p.keyboard.up('Shift'); s1 = await raw();
  ok('shift-drag: bonds beyond keep their direction and length', near(AN(P(s1,3),P(s1,4)), AN(P(s0,3),P(s0,4)), 0.01) && Math.abs(D(P(s1,4),P(s1,5))-34)<0.01 && !same(s0,s1,5) && same(s0,s1,2), null);
  await undo();
  { const [x,y] = grabAt(s0,2,3); await move(x,y); await p.keyboard.down('Alt'); for (let i=0;i<4;i++) await p.keyboard.press('Period'); await p.keyboard.up('Alt'); }
  s1 = await raw(); ok('option . on a downward bond keeps the direction beyond',
    near(AN(P(s1,2),P(s1,3)), AN(P(s0,2),P(s0,3))-4, 0.01)
      && near(AN(P(s1,3),P(s1,4)), AN(P(s0,3),P(s0,4)), 0.01)
      && P(s1,3).px > P(s0,3).px,
    [AN(P(s1,2),P(s1,3))-AN(P(s0,2),P(s0,3)), P(s1,3).px-P(s0,3).px]);
  await undo();
  { const [x,y] = grabAt(s0,2,3); await move(x+1,y); await move(x,y); for (let i=0;i<5;i++) await p.keyboard.press('Period'); }
  s1 = await raw(); ok('period turns a downward bond counterclockwise',
    near(AN(P(s1,2),P(s1,3)), AN(P(s0,2),P(s0,3))-5, 0.01)
      && P(s1,3).px > P(s0,3).px,
    [AN(P(s1,2),P(s1,3))-AN(P(s0,2),P(s0,3)), P(s1,3).px-P(s0,3).px]);
  await p.keyboard.down('Shift'); for (let i=0;i<3;i++) await p.keyboard.press('Period'); await p.keyboard.up('Shift');
  s1 = await raw(); ok('shift period changes the length one point per press', Math.abs(D(P(s1,2),P(s1,3))-37)<0.01 && Math.abs(D(P(s1,3),P(s1,4))-34)<0.01, D(P(s1,2),P(s1,3)));
  await undo(); s1 = await raw(); ok('one undo restores all key nudges', [0,1,2,3,4,5].every(i=>same(s0,s1,i)), null);
  { const [x,y] = grabAt(s0,1,2); await move(x+1,y); await move(x,y); for (let i=0;i<5;i++) await p.keyboard.press('Period'); }
  s1 = await raw(); ok('period turns an upward bond clockwise',
    near(AN(P(s1,1),P(s1,2)), AN(P(s0,1),P(s0,2))+5, 0.01)
      && P(s1,2).px > P(s0,2).px,
    [AN(P(s1,1),P(s1,2))-AN(P(s0,1),P(s0,2)), P(s1,2).px-P(s0,2).px]);
  await undo();
  { const [x,y] = grabAt(s0,2,3); await move(x+1,y); await move(x,y);
    const startA = AN(P(s0,2),P(s0,3)), dirs = [];
    for (let step=0; step<4; step++) {
      for (let i=0;i<10;i++) await p.keyboard.press('Period');
      const st = await raw(); dirs.push(AN(P(st,2),P(st,3)));
    }
    ok('crossing horizontal in one nudge run stays monotonic',
      dirs.every((v,i)=>near(v, startA-(i+1)*10, 0.01)), [startA, ...dirs]); }
  await undo();
  { const [x,y] = grabAt(s0,4,5), a = AN(P(s0,4),P(s0,5))*Math.PI/180, nx = -Math.sin(a), ny = Math.cos(a);
    await move(x,y); await p.mouse.down(); await move(x+nx*13,y+ny*13,8); let mid = await raw(); await move(x+nx*2.2,y+ny*2.2,6); const held = await raw(); await p.mouse.up(); s1 = await raw();
    ok('a drag off the standard angle is not locked', mid.tune && mid.tune.onAngle===false, mid.tune);
    ok('near the standard angle and length the bond locks and reports it', held.tune && held.tune.onAngle && held.tune.onLen && same(s0,s1,5), held.tune);
    ok('the readout gives the bond angle at the pivot', Math.abs(held.tune.bondAngle-120)<0.01, held.tune); }
  await click(520,150); s = await raw(); const ring = s.atoms.slice(-6), r0 = ring[0], r1 = ring[1];
  await move((r0.px+r1.px)/2,(r0.py+r1.py)/2); await p.mouse.down(); await move((r0.px+r1.px)/2+15,(r0.py+r1.py)/2-15,8); await p.mouse.up(); s1 = await raw();
  ok('a ring bond does not move', s1.atoms.slice(-6).every((a,i)=>Math.abs(a.px-ring[i].px)<0.01 && Math.abs(a.py-ring[i].py)<0.01) && s1.atoms.length===s.atoms.length, null);
}
// L make room for a second substituent
await clear(); await move(200,200); await keys(['3','6']); await click(200,200); s = await raw();
{ const top2 = s.atoms.reduce((a,b)=>a.y<b.y?a:b);
  await move(top2.x,top2.y); await keys([' ','Enter']); s = await raw();
  const first2 = s.atoms[s.atoms.length-1], before2 = ang(top2,first2);
  ok('first substituent sits on the outward axis', before2===-90, before2);
  await click(top2.x,top2.y); await keys([' ']); s = await raw();
  ok('second Space preview makes room', s.room && Math.round(s.room.angle)===-120 && Math.round(s.room.newAngle)===-60, s.room);
  await keys(['Enter']); s = await raw();
  const firstMoved = s.atoms.find(a=>a.id===first2.id), second2 = s.atoms[s.atoms.length-1];
  ok('second Space on a ring atom gives outward-30 and outward+30', ang(top2,firstMoved)===-120 && ang(top2,second2)===-60, [ang(top2,firstMoved),ang(top2,second2)]);
  ok('the first substituent moves to make room', Math.hypot(firstMoved.x-first2.x,firstMoved.y-first2.y)>1, [first2,firstMoved]);
  await undo(); s = await raw();
  const restored = s.atoms.find(a=>a.id===first2.id);
  ok('one undo removes the new bond and restores the first', s.atoms.length===7 && !s.atoms.some(a=>a.id===second2.id) && ang(top2,restored)===-90, [s.atoms.length,ang(top2,restored)]);
  await move(top2.x,top2.y); await keys([' ']); s = await raw();
  await keys(['Period']); s = await raw();
  ok('turning the new bond with . restores the first', s.room===null, s.room);
  await keys(['Enter']); s = await raw();
  const firstAfter = s.atoms.find(a=>a.id===first2.id), turned = s.atoms[s.atoms.length-1];
  ok('turned bond leaves the first on the outward axis', ang(top2,firstAfter)===-90 && ang(top2,turned)!==-120 && ang(top2,turned)!==-60, [ang(top2,firstAfter),ang(top2,turned)]);
}
// M off-axis first substituent keeps the mirror rule
await clear(); await move(200,200); await keys(['3','6']); await click(200,200); s = await raw();
{ const top3 = s.atoms.reduce((a,b)=>a.y<b.y?a:b);
  await move(top3.x,top3.y); await keys([' ','Comma','Enter']); s = await raw();
  const first3 = s.atoms[s.atoms.length-1], a3 = ang(top3,first3);
  await click(top3.x,top3.y); await keys([' ']); s = await raw();
  ok('off-axis first substituent makes no room', s.room===null, s.room);
  await keys(['Enter']); s = await raw();
  const second3 = s.atoms[s.atoms.length-1], kept3 = s.atoms.find(a=>a.id===first3.id);
  ok('off-axis first substituent still mirrors with nothing moved', a3===-120 && ang(top3,second3)===-60 && kept3.x===first3.x && kept3.y===first3.y, [a3,ang(top3,second3),kept3,first3]);
}
// N downward sprout turn follows the screen direction
await clear(); await move(200,200); await keys(['6']); await click(200,200); s = await raw();
{ const bottom = s.atoms.reduce((a,b)=>a.y>b.y?a:b);
  await move(bottom.x,bottom.y); await keys([' ','Period','Enter']); s = await raw();
  const added = s.atoms[s.atoms.length-1];
  ok('downward Space then . moves the sprout rightward', ang(bottom, added)===60 && added.x>bottom.x, [ang(bottom,added), bottom, added]); }
// P downward two-Space chain turns visually left
{ const arc = [];
  for (let turns=0; turns<3; turns++) {
    await clear(); await move(200,200); await keys(['6']); await click(200,200); s = await raw();
    const b2 = s.atoms.reduce((a,b)=>a.y>b.y?a:b);
    await move(b2.x,b2.y); await keys([' ',' ']);
    for (let i=0;i<turns;i++) await p.keyboard.press('Comma');
    await keys(['Enter']); s = await raw();
    arc.push(ang(s.atoms[s.atoms.length-2], s.atoms[s.atoms.length-1]));
  }
  ok('downward two-Space chain turns left through 30, 90, and 150', arc.join()==='30,90,150', arc); }

// ---- Caret and typed-tree cases (SPEC sections 1 to 3)
{
await clear(); await move(200,200); await keys(['1']); await click(200,200); s = await raw(); const c0 = s.atoms[0], d0 = s.atoms[1];
await click(c0.x,c0.y); s = await raw();
ok('click focus: a click on an atom places the focus and starts no pen', s.caret===c0.id && s.pen===null && s.atoms.length===2, [s.caret,s.pen,s.atoms.length]);
await move(d0.x,d0.y); s = await raw(); const stays = s.caret;
await keys([' ','o','m','e','Enter']); s = await raw();
{ const ome = s.atoms.find(q=>q.label==='OMe'), on = s.bonds.find(q=>q.a===ome.id||q.b===ome.id);
  ok('click focus: typing goes to the focus even while the pointer is over another atom', stays===c0.id && (on.a===c0.id||on.b===c0.id), [stays,on]); }
await click(d0.x,d0.y); s = await raw();
ok('click focus: a click on another atom moves the focus there', s.caret===d0.id, s.caret);
await move(d0.x,d0.y); await p.mouse.down(); await move(d0.x+60,d0.y+40,12); await p.mouse.up(); s = await raw();
ok('click focus: a drag from an atom still pulls a chain', s.atoms.length>=4 && s.pen===null, [s.atoms.length,s.pen]);
await keys(['Escape']); s = await raw();
ok('click focus: Esc removes the focus', s.caret===null, s.caret);

{ const { g0 } = await fresh(); const at = await raw(); await click(g0.x,g0.y); s = await raw();
  await move(g0.x+130,g0.y+110,4); s = await raw();
  ok('pointer movement never removes the caret', s.caret===g0.id, [at.caret,s.caret]); }

{ const g0 = await placeBond(); s = await raw(); const g1 = s.atoms[1];
  await click(g1.x,g1.y); await keys(['o','Enter']); s = await raw(); const o = s.atoms.find(a=>a.label==='O');
  await click(g0.x,g0.y); s = await raw(); await keys(['Delete']); s = await raw();
  ok('Delete with nothing typed erases the caret atom and moves the caret to a neighbor', s.atoms.length===1 && s.atoms[0].id===o.id && s.caret===o.id, [s.atoms.length,s.caret,o.id]); }

{ const g0 = await placeBond(); s = await raw(); const g1 = s.atoms[1];
  await click(g0.x,g0.y); s = await raw();
  await move(g1.x,g1.y); await p.mouse.down(); await move(g1.x,g1.y-40,8); await p.mouse.up(); s = await raw();
  const tip = s.atoms[s.atoms.length-1];
  await keys(['o','Enter']); s = await raw();
  ok('a drag moves the caret to the pulled tip and typing stays there', s.caret===tip.id && s.atoms.find(a=>a.id===tip.id).label==='O' && s.atoms.find(a=>a.id===tip.id).deg===1, [s.caret,tip.id,s.atoms.find(a=>a.id===tip.id)]); }

{ await clear(); await move(200,200); await keys(['1']); await p.mouse.down(); await move(240,218,8); s = await raw();
  const first = s.overlay;
  await move(320,230,16); s = await raw(); const longer = s.overlay;
  await p.mouse.up();
  const has = (ms, t) => ms.some(m => m.type === t);
  const carbon = longer.find(m => m.type === 'carbon');
  ok('drag shows the live rail preview and carbon count', first.filter(m=>m.type==='candidate').length>0 && has(first,'guide') && has(first,'tip') && longer.filter(m=>m.type==='candidate').length>0 && has(longer,'guide') && has(longer,'tip') && carbon && carbon.text==='C5', [first,longer]); }

{ await clear(); await move(200,200); await keys(['1']); await click(200,200);
  await p.mouse.down(); await move(260,230,8);
  await p.keyboard.press('Delete'); s = await raw(); const afterOne = s;
  await p.keyboard.press('Delete'); s = await raw();
  await p.mouse.up();
  ok('Delete cancels a held drag without erasing the molecule', afterOne.pen===null && afterOne.atoms.length===2 && s.atoms.length===2 && s.bonds.length===1, [afterOne.pen,afterOne.atoms.length,s.atoms.length,s.bonds.length]); }

{ const g0 = await placeBond(); s = await raw(); const g1 = s.atoms[1];
  await click(g0.x,g0.y); s = await raw();
  await move(g1.x,g1.y); await p.mouse.down(); await move(g1.x,g1.y-40,8); await p.mouse.up(); s = await raw();
  const tip = s.atoms[s.atoms.length-1];
  await move(tip.x+80,tip.y+80); s = await raw();
  const rings = s.overlay.filter(m => m.type === 'ring');
  ok('a committed drag leaves one caret on the tip and no rail', s.caret===tip.id && rings.length===1 && Math.abs(rings[0].x-tip.px)<0.5 && Math.abs(rings[0].y-tip.py)<0.5 && s.rail===null && s.pen===null, [s.caret,tip.id,rings,s.rail,s.pen]); }

{ const g0 = await placeBond(); s = await raw(); const g1 = s.atoms[1];
  await click(g0.x,g0.y); s = await raw();
  await move(g1.x,g1.y); await p.mouse.down(); await move(g1.x,g1.y-40,8); await p.mouse.up(); s = await raw();
  const tip = s.atoms[s.atoms.length-1];
  await keys(['Escape']); s = await raw();
  await move(tip.x+30,tip.y); await keys(['o','Enter']); s = await raw();
  ok('a typing fallback near the last drag tip is gone', s.caret===null && s.atoms.find(a=>a.id===tip.id).label==='C', [s.caret,s.typed,s.atoms.find(a=>a.id===tip.id)]); }

{ await clear(); await move(200,200); await keys(['1']); await click(200,200); await click(200,268); await click(200,200); s = await raw();
  const other = s.atoms.find(a => Math.round(a.x)===200 && Math.round(a.y)===268);
  const ringAt = async (x,y) => { for (let i=0;i<12;i++) { s = await raw(); const r = s.overlay.find(m => m.type==='ring'); if (r && Math.abs(r.x-x)<0.5 && Math.abs(r.y-y)<0.5) return true; await keys(['Comma']); } return false; };
  await keys([' ']); const firstOk = await ringAt(200,234);
  await keys([' ']); const secondOk = await ringAt(200,268);
  await keys(['Enter']); s = await raw(); const newCaret = s.caret;
  await keys(['o','Enter']); s = await raw();
  const freshAtom = s.atoms.find(a => a.id===newCaret), otherAtom = s.atoms.find(a => a.id===other.id);
  ok('Return rests the caret on the new run atom, not a coincident atom', firstOk && secondOk && other && newCaret!=null && newCaret!==other.id && freshAtom.label==='O' && otherAtom.label==='C', [firstOk,secondOk,other&&other.id,newCaret,freshAtom,otherAtom]); }

{ const g0 = await placeBond(); s = await raw(); const a1 = s.atoms[1];
  await click(a1.x,a1.y); await keys([' ','Enter']); s = await raw(); const a2 = s.atoms[s.atoms.length-1];
  await keys([' ','Enter']); s = await raw();
  await click(g0.x,g0.y); s = await raw(); const n0 = s.atoms.length, nb0 = s.bonds.length;
  await move((a1.x+a2.x)/2,(a1.y+a2.y)/2); await keys(['Delete']); s = await raw();
  ok('Delete over a bond erases the bond even with a caret', s.bonds.length===nb0-1 && s.atoms.length===n0 && s.caret===g0.id, [s.bonds.length,nb0,s.atoms.length,n0,s.caret]); }

{ const g0 = await placeBond(); s = await raw();
  await click(g0.x,g0.y); await keys([' ','o','Enter']); s = await raw(); const o = s.atoms.find(a=>a.label==='O');
  await click(g0.x,g0.y); await keys(['Delete']); s = await raw();
  ok('Delete on the caret atom skips a pruned neighbor and lands on a survivor', s.atoms.length===1 && s.atoms[0].id===o.id && s.caret===o.id, [s.atoms.length,s.caret,o.id]); }

{ await clear(); await move(300,240); await keys(['6']); await click(300,240); s = await raw();
  const right = s.atoms.slice().sort((u,v)=>v.px-u.px || u.id-v.id)[0], nb = nbs(s,right.id);
  const first = s.atoms.find(a=>a.id===nb[0]);
  await click(right.x,right.y); await keys(['Delete']); s = await raw();
  ok('Delete on the caret atom moves the caret to the first surviving neighbor in document order', nb.length===2 && s.caret===nb[0] && first.x===300 && first.y===206 && s.atoms.some(a=>a.id===nb[1]), [right,nb,first,s.caret]);
  await keys(['1']); }

{ const g0 = await placeBond(); s = await raw();
  await move(g0.x,g0.y); await keys([' ','o']); await move(g0.x,g0.y+17); await keys(['Enter']); s = await raw();
  const o = s.atoms.find(a=>a.label==='O'), nb0 = s.bonds.length, hv = s.hover;
  await keys(['Delete']); s = await raw();
  ok('Delete right after Return erases the new bond under the pointer', hv==='bond' && s.bonds.length===nb0-1 && s.atoms.some(a=>a.id===o.id && a.label==='O'), [hv,s.bonds.length,nb0,s.atoms.map(a=>a.label)]); }

{ const g0 = await placeBond(); s = await raw(); const g1 = s.atoms[1];
  await move(g0.x,g0.y); await keys([' ','Enter']);
  await click(g1.x,g1.y); s = await raw(); const c0 = s.caret;
  await move((g0.px+g1.px)/2,(g0.py+g1.py)/2); await keys(['Delete']); s = await raw();
  ok('a bond Delete that prunes the caret atom moves the caret to the surviving neighbor', c0===g1.id && !s.atoms.some(a=>a.id===g1.id) && s.caret===g0.id, [c0,g1.id,s.caret,g0.id,s.atoms.length]); }

{ await clear(); await move(200,200); await keys(['6']); await click(200,200); await click(200,166); s = await raw(); const c0 = s.caret, n0 = s.atoms.length;
  await move(200,200); s = await raw(); const hv0 = s.hover;
  await keys(['Delete']); s = await raw(); const ink = await inked();
  ok('Delete on the caret atom of the hovered ring paints at once and drops the ring as hover target', c0!=null && hv0==='ring' && s.atoms.length===n0-1 && s.rings.length===0 && s.hover!=='ring' && ink>0, [c0,hv0,s.atoms.length,s.rings,s.hover,ink]);
  await keys(['1']); }

{ const g0 = await placeBond(); s = await raw(); const g1 = s.atoms[1];
  await move((g0.px+g1.px)/2,(g0.py+g1.py)/2); await p.mouse.down(); await keys(['Delete']); await p.mouse.up(); s = await raw();
  ok('Delete during a press on a bond erases it and the release changes nothing', s.atoms.length===0 && s.bonds.length===0, [s.atoms.length,s.bonds.length]); }

{ const g0 = await placeBond(); s = await raw(); const g1 = s.atoms[1];
  await click(g0.x,g0.y); await keys(['6']);
  const len = Math.hypot(g1.px-g0.px,g1.py-g0.py), nx = -(g1.py-g0.py)/len, ny = (g1.px-g0.px)/len;
  await move((g0.px+g1.px)/2+nx*20,(g0.py+g1.py)/2+ny*20); s = await raw(); const hv = s.hover;
  await p.mouse.down(); await keys(['Delete']); await p.mouse.up(); s = await raw();
  ok('a ring stamp pressed before Delete erased its bond places nothing on release', hv==='stamp:fused' && s.atoms.length===0 && s.bonds.length===0, [hv,s.atoms.length,s.bonds.length]);
  await keys(['1']); }

{ const g0 = await placeBond(); s = await raw(); const g1 = s.atoms[1], before = shape(s);
  const x = (g0.px+g1.px)/2, y = (g0.py+g1.py)/2;
  await move(x,y); await p.mouse.down(); await move(x+12,y+20,6); s = await raw(); const moved = shape(s);
  await keys(['Delete']); await move(x+40,y+30,4); await p.mouse.up(); s = await raw(); const left = s.atoms.length;
  await undo(); s = await raw(); const u1 = shape(s);
  await undo(); s = await raw(); const u2 = shape(s);
  ok('Delete during a bond adjustment ends it, erases the bond, and undo steps back through both', moved!==before && left===0 && u1===moved && u2===before, [before,moved,left,u1,u2]); }

{ const g0 = await placeBond(); s = await raw(); const before = shape(s);
  await move(g0.x,g0.y); await p.keyboard.down('Meta'); await p.mouse.down(); await p.keyboard.up('Meta');
  await move(g0.x+30,g0.y+20,6); s = await raw(); const moved = shape(s);
  await keys(['Delete']); await move(g0.x+60,g0.y+40,4); await p.mouse.up(); s = await raw(); const left = s.atoms.length;
  await undo(); s = await raw(); const u1 = shape(s);
  await undo(); s = await raw(); const u2 = shape(s);
  ok('Delete during a molecule move ends it, erases the atom, and undo steps back through both', moved!==before && left===0 && u1===moved && u2===before, [before,moved,left,u1,u2]); }

{ const g0 = await placeBond();
  await move(g0.x,g0.y); await p.keyboard.down('Meta'); await p.mouse.down(); await p.keyboard.up('Meta');
  await undo(); await move(g0.x+40,g0.y+30,6); await p.mouse.up(); s = await raw();
  ok('undo during a held molecule move takes back the placement and leaves nothing to move', s.atoms.length===0 && s.bonds.length===0, [s.atoms.length,s.bonds.length]); }

{ const g0 = await placeBond(); s = await raw(); const before = shape(s);
  await move(g0.x,g0.y); await p.keyboard.down('Meta'); await p.mouse.down(); await p.keyboard.up('Meta');
  await move(g0.x+30,g0.y+20,6); s = await raw(); const moved = shape(s);
  await undo(); s = await raw(); const back = shape(s); await move(g0.x+60,g0.y+40,4); await p.mouse.up(); s = await raw();
  ok('undo during a molecule move takes back the move and nothing before it', moved!==before && back===before && shape(s)===before, [before,moved,back,shape(s)]); }

{ const g0 = await placeBond(); s = await raw(); const g1 = s.atoms[1], before = shape(s);
  const x = (g0.px+g1.px)/2, y = (g0.py+g1.py)/2;
  await move(x,y); await p.mouse.down(); await move(x+12,y+20,6); s = await raw(); const moved = shape(s);
  await keys(['Escape']); s = await raw(); const back = shape(s), ink = await inked(); await p.mouse.up(); s = await raw();
  ok('Escape on a bond adjustment puts the bond back and repaints', moved!==before && back===before && shape(s)===before && ink>0, [before,moved,back,shape(s),ink]); }

{ const g0 = await placeBond(); s = await raw();
  await move(g0.x,g0.y); await p.keyboard.down('Alt'); await p.mouse.down(); await move(g0.x+60,g0.y+50,6); await p.keyboard.up('Alt'); s = await raw(); const copied = s.atoms.length;
  await keys(['Escape']); s = await raw(); const ink = await inked(); await p.mouse.up();
  ok('Escape on a held molecule copy removes the copy and repaints', copied===4 && s.atoms.length===2 && ink>0, [copied,s.atoms.length,ink]); }

{ await clear(); await keys(['1']); await move(200,300); await p.mouse.down(); await move(200+30*5.2,302,30); s = await raw(); const out = s.atoms.length;
  await move(200+30*2.2,302,20); s = await raw(); const back = s.atoms.length; await p.mouse.up(); s = await raw();
  const ink = await inked();
  ok('a drag that backs up over its own atoms keeps only the bonds it ends on', out>back && s.atoms.length===back && s.bonds.length===back-1 && ink>0, [out,back,s.atoms.length,s.bonds.length,ink]); }

{ const g0 = await placeBond(); s = await raw();
  await click(g0.x,g0.y); await keys([' ','Enter']); s = await raw(); const tip = s.caret;
  await undo(); s = await raw(); const dropped = s.caret;
  await click(440,230); s = await raw();
  ok('undo drops the caret when its atom is gone', tip!=null && dropped===null && s.caret===null, [tip,dropped,s.caret]); }

{ await clear(); await move(200,200); await keys(['1']); await click(200,200); s = await raw(); const g0 = s.atoms[0];
  await move(g0.x+1,g0.y); await keys([' ']); s = await raw();
  const start = s.overlay.find(m => m.type==='start'), at = s.atoms.find(a => a.id===g0.id);
  ok('a run started from hover shows the start dot', s.caret===null && start && Math.abs(start.x-at.px)<0.5 && Math.abs(start.y-at.py)<0.5 && s.grow===0, [s.caret,start,at,s.grow]); }

await clear(); await move(400,300); await keys(['b','e','n','z','e','n','e','Enter']); s = await raw();
ok('K: a skeleton placed by Enter gets the focus', s.atoms.length===6 && s.caret!=null && s.caret===s.atoms[0].id, [s.atoms.length,s.caret]);
const f1 = s.caret;
await keys([' ','c','o','o','h','Enter']); s = await raw();
ok('K: typing goes to the focus and the focus stays', lab(s)==='COOH:1' && s.caret===f1, [lab(s),s.caret]);
await keys(['ArrowRight']); s = await raw(); const f2 = s.caret;
ok('K: an arrow key moves the focus to a neighbor', f2!==f1 && s.bonds.some(b=>(b.a===f1&&b.b===f2)||(b.a===f2&&b.b===f1)), [f1,f2]);
await keys([' ','o','a','c','Enter']); s = await raw();
ok('K: aspirin substituents without the mouse', lab(s)==='COOH:1 OAc:1' && s.atoms.length===8, [lab(s),s.atoms.length]);

await clear(); await move(300,300); await keys(['b','e','n','z','e','n','e','Enter']); s = await raw();
await keys([' ','Enter']); s = await raw();
{ const hub0 = s.atoms.find(a=>a.deg===3); await click(hub0.x,hub0.y); }
await keys([' ','Enter']); s = await raw();
{ const hub = s.atoms.find(a=>a.deg===4), leaf = s.atoms.find(a=>a.deg===1);
  const ids = [];
  for (const code of ['ArrowLeft','ArrowRight','ArrowUp','ArrowDown']) { await click(hub.x,hub.y); await p.keyboard.press(code); ids.push((await raw()).caret); }
  ok('nav assign: four neighbors get four different arrows', ids.every(x=>x!=null) && new Set(ids).size===4 && ids.every(id=>nbs(s,hub.id).includes(id)), ids);
  const r = await reachFrom(hub.id);
  ok('nav assign: every atom of the molecule can be reached', r===s.atoms.length, [r,s.atoms.length]);
  const hits = [];
  for (const code of ['ArrowLeft','ArrowRight','ArrowUp','ArrowDown']) { await click(leaf.x,leaf.y); await p.keyboard.press(code); hits.push((await raw()).caret); }
  ok('nav assign: a lone neighbor answers to both arrows on its side', hits.filter(x=>x===hub.id).length>=2, hits); }

{ await clear(); await move(60,200); await keys(['1']); await click(60,200); await click(200,200); await click(200,200); s = await raw();
  const g0 = s.atoms.find(a=>a.x===200), far = s.atoms.filter(a=>a.x<150).map(a=>a.id);
  await click(g0.x,g0.y); await keys(['ArrowLeft']); s = await raw();
  ok('nav assign: an arrow with no bonded neighbor leads to an unbonded atom in its cone', far.includes(s.caret) && !nbs(s,g0.id).includes(s.caret), [far,s.caret]); }

{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys(['n',' ',' ','o','h','Enter']); s = await raw();
  ok('cont on: n Space Space oh relabels the atom and grows from it', lab(s)==='N:2 O:1' && s.atoms.length===4, [lab(s),s.atoms.length]);
  await undo(); s = await raw();
  ok('cont on: one undo removes the whole run', lab(s)==='' && s.atoms.length===2, [lab(s),s.atoms.length]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','o',' ','Enter']); s = await raw();
  ok('cont on: Space o Space grows an ether', lab(s)==='O:2' && s.atoms.length===4, [lab(s),s.atoms.length]); }

{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys(['n']); s = await raw(); const sh1 = s.atoms[0].shown;
  await keys([' ']); s = await raw(); const sh2 = s.atoms[0].shown;
  await keys(['Enter']); s = await raw();
  ok('cont on: n shows NH2, and Space drops one H at once', /^(NH2|H2N)$/.test(sh1) && /^(NH|HN)$/.test(sh2) && /^(NH|HN)$/.test(s.atoms[0].shown), [sh1,sh2,s.atoms[0].shown]);
  await click(g0.x,g0.y); await keys([' ']); s = await raw(); const sh3 = s.atoms[0].shown;
  ok('a bond previewed from an existing N drops its H at once', sh3==='N', sh3); }

{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','=','o',' ','o','m','e','Enter']); s = await raw();
  const o = s.atoms.find(a=>a.label==='O'), ome = s.atoms.find(a=>a.label==='OMe'), c = nbs(s,o.id)[0];
  const pts = nbs(s,c).map(id => s.atoms.find(a=>a.id===id)), cp = s.atoms.find(a=>a.id===c);
  const dirs = pts.map(q => Math.round(Math.atan2(q.py-cp.py,q.px-cp.px)*180/Math.PI)).sort((x,y)=>x-y);
  const gaps = dirs.map((a,i)=>((dirs[(i+1)%3]-a)+360)%360);
  ok('back free: Space =o Space ome writes an ester on the carbonyl carbon', o.deg===1 && ome.deg===1 && nbs(s,ome.id)[0]===c && s.atoms.find(a=>a.id===c).deg===3 && gaps.every(g=>g===120), [lab(s),gaps]); }

{ const { g0 } = await fresh(); await keys([' ','=','o',' ','o','m','e','Enter']); s = await raw();
  await undo(); s = await raw();
  ok('back free: one undo removes the whole run', s.atoms.length===2, s.atoms.length);
  await click(g0.x,g0.y); await keys([' ','o',' ','Enter']); s = await raw();
  ok('back free: Space o Space still grows an ether from the O', lab(s)==='O:2' && s.atoms.length===4, [lab(s),s.atoms.length]);
  await undo(); await click(g0.x,g0.y); await keys([' ','#','n',' ','Enter']); s = await raw();
  { const n = s.atoms.find(a=>a.label==='N');
    ok('back free: Space after #n skips the full nitrile carbon too', n.deg===1 && s.atoms.length===5 && s.atoms.find(a=>a.id===nbs(s,n.id)[0]).deg===2 && s.atoms.find(a=>a.id===g0.id).deg===3, [lab(s),s.atoms.length]); }
  await undo(); await click(g0.x,g0.y); await keys([' ',' ','Backspace','Enter']); s = await raw();
  ok('back free: Backspace peels a linear run back to one bond', lab(s)==='' && s.atoms.length===3, [lab(s),s.atoms.length]); }

{ const g0 = await placeBond(); await click(g0.x,g0.y); await keys([' ','p','y']); s = await raw(); const before = s.typed;
  await keys([' ']); s = await raw();
  ok('a bond symbol after a skeleton name is ignored', s.typed===before && s.atoms.length===2 && s.preview && s.preview.mode==='skeleton', [before,s.typed,s.atoms.length]); }

{ const { g0 } = await fresh(); await keys(['n','ArrowRight','ArrowLeft','ArrowUp','ArrowDown']); s = await raw();
  ok('grow ring: arrows do nothing while only a label is typed', s.typed==='n' && s.grow===null && s.caret===g0.id, [s.typed,s.grow,s.caret]); }

{ const { g0 } = await fresh();
  await keys([' ',' ',' ']); s = await raw(); const auto = s.grow;
  await keys(['ArrowLeft']); s = await raw(); const one = s.grow;
  await keys(['ArrowLeft']); s = await raw(); const two = s.grow;
  await keys(['ArrowLeft']); s = await raw();
  ok('grow ring: arrows step back from the tip along the run', auto===2 && one===1 && two===0 && s.grow===0 && s.caret===g0.id && s.atoms.length===2, [auto,one,two,s.grow,s.caret,s.atoms.length]); }

{ const { gf } = await fresh();
  await keys([' ',' ',' ']); await keys(['ArrowLeft','ArrowLeft']);
  await keys([' ']); s = await raw(); const afterSp = s.grow;
  await keys(['Backspace']); s = await raw(); const back1 = s.grow;
  await keys(['Backspace']); s = await raw(); const back2 = s.grow;
  ok('grow ring: Space moves it to the new atom, Backspace puts it back and stops at an atom with a branch', afterSp===3 && back1===0 && back2===0 && s.typed==='␣␣␣', [afterSp,back1,back2,s.typed]);
  await keys([' ','Enter']); s = await raw();
  ok('grow ring: a bond typed after moving branches from that atom', s.atoms.length===6 && s.atoms.filter(a=>a.deg===3).length===1 && s.caret!==gf && s.atoms.find(a=>a.id===s.caret).deg===1, [s.atoms.length,s.atoms.map(a=>a.deg),s.caret]);
  await undo(); s = await raw();
  ok('grow ring: a branched run is one undo', s.atoms.length===2, s.atoms.length); }

{ const { g0 } = await fresh(); await keys([' ','=','o',' ','o','m','e','Enter']); s = await raw(); const ref = shape(s); await undo();
  await click(g0.x,g0.y); await keys([' ','=','o']); s = await raw(); const onO = s.grow;
  await keys(['ArrowLeft']); s = await raw(); const toC = s.grow===0;
  await keys([' ','o','m','e','Enter']); s = await raw();
  ok('grow ring: stays on O while it is typed, and going back to C by hand gives the same ester', onO===1 && toC && shape(s)===ref, [onO,toC,shape(s),ref]); }

{ const { g0 } = await fresh(); await keys([' ',' ']); s = await raw(); const at1 = s.grow===1;
  await keys(['ArrowLeft']); s = await raw(); const at0 = s.grow===0;
  await keys(['o']); s = await raw(); const t1 = s.typed;
  await keys(['ArrowUp']); s = await raw(); const atStart = s.grow===-1;
  await keys(['n']); s = await raw(); const t2 = s.typed;
  await keys(['ArrowDown']); s = await raw(); const back0 = s.grow===0;
  await keys(['ArrowRight']); s = await raw(); const back1 = s.grow===1;
  await keys(['c','l','Enter']); s = await raw();
  ok('letters go to the atom the ring is on', at1 && at0 && t1==='␣o␣' && atStart && t2==='n␣o␣' && back0 && back1 && lab(s)==='Cl:1 N:2 O:2', [at1,at0,t1,atStart,t2,back0,back1,lab(s)]); }

{ const g0 = await placeBond(); await click(g0.x,g0.y); await keys(['n',' ','n',' ']); s = await raw();
  ok('a preview label faces away from the bond that grows from it', s.preview && s.preview.pts[0]==='N' && s.preview.shown[0]==='HN', s.preview); }

{ const { g0 } = await fresh(); await keys([' ',' ']);
  await keys(['ArrowLeft']); await keys(['ArrowUp']); s = await raw(); const onStart = s.grow===-1;
  for (const c of ['ArrowRight','ArrowLeft','ArrowUp','ArrowDown','ArrowRight','ArrowLeft']) await keys([c]);
  s = await raw();
  ok('grow ring: reaches the start atom and never leaves the run', onStart && s.grow>=-1 && s.grow<=1 && s.caret===g0.id && s.atoms.length===2, [onStart,s.grow,s.caret,s.atoms.length]); }

{ const { g0 } = await fresh(); await keys([' ','p','y']); s = await raw(); const typed = s.typed, grow = s.grow;
  for (const c of ['ArrowRight','ArrowLeft','ArrowUp','ArrowDown']) await keys([c]);
  s = await raw();
  ok('grow ring: arrows do nothing while the newest atom is a skeleton name', s.typed===typed && s.grow===grow && s.atoms.length===2, [typed,grow,s.typed,s.grow]); }

{ const { g0 } = await fresh(); await keys([' ',' ','Escape']); s = await raw(); const e1 = [s.typed,s.grow];
  await keys(['Escape']); s = await raw();
  ok('two marks: Esc sends the ring back to the start and keeps the run', e1[0]==='␣␣' && e1[1]===-1 && s.typed==='␣␣' && s.grow===-1 && s.atoms.length===2, [e1,s.typed,s.grow,s.atoms.length]); }

{ const g0 = await placeBond(); await click(g0.x,g0.y); await keys([' ',' ','p','h']); s = await raw(); const g1 = s.grow;
  await keys(['Escape']); s = await raw();
  ok('two marks: Esc does nothing while the newest atom is the name ph', g1===1 && s.grow===1 && s.typed==='␣␣ph', [g1,s.grow,s.typed]); }

{ const { g0 } = await fresh(); await keys([' ',' ','Escape','o']);
  await undo(); s = await raw(); const z1 = [s.typed,s.grow];
  await undo(); s = await raw(); const z2 = s.typed;
  await undo(); s = await raw();
  ok('two marks: Cmd+Z steps back one key, then leaves the run, and undoes nothing else', z1[0]==='␣␣' && z1[1]===-1 && z2==='␣' && s.typed===null && s.caret===g0.id && s.atoms.length===2, [z1,z2,s.typed,s.caret,s.atoms.length]); }

{ let r = await fresh(); const gf1 = r.gf;
  await keys([' ',' ','Enter']); s = await raw(); const endId = s.caret, endDeg = s.atoms.find(a=>a.id===s.caret).deg;
  await undo();
  r = await fresh(); const gf2 = r.gf;
  await keys([' ',' ','Escape','Enter']); s = await raw(); const escId = s.caret, escN = s.atoms.length;
  await undo();
  r = await fresh(); const gf3 = r.gf;
  await keys([' ','o','h','Enter']); s = await raw();
  ok('two marks: Enter leaves the ring where it is', endId!==gf1 && endDeg===1 && escId===gf2 && escN===4 && s.caret===gf3, [endId,gf1,endDeg,escId,gf2,escN,s.caret,gf3]); }

{ const { gf } = await fresh(); await keys(['n','Escape']); s = await raw();
  ok('two marks: Esc still drops a label that has no bond yet', s.typed===null && s.caret===gf, [s.typed,s.caret]); }

{ await clear(); await move(300,300); await keys(['6']); await click(300,300); await keys(['1']); s = await raw();
  const r0 = s.atoms.reduce((m,x)=>x.x>m.x?x:m, s.atoms[0]), n0 = s.atoms.length;
  await click(r0.x,r0.y); await keys([' ']); await keys(['Escape']); s = await raw(); const back = s.grow===-1;
  await keys([' ','Enter']); s = await raw();
  const added = s.atoms.filter(a => a.id !== r0.id && Math.hypot(a.x - r0.x, a.y - r0.y) < 60 && a.deg === 1);
  const gap = added.length === 2 ? Math.hypot(added[0].x - added[1].x, added[0].y - added[1].y) : -1;
  ok('grow ring: a second bond from a ring atom does not land on the first', back && s.atoms.length===n0+2 && gap > 20, [back,s.atoms.length,n0,gap,added]); }

{ const { g0 } = await fresh(); await keys([' ','c']); s = await raw(); const c1 = s.preview.pts[0];
  await keys(['l']); s = await raw(); const c2 = s.preview.pts[0];
  await keys(['Backspace',' ']); s = await raw(); const c3 = s.preview.pts.join('|');
  await keys(['Enter']); s = await raw();
  ok('a lone c shows as C only while the ring is on it, and commits as a plain carbon', c1==='C' && c2==='Cl' && c3==='|' && s.atoms.length===4 && s.atoms.every(x => x.shown===''), [c1,c2,c3,s.atoms.map(x=>x.shown)]); }

{ const g0 = await placeBond(); s = await raw(); const a = s.atoms[0], b = s.atoms[1], same = (u,v) => Math.hypot(u.px-v.px,u.py-v.py) < 0.5;
  await move(a.x,a.y); await keys([' ','ArrowRight','Enter']); s = await raw(); const plain2 = s.atoms[2]; await undo();
  await move(a.x,a.y); await keys([' ','Period','Enter']); s = await raw(); const dot = s.atoms[2]; await undo();
  await move(a.x,a.y); await keys([' ','Period','Comma','Enter']); s = await raw(); const dotComma = s.atoms[2]; await undo();
  await move(a.x,a.y); await keys([' ','Enter']); s = await raw(); const dflt = s.atoms[2]; await undo();
  ok('keys comma: . turns the growing bond, , turns it back, and a bare arrow leaves it', !same(dflt,dot) && same(dflt,dotComma) && same(dflt,plain2), [dflt.x,dflt.y,dot.x,dot.y,dotComma.x,dotComma.y,plain2.x,plain2.y]); }

{ const g0 = await placeBond(); s = await raw(); const a = s.atoms[0], b = s.atoms[1];
  const angOf = st => { const u = st.atoms[0], v = st.atoms[1]; return Math.atan2(v.py-u.py,v.px-u.px)*180/Math.PI; };
  const mid = {x:(a.x+b.x)/2, y:(a.y+b.y)/2};
  const a3 = angOf(s), l3 = s.bonds[0].len;
  await move(mid.x,mid.y); await keys(['Period']); s = await raw(); const a4 = angOf(s);
  await shift('Period'); s = await raw(); const l4 = s.bonds[0].len;
  await shift('ArrowRight'); s = await raw(); const a5 = angOf(s);
  ok('keys comma: on a bond . turns 1 degree, Shift+. lengthens 1, Shift+arrow does nothing', Math.abs(Math.abs(a4-a3)-1)<1e-3 && Math.abs(l4-l3-1)<0.11 && Math.abs(a5-a4)<1e-6, [a3,a4,a5,l3,l4]); }

{ const g0 = await placeBond(); s = await raw(); const a = s.atoms[0], b = s.atoms[1];
  const mid = {x:(a.x+b.x)/2, y:(a.y+b.y)/2}, a0 = ang(a,b);
  await move(mid.x,mid.y); await keys(['ArrowRight']); s = await raw();
  ok('keys comma: a bare arrow on a bond turns or resizes nothing', ang(s.atoms[0],s.atoms[1])===a0 && s.caret===null, [a0,ang(s.atoms[0],s.atoms[1]),s.caret]); }

{ await clear(); await move(200,300); await p.mouse.down(); await move(200+30*5.2,302,40); await p.mouse.up(); s = await raw();
  const byId = st => new Map(st.atoms.map(a=>[a.id,a])), ids = s.atoms.slice().sort((a,b)=>a.x-b.x).map(a=>a.id);
  const P = (st,i) => byId(st).get(ids[i]), D = (a,b) => Math.hypot(a.px-b.px,a.py-b.py), AN = (a,b) => Math.atan2(b.py-a.py,b.px-a.px)*180/Math.PI;
  const near = (v,w,tol) => Math.abs(((v-w+540)%360)-180) <= tol;
  const grabAt = (st,i,j) => [P(st,i).px+(P(st,j).px-P(st,i).px)*0.62, P(st,i).py+(P(st,j).py-P(st,i).py)*0.62];
  const s0 = s; const [x,y] = grabAt(s0,2,3);
  await move(x,y); await p.keyboard.down('Alt'); for (let i=0;i<4;i++) await p.keyboard.press('Period'); await p.keyboard.up('Alt');
  s = await raw();
  ok('keys comma: Option+. turns a bond and keeps the direction beyond', near(AN(P(s,2),P(s,3)), AN(P(s0,2),P(s0,3))-4, 0.01) && near(AN(P(s,3),P(s,4)), AN(P(s0,3),P(s0,4)), 0.01) && P(s,3).px > P(s0,3).px, [AN(P(s,2),P(s,3))-AN(P(s0,2),P(s0,3)), P(s,3).px-P(s0,3).px]); }

{ await clear(); await move(200,300); await p.mouse.down(); await move(200+30*5.2,302,40); await p.mouse.up(); await keys(['Escape']); s = await raw();
  const byX = s.atoms.slice().sort((u,v)=>u.x-v.x), a = byX[2], b = byX[3], nb0 = s.bonds.length;
  await move(0.4*a.px+0.6*b.px, 0.4*a.py+0.6*b.py); for (let i=0;i<20;i++) await keys(['Period']); s = await raw(); const hv = s.hover;
  await keys(['Delete']); s = await raw();
  ok('keys comma: a nudged bond stays the hover target and Delete erases it', hv==='bond' && s.bonds.length===nb0-1 && !s.bonds.some(x => (x.a===a.id && x.b===b.id) || (x.a===b.id && x.b===a.id)), [hv,s.bonds.length,nb0]); }

{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','h','Enter']); s = await raw();
  ok('ph tab: Space ph comes out as text first', lab(s)==='Ph:1' && s.atoms.length===3, [lab(s),s.atoms.length]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','h','Tab','Enter']); s = await raw();
  ok('ph tab: one Tab turns it into the ring', s.rings.join()==='6' && s.atoms.length===8 && lab(s)==='', [s.rings,s.atoms.length,lab(s)]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','h','Tab','Tab','Enter']); s = await raw();
  ok('ph tab: a second Tab returns to text', lab(s)==='Ph:1' && s.atoms.length===3, [lab(s),s.atoms.length]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','y','Enter']); s = await raw();
  ok('ph tab: Space py comes out as the ring first', s.rings.join()==='6' && lab(s)==='N:2', [s.rings,lab(s)]); }
{ await clear(); await keys(['1']); await move(220,250); await keys(['p','h','Enter']); s = await raw(); const afterReturn = s.atoms.length;
  await clear(); await move(220,250); await keys(['p','h']); await click(220,250); s = await raw();
  ok('ph tab: ph on empty canvas is not a skeleton name', afterReturn===0 && s.atoms.length===2 && s.rings.length===0, [afterReturn,s.atoms.length,s.rings]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','y']); await shift('Tab'); await keys(['Enter']); s = await raw();
  ok('ph tab: Shift+Tab on py gives the text Py', lab(s)==='Py:1' && s.atoms.length===3, [lab(s),s.atoms.length]); }

// Page only: DOM focus does not exist in the Swift editor, which asserts instead that Tab with nothing typed changes nothing.
{ await clear(); await click(353,365); s = await raw(); const before = shape(s);
  const focus = () => p.evaluate(() => document.activeElement && document.activeElement.id);
  await shift('Tab'); const f1 = await focus(); await keys(['Enter']); s = await raw(); const after1 = shape(s);
  await shift('Tab'); await shift('Tab'); await keys(['Enter']);
  await keys(['Tab','Enter']); s = await raw(); const f2 = await focus();
  ok('page only: Tab and Shift+Tab with nothing typed keep the canvas focus and change nothing', before && f1==='cv' && after1===before && f2==='cv' && shape(s)===before && s.typed===null, [f1,after1,f2,before,shape(s),s.typed]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','i','n','d','o','l','e','Enter']); s = await raw();
  ok('ph tab: indole attaches at position 1 first', lab(s)==='N:3' && s.atoms.length===11, [lab(s),s.atoms.length]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','i','n','d','o','l','e','Tab','Tab','Enter']); s = await raw();
  const n = s.atoms.find(a=>a.label==='N'), ringAtom = nbs(s,g0.id).find(id=>id!==s.atoms[1].id);
  const viaC2 = nbs(s,ringAtom).some(id => id!==g0.id && nbs(s,id).includes(n.id) && s.atoms.find(a=>a.id===id).deg===2);
  ok('ph tab: two Tabs reach position 3', n.deg===2 && !nbs(s,ringAtom).includes(n.id) && viaC2 && s.atoms.find(a=>a.id===ringAtom).deg===3, [n.deg,ringAtom,viaC2]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','y','Enter']); s = await raw();
  const n = s.atoms.find(a=>a.label==='N'), ringAtom = nbs(s,g0.id).find(id=>id!==s.atoms[1].id);
  ok('ph tab: py attaches at position 2 first', nbs(s,ringAtom).includes(n.id), [ringAtom,n.id]); }
}
// ---- A held gesture and typed input stay live together
{ await clear(); await move(200,200); await keys(['1']); await click(200,200); s = await raw(); const g0 = s.atoms[0];
  await move(g0.x,g0.y); await p.keyboard.down('Meta'); await p.mouse.down(); await p.keyboard.up('Meta');
  await move(g0.x-14,g0.y+22,1); s = await raw(); const moved = s.atoms.find(a=>a.id===g0.id);
  await p.keyboard.type('n'); s = await raw(); const typed = s.typed, atKey = s.atoms.find(a=>a.id===g0.id);
  await move(g0.x-24,g0.y+30,1); s = await raw(); const followed = s.atoms.find(a=>a.id===g0.id);
  await p.mouse.up(); s = await raw(); const released = s.atoms.find(a=>a.id===g0.id);
  await p.keyboard.press('Enter'); s = await raw(); const named = s.atoms.find(a=>a.id===g0.id);
  await undo(); s = await raw(); const undo1 = s.atoms.find(a=>a.id===g0.id);
  await undo(); s = await raw(); const undo2 = s.atoms.find(a=>a.id===g0.id);
  ok('a letter during a held move keeps the move and its undo step',
    typed==='n' && atKey.x===moved.x && atKey.y===moved.y
      && followed.x===g0.x-24 && followed.y===g0.y+30
      && released.x===followed.x && released.y===followed.y
      && named.label==='N' && undo1.label==='C' && undo1.x===followed.x && undo1.y===followed.y
      && undo2.x===g0.x && undo2.y===g0.y,
    [typed,moved,atKey,followed,released,named,undo1,undo2]); }
{ await clear(); await move(200,200); await keys(['1']); await click(200,200); s = await raw(); const g0 = s.atoms[0];
  await move(g0.x,g0.y); await p.keyboard.down('Alt'); await p.mouse.down(); await p.keyboard.up('Alt');
  await move(g0.x-14,g0.y+22,1); s = await raw();
  const copy = s.atoms.find(a=>a.id!==g0.id && a.x===g0.x-14 && a.y===g0.y+22);
  await p.keyboard.press('Space'); s = await raw(); const typed = s.typed, atKey = s.atoms.length;
  await move(g0.x-24,g0.y+30,1); s = await raw(); const copied = s.atoms.find(a=>a.id===copy.id);
  await p.mouse.up(); s = await raw(); const afterRelease = s.atoms.length;
  await p.keyboard.press('Enter'); s = await raw(); const afterReturn = s.atoms.length;
  await undo(); s = await raw(); const afterUndo1 = s.atoms.length;
  await undo(); s = await raw(); const afterUndo2 = s.atoms.length;
  await undo(); s = await raw(); const afterUndo3 = s.atoms.length;
  ok('a bond symbol during a held copy keeps the copy and grows a bond',
    typed==='␣' && atKey===4 && copied.x===g0.x-24 && copied.y===g0.y+30
      && afterRelease===4 && afterReturn===5 && afterUndo1===4 && afterUndo2===2 && afterUndo3===0,
    [typed,atKey,copy,copied,afterRelease,afterReturn,afterUndo1,afterUndo2,afterUndo3]); }
{ await clear(); await move(200,200); await keys(['1']); await click(200,200); s = await raw(); const b0 = s.bonds[0];
  const a = s.atoms.find(q=>q.id===b0.a), bb = s.atoms.find(q=>q.id===b0.b);
  const mid = {x:(a.px+bb.px)/2, y:(a.py+bb.py)/2};
  await move(mid.x,mid.y); await p.mouse.down(); await move(mid.x-14,mid.y+22,1);
  s = await raw(); const moved = s.atoms.find(q=>q.id===b0.a);
  await p.keyboard.type('n'); s = await raw(); const naming = s.word, typed = s.typed, atKey = s.atoms.find(q=>q.id===b0.a);
  await move(mid.x-24,mid.y+30,1); s = await raw(); const followed = s.atoms.find(q=>q.id===b0.a);
  await p.mouse.up(); s = await raw();
  await undo(); s = await raw(); const u1 = s.atoms.find(q=>q.id===b0.a), n1 = s.atoms.length;
  await undo(); s = await raw(); const n2 = s.atoms.length;
  ok('a letter during a held bond adjustment keeps the adjustment',
    naming==='n' && typed===null && atKey.x===moved.x && atKey.y===moved.y
      && (followed.x!==moved.x || followed.y!==moved.y)
      && u1.x===a.x && u1.y===a.y && n1===2 && n2===0,
    [naming,typed,moved,atKey,followed,u1,n1,n2]); }
{ await clear(); await move(200,200); await keys(['1']); await click(200,200); s = await raw(); const g0 = s.atoms[0];
  await move(g0.x,g0.y); await p.keyboard.down('Meta'); await p.mouse.down(); await p.keyboard.up('Meta');
  await move(g0.x-14,g0.y+22,1);
  await p.keyboard.press('Space'); s = await raw(); const typed = s.typed, afterBond = s.atoms.length;
  await p.keyboard.press('Enter'); s = await raw(); const added = s.atoms[s.atoms.length-1], afterReturn = s.atoms.length;
  await move(g0.x-24,g0.y+30,1); s = await raw();
  const followed = s.atoms.find(q=>q.id===g0.id), stayed = s.atoms.find(q=>q.id===added.id), n3 = s.atoms.length;
  await p.mouse.up(); s = await raw();
  await undo(); s = await raw(); const n4 = s.atoms.length, at = s.atoms.find(q=>q.id===g0.id);
  ok('Return before release commits the run and the move carries on',
    typed==='␣' && afterBond===2 && afterReturn===3 && n3===3
      && followed.x===g0.x-24 && followed.y===g0.y+30
      && stayed.x===added.x && stayed.y===added.y
      && n4===2 && at.x===g0.x && at.y===g0.y,
    [typed,afterBond,afterReturn,followed,stayed,added,n3,n4,at]); }
{ await clear(); await move(200,200); await keys(['1']); await click(200,200); s = await raw(); const g0 = s.atoms[0];
  await move(g0.x,g0.y); await p.keyboard.down('Meta'); await p.mouse.down(); await p.keyboard.up('Meta');
  await move(g0.x-14,g0.y+22,1);
  await p.keyboard.press('Delete'); s = await raw(); const afterDelete = s.atoms.length;
  await move(g0.x-24,g0.y+30,1); await p.mouse.up(); s = await raw();
  await undo(); s = await raw(); const u1 = s.atoms.length, p1 = s.atoms.find(q=>q.id===g0.id);
  await undo(); s = await raw(); const u2 = s.atoms.length, p2 = s.atoms.find(q=>q.id===g0.id);
  ok('Delete during a held move ends the move and erases in two undo steps',
    afterDelete===0 && u1===2 && p1.x===g0.x-14 && p1.y===g0.y+22 && u2===2 && p2.x===g0.x && p2.y===g0.y,
    [afterDelete,u1,p1,u2,p2]); }
{ const g0 = await placeBond();
  await move(g0.x,g0.y); await p.keyboard.down('Meta'); await p.mouse.down(); await p.keyboard.up('Meta');
  await move(g0.x-14,g0.y+22); await p.keyboard.type('n'); s = await raw(); const typed = s.typed;
  await p.keyboard.press('Escape'); s = await raw(); const at = s.atoms.find(a=>a.id===g0.id), afterEsc = [s.atoms.length,s.typed];
  await move(g0.x-24,g0.y+30); s = await raw(); const still = s.atoms.find(a=>a.id===g0.id);
  await p.mouse.up(); s = await raw();
  await undo(); s = await raw();
  ok('Esc during a held move with a typed label drops the label and the move',
    typed==='n' && afterEsc[0]===2 && at.x===g0.x && at.y===g0.y && afterEsc[1]===null
      && still.x===g0.x && still.y===g0.y && s.atoms.length===0,
    [typed,at,afterEsc,still,s.atoms.length]); }
{ const g0 = await placeBond();
  await move(g0.x,g0.y); await p.keyboard.down('Meta'); await p.mouse.down(); await p.keyboard.up('Meta');
  await move(g0.x-14,g0.y+22);
  await p.keyboard.press('Space'); s = await raw(); const sp = [s.typed,s.grow,s.atoms.length];
  await p.keyboard.press('Escape'); s = await raw(); const e1 = [s.typed,s.grow,s.atoms.find(a=>a.id===g0.id).x];
  await p.keyboard.press('Escape'); s = await raw(); const e2 = [s.typed,s.grow,s.atoms.find(a=>a.id===g0.id).x];
  await move(g0.x-24,g0.y+30); s = await raw(); const followed = s.atoms.find(a=>a.id===g0.id);
  await p.mouse.up(); s = await raw();
  await p.keyboard.press('Enter'); s = await raw(); const done = [s.atoms.length,s.bonds.length,s.typed];
  await undo(); s = await raw(); const u1 = [s.atoms.length,s.atoms.find(a=>a.id===g0.id).x];
  await undo(); s = await raw(); const u2 = [s.atoms.length,s.atoms.find(a=>a.id===g0.id).x];
  ok('Esc in a held move with a run and a bond moves the run caret and keeps the move',
    sp[0]==='␣' && sp[1]===0 && sp[2]===2
      && e1[0]==='␣' && e1[1]===-1 && e1[2]===g0.x-14
      && e2[0]==='␣' && e2[1]===-1 && e2[2]===g0.x-14
      && followed.x===g0.x-24 && followed.y===g0.y+30
      && done[0]===3 && done[1]===2 && done[2]===null
      && u1[0]===2 && u1[1]===g0.x-24 && u2[0]===2 && u2[1]===g0.x,
    [sp,e1,e2,followed,done,u1,u2]); }
{ const g0 = await placeBond();
  await move(g0.x,g0.y); await p.keyboard.down('Meta'); await p.mouse.down(); await p.keyboard.up('Meta');
  await move(g0.x-14,g0.y+22); await p.keyboard.type('n'); s = await raw(); const typed = s.typed;
  await undo(); s = await raw(); const z = [s.typed,s.atoms.find(a=>a.id===g0.id).x];
  await move(g0.x-24,g0.y+30); s = await raw(); const followed = s.atoms.find(a=>a.id===g0.id);
  await p.mouse.up(); s = await raw();
  await undo(); s = await raw(); const u1 = [s.atoms.length,s.atoms.find(a=>a.id===g0.id).x];
  await undo(); s = await raw();
  ok('undo during a held move with typed input steps back one key and keeps the move',
    typed==='n' && z[0]===null && z[1]===g0.x-14
      && followed.x===g0.x-24 && followed.y===g0.y+30
      && u1[0]===2 && u1[1]===g0.x && s.atoms.length===0,
    [typed,z,followed,u1,s.atoms.length]); }
{ const g0 = await placeBond();
  await move(g0.x,g0.y); await p.keyboard.down('Alt'); await p.mouse.down();
  await move(g0.x-14,g0.y+22); await p.keyboard.up('Alt');
  await p.keyboard.type('n'); s = await raw(); const typed = s.typed;
  await p.mouse.up(); s = await raw();
  await p.keyboard.press('Enter'); s = await raw();
  const original = s.atoms.find(a=>a.id===g0.id);
  const copy = s.atoms.find(a=>a.id!==g0.id && Math.round(a.x)===g0.x-14 && Math.round(a.y)===g0.y+22);
  ok('a letter after a held copy with the modifier released lands on the original',
    typed==='n' && original.label==='N' && original.x===g0.x && original.y===g0.y
      && copy.label==='C' && copy.x===g0.x-14 && copy.y===g0.y+22,
    [typed,original,copy]); }
{ const g0 = await placeBond();
  await move(g0.x,g0.y); await p.keyboard.down('Alt'); await p.mouse.down(); await p.keyboard.up('Alt');
  await p.keyboard.press('Space'); s = await raw();
  await p.keyboard.press('Enter'); s = await raw(); const added = s.atoms[s.atoms.length-1];
  const originalIds = new Set(s.atoms.map(a=>a.id));
  const returned = [s.atoms.length,s.bonds.length];
  await move(g0.x-14,g0.y+22); s = await raw(); const dragged = [s.atoms.length,s.bonds.length];
  const copyBondsInternal = s.bonds.every(b=>originalIds.has(b.a)===originalIds.has(b.b));
  const atAdded = s.atoms.filter(a=>Math.round(a.x)===Math.round(added.x) && Math.round(a.y)===Math.round(added.y)).length;
  await p.mouse.up(); s = await raw();
  await undo(); s = await raw();
  ok('a held copy copies only the grabbed atoms and the bonds among them',
    returned[0]===3 && returned[1]===2 && dragged[0]===5 && dragged[1]===3
      && copyBondsInternal && atAdded===1 && s.atoms.length===2,
    [returned,dragged,copyBondsInternal,added,atAdded,s.atoms.length]); }
} catch (e) { res.push('FAIL threw ' + String(e)); }
if (errs.length > errSeen) res.push('FAIL page error after the last case ' + JSON.stringify(errs.slice(errSeen)));
res.push('errors ' + JSON.stringify(errs));
await p.shot({type:"jpeg",maxEdge:960,quality:80});
return res.join('\n');
