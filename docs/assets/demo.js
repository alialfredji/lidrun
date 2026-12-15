// Clickable copies of the lidrun menu and welcome window. Demo data only, nothing real happens.
const svg = (inner, fill = false) =>
  `<svg viewBox="0 0 24 24" fill="${fill ? "currentColor" : "none"}" stroke="${fill ? "none" : "currentColor"}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${inner}</svg>`;
const I = {
  bolt: svg('<path d="M13.5 2 5 13.5h6L10 22l9-12h-6.2z"/>', true),
  warn: svg('<path d="M12 3.5 2.5 20h19z" fill="currentColor" stroke="currentColor" stroke-width="1.5"/><path d="M12 10v4.5M12 17.2v.1" stroke="var(--mx-orange)" stroke-width="2.4"/>'),
  pause: svg('<rect x="7" y="5" width="3.5" height="14" rx="1"/><rect x="13.5" y="5" width="3.5" height="14" rx="1"/>', true),
  moonz: svg('<path d="M19 14.5A7.5 7.5 0 0 1 9.5 5a7.5 7.5 0 1 0 9.5 9.5z"/>', true),
  hand: svg('<path d="M8.5 12V5.5a1.5 1.5 0 0 1 3 0V11m0-6.5V4a1.5 1.5 0 0 1 3 0v7m0-5.5a1.5 1.5 0 0 1 3 0V13m-9-1V9.5a1.5 1.5 0 0 0-3 0V15a7 7 0 0 0 7 7h1a6 6 0 0 0 6-6V9.5a1.5 1.5 0 0 0-3 0"/>'),
  laptop: svg('<rect x="5" y="5.5" width="14" height="9.5" rx="1.5"/><path d="M2.5 18.5h19"/>'),
  laptopOff: svg('<rect x="5" y="5.5" width="14" height="9.5" rx="1.5"/><path d="M2.5 18.5h19M4 3l16 16"/>'),
  sun: svg('<circle cx="12" cy="12" r="3.5"/><path d="M12 2.5v2.5M12 19v2.5M2.5 12H5M19 12h2.5M5.3 5.3l1.8 1.8M16.9 16.9l1.8 1.8M5.3 18.7l1.8-1.8M16.9 7.1l1.8-1.8"/>'),
  sunOn: svg('<circle cx="12" cy="12" r="4" fill="currentColor"/><path d="M12 2.5v2.5M12 19v2.5M2.5 12H5M19 12h2.5M5.3 5.3l1.8 1.8M16.9 16.9l1.8 1.8M5.3 18.7l1.8-1.8M16.9 7.1l1.8-1.8"/>'),
  chev: svg('<path d="m7 10 5 5 5-5"/>'),
  gear: svg('<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>'),
  moon: svg('<path d="M19 14.5A7.5 7.5 0 0 1 9.5 5a7.5 7.5 0 1 0 9.5 9.5z"/>'),
  power: svg('<path d="M12 3v8M6.6 6.6a8 8 0 1 0 10.8 0"/>'),
  check: svg('<path d="m5 12.5 4.5 4.5L19 7.5"/>'),
  checkCircle: svg('<circle cx="12" cy="12" r="9" fill="currentColor" stroke="none"/><path d="m8 12.3 2.8 2.7L16 9.5" stroke="#fff" stroke-width="2"/>'),
  gears: svg('<circle cx="12" cy="12" r="3"/><path d="M12 3v2.5M12 18.5V21M3 12h2.5M18.5 12H21M5.6 5.6l1.8 1.8M16.6 16.6l1.8 1.8M5.6 18.4l1.8-1.8M16.6 7.4l1.8-1.8"/>'),
  spark: svg('<path d="M12 3c.5 4.5 4.5 8.5 9 9-4.5.5-8.5 4.5-9 9-.5-4.5-4.5-8.5-9-9 4.5-.5 8.5-4.5 9-9z"/>', true),
  code: svg('<path d="m9 7-5 5 5 5M15 7l5 5-5 5"/>'),
};
const esc = (t) => String(t).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
const reduce = () => matchMedia("(prefers-reduced-motion: reduce)").matches;
const ORDER = { waiting: 0, idle: 1, working: 2 };
const WORD = { working: "Working in", waiting: "Needs your OK in", idle: "Your turn in" };
const clock = () => new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
const later = (min) => new Date(Date.now() + min * 60000).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });

/**
 * The lidrun menu. opts.state is the starting state, opts.parts picks what to show,
 * opts.tip is the line under the demo, opts.onJump(run) runs when a session is clicked.
 */
