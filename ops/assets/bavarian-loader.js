// Usage: setLoaderState(document.querySelector('.bp-loader'), 'intro' | 'loading' | 'ready')
function setLoaderState(svg, state) {
  if (svg.dataset.state === state) return;
  if (svg.dataset.state === 'loading') {            // freeze bars at current height so the next state eases from there
    const bars = svg.querySelectorAll('.bar');
    bars.forEach(b => { b.style.transition = 'none'; b.style.transform = getComputedStyle(b).transform; });
    svg.dataset.state = state;
    svg.getBoundingClientRect();                    // force reflow
    bars.forEach(b => { b.style.transition = ''; b.style.transform = ''; });
  } else {
    svg.dataset.state = state;
  }
}
