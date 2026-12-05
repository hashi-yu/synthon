// Behavior checks for prototype/draw.html.
//
// This is the body of an async function. It expects two names in scope:
//   browser  a Puppeteer-style handle with getPage(name)
//   PROTO    the absolute path of draw.html
// It drives the page with real mouse and key events and returns one
// PASS or FAIL line per case. The Swift port reproduces these cases in
// SynthonCoreTests.
//
// The cases follow SPEC.md sections 1 to 3: the caret, the typed run as a
// tree, and text or structure.
const p = await browser.getPage("main");
await p.setViewport({width: 900, height: 700});
await p.goto("file://" + PROTO);
const errs = []; p.on('pageerror', e => errs.push(String(e)));
const box = await p.evaluate(() => { const r = document.getElementById('cv').getBoundingClientRect(); return {x:r.left,y:r.top}; });
const raw = () => p.evaluate(() => window.__proto.state());
const move = async (x,y,steps=8) => p.mouse.move(box.x+x, box.y+y, {steps});
const click = async (x,y) => { await move(x,y); await p.mouse.down(); await p.mouse.up(); };
const keys = async (list) => { for (const k of list) { if (k === ' ') await p.keyboard.press('Space'); else if (k.length === 1) await p.keyboard.type(k); else await p.keyboard.press(k); } };
const shift = async (k) => { await p.keyboard.down('Shift'); await p.keyboard.press(k); await p.keyboard.up('Shift'); };
const clear = async () => { await p.click('#clear'); };
const undo = async () => { await p.keyboard.down('Meta'); await p.keyboard.press('z'); await p.keyboard.up('Meta'); };
const ang = (a,b) => Math.round(Math.atan2(b.y-a.y,b.x-a.x)*180/Math.PI);
const lab = s => s.atoms.filter(a=>a.label!=='C').map(a=>a.label+':'+a.deg).sort().join(' ');
const nbs = (s, id) => s.bonds.filter(b=>b.a===id||b.b===id).map(b=>b.a===id?b.b:b.a);
const shape = s => s.atoms.map(a => a.label + a.x + ',' + a.y).sort().join(' ');
const res = []; const ok = (name, cond, got) => res.push((cond ? 'PASS ' : 'FAIL ') + name + (cond ? '' : ' got ' + JSON.stringify(got)));
let s;
// Place one single bond and leave no caret.
const placeBond = async (x=200, y=200) => {
  await clear(); await move(x,y); await keys(['1']); await click(x,y); s = await raw(); return s.atoms[0];
};
// Place one single bond and put the caret on its first atom.
const fresh = async (x=200, y=200) => {
  const g0 = await placeBond(x,y); await click(g0.x,g0.y); s = await raw(); return { g0, gf: s.caret };
};
// Follow caret arrows until no new atom is reachable.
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
try {
// ---- 1. The caret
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

{ await placeBond(); await move(200,200); await keys(['b','o','g','u','s']); s = await raw(); const before = s.typed;
  await click(640,80); s = await raw();
  ok('a click elsewhere drops unconfirmed typing', before==='bogus' && s.typed===null && s.atoms.every(a=>a.label!=='bogus'), [before,s.typed]); }

{ await placeBond(); const g0 = (await raw()).atoms[0]; await move(g0.x,g0.y); await keys(['Delete']); s = await raw();
  ok('Delete erases the hovered atom when there is no caret', s.atoms.length===0 && s.caret===null, [s.atoms.length,s.caret]); }

{ await placeBond(); const g0 = (await raw()).atoms[0];
  await move(g0.x,g0.y); await p.mouse.down({button:'right'}); await p.mouse.up({button:'right'}); s = await raw();
  ok('right-click does not erase', s.atoms.length===2, s.atoms.length); }

await clear(); await move(400,300); await keys(['b','e','n','z','e','n','e','Enter']); s = await raw();
ok('K: a skeleton placed by Enter gets the focus', s.atoms.length===6 && s.caret!=null && s.caret===s.atoms[0].id, [s.atoms.length,s.caret]);
const f1 = s.caret;
await keys([' ','c','o','o','h','Enter']); s = await raw();
ok('K: typing goes to the focus and the focus stays', lab(s)==='COOH:1' && s.caret===f1, [lab(s),s.caret]);
await keys(['ArrowRight']); s = await raw(); const f2 = s.caret;
ok('K: an arrow key moves the focus to a neighbor', f2!==f1 && s.bonds.some(b=>(b.a===f1&&b.b===f2)||(b.a===f2&&b.b===f1)), [f1,f2]);
await keys([' ','o','a','c','Enter']); s = await raw();
ok('K: aspirin substituents without the mouse', lab(s)==='COOH:1 OAc:1' && s.atoms.length===8, [lab(s),s.atoms.length]);

// A hub with four bonded neighbors, then two arrow assignments.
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

// ---- 2. A typed run is a tree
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
  const angs = nbs(s,c).map(id => { const q = s.atoms.find(a=>a.id===id), cc = s.atoms.find(a=>a.id===c); return Math.round(Math.atan2(q.py-cc.py,q.px-cc.px)*180/Math.PI); }).sort((x,y)=>x-y);
  const gaps = angs.map((a,i)=>((angs[(i+1)%3]-a)+360)%360);
  ok('back free: Space =o Space ome writes an ester on the carbonyl carbon', o.deg===1 && ome.deg===1 && nbs(s,ome.id)[0]===c && s.atoms.find(a=>a.id===c).deg===3 && gaps.every(g=>g===120), [lab(s),gaps]); }

