// Shared browser code for the CTF pages: send a request and show the response, check a flag,
// and remember solved challenges in this browser only (localStorage). Everything from the server
// is shown with textContent, never as HTML.
"use strict";
const CTF = (() => {
  const KEY = "ctf-solved";
  const $ = (id) => document.getElementById(id);

  function solved() {
    try { return JSON.parse(localStorage.getItem(KEY)) || []; } catch { return []; }
  }
  function markSolved(id) {
    const s = solved();
    if (!s.includes(id)) { s.push(id); localStorage.setItem(KEY, JSON.stringify(s)); }
    showSolved();
  }
  function showSolved() {
    const s = solved();
    document.querySelectorAll("[data-solved-id]").forEach((el) => {
      const done = s.includes(el.dataset.solvedId);
      if (el.hasAttribute("data-badge")) el.hidden = !done;
      else el.classList.toggle("done", done);
    });
  }

  // Send a request, fill in the Response panel, and return {status, data} (data is null if not JSON).
  async function send(method, url, body) {
    const opts = { method, headers: {} };
    let shown = `${method} ${url}`;
    if (body !== undefined) {
      opts.headers["Content-Type"] = "application/json";
      opts.body = body;
      shown += `\nContent-Type: application/json\n\n${body}`;
    }
    $("resp-request").textContent = shown;
    $("resp-status").textContent = "Sending...";
    $("resp-body").textContent = "";
    let res;
    try {
      res = await fetch(url, opts);
    } catch (e) {
      $("resp-status").textContent = "Request failed: could not reach the server.";
      return { status: 0, data: null };
    }
    const text = await res.text();
    let data = null;
    try { data = JSON.parse(text); } catch { /* not JSON, show as text */ }
    $("resp-status").textContent = `HTTP ${res.status} ${res.statusText}`.trim();
    $("resp-body").textContent = data === null ? text : JSON.stringify(data, null, 2);
    return { status: res.status, data };
  }

  // Build "path?a=1&b=2" from an object, skipping empty values.
  function url(path, params) {
    const q = new URLSearchParams();
    for (const [k, v] of Object.entries(params)) if (v !== "" && v != null) q.set(k, v);
    const s = q.toString();
    return s ? `${path}?${s}` : path;
  }

  function wireFlagBox() {
    const form = $("flag-form");
    if (!form) return;
    const out = $("flag-result");
    const n = form.dataset.challenge;
    form.addEventListener("submit", async (ev) => {
      ev.preventDefault();
      let res, data = {};
      try {
        res = await fetch(`/c${n}/verify`, {
          method: "POST", headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ flag: $("flag-input").value }),
        });
        data = await res.json();
      } catch { data = { error: "Could not reach the server." }; }
      out.hidden = false;
      out.className = "msg " + (data.result === "correct" ? "ok" : "bad");
      out.textContent = data.message || data.error || "Unexpected reply.";
      if (data.result === "correct") markSolved(`c${n}`);
    });
  }

  document.addEventListener("DOMContentLoaded", () => {
    // The home page's server-rendered "Correct!" message names the solved challenge.
    const hit = document.querySelector("[data-mark-solved]");
    if (hit) markSolved(hit.dataset.markSolved);
    document.querySelectorAll("[data-reset]").forEach((b) => b.addEventListener("click", () => {
      if (confirm("Forget which challenges you solved in this browser?")) {
        localStorage.removeItem(KEY);
        showSolved();
      }
    }));
    showSolved();
    wireFlagBox();
  });

  return { send, url, markSolved, $ };
})();