export function mountMenu(root, opts) {
  const s = Object.assign({ on: true, lid: true, stay: null, screen: false, battery: 74, plugged: false, heat: "Normal", floor: 20, runs: [] }, structuredClone(opts.state));
  const parts = opts.parts || ["bar", "head", "agents", "tiles", "stats", "menu"];
  const has = (p) => parts.includes(p);
  const tip = opts.tip;
  const say = (html) => { if (tip) tip.innerHTML = html; };
  if (tip && opts.hint) say(opts.hint);

  root.classList.add("mx");
  root.innerHTML = `
    ${has("bar") ? `<div class="mx-bar"><span class="ghost"></span><button type="button" class="mx-mbi" data-act="panel" aria-expanded="true"></button><span>${clock()}</span></div>` : ""}
    <div class="mx-panel">
      ${has("head") ? `<div class="mx-head" data-r="head"></div>` : ""}
      ${has("agents") ? `<div class="mx-mod mx-agents" data-r="agents"></div>` : ""}
      ${has("tiles") ? `<div class="mx-tiles" data-r="tiles"></div>` : ""}
      ${has("stats") ? `<div class="mx-mod mx-stats">
        <div class="mx-row"><span>Battery</span><span class="mx-bat">
          <span class="mx-barw"><span class="track"><i class="fill"></i><i class="floor"></i></span>
            <input type="range" min="1" max="100" value="${s.battery}" aria-label="Battery level, drag to try"></span>
          <button type="button" class="mx-link mx-val" data-act="plug" aria-label="Plug in or unplug"></button></span></div>
        <div class="mx-row"><span>Heat</span><button type="button" class="mx-link" data-act="heat" data-r="heat"></button></div>
        <div class="mx-row"><span>Sleeps at</span><span data-r="floor"></span></div>
      </div>` : ""}
      ${has("menu") ? `<div class="mx-menu">
        <button type="button" data-act="settings">${I.gear}Settings…<kbd>⌘,</kbd></button>
        <button type="button" data-act="sleep">${I.moon}Sleep Now</button>
        <button type="button" data-act="quit">${I.power}Quit lidrun<kbd>⌘Q</kbd></button>
      </div>` : ""}
    </div>
    ${has("menu") ? `<div class="mx-over" data-r="over" role="button" tabindex="-1">Your Mac is asleep.<br>Click to wake it.</div>
    <div class="mx-gone" data-r="gone" hidden><span>lidrun is closed.</span><button type="button" class="btn btn-secondary" data-act="reopen">Open lidrun again</button></div>` : ""}`;
  const $ = (r) => root.querySelector(`[data-r="${r}"]`);

  const holds = () => s.runs.some((r) => r.st !== "idle") || s.stay;
  const reason = () => {
    if (s.heat === "Hot") return "Your Mac is too hot.";
    if (!s.plugged && s.battery <= s.floor) return `Battery at ${s.battery}%, at or below your ${s.floor}% floor.`;
    return "";
  };
  const mood = () => (!s.on ? "off" : holds() ? (reason() ? "blocked" : "holding") : "idle");
  const TITLE = { off: "lidrun is off", holding: "Keeping your Mac awake", blocked: "Letting your Mac sleep", idle: "Nothing running" };
  const ICON = { off: I.pause, holding: I.bolt, blocked: I.warn, idle: I.moonz };

  function renderBar() {
    const b = root.querySelector(".mx-mbi");
    if (!b) return;
    const m = mood();
    b.innerHTML = m === "off" ? I.pause : s.runs.some((r) => r.st === "waiting") ? I.hand : m === "blocked" ? I.warn.replace("var(--mx-orange)", "var(--mx-panel)") : m === "holding" ? I.bolt : I.moonz;
    b.setAttribute("aria-label", "lidrun in the menu bar. Click to open or close the menu");
  }
  function renderHead() {
    const h = $("head"); if (!h) return;
    const m = mood(), sub = m === "blocked" ? reason() : "";
    h.innerHTML = `<span class="mx-ic ${m}">${ICON[m]}</span>
      <span class="mx-ht"><b>${TITLE[m]}</b>${sub ? `<small>${sub}</small>` : ""}</span>
      <button type="button" class="mx-sw" role="switch" aria-checked="${s.on}" data-act="power" aria-label="lidrun on or off"><i></i></button>`;
  }
  function count() {
    const n = (st) => s.runs.filter((r) => r.st === st).length;
    const p = [];
    if (n("waiting")) p.push(`${n("waiting")} need${n("waiting") === 1 ? "s" : ""} you`);
    if (n("working")) p.push(`${n("working")} working`);
    if (n("idle")) p.push(`${n("idle")} your turn`);
    return p.join(", ");
  }
  function renderAgents(fresh) {
    const a = $("agents"); if (!a) return;
    const runs = s.runs.map((r, i) => ({ ...r, i })).sort((x, y) => ORDER[x.st] - ORDER[y.st]);
    a.innerHTML = `<div class="mx-mh"><span>Agents</span><span>${count()}</span></div>` +
      (runs.length ? runs.map((r) => `<button type="button" class="mx-run${r.i === fresh ? " new" : ""}" data-act="jump" data-i="${r.i}" aria-label="${esc(r.t)}, ${WORD[r.st].replace(" in", "")}. Open its tab">
        <i class="dot ${r.st}"></i><span class="t"><b>${esc(r.t)}</b><small>${WORD[r.st]} ${esc(r.where)}</small></span><span class="age">${r.age}</span></button>`).join("")
      : `<p class="mx-empty">No sessions yet. Start Claude Code or Codex in any terminal.</p>`);
  }
  function stayDetail() { return !s.stay ? "Agents only" : s.stay === "always" ? "Always on" : `Until ${s.stay}`; }
  function renderTiles() {
    const t = $("tiles"); if (!t) return;
    const open = !!t.querySelector(".mx-drop:not([hidden])");
    t.innerHTML = `
      <button type="button" class="mx-tile${s.lid ? " on" : ""}" data-act="lid" aria-pressed="${s.lid}">
        <span class="mx-tic">${s.lid ? I.laptop : I.laptopOff}</span><span class="tt"><b>Lid closed</b><small>${s.lid ? "Keeps running" : "Mac sleeps"}</small></span></button>
      <div class="mx-tile${s.stay ? " on" : ""}">
        <button type="button" data-act="stay" aria-pressed="${!!s.stay}"><span class="mx-tic">${s.stay ? I.sunOn : I.sun}</span><span class="tt"><b>Stay awake</b><small>${stayDetail()}</small></span></button>
        <button type="button" class="mx-chev" data-act="drop" aria-haspopup="menu" aria-expanded="${open}" aria-label="Stay awake for a set time">${I.chev}</button>
        <div class="mx-drop" role="menu" ${open ? "" : "hidden"}>
          <button type="button" role="menuitem" data-act="for" data-m="60">For 1 Hour</button>
          <button type="button" role="menuitem" data-act="for" data-m="180">For 3 Hours</button>
          <button type="button" role="menuitem" data-act="for" data-m="480">For 8 Hours</button>
          <button type="button" role="menuitem" data-act="for" data-m="0">Until I Turn It Off</button>
          ${s.stay ? `<hr><button type="button" role="menuitem" data-act="for" data-m="off">Turn Off</button>` : ""}
          <hr><button type="button" role="menuitemcheckbox" aria-checked="${s.screen}" data-act="screen">${s.screen ? `<span class="ck">${I.check}</span>` : ""}Keep the Screen On</button>
        </div>
      </div>`;
  }
  function renderStats() {
    if (!has("stats")) return;
    const f = root.querySelector(".fill"), v = root.querySelector(".mx-val");
    const low = !s.plugged && s.battery <= s.floor;
    f.style.width = (s.plugged ? 100 : s.battery) + "%";
    f.className = "fill" + (s.plugged ? " plug" : low ? " low" : "");
    root.querySelector(".floor").style.left = s.floor + "%";
    v.textContent = s.plugged ? "100%, plugged in" : s.battery + "%";
    root.querySelector(".mx-barw input").disabled = s.plugged;
    $("heat").innerHTML = `<i class="dot heat-${s.heat}"></i>${s.heat}`;
    $("floor").textContent = s.plugged ? `${s.floor}% on battery` : `${s.floor}% battery`;
  }
  function render(fresh) {
    root.classList.toggle("off", !s.on);
    renderBar(); renderHead(); renderAgents(fresh); renderTiles(); renderStats();
  }

  // keep keyboard focus on the same control after a re-render
  function keep(fn) {
    const a = document.activeElement, act = a?.dataset?.act, i = a?.dataset?.i, m = a?.dataset?.m;
    const inside = root.contains(a);
    fn();
    if (!act || !inside || root.contains(a)) return;
    const sel = `[data-act="${act}"]` + (i ? `[data-i="${i}"]` : "") + (m ? `[data-m="${m}"]` : "");
    root.querySelector(sel)?.focus({ preventScroll: true });
  }

  const before = () => mood();
  function after(was) {
    const now = mood();
    if (now === was) return;
    if (now === "blocked") say(`<b>${reason()}</b> lidrun lets go, so the Mac can sleep even with agents running.`);
    if (was === "blocked" && now === "holding") say("<b>Back to normal.</b> lidrun keeps the Mac awake again.");
  }

  root.addEventListener("click", (e) => {
    const b = e.target.closest("[data-act]");
    const drop = root.querySelector(".mx-drop:not([hidden])");
    if (drop && !e.target.closest(".mx-drop") && b?.dataset.act !== "drop") { drop.hidden = true; root.querySelector('[data-act="drop"]')?.setAttribute("aria-expanded", "false"); }
    if (!b) return;
    const act = b.dataset.act, was = before();
    keep(() => {
      switch (act) {
        case "panel": {
          const closed = root.classList.toggle("closed");
          b.setAttribute("aria-expanded", String(!closed));
          say(closed ? "Click the icon in the menu bar to open lidrun again." : "This is lidrun. It lives in your menu bar.");
          return;
        }
        case "power":
          s.on = !s.on;
          say(s.on ? "<b>lidrun is on.</b> It keeps the Mac awake while agents work." : "<b>lidrun is off.</b> Your Mac sleeps like normal.");
          break;
        case "jump": {
          const r = s.runs[+b.dataset.i];
          opts.onJump?.(r);
          if (!opts.onJump) say(`Opens <b>${esc(r.t)}</b> in ${r.app || "Warp"}, right in the right tab.`);
          if (r.st !== "working") {
            b.classList.add("flash");
            setTimeout(() => { r.st = "working"; r.age = "0m"; keep(() => render()); if (!opts.onJump) say(`You answered <b>${esc(r.t)}</b>, so it's working again.`); }, 650);
          }
          return;
        }
        case "lid":
          s.lid = !s.lid;
          say(s.lid ? "<b>Lid closed: keeps running.</b> Close the lid and agents keep going." : "<b>Lid closed: Mac sleeps.</b> Closing the lid puts the Mac to sleep, like normal.");
          break;
        case "stay":
          s.stay = s.stay ? null : "always";
          say(s.stay ? "<b>Stay awake: always on.</b> The Mac stays up even with no agents, until you turn it off." : "<b>Stay awake: agents only.</b> The Mac stays up only while an agent works.");
          break;
        case "drop": {
          const d = root.querySelector(".mx-drop");
          d.hidden = !d.hidden; b.setAttribute("aria-expanded", String(!d.hidden));
          if (!d.hidden) d.querySelector("button")?.focus({ preventScroll: true });
          return;
        }
        case "for": {
          const m = b.dataset.m;
          s.stay = m === "off" ? null : m === "0" ? "always" : later(+m);
          say(m === "off" ? "Stay awake is off." : m === "0" ? "<b>Always on</b> until you turn it off." : `<b>Awake until ${s.stay}.</b> Then the Mac sleeps like normal.`);
          root.querySelector(".mx-drop").hidden = true;
          break;
        }
        case "screen":
          s.screen = !s.screen;
          say(s.screen ? "The screen stays on too." : "The screen can turn off. Only the Mac stays up.");
          break;
        case "plug":
          s.plugged = !s.plugged;
          say(s.plugged ? "<b>Plugged in.</b> The battery floor only counts on battery." : `<b>On battery at ${s.battery}%.</b> Drag the bar to drain it.`);
          break;
        case "heat":
          s.heat = { Normal: "Warm", Warm: "Hot", Hot: "Normal" }[s.heat];
          if (s.heat === "Warm") say("<b>Warm.</b> Still fine. Click again to make it hot.");
          if (s.heat === "Normal") say("<b>Cooled down.</b> Heat is back to normal.");
          break;
        case "settings":
          say("<b>Settings</b> opens in its own window. Pick your battery floor and heat limit, and connect Claude Code or Codex.");
          return;
        case "sleep": {
          const o = $("over"); o.classList.add("show"); o.focus({ preventScroll: true });
          say("<b>Sleep Now</b> puts the Mac to sleep right away, even while agents work.");
          return;
        }
        case "quit":
          root.querySelector(".mx-panel").style.visibility = "hidden";
          root.querySelector(".mx-mbi")?.classList.add("gone");
          $("gone").hidden = false; $("gone").querySelector("button").focus({ preventScroll: true });
          say("When lidrun quits, your Mac goes back to normal sleep.");
          return;
        case "reopen":
          root.querySelector(".mx-panel").style.visibility = "";
          root.querySelector(".mx-mbi")?.classList.remove("gone");
          root.classList.remove("closed"); $("gone").hidden = true;
          say("Welcome back.");
          return;
      }
      render();
    });
    after(was);
  });
  const wake = () => { $("over")?.classList.remove("show"); say("Good morning. lidrun picks up where it left off."); root.querySelector('[data-act="sleep"]')?.focus({ preventScroll: true }); };
  $("over")?.addEventListener("click", wake);
  $("over")?.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " " || e.key === "Escape") { e.preventDefault(); wake(); } });
  root.addEventListener("keydown", (e) => {
    const d = root.querySelector(".mx-drop:not([hidden])");
    if (!d) return;
    const items = [...d.querySelectorAll("button")], i = items.indexOf(document.activeElement);
    if (e.key === "Escape") { d.hidden = true; root.querySelector('[data-act="drop"]').focus(); }
    else if (e.key === "ArrowDown") { e.preventDefault(); items[(i + 1) % items.length].focus(); }
    else if (e.key === "ArrowUp") { e.preventDefault(); items[(i - 1 + items.length) % items.length].focus(); }
  });
  root.querySelector(".mx-barw input")?.addEventListener("input", (e) => {
    const was = before();
    s.battery = +e.target.value;
    renderBar(); renderHead(); renderStats();
    if (mood() === was && !s.plugged) say(`Battery at <b>${s.battery}%</b>.${s.battery > s.floor ? ` lidrun lets go at ${s.floor}%.` : ""}`);
    after(was);
  });
  document.addEventListener("click", (e) => {
    if (root.contains(e.target)) return;
    const d = root.querySelector(".mx-drop:not([hidden])");
    if (d) { d.hidden = true; root.querySelector('[data-act="drop"]')?.setAttribute("aria-expanded", "false"); }
  });

  render();
  return {
    state: s,
    set(fn, fresh, msg) { const was = before(); fn(s); keep(() => render(fresh)); if (msg) say(msg); after(was); },
  };
}

