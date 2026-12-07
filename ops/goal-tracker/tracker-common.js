const FPT = (function () {
  const fmt = n => Math.round(n).toLocaleString('en-US');
  const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const SW = { white: '#ffffff', w: '#ffffff', almond: '#eadfc8', a: '#eadfc8', bronze: '#6b4f3a', black: '#1c1c1c', bl: '#1c1c1c', 'desert sand': '#d4b88a', ds: '#d4b88a', clay: '#b86a4f', gray: '#8b9097', grey: '#8b9097', gry: '#8b9097' };
  const swatch = c => SW[String(c || '').toLowerCase()] || '#c9d1db';
  const sw = c => '<span class="sw" style="background:' + swatch(c) + '"></span>';
  const cls = p => p >= 100 ? 'met' : (p >= 70 ? 'on' : 'behind');
  const label = p => p >= 100 ? 'Goal met' : (p >= 70 ? 'On track' : 'Behind');
  // header + "data is old" watchdog: the page is rebuilt by the host script, so an old build means the feed has stopped
  function header(D) {
    document.getElementById('title').textContent = D.title;
    document.getElementById('sub').textContent = D.sub;
    document.getElementById('last').textContent = D.lastBooked ? 'Last rack booked ' + D.lastBooked : 'No racks booked in this period';
    document.getElementById('gen').textContent = 'Updated ' + D.generated;
    if (D.sample) document.getElementById('pill').style.display = 'inline-block';
    const el = document.getElementById('stale');
    const check = () => {
      const mins = (Date.now() - D.generatedEpoch) / 60000;
      if (D.erpDown) {   // the feed is running but failed its last cycle: say why, and that these are the last good numbers
        const t = String(D.erpDown.since).replace('T', ' ').slice(11, 16);
        el.style.display = 'block'; el.className = 'bad';
        el.textContent = D.erpDown.reason + ' since ' + t + '. These numbers are the last good ones, from ' + String(D.generated).replace(/^.*, /, '').replace(/:\d\d /, ' ') + ' (' + (mins < 2 ? 'under 2 minutes' : Math.round(mins) + ' minutes') + ' old). They will update by themselves when it is back.';
      }
      else if (mins > 1) { el.style.display = 'block'; el.className = mins > 3 ? 'bad' : ''; el.textContent = 'These numbers are ' + (mins < 2 ? 'over a minute' : Math.round(mins) + ' minutes') + ' old. The ERP feed on the host PC may have stopped.'; }
      else el.style.display = 'none';
    };
    check(); setInterval(check, 15000);
  }
  function animateBars() { setTimeout(() => document.querySelectorAll('.fill').forEach(f => f.style.width = f.dataset.w + '%'), 120); }
  return { fmt, esc, swatch, sw, cls, label, header, animateBars };
})();
