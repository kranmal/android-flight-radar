'use strict';
/* The screens. Text from the feed is only ever added as text, never as HTML. */
const App = (() => {
  const PLANE = 'M12 1.5L13.7 8.5L22.5 13.8V15.8L13.7 13.2L13.1 18.8L15.8 20.8V22.3L12 21.2L8.2 22.3V20.8L10.9 18.8L10.3 13.2L1.5 15.8V13.8L10.3 8.5Z';
  const ICON = {
    book: 'M5 4h11a3 3 0 0 1 3 3v13H8a3 3 0 0 1-3-3zM5 17a3 3 0 0 1 3-3h11M9 8h6', sky: 'M4 8V5a1 1 0 0 1 1-1h3M16 4h3a1 1 0 0 1 1 1v3M20 16v3a1 1 0 0 1-1 1h-3M8 20H5a1 1 0 0 1-1-1v-3M12 9v6M9 12h6',
    north: 'M12 3l5 17-5-4-5 4z', filter: 'M4 6h16M7 12h10M10 18h4',
    radar: 'M12 3a9 9 0 1 0 .01 0zM12 8a4 4 0 1 0 .01 0zM12 12l6-6', list: 'M9 6h11M9 12h11M9 18h11M4 6h.5M4 12h.5M4 18h.5',
    bell: 'M6 17V11a6 6 0 0 1 12 0v6l1.5 1.5h-15zM10 21h4', back: 'M20 12H4M11 5l-7 7 7 7', close: 'M5 5l14 14M19 5L5 19',
    desk: 'M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5', play: 'M8 5l11 7-11 7z', stop: 'M7 6h10v12H7z', rain: 'M7 15a4 4 0 0 1 .5-8 5 5 0 0 1 9.500 1.200A3.500 3.500 0 0 1 17 15zM8 18.500l-1 2.500M12.500 18.500l-1 2.500M17 18.500l-1 2.500',
    tune: 'M4 7h9M19 7h1M4 17h1M11 17h9M16 4a3 3 0 1 0 .01 0zM8 14a3 3 0 1 0 .01 0z'
  };
  const RANGES = [10, 25, 50];
  const UNITS = [{ d: 1, dn: 'nm', a: 1, an: 'ft', s: 1, sn: 'kt' }, { d: 1.15078, dn: 'mi', a: 1, an: 'ft', s: 1.15078, sn: 'mph' }, { d: 1.852, dn: 'km', a: 0.3048, an: 'm', s: 1.852, sn: 'km/h' }];
  const ERRORS = {
    offline: 'No connection. Trying again.', limit: 'The flight feed is busy. Trying again shortly.',
    feed: "The flight feed isn't answering properly. Trying again.", receiver: "Can't reach your receiver. Check its address in Settings."
  };
  const native = window.Android;

  let set = null, data = null, error = '', view = 'radar', from = 'radar', sel = null, follow = null, open = null, sort = 'nm', toastTimer = 0;
  const known = new Map(), trails = new Map();
  let scope = null, head = 0, turnedAt = 0, compassOn = false, seek = false, only = '', book = null, tilt = null;
  const rain = { times: [], pics: new Map(), at: -1, asked: 0, error: false, lat: 0, lon: 0, timer: 0 };

  // ---- helpers ----
  const NS = 'http://www.w3.org/2000/svg';
  function h(tag, attrs, ...kids) {
    const e = document.createElement(tag);
    for (const k in attrs || {}) {
      const v = attrs[k];
      if (v == null || v === false) continue;
      if (k === 'on') e.addEventListener('click', v);
      else if (k === 'style') e.style.cssText = v;
      else e.setAttribute(k, v === true ? '' : v);
    }
    e.append(...kids.flat().filter((x) => x != null && x !== false));
    return e;
  }
  function svg(tag, attrs, ...kids) {
    const e = document.createElementNS(NS, tag);
    for (const k in attrs) e.setAttribute(k, attrs[k]);
    e.append(...kids);
    return e;
  }
  // Swaps the contents of a box, skipping parts that do not apply.
  const fill = (box, ...kids) => box.replaceChildren(...kids.flat().filter((x) => x != null && x !== false));
  const icon = (n) => svg('svg', { viewBox: '0 0 24 24', 'aria-hidden': 'true' }, svg('path', { d: ICON[n] }));
  const planeIcon = (hdg) => svg('svg', { viewBox: '0 0 24 24', 'aria-hidden': 'true', style: 'transform:rotate(' + (hdg || 0) + 'deg)' }, svg('path', { d: PLANE }));
  const iconButton = (n, label, on) => h('button', { class: 'icon', 'aria-label': label, on }, icon(n));
  const U = () => UNITS[set.units] || UNITS[0];
  const num = (v, dp = 0) => v.toLocaleString('en-GB', { minimumFractionDigits: dp, maximumFractionDigits: dp });
  const dist = (nm) => { const v = nm * U().d; return num(v, v < 100 ? 1 : 0) + ' ' + U().dn; };
  const near = (nm) => num(Math.round(nm * U().d)) + ' ' + U().dn;
  const height = (ft) => (ft == null ? 'Unknown' : num(Math.round(ft * U().a)) + ' ' + U().an);
  const arrow = (p) => (p.rate > 250 ? '↑' : p.rate < -250 ? '↓' : '');
  const speed = (kt) => (kt == null ? 'Unknown' : num(Math.round(kt * U().s)) + ' ' + U().sn);
  const colour = (p) => 'color:var(--' + (p.alt == null ? 'soft' : p.alt < 5000 ? 'low' : p.alt < 20000 ? 'mid' : 'high') + ')';
  const rangeNm = () => RANGES[set.range] / U().d;
  const route = (p) => (p.route ? p.route.fromCity + ' to ' + p.route.toCity : (p.special ? 'Military or rare type' : 'Route not known'));
  const who = (p) => [p.airline, p.type].filter(Boolean).join(', ');
  const clock = (t) => new Date(t).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' });
  const inRange = () => (data ? data.planes.filter((p) => p.nm <= Math.min(50, rangeNm())) : []);
  const squash = (t) => t.toUpperCase().replace(/[^A-Z0-9]/g, '');
  /** The altitude buttons and the "show only" box. Aircraft with no known height are never hidden by height. */
  function passes(p) {
    if (p.alt != null && (set.bands || '111')[p.alt < 5000 ? 0 : p.alt < 20000 ? 1 : 2] === '0') return false;
    if (!only) return true;
    const r = p.route || {};
    return [p.name, p.reg, p.airline, p.type, p.code, r.from, r.to, r.fromCity, r.toCity].some((t) => t && squash(t).includes(squash(only)));
  }
  const seen = () => inRange().filter(passes);
  const save = (change) => { Object.assign(set, change); if (native) native.save(JSON.stringify(change)); };
  const stat = (label, value, style) => h('div', null, h('div', { class: 'tiny' }, label), h('b', { style }, value));
  const nextOver = () => seen().filter((p) => p.cpaMin != null && p.cpaMin <= 15 && p.cpaNm <= 2).sort((a, b) => a.cpaMin - b.cpaMin)[0];
  const minutes = (m) => (m < 1 ? 'under 1 min' : Math.round(m) + ' min');

  function toast(text) {
    const t = document.getElementById('toast');
    t.textContent = text; t.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { t.hidden = true; }, 4500);
  }
  function seg(label, options, value, pick) {
    const box = h('div', { class: 'seg', role: 'group', 'aria-label': label });
    options.forEach(([text, v]) => box.append(h('button', {
      'aria-pressed': String(v === value),
      on: () => { [...box.children].forEach((b, i) => b.setAttribute('aria-pressed', String(options[i][1] === v))); pick(v); }
    }, text)));
    return box;
  }
  function toggle(label, on, pick) {
    const b = h('button', { class: 'switch', role: 'switch', 'aria-label': label, 'aria-checked': String(!!on), on: () => { on = !on; b.setAttribute('aria-checked', String(on)); pick(on); } }, h('i'));
    return b;
  }
  function status() {
    if (error) return ERRORS[error] + (data ? ' Showing ' + clock(data.time) + '.' : '');
    if (!data) return 'Looking for aircraft';
    const n = seen().length, all = inRange().length;
    if (n < all) return (only ? 'Only ' + only + ': ' : '') + n + ' of ' + all + ' aircraft within ' + RANGES[set.range] + ' ' + U().dn;
    return n ? n + ' aircraft within ' + RANGES[set.range] + ' ' + U().dn : 'Nothing within ' + RANGES[set.range] + ' ' + U().dn + ' right now';
  }

  // ---- towns and airports ----
  const unpack = (text) => text.split(';').map((q) => { const [name, lat, lon] = q.split('|'); return { name, lat: +lat, lon: +lon }; });
  const towns = unpack(TOWNS), airports = unpack(AIRPORTS);
  /** Bearing and distance from the radar centre. Flat-earth maths is well within a pixel at this scale. */
  function offset(c, q) {
    const y = (q.lat - c.lat) * 60, x = ((q.lon - c.lon + 540) % 360 - 180) * 60 * Math.cos((q.lat + c.lat) / 2 * Math.PI / 180);
    return { name: q.name, nm: Math.hypot(x, y), brg: Math.atan2(x, y) * 180 / Math.PI };
  }
  const about = (c, list, nm) => list.filter((q) => Math.abs(q.lat - c.lat) * 60 < nm).map((q) => offset(c, q)).filter((q) => q.nm < nm);

  // ---- rain ----
  const latest = () => rain.times.length - 1;
  const rainAt = () => (rain.at < 0 || rain.at > latest() ? latest() : rain.at);
  function askRain(past) {
    if (!set.rain || !native || !native.rain) return;
    const o = data || set;
    if (Math.abs(o.lat - rain.lat) + Math.abs(o.lon - rain.lon) > .02) { rain.pics.clear(); rain.times = []; rain.at = -1; rain.lat = o.lat; rain.lon = o.lon; }
    rain.asked = Date.now();
    native.rain(rain.lat, rain.lon, !!past);
  }
  function stopRain() { clearInterval(rain.timer); rain.timer = 0; }
  const missing = () => rain.times.some((t) => !rain.pics.has(t));
  function playRain() {
    if (rain.timer) { stopRain(); rain.at = -1; showRain(); return; }
    if (missing()) askRain(true);
    rain.at = 0;
    rain.timer = setInterval(() => {
      // Waits for a picture that is still downloading.
      if (!rain.pics.has(rain.times[rain.at + 1]) && rain.at < latest()) return;
      if (++rain.at >= latest()) { rain.at = -1; stopRain(); }
      showRain();
    }, 400);
    showRain();
  }
  function rainText() {
    const t = rain.times[rainAt()], pic = rain.pics.get(t);
    if (rain.error && !pic) return 'Rain radar unavailable';
    if (!pic) return 'Loading rain';
    return (pic.wet ? 'Rain at ' : 'No rain within ' + near(50) + ' at ') + clock(t);
  }
  /** Updates the picture and its controls without rebuilding the screen, so the slider can be dragged. */
  function showRain() {
    if (scope) scope.rain();
    const box = document.getElementById('rain');
    if (!box) return;
    box.hidden = !set.rain;
    if (!box.firstChild) {
      const key = (n, c) => h('span', { style: 'display:flex;align-items:center;gap:5px' }, h('i', { style: 'width:9px;height:9px;background:' + c }), n);
      const slide = h('input', { type: 'range', min: 0, max: 0, step: 1, 'aria-label': 'Time, over the last two hours' });
      slide.addEventListener('input', () => { stopRain(); if (missing()) askRain(true); rain.at = +slide.value >= latest() ? -1 : +slide.value; showRain(); });
      box.append(h('div', { style: 'display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap' }, h('strong', { class: 'small', id: 'rainText' }),
        h('span', { style: 'display:flex;gap:10px;font-size:12px', class: 'soft' }, key('Light', '#514DA6'), key('Steady', '#8F62D6'), key('Heavy', '#F0A6EE'))),
      h('div', { style: 'display:flex;align-items:center' }, h('button', { class: 'icon', id: 'rainPlay', style: 'width:44px;margin-left:-10px;color:var(--go)', on: playRain }), slide));
    }
    document.getElementById('rainText').textContent = rainText();
    const slide = box.querySelector('input'), play = document.getElementById('rainPlay');
    slide.max = Math.max(0, latest()); slide.value = Math.max(0, rainAt()); slide.disabled = play.disabled = latest() < 1;
    play.setAttribute('aria-label', rain.timer ? 'Stop' : 'Play the last two hours');
    play.replaceChildren(icon(rain.timer ? 'stop' : 'play'));
  }

  // ---- the scope ----
  function makeScope(size, dark, pick) {
    const root = h('div', { class: 'scope', style: 'width:' + size + 'px;height:' + size + 'px' });
    const c = size / 2, R = c - 1;
    const trail = svg('polyline', { stroke: '#FF9A3D', 'stroke-width': 2, 'stroke-opacity': .7 });
    const north = h('span', { class: 'tag', style: 'font-weight:700;font-size:13px;background:' + (dark ? '#0B1A1B' : '#0F2224') }, 'N');
    const picture = h('img', { class: 'rain', alt: '', hidden: true });
    root.append(h('div', { class: 'dish', style: dark ? 'background:#0B1A1B' : '' }, picture, h('div', { class: 'sweep' })),
      svg('svg', { viewBox: '0 0 ' + size + ' ' + size, 'aria-hidden': 'true' },
        svg('circle', { cx: c, cy: c, r: R, stroke: '#4FBEA8', 'stroke-width': 1.5 }),
        svg('circle', { cx: c, cy: c, r: R * 2 / 3 }), svg('circle', { cx: c, cy: c, r: R / 3 }),
        svg('path', { d: 'M' + c + ' 0V' + size + 'M0 ' + c + 'H' + size, 'stroke-dasharray': '2 6' }), trail,
        svg('circle', { cx: c, cy: c, r: 4, fill: '#E8F0EC', stroke: 'none' })),
      north);
    const label = h('span', { class: 'tag soft', style: 'left:' + (c + 5) + 'px;bottom:7px' });
    root.append(label);
    const items = new Map(), ground = h('div', { 'aria-hidden': 'true' });
    root.append(ground);
    let placed = [], mapKey = '', names = [];
    const at = (brg, nm) => { const a = (brg - head) * Math.PI / 180, d = nm / rangeNm() * R; return [c + Math.sin(a) * d, c - Math.cos(a) * d]; };

    /** Draws the places once per centre and range: airports first, then the biggest towns that fit. */
    function drawGround() {
      const o = data || set, key = set.towns === false ? 'off' : [o.lat.toFixed(3), o.lon.toFixed(3), rangeNm(), head].join();
      if (key === mapKey) return;
      mapKey = key; names = []; ground.replaceChildren();
      if (key === 'off') return;
      const nx = c - Math.sin(head * Math.PI / 180) * (R - 14), ny = c - Math.cos(head * Math.PI / 180) * (R - 14);
      const taken = [[c - 9, c - 9, c + 9, c + 9], [nx - 9, ny - 9, nx + 9, ny + 9], [c, size - 24, c + 46, size - 4]];
      const put = (q, air) => {
        const [x, y] = at(q.brg, q.nm), w = q.name.length * 7 + 2;
        const spot = [[x + 6, y - 7], [x - 6 - w, y - 7], [x - w / 2, y + 5], [x - w / 2, y - 19]].find(([m, n]) =>
          [[m, n], [m + w, n], [m, n + 14], [m + w, n + 14]].every(([i, j]) => Math.hypot(i - c, j - c) < R - 3)
          && !taken.some((b) => m < b[2] + 2 && m + w > b[0] - 2 && n < b[3] + 1 && n + 14 > b[1] - 1));
        if (!spot || taken.some((b) => x > b[0] - 4 && x < b[2] + 4 && y > b[1] - 4 && y < b[3] + 4)) return false;
        const box = [spot[0], spot[1], spot[0] + w, spot[1] + 14];
        taken.push(box, [x - 5, y - 5, x + 5, y + 5]);
        const t = h('span', { class: 'town', style: 'left:' + spot[0] + 'px;top:' + spot[1] + 'px' }, q.name);
        ground.append(h('i', { class: air ? 'dot air' : 'dot', style: 'left:' + x + 'px;top:' + y + 'px' }), t);
        names.push({ t, box });
        return true;
      };
      let n = 0;
      about(o, airports, rangeNm()).sort((a, b) => a.nm - b.nm).slice(0, 4).forEach((q) => put(q, true));
      for (const q of about(o, towns, rangeNm())) if (put(q, false) && ++n >= 7) break;
    }

    // A tap picks the closest aircraft, which works even where several overlap.
    root.addEventListener('click', (e) => {
      if (!pick || e.detail === 0) return;
      const b = root.getBoundingClientRect(), x = e.clientX - b.left, y = e.clientY - b.top;
      const hit = placed.map((q) => [Math.hypot(q.x - x, q.y - y), q.p]).sort((m, n) => m[0] - n[0])[0];
      if (hit && hit[0] < 34) pick(hit[1].hex);
    });

    let lastArgs = [[], null];
    function update(planes, chosen) {
      lastArgs = [planes, chosen];
      north.style.left = c - Math.sin(head * Math.PI / 180) * (R - 14) - 5 + 'px';
      north.style.top = c - Math.cos(head * Math.PI / 180) * (R - 14) - 7 + 'px';
      root.classList.toggle('quick', head !== 0);
      label.textContent = RANGES[set.range] + ' ' + U().dn;
      const live = new Set(planes.map((p) => p.hex));
      for (const [hex, it] of items) if (!live.has(hex)) { it.b.remove(); it.t.remove(); items.delete(hex); }
      drawGround();
      placed = planes.map((p) => { const [x, y] = at(p.brg, p.nm); return { p, x, y }; });
      // Labels go on the chosen aircraft first, then the nearest, and are dropped where they would collide.
      const boxes = placed.map((q) => [q.x - 11, q.y - 11, q.x + 11, q.y + 11, q.p.hex]);
      boxes.push([c - 7, c - 7, c + 7, c + 7, '']);
      // An aircraft flying over a town name dims the name.
      for (const q of names) {
        q.t.style.opacity = placed.some((p) => p.x > q.box[0] - 9 && p.x < q.box[2] + 9 && p.y > q.box[1] - 9 && p.y < q.box[3] + 9) ? .3 : 1;
        boxes.push([...q.box, '']);
      }
      const order = [...placed].sort((a, b) => (b.p.hex === chosen) - (a.p.hex === chosen) || a.p.nm - b.p.nm);
      let shown = 0;
      for (const q of order) {
        const p = q.p;
        let it = items.get(p.hex);
        if (!it) {
          it = { b: h(pick ? 'button' : 'div', { class: 'plane', on: pick && ((e) => { if (e.detail === 0) pick(p.hex); }) }), t: h('span', { class: 'name2' }) };
          items.set(p.hex, it);
          root.append(it.b, it.t);
        }
        const on = p.hex === chosen;
        it.b.className = 'plane' + (on ? ' on' : '');
        it.b.style.transform = 'translate(' + q.x + 'px,' + q.y + 'px)';
        it.b.style.color = it.t.style.color = '';
        it.b.style.cssText += ';' + colour(p);
        it.b.replaceChildren(planeIcon((p.hdg || 0) - head));
        if (planes.length > 40) it.b.firstChild.style.width = it.b.firstChild.style.height = '18px';
        if (pick) { it.b.setAttribute('aria-label', [p.name, p.airline, route(p)].filter(Boolean).join(', ')); it.b.setAttribute('aria-pressed', String(on)); }
        // Up to three lines: callsign, airline, then route and height. Lines are dropped where there is no room.
        const trip = [p.route ? p.route.from + '-' + p.route.to : p.code, p.alt == null ? '' : num(Math.round(p.alt * U().a)) + arrow(p)].filter(Boolean).join(' ');
        const options = set.info === false ? [[]] : [[p.airline, trip], [p.airline], [trip], []].map((o) => o.filter(Boolean));
        const gap = on ? 19 : 14;
        let place = null;
        if (on || shown < 12) for (const extra of options) {
          const w = Math.max(p.name.length * 7.6, ...extra.map((l) => l.length * 6.6)) + 2, t = 14 + 13 * extra.length;
          const spot = [[q.x + gap, q.y - t / 2], [q.x - gap - w, q.y - t / 2], [q.x - w / 2, q.y + gap], [q.x - w / 2, q.y - gap - t]].find(([x, y]) => {
            const inside = [[x, y], [x + w, y], [x, y + t], [x + w, y + t]].every(([m, n]) => Math.hypot(m - c, n - c) < R - 2);
            return inside && !boxes.some((o) => o[4] !== p.hex && x < o[2] && x + w > o[0] && y < o[3] && y + t > o[1]);
          });
          if (spot) { place = { x: spot[0], y: spot[1], w, t, extra, left: spot[0] < q.x - w }; break; }
        }
        it.t.hidden = !place;
        if (place) {
          shown++;
          it.t.replaceChildren(p.name, ...place.extra.map((l) => h('small', null, l)));
          it.t.style.cssText = 'left:' + place.x + 'px;top:' + place.y + 'px;width:' + place.w + 'px;text-align:' + (place.left ? 'right' : 'left') + ';' + colour(p);
          boxes.push([place.x, place.y, place.x + place.w, place.y + place.t, '']);
        }
      }
      const path = follow && trails.get(follow);
      trail.setAttribute('points', path && live.has(follow) ? path.filter((q) => q.nm <= rangeNm()).map((q) => at(q.brg, q.nm).map((v) => v.toFixed(1)).join()).join(' ') : '');
    }
    function showPicture() {
      const pic = set.rain && rain.pics.get(rain.times[rainAt()]);
      picture.hidden = !pic;
      // The picture reaches 50 nm each way, whatever the range.
      picture.style.transform = 'translate(-50%,-50%) rotate(' + -head + 'deg)';
      picture.style.width = picture.style.height = size * 50 / rangeNm() + 'px';
      if (pic && picture.src !== pic.url) picture.src = pic.url;
      const old = pic && rainAt() !== latest();
      for (const it of items.values()) it.b.style.opacity = it.t.style.opacity = old ? .3 : 1;
    }
    return { root, update: (planes, chosen) => { update(planes, chosen); showPicture(); }, turn: () => { update(...lastArgs); showPicture(); }, rain: showPicture };
  }

  function rainButton() {
    const b = corner('rain', 'Rain', 'right:-10px;top:-10px', set.rain, () => {
      save({ rain: !set.rain });
      stopRain(); rain.at = -1;
      b.classList.toggle('on', set.rain); b.setAttribute('aria-pressed', String(set.rain));
      if (set.rain) askRain();
      showRain();
    });
    return b;
  }
  function corner(ic, label, place, on, tap) {
    const b = iconButton(ic, label, tap);
    b.classList.add('corner'); b.classList.toggle('on', !!on);
    b.setAttribute('aria-pressed', String(!!on));
    b.style.cssText = place;
    return b;
  }
  function headButton() {
    const b = corner('north', 'Turn with me', 'left:-10px;bottom:-10px', set.headUp, () => {
      save({ headUp: !set.headUp });
      b.classList.toggle('on', set.headUp); b.setAttribute('aria-pressed', String(set.headUp));
      if (!set.headUp) { head = 0; scope.turn(); }
      senseTurning();
      toast(set.headUp ? 'The radar turns with you. Hold the phone flat.' : 'North is at the top.');
    });
    return b;
  }
  function senseTurning() {
    const want = view === 'sky' || (view === 'radar' && !!set.headUp);
    if (!want || view === 'sky') head = 0;
    if (want !== compassOn && native && native.compass) native.compass(want);
    compassOn = want;
  }
  function filterSheet() {
    const d = document.getElementById('sheet');
    const input = h('input', { class: 'field', id: 'only', placeholder: 'Airline, type or place', autocomplete: 'off', maxlength: 30, value: only });
    const apply = (v) => { only = squash(v) ? v.trim() : ''; d.close(); draw(); };
    input.addEventListener('keydown', (e) => { if (e.key === 'Enter') apply(input.value); });
    const count = new Map();
    for (const p of inRange()) for (const n of [p.airline, p.type]) if (n && n !== 'Unknown type') count.set(n, (count.get(n) || 0) + 1);
    const chips = [...count].sort((a, b) => b[1] - a[1]).slice(0, 10);
    d.replaceChildren(h('h1', null, 'Show only'), h('div', { class: 'stack' },
      h('div', null, h('label', { for: 'only', class: 'small soft', style: 'display:block;margin-bottom:6px' }, 'Aircraft matching'), input),
      chips.length > 0 && h('div', null, h('div', { class: 'small soft', style: 'margin-bottom:8px' }, 'In range now'), h('div', { class: 'chips' }, chips.map(([n, c]) => h('button', { class: 'pill', on: () => apply(n) }, n + ' (' + c + ')')))),
      h('div', { style: 'display:flex;gap:10px' }, h('button', { class: 'big', style: 'color:var(--go)', on: () => apply('') }, 'Show all'), h('button', { class: 'big fill', style: 'flex:1', on: () => apply(input.value) }, 'Apply'))));
    d.showModal();
  }

  function clockInput(label, key) {
    const i = h('input', { type: 'time', class: 'time', 'aria-label': label, value: set[key] });
    i.addEventListener('change', () => { if (i.value) save({ [key]: i.value }); });
    return i;
  }

  // ---- Space Station ----
  const station = { orbit: null, asked: 0, error: false, passes: null, key: '', sent: '' };
  const COMPASS = ['north', 'north-east', 'east', 'south-east', 'south', 'south-west', 'west', 'north-west'];
  const way = (b) => COMPASS[Math.round(b / 45) % 8];
  const here = () => data || set;
  const stationNow = () => (station.orbit ? ISS.look(station.orbit, here().lat, here().lon, Date.now()) : null);
  const good = () => (station.passes || []).filter((p) => p.visible && p.to.t > Date.now());
  function dayName(t) {
    const d = new Date(t), today = new Date(), diff = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(today.getFullYear(), today.getMonth(), today.getDate())) / 86400000);
    if (diff === 0) return d.getHours() >= 17 ? 'Tonight' : 'Today';
    if (diff === 1) return d.getHours() >= 17 ? 'Tomorrow night' : 'Tomorrow';
    return d.toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric', month: 'short' });
  }
  const lasts = (p) => { const m = Math.max(1, Math.round((p.to.t - p.from.t) / 60000)); return m + (m === 1 ? ' minute' : ' minutes'); };
  function askStation() {
    if (!native || !native.station || Date.now() - station.asked < (station.orbit ? 6 * 3600000 : 11 * 60000)) return;
    station.asked = Date.now();
    native.station();
  }
  /** Works the passes out again when the place, the orbit or the day changes. */
  function planPasses() {
    if (!station.orbit) return;
    const o = here(), key = [o.lat.toFixed(1), o.lon.toFixed(1), station.orbit.jdsatepoch, new Date().toDateString()].join();
    if (key !== station.key) {
      station.key = key;
      // An orbit more than two weeks old has drifted too far to trust.
      station.passes = Date.now() - ISS.epoch(station.orbit) > 14 * 86400000 ? null : ISS.passes(station.orbit, o.lat, o.lon, Date.now() - 12 * 60000, 10);
    }
    remind();
  }
  function remind() {
    if (!native || !native.reminders) return;
    const list = !set.station ? [] : good().filter((p) => p.from.t - 600000 > Date.now()).slice(0, 30)
      .map((p) => ({ t: p.from.t - 600000, text: clock(p.from.t) + ', look ' + way(p.from.brg) + '. In view for ' + lasts(p) + ', climbing to ' + Math.round(p.top.elev) + '°.' }));
    const text = JSON.stringify(list);
    if (text !== station.sent) { station.sent = text; native.reminders(text); }
  }
  function stationStrip() {
    if (!station.orbit || !station.passes) return null;
    const p = good()[0], on = p && p.from.t <= Date.now();
    return h('button', { class: 'strip small', style: 'width:calc(100% - 24px)' + (on ? ';border-color:var(--go)' : ''), on: () => go('station') },
      h('span', null, h('span', { class: 'soft' }, 'Space Station'), h('br'), p ? (on ? h('strong', null, 'In the sky now') : [h('strong', null, dayName(p.from.t)), ', look ' + way(p.from.brg)]) : 'No visible passes in the next 10 days'),
      p ? h('strong', { style: 'font-size:17px;flex:none' }, on ? 'Look up' : clock(p.from.t)) : '');
  }
  /** The path across the sky: middle is overhead, edge is the horizon, matching the radar when the phone is flat. */
  function dome(p) {
    const at = (q) => { const a = q.brg * Math.PI / 180, d = (90 - Math.max(0, q.elev)) / 90 * 90; return (100 + Math.sin(a) * d).toFixed(1) + ' ' + (100 - Math.cos(a) * d).toFixed(1); };
    const line = (l) => 'M' + l.map(at).join('L');
    const seen = p.path.filter((q) => q.seen), end = at(p.to).split(' '), from = at(p.from).split(' ');
    const l = seen.length, a = at(seen[Math.floor(l / 2)]).split(' ').map(Number), b = at(seen[Math.min(l - 1, Math.floor(l / 2) + 2)]).split(' ').map(Number);
    const t = (x, y, n) => svg('text', { x, y, 'text-anchor': 'middle', 'font-size': 12, 'font-weight': 700, fill: '#E8F0EC' }, n);
    return svg('svg', { viewBox: '-10 -10 220 220', width: 172, height: 172, style: 'flex:none', role: 'img', 'aria-label': 'Path from ' + way(p.from.brg) + ' to ' + way(p.to.brg) },
      svg('circle', { cx: 100, cy: 100, r: 90, fill: '#0F2224', stroke: '#4FBEA8', 'stroke-width': 1.5 }), svg('circle', { cx: 100, cy: 100, r: 60, fill: 'none', stroke: '#35595A' }), svg('circle', { cx: 100, cy: 100, r: 30, fill: 'none', stroke: '#35595A' }),
      t(100, 5, 'N'), t(200, 104, 'E'), t(100, 204, 'S'), t(0, 104, 'W'),
      svg('path', { d: line(p.path), fill: 'none', stroke: '#6F8A86', 'stroke-width': 1.5, 'stroke-dasharray': '3 4' }), svg('path', { d: line(seen), fill: 'none', stroke: '#FFFFFF', 'stroke-width': 3, 'stroke-linecap': 'round' }),
      svg('circle', { cx: from[0], cy: from[1], r: 5, fill: '#6FE0C8' }), svg('circle', { cx: end[0], cy: end[1], r: 3.5, fill: '#FFFFFF' }),
      svg('path', { d: 'M7 0L-5 -6V6Z', fill: '#FFFFFF', transform: 'translate(' + a[0] + ' ' + a[1] + ') rotate(' + Math.atan2(b[1] - a[1], b[0] - a[0]) * 180 / Math.PI + ')' }));
  }

  // ---- pointing at the sky ----
  /** Where an aircraft is this second, carried on from its last report. */
  function nowAt(p) {
    const age = Math.min(60, Math.max(0, (Date.now() - data.time) / 1000)), b = p.brg * Math.PI / 180, a = (p.hdg || 0) * Math.PI / 180;
    const go2 = p.kt && p.hdg != null ? p.kt / 3600 * age : 0;
    const x = p.nm * Math.sin(b) + go2 * Math.sin(a), y = p.nm * Math.cos(b) + go2 * Math.cos(a), nm = Math.hypot(x, y);
    const alt = p.alt + (p.rate || 0) * age / 60;
    return { p, nm, brg: Math.atan2(x, y) * 180 / Math.PI, elev: Math.atan2(alt / 6076.12 - nm * nm / 6880.13, Math.max(nm, .01)) * 180 / Math.PI };
  }
  /** Turns a direction in the sky into phone coordinates: x right, y up, z towards you. */
  function toPhone(brg, elev) {
    const a = (brg - tilt.d) * Math.PI / 180, e = elev * Math.PI / 180, R = tilt.r;
    const E = Math.sin(a) * Math.cos(e), N = Math.cos(a) * Math.cos(e), Z = Math.sin(e);
    return [R[0] * E + R[3] * N + R[6] * Z, R[1] * E + R[4] * N + R[7] * Z, R[2] * E + R[5] * N + R[8] * Z];
  }
  function guide(brg, elev) {
    const R = tilt.r, turn = ((brg - tilt.d - Math.atan2(-R[2], -R[5]) * 180 / Math.PI) % 360 + 540) % 360 - 180, lift = elev - Math.asin(Math.max(-1, Math.min(1, -R[8]))) * 180 / Math.PI;
    const say = [Math.abs(turn) > 8 && 'turn ' + (turn > 0 ? 'right ' : 'left ') + Math.round(Math.abs(turn)) + '°', Math.abs(lift) > 8 && 'tilt ' + (lift > 0 ? 'up ' : 'down ') + Math.round(Math.abs(lift)) + '°'].filter(Boolean).join(', ');
    return say ? say[0].toUpperCase() + say.slice(1) : 'Hold steady';
  }
  function drawSky() {
    const box = document.getElementById('sky'), info = document.getElementById('skyInfo');
    if (!box) return;
    if (!tilt || !data) { info.replaceChildren(h('p', { class: 'soft' }, data ? 'Waiting for the compass' : 'Looking for aircraft')); return; }
    const W = box.clientWidth, H = box.clientHeight, f = W / 2 / Math.tan(25 * Math.PI / 180);
    const spot = (brg, elev) => { const [x, y, z] = toPhone(brg, elev); return z < -.15 ? [W / 2 + x / -z * f, H / 2 - y / -z * f] : null; };
    const parts = [];
    for (const el of [0, 30, 60]) {
      let d = '', pen = false;
      for (let b = 0; b <= 360; b += 5) { const q = spot(b, el); d += q ? (pen ? 'L' : 'M') + q[0].toFixed(1) + ' ' + q[1].toFixed(1) : ''; pen = !!q; }
      if (d) parts.push(svg('path', { d, fill: 'none', stroke: el ? '#35595A' : '#4FBEA8', 'stroke-width': el ? 1 : 2, 'stroke-dasharray': el ? '2 6' : 'none' }));
    }
    ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'].forEach((n, i) => { const q = spot(i * 45, 0); if (q) parts.push(svg('text', { x: q[0], y: q[1] + 22, 'text-anchor': 'middle', 'font-size': 15, 'font-weight': 700, fill: '#E8F0EC' }, n)); });
    const up = data.planes.filter((p) => p.alt != null && p.nm <= 40 && passes(p)).map(nowAt).filter((q) => q.elev > .5);
    const iss = stationNow(), coming = seek && good()[0];
    // What the pointer guides you to: the station itself, or the spot where it will first appear.
    const mark = iss && iss.elev > 0 ? iss : coming ? coming.from : null;
    let best = null;
    for (const q of up) { q.off = Math.acos(Math.max(-1, Math.min(1, -toPhone(q.brg, q.elev)[2]))) * 180 / Math.PI; if (!best || q.off < best.off) best = q; }
    const hit = best && best.off < 10 ? best : null;
    for (const q of up) {
      const at = spot(q.brg, q.elev);
      if (!at || at[0] < -30 || at[0] > W + 30 || at[1] < -30 || at[1] > H + 30) continue;
      const on = q === hit, k = on ? 1.6 : Math.max(.7, 1.3 - q.nm / 40), col = q.p.alt < 5000 ? '#FF9A3D' : q.p.alt < 20000 ? '#F6E3A1' : '#8CCBF2';
      const g = svg('g', { transform: 'translate(' + at[0].toFixed(1) + ' ' + at[1].toFixed(1) + ')' },
        svg('circle', { r: 26, fill: 'transparent', stroke: on ? '#E8F0EC' : 'none', 'stroke-width': 2 }),
        svg('path', { d: PLANE, fill: col, transform: 'scale(' + k + ') translate(-12 -12)' }),
        svg('text', { y: 42, 'text-anchor': 'middle', 'font-size': on ? 15 : 12, 'font-weight': on ? 700 : 400, fill: col }, q.p.name));
      g.addEventListener('click', () => show(q.p.hex));
      parts.push(g);
    }
    const lineUp = (coming && coming.path) || (iss && iss.elev > 0 && ((station.passes || []).find((p) => p.rise <= Date.now() && p.set >= Date.now()) || {}).path);
    if (lineUp) {
      let d = '', pen = false;
      for (const v of lineUp) { const q = spot(v.brg, v.elev); d += q ? (pen ? 'L' : 'M') + q[0].toFixed(1) + ' ' + q[1].toFixed(1) : ''; pen = !!q; }
      if (d) parts.push(svg('path', { d, fill: 'none', stroke: '#FFFFFF', 'stroke-opacity': .5, 'stroke-width': 1.5, 'stroke-dasharray': '4 6' }));
    }
    let onStation = false;
    if (mark) {
      onStation = -toPhone(mark.brg, mark.elev)[2] > Math.cos(10 * Math.PI / 180) && (seek || !hit);
      const q = spot(mark.brg, mark.elev);
      if (q) parts.push(svg('g', { transform: 'translate(' + q[0].toFixed(1) + ' ' + q[1].toFixed(1) + ')' }, svg('circle', { r: 26, fill: 'none', stroke: '#FFFFFF', 'stroke-width': onStation ? 2 : 0 }),
        svg('path', { d: 'M0 -9L2.200 -2.200L9 0L2.200 2.200L0 9L-2.200 2.200L-9 0L-2.200 -2.200Z', fill: '#FFFFFF' }), svg('text', { y: 42, 'text-anchor': 'middle', 'font-size': 14, 'font-weight': 700, fill: '#FFFFFF' }, mark === iss ? 'Space Station' : 'Appears here ' + clock(mark.t))));
    }
    parts.push(svg('path', { d: 'M' + (W / 2 - 34) + ' ' + H / 2 + 'h14M' + (W / 2 + 20) + ' ' + H / 2 + 'h14M' + W / 2 + ' ' + (H / 2 - 34) + 'v14M' + W / 2 + ' ' + (H / 2 + 20) + 'v14', stroke: '#6FE0C8', 'stroke-width': 2, 'stroke-linecap': 'round' }));
    box.querySelector('svg.view2').replaceChildren(...parts);

    let body;
    if (onStation) {
      body = [h('strong', { style: 'font-size:24px;line-height:30px' }, 'Space Station'), h('p', null, mark !== iss ? 'Will appear here at ' + clock(mark.t) + ', ' + dayName(mark.t).toLowerCase() + '.' : iss.seen ? 'Look for a bright, steady light moving smoothly.' : iss.dark ? 'In the earth\'s shadow, so you can\'t see it.' : iss.elev < 10 ? 'Very low, near the horizon.' : 'Up there, but the sky is too bright to see it.')];
      if (mark === iss) body.push(h('p', { class: 'soft small', style: 'margin-top:4px' }, dist(iss.km / 1.852) + ' away'));
    } else if (seek && mark) {
      body = [h('p', { class: 'soft small' }, mark === iss ? 'Space Station' : 'Where the Space Station will appear'), h('strong', { style: 'font-size:20px;line-height:28px' }, guide(mark.brg, mark.elev))];
    } else if (seek) {
      body = [h('strong', { style: 'font-size:20px;line-height:28px' }, 'No visible pass coming up')];
    } else if (hit) {
      const p = hit.p;
      body = [h('strong', { style: 'font-size:24px;line-height:30px' }, p.name), h('p', { style: 'font-weight:700' }, who(p)), h('p', null, route(p)), h('p', { class: 'soft small', style: 'margin-top:4px' }, dist(hit.nm) + ' away, ' + height(p.alt) + arrow(p))];
    } else if (up.length) {
      // Guide them to the closest one: sideways first, then up or down.
      const q = up.reduce((a, b) => (b.nm < a.nm ? b : a));
      body = [h('p', { class: 'soft small' }, 'Closest is ' + [q.p.airline, q.p.name].filter(Boolean).join(' ')), h('strong', { style: 'font-size:20px;line-height:28px' }, guide(q.brg, q.elev))];
    } else body = [h('strong', { style: 'font-size:20px;line-height:28px' }, 'Nothing above the horizon'), h('p', { class: 'soft small' }, only || (set.bands || '111') !== '111' ? 'Your filters may be hiding some.' : 'Try again in a few minutes.')];
    if (tilt.a < 2) body.push(h('p', { class: 'small', style: 'color:#FFD9AE;margin-top:6px' }, 'Compass is unsure. Wave the phone in a figure of eight.'));
    info.replaceChildren(...body);
  }

  // ---- screens ----
  const screens = {
    radar() {
      const size = Math.round(Math.min(innerWidth - 40, innerHeight * .48));
      scope = makeScope(size, false, (hex) => { sel = hex; if (follow && follow !== hex) follow = null; refresh(); });
      return h('div', { class: 'view' },
        h('header', { class: 'top', style: 'padding-right:10px' },
          h('div', null, h('h1', null, 'Over ' + set.place), h('p', { class: 'small soft', id: 'status' })),
          h('div', { style: 'display:flex' }, iconButton('desk', 'Desk mode', () => go('desk')), iconButton('tune', 'Settings', () => go('settings')))),
        h('div', { style: 'position:relative;margin:0 auto;width:' + size + 'px' }, scope.root,
          set.hasCompass !== false && corner('sky', 'Point at the sky', 'left:-10px;top:-10px', false, () => { seek = false; go('sky'); }), rainButton(),
          set.hasCompass !== false && headButton(), corner('filter', 'Show only', 'right:-10px;bottom:-10px', only, filterSheet)),
        h('div', { style: 'display:flex;justify-content:space-between;align-items:center;gap:10px;padding:14px 20px 0' },
          h('div', { style: 'display:flex;gap:11px', role: 'group', 'aria-label': 'Heights shown' }, ['Low', 'Mid', 'High'].map((n, i) => {
            const b = h('button', { class: 'band', 'aria-pressed': String((set.bands || '111')[i] === '1'), on: () => {
              const v = [...(set.bands || '111')];
              v[i] = v[i] === '1' ? '0' : '1';
              b.setAttribute('aria-pressed', String(v[i] === '1'));
              save({ bands: v.join('') }); refresh();
            } }, h('i', { style: 'color:var(--' + n.toLowerCase() + ')' }), n);
            return b;
          })),
          h('div', { style: 'width:192px' }, seg('Range', RANGES.map((r, i) => [r + ' ' + U().dn, i]), set.range, (i) => { save({ range: i }); refresh(); }))),
        h('div', { id: 'rain', class: 'strip', style: 'display:block;padding:10px 16px 2px' }),
        h('div', { id: 'live' }));
    },
    list() {
      return h('div', { class: 'view' },
        h('header', { style: 'padding:20px 20px 12px' }, h('h1', null, 'Nearby'), h('p', { class: 'small soft', id: 'status', style: 'margin-bottom:12px' }),
          h('div', { style: 'display:flex;gap:8px', role: 'group', 'aria-label': 'Sort by' }, [['Nearest', 'nm'], ['Lowest', 'alt'], ['Callsign', 'name']].map(([t, k]) =>
            h('button', { class: 'pill', 'aria-pressed': String(k === sort), on: () => { sort = k; draw(); } }, t)))),
        h('div', { class: 'rows', id: 'live' }));
    },
    detail() {
      return h('div', { style: 'flex:1;min-height:0;display:flex;flex-direction:column' },
        h('div', { style: 'padding:10px 8px 0' }, iconButton('back', 'Back', back)),
        h('div', { class: 'view', id: 'live' }), h('div', { id: 'actions', style: 'padding:10px 12px 16px;display:flex;gap:10px' }));
    },
    alerts() {
      return h('div', { class: 'view' },
        h('header', { style: 'padding:20px 20px 16px' }, h('h1', null, 'Alerts'), h('p', { class: 'small soft' }, 'Your phone buzzes when one of these flies over')),
        !set.notify && h('div', { class: 'notice' }, 'Notifications are off, so alerts are only listed here.', h('button', { on: () => native && native.notifications() }, 'Turn on')),
        h('div', { class: 'rows' },
          set.rules.map((r) => h('div', { class: 'row', style: 'min-height:76px' },
            h('div', { class: 'main' }, h('h2', null, r.name), h('p', { class: 'small soft' }, ruleNote(r)),
              /^u/.test(r.id) && h('button', { class: 'small', style: 'color:var(--go);min-height:40px;padding-right:20px', on: () => { save({ rules: set.rules.filter((x) => x !== r) }); draw(); } }, 'Remove')),
            toggle(r.name, r.on, (on) => { r.on = on; save({ rules: set.rules }); }))),
          h('button', { class: 'big line', on: () => ruleSheet() }, 'New alert'),
          h('div', { class: 'row', style: 'margin-top:20px' }, h('div', { class: 'main' }, h('h2', null, 'Keep watching when closed'),
            h('p', { class: 'small soft' }, 'Checks once a minute. Uses more battery.')),
          toggle('Keep watching when closed', set.background, (on) => save({ background: on }))),
          h('div', { class: 'row' }, h('div', { class: 'main' }, h('h2', null, 'Space Station passes'), h('p', { class: 'small soft' }, '10 minutes before each one you can see'),
            h('button', { class: 'small', style: 'color:var(--go);min-height:40px;padding-right:20px', on: () => go('station') }, 'See the times')),
          toggle('Space Station passes', set.station, (on) => { save({ station: on }); remind(); })),
          h('div', { class: 'row' }, h('div', { class: 'main' }, h('h2', null, 'Speak alerts'), h('p', { class: 'small soft' }, 'Reads them aloud, such as "Jet2 from Palma"')),
            toggle('Speak alerts', set.speak, (on) => save({ speak: on }))),
          h('div', { class: 'row' }, h('div', { class: 'main' }, h('h2', null, 'Quiet hours'), h('p', { class: 'small soft' }, 'Alerts are listed here but stay silent'),
            set.quiet && h('div', { style: 'display:flex;align-items:center;gap:10px;margin-top:8px' }, clockInput('Quiet from', 'quietFrom'), 'to', clockInput('Quiet until', 'quietTo'))),
          toggle('Quiet hours', set.quiet, (on) => { save({ quiet: on }); draw(); }))),
        h('section', { style: 'padding:8px 20px 0' }, h('h2', { style: 'margin-bottom:8px' }, 'Spotted lately'), h('div', { id: 'live' })));
    },
    sky() {
      return h('div', { style: 'flex:1;min-height:0;display:flex;flex-direction:column' },
        h('header', { style: 'display:flex;align-items:center;gap:4px;padding:10px 8px' }, iconButton('back', 'Back', back), h('h1', null, 'Point at the sky')),
        h('div', { class: 'sky', id: 'sky' }, svg('svg', { class: 'view2' })),
        h('div', { class: 'card', id: 'skyInfo', role: 'status', style: 'margin:0 12px 16px;min-height:132px' }));
    },
    station() {
      return h('div', { class: 'view' }, h('header', { style: 'display:flex;align-items:center;gap:4px;padding:10px 8px 4px' }, iconButton('back', 'Back', back), h('h1', null, 'Space Station')),
        h('div', { id: 'live' }),
        h('div', { class: 'rows', style: 'margin-top:16px' }, h('div', { class: 'row' }, h('div', { class: 'main' }, h('h2', null, 'Remind me'), h('p', { class: 'small soft' }, '10 minutes before each pass you can see')),
          toggle('Remind me', set.station, (on) => { save({ station: on }); remind(); if (on && native && !set.notify) native.notifications(); }))),
        h('p', { class: 'small soft', style: 'padding:4px 20px 0' }, 'Times are for ' + set.place + '. Clouds aren\'t taken into account. Open the app at least once a week to keep the times accurate.'));
    },
    logbook() {
      if (native && native.logbook) native.logbook(false);
      return h('div', { class: 'view' }, h('header', { style: 'padding:20px 20px 12px' }, h('h1', null, 'Logbook'), h('p', { class: 'small soft' }, 'Every aircraft that comes within ' + near(5) + ' of you')), h('div', { id: 'live' }));
    },
    settings() {
      const place = h('input', { class: 'field', id: 'place', placeholder: 'Town, postcode or 51.50, -0.12', enterkeyhint: 'search', autocomplete: 'off' });
      const find = () => { if (!place.value.trim()) return; place.blur(); if (native) native.place(place.value); };
      place.addEventListener('keydown', (e) => { if (e.key === 'Enter') find(); });
      const rx = h('input', { class: 'field', placeholder: 'Such as 192.168.1.50', autocomplete: 'off', autocapitalize: 'off', value: set.receiver });
      rx.addEventListener('change', () => save({ receiver: rx.value.trim() }));
      const part = (name, note, ...kids) => h('section', null, h('h2', null, name), h('p', { class: 'small soft' }, note), ...kids);
      const link = (t, u) => h('a', { href: u, style: 'display:inline-block;padding:4px 0' }, t);
      return h('div', { class: 'view' },
        h('header', { style: 'display:flex;align-items:center;gap:4px;padding:10px 8px 12px' }, iconButton('back', 'Back', back), h('h1', null, 'Settings')),
        h('div', { class: 'stack' },
          part('Radar centre', 'Now centred on ' + set.place,
            seg('Radar centre', [['My location', 'gps'], ['Fixed point', 'fixed']], set.mode, (v) => { save({ mode: v }); draw(); }),
            set.mode === 'fixed' && h('div', { style: 'display:flex;gap:8px;margin-top:10px' }, h('label', { for: 'place', hidden: true }, 'Place'), place, h('button', { class: 'big fill', on: find }, 'Set'))),
          part('Units', 'Used for distance, height and speed', seg('Units', [['nm, ft, kt', 0], ['mi, ft, mph', 1], ['km, m, km/h', 2]], set.units, (v) => save({ units: v }))),
          h('section', { style: 'display:flex;align-items:center;gap:16px' }, h('div', { style: 'flex:1' }, h('h2', null, 'Towns and airports'), h('p', { class: 'small soft' }, 'Names on the radar, stored in the app')),
            toggle('Towns and airports', set.towns !== false, (on) => save({ towns: on }))),
          h('section', { style: 'display:flex;align-items:center;gap:16px' }, h('div', { style: 'flex:1' }, h('h2', null, 'Flight info on the radar'), h('p', { class: 'small soft' }, 'Airline, route and height beside each aircraft')),
            toggle('Flight info on the radar', set.info !== false, (on) => save({ info: on }))),
          part('Refresh', 'Slower saves battery and data', seg('Refresh', [['5 s', 5], ['10 s', 10], ['30 s', 30]], set.refresh, (v) => save({ refresh: v }))),
          part('Live data from', 'Your own receiver works over home Wi-Fi',
            seg('Live data from', [['Online feed', 'online'], ['My receiver', 'receiver']], set.source, (v) => { save({ source: v }); draw(); }),
            set.source === 'receiver' && h('div', { style: 'margin-top:10px' }, rx)),
          part('Desk mode', 'Turns a phone on a stand into a round radar display. The screen stays on until you close it.', h('button', { class: 'big line', on: () => go('desk') }, 'Open desk mode')),
          part('Widget', set.hasWidget ? 'On your home screen. Updates every 30 minutes, or tap refresh' : 'The nearest aircraft on your home screen', !set.hasWidget && h('button', { class: 'big line', on: () => native && native.widget() }, 'Add widget')),
          set.canPin && part('Home screen icon', set.pinned ? 'Flight Radar is on your home screen' : 'Opens the radar with one tap', !set.pinned && h('button', { class: 'big line', on: () => native && native.icon() }, 'Add to home screen')),
          h('section', { class: 'small soft', style: 'border-top:1px solid var(--line);padding-top:16px' },
            h('p', null, 'Positions from ', link('adsb.fi', 'https://adsb.fi'), ', with ', link('adsb.lol', 'https://www.adsb.lol'), ' (ODbL) as backup and for routes. For personal use. Rain from ', link('RainViewer', 'https://www.rainviewer.com'), '. Airlines from ', link('OpenFlights', 'https://openflights.org/data'), ' (ODbL). Space Station orbit from ', link('CelesTrak', 'https://celestrak.org'), '. Town names from ', link('GeoNames', 'https://www.geonames.org'), ' (CC BY 4.0).'),
            h('p', { style: 'margin-top:6px' }, 'Coverage has gaps and routes can be wrong. Never use this for navigation.'))));
    },
    desk() {
      const size = Math.round(Math.min(innerHeight - 24, innerWidth * .5));
      scope = makeScope(size, true, null);
      return h('div', { class: 'desk' }, scope.root, h('div', { class: 'info' },
        h('div', { style: 'display:flex;justify-content:space-between;align-items:center' }, h('span', { class: 'soft', id: 'where' }), iconButton('close', 'Close desk mode', back)),
        h('div', { id: 'live', style: 'flex:1;min-height:0;display:flex;flex-direction:column' })));
    }
  };

  // The parts of each screen that change with every update.
  const live = {
    radar(box) {
      const list = seen();
      if (follow) sel = follow;
      const p = list.find((q) => q.hex === sel) || list[0];
      scope.update(list, p && p.hex);
      const over = nextOver();
      const pass = good()[0], soon = pass && pass.from.t - Date.now() < 3600000;
      fill(box, 
        soon && stationStrip(),
        p ? h('button', { class: 'card', on: () => show(p.hex) },
          h('div', { style: 'display:flex;justify-content:space-between;align-items:baseline;gap:12px' }, h('strong', { style: 'font-size:24px;line-height:30px' }, p.name), h('span', { class: 'small soft', style: 'text-align:right' }, p.type)),
          p.airline && h('p', { style: 'margin-top:3px;font-weight:700' }, p.airline),
          h('p', { style: 'margin:' + (p.airline ? 0 : 3) + 'px 0 12px' }, route(p)),
          h('div', { class: 'grid' }, stat('Altitude', height(p.alt) + arrow(p), colour(p)), stat('Speed', speed(p.kt)), stat('From you', dist(p.nm))))
          : h('div', { class: 'card soft' }, data ? (inRange().length ? 'Everything in range is hidden by your filters.' : 'Nothing in range. Try a wider circle.') : 'Aircraft will appear here in a moment.'),
        p && h('div', { class: 'strip small' }, over
          ? h('span', null, h('span', { class: 'soft' }, 'Next overhead'), h('br'), h('strong', null, over.name), ', ' + route(over))
          : h('span', { class: 'soft' }, 'Nothing due overhead in the next 15 minutes'),
        over ? h('strong', { style: 'font-size:17px;flex:none' }, minutes(over.cpaMin)) : ''),
        !soon && stationStrip());
    },
    list(box) {
      const list = seen().sort((a, b) => (sort === 'name' ? a.name.localeCompare(b.name) : (a[sort] == null ? 1e9 : a[sort]) - (b[sort] == null ? 1e9 : b[sort])));
      fill(box, ...(list.length ? list.map((p) => h('button', { class: 'row', style: colour(p), on: () => show(p.hex) }, planeIcon(p.hdg),
        h('div', { class: 'main' }, h('strong', { style: 'font-size:17px;line-height:24px' }, p.name), h('div', { class: 'small' }, route(p)), h('div', { class: 'soft', style: 'font-size:13px;line-height:19px' }, who(p))),
        h('div', { class: 'end' }, h('strong', { style: 'font-size:17px;line-height:24px;color:var(--text)' }, dist(p.nm)), h('div', { class: 'small' }, height(p.alt) + arrow(p)))))
        : [h('p', { class: 'empty' }, data ? (inRange().length ? 'Everything in range is hidden by your filters.' : 'No aircraft in range. Widen the circle on the radar.') : 'Looking for aircraft')]));
    },
    detail(box) {
      const p = known.get(open);
      if (!p) { fill(box, h('p', { class: 'empty' }, 'That aircraft has gone out of range.')); document.getElementById('actions').replaceChildren(); return; }
      const lost = data && p.at < data.time;
      const up = p.elev == null ? '' : p.elev < 1 ? ', on the horizon' : ', ' + Math.round(p.elev) + '° up';
      const near2 = p.cpaMin == null ? 'moving away.' : p.cpaNm <= 1 ? 'coming towards you. Passes overhead in ' + (p.cpaMin < 1 ? 'under a minute.' : 'about ' + minutes(p.cpaMin).replace(' min', p.cpaMin < 1.5 ? ' minute.' : ' minutes.'))
        : 'closest in ' + minutes(p.cpaMin) + ', ' + dist(p.cpaNm) + ' from you.';
      const r = p.route, scroll = box.scrollTop;
      const vs = p.rate == null ? 'Unknown' : set.units === 2 ? num(Math.abs(p.rate) * .00508, 1) + ' m/s' : num(Math.abs(p.rate)) + ' fpm';
      fill(box, 
        h('div', { style: 'padding:0 20px' }, h('h1', { style: 'font-size:36px;line-height:44px' }, p.name), h('p', { class: 'soft' }, who(p)),
          r && h('div', { style: 'display:flex;justify-content:space-between;gap:16px;margin-top:18px' },
            h('div', null, h('strong', { style: 'font-size:24px;line-height:30px' }, r.from), h('div', { class: 'tiny' }, r.fromCity)),
            h('div', { style: 'text-align:right' }, h('strong', { style: 'font-size:24px;line-height:30px' }, r.to), h('div', { class: 'tiny' }, r.toCity))),
          r && h('div', { style: 'position:relative;height:24px;margin-top:6px;color:var(--low)' },
            h('div', { style: 'position:absolute;left:0;right:0;top:11px;height:2px;background:#35595A' }), h('div', { style: 'position:absolute;left:0;top:11px;height:2px;background:currentColor;width:' + r.done * 100 + '%' }),
            h('div', { class: 'plane', style: 'transition:none;top:12px;left:calc(12px + (100% - 24px)*' + r.done + ')' }, planeIcon(90)))),
        lost && h('div', { class: 'notice', style: 'margin:14px 12px 0' }, 'Signal lost. Last seen at ' + clock(p.at) + '.'),
        h('section', { class: 'card', style: 'display:flex;align-items:center;gap:16px;margin-top:16px' },
          svg('svg', { viewBox: '0 0 104 104', width: 96, height: 96, style: 'flex:none', 'aria-hidden': 'true' },
            svg('circle', { cx: 52, cy: 52, r: 50, fill: '#0F2224', stroke: '#4FBEA8', 'stroke-width': 1.5 }), svg('path', { d: 'M52 5v7M52 92v7M5 52h7M92 52h7', stroke: '#9DB3AF', 'stroke-width': 1.5 }),
            svg('text', { x: 52, y: 25, 'text-anchor': 'middle', 'font-size': 12, 'font-weight': 700, fill: '#E8F0EC' }, 'N'),
            svg('path', { d: 'M52 14L60 32H54V56H50V32H44Z', fill: '#FF9A3D', transform: 'rotate(' + p.brg + ' 52 52)' }), svg('circle', { cx: 52, cy: 52, r: 5, fill: '#E8F0EC' })),
          h('div', null, h('h2', { style: 'font-size:19px;line-height:26px' }, 'Look ' + p.look + up), h('p', { class: 'small', style: 'margin-top:4px;color:#B4C6C2' }, dist(p.nm) + ' away and ' + near2))),
        h('div', { class: 'grid', style: 'padding:20px 20px 0' }, stat('Altitude', height(p.alt), colour(p)), stat(p.rate > 0 ? 'Climbing' : p.rate < 0 ? 'Descending' : 'Climb rate', vs), stat('Ground speed', speed(p.kt)),
          stat('Heading', p.hdg == null ? 'Unknown' : Math.round(p.hdg) + '°'), stat('Registration', p.reg || 'Unknown'), stat('Squawk', p.squawk || 'None')),
        chart(open));
      box.scrollTop = scroll;
      document.getElementById('actions').replaceChildren(
        h('button', { class: 'big fill', style: 'flex:1', 'aria-pressed': String(follow === open), on: () => { follow = follow === open ? null : open; if (follow) { sel = follow; go('radar'); } else refresh(); } }, follow === open ? 'Stop following' : 'Follow on radar'),
        h('button', { class: 'big dim', on: () => ruleSheet(p) }, 'Add alert'));
    },
    alerts(box) {
      fill(box, ...(set.log.length ? set.log.slice(0, 12).map((l) => h('div', { class: 'small', style: 'display:flex;gap:14px;padding:10px 0;border-top:1px solid var(--line)' },
        h('span', { class: 'soft', style: 'flex:none' }, new Date(l.t).toDateString() === new Date().toDateString() ? l.time : new Date(l.t).toLocaleDateString('en-GB', { day: 'numeric', month: 'short' })),
        h('strong', { style: 'flex:none;min-width:72px' }, l.name), h('span', null, l.what)))
        : [h('p', { class: 'small soft' }, 'Nothing yet. Alerts you get will be listed here.')]));
    },
    settings() {},
    sky() { drawSky(); },
    station(box) {
      if (!station.passes) { fill(box, h('p', { class: 'empty' }, station.orbit ? 'The orbit data is too old. Connect to the internet to update it.' : station.error ? 'Couldn\'t get the orbit. It will try again in a few minutes.' : 'Getting the orbit')); return; }
      const all = good(), p = all[0], next = station.passes.find((q) => q.set > Date.now());
      const extra = next && (!p || next.rise < p.rise) && h('p', { class: 'small soft', style: 'padding:14px 20px 0' }, 'It next goes over ' + dayName(next.rise).toLowerCase() + ' at ' + clock(next.rise) + ', but ' + (next.peak.dark ? 'it will be hidden in the earth\'s shadow.' : 'the sky will be too bright to see it.'));
      if (!p) { fill(box, h('p', { class: 'empty' }, 'No passes you can see in the next 10 days. They come in runs of a week or two, so check again soon.'), extra); return; }
      const on = p.from.t <= Date.now();
      fill(box, h('section', { class: 'card', style: 'padding:18px 16px' },
        h('div', { class: 'small soft' }, on ? 'In the sky now' : dayName(p.from.t)), h('strong', { style: 'font-size:40px;line-height:48px' }, clock(p.from.t)),
        h('div', { style: 'display:flex;gap:14px;align-items:center;margin-top:8px' }, dome(p), h('div', { style: 'min-width:0' }, h('h2', null, 'Look ' + way(p.from.brg)),
          h('p', { class: 'small', style: 'margin-top:4px' }, (p.top.t - p.from.t < 20000 && p.from.elev > 13 ? 'Appears out of the earth\'s shadow, ' + Math.round(p.from.elev) + '° up' : 'Climbs to ' + Math.round(p.top.elev) + '° in the ' + way(p.top.brg)) + (p.fades ? ', then fades in the ' : ', then sets in the ') + way(p.to.brg) + '.'),
          h('p', { class: 'small soft', style: 'margin-top:6px' }, lasts(p) + (p.top.elev >= 60 ? ', nearly overhead' : p.top.elev >= 30 ? ', a good height' : ', quite low')))),
        set.hasCompass !== false && h('button', { class: 'big fill', style: 'width:100%;margin-top:14px', on: () => { seek = true; go('sky'); } }, 'Show me where')),
      extra,
      all.length > 1 && h('section', { style: 'padding:20px 20px 0' }, h('h2', { style: 'margin-bottom:6px' }, 'After that'), all.slice(1, 13).map((q) => h('div', { style: 'display:flex;gap:12px;padding:10px 0;border-top:1px solid var(--line)' },
        h('div', { style: 'flex:1;min-width:0' }, h('strong', null, dayName(q.from.t)), h('div', { class: 'small soft' }, way(q.from.brg) + ' to ' + way(q.to.brg) + ', ' + lasts(q))),
        h('div', { style: 'text-align:right;flex:none' }, h('strong', null, clock(q.from.t)), h('div', { class: 'small soft' }, 'up to ' + Math.round(q.top.elev) + '°'))))));
    },
    logbook(box) {
      const b = book;
      if (!b) { fill(box, h('p', { class: 'empty' }, 'Opening the logbook')); return; }
      const how = h('p', { class: 'small soft', style: 'padding:16px 20px 0' }, set.background ? 'Logging while the app is open and while it keeps watching.' : 'Logs while the app is open. To log all day, turn on "Keep watching when closed" in Alerts.');
      if (!b.total) { fill(box, h('p', { class: 'empty' }, 'Nothing yet. The next aircraft to pass near you will be your first entry.'), how); return; }
      const box4 = (n, l) => h('div', null, h('b', { style: 'display:block;font-size:26px;line-height:32px' }, num(n)), h('div', { class: 'tiny' }, l));
      const most = Math.max(1, ...b.days.map((d) => d.n)), lead = Math.max(1, ...b.top.map((t) => t.n));
      const old = (t) => (new Date(t).toDateString() === new Date().toDateString() ? clock(t) : new Date(t).toLocaleDateString('en-GB', { day: 'numeric', month: 'short' }));
      fill(box,
        h('div', { style: 'display:grid;grid-template-columns:repeat(4,1fr);gap:8px;padding:4px 20px 0' }, box4(b.today, 'Today'), box4(b.total, 'In all'), box4(b.types, b.types === 1 ? 'Type' : 'Types'), box4(b.airlines, b.airlines === 1 ? 'Airline' : 'Airlines')),
        b.rare && h('div', { class: 'card' }, h('div', { class: 'small soft' }, 'Rarest catch'), h('strong', { style: 'font-size:20px;line-height:28px' }, b.rare.type),
          h('p', { class: 'small' }, [b.rare.airline, b.rare.name].filter(Boolean).join(' ') + ', ' + old(b.rare.t) + '. Seen ' + (b.rare.n === 1 ? 'once.' : b.rare.n + ' times.'))),
        h('section', { style: 'padding:20px 20px 0' }, h('h2', { style: 'margin-bottom:8px' }, 'Last 7 days'),
          h('div', { style: 'display:grid;grid-template-columns:repeat(7,1fr);gap:8px;align-items:end;height:112px' }, b.days.map((d, i) => h('div', { style: 'text-align:center' }, h('div', { class: 'small' }, num(d.n)),
            h('div', { style: 'height:' + Math.max(2, Math.round(d.n / most * 64)) + 'px;border-radius:4px 4px 0 0;background:' + (i === 6 ? 'var(--go)' : '#35706A') }), h('div', { class: 'tiny' }, i === 6 ? 'Today' : d.d))))),
        b.top.length > 0 && h('section', { style: 'padding:20px 20px 0' }, h('h2', { style: 'margin-bottom:4px' }, 'Most seen'),
          b.top.map((t) => h('div', { style: 'padding:6px 0' }, h('div', { class: 'small', style: 'display:flex;justify-content:space-between' }, h('span', null, t.type), h('strong', null, num(t.n))), h('div', { style: 'height:5px;border-radius:3px;background:#35706A;width:' + t.n / lead * 100 + '%' })))),
        h('section', { style: 'padding:20px 20px 0' }, h('h2', { style: 'margin-bottom:4px' }, 'Latest'),
          b.recent.map((q) => h('div', { style: 'display:flex;gap:12px;padding:10px 0;border-top:1px solid var(--line)' },
            h('div', { style: 'flex:1;min-width:0' }, h('strong', null, q.name), (q.newType || q.newAirline) && h('span', { class: 'badge' }, q.newType ? 'New type' : 'New airline'),
              h('div', { class: 'small' }, q.route || 'Route not known'), h('div', { class: 'small soft' }, [q.airline, q.type].filter(Boolean).join(', '))),
            h('div', { class: 'small', style: 'text-align:right;flex:none' }, old(q.t), h('div', { class: 'soft' }, dist(q.nm)))))),
        how, h('div', { style: 'padding:16px 20px 0' }, h('button', { class: 'big line', on: clearSheet }, 'Clear logbook')));
    },
    desk(box) {
      const list = seen(), p = (follow && list.find((q) => q.hex === follow)) || list[0];
      scope.update(list, p && p.hex);
      document.getElementById('where').textContent = error ? ERRORS[error] : p ? (p.hex === follow ? 'Following, ' : 'Nearest, ') + dist(p.nm) + ' ' + p.look : '';
      fill(box, ...(p ? [h('div', { class: 'name' }, p.name), h('p', { style: 'font-size:18px;line-height:26px;margin-top:4px' }, route(p), h('br'), h('span', { class: 'soft' }, who(p))),
        h('div', { style: 'margin-top:auto;display:flex;gap:32px' }, stat('Altitude', height(p.alt) + arrow(p), colour(p)), stat('Speed', speed(p.kt)))]
        : [h('div', { class: 'name' }, 'Clear skies'), h('p', { class: 'soft' }, status())]));
    }
  };

  function chart(hex) {
    const t = (trails.get(hex) || []).filter((q) => q.alt != null);
    if (t.length < 3) return h('p', { class: 'small soft', style: 'padding:20px' }, 'The altitude chart fills in as this aircraft is tracked.');
    const W = 372, H = 96, a = t[0].t, span = Math.max(1, t[t.length - 1].t - a);
    let lo = Math.min(...t.map((q) => q.alt)), hi = Math.max(...t.map((q) => q.alt));
    if (hi - lo < 1000) { const m = (hi + lo) / 2; lo = m - 500; hi = m + 500; }
    const pt = t.map((q) => ((q.t - a) / span * (W - 8)).toFixed(1) + ',' + (84 - (q.alt - lo) / (hi - lo) * 72).toFixed(1));
    const end = pt[pt.length - 1].split(',');
    const mins = Math.max(1, Math.round(span / 60000));
    return h('section', { style: 'padding:20px 20px 0' },
      h('div', { style: 'display:flex;justify-content:space-between;margin-bottom:8px', class: 'small' }, h('strong', null, 'Altitude, last ' + (mins === 1 ? 'minute' : mins + ' minutes')), h('span', { class: 'soft' }, height(t[0].alt) + ' to ' + height(t[t.length - 1].alt))),
      svg('svg', { viewBox: '0 0 ' + W + ' ' + H, width: '100%', 'aria-hidden': 'true', fill: 'none' }, svg('path', { d: 'M0 95.5H' + W, stroke: '#35595A' }),
        svg('path', { d: 'M0,95L' + pt.join('L') + 'L' + end[0] + ',95Z', fill: '#15292B' }), svg('path', { d: 'M' + pt.join('L'), stroke: '#FF9A3D', 'stroke-width': 2.5, 'stroke-linejoin': 'round' }), svg('circle', { cx: end[0], cy: end[1], r: 5, fill: '#FF9A3D' })));
  }

  // ---- alerts ----
  function ruleNote(r) {
    const within = 'within ' + near(r.nm);
    if (r.kind === 'low') return 'Below ' + height(r.alt) + ' and ' + within;
    if (r.kind === 'squawk') return '7500, 7600 or 7700, ' + within;
    return within[0].toUpperCase() + within.slice(1);
  }
  function ruleSheet(p) {
    const d = document.getElementById('sheet');
    const r = { kind: p ? (p.code ? 'type' : 'flight') : 'type', nm: 25, alt: 5000 };
    const draw = () => {
      const hint = r.kind === 'type' ? 'Such as A380, 747 or Spitfire' : r.kind === 'airline' ? 'Such as Emirates or Jet2' : 'Such as BAW14E or G-ABCD';
      const input = h('input', { class: 'field', id: 'what', placeholder: hint, autocomplete: 'off', autocapitalize: 'characters', maxlength: 30, value: p ? (r.kind === 'type' ? p.type : r.kind === 'airline' ? p.airline : p.name) : '' });
      const err = h('p', { class: 'small', role: 'alert', style: 'color:#FFB98A;margin-top:6px', hidden: true }, r.kind === 'type' ? 'Enter an aircraft type.' : r.kind === 'airline' ? 'Enter an airline.' : 'Enter a flight or registration.');
      const part = (t, k) => h('div', null, h('div', { class: 'small soft', style: 'margin-bottom:6px' }, t), k);
      const kinds = [['Type', 'type'], ['Flight', 'flight']];
      if (!p || p.airline) kinds.push(['Airline', 'airline']);
      if (!p) kinds.push(['Low', 'low']);
      d.replaceChildren(h('h1', null, 'New alert'), h('div', { class: 'stack' },
        seg('Alert for', kinds, r.kind, (k) => { r.kind = k; if (k === 'low') r.nm = 5; draw(); }),
        r.kind === 'low' ? part('Below', seg('Below', [2000, 5000, 10000].map((a) => [height(a), a]), r.alt, (a) => { r.alt = a; }))
          : h('div', null, h('label', { for: 'what', class: 'small soft', style: 'display:block;margin-bottom:6px' }, r.kind === 'type' ? 'Aircraft type' : r.kind === 'airline' ? 'Airline' : 'Flight or registration'), input, err),
        part('Within', seg('Within', [5, 10, 25, 50].map((n) => [near(n), n]), r.nm, (n) => { r.nm = n; })),
        h('div', { style: 'display:flex;gap:10px' }, h('button', { class: 'big', style: 'color:var(--go)', on: () => d.close() }, 'Cancel'),
          h('button', { class: 'big fill', style: 'flex:1', on: () => {
            const v = input.value.trim();
            if (r.kind !== 'low' && v.replace(/[^a-z0-9]/gi, '').length < 2) { err.hidden = false; return; }
            const rule = { id: 'u' + Date.now(), name: r.kind === 'low' ? 'Low flyover' : v, kind: r.kind, nm: r.nm, on: true };
            if (r.kind === 'low') rule.alt = r.alt; else rule.value = v;
            save({ rules: [...set.rules, rule] });
            d.close();
            toast('Alert added for ' + rule.name + '.');
            if (native && !set.notify) native.notifications();
            if (view === 'alerts') App.redraw();
          } }, 'Save alert'))));
    };
    draw();
    d.showModal();
  }

  function clearSheet() {
    const d = document.getElementById('sheet');
    d.replaceChildren(h('h1', null, 'Clear the logbook?'), h('p', { style: 'margin:10px 0 18px' }, 'This deletes all ' + num(book.total) + ' sightings from your phone. It can\'t be undone.'),
      h('div', { style: 'display:flex;gap:10px' }, h('button', { class: 'big fill', style: 'flex:1', on: () => d.close() }, 'Keep it'), h('button', { class: 'big', style: 'color:#FFB98A', on: () => { d.close(); native.logbook(true); } }, 'Delete all')));
    d.showModal();
  }

  // ---- moving around ----
  function draw() {
    if (!set) return;
    const app = document.getElementById('app');
    const old = app.querySelector('.view'), top = old && app.dataset.view === view ? old.scrollTop : 0;
    scope = null;
    const kids = [screens[view]()];
    if (['radar', 'list', 'logbook', 'alerts'].includes(view)) kids.push(h('nav', { 'aria-label': 'Main' }, [['radar', 'Radar', 'radar'], ['list', 'Nearby', 'list'], ['logbook', 'Logbook', 'book'], ['alerts', 'Alerts', 'bell']].map(([v, t, i]) =>
      h('button', { 'aria-current': v === view ? 'page' : null, on: () => go(v) }, icon(i), t))));
    app.replaceChildren(...kids);
    app.dataset.view = view;
    senseTurning();
    if (view !== 'radar') { stopRain(); rain.at = -1; }
    refresh();
    const now = app.querySelector('.view');
    if (now) now.scrollTop = top;
  }
  function refresh() {
    const s = document.getElementById('status'), box = document.getElementById('live');
    if (s) s.textContent = status();
    if (box) live[view](box);
    showRain();
  }
  function go(v) {
    if (v === view) return;
    if (v === 'sky') tilt = null;
    document.getElementById('toast').hidden = true;
    if (v === 'desk' || view === 'desk') { if (native) native.desk(v === 'desk'); }
    if (v === 'detail' || v === 'settings' || v === 'desk' || v === 'sky' || v === 'station') { if (view !== 'desk' && view !== 'detail') from = view === 'settings' ? 'radar' : view; }
    view = v;
    draw();
  }
  function show(hex) { open = hex; go('detail'); }
  function back() {
    const d = document.getElementById('sheet');
    if (d.open) { d.close(); return true; }
    if (view === 'radar') return false;
    if (view === 'sky' && seek) { seek = false; view = 'radar'; go('station'); return true; }
    go(['detail', 'settings', 'desk'].includes(view) ? from : 'radar');
    return true;
  }
  let sizeTimer = 0;
  addEventListener('resize', () => { clearTimeout(sizeTimer); sizeTimer = setTimeout(() => { if (view === 'radar' || view === 'desk') draw(); }, 80); });

  return {
    back,
    redraw: draw,
    turn(t) {
      tilt = t;
      if (view === 'sky') { drawSky(); return; }
      if (view !== 'radar' || !set.headUp || !scope || Date.now() - turnedAt < 200) return;
      // Works held flat or upright: uses the top edge and the back of the phone together.
      const to = (Math.atan2(t.r[1] - t.r[2], t.r[4] - t.r[5]) * 180 / Math.PI + t.d + 360) % 360;
      if (Math.abs((to - head + 540) % 360 - 180) < 2) return;
      head = to; turnedAt = Date.now();
      scope.turn();
    },
    station(o) {
      station.error = !!o.error;
      if (!o.error) { station.orbit = ISS.orbit(o.l1, o.l2); planPasses(); }
      if (set) refresh();
    },
    logbook(b) { book = b; if (view === 'logbook') refresh(); },
    message: toast,
    open(hex) { const d = document.getElementById('sheet'); if (d.open) d.close(); if (hex === 'ISS') { go('station'); return; } if (view === 'detail') { open = hex; draw(); } else show(hex); },
    settings(s) {
      const moved = set && set.place !== s.place;
      if (moved && view !== 'settings') trails.clear();
      const typing = document.activeElement && document.activeElement.tagName === 'INPUT';
      set = s;
      if (!typing) draw();
      if (set.rain && !rain.asked) askRain();
    },
    rain(r) {
      rain.error = !!r.error;
      if (!r.error && Math.abs(r.lat - rain.lat) + Math.abs(r.lon - rain.lon) > .02) return;
      if (r.times) {
        const was = rain.at >= 0 && rain.times[rain.at];
        rain.times = r.times;
        for (const t of rain.pics.keys()) if (!r.times.includes(t)) rain.pics.delete(t);
        if (was) rain.at = r.times.indexOf(was);
      }
      if (r.url) rain.pics.set(r.time, r);
      if (set) showRain();
    },
    data(d) {
      if (d.error) { error = d.error; if (set) refresh(); return; }
      if (data && Math.abs(d.lat - data.lat) + Math.abs(d.lon - data.lon) > .02) trails.clear();
      error = ''; data = d;
      if (set && d.log) set.log = d.log;
      for (const p of d.planes) {
        p.at = d.time;
        known.set(p.hex, p);
        const t = trails.get(p.hex) || [];
        if (!t.length || t[t.length - 1].t < d.time) t.push({ t: d.time, alt: p.alt, brg: p.brg, nm: p.nm });
        while (t.length && t[0].t < d.time - 20 * 60000) t.shift();
        trails.set(p.hex, t);
      }
      for (const [hex, p] of known) if (p.at < d.time - 30 * 60000) { known.delete(hex); trails.delete(hex); }
      if (view === 'logbook' && native && native.logbook) native.logbook(false);
      if (set) { askStation(); planPasses(); refresh(); }
      // New rain pictures come every 10 minutes. A failed or moved radar is asked again sooner.
      if (set && set.rain) {
        const moved = Math.abs(d.lat - rain.lat) + Math.abs(d.lon - rain.lon) > .02;
        if (moved || Date.now() - rain.asked > (rain.error ? 60000 : 4 * 60000)) askRain();
      }
    }
  };
})();
