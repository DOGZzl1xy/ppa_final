"use strict";
const $ = id => document.getElementById(id);
const data = JSON.parse($("data").textContent);
const roads = data.roads;
const byId = new Map(roads.map(d => [d.unit_id, d]));
const svg = $("canvas");
const clean = value => String(value ?? "").replace(/[&<>"]/g, c =>
  ({"&":"&amp;", "<":"&lt;", ">":"&gt;", '"':"&quot;"})[c]);
const title = s => clean(String(s || "").replaceAll("_"," ").toLowerCase()
  .replace(/\b[a-z]/g, a => a.toUpperCase()).replace(/\b(Kipp|Yes|Stem|Eop|Hs|Sla)\b/g, a => a.toUpperCase()));
const names = {forecast:"All-hours forecast", history_all:"Five years · all hours",
  history_school:"Five years · school window", school_model:"School-window forecast",
  drop_2020_21:"Forecast excluding 2020–21 targets"};
const colors = ["#92aeae","#247e7b","#d85829"];
let mode = "main", searching = false, chosen, rows, view;
const value = d => d.predicted_score;
const circle = (x,y,r,fill) => '<circle cx="'+x+'" cy="'+y+'" r="'+r+'" fill="'+fill+'"/>';
$("districts").innerHTML = data.districts.map(p =>
  '<path d="'+p+'" fill="#fbfbf5" stroke="#c0d0ce" stroke-width="1.8" fill-rule="evenodd"/>').join("");
$("roads").innerHTML = [...roads].reverse().map(d => {
  const k = value(d) >= 8 ? 2 : value(d) >= 3 ? 1 : 0;
  return '<path data-id="'+d.unit_id+'" d="'+d.path+'" fill="none" stroke="'+colors[k]+'" stroke-width="'+[2.7,4,5][k]+'"/>';
}).join("");
$("key").innerHTML = ["< 3","3 – < 8","8+"].map((s,i) =>
  '<span><i style="background:'+colors[i]+'"></i>'+clean(s)+'</span>').join("");
document.querySelector(".legend strong").textContent = "All streets · base score";
function topRows(){
  return data.variants.filter(d => d.scenario === mode && d.position <= 5)
    .map(d => ({...byId.get(d.unit_id), pos:d.position, v:d.scenario_value}));
}
function reset(){ view = {x:-25,y:-25,w:1050}; draw(); }
function draw(){
  svg.setAttribute("viewBox", [view.x,view.y,view.w,view.w].join(" "));
  const selected = byId.get(chosen);
  if (!selected) { $("pins").innerHTML = $("focus").innerHTML = ""; return; }
  const px = view.w / Math.min(svg.clientWidth || 600, svg.clientHeight || 600);
  $("focus").innerHTML = '<path d="'+selected.path+'" fill="none" stroke="#042d39" stroke-width="'+6*px+'" stroke-linecap="round"/>';
  // Displace labels, never the geographic anchors. Keep a minimum gap at any zoom.
  const placed = [];
  const markers = searching ? [{...selected,pos:selected.rank}] : topRows();
  $("pins").innerHTML = markers.map((d,i) => {
    const x = d.x, y = d.y, active = d.unit_id === chosen;
    const radius = (searching ? 21 : 15) * px;
    let cx,cy;
    for (let n=0; n<60; n++){
      const angle = (i%2 ? 0 : Math.PI) + Math.floor((n+1)/2)*(n%2 ? 1 : -1)*Math.PI/6;
      const distance = (36+Math.floor(n/12)*24)*px;
      cx=x+distance*Math.cos(angle); cy=y+distance*Math.sin(angle);
      if (placed.every(p => Math.hypot(p.x-cx,p.y-cy)>radius*2.3) &&
          markers.every(p => Math.hypot(p.x-cx,p.y-cy)>radius*1.2)) break;
    }
    placed.push({x:cx,y:cy});
    const color = active ? "#ac3b13" : "#142e3b";
    return '<g data-id="'+d.unit_id+'"><line x1="'+x+'" y1="'+y+'" x2="'+cx+'" y2="'+cy+'" stroke="'+color+
      '" stroke-width="'+1.7*px+'"/>'+circle(x,y,5*px,"white")+circle(x,y,3.5*px,color)+
      circle(cx,cy,radius+2*px,"white")+circle(cx,cy,radius,color)+
      '<text x="'+cx+'" y="'+cy+'" dy=".35em" text-anchor="middle" fill="white" font-weight="700" font-size="'+13*px+'">'+d.pos+'</text></g>';
  }).join("");
}
function zoom(factor,anchor){
  const old = view.w, w = Math.max(85,Math.min(1050,old*factor));
  if (w===1050) return reset();
  const a = anchor || {x:view.x+old/2, y:view.y+old/2};
  view = {w,x:a.x-(a.x-view.x)*w/old,y:a.y-(a.y-view.y)*w/old};
  draw();
}
$("plus").onclick = () => zoom(0.65);
$("minus").onclick = () => zoom(1/0.65);
$("reset").onclick = reset;
const coords = e => new DOMPoint(e.clientX,e.clientY).matrixTransform(svg.getScreenCTM().inverse());
let drag;
svg.onpointerdown = e => {
  drag = {p:coords(e), id:e.target.closest("[data-id]")?.dataset.id, sx:e.clientX, sy:e.clientY};
  svg.setPointerCapture(e.pointerId);
};
svg.onpointermove = e => {
  if (drag) {
    if (Math.hypot(e.clientX-drag.sx,e.clientY-drag.sy)<4) return;
    drag.moved = true;
    const p = coords(e);
    for (const a of ["x","y"]) view[a]=Math.max(-view.w*.7,Math.min(1000-view.w*.3,view[a]+drag.p[a]-p[a]));
    draw(); $("tip").hidden=true; return;
  }
  const d = byId.get(Number(e.target.closest("[data-id]")?.dataset.id));
  $("tip").hidden = !d;
  if (d) $("tip").textContent = titleText(d.school)+" · "+d.street+" · Base "+d.predicted_score.toFixed(2);
};
function titleText(s){return String(s || "").replaceAll("_"," ");}
svg.onpointercancel=()=>{drag=null;};
svg.onpointerleave=()=>{$("tip").hidden=true;};
svg.onpointerup=()=>{
  const id = Number(drag?.id);
  if (id && !drag.moved) {
    if (!rows.some(d=>d.unit_id===id)) { searching=true; $("query").value=""; }
    render(id,false);
    $("list").querySelector('[aria-pressed="true"]')?.scrollIntoView({block:"nearest"});
  }
  drag=null; $("tip").hidden=true;
};
function select(id,pan=true) {
  chosen=id;
  const d=byId.get(id);
  $("list").querySelectorAll("button").forEach(b=>b.setAttribute("aria-pressed",String(+b.dataset.id===id)));
  if (!d){ $("detail").textContent="Try another school, street or neighborhood."; draw(); return; }
  if (pan && view.w<1050){view.x=d.x-view.w/2; view.y=d.y-view.w/2;}
  const flags=[];
  if (d.city_pilot_zone) flags.push("Listed pilot street");
  if (d.corridor_cameras_existing) flags.push("Existing corridor label");
  if (d.corridor_cameras_approved) flags.push("Approved corridor label");
  $("detail").innerHTML='<div class="tiny">Expected crashes · all hours in 2026</div>'+
    '<h3>'+title(d.street)+' · '+title(d.neighborhood || "Philadelphia")+'</h3>'+
    '<div class="stats">'+[["KSI",d.expected_ksi_crashes],["Pedestrian",d.expected_ped_crashes],
    ["Speeding",d.expected_speeding_crashes]].map(([k,v])=>'<div><b>'+v.toFixed(2)+'</b><small>'+k+'</small></div>').join("")+'</div>'+
    '<p>'+d.street_length_ft.toLocaleString("en-US")+' ft · District '+clean(d.council_district)+' · '+clean(d.school_type)+'</p>'+
    '<p>'+(flags.length ? flags.join(" · ") : "No pilot or corridor label in the project data")+'</p>';
  draw();
}
function render(id,pan=true){
  $("search").hidden=!searching;
  $("five").setAttribute("aria-pressed",String(!searching));
  $("browse").setAttribute("aria-pressed",String(searching));
  $("scenario").disabled=searching;
  $("scenario").value=searching ? "main" : mode;
  $("unit").textContent = searching ? "Base score" : mode==="per_1000ft" ? "Pts / 1,000 ft" : "Points";
  const q=$("query").value.toLowerCase().trim();
  rows=searching ? roads.filter(d=>titleText([d.school,d.street,d.neighborhood].join(" ")).toLowerCase().includes(q)) : topRows();
  $("count").textContent = rows.length.toLocaleString("en-US")+" matches · citywide rank";
  $("intro").textContent=searching ? "Search all campus streets. The map and list use the base score." :
    mode==="main" ? roads.length.toLocaleString("en-US")+" campus streets · One pick per campus · Ranked by expected crash score" :
    data.overlap.find(d=>d.scenario===mode && d.top_k===5).shared_streets+" of the original five streets remain. Map colors always show the base score.";
  $("list").innerHTML=rows.map(d=>'<button class="row '+(searching?"raw":"")+'" data-id="'+d.unit_id+'"><span class="num">'+
    (searching?d.rank:d.pos)+'</span><span class="name">'+title(d.school)+'<span class="sub">'+title(d.street)+'</span></span><strong>'+
    (searching?d.predicted_score:d.v).toFixed(2)+'</strong></button>').join("");
  $("list").scrollTop=0;
  select(id ?? rows[0]?.unit_id,pan);
}
$("list").onclick=e=>{const b=e.target.closest("button"); if(b) select(+b.dataset.id);};
$("scenario").onchange=e=>{mode=e.target.value; reset();render();};
$("five").onclick=()=>{searching=false;reset();render();};
$("browse").onclick=()=>{searching=true;$("query").value="";render();$("query").focus();};
$("query").oninput=()=>render();
const pct=n=>(n*100).toFixed(1)+"%";
const meter=n=>'<span class="meter"><i style="width:'+n*100+'%"></i></span>';
function backtest(){
  const ds=data.test.filter(d=>String(d.year)===$("period").value);
  const get=k=>ds.find(d=>d.method===k), main=get("forecast"), compare=get("history_all"), sh=get("history_school");
  $("takeaway").textContent="High-risk picks: "+main.hits+" of "+main.n+" for the forecast, "+compare.hits+" for five-year all-hours history.";
  $("results").innerHTML=Object.entries(names).map(([k,label])=>{
    const d=get(k);
    return '<tr class="'+(k==="forecast"?"highlight":"")+'"><td>'+label+'</td><td>'+meter(d.precision)+d.hits+' / '+d.n+
    '</td><td>'+d.mean_score.toFixed(2)+'</td><td>'+d.school_nonzero+' / '+d.n+'</td><td>'+d.mean_school_score.toFixed(2)+'</td></tr>';
  }).join("");
  $("ties").textContent="At equal scores, lower street IDs come first. Reversing that rule gives "+sh.reverse_hits+
    " high-risk picks for the school-window history benchmark. Excluding pandemic targets still leaves earlier crashes in lagged features.";
}
$("period").onchange=backtest;
const rank=data.ranking;
$("wider").textContent="Across the top 1% each year (18 streets before de-duplication), the forecast found "+
  rank[2].TP+" high-risk street-years out of 54, compared with "+rank[1].TP+" using five years of all-hours history and "+
  rank[0].TP+" using school-window history. These are mechanical benchmarks, not actual government decisions.";
$("groups").innerHTML=data.equity.map(d=>'<tr><td>'+clean(d.group)+'</td><td>'+d.FN+' / '+d.high_risk+
  '</td><td>'+meter(d.miss_rate)+pct(d.miss_rate)+'</td><td>'+pct(d.false_alarm_rate)+'</td><td>'+d.MAE.toFixed(2)+'</td></tr>').join("");
document.querySelectorAll("nav button").forEach(b=>b.onclick=()=>{
  document.querySelectorAll("main section").forEach(s=>s.hidden=s.id!==b.dataset.view);
  document.querySelectorAll("nav button").forEach(n=>n.setAttribute("aria-pressed",String(n===b)));
  if(b.dataset.view==="forecast") draw();
});
reset(); render(); backtest();
new ResizeObserver(()=>{if(!$("forecast").hidden) draw();}).observe($("map"));
