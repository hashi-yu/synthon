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
const move = async (x,y,steps=8) => p.mouse.move(box.x+x, box.y+y, {steps});
const click = async (x,y) => { await move(x,y); await p.mouse.down(); await p.mouse.up(); };
const keys = async (list) => { for (const k of list) { if (k === ' ') await p.keyboard.press('Space'); else if (k.length === 1) await p.keyboard.type(k); else await p.keyboard.press(k); } };
const undo = async () => { await p.keyboard.down('Meta'); await p.keyboard.press('z'); await p.keyboard.up('Meta'); };
const clear = async () => { await p.click('#clear'); };
const ang = (a,b) => Math.round(Math.atan2(b.y-a.y,b.x-a.x)*180/Math.PI);
const lab = s => s.atoms.filter(a=>a.label!=='C').map(a=>a.label+':'+a.deg).sort().join(' ');
const res = []; const ok = (name, cond, got) => res.push((cond ? 'PASS ' : 'FAIL ') + name + (cond ? '' : ' got ' + JSON.stringify(got)));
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
await click(chain[0].x,chain[0].y); ok('click on atom arms the pen', (await raw()).pen==='latch', null);
await move(chain[0].x-40,chain[0].y+20,12); await p.mouse.down(); await p.mouse.up(); s = await raw(); ok('tracing and clicking commits and exits the pen', s.atoms.length===17 && s.pen===null, [s.atoms.length,s.pen]);
{ const tip = s.atoms[16];
  await click(tip.x,tip.y); ok('clicking the new tip arms the pen again', (await raw()).pen==='latch', null);
  await move(tip.x-40,tip.y-20,12); await p.keyboard.press('Enter'); s = await raw(); ok('tracing and pressing Enter commits and exits the pen', s.atoms.length===18 && s.pen===null, [s.atoms.length,s.pen]);
  const tip2 = s.atoms[17];
  await click(tip2.x,tip2.y); await p.mouse.down(); await p.mouse.up(); s = await raw(); ok('clicking without moving stops the latch cleanly', s.atoms.length===18 && s.pen===null, [s.atoms.length,s.pen]);
  await undo(); s = await raw(); ok('one undo removes a committed latch stroke', s.atoms.length===17, s.atoms.length); }
