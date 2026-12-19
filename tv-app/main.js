/* TV Kalibrierung – Testbild-App für Samsung-TVs (Tizen).
 *
 * Zeigt die Testbild-Videos aus clips/ in Dauerschleife und wird vom iPad (Zentrale) gesteuert. Ein
 * Tizen-Web-App kann keinen Server öffnen, deshalb verbindet sich der TV selbst mit dem iPad: Er sucht im
 * eigenen Netz (x.y.z.1–254) nach Port 8787 und merkt sich das gefundene iPad.
 * Ohne iPad geht alles auch mit der Fernbedienung.
 */
(function () {
  "use strict";
  var PORT = 8787;
  var MODES = ["sdr", "hdr10", "hdr10p"];
  var MODE_LABEL = { sdr: "SDR", hdr10: "HDR10", hdr10p: "HDR10+" };

  var $ = function (id) { return document.getElementById(id); };
  var hasWebapis = typeof webapis !== "undefined" && webapis.avplay;
  var catalog = null;
  var state = { mode: "sdr", index: 0, id: null, seq: null, playing: false, error: null };
  var engine = (localStorage.getItem("engine") || (hasWebapis ? "avplay" : "html5"));
  var ws = null, hubIP = localStorage.getItem("hubIP") || null, connected = false;
  var caps = {};
  var barTimer = null;

  // ------------------------------------------------------------------ Anzeige

  function setText(id, t, cls) { var e = $(id); e.textContent = t; e.className = cls || ""; }

  function bar(text) {
    var b = $("bar");
    b.textContent = text;
    b.classList.remove("hidden");
    clearTimeout(barTimer);
    barTimer = setTimeout(function () { b.classList.add("hidden"); }, 3000);
  }

  function togglePanel(show) {
    var p = $("panel");
    if (show === undefined) show = p.classList.contains("hidden");
    p.classList.toggle("hidden", !show);
  }

  function nameOf(mode, id) {
    if (!catalog) return id;
    var m = catalog.modes[mode];
    if (!m) return id;
    for (var i = 0; i < m.patches.length; i++) if (m.patches[i].id === id) return m.patches[i].name;
    if (id === "QUICK") return "Schnellprüfung";
    if (id === "FINDER") return "Punktsuche";
    return id;
  }

  function fileOf(mode, id) {
    var m = catalog && catalog.modes[mode];
    if (!m) return null;
    var all = m.patches.concat(m.sequences);
    for (var i = 0; i < all.length; i++) if (all[i].id === id) return all[i].file;
    return null;
  }

  // ------------------------------------------------------------------ Abspielen

  var base = location.href.substring(0, location.href.lastIndexOf("/") + 1);
  var loopTimer = null;

  function urlFor(file) { return base + "clips/" + file; }

  // AVPlay will für Dateien aus dem App-Paket je nach TV-Generation eine andere Schreibweise. Alle
  // Möglichkeiten der Reihe nach probieren und die funktionierende merken.
  function avCandidates(file) {
    var rel = "clips/" + file;
    var list = [];
    var path = decodeURIComponent(base.replace(/^file:\/\//, "")) + rel;
    list.push(path);                                   // /opt/usr/…/res/wgt/clips/…
    list.push("file://" + path);                       // file:///opt/usr/…
    try {
      var pkg = tizen.application.getCurrentApplication().appInfo.packageId;
      ["/opt/usr/apps/", "/opt/usr/globalapps/"].forEach(function (root) {
        list.push(root + pkg + "/res/wgt/" + rel);
      });
    } catch (e) {}
    try {
      if (tizen.filesystem.toURI) list.push(tizen.filesystem.toURI("wgt-package/" + rel));
    } catch (e) {}
    list.push(base + rel);
    var seen = {}, out = [];
    var pref = localStorage.getItem("avStyle");
    list.forEach(function (u, i) { if (!seen[u]) { seen[u] = 1; out.push({ url: u, style: String(i) }); } });
    if (pref !== null) out.sort(function (a, b) { return (b.style === pref) - (a.style === pref); });
    return out;
  }

  function stopVideo() {
    clearTimeout(loopTimer);
    try { if (hasWebapis) webapis.avplay.stop(); } catch (e) {}
    try { if (hasWebapis) webapis.avplay.close(); } catch (e) {}
    var v = $("vid");
    try { v.pause(); v.removeAttribute("src"); v.load(); } catch (e) {}
    document.body.classList.remove("playing");
    state.playing = false;
  }

  function playAV(file, loop, tries) {
    tries = tries || avCandidates(file);
    if (!tries.length) {
      // Keine Schreibweise ging: auf HTML5-Video umschalten.
      engine = "html5";
      localStorage.setItem("engine", engine);
      document.body.classList.add("html5");
      bar("AVPlay ging nicht – nutze HTML5-Video");
      playHTML5(urlFor(file), loop);
      return;
    }
    var cand = tries[0], rest = tries.slice(1);
    var av = webapis.avplay;
    var retry = function (why) {
      try { av.stop(); } catch (e) {}
      try { av.close(); } catch (e) {}
      state.error = why + " – nächster Versuch";
      playAV(file, loop, rest);
    };
    try { av.open(cand.url); } catch (e) { retry("open: " + e.message); return; }
    av.setDisplayRect(0, 0, 1920, 1080);
    try { av.setDisplayMethod("PLAYER_DISPLAY_MODE_FULL_SCREEN"); } catch (e) {}
    av.setListener({
      onstreamcompleted: function () {
        if (!loop) { stopVideo(); report(); return; }
        // Dauerschleife: von vorn (eine kurze Lücke alle 60 s).
        try { av.stop(); } catch (e) {}
        av.prepareAsync(function () { av.play(); }, function () {});
      },
      onerror: function (err) {
        if (!state.playing && String(err).indexOf("INVALID_URI") >= 0) { retry(String(err)); return; }
        state.error = "Wiedergabefehler: " + err; report(); bar(state.error);
      }
    });
    av.prepareAsync(function () {
      av.play();
      localStorage.setItem("avStyle", cand.style);
      document.body.classList.add("playing");
      state.playing = true;
      state.error = null;
      report();
    }, function (err) {
      retry("prepare: " + err);
    });
  }

  function playHTML5(url, loop) {
    var v = $("vid");
    v.loop = !!loop;
    v.src = url;
    v.onended = function () { if (!loop) { stopVideo(); report(); } };
    v.onerror = function () { state.error = "Video ließ sich nicht abspielen"; report(); bar(state.error); };
    var p = v.play();
    if (p && p.catch) p.catch(function (e) { state.error = String(e); report(); });
    document.body.classList.add("playing");
    state.playing = true;
    state.error = null;
    report();
  }

  function show(mode, id) {
    if (!catalog) return;
    if (MODES.indexOf(mode) < 0) mode = "sdr";
    var file = fileOf(mode, id);
    if (!file) { bar("Unbekanntes Testbild: " + mode + " " + id); return; }
    stopVideo();
    state.mode = mode;
    state.id = id;
    var m = catalog.modes[mode];
    for (var i = 0; i < m.patches.length; i++) if (m.patches[i].id === id) state.index = i;
    var seq = (id === "QUICK" || id === "FINDER");
    var url = urlFor(file);
    document.body.classList.toggle("html5", engine === "html5");
    try {
      if (engine === "avplay" && hasWebapis) playAV(file, !seq); else playHTML5(url, !seq);
    } catch (e) {
      state.error = "Fehler: " + e.message;
      report();
      bar(state.error);
    }
    setText("now", MODE_LABEL[mode] + " · " + nameOf(mode, id));
    bar(MODE_LABEL[mode] + "  ·  " + nameOf(mode, id) + (connected ? "  ·  vom iPad gesteuert" : ""));
  }

  function black() {
    stopVideo();
    state.id = null;
    setText("now", "Schwarz");
    report();
  }

  function step(delta) {
    if (!catalog) return;
    var m = catalog.modes[state.mode];
    var i = (state.index + delta + m.patches.length) % m.patches.length;
    show(state.mode, m.patches[i].id);
  }

  function switchMode(delta) {
    var i = (MODES.indexOf(state.mode) + delta + MODES.length) % MODES.length;
    var mode = MODES[i];
    var first = catalog.modes[mode].patches[0].id;
    show(mode, state.id && fileOf(mode, state.id) ? state.id : first);
  }

  // ------------------------------------------------------------------ Fähigkeiten prüfen

  function checkCaps() {
    var model = "", year = null;
    try { model = webapis.productinfo.getRealModel(); } catch (e) {}
    try { if (!model) model = webapis.productinfo.getModel(); } catch (e) {}
    caps.model = model || "unbekannt";
    // Samsung-Modellcodes: der Buchstabe nach der Serie steht für das Jahr (…F… = 2025).
    var years = { M: 2017, N: 2018, R: 2019, T: 2020, A: 2021, B: 2022, C: 2023, D: 2024, F: 2025, H: 2026 };
    var mm = /^[A-Z]{2}\d{2}[A-Z]{1,2}\d{0,4}([A-Z])/.exec(caps.model);
    if (mm && years[mm[1]]) year = years[mm[1]];
    caps.year = year;
    caps.hdr = null;
    try { caps.hdr = !!webapis.avinfo.isHdrTvSupport(); } catch (e) {}
    caps.hevcPQ = null;
    try {
      if (window.MediaSource && MediaSource.isTypeSupported) {
        caps.hevcPQ = MediaSource.isTypeSupported('video/mp4; codecs="hvc1.2.4.L153.B0"; eotf=smpte2084') ||
                      MediaSource.isTypeSupported('video/mp4; codecs="hev1.2.4.L153.B0"');
      }
    } catch (e) {}
    // HDR10+ lässt sich über keine Schnittstelle abfragen; alle Samsung-TVs ab 2018 können es.
    caps.hdr10p = year ? year >= 2018 : null;
    setText("model", caps.model + (year ? " (" + year + ")" : ""));
    setText("caphdr", caps.hdr === null ? "nicht abfragbar" : (caps.hdr ? "ja" : "nein"),
            caps.hdr === false ? "bad" : (caps.hdr ? "ok" : "warn"));
    setText("caphevc", caps.hevcPQ === null ? "nicht abfragbar" : (caps.hevcPQ ? "ja" : "nein"),
            caps.hevcPQ === false ? "bad" : (caps.hevcPQ ? "ok" : "warn"));
    setText("caphdrp", caps.hdr10p === null ? "unbekannt" : (caps.hdr10p ? "ja (laut Modelljahr)" : "nein"),
            caps.hdr10p ? "ok" : "warn");
  }

  function myIP() {
    try { var ip = webapis.network.getIp(); if (ip) return ip; } catch (e) {}
    return null;
  }

  // ------------------------------------------------------------------ Verbindung zum iPad

  function report() {
    if (!ws || ws.readyState !== 1) return;
    ws.send(JSON.stringify({ t: "status", mode: state.mode, id: state.id, playing: state.playing,
                             error: state.error, engine: engine }));
  }

  function onMessage(ev) {
    var msg;
    try { msg = JSON.parse(ev.data); } catch (e) { return; }
    if (msg.t === "show") show(msg.mode, msg.id);
    else if (msg.t === "black") black();
    else if (msg.t === "ping") ws.send(JSON.stringify({ t: "pong" }));
  }

  function attach(sock, ip) {
    ws = sock;
    hubIP = ip;
    connected = true;
    localStorage.setItem("hubIP", ip);
    setText("conn", "verbunden mit " + ip, "ok");
    sock.onmessage = onMessage;
    sock.onclose = function () {
      connected = false;
      ws = null;
      setText("conn", "getrennt – suche erneut …", "warn");
      setTimeout(connect, 2000);
    };
    sock.send(JSON.stringify({ t: "hello", role: "tv", name: caps.model, caps: caps }));
    report();
    bar("Mit dem iPad verbunden");
    togglePanel(false);
  }

  function tryHost(ip, timeoutMs, done) {
    var finished = false, sock;
    try { sock = new WebSocket("ws://" + ip + ":" + PORT + "/tvk"); } catch (e) { done(null); return; }
    var t = setTimeout(function () { if (!finished) { finished = true; try { sock.close(); } catch (e) {} done(null); } }, timeoutMs);
    sock.onopen = function () { if (finished) { sock.close(); return; } finished = true; clearTimeout(t); done(sock); };
    sock.onerror = function () { if (!finished) { finished = true; clearTimeout(t); done(null); } };
  }

  function scan(prefix, cb) {
    var hosts = [];
    for (var i = 1; i < 255; i++) hosts.push(prefix + i);
    var found = false, next = 0, active = 0, BATCH = 12, tried = 0;
    function pump() {
      while (!found && active < BATCH && next < hosts.length) {
        (function (ip) {
          active++;
          tryHost(ip, 2500, function (sock) {
            active--;
            tried++;
            setText("scan", prefix + "x · " + tried + " von " + hosts.length + " geprüft");
            if (sock && !found) { found = true; cb(sock, ip); return; }
            if (sock) sock.close();
            if (!found) {
              if (next >= hosts.length && active === 0) cb(null, null); else pump();
            }
          });
        })(hosts[next++]);
      }
    }
    pump();
  }

  function connect() {
    if (connected) return;
    var ip = myIP();
    setText("ip", ip || "unbekannt");
    var go = function () {
      if (!ip) { setText("conn", "keine Netzwerkadresse – nur Fernbedienung", "warn"); return; }
      var prefix = ip.substring(0, ip.lastIndexOf(".") + 1);
      setText("conn", "suche iPad in " + prefix + "x …");
      scan(prefix, function (sock, found) {
        if (sock) attach(sock, found);
        else { setText("conn", "kein iPad gefunden – erneuter Versuch in 10 s", "warn"); setTimeout(connect, 10000); }
      });
    };
    if (hubIP) {
      setText("conn", "verbinde mit " + hubIP + " …");
      tryHost(hubIP, 2000, function (sock) { if (sock) attach(sock, hubIP); else go(); });
    } else go();
  }

  // ------------------------------------------------------------------ Fernbedienung

  function registerKeys() {
    try {
      tizen.tvinputdevice.registerKeyBatch(["ColorF0Red", "ColorF1Green", "ColorF2Yellow", "ColorF3Blue",
                                            "MediaPlayPause", "MediaPlay", "MediaStop", "Info"]);
    } catch (e) {}
  }

  // ------------------------------------------------------------------ iPad-IP von Hand

  var manual = $("manual");
  if (localStorage.getItem("hubIP")) manual.value = localStorage.getItem("hubIP");

  function manualConnect() {
    var ip = (manual.value || "").trim();
    if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(ip)) { setText("conn", "Bitte eine IP wie 192.168.2.45 eingeben", "warn"); return; }
    manual.blur();
    if (ws) { try { ws.onclose = null; ws.close(); } catch (e) {} ws = null; connected = false; }
    setText("conn", "verbinde mit " + ip + " …");
    tryHost(ip, 4000, function (sock) {
      if (sock) attach(sock, ip);
      else setText("conn", "keine Antwort von " + ip + ":" + PORT + " – ist die Zentrale auf dem iPad offen?", "bad");
    });
  }

  manual.addEventListener("keydown", function (e) {
    // Enter / Fertig der Bildschirmtastatur
    var looksDone = /^\d{1,3}(\.\d{1,3}){3}$/.test((manual.value || "").trim());
    if (e.keyCode === 65376 || (e.keyCode === 13 && looksDone)) { e.preventDefault(); e.stopPropagation(); manualConnect(); }
    else if (e.keyCode === 65385 || e.keyCode === 10009) { e.preventDefault(); e.stopPropagation(); manual.blur(); }
    else e.stopPropagation();
  });

  var digitBuffer = "";
  manual.addEventListener("blur", function () { digitBuffer = ""; });
  function typeDigit(ch) {
    togglePanel(true);
    if (document.activeElement !== manual) {
      if (!digitBuffer) manual.value = "";
      digitBuffer += ch;
      manual.value += ch;
    }
  }

  document.addEventListener("keydown", function (e) {
    if (document.activeElement === manual) return;
    // Zifferntasten (auch die Zahlen-Tastatur der Fernbedienung): IP direkt tippen, "-" als Punkt
    if (e.keyCode >= 48 && e.keyCode <= 57) { typeDigit(String(e.keyCode - 48)); return; }
    if (e.keyCode === 189 || e.keyCode === 190 || e.keyCode === 10190) { typeDigit("."); return; }
    var panelOpen = !$("panel").classList.contains("hidden");
    if (panelOpen && (e.keyCode === 13) && digitBuffer) { digitBuffer = ""; manualConnect(); return; }
    if (panelOpen && e.keyCode === 40 && document.activeElement !== manual) { manual.focus(); return; }
    if (panelOpen && e.keyCode === 13 && !state.id) { manual.focus(); return; }
    switch (e.keyCode) {
      case 37: step(-1); break;                     // links
      case 39: step(1); break;                      // rechts
      case 38: switchMode(-1); break;               // hoch
      case 40: switchMode(1); break;                // runter
      case 13: case 457: togglePanel(); break;      // OK, Info
      case 403: show(state.mode, "QUICK"); break;   // Rot
      case 404: show(state.mode, "FINDER"); break;  // Grün
      case 405:                                     // Gelb: Videoausgabe wechseln
        engine = engine === "avplay" ? "html5" : "avplay";
        localStorage.setItem("engine", engine);
        bar("Videoausgabe: " + (engine === "avplay" ? "AVPlay (Standard)" : "HTML5-Video"));
        if (state.id) show(state.mode, state.id);
        report();
        break;
      case 406: black(); break;                     // Blau: Schwarz
      case 10009:                                   // Zurück
        if (!$("panel").classList.contains("hidden") && state.id) { togglePanel(false); break; }
        try { tizen.application.getCurrentApplication().exit(); } catch (err) {}
        break;
    }
  });

  document.addEventListener("visibilitychange", function () {
    if (document.hidden) stopVideo(); else if (state.id) show(state.mode, state.id);
  });

  // ------------------------------------------------------------------ Start

  function loadCatalog(cb) {
    var x = new XMLHttpRequest();
    x.open("GET", "clips/catalog.json");
    x.onload = function () { try { catalog = JSON.parse(x.responseText); } catch (e) {} cb(); };
    x.onerror = function () { cb(); };
    x.send();
  }

  registerKeys();
  checkCaps();
  loadCatalog(function () {
    if (!catalog) { setText("conn", "Testbilder fehlen (clips/catalog.json)", "bad"); return; }
    connect();
  });
})();
