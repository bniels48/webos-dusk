(function(){
'use strict';
var APPID = 'io.github.bniels48.dusk';
var CTL = 'sh /media/developer/apps/usr/palm/applications/' + APPID + '/daemon/dusk-ctl.sh';
var K = {UP:38, DOWN:40, LEFT:37, RIGHT:39, OK:13, BACK:461, ESC:27, BS:8};

// ---------- luna / root exec ----------
function luna(uri, params, cb){
  try{
    var b = new PalmServiceBridge();
    b.onservicecallback = function(r){ try{ cb && cb(JSON.parse(r)); }catch(e){} };
    b.call(uri, JSON.stringify(params||{}));
  }catch(e){ cb && cb({returnValue:false, errorText:String(e)}); }
}
function sh(cmd, cb){
  luna('luna://org.webosbrew.hbchannel.service/exec', {command: cmd}, function(r){
    cb && cb((r && r.stdoutString) || '', r);
  });
}

// ---------- state ----------
var cfg = {}, st = {}, modes = [], curve = [], ver = '';
var view = 'main';           // main | modes | loc | zip
var sel = {main:0, modes:0, loc:0, zip:0};
var setupDone = false, ready = false, saveTimer = null, pending = {}, toastTimer = null;
var zipDigits = [5,5,8,0,2], zipPos = 0;

var DEFAULTS = {enabled:'0', sched:'fixed', start:'19:00', end:'07:00', bedon:'1', bed:'22:30',
                day:'0', night:'50', bedl:'100', ramp:'45', hdr:'0', fm:'1', dim:'1', dimlvl:'50', nlvl:'0',
                zip:'', lat:'0', lon:'0'};
function c(k){ return cfg[k] !== undefined ? cfg[k] : DEFAULTS[k]; }
function num(k){ var v = parseFloat(c(k)); return isNaN(v) ? 0 : v; }
function setc(k, v){
  cfg[k] = String(v); pending[k] = String(v);
  clearTimeout(saveTimer); saveTimer = setTimeout(flush, 450);
  render();
}
function flush(){
  var args = [], k;
  for(k in pending){ if(pending.hasOwnProperty(k)) args.push(k + '=' + pending[k]); }
  pending = {};
  if(!args.length) return;
  sh(CTL + ' set ' + args.join(' '), function(){ setTimeout(refresh, 700); });
}
function toast(t, ms){
  var el = document.getElementById('toast'); el.textContent = t;
  clearTimeout(toastTimer); toastTimer = setTimeout(function(){ el.textContent = ''; }, ms || 2800);
}

// ---------- helpers ----------
function pad(n){ return (n < 10 ? '0' : '') + n; }
function fmtTime(hhmm){
  var p = String(hhmm).split(':'), h = parseInt(p[0],10) || 0, m = parseInt(p[1],10) || 0;
  var ap = h >= 12 ? 'PM' : 'AM', h12 = h % 12; if(h12 === 0) h12 = 12;
  return h12 + ':' + pad(m) + ' ' + ap;
}
function stepTime(hhmm, dir){
  var p = String(hhmm).split(':'), t = (parseInt(p[0],10)||0) * 60 + (parseInt(p[1],10)||0);
  t = (t + dir * 15 + 1440) % 1440;
  return pad(Math.floor(t / 60)) + ':' + pad(t % 60);
}
function clamp(v, lo, hi){ return Math.max(lo, Math.min(hi, v)); }
function bar(v, max){
  var n = 10, f = Math.round(v / max * n), s = '', i;
  for(i = 0; i < n; i++) s += i < f ? '▮' : '▯';
  return s;
}
function modeLabel(m){
  return m.replace(/([A-Z])/g, ' $1').replace(/^hdr/i, 'HDR').replace(/^dolby/i, 'Dolby').toLowerCase();
}
function modeVal(m){
  var v = cfg['m_' + m];
  return (v === undefined || v === '' || v === 'auto') ? 'auto' : v;
}
function isHdrMode(m){ return /^(hdr|dolby)/i.test(m); }
function phaseName(p){ return p === 'bedtime' ? 'bedtime' : (p === 'night' ? 'nighttime' : 'daytime'); }
var pvTimer = null;
function schedPreview(kind){
  if(!kind) return;
  clearTimeout(pvTimer);
  pvTimer = setTimeout(function(){
    var w = kind === 'day' ? num('day') : (kind === 'night' ? num('night') : num('bedl'));
    var bm = kind === 'bed' ? 1 : 0;
    clearTimeout(saveTimer); var args = [], k;
    for(k in pending){ if(pending.hasOwnProperty(k)) args.push(k + '=' + pending[k]); }
    pending = {};
    var go = function(){ sh(CTL + ' preview ' + Math.round(w) + ' 10 ' + bm, function(){ setTimeout(refresh, 800); }); };
    if(args.length) sh(CTL + ' set ' + args.join(' '), function(){ setTimeout(go, 400); }); else go();
  }, 500);
}
function stepper(key, lo, hi, stp, pv){
  return {l:function(){ setc(key, clamp(num(key) - stp, lo, hi)); schedPreview(pv); },
          r:function(){ setc(key, clamp(num(key) + stp, lo, hi)); schedPreview(pv); }};
}
function mix(o, p){ var k; for(k in p){ if(p.hasOwnProperty(k)) o[k] = p[k]; } return o; }
function toggler(key, pv){
  var f = function(){ setc(key, c(key) === '1' ? '0' : '1'); if(pv && c(key) === '1') schedPreview(pv); };
  return {l:f, r:f, ok:f};
}


// ---------- number-key time entry ----------
var tbuf = '', tkey = '', tTimer = null;
function tv(k){ return (tkey === k && tbuf) ? (tbuf + '_') : fmtTime(c(k)); }
function flipAmPm(hhmm){
  var p = String(hhmm).split(':'), h = (parseInt(p[0],10) || 0) + 12;
  return pad(h % 24) + ':' + pad(parseInt(p[1],10) || 0);
}
function commitTime(){
  clearTimeout(tTimer);
  var k = tkey, b = tbuf; tbuf = ''; tkey = '';
  if(!k || !b){ render(); return; }
  var h, m;
  if(b.length <= 2){ h = parseInt(b,10); m = 0; }
  else { h = parseInt(b.slice(0, b.length - 2),10); m = parseInt(b.slice(-2),10); }
  if(h > 24 || m > 59){ toast('that is not a time'); render(); return; }
  if(h <= 12){
    var pm;
    if(k === 'bed') pm = (h >= 6 && h <= 11);
    else if(k === 'start') pm = (h >= 3 && h <= 11);
    else pm = (h === 12);
    if(h === 12) h = pm ? 12 : 0; else if(pm) h += 12;
  }
  h = h % 24;
  setc(k, pad(h) + ':' + pad(m));
  toast('set to ' + fmtTime(pad(h) + ':' + pad(m)) + '  (OK flips AM/PM)', 3500);
}
function timeDigit(d){
  var cur = items()[sel[view]];
  if(!cur || !cur.tk) return false;
  if(tkey !== cur.tk){ tbuf = ''; tkey = cur.tk; }
  tbuf += String(d);
  render();
  clearTimeout(tTimer);
  if(tbuf.length >= 4) commitTime(); else tTimer = setTimeout(commitTime, 1600);
  return true;
}

// ---------- menus ----------
function mainItems(){
  var it = [];
  it.push(mix({t:'dusk', v:function(){ return c('enabled')==='1' ? 'on' : 'off'; }}, toggler('enabled')));
  var f = function(){ setc('sched', c('sched')==='sun' ? 'fixed' : 'sun'); };
  it.push({t:'night starts at', v:function(){ return c('sched')==='sun' ? 'sunset' : 'a set time'; }, l:f, r:f, ok:f});
  if(c('sched') === 'sun'){
    it.push({t:'location (zip)', v:function(){ return c('zip') ? c('zip') : 'not set ›'; },
             ok:function(){ view='zip'; sel.zip=0; render(); }});
  } else {
    it.push(mix({t:'night begins', tk:'start', v:function(){ return tv('start'); }},
      {l:function(){ setc('start', stepTime(c('start'), -1)); }, r:function(){ setc('start', stepTime(c('start'), 1)); }}));
    it.push(mix({t:'daytime begins', tk:'end', v:function(){ return tv('end'); }},
      {l:function(){ setc('end', stepTime(c('end'), -1)); }, r:function(){ setc('end', stepTime(c('end'), 1)); }}));
  }
  it.push(mix({t:'daytime warmth', v:function(){ return bar(num('day'),100) + ' ' + Math.round(num('day')) + '%'; }}, stepper('day', 0, 100, 5, 'day')));
  it.push(mix({t:'nighttime warmth', v:function(){ return bar(num('night'),100) + ' ' + Math.round(num('night')) + '%'; }}, stepper('night', 0, 100, 5, 'night')));
  it.push(mix({t:'nighttime dimming', v:function(){ return num('nlvl') <= 0 ? 'off' : bar(num('nlvl'),100) + ' ' + Math.round(num('nlvl')) + '%'; }}, stepper('nlvl', 0, 100, 5, 'night')));
  it.push(mix({t:'bedtime', v:function(){ return c('bedon')==='1' ? 'on' : 'off'; }}, toggler('bedon')));
  if(c('bedon') === '1'){
    it.push(mix({t:'bedtime is at', tk:'bed', v:function(){ return tv('bed'); }},
      {l:function(){ setc('bed', stepTime(c('bed'), -1)); }, r:function(){ setc('bed', stepTime(c('bed'), 1)); }}));
    it.push(mix({t:'bedtime warmth', v:function(){ return bar(num('bedl'),100) + ' ' + Math.round(num('bedl')) + '%'; }}, stepper('bedl', 0, 100, 5, 'bed')));
    it.push(mix({t:'bedtime dimming', v:function(){ return c('dim')==='1' ? 'on' : 'off'; }}, toggler('dim','bed')));
    if(c('dim') === '1'){
      it.push(mix({t:'dim by', v:function(){ return bar(num('dimlvl'),100) + ' ' + Math.round(num('dimlvl')) + '%' + (num('dimlvl') >= 100 ? ' (lowest)' : ''); }}, stepper('dimlvl', 0, 100, 5, 'bed')));
    }
    it.push({t:'skip bedtime tonight', v:function(){ return st.skip ? 'yes (yellow ×3)' : 'no (yellow ×3)'; },
      l:function(){ skipToggle(); }, r:function(){ skipToggle(); }, ok:function(){ skipToggle(); }});
  }
  it.push(mix({t:'fade length', v:function(){ return Math.round(num('ramp')) + ' min'; }}, stepper('ramp', 0, 180, 5)));
  it.push(mix({t:'daytime matches filmmaker', v:function(){ return c('fm')==='1' ? 'yes' : 'no'; }}, toggler('fm')));
  it.push(mix({t:'hdr & dolby vision', v:function(){ return c('hdr')==='1' ? 'warm them too' : 'leave alone'; }}, toggler('hdr')));
  it.push({t:'picture modes', v:function(){ return '›'; }, ok:function(){ view='modes'; sel.modes=0; render(); }});
  it.push({t:'preview nighttime', v:function(){ return ''; }, ok:function(){ preview(num('night'), 0, 'nighttime'); }});
  it.push({t:'preview bedtime', v:function(){ return ''; }, ok:function(){ preview(num('bedl'), 1, 'bedtime'); }});
  it.push({t:'undo all changes now', v:function(){ return ''; },
           ok:function(){ setc('enabled','0'); flush(); sh(CTL + ' restore', function(){ toast('picture settings restored, dusk is off'); setTimeout(refresh, 800); }); }});
  return it;
}
function preview(w, bm, label){
  flush();
  sh(CTL + ' preview ' + Math.round(w) + ' 15 ' + bm, function(){ toast('previewing ' + label + ' for 15 seconds'); setTimeout(refresh, 800); });
}
function skipToggle(){
  sh(CTL + ' skipbed toggle', function(){ setTimeout(refresh, 600); });
}
function modeItems(){
  var it = [], i;
  it.push({t:'‹ back', v:function(){ return ''; }, ok:function(){ view='main'; render(); }});
  for(i = 0; i < modes.length; i++){ (function(m){
    function cycle(dir){
      var v = modeVal(m);
      if(v === 'auto'){ setc('m_' + m, dir > 0 ? 'off' : '100'); return; }
      if(v === 'off'){ setc('m_' + m, dir > 0 ? '5' : 'auto'); return; }
      var n = parseInt(v, 10) + dir * 5;
      if(n < 5) setc('m_' + m, 'off'); else if(n > 100) setc('m_' + m, 'auto'); else setc('m_' + m, String(n));
    }
    it.push({t:modeLabel(m), dim:(isHdrMode(m) && c('hdr') !== '1'),
             v:function(){ var v = modeVal(m); return v === 'auto' ? 'normal' : (v === 'off' ? 'hands off' : v + '% as warm'); },
             l:function(){ cycle(-1); }, r:function(){ cycle(1); }, ok:function(){ cycle(1); }});
  })(modes[i]); }
  return it;
}
function locItems(){ return []; }
function items(){ return view === 'modes' ? modeItems() : (view === 'zip' ? [] : mainItems()); }

// ---------- zip entry ----------
function zipString(){ return zipDigits.join(''); }
function renderZip(){
  var h = '<div class="zipbox">', i;
  for(i = 0; i < 5; i++) h += '<div class="zd' + (i === zipPos ? ' on' : '') + '">' + zipDigits[i] + '</div>';
  h += '</div><div class="ziphelp">type digits, or ▲▼ change · ◀▶ move · OK set · BACK cancel</div>' +
       '<div class="ziphelp">' + (c('zip') ? 'current: ' + c('zip') + ' (' + num('lat').toFixed(1) + ', ' + num('lon').toFixed(1) + ')' : 'us zip codes only') + '</div>';
  document.getElementById('zipview').innerHTML = h;
}
function zipKey(k){
  if(k >= 48 && k <= 57){ zipDigits[zipPos] = k - 48; if(zipPos < 4) zipPos++; renderZip(); return true; }
  if(k === K.UP){ zipDigits[zipPos] = (zipDigits[zipPos] + 1) % 10; renderZip(); return true; }
  if(k === K.DOWN){ zipDigits[zipPos] = (zipDigits[zipPos] + 9) % 10; renderZip(); return true; }
  if(k === K.LEFT){ zipPos = Math.max(0, zipPos - 1); renderZip(); return true; }
  if(k === K.RIGHT){ zipPos = Math.min(4, zipPos + 1); renderZip(); return true; }
  if(k === K.OK){
    var z = zipString();
    sh(CTL + ' zip ' + z, function(out){
      if(out.indexOf('ok') === 0){ toast('location set from zip ' + z); view = 'main'; setTimeout(refresh, 500); render(); }
      else toast('zip ' + z + ' not found');
    });
    return true;
  }
  return false;
}

// ---------- render ----------
var track = document.getElementById('track');
function render(){
  document.getElementById('zipview').style.display = view === 'zip' ? 'block' : 'none';
  document.getElementById('listwrap').style.display = view === 'zip' ? 'none' : 'block';
  if(view === 'zip') renderZip();
  var it = items(), i = sel[view], html = '';
  if(i >= it.length) i = sel[view] = Math.max(0, it.length - 1);
  for(var n = 0; n < it.length; n++){
    html += '<div class="item' + (n === i ? ' sel' : '') + (it[n].dim ? ' dis' : '') + '" data-i="' + n + '">' +
            it[n].t + '<span class="v">' + (it[n].v ? it[n].v() : '') + '</span></div>';
  }
  track.innerHTML = html;
  var off = Math.max(0, i - 5) * 72;
  track.style.transform = 'translateY(' + (-off) + 'px)';
  document.getElementById('sub').textContent =
    view === 'modes' ? 'per picture mode' : (view === 'zip' ? 'your zip code' : 'warm color schedule');
  paintPanel();
}
function paintPanel(){
  var w = clamp(st.warmth || 0, 0, 100) / 100;
  var r = 255, g = Math.round(255 - 70 * w), b = Math.round(255 - 170 * w);
  document.getElementById('swatch').style.background = 'rgb(' + r + ',' + g + ',' + b + ')';
  var cv = document.getElementById('curve'), x = cv.getContext('2d'), W = cv.width, H = cv.height, i;
  x.clearRect(0, 0, W, H);
  x.strokeStyle = '#222'; x.lineWidth = 2; x.strokeRect(1, 1, W - 2, H - 2);
  if(curve.length > 1){
    x.beginPath(); x.moveTo(0, H);
    for(i = 0; i < curve.length; i++) x.lineTo(i / (curve.length - 1) * W, H - 6 - (H - 14) * clamp(curve[i], 0, 100) / 100);
    x.lineTo(W, H); x.closePath(); x.fillStyle = 'rgba(255,154,60,.35)'; x.fill();
    x.beginPath();
    for(i = 0; i < curve.length; i++){
      var px = i / (curve.length - 1) * W, py = H - 6 - (H - 14) * clamp(curve[i], 0, 100) / 100;
      if(i === 0) x.moveTo(px, py); else x.lineTo(px, py);
    }
    x.strokeStyle = '#ff9a3c'; x.lineWidth = 3; x.stroke();
  }
  var d = new Date(), h = d.getHours();
  document.getElementById('ax0').textContent = 'now';
  document.getElementById('ax1').textContent = fmtTime(pad((h + 12) % 24) + ':00');
  document.getElementById('ax2').textContent = fmtTime(pad(h) + ':00');
  var s = '';
  if(st.error) s += '<span class="err">' + st.error + '</span><br>';
  if(ready && st.daemon === false) s += '<span class="err">background service is not running</span><br>';
  s += (c('enabled') === '1' ? '' : 'dusk is <b>off</b><br>');
  s += 'it is <b>' + phaseName(st.phase) + '</b> · warmth <b>' + Math.round(st.warmth || 0) + '%</b><br>';
  if(st.skip) s += 'bedtime <b>skipped tonight</b><br>';
  if(st.sunset && c('sched') === 'sun') s += 'sunset <b>' + fmtTime(st.sunset) + '</b> · sunrise <b>' + fmtTime(st.sunrise) + '</b><br>';
  s += (ready ? '' : 'talking to the tv…');
  document.getElementById('stat').innerHTML = s;
}

// ---------- data ----------
function refresh(){
  sh(CTL + ' status', function(out){
    var j = null;
    try{ j = JSON.parse(out); }catch(e){}
    if(j){
      var k, nc = j.config || {};
      for(k in pending){ if(pending.hasOwnProperty(k)) nc[k] = pending[k]; }
      cfg = nc; st = j.status || {}; modes = j.modes || modes; curve = j.curve || []; ver = j.v || '';
      ready = true;
      if(j.status && j.status.daemon === false && !setupDone){ setupDone = true; sh(CTL + ' setup', function(){ setTimeout(refresh, 3000); }); }
    } else { st = {error: 'dusk service not found. reinstall from homebrew channel.'}; ready = true; }
    if(view !== 'zip') render(); else paintPanel();
  });
}
function clock(){
  var d = new Date();
  document.getElementById('clock').textContent = fmtTime(pad(d.getHours()) + ':' + pad(d.getMinutes()));
}

// ---------- input ----------
function act(name){
  var it = items(), cur = it[sel[view]];
  if(!cur) return;
  if(name === 'ok' && cur.tk){ setc(cur.tk, flipAmPm(c(cur.tk))); return; }
  if(cur[name]) cur[name]();
  else if(name === 'ok' && cur.r) cur.r();
}
document.addEventListener('keydown', function(e){
  var k = e.keyCode, n = items().length;
  if(view === 'zip'){
    if(k === K.BACK || k === K.ESC){ view = 'main'; render(); e.preventDefault(); return; }
    if(zipKey(k)) e.preventDefault();
    return;
  }
  var dg = (k >= 48 && k <= 57) ? k - 48 : ((k >= 96 && k <= 105) ? k - 96 : -1);
  if(dg >= 0 && view === 'main'){ if(timeDigit(dg)) e.preventDefault(); return; }
  if(tbuf && (k === K.UP || k === K.DOWN || k === K.LEFT || k === K.RIGHT || k === K.BACK)){ tbuf = ''; tkey = ''; clearTimeout(tTimer); }
  if(k === K.UP){ sel[view] = (sel[view] + n - 1) % n; render(); e.preventDefault(); }
  else if(k === K.DOWN){ sel[view] = (sel[view] + 1) % n; render(); e.preventDefault(); }
  else if(k === K.LEFT){ act('l'); e.preventDefault(); }
  else if(k === K.RIGHT){ act('r'); e.preventDefault(); }
  else if(k === K.OK){ act('ok'); e.preventDefault(); }
  else if(k === K.BACK || k === K.ESC || k === K.BS){
    if(view !== 'main'){ view = 'main'; render(); }
    else { flush(); try{ window.PalmSystem && window.PalmSystem.platformBack(); }catch(x){} }
    e.preventDefault();
  }
});
function rowAt(e){
  var t = e.target; while(t && t !== track && !(t.getAttribute && t.getAttribute('data-i'))) t = t.parentNode;
  if(!t || t === track) return -1;
  var i = parseInt(t.getAttribute('data-i'), 10); return isNaN(i) ? -1 : i;
}
track.addEventListener('mousemove', function(e){ var i = rowAt(e); if(i >= 0 && i !== sel[view]){ sel[view] = i; render(); } });
track.addEventListener('click', function(e){
  var i = rowAt(e); if(i < 0) return;
  sel[view] = i;
  var it = items(), half = e.clientX > 800 && it[i] && it[i].r && !it[i].ok;
  act(half ? 'r' : 'ok');
});
document.addEventListener('wheel', function(e){
  if(view === 'zip') return;
  var n = items().length;
  sel[view] = clamp(sel[view] + (e.deltaY > 0 ? 1 : -1), 0, n - 1); render();
});
document.addEventListener('webOSRelaunch', function(){ refresh(); });
document.addEventListener('visibilitychange', function(){ if(!document.hidden) refresh(); });

render(); clock(); refresh();
setInterval(clock, 20000);
setInterval(function(){ if(!document.hidden) refresh(); }, 6000);
})();
