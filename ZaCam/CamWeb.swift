import Foundation

/// Pages the laptop sees in Chrome.
enum CamWeb {
    static let login = #"""
<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>ZaCam</title>
<style>body{background:#0d0d0f;color:#eee;font-family:Segoe UI,Tahoma,sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
.b{text-align:center}h1{direction:ltr;margin:0 0 6px}input{font-size:32px;width:220px;text-align:center;letter-spacing:6px;padding:10px;border-radius:12px;border:1px solid #444;background:#1c1c20;color:#fff}
button{font-size:20px;margin-top:16px;padding:10px 34px;border-radius:12px;border:0;background:#B128C7;color:#fff;cursor:pointer;font-family:inherit}</style></head>
<body><div class="b"><h1>ZaCam</h1><p>اكتب الرمز السري (نفس رمز PhotoDoor)</p>
<input id="p" type="password" inputmode="numeric" maxlength="6" autofocus><br><button onclick="go()">دخول</button></div>
<script>function go(){var v=document.getElementById('p').value.trim();document.cookie='zc='+v+';path=/;max-age=31536000;samesite=lax';location.reload()}
document.getElementById('p').addEventListener('keydown',function(e){if(e.key==='Enter')go()})</script></body></html>
"""#

    static let page = #"""
<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>ZaCam</title>
<style>
:root{--a:#B128C7}
*{box-sizing:border-box}
html,body{height:100%}
body{margin:0;background:#0d0d0f;color:#eee;font-family:Segoe UI,Tahoma,sans-serif;display:flex;flex-direction:column}
header{display:flex;align-items:center;gap:12px;padding:10px 16px;background:#161619;flex-wrap:wrap}
h1{font-size:20px;margin:0;color:#fff;direction:ltr}
.dot{width:11px;height:11px;border-radius:50%;background:#666;display:inline-block}
.dot.on{background:#2ecc71}
#st{color:#bbb;font-size:14px}
#recT{color:#ff6b6b;font-weight:bold;direction:ltr}
#bat{margin-inline-start:auto;color:#bbb;font-size:14px;direction:ltr}
main{flex:1;min-height:0;position:relative;background:#000;display:flex;align-items:center;justify-content:center}
canvas{width:100%;height:100%;object-fit:contain;display:block}
#msg{white-space:pre-line;position:absolute;left:0;right:0;top:45%;color:#ddd;font-size:18px;text-align:center;line-height:1.9;padding:0 20px;text-shadow:0 1px 4px #000}
footer{display:flex;gap:8px;justify-content:center;flex-wrap:wrap;padding:12px;background:#161619}
footer button{background:#2a2a2f;color:#eee;border:0;padding:11px 18px;border-radius:12px;font-size:15px;cursor:pointer;font-family:inherit}
footer button.on{background:var(--a)}
footer button:disabled,footer select:disabled{opacity:.35;cursor:default}
footer select{background:#2a2a2f;color:#eee;border:0;padding:11px 14px;border-radius:12px;font-size:15px;font-family:inherit;cursor:pointer}
#res{color:#bbb;font-size:13px;direction:ltr}
#rec.on{background:#d32f2f}
</style></head><body>
<header><span class="dot" id="dot"></span><h1>ZaCam</h1><span id="st">جارٍ الاتصال بالهاتف…</span><span id="res"></span><span id="recT"></span><span id="bat"></span></header>
<main id="main"><canvas id="cv" width="720" height="1280"></canvas><div id="msg"></div></main>
<footer>
<button id="power">شغّل الكاميرا</button>
<button id="back">الخلفية</button>
<button id="front">الأمامية</button>
<select id="q" title="الجودة"><option value="2160">أعلى جودة (4K)</option><option value="1080">عالية (1080p)</option><option value="720">متوسطة (720p)</option><option value="480">خفيفة (480p)</option></select>
<button id="rot">تدوير</button>
<button id="shot">صورة</button>
<button id="rec">تسجيل</button>
<button id="full">ملء الشاشة</button>
</footer>
<script>
var $=function(i){return document.getElementById(i)};
var cv=$('cv'),cx=cv.getContext('2d');
var after=0,rot=+(localStorage.getItem('zc_rot')||0),st={},rec=null,chunks=[],recType='',recStart=0,lastFrame=0;
function sleep(ms){return new Promise(function(r){setTimeout(r,ms)})}
function pad(n){return (n<10?'0':'')+n}
function stamp(d){return d.getFullYear()+'-'+pad(d.getMonth()+1)+'-'+pad(d.getDate())+'_'+pad(d.getHours())+'-'+pad(d.getMinutes())+'-'+pad(d.getSeconds())}
function clock(d){return d.getFullYear()+'/'+pad(d.getMonth()+1)+'/'+pad(d.getDate())+'  '+pad(d.getHours())+':'+pad(d.getMinutes())+':'+pad(d.getSeconds())}
function msg(t){$('msg').textContent=t||''}
function paint(target,bmp,r,withClock){
  var w=bmp.width,h=bmp.height,sw=(r%180)?h:w,sh=(r%180)?w:h,c=target.getContext('2d');
  c.save();c.fillStyle='#000';c.fillRect(0,0,target.width,target.height);
  c.translate(target.width/2,target.height/2);c.rotate(r*Math.PI/180);
  var s=Math.min(target.width/sw,target.height/sh);c.scale(s,s);
  c.drawImage(bmp,-w/2,-h/2);c.restore();
  if(withClock){
    var fs=Math.max(14,Math.round(Math.min(target.width,target.height)/28));
    c.save();c.direction='ltr';c.textAlign='left';c.textBaseline='bottom';
    c.font='bold '+fs+'px Segoe UI, Arial, sans-serif';c.lineWidth=Math.max(2,fs/5);
    c.strokeStyle='rgba(0,0,0,.85)';c.fillStyle='#fff';
    var t=clock(new Date());c.strokeText(t,fs*0.6,target.height-fs*0.5);c.fillText(t,fs*0.6,target.height-fs*0.5);c.restore();
  }
}
function draw(bmp){
  var sw=(rot%180)?bmp.height:bmp.width,sh=(rot%180)?bmp.width:bmp.height;
  if(!rec&&(cv.width!==sw||cv.height!==sh)){cv.width=sw;cv.height=sh}
  paint(cv,bmp,rot,true);
}
async function loop(){
  for(;;){
    var r;
    try{r=await fetch('/frame?after='+after,{cache:'no-store'})}catch(e){offline('الهاتف ما يرد. تأكد إن ZaCam مفتوح، والهاتف على واي فاي البيت.');await sleep(2000);continue}
    if(r.status===200){
      after=+(r.headers.get('X-Frame')||after);
      try{var b=await r.blob();var bmp=await createImageBitmap(b);draw(bmp);if(bmp.close)bmp.close();lastFrame=Date.now();msg('');cv.style.opacity='1'}catch(e){}
    }else if(r.status===503){offline('الكاميرا متوقفة على الهاتف.\nاضغط "شغّل الكاميرا" تحت.');await sleep(1500)}
    else if(r.status===403){location.reload();return}
    else{await sleep(1500)}
  }
}
function offline(t){if(Date.now()-lastFrame>2500){msg(t);cv.style.opacity='.3'}}
function apply(s){
  st=s||{};var on=!!st.running;
  $('dot').className='dot'+(on?' on':'');
  $('st').textContent=on?(st.front?'الكاميرا الأمامية':'الكاميرا الخلفية'):'الكاميرا متوقفة';
  $('power').textContent=on?'إيقاف الكاميرا':'شغّل الكاميرا';$('power').className=on?'':'on';
  $('back').className=(on&&!st.front)?'on':'';$('front').className=(on&&st.front)?'on':'';
  if(st.quality&&document.activeElement!==$('q'))$('q').value=String(st.quality);
  $('res').textContent=(on&&st.actual)?(st.actual>=2160?'4K':st.actual+'p'):'';
  $('shot').disabled=!on;
  var b=st.battery;$('bat').textContent=(b>=0?('🔋 '+b+'%'):'')+(st.charging?' ⚡':'');
}
async function status(){
  try{var r=await fetch('/status',{cache:'no-store'});if(r.status===403){location.reload();return}apply(await r.json())}
  catch(e){$('dot').className='dot';$('st').textContent='الهاتف ما يرد'}
}
async function cmd(c){try{var r=await fetch('/cmd?c='+c,{cache:'no-store'});apply(await r.json())}catch(e){}}
function save(blob,name){var a=document.createElement('a');a.href=URL.createObjectURL(blob);a.download=name;document.body.appendChild(a);a.click();setTimeout(function(){URL.revokeObjectURL(a.href);a.remove()},60000)}
function pickType(){
  if(!window.MediaRecorder)return null;
  var l=['video/mp4;codecs=avc1.42E01E','video/mp4;codecs=avc1','video/mp4','video/webm;codecs=vp9','video/webm;codecs=vp8','video/webm'];
  for(var i=0;i<l.length;i++){if(MediaRecorder.isTypeSupported(l[i]))return l[i]}
  return '';
}
function startRec(){
  var t=pickType();if(t===null){alert('هذا المتصفح ما يقدر يسجل. استعمل كروم.');return}
  var s=cv.captureStream(15);
  var h=Math.min(cv.width,cv.height),bps=h>=2000?20000000:h>=1000?8000000:h>=700?4000000:2000000;
  try{rec=new MediaRecorder(s,t?{mimeType:t,videoBitsPerSecond:bps}:{videoBitsPerSecond:bps})}catch(e){rec=new MediaRecorder(s)}
  recType=rec.mimeType||t||'video/webm';chunks=[];
  var start=Date.now();recStart=start;
  rec.ondataavailable=function(e){if(e.data&&e.data.size)chunks.push(e.data)};
  rec.onstop=function(){var blob=new Blob(chunks,{type:recType});chunks=[];save(blob,'ZaCam-'+stamp(new Date(start))+(recType.indexOf('mp4')>=0?'.mp4':'.webm'))};
  rec.start(1000);
  $('rec').className='on';$('rec').textContent='إيقاف التسجيل';$('rot').disabled=true;$('q').disabled=true;tick();
}
function stopRec(){if(!rec)return;var r=rec;rec=null;r.stop();$('rec').className='';$('rec').textContent='تسجيل';$('rot').disabled=false;$('q').disabled=false;$('recT').textContent=''}
function tick(){if(!rec)return;var s=Math.floor((Date.now()-recStart)/1000);$('recT').textContent='● REC '+pad(Math.floor(s/60))+':'+pad(s%60);setTimeout(tick,500)}
async function photo(){
  var b=$('shot');if(b.disabled)return;b.disabled=true;b.textContent='جارٍ…';
  try{
    var r=await fetch('/photo',{cache:'no-store'});
    if(r.status===200){
      var bmp=await createImageBitmap(await r.blob());
      var c=document.createElement('canvas');c.width=(rot%180)?bmp.height:bmp.width;c.height=(rot%180)?bmp.width:bmp.height;
      paint(c,bmp,rot,false);if(bmp.close)bmp.close();
      c.toBlob(function(x){if(x)save(x,'ZaCam-'+stamp(new Date())+'.jpg')},'image/jpeg',0.92);
    }else{alert('ما قدرت آخذ صورة. تأكد إن الكاميرا شغالة.')}
  }catch(e){alert('الهاتف ما يرد.')}
  b.textContent='صورة';b.disabled=!st.running;
}
$('power').onclick=function(){cmd(st.running?'stop':'start')};
$('back').onclick=function(){cmd('back')};
$('front').onclick=function(){cmd('front')};
$('q').onchange=function(){if(rec)return;after=0;cmd('q'+this.value)};
$('rot').onclick=function(){if(rec)return;rot=(rot+90)%360;try{localStorage.setItem('zc_rot',rot)}catch(e){}};
$('shot').onclick=photo;
$('rec').onclick=function(){if(rec)stopRec();else startRec()};
$('full').onclick=function(){var m=$('main');if(document.fullscreenElement)document.exitFullscreen();else if(m.requestFullscreen)m.requestFullscreen()};
window.addEventListener('beforeunload',function(e){if(rec){e.preventDefault();e.returnValue=''}});
status();setInterval(status,3000);loop();
</script></body></html>
"""#
}
