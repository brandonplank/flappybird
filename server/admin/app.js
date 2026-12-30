"use strict";

// The server checks every role again. Hiding buttons is only to not get in the way.
// Text is never put in as HTML, because players choose their names.

const ROLES = ["moderator", "admin", "owner"];
let token = sessionStorage.getItem("token") || "";
let role = "";
const $ = id => document.getElementById(id);
const can = needed => ROLES.indexOf(role) >= ROLES.indexOf(needed);

function make(tag, text, onclick) {
  const element = document.createElement(tag);
  element.textContent = text ?? "";
  if (onclick) element.onclick = onclick;
  return element;
}

const say = text => { $("message").textContent = text; };
const date = seconds => seconds ? new Date(seconds * 1000).toLocaleString() : "";

async function call(path, body) {
  const response = await fetch("/admin/api/" + path, {
    method: body === undefined ? "GET" : "POST",
    headers: { Authorization: "Bearer " + token },
    body: body === undefined ? undefined : JSON.stringify(body)
  });
  if (!response.ok) {
    const problem = await response.json().catch(() => ({}));
    if (response.status === 401) signOut();
    throw new Error(problem.message || "Something went wrong.");
  }
  return response;
}

const load = async path => (await call(path)).json();

// Does something, and shows the tab again.
async function act(path, body = {}, done = "Done.") {
  try {
    const answer = await (await call(path, body)).json();
    await show(current);
    say(answer.token ? "New token, shown only once: " + answer.token : done);
  } catch (error) { say(error.message); }
}

function table(columns, rows) {
  const box = make("div");
  box.className = "table";
  if (!rows.length) { box.textContent = "Nothing here."; return box; }
  const table = make("table");
  const head = table.createTHead().insertRow();
  columns.forEach(([title]) => head.append(make("th", title)));
  const body = table.createTBody();
  for (const row of rows) {
    const line = body.insertRow();
    for (const [, value] of columns) {
      const cell = line.insertCell();
      cell.append(...[value(row)].flat().filter(part => part !== null && part !== undefined));
    }
  }
  box.append(table);
  return box;
}

function askReason(what) {
  const reason = prompt(what + "\nReason:");
  return reason && reason.trim() ? reason.trim() : null;
}

function banButtons(id, name) {
  const ban = network => () => {
    const forever = can("admin");
    const days = prompt(`Ban ${name} for how many days?` + (forever ? " Leave empty for forever." : " Up to 30."), "7");
    if (days === null) return;
    if (days.trim() !== "" && !/^\d+$/.test(days.trim())) return say("That isn't a number of days.");
    const reason = askReason("The player will see this.");
    if (reason) act(`players/${id}/ban`, { reason, network, days: days.trim() ? Number(days) : null }, "Banned.");
  };
  return [make("button", "Ban", ban(false)), can("admin") ? make("button", "Ban + network", ban(true)) : null];
}

async function download(id) {
  try {
    const link = make("a");
    link.href = URL.createObjectURL(await (await call(`scores/${id}/replay`)).blob());
    link.download = `score-${id}.flappyreplay`;
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 1000);
  } catch (error) { say(error.message); }
}

async function scoreTable(query) {
  return table([
    ["Player", r => r.name], ["Score", r => String(r.score)], ["Board", r => r.board],
    ["When", r => date(r.created)], ["Seconds", r => r.seconds.toFixed(1)],
    ["Build", r => r.build], ["Status", r => r.status], ["Note", r => r.note],
    ["", r => [
      make("button", "Replay", () => download(r.id)),
      r.status === "pending" ? make("button", "Approve", () => act(`scores/${r.id}/approve`)) : null,
      r.status === "removed" ? make("button", "Restore", () => act(`scores/${r.id}/restore`)) : null,
      r.status !== "removed" ? make("button", "Remove", () => {
        const reason = askReason(`Remove ${r.score} by ${r.name}?`);
        if (reason) act(`scores/${r.id}/remove`, { reason });
      }) : null,
      ...banButtons(r.player, r.name)
    ]]
  ], await load("scores?" + new URLSearchParams(query)));
}

let search = "";
let status = "live";
let allBans = false;

