/* ---------- shell: tabs, folder connection, refresh, printing ---------- */
var APP = { tab: 'trends', part: null, saved: null };
var TABS = ['trends', 'report', 'avg', 'drift'];
function setStatus(t) { $('status').textContent = t; }
function updateStatus() {
  if (!SRC) { setStatus('No folder connected'); return; }
  var t = DB.nScans + ' scans · ' + Object.keys(DB.parts).length + ' parts';
  if (QUEUE.running) t += ' · analysing pictures ' + QUEUE.done + '/' + QUEUE.total; else if (Object.keys(PARTS).length) { var nA = 0; Object.keys(AN).forEach(function (k) { if (AN[k].ok) nA++; }); t += ' · ' + nA + ' pictures analysed'; }
  if (APP.libNote) t += ' · ' + APP.libNote;
  setStatus(t);
  $('prog').style.width = QUEUE.running && QUEUE.total ? (100 * QUEUE.done / QUEUE.total) + '%' : '0';
}
function showTab(t) {
  APP.tab = t; try { localStorage.setItem('scanqc.tab', t); } catch (e) { }
  TABS.forEach(function (x) { $('v-' + x).className = 'view' + (x === t ? ' on' : ''); $('t-' + x).className = x === t ? 'on' : ''; });
  $('partwrap').style.visibility = t === 'drift' ? 'hidden' : '';
  refreshActive();
}
function refreshActive() {
  if (!SRC || !APP.part) return;
  if (APP.tab === 'trends') renderTrends(); else if (APP.tab === 'report') renderReport(); else if (APP.tab === 'avg') renderAvg(); else if (APP.tab === 'drift') renderDrift();
  if (APP.tab === 'drift') { $('dr-only').parentNode.style.display = ''; }
  updateStatus();
}
function fillParts() {
  linkPartsById(Object.keys(DB.parts));
  var ps = Object.keys(DB.parts).sort(function (a, b) { return (PARTS[b] ? 1e6 : 0) + DB.parts[b].n - ((PARTS[a] ? 1e6 : 0) + DB.parts[a].n); });
  $('part').innerHTML = ps.map(function (p) { return '<option value="' + esc(p) + '">' + esc(p) + ' (' + DB.parts[p].n + ')' + (PARTS[p] ? ' ✓' : '') + (profileTag(p) ? ' · ' + profileTag(p) : '') + '</option>'; }).join('');
  if (!APP.part || !DB.parts[APP.part]) APP.part = ps[0];
  $('part').value = APP.part;
}
async function afterSync(changed) {
  if (changed || !APP.part) { fillParts(); }
  $('splash').style.display = 'none'; $('main').style.display = '';
  refreshActive(); runQueue();
}
async function connect(src, label) {
  SRC = src; $('srcname').textContent = label || src.name; setStatus('Connecting…'); $('splash').style.display = 'none'; $('main').style.display = '';
  try {
    await loadAnalysisCache(); var ch = await syncFolder({ force: true });
    if (!DB.nScans) { setStatus('No scan data found in this folder'); $('splash').style.display = ''; $('main').style.display = 'none'; $('splash-msg').textContent = 'No scanner files were found. If this is a hub, check that the scanner PC is sending files; otherwise pick the Scanner folder.'; return; }
    await afterSync(ch);
  } catch (e) { setStatus('Could not read the folder: ' + e); console.error(e); }
}
var polling = false;
async function poll() {
  if (!SRC || polling || !$('auto').checked || document.hidden) return; polling = true;
  try { var ch = await syncFolder({ again: true }); if (ch) { await afterSync(true); } else if (!QUEUE.running) { runQueue(); } } catch (e) { setStatus('Folder read failed: ' + e); }
  polling = false;
}
async function pickFolder() {
  if (!window.showDirectoryPicker) { alert('This browser cannot open folders. Use Microsoft Edge or Google Chrome.'); return; }
  try {
    var h = await window.showDirectoryPicker({ id: 'fp-scanqc', mode: 'read' }); h = await resolveDir(h); await kvPut('dir', h); connect(DirSource(h), h.name);
  } catch (e) { if (e && e.name !== 'AbortError') setStatus('Could not open the folder: ' + e); }
}
async function reconnectSaved() {
  var h = await kvGet('dir'); if (!h) return false;
  try {
    var perm = await h.queryPermission({ mode: 'read' });
    if (perm === 'granted') { connect(DirSource(h), h.name); return true; }
    APP.saved = h; $('btn-reconnect').style.display = ''; $('btn-reconnect').textContent = 'Reconnect to “' + h.name + '”'; return false;
  } catch (e) { return false; }
}
function printView(title) {
  var old = document.title; document.title = title;
  var st = document.getElementById('pgsize') || document.head.appendChild(Object.assign(document.createElement('style'), { id: 'pgsize' }));
  st.textContent = '@page{size:' + (APP.tab === 'trends' ? 'landscape' : 'portrait') + ';margin:8mm}';
  $('phead').textContent = title + '  ·  printed ' + new Date().toLocaleString();
  document.body.setAttribute('data-print', APP.tab);
  var done = function () { document.title = old; window.removeEventListener('afterprint', done); };
  window.addEventListener('afterprint', done);
  prepPrint(); setTimeout(function () { window.print(); }, 250);
}
function prepPrint() { // redraw canvases at the size they will print
  if (APP.tab === 'trends') trDrawAll(); else if (APP.tab === 'report' && RP.map) RP.map.snapshot(); else if (APP.tab === 'avg' && AV.map) AV.map.snapshot();
}
window.addEventListener('beforeprint', function () { document.body.setAttribute('data-print', APP.tab); prepPrint(); });

