'use strict';
/* When and where the Space Station can be seen. Needs satellite.min.js (SGP4, the standard orbit model). */
const ISS = ((sat) => {
  const RAD = Math.PI / 180, EARTH = 6371, LOW = 10, DARK = -6;
  const orbit = (l1, l2) => { const o = sat.twoline2satrec(l1, l2); return o.error ? null : o; };
  const epoch = (o) => (o.jdsatepoch - 2440587.5) * 86400000;

  /** Direction of the sun, good to about 0.01 degrees. */
  function sun(t) {
    const n = t / 86400000 + 2440587.5 - 2451545, g = (357.528 + 0.9856003 * n) * RAD;
    const l = (280.46 + 0.9856474 * n + 1.915 * Math.sin(g) + 0.02 * Math.sin(2 * g)) * RAD, e = (23.439 - 4e-7 * n) * RAD;
    return [Math.cos(l), Math.cos(e) * Math.sin(l), Math.sin(e) * Math.sin(l)];
  }

  /** Where it is in the sky at a moment: bearing, elevation, distance in km, and whether it can be seen. */
  function look(o, lat, lon, t) {
    const when = new Date(t), pv = sat.propagate(o, when);
    if (!pv || !pv.position) return null;
    const p = pv.position, spin = sat.gstime(when);
    const a = sat.ecfToLookAngles({ latitude: lat * RAD, longitude: lon * RAD, height: 0.05 }, sat.eciToEcf(p, spin));
    const s = sun(t), along = p.x * s[0] + p.y * s[1] + p.z * s[2];
    const lit = along > 0 || Math.hypot(p.x - along * s[0], p.y - along * s[1], p.z - along * s[2]) > EARTH;
    const th = spin + lon * RAD, up = Math.cos(lat * RAD) * (Math.cos(th) * s[0] + Math.sin(th) * s[1]) + Math.sin(lat * RAD) * s[2];
    const dark = Math.asin(up) / RAD < DARK;
    return { t, brg: (a.azimuth / RAD + 360) % 360, elev: a.elevation / RAD, km: a.rangeSat, lit, dark, seen: lit && dark && a.elevation / RAD >= LOW };
  }

  /** Passes that climb above 10 degrees. Those that can be seen carry the visible part as from, top and to. */
  function passes(o, lat, lon, start, days) {
    const out = [], end = start + days * 86400000, STEP = 60000;
    const high = (t) => { const q = look(o, lat, lon, t); return q ? q.elev : -90; };
    const cross = (a, b) => { // a and b lie either side of 10 degrees
      const rising = high(b) > high(a);
      while (b - a > 500) { const m = (a + b) / 2; if ((high(m) > LOW) === rising) b = m; else a = m; }
      return Math.round(b);
    };
    for (let t = start, was = high(t) > LOW, rise = was ? start : 0; t < end; t += STEP) {
      const now = high(t + STEP) > LOW;
      if (now && !was) rise = cross(t, t + STEP);
      if (!now && was) {
        const set = cross(t, t + STEP), all = [];
        for (let q = rise; q <= set; q += 5000) { const v = look(o, lat, lon, q); if (v) all.push(v); }
        const seen = all.filter((v) => v.seen), best = (l) => l.reduce((a, b) => (b.elev > a.elev ? b : a));
        const pass = { rise, set, peak: best(all), path: all, visible: seen.length >= 12 };
        if (pass.visible) Object.assign(pass, { from: seen[0], top: best(seen), to: seen[seen.length - 1], fades: !seen[seen.length - 1].lit || seen[seen.length - 1].elev > LOW + 3 });
        if (all.length) out.push(pass);
      }
      was = now;
    }
    return out;
  }
  return { orbit, epoch, look, passes };
})(typeof satellite === 'undefined' ? require('./satellite.min.js') : satellite);
if (typeof module !== 'undefined') module.exports = ISS;