/** The welcome window, with Set up everything. */
export function mountWelcome(root, { tip, icon }) {
  const say = (h) => { if (tip) tip.innerHTML = h; };
  const steps = [
    { k: "svc", t: "Background service", d: "Watches your agents and keeps the Mac awake while they work.", c: "#8e8e93", i: I.gears, btn: "", ok: "Running" },
    { k: "claude", t: "Connect Claude Code", d: "So lidrun knows when Claude Code is working.", c: "#f08a3c", i: I.spark, btn: "Connect", ok: "Connected" },
    { k: "codex", t: "Connect Codex", d: "Codex asks you to approve this once.", c: "#3ab4d6", i: I.code, btn: "Connect", ok: "Connected" },
    { k: "lid", t: "Lid-closed mode", d: "Keeps the Mac on with the lid closed. Asks for your password once.", c: "#5e5ce6", i: I.laptop, btn: "Install…", ok: "Installed" },
    { k: "login", t: "Open at login", d: "lidrun starts with your Mac.", c: "#34c759", i: I.power, btn: "Turn on", ok: "On" },
  ];
  const done = new Set(["svc"]);
  let auto = false;
  root.classList.add("wx");
  root.innerHTML = `<div class="wx-dots"><i></i><i></i><i></i></div>
    <div class="wx-hd"><img src="${icon}" alt="" width="56" height="56"><b>Welcome to lidrun</b><small>Close your MacBook and your agents keep working. When they're done, the Mac goes to sleep.</small></div>
    <div class="wx-list mx-mod" data-r="list"></div>
    <div class="wx-ft" data-r="ft"></div>
    <div class="wx-sheet" data-r="sheet"><div class="wx-pw" role="dialog" aria-label="Password">
      <img src="${icon}" alt="" width="40" height="40"><b>lidrun wants to make changes.</b>
      <small>Enter your password to allow this. (This is a demo. Nothing is typed or saved.)</small>
      <span class="field" aria-hidden="true">••••••••</span>
      <span class="row"><button type="button" class="wx-btn" data-act="cancel">Cancel</button><button type="button" class="wx-btn wx-go" data-act="allow">Allow</button></span>
    </div></div>`;
  const $ = (r) => root.querySelector(`[data-r="${r}"]`);
  function render(fresh) {
    $("list").innerHTML = steps.map((s) => `<div class="wx-item"><span class="wx-app" style="background:${s.c}">${s.i}</span>
      <span class="tt"><b>${s.t}</b><small>${s.d}</small></span>
      ${done.has(s.k) ? `<span class="wx-ok"${s.k === fresh ? "" : ' style="animation:none"'}>${I.checkCircle}${s.ok}</span>` : `<button type="button" class="wx-btn" data-act="step" data-k="${s.k}">${s.btn}</button>`}</div>`).join("");
    const all = done.size === steps.length;
    $("ft").innerHTML = all
      ? `<span>All set. Close the lid whenever you like.</span><button type="button" class="wx-btn" data-act="reset">Start over</button>`
      : `<span>You can change all of this later in Settings.</span><button type="button" class="wx-btn" data-act="later">Later</button><button type="button" class="wx-btn wx-go" data-act="all">Set up everything</button>`;
  }
  const finish = (k) => {
    done.add(k); render(k);
    const s = steps.find((x) => x.k === k);
    say(`<b>${s.t}:</b> ${s.ok.toLowerCase()}.`);
    if (done.size === steps.length) { auto = false; say("<b>That's it.</b> Close the lid and your agents keep working."); root.querySelector('[data-act="reset"]')?.focus({ preventScroll: true }); }
  };
  const sheet = (show) => { $("sheet").classList.toggle("show", show); if (show) { say("macOS asks for your password once, so the Mac can stay on with the lid closed."); $("sheet").querySelector('[data-act="allow"]').focus({ preventScroll: true }); } };
  function next() {
    const s = steps.find((x) => !done.has(x.k));
    if (!s || !auto) return;
    if (s.k === "lid") return sheet(true);
    finish(s.k);
    setTimeout(next, reduce() ? 0 : 450);
  }
  root.addEventListener("click", (e) => {
    const b = e.target.closest("[data-act]"); if (!b) return;
    const a = b.dataset.act;
    if (a === "step") { if (b.dataset.k === "lid") sheet(true); else finish(b.dataset.k); }
    if (a === "all") { auto = true; next(); }
    if (a === "allow") { sheet(false); finish("lid"); setTimeout(next, reduce() ? 0 : 450); }
    if (a === "cancel") { sheet(false); auto = false; say("No problem. You can do it later from Settings."); }
    if (a === "later") say("lidrun waits in the menu bar. You can set it up from Settings any time.");
    if (a === "reset") { done.clear(); done.add("svc"); auto = false; render(); say("Click <b>Set up everything</b>."); root.querySelector('[data-act="all"]')?.focus({ preventScroll: true }); }
  });
  root.addEventListener("keydown", (e) => { if (e.key === "Escape" && $("sheet").classList.contains("show")) { sheet(false); auto = false; } });
  render();
}

