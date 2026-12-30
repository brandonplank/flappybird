"use strict";

// Names are only ever put in as text, because players choose them.

const PAGE = 50;
const ANY = { "": "Any" };
const FILTERS = {
  physics: ["Physics", { ...ANY, original: "Original", legacy: "Legacy", classic: "Classic" }],
  pipes: ["Moving pipes", { ...ANY, moving: "Yes", still: "No" }],
  speed: ["Speed", { ...ANY, 0.75: "0.75x", 1: "1x", 1.25: "1.25x", 1.5: "1.5x", 2: "2x" }],
  speed_up: ["Speed up", { ...ANY, on: "Yes", off: "No" }],
  gap: ["Pipe gap", { ...ANY, narrow: "Narrow", normal: "Normal", wide: "Wide" }],
  spacing: ["Pipe spacing", { ...ANY, close: "Close", normal: "Normal", far: "Far" }],
  window: ["Time", { "": "All time", month: "30 days", week: "7 days", day: "24 hours" }]
};
const $ = id => document.getElementById(id);
const selects = {};

let offset = 0;
let request = 0;

async function load(path) {
  const response = await fetch(path);
  if (!response.ok) {
    throw new Error((await response.json().catch(() => ({}))).message || "Something went wrong.");
  }
  return response.json();
}

for (const [id, [name, values]] of Object.entries(FILTERS)) {
  const label = document.createElement("label");
  const select = document.createElement("select");
  // Numbers would come first in an object, so "Any" is put there again.
  const options = Object.entries(values).sort((a, b) => (a[0] !== "") - (b[0] !== ""));
  select.append(...options.map(([value, text]) => new Option(text, value)));
  select.onchange = writeAddress;
  selects[id] = select;
  label.append(name, select);
  $("filters").append(label);
}

// The address has the filters, so that it can be shared.
function readAddress() {
  const wanted = new URLSearchParams(location.hash.slice(1));
  for (const [id, select] of Object.entries(selects)) {
    const value = wanted.get(id) || "";
    select.value = Object.hasOwn(FILTERS[id][1], value) ? value : "";
  }
  offset = 0;
  show();
}

function filters() {
  return Object.entries(selects).map(([id, select]) => [id, select.value]).filter(f => f[1]);
}

function writeAddress() {
  location.hash = new URLSearchParams(filters());
}

// What a score was played with, such as "legacy-moving-1.25up-narrow-close".
function tags(mode) {
  const [physics, pipes, speed, gap, spacing] = mode.split("-");
  const base = speed.replace("up", "");
  const tag = (text, isSet = true) => {
    const span = document.createElement("span");
    span.className = isSet ? "tag set" : "tag";
    span.textContent = text;
    return span;
  };
  return [
    tag(FILTERS.physics[1][physics] || physics, false),
    pipes === "moving" && tag("Moving pipes"),
    base !== "1" && tag(`${base}x`),
    speed.endsWith("up") && tag("Speed up"),
    gap !== "normal" && tag(`${FILTERS.gap[1][gap] || gap} gap`),
    spacing !== "normal" && tag(`${FILTERS.spacing[1][spacing] || spacing} spacing`)
  ].filter(Boolean);
}

async function show() {
  const current = ++request;
  for (const select of Object.values(selects)) select.classList.toggle("set", select.value !== "");
  $("reset").hidden = !filters().length;
  $("message").textContent = "Loading…";

  let entries = [];
  let message = "";
  try {
    const query = new URLSearchParams([...filters(), ["offset", offset], ["limit", PAGE]]);
    ({ entries } = await load(`/public/scores?${query}`));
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
    const list = document.createElement("div");
    list.className = "tags";
    list.append(...tags(entry.mode));
    row.cells[1].append(list);
    row.lastChild.className = "date";
    return row;
  }));
  $("message").textContent = message;
  $("table").hidden = !entries.length;
  $("previous").hidden = offset === 0;
  $("next").hidden = entries.length < PAGE;
}

$("reset").onclick = () => {
  for (const select of Object.values(selects)) select.value = "";
  writeAddress();
};
$("previous").onclick = () => { offset = Math.max(offset - PAGE, 0); show(); };
$("next").onclick = () => { offset += PAGE; show(); };

window.onhashchange = readAddress;
readAddress();
