"use strict";

// Names are only ever put in as text, because players choose them.

const PAGE = 50;
const WINDOWS = { all: "All time", month: "30 days", week: "7 days", day: "24 hours" };
const GROUPS = { standard: "Standard", moving: "Moving pipes", challenge: "Challenges" };
const $ = id => document.getElementById(id);

let board = "";
let time = "all";
let offset = 0;
let request = 0;

async function load(path) {
  const response = await fetch(path);
  if (!response.ok) {
    throw new Error((await response.json().catch(() => ({}))).message || "Something went wrong.");
  }
  return response.json();
}

// The address has the board, so that it can be shared.
function readAddress() {
  const [id, window] = location.hash.slice(1).split("/");
  board = id || $("board").options[0].value;
  time = Object.hasOwn(WINDOWS, window) ? window : "all";
  offset = 0;

  if (![...$("board").options].some(option => option.value === board)) {
    $("board").append(new Option(board, board));
  }
  show();
}

function go(id, window) {
  const hash = `#${id}/${window}`;
  if (location.hash === hash) readAddress();
  else location.hash = hash;
}

async function show() {
  const current = ++request;
  $("board").value = board;
  $("windows").replaceChildren(...Object.entries(WINDOWS).map(([id, name]) => {
    const button = document.createElement("button");
    button.textContent = name;
    button.setAttribute("aria-pressed", id === time);
    button.onclick = () => go(board, id);
    return button;
  }));
  $("message").textContent = "Loading…";

  let entries = [];
  let message = "";
  try {
    const query = new URLSearchParams({ window: time, offset, limit: PAGE });
    ({ entries } = await load(`/public/boards/${encodeURIComponent(board)}?${query}`));
    if (!entries.length) message = offset ? "No more scores." : "No scores yet.";
  } catch (error) {
    message = error instanceof TypeError ? "No connection." : error.message;
  }

  // Something else was chosen in the meantime.
  if (current !== request) return;

  $("rows").replaceChildren(...entries.map(entry => {
    const row = document.createElement("tr");
    for (const text of [entry.rank, entry.name, entry.score, new Date(entry.at * 1000).toLocaleDateString()]) {
      row.insertCell().textContent = text;
    }
    row.lastChild.className = "date";
    return row;
  }));
  $("message").textContent = message;
  $("table").hidden = !entries.length;
  $("previous").hidden = offset === 0;
  $("next").hidden = entries.length < PAGE;
}

$("board").onchange = () => go($("board").value, time);
$("previous").onclick = () => { offset = Math.max(offset - PAGE, 0); show(); };
$("next").onclick = () => { offset += PAGE; show(); };

load("/public/boards").then(({ boards }) => {
  for (const [group, label] of Object.entries(GROUPS)) {
    const list = document.createElement("optgroup");
    list.label = label;
    list.append(...boards.filter(b => b.group === group).map(b => new Option(b.name, b.id)));
    $("board").append(list);
  }
  window.onhashchange = readAddress;
  readAddress();
}).catch(error => { $("message").textContent = error instanceof TypeError ? "No connection." : error.message; });
