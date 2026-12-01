  applyDesktopAppearance(appearance) {
    this.desktopScene = appearance.scene;
    this.PAL[15] = ['自選三色', ...appearance.custom];
    this.setState({ palette: appearance.palette }, () => {
      if (this.state.mode === 'poster') this.buildPoster();
    });
  }

  drawDesktopScene(g, B, now, st) {
    const letters = st.letters.filter(l => l.ch !== ' ' && Number.isFinite(l.tx) && Number.isFinite(l.y) && !l.dead);
    if (!letters.length) return;
    const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
    const t = reduce ? 0 : now / 1000;
    const S = st.S;
    const cx = this.W * 0.5;
    const cy = this.H * 0.5;
    const extent = letters.reduce((width,l) => Math.max(width, Math.abs(l.tx-cx)+l.tw*.5), 0);
    const radius = Math.min(this.W*.46, Math.max(S*1.9,extent+S*.30));
    const at = (x, y) => [cx + x * radius, cy + y * S];
    const reveal = Math.max(0, Math.min(1, (now - letters[0].birth) / 800));
    const mx = this.mx == null || reduce ? 0 : (this.mx - cx) / this.W;
    const C = st.C;
    const rng = this.rng(letters.reduce((s,l) => Math.imul(s, 31) + l.ch.codePointAt(0), 17));
    const shape = (color, alpha, path, stroke) => {
      g.save();
      g.globalAlpha = alpha * reveal;
      g.beginPath(); path();
      if (stroke) { g.strokeStyle = color; g.lineWidth = stroke; g.lineCap = 'round'; g.stroke(); }
      else { g.fillStyle = color; g.fill(); }
      g.restore();
    };
    const p = (x,y,move = false) => move ? g.moveTo(...at(x,y)) : g.lineTo(...at(x,y));
    const curve = (...v) => g.bezierCurveTo(...at(v[0],v[1]), ...at(v[2],v[3]), ...at(v[4],v[5]));
    const oval = (x,y,rx,ry,color,alpha,angle=0) => shape(color,alpha,() => {
      g.ellipse(...at(x,y),rx*S,ry*S,angle,0,Math.PI*2);
    });
    const rect = (x,y,w,h,color,alpha) => {
      const [px,py] = at(x,y);
      shape(color,alpha,() => g.rect(px,py,w*S,h*S));
    };
    const tower = (x, base, w, h, style, color, alpha, lights) => {
      const [px,py] = at(x,base);
      const top = py-h*S, left = px-w*S/2, right = px+w*S/2;
      shape(color,alpha,() => {
        g.moveTo(left,py); g.lineTo(left,top+w*S*0.24);
        if (style===0) { g.lineTo(px,top); g.lineTo(right,top+w*S*0.24); }
        else if (style===1) { g.lineTo(left+w*S*0.20,top+w*S*0.24); g.lineTo(left+w*S*0.20,top); g.lineTo(px+w*S*0.28,top); g.lineTo(px+w*S*0.28,top+w*S*0.24); g.lineTo(right,top+w*S*0.24); }
        else if (style===3) { g.quadraticCurveTo(px,top-w*S*.29,right,top+w*S*.24); }
        else { g.lineTo(left,top); g.lineTo(right,top); }
        g.lineTo(right,py); g.closePath();
      });
      if (style===2) shape(C.text,alpha*0.66,() => {
        g.moveTo(px,top); g.lineTo(px,top-S*0.13);
      },Math.max(1,S*0.007));
      if (!lights) return;
      for (let row=0; row<Math.floor(h/0.10); row++) {
        for (let col=0; col<3; col++) {
          const seed = rng();
          if (seed<0.32) continue;
          const xx = left+w*S*(0.17+col*0.25), yy = top+S*(0.11+row*0.09);
          if (yy >= py-S*0.025) continue;
          shape(seed>0.42?C.red:C.text,alpha*(0.55+0.20*Math.sin(seed*21+t*0.65)),() => {
            g.rect(xx,yy,Math.max(1,w*S*0.10),Math.max(1,S*0.019));
          });
        }
      }
    };

    if (this.desktopScene === 'city') {
      oval(0.39+mx*0.09,-0.99,0.30,0.30,C.red,0.30);
      oval(0.39+mx*0.06,-0.99,0.20,0.20,C.red,0.72);
      shape(C.blue,0.17,() => {
        p(-1,0.05,true); curve(-0.82,-0.55,-0.57,-0.42,-0.43,-0.72);
        curve(-0.12,-0.97,0.23,-0.46,0.48,-0.58); curve(0.66,-0.72,0.87,-0.43,1,0.05); g.closePath();
      });
      const density = Math.min(100, Math.max(17, Math.ceil(radius / Math.max(8,S*.082))));
      const skylineHeight = Math.max(1,Math.min(1.75,this.H*.16/S));
      for (let i=0;i<density;i++) {
        const step=1.76/density, xx=-.88+i*step+(rng()-.5)*step*.54;
        const width=step*radius/S*(.88+rng()*.52);
        tower(xx+mx*.10,.18,width,(.35+rng()*.48)*skylineHeight,i%3,C.blue,.27,false);
      }
      const blocks = Math.min(48,Math.max(8,Math.ceil(density*.51)));
      for (let i=0;i<blocks;i++) {
        const step=1.62/blocks, x=-.81+step*(i+.5);
        const width=step*radius/S*(.72+rng()*.42);
        const roof=i%7===0?3:i%3, height=(.42+rng()*.63)*skylineHeight;
        tower(x+mx*.18,.30,width,height,roof,C.blue,.65+rng()*.22,true);
      }
      for (const l of letters.slice(0,60)) {
        const ink = this.glyphRooftop(l,S,0);
        if (!ink) continue;
        const x=(ink.x-cx)/radius, top=(ink.y-cy)/S;
        const width=Math.max(.065,Math.min(.21,l.tw/S*.24));
        tower(x-width*.30*S/radius,top+.04,width,.15+rng()*.18,1,C.blue,.86,true);
        tower(x+width*.52*S/radius,top+.04,width*.65,.12+rng()*.20,0,C.red,.64,false);
      }
      shape(C.red,0.76,() => {
        p(-0.87,.43,true); curve(-.60,.35,-.44,.38,-.17,.43); curve(.18,.50,.50,.36,.88,.43);
      },Math.max(1,S*.017));
      for (const x of [-.66,-.46,.48,.68]) {
        shape(C.blue,0.64,() => {p(x,.43,true); p(x,.61);},Math.max(1,S*.018));
      }
      for (const x of [-.59,.56]) {
        shape(C.blue,.59,() => {
          p(x-.12,.54,true);p(x-.12,.22);p(x+.12,.22);p(x+.12,.54);
          p(x-.12,.42,true);curve(x-.05,.31,x+.05,.31,x+.12,.42);
        },Math.max(1,S*.009));
      }
      const cars = (t*0.067%1)*1.55-.79;
      rect(cars,.395,.14,.037,C.text,.84);
      rect(cars+.16*S/radius,.395,.11,.037,C.red,.80);
      for (let i=0;i<22;i++) {
        const x=rng()*1.7-.85, y=.50+rng()*.14, len=.015+rng()*.08;
        shape(i%3?C.blue:C.red,.12+rng()*.15,() => {p(x,y,true);p(x+len,y);},Math.max(1,S*.008));
      }
    } else {
      for (const [x,y,rx,ry,color] of [[-.28,.02,.98,.58,C.blue],[.28,.44,.99,.46,C.red]]) {
        g.save();g.translate(...at(x,y));g.scale(Math.max(S,rx*radius),ry*S);
        const glow=g.createRadialGradient(0,0,0,0,0,1);
        glow.addColorStop(0,color+'33');glow.addColorStop(1,color+'00');
        g.fillStyle=glow;g.fillRect(-1,-1,2,2);g.restore();
      }
      for(let i=0;i<36;i++) {
        const x=rng()*1.95-.975,y=rng()*1.25-.65,r=.004+rng()*.010;
        oval(x+mx*.05,y,r,r,i%4===0?C.red:C.text,.12+rng()*.28+.06*Math.sin(t+i));
      }
    }

    if (this.desktopScene==='city') this.recedeCityBehindType(g,letters,S,C);
    if (this.desktopScene==='stars') this.drawToyMobile(g,now,st,letters,reduce);
    for (const l of letters) B.text(l.ch, l.x, l.y, S, C.text);
    if (this.desktopScene==='city') {
      this.drawRooftopBridges(g,now,st,letters,reduce);
      this.drawLivingLetters(g,now,st,letters,reduce);
    }
    if (!reduce && this.desktopScene==='city') this.drawSceneVisitor(g,now,st,at,reveal);
  }

  recedeCityBehindType(g, letters, size, colors) {
    const luma=color=>{
      const rgb=Number.parseInt(color.slice(1),16);
      const linear=v=>v<=.04045?v/12.92:Math.pow((v+.055)/1.055,2.4);
      return linear(((rgb>>16)&255)/255)*.2126+linear(((rgb>>8)&255)/255)*.7152+linear((rgb&255)/255)*.0722;
    };
    const text=luma(colors.text), city=luma(colors.blue);
    const contrast=(Math.max(text,city)+.05)/(Math.min(text,city)+.05);
    const amount=contrast<2.6?.68:contrast<4?.43:.19;
    const lines=new Map();
    for(const letter of letters) {
      const range=lines.get(letter.line);
      const low=letter.x-letter.tw*.5, high=letter.x+letter.tw*.5;
      if(range) {range.low=Math.min(range.low,low);range.high=Math.max(range.high,high);}
      else lines.set(letter.line,{low,high,baseline:letter.y});
    }
    for(const range of lines.values()) {
      const w=range.high-range.low;
      const taper=Math.min(size*.40,w*.13);
      const opacity=q=>Math.round(255*q*amount).toString(16).padStart(2,'0');
      const y=range.baseline, top=y-size*.73, bottom=y+size*.19;
      const middle=(range.high+range.low)/2;
      g.save();
      // A wash of the selected background changes the buildings, leaving type untouched.
      g.translate(middle,y-size*.30);
      g.scale(Math.max(1,w*.58+taper),Math.max(1,(bottom-top)*.75));
      const wash=g.createRadialGradient(0,0,0,0,0,1);
      wash.addColorStop(0,colors.vein+opacity(1));
      wash.addColorStop(.52,colors.vein+opacity(.88));
      wash.addColorStop(.82,colors.vein+opacity(.36));
      wash.addColorStop(1,colors.vein+'00');
      g.fillStyle=wash; g.fillRect(-1,-1,2,2);
      g.restore();
    }
  }

  drawSceneVisitor(g, now, st, at, alpha) {
    const flight = (now / 1000 % 23) / 23;
    let [x,y] = at(-1.28+flight*2.56,-.89+Math.sin(flight*7)*.27);
    const visit = this.desktopVisit;
    let arrival = 0;
    if (visit && now - visit.time < 3900) {
      const elapsed = now-visit.time;
      arrival = Math.min(1,Math.max(0,elapsed/850),Math.max(0,(3900-elapsed)/1200));
      const ease = arrival*arrival*(3-2*arrival);
      x += (visit.x-x)*ease; y += (visit.y-y)*ease;
    }
    const S = Math.max(7,st.S*.075);
    const flap = arrival > .99 ? .25 : Math.sin(now*.019)*.32;
    g.save();g.translate(x,y);g.scale(S,S);g.globalAlpha=alpha*.95;
    g.fillStyle = st.C.text; g.strokeStyle = st.C.text; g.lineWidth=.075;g.lineCap='round';
      g.beginPath();
      g.moveTo(-.95,-.1-flap);g.quadraticCurveTo(-.57,-.54-flap,-.06,.05);
      g.quadraticCurveTo(.41,-.45-flap,.84,-.17-flap);
      g.quadraticCurveTo(.42,-.15-flap,.14,.25);g.lineTo(-.20,.28);
      g.quadraticCurveTo(-.60,-.13-flap,-.95,-.1-flap);g.closePath();g.fill();
      g.fillStyle=st.C.red;g.beginPath();g.moveTo(.16,.06);g.lineTo(.60,.14);g.lineTo(.16,.22);g.closePath();g.fill();
    g.restore();
  }

  glyphProfile(character) {
    if (!this.roofProfiles) this.roofProfiles = new Map();
    let profile=this.roofProfiles.get(character);
    if (!profile) {
      if (!this.roofCanvas) this.roofCanvas = document.createElement('canvas');
      const canvas=this.roofCanvas, em=96, baseline=116, mid=88;
      canvas.width=176; canvas.height=144;
      const ctx=canvas.getContext('2d',{willReadFrequently:true});
      ctx.font=`700 ${em}px ${this.F}`;
      ctx.textAlign='center'; ctx.textBaseline='alphabetic';
      ctx.fillText(character,mid,baseline);
      const pixels=ctx.getImageData(0,0,canvas.width,canvas.height).data;
      const roof=[], floor=[];
      for (let col=0;col<canvas.width;col++) {
        let first=-1,last=-1;
        for (let y=0;y<canvas.height;y++) {
          if (pixels[(y*canvas.width+col)*4+3]<=155) continue;
          if (first<0) first=y;
          last=y;
        }
        if (first>=0) { roof.push([col-mid,first-baseline]); floor.push([col-mid,last-baseline]); }
      }
      profile={roof,floor,em};
      if (this.roofProfiles.size>=220) this.roofProfiles.clear();
      this.roofProfiles.set(character,profile);
    }
    return profile;
  }

  glyphRooftop(letter, size, offset) {
    const profile=this.glyphProfile(letter.ch);
    if (!profile.roof.length) return null;
    const roughX = offset*profile.em;
    const points=profile.roof;
    let high=points.findIndex(point=>point[0]>=roughX);
    if(high<0) high=points.length-1;
    const b=points[high], a=points[Math.max(0,high-1)];
    const span=b[0]-a[0];
    let x=b[0],y=b[1];
    if(span>0 && roughX>a[0] && Math.abs(b[1]-a[1])<=6) {
      x=Math.min(b[0],roughX);
      y=a[1]+(b[1]-a[1])*(x-a[0])/span;
    } else if(Math.abs(a[0]-roughX)<Math.abs(b[0]-roughX)) {
      [x,y]=a;
    }
    return {x:letter.x+size*x/profile.em, y:letter.y+size*y/profile.em};
  }

  drawLivingLetters(g, now, st, letters, reduce) {
    const S=st.S;
    if (S<11) return;
    const scene=this.desktopScene, t=reduce?0:now/1000, C=st.C;
    const step=Math.max(1,Math.ceil(letters.length/20));
    for (let index=0;index<letters.length;index+=step) {
      const l=letters[index];
      const seed=this.rng(Math.imul(l.ch.codePointAt(0)+31,7919)+l.id*431);
      const phase=seed()*Math.PI*2;
      const age=Math.max(0,Math.min(1,(now-l.birth-200)/600));
      if (!age) continue;
      const width=Math.min(.27,Math.max(.07,l.tw/S*.32));
      const action=(index+Math.floor(seed()*3))%4;
      const encounter=(1+Math.sin(t*.81+phase))*.5;
      const meet=encounter*encounter*(3-2*encounter);
      const greeting=action===1 && meet>.68 && meet<.92;
      const offset=action===1 ? -width*(.32+.50*(1-meet)) : action===2 ? width*.41 : Math.sin(t*(action===3?.83:.55)+phase)*width;
      const anchor=this.glyphRooftop(l,S,offset);
      if (!anchor) continue;
      const u=Math.max(7,Math.min(26,S*.137));
      g.save();
      g.globalAlpha=age;
      if (scene==='city') {
        const visit=this.desktopVisit;
        const wave=visit && now-visit.time<3200 && Math.hypot(anchor.x-visit.x,anchor.y-visit.y)<Math.max(S*.55,30);
        this.drawRooftopPerson(g,anchor.x,anchor.y,u,t,phase,action,C,wave || greeting,false,meet);
        if (action===1) {
          const other=this.glyphRooftop(l,S,width*(.32+.49*(1-meet)));
          if (other && Math.abs(other.x-anchor.x)>u*.19) {
            this.drawRooftopPerson(g,other.x,other.y,u*.90,t,phase+1.1,1,C,greeting,true,meet);
          }
        }
      } else if (scene==='garden' && (index%3===0 || letters.length<=2)) {
        const pitch=reduce?0:Math.sin(t*.79+phase), swing=reduce?0:Math.cos(t*1.10+phase);
        this.drawGardenBee(g,anchor.x+pitch*u*.95,anchor.y-u*(1.55+swing*.56),u*.60,t,phase,C,reduce);
      }
      g.restore();
    }
  }

  drawRooftopPerson(g,x,y,u,t,phase,action,C,wave,mirror=false,meeting=0) {
    const stride=t*4.0+phase, moving=action===0 || (action===1 && meeting<.71);
    const bounce=moving?(1-Math.cos(stride*2))*.019:0;
    g.save(); g.translate(x,y-u*bounce); g.scale(u*(mirror?-1:1),u);
    g.lineCap='round';g.lineJoin='round';
    const segment=(color,width,points) => {
      g.strokeStyle=color;g.lineWidth=width;g.beginPath();
      points.forEach(([px,py],i)=>i?g.lineTo(px,py):g.moveTo(px,py));g.stroke();
    };
    const dot=(color,x,y,r) => {
      g.fillStyle=color;g.beginPath();g.arc(x,y,r,0,Math.PI*2);g.fill();
    };
    const leg=moving?Math.sin(stride)*.24:action===3?.22:.105;
    segment(C.blue,.12,[[0,-.37],[-leg*.7,-.14],[-leg,-.045]]);
    segment(C.text,.095,[[0,-.37],[leg*.75,-.16],[leg,-.055]]);
    segment(C.red,.24,[[0,-.38],[.04,-.68]]);
    dot(C.text,.05,-.80,.105);
    segment(C.blue,.065,[[-.065,-.854],[.16,-.85]]);
    const hand = wave ? -.80-.12*Math.sin(stride*1.4) : action===2 ? -.57-.12*Math.sin(t*3+phase) : -.42;
    segment(C.text,.065,[[.035,-.64],[.17,-.53],[action===2?.36:.25,hand]]);
    segment(C.blue,.065,[[.02,-.64],[-.13,-.55],[-.16+(moving?leg*.4:0),-.48]]);
    if(action===3) {
      segment(C.red,.065,[[-.34,-.037],[.34,-.037]]);
      dot(C.blue,-.22,.025,.055);dot(C.blue,.22,.025,.055);
    }
    if(action===2) {
      segment(C.blue,.055,[[.38,-.045],[.49,-.52],[.65,-.045]]);
      g.fillStyle=C.text;g.fillRect(.33,-.73,.29,.25);
      segment(C.red,.038,[[.37,-.56],[.44,-.63],[.54,-.56]]);
    }
    if(action===1 && meeting>.87 && !mirror) {
      g.fillStyle=C.text;g.beginPath();g.roundRect(.13,-1.22,.48,.22,.08);g.fill();
      dot(C.blue,.24,-1.11,.023);dot(C.blue,.36,-1.11,.023);dot(C.blue,.48,-1.11,.023);
    }
    g.restore();
  }

  drawRooftopBridges(g, now, st, letters, reduce) {
    const S=st.S, C=st.C;
    g.save();
    g.lineCap='round';
    for (let i=1;i<letters.length;i++) {
      if (i%4!==1 || letters[i].line!==letters[i-1].line) continue;
      const l=letters[i-1], r=letters[i];
      const a=this.glyphRooftop(l,S,Math.min(.28,l.tw/S*.31));
      const b=this.glyphRooftop(r,S,-Math.min(.28,r.tw/S*.31));
      if (!a || !b || b.x-a.x<S*.055 || b.x-a.x>S*.48 || Math.abs(a.y-b.y)>S*.23) continue;
      const lift=Math.min(14,S*.083), width=b.x-a.x;
      const deck = q => a.y+(b.y-a.y)*q-lift*Math.sin(Math.PI*q);
      g.globalAlpha=.70;g.strokeStyle=C.blue;g.lineWidth=Math.max(1,S*.018);
      g.beginPath();
      for (let j=0;j<=14;j++) {
        const q=j/14;
        if(j)g.lineTo(a.x+q*width,deck(q));else g.moveTo(a.x,deck(0));
      }
      g.stroke();
      g.strokeStyle=C.red;g.lineWidth=Math.max(1,S*.008);
      g.beginPath();
      for(let j=1;j<5;j++) {
        const q=j*.2,x=a.x+q*width,y=deck(q);
        g.moveTo(x,y);g.lineTo(x,y-lift*.55);
      }
      g.stroke();
      const phase=reduce?.42:(now*.000097+i*.137)%1;
      const q=phase<.5?phase*2:2-phase*2;
      g.globalAlpha=.96;
      this.drawRooftopPerson(g,a.x+q*width,deck(q),Math.max(6,Math.min(21,S*.10)),reduce?0:now/1000,i,0,C,false,phase>=.5);
    }
    g.restore();
  }

  drawToyMobile(g, now, st, letters, reduce) {
    const C=st.C, S=st.S;
    if(S<11) return;
    const t=reduce?0:now/1000;
    const skip=Math.max(1,Math.ceil(letters.length/22));
    const mix=(a,b,q)=>{
      const m=[a,b].map(x=>Number.parseInt(x.slice(1),16));
      const hex=(value)=>value.toString(16).padStart(2,'0');
      return '#'+[16,8,0].map(k=>hex(Math.round((1-q)*((m[0]>>k)&255)+q*((m[1]>>k)&255)))).join('');
    };
    const toys=[];
    for(let i=0;i<letters.length;i+=skip) {
      const l=letters[i], outline=this.glyphProfile(l.ch).floor;
      if(outline.length<2) continue;
      const density=letters.length<=4?4:letters.length<=12?3:2;
      const seed=this.rng(l.id*6217+l.ch.codePointAt(0)*8191);
      const age=Math.max(0,Math.min(1,(now-l.birth)/800));
      for(let j=0;j<density;j++) {
        const q=(j+.35+seed()*.30)/density;
        const point=outline[Math.floor(q*(outline.length-1))];
        const anchor={x:l.x+point[0]*S/96,y:l.y+point[1]*S/96};
        const radius=Math.max(4,Math.min(25,S*(.040+seed()*.027+(j%2)*.022)));
        const hang=Math.max(radius*2.4,S*(.14+seed()*.14+(j%2)*.16));
        const row=(j+i)%3;
        const tone=[mix('#FFD78A',C.red,.28),mix('#BDDAFF',C.blue,.26),mix('#FFC1D8',C.red,.30)][row];
        toys.push({anchor,radius,hang,tone,age,phase:seed()*Math.PI*2,seed:seed(),row});
      }
    }
    toys.sort((a,b)=>a.radius-b.radius);
    for(const toy of toys) {
      const {anchor:a,radius:r,hang,tone,age,phase,row}=toy;
      const v=this.desktopVisit;
      const clickAge=v?(now-v.time)/1000:100;
      const clicked=!reduce && clickAge>=0 && clickAge<3.5 && Math.abs(v.x-a.x)<S*.40
            && Math.abs(v.y-a.y)<Math.max(S*.84,hang*1.3);
      const swing=reduce?0:(.052+toy.seed*.067)*Math.sin(t*1.6+phase);
      const kick=clicked?.29*Math.exp(-clickAge*1.20)*Math.sin(clickAge*8):0;
      const angle=swing+kick;
      const length=hang*(.34+.66*age);
      const x=a.x+Math.sin(angle)*length,y=a.y+Math.cos(angle)*length;
      g.save();g.globalAlpha=age*(.70+row*.10);
      g.lineCap='round';
      g.strokeStyle=mix(C.text,tone,.31);g.lineWidth=Math.max(.75,S*.005);
      g.beginPath();g.moveTo(a.x,a.y-1);
      g.quadraticCurveTo((a.x+x)/2+angle*hang*.13,a.y+length*.55,x,y-r*.68);g.stroke();
      for(const q of [.30,.64]) {
        g.fillStyle=q>.5?tone:mix(C.text,tone,.48);
        g.beginPath();g.arc(a.x+(x-a.x)*q,a.y+(y-a.y)*q,Math.max(1.1,r*(q>.5?.16:.11)),0,Math.PI*2);g.fill();
      }
      g.translate(x,y);g.rotate(-angle*.62+phase*.027);g.scale(r,r);
      const point=(k,scale)=> {
        const angle=(k/10)*2*Math.PI-Math.PI/2;
        const radius=(k%2===0 ? 1 : .52)*scale;
        return [Math.cos(angle)*radius,Math.sin(angle)*radius];
      };
      const drawShape=scale=>{
        g.beginPath();
        for(let k=0;k<10;k++){
          const v=point(k,scale);
          if(k===0)g.moveTo(...v);else g.lineTo(...v);
        }
        g.closePath();
      };
      g.lineJoin='round';
      g.fillStyle=mix(tone,C.vein,.41);
      g.save();g.translate(.06,.11);drawShape(.98);g.fill();g.restore();
      g.fillStyle=tone;g.strokeStyle=mix(tone,C.blue,.32);g.lineWidth=.12;
      drawShape(1);g.stroke();g.fill();
      g.strokeStyle=mix(tone,'#FFFFFF',.61);g.lineWidth=.064;
      g.setLineDash([.13,.12]);drawShape(.76);g.stroke();g.setLineDash([]);
      if(row!==1 && r>=8){
        g.fillStyle=mix(tone,'#413352',.73);
        for(const dot of [-.17,.17]){g.beginPath();g.arc(dot,.015,.046,0,Math.PI*2);g.fill();}
        g.strokeStyle=mix(tone,'#413352',.70);g.lineWidth=.052;
        g.beginPath();g.moveTo(-.068,.16);g.quadraticCurveTo(0,.235,.068,.16);g.stroke();
      }
      g.restore();
    }
  }

  drawGardenBee(g,x,y,u,t,phase,C,reduce) {
    const flap=reduce?.18:Math.abs(Math.sin(t*16+phase))*.23;
    g.save();g.translate(x,y);g.scale(u,u);
    g.fillStyle=C.text;g.beginPath();
    g.ellipse(-.16,-.24,.21,.1+flap,-.52,0,Math.PI*2);
    g.ellipse(.13,-.27,.23,.1+flap,-.20,0,Math.PI*2);g.fill();
    g.fillStyle=C.red;g.beginPath();g.ellipse(0,0,.35,.22,-.10,0,Math.PI*2);g.fill();
    g.strokeStyle=C.text;g.lineWidth=.064;
    g.beginPath();g.moveTo(-.11,-.19);g.quadraticCurveTo(-.06,0,-.11,.19);
    g.moveTo(.04,-.20);g.quadraticCurveTo(.10,0,.04,.18);g.stroke();
    g.restore();
  }
