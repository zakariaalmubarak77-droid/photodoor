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

    static let gallery = #"""
<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>PhotoDoor</title>
<style>
body{background:#111;color:#eee;font-family:Segoe UI,Tahoma,sans-serif;margin:0}
header{position:sticky;top:0;background:#1b1b1b;padding:10px 14px;display:flex;gap:10px;align-items:center;z-index:5;flex-wrap:wrap}
header button{background:#333;color:#eee;border:0;padding:8px 14px;border-radius:8px;cursor:pointer;font-size:15px}
header button.on{background:#2e7d32}
#info{margin-inline-start:auto;color:#aaa;font-size:14px}
#grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:4px;padding:4px}
.c{position:relative;aspect-ratio:1;background:#222;overflow:hidden;cursor:pointer}
.c img{width:100%;height:100%;object-fit:cover;display:block}
.c .v{position:absolute;bottom:4px;left:4px;background:rgba(0,0,0,.65);padding:1px 6px;border-radius:6px;font-size:12px;direction:ltr}
.c .k{position:absolute;top:6px;right:6px;width:22px;height:22px;border-radius:50%;border:2px solid #fff;background:rgba(0,0,0,.3)}
.c.sel .k{background:#2e7d32}
.c.sel img{opacity:.6}
.m{grid-column:1/-1;padding:14px 8px 4px;color:#bbb;font-size:16px}
#ov{position:fixed;inset:0;background:rgba(0,0,0,.95);display:none;align-items:center;justify-content:center;z-index:10;flex-direction:column}
#ov img,#ov video{max-width:96vw;max-height:84vh}
#ov .bar{margin-top:10px;display:flex;gap:10px}
#ov a,#ov button{background:#333;color:#eee;border:0;padding:8px 16px;border-radius:8px;cursor:pointer;font-size:15px;text-decoration:none}
#more{display:block;margin:20px auto;padding:10px 30px;background:#333;color:#eee;border:0;border-radius:8px;font-size:16px;cursor:pointer}
#wait{color:#aaa;margin-bottom:8px}
</style></head><body>
<header>
<button data-k="a" class="on">الكل</button><button data-k="i">صور</button><button data-k="v">فيديو</button>
<button id="selbtn">تحديد</button><button id="dlbtn" style="display:none">تنزيل المحدد</button>
<span id="info"></span>
</header>
<div id="grid"></div><button id="more">تحميل المزيد</button>
<div id="ov"><div id="wait"></div><div id="box"></div><div class="bar"><a id="dl" href="#">تنزيل الأصل</a><button id="cl">إغلاق</button></div></div>
<script>
var kind='a',offset=0,total=0,busy=false,selecting=false,sel={},lastMonth='';
var grid=document.getElementById('grid'),info=document.getElementById('info'),more=document.getElementById('more');
var months=['يناير','فبراير','مارس','أبريل','مايو','يونيو','يوليو','أغسطس','سبتمبر','أكتوبر','نوفمبر','ديسمبر'];
function dur(s){var m=Math.floor(s/60),x=s%60;return m+':'+(x<10?'0':'')+x}
function load(){
  if(busy)return;busy=true;
  fetch('/api/list?kind='+kind+'&offset='+offset+'&limit=300').then(function(r){return r.json()}).then(function(j){
    total=j.total;
    j.items.forEach(function(it){
      var d=new Date(it.d*1000),mk=months[d.getMonth()]+' '+d.getFullYear();
      if(mk!==lastMonth){lastMonth=mk;var h=document.createElement('div');h.className='m';h.textContent=mk;grid.appendChild(h)}
      var c=document.createElement('div');c.className='c';
      var im=document.createElement('img');im.loading='lazy';im.src='/thumb?id='+encodeURIComponent(it.id);c.appendChild(im);
      if(it.t==='v'){var v=document.createElement('span');v.className='v';v.textContent='▶ '+dur(it.s||0);c.appendChild(v)}
      var k=document.createElement('span');k.className='k';k.style.display=selecting?'block':'none';c.appendChild(k);
      c.onclick=function(){if(selecting){if(sel[it.id]){delete sel[it.id];c.classList.remove('sel')}else{sel[it.id]=1;c.classList.add('sel')}upd()}else{show(it)}};
      grid.appendChild(c);
    });
    offset+=j.items.length;busy=false;upd();
    more.style.display=offset<total?'block':'none';
  }).catch(function(){busy=false;info.textContent='الهاتف لا يرد — افتح التطبيق على الهاتف'});
}
function upd(){var n=Object.keys(sel).length;info.textContent=offset+' من '+total+(n?' — المحدد: '+n:'');document.getElementById('dlbtn').style.display=n?'inline-block':'none'}
function reset(){grid.innerHTML='';offset=0;lastMonth='';sel={};load()}
Array.prototype.forEach.call(document.querySelectorAll('header button[data-k]'),function(b){b.onclick=function(){
  Array.prototype.forEach.call(document.querySelectorAll('header button[data-k]'),function(x){x.classList.remove('on')});
  b.classList.add('on');kind=b.getAttribute('data-k');reset()}});
document.getElementById('selbtn').onclick=function(){selecting=!selecting;this.classList.toggle('on',selecting);
  Array.prototype.forEach.call(document.querySelectorAll('.k'),function(k){k.style.display=selecting?'block':'none'});
  if(!selecting){sel={};Array.prototype.forEach.call(document.querySelectorAll('.c.sel'),function(c){c.classList.remove('sel')});upd()}};
document.getElementById('dlbtn').onclick=function(){var ids=Object.keys(sel),i=0;
  (function next(){if(i>=ids.length)return;var a=document.createElement('a');a.href='/full?dl=1&id='+encodeURIComponent(ids[i]);a.download='';document.body.appendChild(a);a.click();a.remove();i++;setTimeout(next,1500)})()};
more.onclick=load;
window.addEventListener('scroll',function(){if(innerHeight+scrollY>=document.body.offsetHeight-1200&&offset<total)load()});
var ov=document.getElementById('ov'),box=document.getElementById('box'),wait=document.getElementById('wait');
function show(it){
  box.innerHTML='';ov.style.display='flex';
  var id=encodeURIComponent(it.id);
  document.getElementById('dl').href='/full?dl=1&id='+id;
  if(it.t==='v'){wait.textContent='جارٍ جلب الفيديو من الهاتف… قد يأخذ وقتاً إذا كان في iCloud';
    var v=document.createElement('video');v.controls=true;v.autoplay=true;v.src='/full?id='+id;v.onloadeddata=function(){wait.textContent=''};
    v.onerror=function(){wait.textContent='المتصفح لا يشغّل هذا الفيديو مباشرة — اضغط: تنزيل الأصل'};box.appendChild(v)}
  else{wait.textContent='جارٍ جلب الصورة…';var im=document.createElement('img');im.onload=function(){wait.textContent=''};im.src='/view?id='+id;box.appendChild(im)}
}
function hide(){ov.style.display='none';box.innerHTML='';wait.textContent=''}
document.getElementById('cl').onclick=hide;
ov.onclick=function(e){if(e.target===ov)hide()};
document.addEventListener('keydown',function(e){if(e.key==='Escape')hide()});
load();
</script></body></html>
"""#
}