{ const { g0 } = await fresh(); await keys([' ','=','o',' ','o','m','e','Enter']); s = await raw();
  const n0 = s.atoms.length; await undo(); s = await raw();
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

{ const { g0, gf } = await fresh();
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

// ---- 3. Text or structure
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','h','Enter']); s = await raw();
  ok('ph tab: Space ph comes out as text first', lab(s)==='Ph:1' && s.atoms.length===3, [lab(s),s.atoms.length]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','h','Tab','Enter']); s = await raw();
  ok('ph tab: one Tab turns it into the ring', s.rings.join()==='6' && s.atoms.length===8 && lab(s)==='', [s.rings,s.atoms.length,lab(s)]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','h','Tab','Tab','Enter']); s = await raw();
  ok('ph tab: a second Tab returns to text', lab(s)==='Ph:1' && s.atoms.length===3, [lab(s),s.atoms.length]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','y','Enter']); s = await raw();
  ok('ph tab: Space py comes out as the ring first', s.rings.join()==='6' && lab(s)==='N:2', [s.rings,lab(s)]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','y']); await shift('Tab'); await keys(['Enter']); s = await raw();
  ok('ph tab: Shift+Tab on py gives the text Py', lab(s)==='Py:1' && s.atoms.length===3, [lab(s),s.atoms.length]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','i','n','d','o','l','e','Enter']); s = await raw();
  ok('ph tab: indole attaches at position 1 first', lab(s)==='N:3' && s.atoms.length===11, [lab(s),s.atoms.length]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','i','n','d','o','l','e','Tab','Tab','Enter']); s = await raw();
  const n = s.atoms.find(a=>a.label==='N'), ringAtom = nbs(s,g0.id).find(id=>id!==s.atoms[1].id);
  const viaC2 = nbs(s,ringAtom).some(id => id!==g0.id && nbs(s,id).includes(n.id) && s.atoms.find(a=>a.id===id).deg===2);
  ok('ph tab: two Tabs reach position 3', n.deg===2 && !nbs(s,ringAtom).includes(n.id) && viaC2 && s.atoms.find(a=>a.id===ringAtom).deg===3, [n.deg,ringAtom,viaC2]); }
{ const g0 = await placeBond(); await move(g0.x,g0.y); await keys([' ','p','y','Enter']); s = await raw();
  const n = s.atoms.find(a=>a.label==='N'), ringAtom = nbs(s,g0.id).find(id=>id!==s.atoms[1].id);
  ok('ph tab: py attaches at position 2 first', nbs(s,ringAtom).includes(n.id), [ringAtom,n.id]); }
} catch (e) { res.push('FAIL threw ' + String(e) + ' ' + (e.stack||'').split('\n')[1]); }
res.push('errors ' + JSON.stringify(errs));
await p.shot({type:"jpeg",maxEdge:960,quality:85});
return res.join('\n');
