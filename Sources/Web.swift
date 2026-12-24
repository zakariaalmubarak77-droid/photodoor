import Foundation

enum Web {
    static let login = #"""
<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>PhotoDoor</title>
<style>body{background:#111;color:#eee;font-family:Segoe UI,Tahoma,sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
.b{text-align:center}input{font-size:32px;width:220px;text-align:center;letter-spacing:6px;padding:10px;border-radius:10px;border:1px solid #444;background:#222;color:#fff}
button{font-size:20px;margin-top:16px;padding:10px 30px;border-radius:10px;border:0;background:#2e7d32;color:#fff;cursor:pointer}</style></head>
<body><div class="b"><h2>اكتب الرمز الظاهر على الهاتف</h2>
<input id="p" inputmode="numeric" maxlength="6" autofocus><br><button onclick="go()">دخول</button></div>
<script>function go(){var v=document.getElementById('p').value.trim();document.cookie='pd='+v+';path=/;max-age=31536000';location.reload()}
document.getElementById('p').addEventListener('keydown',function(e){if(e.key==='Enter')go()})</script></body></html>
"""#

    // The owner manages the Picsart editing key from the laptop (he asked for nothing about keys
    // on the phone). Reached at /key (Wi-Fi) or /d/<id>/key (relay). Write-only + masked status.
    static let keyPage = #"""
<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>PhotoDoor — المفتاح</title>
<style>body{background:#0f0f12;color:#ececf1;font-family:Segoe UI,Tahoma,sans-serif;margin:0}
.wrap{max-width:560px;margin:0 auto;padding:40px 20px}
.brand{font-weight:700;font-size:24px;direction:ltr;text-align:center;margin-bottom:6px}.brand b{color:#B128C7}
h2{text-align:center;font-size:19px;font-weight:700;margin:14px 0 20px}
.card{background:#1b1b20;border:1px solid #26262c;border-radius:18px;padding:22px}
.st{font-size:15px;margin-bottom:16px;padding:12px 14px;border-radius:12px;background:#222;border:1px solid #333}
.st.ok{color:#35c759;border-color:#245b33}.st.no{color:#9a9aa6}
label{display:block;font-size:14px;color:#9a9aa6;margin:4px 2px 8px}
input{width:100%;box-sizing:border-box;font-size:18px;padding:13px;border-radius:12px;border:1px solid #333;background:#0f0f12;color:#fff;direction:ltr}
button{width:100%;margin-top:16px;font-size:17px;font-weight:700;padding:13px;border-radius:12px;border:0;background:#B128C7;color:#fff;cursor:pointer}
.msg{text-align:center;margin-top:14px;min-height:20px;font-size:15px}
.note{color:#9a9aa6;font-size:13px;line-height:1.9;margin-top:18px}
a.back{display:block;text-align:center;margin-top:22px;color:#B128C7;font-size:15px;text-decoration:none}</style></head>
<body><div class="wrap">
<div class="brand">Photo<b>Door</b></div>
<h2>مفتاح تعديل الصور (Picsart)</h2>
<div class="card">
<div id="st" class="st no">…</div>
<label>الصق المفتاح الجديد هنا:</label>
<input id="k" type="password" autocomplete="off" placeholder="Picsart API key">
<button onclick="save()">حفظ المفتاح</button>
<div class="msg" id="m"></div>
<div class="note">الصق المفتاح مرّة وحدة — بينحفظ على الهاتف ويتزامن لكل هواتفك عبر iCloud.<br>لمّا يخلص الرصيد بس تشحن ونفس المفتاح بيضل شغّال، ما بتحتاج تغيّره.</div>
</div>
<a class="back" href="./">‹ رجوع للصور</a>
</div>
<script>
function stat(){fetch('api/keystatus',{cache:'no-store'}).then(function(r){return r.json()}).then(function(j){
  var s=document.getElementById('st');
  if(j.set){s.className='st ok';s.textContent='مفتاح محفوظ ✓ '+(j.hint||'')}
  else{s.className='st no';s.textContent='لا يوجد مفتاح بعد — الصق مفتاحك للبدء.'}
}).catch(function(){})}
function save(){var v=document.getElementById('k').value.trim();var m=document.getElementById('m');
  if(!v){m.style.color='#ff6b6b';m.textContent='الصق المفتاح أولاً.';return}
  m.style.color='#9a9aa6';m.textContent='جارٍ الحفظ…';
  fetch('api/setkey',{method:'POST',headers:{'Content-Type':'text/plain'},body:v})
  .then(function(r){return r.json()}).then(function(j){
    if(j.ok){m.style.color='#35c759';m.textContent='تم الحفظ ✓';document.getElementById('k').value='';stat()}
    else{m.style.color='#ff6b6b';m.textContent='ما انحفظ، جرّب مرة ثانية.'}
  }).catch(function(){m.style.color='#ff6b6b';m.textContent='تعذّر الحفظ.'})}
stat();
</script></body></html>
"""#

    static let gallery = #"""
<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>PhotoDoor</title>
<style>
:root{--a:#B128C7;--bg:#0f0f12;--bar:#18181c;--tile:#1f1f24;--txt:#ececf1;--dim:#9a9aa6}
*{box-sizing:border-box}
body{background:var(--bg);color:var(--txt);font-family:Segoe UI,Tahoma,sans-serif;margin:0}
button{font-family:inherit}
header{position:sticky;top:0;background:rgba(24,24,28,.96);backdrop-filter:blur(8px);padding:10px 16px;display:flex;gap:8px;align-items:center;z-index:20;flex-wrap:wrap;border-bottom:1px solid #26262c}
.brand{font-weight:700;font-size:19px;direction:ltr;margin-inline-end:6px}
.brand b{color:var(--a)}
header button,header select{background:#26262c;color:var(--txt);border:0;padding:8px 14px;border-radius:999px;cursor:pointer;font-size:14px;font-family:inherit}
header button:hover{background:#303038}
header button.on{background:var(--a);color:#fff}
.tabs{display:flex;gap:4px;background:#202026;border-radius:999px;padding:3px}
.tabs button{background:transparent}
.sep{width:1px;height:24px;background:#33333a;margin:0 4px}
#info{margin-inline-start:auto;color:var(--dim);font-size:13px}
#devbtn{background:#2a1d30}
#devs{display:none;background:#141418;padding:12px 16px;border-bottom:1px solid #26262c}
#devs .d{display:inline-block;margin:4px;padding:10px 16px;border-radius:12px;background:#26262c;color:#eee;border:0;cursor:pointer;font-size:15px}
#devs .d.me{background:var(--a)}
#devs .d small{display:block;color:#ccc;direction:ltr;font-size:11px}
#devmsg{color:var(--dim);font-size:14px;margin:6px 4px}
#hint{display:flex;gap:10px;align-items:center;justify-content:center;flex-wrap:wrap;padding:8px 16px;color:var(--dim);font-size:13px;background:#131316;border-bottom:1px solid #202026}
#hint b{color:var(--txt);font-weight:600}
#hint button{background:none;border:0;color:var(--dim);cursor:pointer;font-size:15px}
#grid{position:relative;display:grid;grid-template-columns:repeat(auto-fill,minmax(var(--sz,190px),1fr));gap:6px;padding:8px 14px 120px;user-select:none;-webkit-user-select:none}
.m{grid-column:1/-1;display:flex;align-items:baseline;gap:12px;padding:18px 4px 6px}
.m h3{margin:0;font-size:20px;font-weight:700}
.m span{color:var(--dim);font-size:13px}
.m a{color:var(--a);font-size:13px;cursor:pointer;margin-inline-start:auto}
.m a:hover{text-decoration:underline}
.c{position:relative;aspect-ratio:1;background:var(--tile);overflow:hidden;cursor:pointer;border-radius:8px;transition:transform .08s}
.c img{width:100%;height:100%;object-fit:cover;display:block;pointer-events:none}
.c .v{position:absolute;bottom:6px;left:6px;background:rgba(0,0,0,.6);padding:2px 7px;border-radius:7px;font-size:12px;direction:ltr}
.c .k{position:absolute;top:7px;right:7px;width:24px;height:24px;border-radius:50%;border:2px solid #fff;background:rgba(0,0,0,.25);display:none;align-items:center;justify-content:center;font-size:14px;color:#fff;box-shadow:0 1px 4px rgba(0,0,0,.5)}
.c:hover .k,body.selecting .c .k{display:flex}
.c.sel{transform:scale(.93);outline:3px solid var(--a);outline-offset:-3px}
.c.sel .k{display:flex;background:var(--a);border-color:var(--a)}
.c.sel .k::after{content:'✓'}
.c.sel img{opacity:.75}
.note{grid-column:1/-1;padding:40px 20px;color:#bbb;font-size:16px;text-align:center;line-height:1.9}
#band{position:absolute;display:none;border:1px solid var(--a);background:rgba(177,40,199,.18);z-index:15;pointer-events:none;border-radius:3px}
#more{display:none;margin:0 auto 30px;padding:10px 30px;background:#26262c;color:#eee;border:0;border-radius:999px;font-size:15px;cursor:pointer}
#selbar{position:fixed;bottom:18px;left:50%;transform:translateX(-50%);background:#1e1e24;border:1px solid #33333a;box-shadow:0 8px 30px rgba(0,0,0,.6);border-radius:999px;padding:8px 10px 8px 18px;display:none;gap:10px;align-items:center;z-index:25;font-size:15px}
#selbar button{border:0;border-radius:999px;padding:9px 18px;cursor:pointer;font-size:14px;background:#2c2c34;color:#eee}
#selbar #zipbtn{background:var(--a);color:#fff;font-weight:600}
#toast{position:fixed;top:70px;left:50%;transform:translateX(-50%);background:#2a1d30;color:#fff;padding:10px 18px;border-radius:12px;z-index:40;display:none;font-size:14px;max-width:90vw;text-align:center}
#ov{position:fixed;inset:0;background:rgba(5,5,7,.97);display:none;z-index:30;flex-direction:column}
#ovtop{display:flex;align-items:center;gap:10px;padding:10px 16px;color:#ddd}
#ovinfo{font-size:14px;color:#bbb}
#ovtop .sp{flex:1}
#ovtop a,#ovtop button{background:#26262c;color:#eee;border:0;padding:8px 16px;border-radius:999px;cursor:pointer;font-size:14px;text-decoration:none}
#stage{flex:1;position:relative;display:flex;align-items:center;justify-content:center;min-height:0}
#box{display:flex;align-items:center;justify-content:center;width:100%;height:100%}
#box img,#box video{max-width:94vw;max-height:calc(100vh - 80px);object-fit:contain;border-radius:4px}
.navb{position:absolute;top:50%;transform:translateY(-50%);width:52px;height:52px;border-radius:50%;border:0;background:rgba(40,40,46,.8);color:#fff;font-size:26px;cursor:pointer;z-index:2}
.navb:hover{background:var(--a)}
#prev{right:18px}#next{left:18px}
#wait{position:absolute;bottom:20px;left:0;right:0;text-align:center;color:#aaa;font-size:14px}
</style></head><body>
<header>
<span class="brand">Photo<b>Door</b></span>
<button id="devbtn">📱 <span id="devname">…</span> ▾</button>
<div class="tabs"><button data-k="a" class="on">الكل</button><button data-k="i">الصور</button><button data-k="v">الفيديوهات</button><button data-k="h">المخفية</button></div>
<span class="sep"></span>
<button id="selbtn">تحديد</button><button id="allbtn">تحديد الكل</button>
<select id="size" title="حجم الصور"><option value="140">صغير</option><option value="190">وسط</option><option value="260">كبير</option></select>
<button id="keybtn" onclick="location.href='key'" title="مفتاح تعديل الصور">🔑 المفتاح</button>
<span id="info"></span>
</header>
<div id="devs"><div id="devlist"></div><div id="devmsg"></div><button class="d" id="scanbtn">بحث عن أجهزتي في الشبكة</button></div>
<div id="hint"><span><b>اسحب بزر الماوس اليمين</b> فوق الصور لتحديد عدة صور</span><span>•</span><span><b>Shift</b> + ضغطة: يحدد كل ما بين صورتين</span><span>•</span><span><b>Ctrl</b> + ضغطة: صورة وحدة</span><button id="hintx" title="إخفاء">✕</button></div>
<div id="grid"></div><button id="more">تحميل المزيد</button>
<div id="band"></div>
<div id="selbar"><span id="selcount"></span><button id="zipbtn">تنزيل المحدد (ملف واحد)</button><button id="clearbtn">إلغاء التحديد</button></div>
<div id="toast"></div>
<div id="ov"><div id="ovtop"><span id="ovinfo"></span><span class="sp"></span><a id="dl" href="#">تنزيل الأصل</a><button id="cl">إغلاق ✕</button></div>
<div id="stage"><button class="navb" id="prev" title="السابقة">›</button><div id="box"></div><button class="navb" id="next" title="التالية">‹</button><div id="wait"></div></div></div>
<script>
var kind='a',offset=0,total=0,busy=null,selecting=false,sel={},items=[],anchor=-1,lastMonth='',monthEls={},cur=-1,justDragged=false,rectsDirty=true;
var grid=document.getElementById('grid'),info=document.getElementById('info'),more=document.getElementById('more'),band=document.getElementById('band');
var months=['يناير','فبراير','مارس','أبريل','مايو','يونيو','يوليو','أغسطس','سبتمبر','أكتوبر','نوفمبر','ديسمبر'];
var size=+(localStorage.getItem('pd_size')||190);
function $(i){return document.getElementById(i)}
function pad(n){return (n<10?'0':'')+n}
function dur(s){var m=Math.floor(s/60),x=s%60;return m+':'+pad(x)}
function thumbS(){return Math.min(800,Math.max(256,Math.round(size*(window.devicePixelRatio||1)/64)*64))}
function toast(t,ms){var e=$('toast');e.textContent=t;e.style.display='block';clearTimeout(toast.t);toast.t=setTimeout(function(){e.style.display='none'},ms||4000)}
function applySize(){grid.style.setProperty('--sz',size+'px');$('size').value=String(size);rectsDirty=true}
function addMonth(mk){
  var h=document.createElement('div');h.className='m';
  var t=document.createElement('h3');t.textContent=mk;h.appendChild(t);
  var n=document.createElement('span');h.appendChild(n);
  var a=document.createElement('a');a.textContent='تحديد الشهر';a.onclick=function(){selectMonth(mk)};h.appendChild(a);
  grid.appendChild(h);monthEls[mk]={el:h,count:n,n:0};
}
function addItem(it){
  var d=new Date(it.d*1000);it.mk=months[d.getMonth()]+' '+d.getFullYear();
  if(it.mk!==lastMonth){lastMonth=it.mk;addMonth(it.mk)}
  var me=monthEls[it.mk];me.n++;me.count.textContent=me.n+(me.n===1?' عنصر':' عنصر');
  var i=items.length;it.i=i;items.push(it);
  var c=document.createElement('div');c.className='c'+(sel[it.id]?' sel':'');
  var im=document.createElement('img');im.loading='lazy';im.draggable=false;im.src='thumb?s='+thumbS()+'&id='+encodeURIComponent(it.id);c.appendChild(im);
  if(it.t==='v'){var v=document.createElement('span');v.className='v';v.textContent='▶ '+dur(it.s||0);c.appendChild(v)}
  var k=document.createElement('span');k.className='k';c.appendChild(k);
  c.addEventListener('click',function(e){tileClick(e,i,e.target===k)});
  it.el=c;grid.appendChild(c);
}
function load(){
  if(busy)return busy;
  if(offset>0&&offset>=total)return Promise.resolve();
  busy=fetch('api/list?kind='+kind+'&offset='+offset+'&limit=300',{cache:'no-store'}).then(function(r){return r.json()}).then(function(j){
    total=j.total;
    if(kind==='h'&&total===0&&offset===0){var n=document.createElement('div');n.className='note';
      n.innerHTML='لا توجد صور مخفية ظاهرة للتطبيق.<br>آبل تقفل الألبوم المخفي عادةً.<br>جرّب: إعدادات الهاتف ← الصور ← أطفئ قفل الألبوم المخفي ببصمة الوجه، ثم حدّث الصفحة.';grid.appendChild(n)}
    j.items.forEach(addItem);
    offset+=j.items.length;rectsDirty=true;busy=null;upd();
    more.style.display=offset<total?'block':'none';
  }).catch(function(){busy=null;info.textContent='الهاتف لا يرد — افتح PhotoDoor على الهاتف'});
  return busy;
}
function upd(){
  var n=Object.keys(sel).length;
  info.textContent=total?(offset<total?offset+' من '+total:total+' عنصر'):'';
  $('selbar').style.display=n?'flex':'none';$('selcount').textContent='المحدد: '+n;
}
function setSelecting(on){selecting=on;$('selbtn').classList.toggle('on',on);document.body.classList.toggle('selecting',on)}
function setSel(it,on){if(on)sel[it.id]=1;else delete sel[it.id];it.el.classList.toggle('sel',!!on)}
function clearSel(){sel={};items.forEach(function(it){it.el.classList.remove('sel')});anchor=-1;upd()}
function tileClick(e,i,onCheck){
  if(justDragged){justDragged=false;return}
  var it=items[i];
  if(e.shiftKey&&anchor>=0){setSelecting(true);var a=Math.min(anchor,i),b=Math.max(anchor,i);for(var x=a;x<=b;x++)setSel(items[x],true);anchor=i;upd();return}
  if(e.shiftKey||e.ctrlKey||e.metaKey||onCheck||selecting){setSelecting(true);setSel(it,!sel[it.id]);anchor=i;upd();return}
  show(i);
}
function reset(){grid.innerHTML='';items=[];offset=0;total=0;lastMonth='';monthEls={};sel={};anchor=-1;busy=null;upd();load()}
function selectAll(){
  setSelecting(true);toast('جارٍ تحديد الكل…',20000);
  var off=0,tot=1;
  (function page(){
    if(off>=tot){items.forEach(function(it){it.el.classList.add('sel')});upd();toast('تم تحديد '+Object.keys(sel).length+' عنصر');return}
    fetch('api/list?kind='+kind+'&offset='+off+'&limit=500',{cache:'no-store'}).then(function(r){return r.json()}).then(function(j){
      tot=j.total;j.items.forEach(function(x){sel[x.id]=1});off+=j.items.length;if(!j.items.length)tot=off;page()}).catch(function(){toast('الهاتف لا يرد')});
  })();
}
function selectMonth(mk){
  setSelecting(true);
  (function step(){
    var last=items.length?items[items.length-1].mk:'';
    if(offset<total&&last===mk){load().then(step);return}
    items.forEach(function(it){if(it.mk===mk)setSel(it,true)});upd();
  })();
}
function downloadZip(){
  var ids=Object.keys(sel);if(!ids.length)return;var b=$('zipbtn');b.disabled=true;b.textContent='جارٍ التجهيز…';
  fetch('api/zip',{method:'POST',headers:{'Content-Type':'text/plain'},body:ids.join('\n')}).then(function(r){return r.json()}).then(function(j){
    var a=document.createElement('a');a.href='zip?job='+encodeURIComponent(j.job);a.download='';document.body.appendChild(a);a.click();a.remove();
    toast('بدأ التنزيل: '+ids.length+' عنصر في ملف واحد. تابعه في تنزيلات كروم.',7000);
  }).catch(function(){toast('الهاتف لا يرد')}).then(function(){b.disabled=false;b.textContent='تنزيل المحدد (ملف واحد)'});
}
/* drag selection: right button anytime, left button while "تحديد" is on */
var drag=null;
function rects(){items.forEach(function(it){var r=it.el.getBoundingClientRect();it.r=[r.left+scrollX,r.top+scrollY,r.right+scrollX,r.bottom+scrollY]});rectsDirty=false}
function bandUpdate(){
  if(rectsDirty)rects();
  var x1=Math.min(drag.px,drag.cx+scrollX),x2=Math.max(drag.px,drag.cx+scrollX),y1=Math.min(drag.py,drag.cy+scrollY),y2=Math.max(drag.py,drag.cy+scrollY);
  band.style.left=x1+'px';band.style.top=y1+'px';band.style.width=(x2-x1)+'px';band.style.height=(y2-y1)+'px';
  items.forEach(function(it){var r=it.r;var hit=r&&r[0]<x2&&r[2]>x1&&r[1]<y2&&r[3]>y1;var on=!!(drag.base[it.id]||hit);
    if(on){sel[it.id]=1;if(hit)drag.last=it.i}else delete sel[it.id];it.el.classList.toggle('sel',on)});
  upd();
}
function autoScroll(){
  if(!drag)return;
  if(drag.moved){var e=70,dy=0;if(drag.cy<e)dy=-(e-drag.cy)/2;else if(drag.cy>innerHeight-e)dy=(drag.cy-(innerHeight-e))/2;
    if(dy){scrollBy(0,dy);bandUpdate()}}
  requestAnimationFrame(autoScroll);
}
grid.addEventListener('mousedown',function(e){
  if(e.button!==2&&!(e.button===0&&selecting))return;
  e.preventDefault();
  var base={};for(var k in sel)base[k]=1;
  drag={px:e.pageX,py:e.pageY,cx:e.clientX,cy:e.clientY,moved:false,btn:e.button,base:base,last:-1,tile:e.target.closest('.c')};
  requestAnimationFrame(autoScroll);
});
window.addEventListener('mousemove',function(e){
  if(!drag)return;drag.cx=e.clientX;drag.cy=e.clientY;
  if(!drag.moved&&Math.abs(e.pageX-drag.px)+Math.abs(e.pageY-drag.py)>6){drag.moved=true;setSelecting(true);band.style.display='block';rectsDirty=true}
  if(drag.moved)bandUpdate();
});
window.addEventListener('mouseup',function(e){
  if(!drag)return;var d=drag;drag=null;band.style.display='none';
  if(d.moved){if(d.last>=0)anchor=d.last;if(d.btn===0){justDragged=true;setTimeout(function(){justDragged=false},0)}return}
  if(d.btn===2&&d.tile){var it=items.filter(function(x){return x.el===d.tile})[0];if(it){setSelecting(true);setSel(it,!sel[it.id]);anchor=it.i;upd()}}
});
window.addEventListener('blur',function(){if(drag){drag=null;band.style.display='none'}});
document.addEventListener('contextmenu',function(e){if(!e.target.closest('#ov'))e.preventDefault()});
window.addEventListener('resize',function(){rectsDirty=true});
/* viewer */
var ov=$('ov'),box=$('box'),wait=$('wait');
function fmt(it){var d=new Date(it.d*1000);return d.getDate()+' '+months[d.getMonth()]+' '+d.getFullYear()+' — '+pad(d.getHours())+':'+pad(d.getMinutes())}
function show(i){
  cur=i;var it=items[i];box.innerHTML='';ov.style.display='flex';$('toast').style.display='none';document.body.style.overflow='hidden';
  var id=encodeURIComponent(it.id);$('dl').href='full?dl=1&id='+id;
  $('ovinfo').textContent=fmt(it)+'   ·   '+(i+1)+' من '+total;
  $('prev').style.visibility=i>0?'visible':'hidden';$('next').style.visibility=(i<items.length-1||offset<total)?'visible':'hidden';
  if(it.t==='v'){wait.textContent='جارٍ جلب الفيديو من الهاتف… قد يأخذ وقتاً إذا كان في iCloud';
    var v=document.createElement('video');v.controls=true;v.autoplay=true;v.src='full?id='+id;v.onloadeddata=function(){wait.textContent=''};
    v.onerror=function(){wait.textContent='المتصفح لا يشغّل هذا الفيديو مباشرة — اضغط: تنزيل الأصل'};box.appendChild(v)}
  else{wait.textContent='جارٍ جلب الصورة…';var im=document.createElement('img');im.onload=function(){wait.textContent=''};im.src='view?id='+id;box.appendChild(im)}
  var nx=items[i+1];if(nx&&nx.t!=='v'){var p=new Image();p.src='view?id='+encodeURIComponent(nx.id)}
}
function nav(d){if(ov.style.display!=='flex')return;var n=cur+d;if(n<0)return;
  if(n>=items.length){if(offset<total)load().then(function(){if(n<items.length)show(n)});return}show(n)}
function hide(){ov.style.display='none';box.innerHTML='';wait.textContent='';document.body.style.overflow=''}
$('cl').onclick=hide;$('prev').onclick=function(){nav(-1)};$('next').onclick=function(){nav(1)};
$('stage').onclick=function(e){if(e.target===$('stage')||e.target===box)hide()};
document.addEventListener('keydown',function(e){
  if(ov.style.display==='flex'){if(e.key==='Escape')hide();else if(e.key==='ArrowLeft')nav(1);else if(e.key==='ArrowRight')nav(-1);return}
  if(e.key==='Escape'&&Object.keys(sel).length){clearSel()}
  if((e.ctrlKey||e.metaKey)&&e.key.toLowerCase()==='a'){e.preventDefault();selectAll()}
});
/* buttons */
Array.prototype.forEach.call(document.querySelectorAll('.tabs button'),function(b){b.onclick=function(){
  Array.prototype.forEach.call(document.querySelectorAll('.tabs button'),function(x){x.classList.remove('on')});
  b.classList.add('on');kind=b.getAttribute('data-k');reset()}});
$('selbtn').onclick=function(){setSelecting(!selecting);if(!selecting)clearSel()};
$('allbtn').onclick=selectAll;$('zipbtn').onclick=downloadZip;$('clearbtn').onclick=function(){clearSel();setSelecting(false)};
$('size').onchange=function(){size=+this.value;try{localStorage.setItem('pd_size',size)}catch(e){};applySize();
  var s=thumbS();items.forEach(function(it){var im=it.el.querySelector('img');im.src='thumb?s='+s+'&id='+encodeURIComponent(it.id)})};
if(localStorage.getItem('pd_hint')==='0')$('hint').style.display='none';
$('hintx').onclick=function(){$('hint').style.display='none';try{localStorage.setItem('pd_hint','0')}catch(e){}};
more.onclick=load;
window.addEventListener('scroll',function(){if(innerHeight+scrollY>=document.body.offsetHeight-1500&&offset<total)load()});
applySize();
var devs=[];try{devs=JSON.parse(localStorage.getItem('pd_devs')||'[]')}catch(e){devs=[]}
var devPanel=document.getElementById('devs'),devList=document.getElementById('devlist'),devMsg=document.getElementById('devmsg'),scanning=false;
function drawDevs(){
  devList.innerHTML='';
  devs.forEach(function(d){var b=document.createElement('button');b.className='d'+(d.ip===location.hostname?' me':'');
    b.appendChild(document.createTextNode(d.name));var s=document.createElement('small');s.textContent=d.ip;b.appendChild(s);
    b.onclick=function(){if(d.ip!==location.hostname)location.href='http://'+d.ip+':8080/'};devList.appendChild(b)});
}
function saveDevs(){try{localStorage.setItem('pd_devs',JSON.stringify(devs))}catch(e){}}
function addDev(ip,name){var f=false;devs.forEach(function(d){if(d.ip===ip){d.name=name;f=true}});if(!f)devs.push({ip:ip,name:name})}
function probe(ip){
  var ctl=new AbortController(),t=setTimeout(function(){ctl.abort()},1500);
  return fetch('http://'+ip+':8080/who',{signal:ctl.signal}).then(function(r){return r.json()}).then(function(j){
    if(j&&j.app==='PhotoDoor'){addDev(ip,j.name||'iPhone');drawDevs()}}).catch(function(){}).then(function(){clearTimeout(t)});
}
function scan(){
  if(scanning)return;var p=location.hostname.split('.');
  if(p.length!==4){devMsg.textContent='افتح الصفحة بعنوان الهاتف الرقمي حتى يعمل البحث.';return}
  scanning=true;devs=[];drawDevs();var base=p[0]+'.'+p[1]+'.'+p[2]+'.',next=1,done=0;
  devMsg.textContent='جارٍ البحث في واي فاي البيت…';
  function step(){
    if(next>254){return}
    var n=next++;probe(base+n).then(function(){done++;
      if(done>=254){scanning=false;saveDevs();devMsg.textContent=devs.length>1?'':'لم أجد أجهزة أخرى. افتح PhotoDoor على الجهاز الآخر، ثم ابحث مرة ثانية.'}
      else{step()}});
  }
  for(var i=0;i<32;i++)step();
}
document.getElementById('devbtn').onclick=function(){var open=devPanel.style.display==='block';devPanel.style.display=open?'none':'block';
  if(!open){drawDevs();if(devs.length<2)scan()}};
document.getElementById('scanbtn').onclick=scan;
if(window.PD_RELAY){var _db=document.getElementById('devbtn');if(_db)_db.style.display='none';}
fetch('who').then(function(r){return r.json()}).then(function(j){document.getElementById('devname').textContent=j.name;document.title='PhotoDoor — '+j.name;
  addDev(location.hostname,j.name);saveDevs()}).catch(function(){});
load();
</script></body></html>
"""#
}
