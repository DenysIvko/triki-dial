const items = [
  ["Głośność", "M3 9h4l5-4v14l-5-4H3z M16 8q4 4 0 8 M19 5q7 7 0 14"],
  ["Odtwórz/pauza", "M3 5l9 7-9 7z M16 5v14 M21 5v14"],
  ["Pliki", "M2 5h8l2 3h10v12H2z M2 10h20"],
  ["Internet", "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0 M2 12h20 M12 2q-8 10 0 20 8-10 0-20"],
  ["Nowa karta", "M3 4h18v16H3z M3 8h18 M12 11v6 M9 14h6"],
  ["Skrót", "M3 8l9-5 9 5-9 5z M3 12l9 5 9-5 M3 16l9 5 9-5"]
];
const el = id => document.getElementById(id);
let index = 0, level = 42, mode = false, playing = false, reset;
const buttons = items.map(([name, path], i) => {
  const button = document.createElement('button');
  const angle = 2 * Math.PI * i / items.length;
  button.style.left = 50 + 34 * Math.sin(angle) + '%';
  button.style.top = 50 - 34 * Math.cos(angle) + '%';
  button.innerHTML = '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="' + path + '"/></svg>' + name;
  button.onclick = () => selectItem(i);
  el('items').appendChild(button);
  return button;
});
function draw(message) {
  clearTimeout(reset);
  buttons.forEach((b, i) => {
    b.classList.toggle('active',i === index);
    b.setAttribute('aria-pressed',String(i === index));
  });
  dial.classList.toggle('volume', mode);
  const angle = mode ? level * 3.6 : 360 * index / items.length;
  el('pointer').style.transform = 'rotate(' + angle + 'deg)';
  el('pointer').hidden = false;
  el('ring').style.setProperty('--fill', angle + 'deg');
  el('instructions').textContent = mode ? 'Przeciągnij pierścień' : 'Wypróbuj koło';
  el('prev').setAttribute('aria-label', mode ? 'Ścisz' : 'Obróć w lewo');
  el('next').setAttribute('aria-label', mode ? 'Podgłośnij' : 'Obróć w prawo');
  el('speaker').firstElementChild.setAttribute('d', level ? items[0][1] : 'M3 9h4l5-4v14l-5-4H3z M16 9l6 6 M16 15l6-6');
  el('counter').textContent = mode ? 'GŁOŚNOŚĆ' : (index + 1) + ' / ' + items.length;
  el('selection').textContent = mode ? level + '%' : items[index][0];
  el('hint').textContent = message || (mode ? 'Kliknij, aby zakończyć' : 'Kliknij, aby wybrać');
  if ((mode && !drag) || message) reset = setTimeout(() => { mode = false; draw(); }, mode ? 4000 : 1400);
}
function selectItem(i) {
  const changed = index !== i;
  index = i;
  mode = false;
  draw();
  if (changed) dial.dispatchEvent(new Event('triki:selection'));
}
function adjustVolume(value) {
  const changed = level !== value;
  level = value;
  draw();
  if (changed) dial.dispatchEvent(new Event('triki:volume'));
}
function turn(direction) {
  if (mode) adjustVolume(Math.min(100, Math.max(0, level + direction * 2)));
  else selectItem((index + direction + items.length) % items.length);
}
function clickDial() {
  const closing = mode;
  if (index === 0) { mode = !mode; draw(); }
  else if (index === 1) { playing = !playing; draw(playing ? 'Odtwarzanie' : 'Pauza'); }
  else draw('Wybrano skrót');
  if (!closing) dial.dispatchEvent(new Event('triki:confirm'));
}
el('center').onclick = clickDial;
el('prev').onclick = () => turn(-1);
el('next').onclick = () => turn(1);
const dial = document.querySelector('.dial');
const ring = el('ring');
let drag;
function angleAt(event) {
  const box = ring.getBoundingClientRect();
  return Math.atan2(event.clientY - box.top - box.height / 2, event.clientX - box.left - box.width / 2);
}
ring.onpointerdown = e => {
  if (!mode || drag || e.button !== 0) return;
  ring.setPointerCapture(e.pointerId);
  drag = { id: e.pointerId, angle: angleAt(e), value: level };
  clearTimeout(reset);
};
ring.onpointermove = e => {
  if (!mode || drag?.id !== e.pointerId) return;
  const angle = angleAt(e);
  const delta = angle - drag.angle;
  // Take the short path across the angle discontinuity and stop at either end.
  const turns = Math.atan2(Math.sin(delta), Math.cos(delta)) / (2 * Math.PI);
  drag.angle = angle;
  drag.value = Math.max(0, Math.min(100, drag.value + turns * 100));
  adjustVolume(Math.round(drag.value));
};
ring.onlostpointercapture = e => {
  if (drag?.id !== e.pointerId) return;
  drag = undefined;
  draw();
};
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