function init() {
  TABS.forEach(function (t) { $('t-' + t).onclick = function () { showTab(t); }; });
  $('part').onchange = function () { APP.part = this.value; try { localStorage.setItem('scanqc.part', APP.part); } catch (e) { } RP.id = null; refreshActive(); };
  $('btn-connect').onclick = pickFolder; $('splash-connect').onclick = pickFolder;
  $('btn-reconnect').onclick = async function () { try { var p = await APP.saved.requestPermission({ mode: 'read' }); if (p === 'granted') { connect(DirSource(APP.saved), APP.saved.name); $('btn-reconnect').style.display = 'none'; } } catch (e) { setStatus('Permission not granted'); } };
  $('btn-refresh').onclick = async function () { if (!SRC) return; setStatus('Refreshing…'); var ch = await syncFolder({ again: true, force: true }); await afterSync(true); };
  trWire(); rpWire(); avWire(); drWire();
  setInterval(poll, 120000);
  document.addEventListener('visibilitychange', function () { if (!document.hidden) poll(); });
  var q = new URLSearchParams(location.search), http = q.get('http');
  try { var t = localStorage.getItem('scanqc.tab'); if (t && TABS.indexOf(t) >= 0) APP.tab = t; APP.part = localStorage.getItem('scanqc.part') || null; } catch (e) { }
  TABS.forEach(function (x) { $('v-' + x).className = 'view' + (x === APP.tab ? ' on' : ''); $('t-' + x).className = x === APP.tab ? 'on' : ''; });
  $('partwrap').style.visibility = APP.tab === 'drift' ? 'hidden' : '';
  var libUrl = q.get('lib');   // testing only: ?lib=<url of a library .json>
  var libReady = libUrl ? fetch(libUrl).then(function (r) { return r.json(); }).then(function (j) { applyLibrary(j); return true; }) : loadLibrary();
  libReady.catch(function (e) { return String(e); }).then(function (r) {
    if (r !== true) APP.libNote = 'part library not loaded (' + r + ')';
    var dev = window.FP_DEVICE;
    if (http) connect(HttpSource(http), 'test data');
    else if (dev && dev.url && dev.email) { $('btn-connect').style.display = 'none'; connect(CloudSource(dev), 'the cloud'); }   // this PC is set up: read the scanner files from the cloud, no folder to pick
    else reconnectSaved().then(function (ok) { if (!ok) setStatus(APP.libNote ? 'No folder connected - ' + APP.libNote : 'No folder connected'); });
  });
}
init();
