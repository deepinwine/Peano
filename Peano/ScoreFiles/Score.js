"use strict";
const get = id => document.getElementById(id);
const page=get('page'), paper=get('paper'), shades=get('shades'),front=get('front');
let doc=null, view=null, osmd=null, bars=[], cursor, task=0, queued=false, busy=false, viewport='',lastFollow='',lastPaint={},lastStyle='';
const notify = value => window.webkit?.messageHandlers?.peano?.postMessage(value);
function box(layer,cls,left,top,width,height) {
  const d=document.createElement('div');
  d.className=cls;
  d.style.left=left+'px'; d.style.top=top+'px';
  if (width) d.style.width=width+'px';
  if (height) d.style.height=height+'px';
  layer.append(d); return d;
}
function bounds(el,origin) {
  if(!el) return null;
  const r=el.getBoundingClientRect();
  if(r.width<0.5 || r.height<0.5) return null;
  return {left:r.left-origin.left,top:r.top-origin.top,right:r.right-origin.left,bottom:r.bottom-origin.top,width:r.width,height:r.height};
}
function mapGraphic() {
  const origin=page.getBoundingClientRect();
  const list=osmd.GraphicSheet.MeasureList;
  const data=[];
  for(let index=0;index<list.length;index++){
    let left=1e9,top=1e9,bottom=0,right=0,staffNo=0;
    const targets={},staves=[];
    for(const m of list[index] || []) {
      staffNo++;
      const g=m?.getSVGGElement?.();
      const stave=g?.querySelector('.vf-stave');
      let frame=bounds(stave,origin)||bounds(g,origin);
      if(!frame) continue;
      const lines=Array.from(stave?.querySelectorAll('path,line')||[]).map(e=>e.getBoundingClientRect()).filter(r=>r.width>frame.width*.7 && r.height<3);
      if(lines.length>=5) {
        frame.top=Math.min(...lines.map(r=>r.top-origin.top));
        frame.bottom=Math.max(...lines.map(r=>r.bottom-origin.top));
      }
      left=Math.min(left,frame.left);right=Math.max(right,frame.right);
      top=Math.min(top,frame.top);bottom=Math.max(bottom,frame.bottom);
      staves.push({el:g,staffNo});
      for(const entry of (m.staffEntries||[])) {
        const tick=Math.round((entry.relInMeasureTimestamp?.RealValue||0)*40320);
        for(const voice of (entry.graphicalVoiceEntries||[])) {
          for(const n of (voice.notes||[])) {
            if (n.sourceNote?.isRest?.()) continue;
            let heads=[];
            try{ heads=n.getNoteheadSVGs?.()||[]; }catch{}
            if(!heads.length) {
              const ng=n.getSVGGElement?.();
              heads=[...(ng?.querySelectorAll('.vf-notehead')||[])];
              if(!heads.length && ng) heads=[ng];
            }
            for(const node of heads) {
              const b=bounds(node,origin);if(!b)continue;
              const x=(b.left+b.right)/2;
              if(!targets[tick]) targets[tick]={x,nodes:[]};
              if(!targets[tick].nodes.some(n=>n.node===node))targets[tick].nodes.push({node,staffNo});
            }
          }
        }
      }
    }
    if(left>right) continue;
    const pad=Math.min(19,Math.max(11,0.115*(bottom-top)));
    const y=Math.max(14,top-pad),height=bottom-y+pad;
    const band=box(shades,'shade',left+1,y,right-left-2,height);
    const label=box(front,'label',left+3,Math.max(0,y-18),0,17);
    label.textContent=String(index+1);
    data[index]={index,left,top:y,right,bottom:y+height,targets,staves,band,label};
  }
  if(!data.length) throw new Error('没有可显示的谱行');
  bars=data;
  cursor=box(shades,'cursor',0,0,0,60);
  cursor.hidden=true;
  const first=bars.find(Boolean);
  const trim=Math.max(-44,Math.min(86,first.top-24));
  if(Math.abs(trim)>2) {
    paper.style.marginTop=(-trim)+'px';
    for(const b of bars) if(b) {
      b.top-=trim;b.bottom-=trim;
      b.band.style.top=b.top+'px';b.label.style.top=Math.max(0,b.top-18)+'px';
    }
  }
  const last=bars.filter(Boolean).at(-1);
  const margin=innerHeight<250 ? Math.max(25,innerHeight-(last.bottom-last.top)-25) : 25;
  page.style.height=Math.ceil(Math.max(innerHeight,last.bottom+margin))+'px';
  notify({event:'ready',bars:bars.length,notes:bars.reduce((s,b)=>s+Object.keys(b?.targets||{}).length,0)});
}
function tint(target,hex,hand) {
  if(!target)return;
  for(const item of target.nodes) {
    const visible=hand===0||item.staffNo===hand;
    const fill=visible ? hex:'';
    const nodes=[item.node,...item.node.querySelectorAll('path,ellipse,use')];
    for(const node of nodes) {
      if(node.getAttribute('fill')!=='none')node.style.fill=fill;
      if(node.hasAttribute('stroke') && node.getAttribute('stroke')!=='none')node.style.stroke=fill;
    }
  }
}
const tones={good:'#108671',bad:'#c84b3d',off:'#ba751d',skip:'#8c928d'};
function paint(force=false) {
  if(!view || !bars.length || !cursor)return;
  const s=view;
  const theme=[s.bar,s.first,s.last,s.hand,doc.excluded.join('.')].join(':');
  if(theme!==lastStyle||force) {
    for(const b of bars)if(b) {
      const skip=doc.excluded.includes(b.index),inactive=b.index<s.first||b.index>s.last;
      const state=skip?' hidden':b.index===s.bar?' active':inactive?' faded':'';
      b.band.className='shade'+state; b.label.className='label'+state;
      for(const staff of b.staves) staff.el.style.opacity=skip?'.46':inactive?'.39':s.hand&&s.hand!==staff.staffNo?'.29':'1';
    }
    lastStyle=theme;force=true;
  }
  const colors=Object.assign({},s.marks);
  const b=bars[s.bar],t=b?.targets[s.tick];
  if(b && s.tick>=0 && t) {
    colors[s.bar+'-'+s.tick]='current';
    cursor.hidden=false;cursor.style.left=t.x+'px';
    cursor.style.top=b.top+'px';cursor.style.height=(b.bottom-b.top)+'px';
  } else cursor.hidden=true;
  for(const key of new Set([...Object.keys(colors),...Object.keys(lastPaint)])) {
    if(!force && lastPaint[key]===colors[key]) continue;
    const [i,offset]=key.split('-');
    tint(bars[i]?.targets[offset],colors[key]==='current'?'#026f5d':tones[colors[key]]||'',s.hand);
  }
  lastPaint=colors;
  if(b && lastFollow!==s.bar+':'+s.token) {
    lastFollow=s.bar+':'+s.token;
    const top=scrollY,bottom=top+innerHeight;
    if(b.top<top+16 || b.bottom>bottom-8 || force && s.jump) {
      window.scrollTo({top:Math.max(0,b.top-25),behavior:force&&s.jump?'instant':'smooth'});
    }
  }
}
function schedule() {
  if(!doc || !view || !paper.clientWidth) return;
  if(busy){queued=true;return;}
  clearTimeout(task);task=setTimeout(render,18);
}
async function render() {
  if(!doc||!view||!paper.clientWidth)return;
  busy=true;
  const here=doc;
  try {
    const w=page.clientWidth,h=innerHeight;
    const wide=w>760 && w/h>2.12 && h>=250;
    // A short landscape viewport needs room for one complete grand staff including
    // the measure labels. The warning banner and the note editor also reduce its height.
    const short=h<250 && w>h*1.6;
    const base=short ? Math.min(1,Math.max(.48,(h-11)/189)) :
      wide ? Math.min(1.40,w/980,Math.max(.72,h/401)) : w<490 ? .9 : w<780 ? .96 : 1.04;
    const zoom=base*view.size;
    const n=Math.max(1,Math.min(4,Math.floor((w/zoom+54)/210)));
    const xml=doc.xml.replace(/<print new-page="yes"\/>/g,'').replace(/<measure number="(\d+)"[^>]*>/g,(tag,i)=>+i>1 && (+i-1)%n===0 ? tag+'<print new-system="yes"/>':tag);
    const options={backend:'svg',autoResize:false,disableCursor:true,drawTitle:false,drawCredits:false,
      drawComposer:false,drawSubtitle:false,drawPartNames:false,drawPartAbbreviations:false,drawMeasureNumbers:false,
      newSystemFromXML:true,newPageFromXML:false,stretchLastSystemLine:true,autoBeam:true,drawMetronomeMarks:false,
      autoGenerateMultipleRestMeasuresFromRestMeasures:false,defaultColorMusic:'#20332f',
      defaultColorNotehead:'#172823',defaultColorStem:'#20332f',defaultColorLabel:'#384e47',pageFormat:'Endless'};
    if(osmd) osmd.clear();
    paper.style.marginTop='0';page.style.height='auto';
    shades.replaceChildren();front.replaceChildren();paper.replaceChildren();bars=[];
    osmd=new opensheetmusicdisplay.OpenSheetMusicDisplay(paper,options);
    Object.assign(osmd.EngravingRules,{PageTopMargin:3.3,PageBottomMargin:2.0,PageLeftMargin:1.9,PageRightMargin:1.5,MinimumDistanceBetweenSystems:short ? 9.2 : 5.2});
    await osmd.load(xml);
    if(doc!==here){queued=true;return;}
    osmd.Zoom=zoom;osmd.render();
    lastStyle='';lastPaint={};lastFollow='';
    mapGraphic();get('message').hidden=true;
    viewport=w+':'+h;paint(true);
  } catch(e) {
    get('message').hidden=false;get('message').textContent='谱面排版失败，请尝试减小字号或重新校谱。';
    notify({event:'error',reason:String(e).slice(0,160)});
  } finally {busy=false;if(queued){queued=false;schedule()}}
}
window.Peano={
  load(data,state) {doc=data;view=state;schedule()},
  show(state) {const old=view;view=state;if(!old||Math.abs(old.size-view.size)>.001)schedule();else paint()}
};
window.addEventListener('resize',()=>{if(viewport!==page.clientWidth+':'+innerHeight)schedule()});
function barAt(e) {
  const p=page.getBoundingClientRect(),x=e.clientX-p.left,y=e.clientY-p.top;
  return bars.find(b=>b && x>=b.left-1 && x<=b.right+1 && y>=b.top-18 && y<=b.bottom+4);
}
let down=null,moved=false;
page.addEventListener('pointerdown',e=>{const b=barAt(e);down=b?{i:b.index,x:e.clientX,y:e.clientY}:null;moved=false});
page.addEventListener('pointermove',e=>{
  if(!down)return;
  const next=barAt(e);
  if(Math.abs(e.clientX-down.x)>14 && next){
    moved=true;
    for(const b of bars) if(b)b.band.classList.toggle('range',b.index>=Math.min(next.index,down.i)&&b.index<=Math.max(next.index,down.i));
  }
});
page.addEventListener('pointercancel',()=>{down=null;paint(true)});
page.addEventListener('pointerup',e=>{
  if(!down)return;
  const b=barAt(e),start=down;down=null;paint(true);
  if(!b)return;
  if(moved && b.index!==start.i) {notify({event:'range',first:Math.min(b.index,start.i),last:Math.max(b.index,start.i)});return;}
  if(Math.abs(e.clientY-start.y)>14)return;
  const x=e.clientX-page.getBoundingClientRect().left;
  const tick=Object.keys(b.targets).sort((a,c)=>Math.abs(b.targets[a].x-x)-Math.abs(b.targets[c].x-x))[0];
  notify({event:'select',bar:b.index,tick:Number(tick||0)});
});