/** Agents list next to a terminal window: click a session, its tab opens. */
export function mountJump(root, { tip, runs, app }) {
  root.classList.add("jump");
  root.innerHTML = `<div data-r="menu"></div>
    <div class="tw" aria-label="${app} window"><div class="tw-top"><i></i><i></i><i></i><span>${app}</span></div>
      <div class="tw-tabs" role="tablist"></div><div class="tw-body" aria-live="polite"></div></div>`;
  const tabs = root.querySelector(".tw-tabs"), body = root.querySelector(".tw-body");
  let at = runs.length - 1;
  const ui = mountMenu(root.querySelector('[data-r="menu"]'), {
    state: { runs }, parts: ["agents"], tip,
    onJump: (r) => { const i = runs.findIndex((x) => x.t === r.t); show(i, true); setTimeout(() => show(at), 700); },
  });
  function show(i, flash) {
    at = i;
    const live = ui.state.runs;
    tabs.innerHTML = live.map((r, j) => `<button type="button" role="tab" aria-selected="${j === at}" data-j="${j}"><i class="dot ${r.st}"></i>${esc(r.where)}</button>`).join("");
    const r = live[at];
    body.innerHTML = (r.lines[r.st] || r.lines.working).join("");
    if (flash) {
      body.classList.add("flash"); setTimeout(() => body.classList.remove("flash"), 300);
      tip.innerHTML = `Clicked <b>${esc(live[at].t)}</b>. ${app} jumps to its tab.`;
    }
  }
  tabs.addEventListener("click", (e) => { const b = e.target.closest("[data-j]"); if (b) show(+b.dataset.j); });
  show(at);
}