const TABS = {
  Review: ["moderator", async main => main.append(await scoreTable({ status: "pending" }))],
  Scores: ["moderator", async main => {
    const bar = make("div");
    bar.className = "bar";
    for (const name of ["live", "removed", "pending"]) {
      const button = make("button", name, () => { status = name; show("Scores"); });
      button.disabled = name === status;
      bar.append(button);
    }
    main.append(bar, await scoreTable({ status }));
  }],
  Players: ["moderator", async main => {
    const form = make("form");
    form.className = "bar";
    const input = make("input");
    input.value = search;
    input.setAttribute("aria-label", "Name or ID");
    input.placeholder = "Name or ID";
    form.append(input, make("button", "Search"));
    form.onsubmit = event => { event.preventDefault(); search = input.value; show("Players"); };
    main.append(form, table([
      ["Name", r => r.name], ["ID", r => r.id], ["Joined", r => date(r.created)],
      ["Scores", r => String(r.scores)], ["Others on network", r => String(r.same_network)],
      ["Banned", r => r.banned ? "yes" : ""],
      ["", r => r.deleted ? "deleted" : [
        make("button", "Scores", async () => {
          try { main.replaceChildren(await scoreTable({ player: r.id })); } catch (error) { say(error.message); }
        }),
        make("button", "Rename", () => {
          const name = prompt("New name:", r.name);
          if (name) act(`players/${r.id}/name`, { name });
        }),
        ...banButtons(r.id, r.name)
      ]]
    ], await load("players?" + new URLSearchParams({ q: search }))));
  }],
  Bans: ["moderator", async main => {
    main.append(make("button", allBans ? "Only active" : "Show old ones too", () => { allBans = !allBans; show("Bans"); }));
    main.append(table([
      ["Who", r => r.is_network ? "a network" : r.name], ["Reason", r => r.reason],
      ["Since", r => date(r.created)], ["By", r => r.created_by],
      ["Until", r => r.expires ? date(r.expires) : "forever"],
      ["Lifted", r => r.lifted ? `${date(r.lifted)} by ${r.lifted_by}` : ""],
      ["", r => r.active ? make("button", "Lift", () => { if (confirm("Lift this ban?")) act(`bans/${r.id}/lift`); }) : null]
    ], await load("bans?all=" + allBans)));
  }],
  Log: ["admin", async main => main.append(table([
    ["When", r => date(r.at)], ["Who", r => r.staff], ["What", r => r.action],
    ["Target", r => r.target], ["Detail", r => r.detail]
  ], await load("audit")))],
  Staff: ["owner", async main => {
    main.append(make("button", "Add someone", () => {
      const name = prompt("Name:");
      const newRole = name && prompt("Role: moderator, admin or owner", "moderator");
      if (newRole) act("staff", { name, role: newRole });
    }), table([
      ["Name", r => r.name], ["Role", r => r.role], ["Since", r => date(r.created)],
      ["", r => [
        make("button", "Change role", () => {
          const newRole = prompt("Role: moderator, admin or owner", r.role);
          if (newRole) act(`staff/${r.id}/role`, { role: newRole });
        }),
        make("button", "New token", () => { if (confirm(`The old token of ${r.name} stops working.`)) act(`staff/${r.id}/token`); }),
        make("button", "Remove", () => { if (confirm(`Remove ${r.name}?`)) act(`staff/${r.id}/remove`); })
      ]]
    ], await load("staff")));
  }],
  Builds: ["owner", async main => main.append(table([
    ["Name", r => r.name], ["ID", r => r.id], ["Added", r => date(r.created)],
    ["", r => make("button", r.enabled ? "Shut out" : "Let in", () => {
      if (confirm("Are you sure?")) act(`builds/${r.id}/${r.enabled ? "disable" : "enable"}`);
    })]
  ], await load("builds")))]
};

let current = "Review";

async function show(name) {
  current = name;
  say("");
  const tabs = Object.keys(TABS).filter(tab => can(TABS[tab][0])).map(tab => {
    const button = make("button", tab, () => show(tab));
    button.setAttribute("aria-current", tab === name);
    return button;
  });
  $("tabs").replaceChildren(...tabs);
  const page = make("div");
  try {
    await TABS[name][1](page);
    if (current === name) $("main").replaceChildren(page);
  } catch (error) { say(error.message); }
}

function signOut() {
  token = role = "";
  sessionStorage.removeItem("token");
  for (const id of ["tabs", "main", "who"]) $(id).replaceChildren();
  $("out").hidden = true;
  $("login").hidden = false;
}

async function signIn() {
  try {
    const me = await load("me");
    role = me.role;
    sessionStorage.setItem("token", token);
    $("who").textContent = `${me.name} (${me.role})`;
    $("login").hidden = true;
    $("out").hidden = false;
    await show("Review");
  } catch (error) { say(error.message); }
}

$("out").onclick = signOut;
$("login").onsubmit = event => {
  event.preventDefault();
  token = $("token").value.trim();
  $("token").value = "";
  signIn();
};
token ? signIn() : signOut();
