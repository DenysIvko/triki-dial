const items = [
  ["Volume", "M3 9h4l5-4v14l-5-4H3z M16 8q4 4 0 8 M19 5q7 7 0 14"],
  ["Play/Pause", "M3 5l9 7-9 7z M16 5v14 M21 5v14"],
  ["Files", "M2 5h8l2 3h10v12H2z M2 10h20"],
  ["Browser", "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0 M2 12h20 M12 2q-8 10 0 20 8-10 0-20"],
  ["New tab", "M3 4h18v16H3z M3 8h18 M12 11v6 M9 14h6"],
  ["Shortcut", "M3 8l9-5 9 5-9 5z M3 12l9 5 9-5 M3 16l9 5 9-5"]
];
const el = id => document.getElementById(id);
let index = 0, level = 42, mode = false, playing = false, reset;
const buttons = items.map(([name, path], i) => {
  const button = document.createElement('button');
  const angle = 2 * Math.PI * i / items.length;
  button.style.left = 50 + 34 * Math.sin(angle) + '%';
  button.style.top = 50 - 34 * Math.cos(angle) + '%';
  button.innerHTML = '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="' + path + '"/></svg>' + name;
  button.onclick = () => { index = i; mode = false; draw(); };
  el('items').appendChild(button);
  return button;
});
function draw(message) {
  clearTimeout(reset);
  buttons.forEach((b, i) => {
    b.classList.toggle('active',i === index);
    b.setAttribute('aria-pressed',String(i === index));
  });
  el('pointer').style.transform = 'rotate(' + 360 * index / items.length + 'deg)';
  el('counter').textContent = mode ? 'VOLUME' : (index + 1) + ' / ' + items.length;
  el('selection').textContent = mode ? level + '%' : items[index][0];
  el('hint').textContent = message || (mode ? 'Click to finish' : 'Click to try');
  if (mode || message) reset = setTimeout(() => { mode = false; draw(); }, mode ? 4000 : 1400);
}
function turn(direction) {
  if (mode) level = Math.min(100, Math.max(0,level + direction * 2));
  else index = (index + direction + items.length) % items.length;
  draw();
}
function clickDial() {
  if (index === 0) { mode = !mode; draw(); }
  else if (index === 1) { playing = !playing; draw(playing ? 'Playing' : 'Paused'); }
  else draw('Demo selected');
}
el('center').onclick = clickDial;
el('prev').onclick = () => turn(-1);
el('next').onclick = () => turn(1);
const dial = document.querySelector('.dial');
dial.addEventListener('keydown', e => {
  if (e.key === 'ArrowRight' || e.key === 'ArrowLeft') {
    e.preventDefault(); turn(e.key === 'ArrowRight' ? 1 : -1);
  } else if (e.target === dial && e.key === 'Enter') clickDial();
  else if (e.key === 'Escape') { mode = false; draw(); }
});
let lastWheel = -Infinity;
dial.addEventListener('wheel', e => {
  if (e.ctrlKey || !e.deltaY) return;
  e.preventDefault();
  if (e.timeStamp - lastWheel > 130) { turn(Math.sign(e.deltaY)); lastWheel = e.timeStamp; }
}, {passive:false});
draw();
