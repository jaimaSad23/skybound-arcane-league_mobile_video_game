const $ = id => document.getElementById(id);
const press = (buttons, on) => buttons.forEach(b => b.setAttribute("aria-pressed", b === on));

// team sheet
$("name").oninput = e => $("shirt-name").textContent = e.target.value.trim() || "Rowan Vale";
$("number").oninput = e => $("shirt-number").textContent = e.target.value.slice(0, 2) || "7";
const colours = document.querySelectorAll(".colours button");
colours.forEach(b => b.onclick = () => {
  press(colours, b);
  $("shirt-house").textContent = b.textContent;
  $("robe").style.setProperty("--a", b.dataset.a);
  $("robe").style.setProperty("--b", b.dataset.b);
});

// screen tour
const doors = document.querySelectorAll(".doors button");
doors.forEach(b => b.onclick = () => {
  press(doors, b);
  $("stage").src = "images/" + b.dataset.img + ".jpg";
  $("stage").alt = b.dataset.says;
  $("caption").textContent = b.dataset.says;
});

// drifting gold motes, still for people who ask for less motion
const canvas = $("motes"), pen = canvas.getContext("2d"), pause = $("pause");
const motes = Array.from({ length: 60 }, () => ({ x: Math.random(), y: Math.random(), r: 1 + Math.random() * 2, v: .0003 + Math.random() * .0008 }));
let moving = !matchMedia("(prefers-reduced-motion: reduce)").matches;
function draw() {
  canvas.width = canvas.clientWidth; canvas.height = canvas.clientHeight;
  pen.fillStyle = "rgba(240, 200, 110, .7)";
  for (const m of motes) {
    if (moving) m.y = (m.y - m.v + 1) % 1;
    pen.beginPath(); pen.arc(m.x * canvas.width, m.y * canvas.height, m.r, 0, 7); pen.fill();
  }
  if (moving) requestAnimationFrame(draw);
}
pause.hidden = !moving;
pause.onclick = () => { moving = !moving; pause.textContent = moving ? "Hold it still" : "Let it drift"; if (moving) draw(); };
draw();