// C typing grammar
const mid = chain[2];
await move(mid.x,mid.y); await keys(['=','o','Enter']); s = await raw(); ok('=o adds a carbonyl', lab(s).includes('O:1') && s.bonds.filter(b=>b.order===2).length===4, lab(s));
const end = chain[chain.length-1];
await move(end.x,end.y); await keys([' ','#','n','Enter']); s = await raw(); ok('space #n adds C then N triple', s.atoms.length===20 && s.bonds.some(b=>b.order===3), s.atoms.length);
await move(chain[4].x,chain[4].y); await keys(['-','Escape']); s = await raw(); ok('- no longer starts a bond', s.atoms.length===20 && s.typing===null, [s.atoms.length,s.typing]);
await move(chain[4].x,chain[4].y); await keys([' ',' ','o','h','Enter']); s = await raw(); ok('two spaces then oh', s.atoms.length===22 && lab(s).split(' ').filter(x=>x==='O:1').length===2, lab(s));
await move(chain[3].x,chain[3].y); await keys([' ',' ','Backspace','Enter']); s = await raw(); ok('backspace removes one bond', s.atoms.length===23, s.atoms.length);
// D enter only
await move(chain[1].x,chain[1].y); await keys([' ']); await new Promise(r=>setTimeout(r,2600)); s = await raw(); ok('waiting does not commit', s.atoms.length===23 && s.typing!==null, [s.atoms.length,s.typing]);
await keys(['Enter']); s = await raw(); ok('Enter commits', s.atoms.length===24, s.atoms.length);
await move(chain[1].x,chain[1].y); await keys([' ','o','m','e']); await click(640,80); s = await raw(); ok('click elsewhere drops unconfirmed typing', !lab(s).includes('OMe:1 OMe:1') && s.typing===null, lab(s));
// E erase
await undo(); const before = (await raw()).atoms.length;
await move(mid.x,mid.y); await p.mouse.down({button:'right'}); await p.mouse.up({button:'right'}); ok('right-click does not erase', (await raw()).atoms.length===before, null);
await keys(['Delete']); s = await raw(); ok('Delete erases the hovered atom', s.atoms.length<before, s.atoms.length); await undo();
// F mirrored second substituent + arrows
await clear(); await move(200,200); await keys(['6']); await p.mouse.down(); await p.mouse.up(); s = await raw();
const top = s.atoms.reduce((a,b)=>a.y<b.y?a:b);
await move(top.x,top.y); await keys([' ','ArrowLeft','Enter']); s = await raw(); const a1 = ang(top, s.atoms[6]);
await move(top.x,top.y); await keys([' ','Enter']); s = await raw(); const a2 = ang(top, s.atoms[7]);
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
await move(560,400); await keys(['i','n','d','o','l','e']); await p.mouse.down(); await p.mouse.up(); s = await raw();
ok('typed indole places the skeleton', s.atoms.length===n0+9 && lab(s)==='N:2', lab(s));
// I stereo
await clear(); await move(200,200); await keys(['6','6']); await p.mouse.down(); await p.mouse.up(); s = await raw();
{ const tp = s.atoms.reduce((a,b)=>a.y<b.y?a:b);
  await move(tp.x,tp.y); await keys([' ','ArrowUp','ArrowDown','o','h','Enter']); s = await raw(); let b = s.bonds[s.bonds.length-1];
  ok('up and down arrows while growing leave the sprout plain', b.stereo===null && b.a===tp.id && lab(s)==='O:1', b);
  const o = s.atoms[s.atoms.length-1];
  await move(tp.x+(o.x-tp.x)*0.4, tp.y+(o.y-tp.y)*0.4); await keys(['ArrowDown']); s = await raw(); b = s.bonds[s.bonds.length-1];
  ok('down arrow on a hovered bond does nothing', b.stereo===null && b.a===tp.id, b);
  await keys(['ArrowUp']); s = await raw(); b = s.bonds[s.bonds.length-1];
  ok('up arrow on a hovered bond does nothing', b.stereo===null && b.a===tp.id, b);
  // J skeleton on an atom
  const bt = s.atoms.slice(0,6).reduce((a,b)=>a.y>b.y?a:b), n1 = s.atoms.length;
  await move(bt.x,bt.y); await keys([' ','p','y','Enter']); s = await raw();
  ok('space py attaches pyridine by one bond', s.atoms.length===n1+6 && s.rings.join()==='6,6' && lab(s).includes('N:2') && [...new Set(s.bonds.map(b=>b.len))].join()==='34', [s.atoms.length,s.rings,lab(s)]);
  const nA = s.atoms.find(a=>a.label==='N'); await undo();
  await move(bt.x,bt.y); await keys([' ','p','y','Tab','Enter']); s = await raw(); const nB = s.atoms.find(a=>a.label==='N');
  ok('Tab changes the attachment atom', s.atoms.length===n1+6 && (nA.x!==nB.x || nA.y!==nB.y), [nA,nB]);
  await move(o.x,o.y); await keys(['Delete']); await move(tp.x,tp.y); await keys([' ','Enter']); s = await raw(); const me = s.atoms[s.atoms.length-1], n2 = s.atoms.length;
  await move(me.x,me.y); await keys(['i','n','d','o','l','e','Enter']); s = await raw();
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
  { const [x,y] = grabAt(s0,2,3); await move(x,y); await p.keyboard.down('Alt'); for (let i=0;i<4;i++) await p.keyboard.press('ArrowRight'); await p.keyboard.up('Alt'); }
  s1 = await raw(); ok('option arrow on a downward bond keeps the direction beyond',
    near(AN(P(s1,2),P(s1,3)), AN(P(s0,2),P(s0,3))-4, 0.01)
      && near(AN(P(s1,3),P(s1,4)), AN(P(s0,3),P(s0,4)), 0.01)
      && P(s1,3).px > P(s0,3).px,
    [AN(P(s1,2),P(s1,3))-AN(P(s0,2),P(s0,3)), P(s1,3).px-P(s0,3).px]);
  await undo();
  { const [x,y] = grabAt(s0,2,3); await move(x+1,y); await move(x,y); for (let i=0;i<5;i++) await p.keyboard.press('ArrowRight'); }
  s1 = await raw(); ok('right arrow turns a downward bond counterclockwise',
    near(AN(P(s1,2),P(s1,3)), AN(P(s0,2),P(s0,3))-5, 0.01)
      && P(s1,3).px > P(s0,3).px,
    [AN(P(s1,2),P(s1,3))-AN(P(s0,2),P(s0,3)), P(s1,3).px-P(s0,3).px]);
  await p.keyboard.down('Shift'); for (let i=0;i<3;i++) await p.keyboard.press('ArrowRight'); await p.keyboard.up('Shift');
  s1 = await raw(); ok('shift arrow changes the length one point per press', Math.abs(D(P(s1,2),P(s1,3))-37)<0.01 && Math.abs(D(P(s1,3),P(s1,4))-34)<0.01, D(P(s1,2),P(s1,3)));
  await undo(); s1 = await raw(); ok('one undo restores all key nudges', [0,1,2,3,4,5].every(i=>same(s0,s1,i)), null);
  { const [x,y] = grabAt(s0,1,2); await move(x+1,y); await move(x,y); for (let i=0;i<5;i++) await p.keyboard.press('ArrowRight'); }
  s1 = await raw(); ok('right arrow turns an upward bond clockwise',
    near(AN(P(s1,1),P(s1,2)), AN(P(s0,1),P(s0,2))+5, 0.01)
      && P(s1,2).px > P(s0,2).px,
    [AN(P(s1,1),P(s1,2))-AN(P(s0,1),P(s0,2)), P(s1,2).px-P(s0,2).px]);
  await undo();
  { const [x,y] = grabAt(s0,2,3); await move(x+1,y); await move(x,y);
    const startA = AN(P(s0,2),P(s0,3)), dirs = [];
    for (let step=0; step<4; step++) {
      for (let i=0;i<10;i++) await p.keyboard.press('ArrowRight');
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
  await move(top2.x,top2.y); await keys([' ']); s = await raw();
  ok('second Space preview makes room', s.room && Math.round(s.room.angle)===-120 && Math.round(s.room.newAngle)===-60, s.room);
  await keys(['Enter']); s = await raw();
  const firstMoved = s.atoms.find(a=>a.id===first2.id), second2 = s.atoms[s.atoms.length-1];
  ok('second Space on a ring atom gives outward-30 and outward+30', ang(top2,firstMoved)===-120 && ang(top2,second2)===-60, [ang(top2,firstMoved),ang(top2,second2)]);
  ok('the first substituent moves to make room', Math.hypot(firstMoved.x-first2.x,firstMoved.y-first2.y)>1, [first2,firstMoved]);
  await undo(); s = await raw();
  const restored = s.atoms.find(a=>a.id===first2.id);
  ok('one undo removes the new bond and restores the first', s.atoms.length===7 && !s.atoms.some(a=>a.id===second2.id) && ang(top2,restored)===-90, [s.atoms.length,ang(top2,restored)]);
  await move(top2.x,top2.y); await keys([' ']); s = await raw();
  await keys(['ArrowRight']); s = await raw();
  ok('turning the new bond with an arrow restores the first', s.room===null, s.room);
  await keys(['Enter']); s = await raw();
  const firstAfter = s.atoms.find(a=>a.id===first2.id), turned = s.atoms[s.atoms.length-1];
  ok('turned bond leaves the first on the outward axis', ang(top2,firstAfter)===-90 && ang(top2,turned)!==-120 && ang(top2,turned)!==-60, [ang(top2,firstAfter),ang(top2,turned)]);
}
// M off-axis first substituent keeps the mirror rule
await clear(); await move(200,200); await keys(['3','6']); await click(200,200); s = await raw();
{ const top3 = s.atoms.reduce((a,b)=>a.y<b.y?a:b);
  await move(top3.x,top3.y); await keys([' ','ArrowLeft','Enter']); s = await raw();
  const first3 = s.atoms[s.atoms.length-1], a3 = ang(top3,first3);
  await move(top3.x,top3.y); await keys([' ']); s = await raw();
  ok('off-axis first substituent makes no room', s.room===null, s.room);
  await keys(['Enter']); s = await raw();
  const second3 = s.atoms[s.atoms.length-1], kept3 = s.atoms.find(a=>a.id===first3.id);
  ok('off-axis first substituent still mirrors with nothing moved', a3===-120 && ang(top3,second3)===-60 && kept3.x===first3.x && kept3.y===first3.y, [a3,ang(top3,second3),kept3,first3]);
}
// N downward sprout turn follows the screen direction
await clear(); await move(200,200); await keys(['6']); await click(200,200); s = await raw();
{ const bottom = s.atoms.reduce((a,b)=>a.y>b.y?a:b);
  await move(bottom.x,bottom.y); await keys([' ','ArrowRight','Enter']); s = await raw();
  const added = s.atoms[s.atoms.length-1];
  ok('downward Space then ArrowRight moves the sprout rightward', ang(bottom, added)===60 && added.x>bottom.x, [ang(bottom,added), bottom, added]); }
// O zero-bond latch and typed follow-up
await clear(); await move(200,200); await keys(['1']); await click(200,200); s = await raw();
const latch0 = s.atoms[0];
await click(latch0.x,latch0.y); s = await raw();
ok('0-bond latch arms the pen before Enter', s.pen==='latch', s.pen);
await keys(['Enter']); s = await raw();
ok('0-bond latch then Enter exits the pen without adding atoms', s.atoms.length===2 && s.pen===null, [s.atoms.length,s.pen]);
await clear(); await move(300,300); await keys(['1']); await click(300,300); s = await raw();
const latchOrigin = s.atoms[0];
await click(latchOrigin.x,latchOrigin.y);
await move(latchOrigin.x-24,latchOrigin.y+24,12); await keys(['Enter']); s = await raw();
const tracedTip = s.atoms[s.atoms.length-1];
const hoverOnTip = s.hover==='atom' && Math.hypot(s.pointer.x-tracedTip.px,s.pointer.y-tracedTip.py)<=11;
await keys(['n','Enter']); s = await raw();
ok('a committed traced latch updates hover and a typed letter relabels the tip', s.pen===null && s.atoms.length===3 && hoverOnTip && s.atoms[s.atoms.length-1].label==='N', [s.pen,s.atoms.length,hoverOnTip,s.atoms.map(a=>a.label)]);
// P downward two-Space chain turns visually left
{ const arc = [];
  for (let turns=0; turns<3; turns++) {
    await clear(); await move(200,200); await keys(['6']); await click(200,200); s = await raw();
    const b2 = s.atoms.reduce((a,b)=>a.y>b.y?a:b);
    await move(b2.x,b2.y); await keys([' ',' ']);
    for (let i=0;i<turns;i++) await p.keyboard.press('ArrowLeft');
    await keys(['Enter']); s = await raw();
    arc.push(ang(s.atoms[s.atoms.length-2], s.atoms[s.atoms.length-1]));
  }
  ok('downward two-Space chain turns left through 30, 90, and 150', arc.join()==='30,90,150', arc); }
} catch (e) { res.push('FAIL threw ' + String(e)); }
res.push('errors ' + JSON.stringify(errs));
await p.shot({type:"jpeg",maxEdge:960,quality:80});
return res.join('\n');
