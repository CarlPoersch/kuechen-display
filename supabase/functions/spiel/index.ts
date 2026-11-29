// ============================================================
// Edge Function "spiel": Spielseite und Tabellen für Hubert (Fußball).
//   GET .../spiel/match?lg=ger.1&id=<spiel>   Tore, Karten, Statistik, Aufstellung mit Positionen
//   GET .../spiel/table?l=soccer/ger.1        Tabelle bzw. Gruppen, Zonen, Form je Team
//   GET .../spiel/teams?l=soccer/ger.1        Wappen je Team (auch hw/<liga>)
//   GET .../spiel/day?l=&d=YYYYMMDD&n=         Spiele eines Tages · GET .../spiel/h2h?l=&a=&b=  H2H
//   GET .../spiel/days?l=a,b,c&d=YYYYMMDD      Spiele eines Tages in mehreren Wettbewerben (max. 4 Abrufe gleichzeitig)
//   GET .../spiel/team?l=a,b&t=<team>          Teamseite: Saison und Kader · GET .../spiel/cal?l=  Spieltermine
//   GET .../spiel/next?t=<team>@<l1>,<l2>&t=…  nächstes Spiel je Team (Sport-Kachel, ältere App)
//   GET .../spiel/favs?p=<sport>|<art>|<id>|<ligen>&p=…  Favoriten: Spiele und letztes/nächstes Spiel je Teilnehmer
// Quelle: ESPN. feeds/match bleibt für ältere App-Versionen unverändert.
// Design: docs/specs/2026-11-28-sport-spielseite-design.md
// ============================================================
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "x-kueche-key, content-type, authorization, apikey",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
};
const UA = { "User-Agent": "Hubert/1.0 (privates Wanddisplay)" };

// ---------- Zugang: Haushalts-Schlüssel (Web) oder Login (App) ----------
const goodKeys = new Map<string, number>();
async function keyOk(key: string | null): Promise<boolean> {
  if (!key) return false;
  const seen = goodKeys.get(key);
  if (seen && Date.now() - seen < 10 * 60_000) return true;
  const svc = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const r = await fetch(Deno.env.get("SUPABASE_URL") + "/rest/v1/rpc/kueche_check", {
    method: "POST",
    headers: { "Content-Type": "application/json", apikey: svc, Authorization: "Bearer " + svc },
    body: JSON.stringify({ p_key: key }),
  });
  const ok = r.ok && (await r.json()) === true;
  if (ok) goodKeys.set(key, Date.now());
  return ok;
}
async function userOk(auth: string | null): Promise<boolean> {
  if (!auth || !auth.startsWith("Bearer ")) return false;
  const seen = goodKeys.get(auth);
  if (seen && Date.now() - seen < 5 * 60_000) return true;
  const svc = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const r = await fetch(Deno.env.get("SUPABASE_URL") + "/auth/v1/user", { headers: { apikey: svc, Authorization: auth } });
  if (r.ok) goodKeys.set(auth, Date.now());
  return r.ok;
}

// ---------- Zwischenspeicher (fällt eine Quelle aus: letzter guter Stand) ----------
const cache = new Map<string, { at: number; val: unknown }>();
async function cached<T>(key: string, ms: number, load: () => Promise<T>): Promise<T | null> {
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < ms) return hit.val as T;
  try {
    const val = await load();
    cache.set(key, { at: Date.now(), val });
    return val;
  } catch (e) {
    if (!String(e).includes(PAUSED)) console.error("Quelle fehlgeschlagen:", key, String(e));
    return hit ? (hit.val as T) : null;
  }
}
// Notbremse: Antwortet ESPN einmal mit 403/429, 10 Minuten gar keine ESPN-Abrufe (letzter Stand bleibt).
// Vorher klopfte jede Abfrage weiter an und hielt die Sperre am Laufen (29.11., 17:00–17:29).
let espnPause = 0;
const PAUSED = "ESPN-Pause";
async function getJson(url: string) {
  const espn = url.includes("espn.com");
  if (espn && Date.now() < espnPause) throw new Error(PAUSED);
  const r = await fetch(url, { headers: UA });
  if (espn && (r.status === 403 || r.status === 429)) {
    if (Date.now() >= espnPause) console.error("ESPN sperrt (HTTP " + r.status + ") – 10 min Pause");
    espnPause = Date.now() + 600_000;
  }
  if (!r.ok) throw new Error("HTTP " + r.status + " " + url);
  return await r.json();
}

const ESPN = "https://site.api.espn.com/apis/site/v2/sports/";

// Deutsche Namen (ESPN liefert Englisch)
const NAMES: Record<string, string> = {
  "Bayern Munich": "FC Bayern", "Bayern München": "FC Bayern", "Germany": "Deutschland", "FC Cologne": "1. FC Köln",
  "Borussia Dortmund": "Dortmund", "Bayer Leverkusen": "Leverkusen", "Borussia Monchengladbach": "Gladbach",
  "Borussia Mönchengladbach": "Gladbach", "Eintracht Frankfurt": "Frankfurt", "VfB Stuttgart": "Stuttgart",
  "Hamburg SV": "HSV", "Werder Bremen": "Bremen", "SC Freiburg": "Freiburg", "TSG Hoffenheim": "Hoffenheim",
  "VfL Wolfsburg": "Wolfsburg", "FC Augsburg": "Augsburg", "Mainz": "Mainz 05",
  "France": "Frankreich", "Spain": "Spanien", "Italy": "Italien", "Netherlands": "Niederlande", "Belgium": "Belgien",
  "Austria": "Österreich", "Switzerland": "Schweiz", "Denmark": "Dänemark", "Poland": "Polen", "Czechia": "Tschechien",
  "Czech Republic": "Tschechien", "Hungary": "Ungarn", "Croatia": "Kroatien", "Turkey": "Türkei", "Türkiye": "Türkei",
  "Greece": "Griechenland", "Sweden": "Schweden", "Norway": "Norwegen", "Scotland": "Schottland", "Slovakia": "Slowakei",
  "Slovenia": "Slowenien", "Serbia": "Serbien", "Romania": "Rumänien", "Republic of Ireland": "Irland", "Ireland": "Irland",
  "Northern Ireland": "Nordirland", "Iceland": "Island", "Finland": "Finnland", "Luxembourg": "Luxemburg",
  "Georgia": "Georgien", "Argentina": "Argentinien", "Brazil": "Brasilien", "United States": "USA", "Mexico": "Mexiko",
  "Morocco": "Marokko", "Paris Saint-Germain": "Paris SG", "Internazionale": "Inter Mailand", "AC Milan": "AC Mailand",
  "Barcelona": "FC Barcelona", "Atletico Madrid": "Atlético", "Manchester City": "Man City", "Manchester United": "Man United",
};
const de = (n: string) => NAMES[n] ?? n;

function ymd(d: Date) { return d.toISOString().slice(0, 10).replace(/-/g, ""); }

function fbDetail(st: any): string {
  const name = st?.type?.name ?? "";
  if (name === "STATUS_HALFTIME") return "Halbzeit";
  if (st?.type?.state === "in") return st.displayClock || "live";
  if (st?.type?.state === "post") {
    const sd = st.type.shortDetail || "";
    if (/AET/.test(sd)) return "n. V.";
    if (/Pen|PK/i.test(sd)) return "n. E.";
    if (/Postp/i.test(sd)) return "verschoben";
    return "Ende";
  }
  return /Postp/i.test(name) ? "verschoben" : "";
}

// ============================================================
// TABELLE (Fußball): Tabelle bzw. Gruppen, Zonen, Form je Team
//   GET .../spiel/table?l=soccer/ger.1
// Quelle: ESPN-Tabelle (Reihenfolge, Zonen) + Spielplan je Team im selben
// Wettbewerb (Form). Bewusst nichts selbst berechnet – lieber keine
// Angabe als eine falsche Tabelle.
// ============================================================
const ZONES: [RegExp, string][] = [
  [/^Champions League qualif/i, "Champions-League-Quali"], [/^Champions League/i, "Champions League"],
  [/^Europa League qualif/i, "Europa-League-Quali"], [/^Europa League/i, "Europa League"],
  [/^(Europa )?Conference League qualif/i, "Conference-League-Quali"], [/Conference League/i, "Conference League"],
  [/round of 16/i, "Achtelfinale"], [/playoffs? - seeded/i, "Play-offs (gesetzt)"], [/playoffs? - unseeded/i, "Play-offs (ungesetzt)"],
  [/knockout|playoff round/i, "K.-o.-Runde"], [/Promotion playoff/i, "Aufstiegs-Relegation"], [/Promotion/i, "Aufstieg"],
  [/Relegation playoff/i, "Relegation"], [/Relegation/i, "Abstieg"], [/Eliminated/i, "Ausgeschieden"],
  [/Qualif|Advance/i, "Weiter"],
];
const zoneDE = (t: string) => ZONES.find(([r]) => r.test(t))?.[1] ?? t;
const groupDE = (n: string) => n.replace(/^Group\s+/i, "Gruppe ").replace(/^League Phase$/i, "Ligaphase");

async function form(id: string, team: string): Promise<string[]> {
  const j: any = await cached("sched:" + id + ":" + team, 30 * 60_000, () => getJson(ESPN + id + "/teams/" + team + "/schedule"));
  const done = (j?.events ?? []).filter((e: any) => e.competitions?.[0]?.status?.type?.completed)
    .sort((a: any, b: any) => Date.parse(b.date) - Date.parse(a.date)).slice(0, 5);
  return done.map((e: any) => {
    const cs = e.competitions[0].competitors ?? [];
    const me = cs.find((c: any) => String(c.team?.id ?? c.id) === team), them = cs.find((c: any) => c !== me);
    if (!me || !them) return "";
    if (me.winner === true) return "S";
    if (them.winner === true) return "N";
    const a = Number(me.score?.value ?? me.score), b = Number(them.score?.value ?? them.score);
    return a > b ? "S" : a < b ? "N" : "U";
  }).filter(Boolean);
}

async function table(id: string) {
  if (!/^soccer\/[a-z0-9_.]+$/.test(id)) throw new Error("Liga unbekannt");
  // Läuft in der Liga gerade ein Spiel, wird die Tabelle öfter frisch geholt
  const today: any = await cached("e:" + id + ":" + ymd(new Date()), 60_000, () => getJson(ESPN + id + "/scoreboard?limit=100&dates=" + ymd(new Date())));
  const live = (today?.events ?? []).some((e: any) => e.status?.type?.state === "in");
  const j: any = await cached("tab:" + id + (live ? ":live" : ""), live ? 60_000 : 10 * 60_000,
    () => getJson("https://site.api.espn.com/apis/v2/sports/" + id + "/standings"));
  if (!j) return { l: id, groups: [], zones: [], form: {} };
  const parts: any[] = j.children?.length ? j.children : j.standings ? [{ name: "", standings: j.standings }] : [];
  const zones: { c: string; t: string }[] = [];
  const zoneIdx = (note: any): number | undefined => {
    if (!note?.description) return undefined;
    const t = zoneDE(note.description), c = note.color ?? "#8E8E93";
    let i = zones.findIndex((z) => z.t === t);
    if (i < 0) { zones.push({ c, t }); i = zones.length - 1; }
    return i;
  };
  const groups = parts.map((g: any) => {
    const rows = (g.standings?.entries ?? []).map((e: any) => {
      const st = (n: string) => e.stats?.find((x: any) => x.name === n);
      const num = (n: string) => Number(st(n)?.value ?? st(n)?.displayValue ?? 0) || 0;
      return { id: String(e.team?.id ?? ""), n: de(e.team?.displayName ?? ""), k: e.team?.abbreviation ?? "",
        p: num("rank") || 0, sp: num("gamesPlayed"), s: num("wins"), u: num("ties"), nl: num("losses"),
        tf: num("pointsFor"), tg: num("pointsAgainst"), td: num("pointDifferential"), pk: num("points"),
        z: zoneIdx(e.note) };
    }).sort((a: any, b: any) => (a.p || 99) - (b.p || 99));
    rows.forEach((r: any, i: number) => { if (!r.p) r.p = i + 1; });
    return { n: parts.length > 1 ? groupDE(g.name ?? "") : undefined, rows };
  }).filter((g: any) => g.rows.length > 1);
  const ids = [...new Set(groups.flatMap((g: any) => g.rows.map((r: any) => r.id)).filter(Boolean))].slice(0, 64);
  const forms = await Promise.all(ids.map((t) => form(id, t).catch(() => [] as string[])));
  const fm: Record<string, string[]> = {};
  ids.forEach((t, i) => { if (forms[i].length) fm[t] = forms[i]; });
  return { l: id, at: new Date().toISOString(), live, groups, zones, form: fm };
}

// ============================================================
// SPIELDETAILS
// ============================================================
const STATS: [string, string][] = [
  ["possessionPct", "Ballbesitz"], ["totalShots", "Schüsse"], ["shotsOnTarget", "Aufs Tor"],
  ["wonCorners", "Ecken"], ["foulsCommitted", "Fouls"], ["offsides", "Abseits"],
  ["saves", "Paraden"], ["yellowCards", "Gelbe Karten"], ["redCards", "Rote Karten"],
];
async function match(lg: string, id: string) {
  if (!/^[a-z0-9_.]+$/.test(lg) || !/^\d+$/.test(id)) throw new Error("bad");
  const s: any = await cached("m:" + lg + ":" + id, 20_000, () => getJson(ESPN + "soccer/" + lg + "/summary?event=" + id));
  if (!s) throw new Error("no data");
  const comp = s.header?.competitions?.[0];
  const home = comp.competitors.find((c: any) => c.homeAway === "home") ?? comp.competitors[0];
  const away = comp.competitors.find((c: any) => c.homeAway === "away") ?? comp.competitors[1];
  const hid = String(home.team.id);
  const st = comp.status;
  const side = (c: any) => ({ n: de(c.team.displayName), id: String(c.team.id), score: c.score, win: c.winner === true,
    ht: c.linescores?.[0]?.displayValue });
  const events = (s.keyEvents ?? []).map((k: any) => {
    const type = k.type?.text ?? "";
    let kind = "";
    if (/Own Goal/i.test(type)) kind = "own";
    else if (/Penalty - Scored/i.test(type)) kind = "pen";
    else if (/^Goal/i.test(type)) kind = "goal";
    else if (/Second Yellow|Yellow.*Red/i.test(type)) kind = "yellowred";
    else if (/Yellow/i.test(type)) kind = "yellow";
    else if (/Red/i.test(type)) kind = "red";
    else if (/Substitution/i.test(type)) kind = "sub";
    if (!kind) return null;
    const ps = (k.participants ?? []).map((p: any) => p.athlete?.displayName).filter(Boolean);
    let who = ps[0] ?? "", extra = kind.match(/goal|pen/) && ps[1] ? "Vorlage: " + ps[1] : "";
    if (kind === "sub") {
      const m = /([^.]+?) replaces (.+?)\.?\s*$/.exec(k.text ?? "");
      if (m) { who = m[1].trim(); extra = "für " + m[2]; }
    }
    return { min: k.clock?.displayValue ?? "", kind, side: String(k.team?.id) === hid ? "h" : "a", who, extra };
  }).filter(Boolean);
  const teams = s.boxscore?.teams ?? [];
  const statOf = (t: any, name: string) => t?.statistics?.find((x: any) => x.name === name)?.displayValue;
  const th = teams.find((t: any) => String(t.team.id) === hid), ta = teams.find((t: any) => String(t.team.id) !== hid);
  const stats = STATS.map(([k, label]) => [label, statOf(th, k), statOf(ta, k)])
    .filter((r) => r[1] != null && r[2] != null);
  const lineup = (sideId: string, isHome: boolean) => {
    const r = (s.rosters ?? []).find((x: any) => (String(x.team.id) === sideId) === true) ??
      (s.rosters ?? [])[isHome ? 0 : 1];
    if (!r?.roster?.length) return null;
    // Je Spieler: Position (für das Spielfeld), Platz in der Formation, eigene Ereignisse mit Minute
    const p = (x: any) => {
      const ev: { k: string; m: string }[] = [];
      let subs = 0;
      for (const pl of x.plays ?? []) {
        const m = pl.clock?.displayValue ?? "";
        if (pl.ownGoal && (pl.didScore || pl.scoringPlay)) ev.push({ k: "own", m });
        else if (pl.didScore) ev.push({ k: pl.penaltyKick ? "pen" : "goal", m });
        if (pl.redCard) ev.push({ k: ev.some((e) => e.k === "yellow") ? "yellowred" : "red", m });
        else if (pl.yellowCard) ev.push({ k: "yellow", m });
        if (pl.substitution) {
          // Eingewechselte: erste Wechsel-Aktion = rein, eine weitere = raus
          ev.push({ k: x.subbedIn && subs === 0 ? "in" : "out", m });
          subs++;
        }
      }
      const a = x.athlete ?? {};
      const last = a.lastName || (a.displayName ?? "").split(" ").slice(-1)[0] || "";
      return { n: a.displayName ?? "", nr: x.jersey ?? "", pos: x.position?.abbreviation ?? "",
        id: a.id ? String(a.id) : undefined, ln: last, fp: Number(x.formationPlace ?? 0) || 0, ev };
    };
    return { form: r.formation ?? "", xi: r.roster.filter((x: any) => x.starter).map(p),
      bench: r.roster.filter((x: any) => !x.starter).map(p) };
  };
  return {
    at: new Date().toISOString(), date: comp.date, state: st?.type?.state ?? "pre", detail: fbDetail(st),
    h: side(home), a: side(away), events, stats,
    lineups: { h: lineup(hid, true), a: lineup(String(away.team.id), false) },
    venue: s.gameInfo?.venue?.fullName, ref: s.gameInfo?.officials?.[0]?.displayName,
  };
}

// ============================================================
// WAPPEN: je Team-ID die Bild-Adresse
//   GET .../spiel/teams?l=soccer/ger.1   (ESPN)
//   GET .../spiel/teams?l=hw/oberliga    (HockeyWeb; Team-ID = voller Name wie im Spielplan)
// ============================================================
const HW = "https://www.hockeyweb.de/";
const absUrl = (src: string) => src.startsWith("http") ? src : src.startsWith("//") ? "https:" + src : HW + src.replace(/^\//, "");
function unhtml(s: string) {
  return s.replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&#0?39;|&apos;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">").trim();
}
async function getText(url: string) {
  const r = await fetch(url, { headers: UA });
  if (!r.ok) throw new Error("HTTP " + r.status + " " + url);
  return await r.text();
}

async function hwLogos(path: string): Promise<Record<string, string>> {
  const html: string = (await cached("hwplan:" + path, 6 * 3600_000, () => getText(HW + path + "/spielplan"))) ?? "";
  const out: Record<string, string> = {};
  const starts = [...html.matchAll(/<div class="gamePlanGame/g)].map((m) => m.index!);
  starts.forEach((st, i) => {
    const block = html.slice(st, i + 1 < starts.length ? starts[i + 1] : st + 6000);
    const names = [...block.matchAll(/class="text-wrap[^"]*\blg:block hidden">([^<]*)</g)].map((x) => unhtml(x[1]));
    const imgs = [...block.matchAll(/<img[^>]+src="([^"]+)"/g)].map((x) => absUrl(unhtml(x[1])))
      .filter((u) => !/sprite|icon|flag|placeholder/i.test(u));
    if (names.length >= 2 && imgs.length >= 2) { out[names[0]] ??= imgs[0]; out[names[1]] ??= imgs[1]; }
  });
  // Prüfung für die Planung (Selber Wölfe): was HockeyWeb zur Liga noch liefert – steht in den Funktions-Logs
  if (!cache.has("hwdiag:" + path)) {
    cache.set("hwdiag:" + path, { at: Date.now(), val: true });
    const sample = [...html.matchAll(/<img[^>]+src="([^"]+)"/g)].slice(0, 6).map((x) => x[1]);
    const links = [...new Set([...html.matchAll(/href="(\/[^"#?]*(?:tabelle|statistik|scorer|torjaeger|kader)[^"#?]*)"/gi)].map((x) => x[1]))].slice(0, 12);
    const tries: string[] = [];
    for (const sub of ["tabelle", "tabellen", "statistik"]) {
      try { const r = await fetch(HW + path + "/" + sub, { headers: UA }); tries.push(sub + "=" + r.status + "/" + (await r.text()).length); }
      catch (e) { tries.push(sub + "=" + String(e)); }
    }
    console.log("HWDIAG", JSON.stringify({ path, logos: Object.keys(out).length, sample, links, tries }));
  }
  return out;
}

async function teamLogos(l: string): Promise<{ l: string; logos: Record<string, string> }> {
  if (l.startsWith("hw/")) return { l, logos: await hwLogos(l.slice(3)) };
  if (!/^[a-z]+\/[a-z0-9_.]+$/.test(l) || l.startsWith("tennis/")) return { l, logos: {} };
  const j: any = await cached("teams:" + l, 24 * 3600_000, () => getJson(ESPN + l + "/teams?limit=400"));
  const out: Record<string, string> = {};
  for (const t of j?.sports?.[0]?.leagues?.[0]?.teams ?? []) {
    const team = t.team ?? t;
    const href = team.logos?.[0]?.href;
    if (team.id && href) out[String(team.id)] = href;
  }
  return { l, logos: out };
}

// ============================================================
// SPIELTAG UND H2H (Etappe 2)
//   GET .../spiel/day?l=<liga>&d=YYYYMMDD&n=<Name>   Spiele eines Tages (ESPN-Mannschaftssport, HockeyWeb)
//   GET .../spiel/h2h?l=<liga>&a=<Team>&b=<Team>      letzte Spiele beider Teams + direkte Duelle
// Gleiches Spiel-Format wie "sport/feed". Nichts selbst berechnet außer Zählen.
// ============================================================
const ESPN_SPORT: Record<string, string> = { soccer: "fb", basketball: "bb", hockey: "ih", football: "af", baseball: "bs" };

/// Ortszeit Berlin → UTC (Sommerzeit: letzter Sonntag im März bis letzter Sonntag im Oktober)
function berlin(y: number, m: number, d: number, hh: number, mm: number): string {
  const lastSunday = (month: number) => { const t = new Date(Date.UTC(y, month + 1, 0)); t.setUTCDate(t.getUTCDate() - t.getUTCDay()); return t; };
  const local = Date.UTC(y, m - 1, d, hh, mm);
  const start = lastSunday(2).getTime() + 3600_000, end = lastSunday(9).getTime() + 3600_000;
  const off = local - 2 * 3600_000 >= start && local - 2 * 3600_000 < end ? 2 : 1;
  return new Date(local - off * 3600_000).toISOString();
}
type HwGame = { gid: string; lg: string; date: string; home: string; away: string; hs?: string; as?: string; live: boolean; detail: string; homeShort: string; awayShort: string };
function parseHw(html: string): HwGame[] {
  const out: HwGame[] = [];
  const tokens = [...html.matchAll(/<h2[^>]*>([\s\S]*?)<\/h2>|<div class="gamePlanGame/g)];
  let day: [number, number, number] | null = null;
  for (let i = 0; i < tokens.length; i++) {
    const t = tokens[i];
    if (t[1] !== undefined) {
      const m = /(\d{2})\.(\d{2})\.(\d{4})/.exec(t[1]);
      day = m ? [+m[3], +m[2], +m[1]] : null;
      continue;
    }
    const block = html.slice(t.index!, i + 1 < tokens.length ? tokens[i + 1].index! : t.index! + 6000);
    const h = /href="\/([^"]+?)\/spiele\/[^"]*?-(\d{8})-(\d+)"/.exec(block);
    if (!h) continue;
    const names = [...block.matchAll(/class="text-wrap[^"]*\blg:block hidden">([^<]*)</g)].map((x) => unhtml(x[1]));
    const shorts = [...block.matchAll(/class="text-wrap[^"]*\bblock lg:hidden">([^<]*)</g)].map((x) => unhtml(x[1]));
    if (names.length < 2) continue;
    const sc = /min-w-\[54px\][^>]*>\s*<span[^>]*>([\d-]+)<\/span>\s*<span[^>]*>:<\/span>\s*<span[^>]*>([\d-]+)<\/span>/.exec(block);
    const tm = /<time datetime="([^"]+)"/.exec(block);
    let date = tm?.[1];
    if (!date) {
      const hm = /(\d{1,2}):(\d{2})\s*</.exec(block);
      const ds = h[2];
      const [y, mo, d] = day ?? [+ds.slice(0, 4), +ds.slice(4, 6), +ds.slice(6, 8)];
      date = berlin(y, mo, d, hm ? +hm[1] : 19, hm ? +hm[2] : 30);
    }
    const live = /bg-surface-error/.test(block);
    const liveBits = [...block.matchAll(/text-text-error">([^<]*)</g)].map((x) => x[1].replace(/,\s*$/, "").trim()).filter(Boolean);
    const per = liveBits.find((b) => /^D\d|^OT|^PS|^P$/.test(b)) ?? "";
    const min = liveBits.find((b) => /'/.test(b)) ?? "";
    const perDe = per.replace(/^D(\d)/, "$1. Drittel").replace(/^OT/, "Verl.").replace(/^PS/, "Penaltys");
    out.push({
      gid: h[3], lg: h[1], date, home: names[0], away: names[1], homeShort: shorts[0] ?? names[0], awayShort: shorts[1] ?? names[1],
      hs: sc && sc[1] !== "-" ? sc[1] : undefined, as: sc && sc[2] !== "-" ? sc[2] : undefined, live,
      detail: live ? [perDe, min].filter(Boolean).join(" ") : "",
    });
  }
  return out;
}

/// Alle Spiele einer HockeyWeb-Liga (Spielplan + Ergebnisse der Saison)
async function hwGames(path: string): Promise<HwGame[]> {
  const [plan, res] = await Promise.all([
    cached("hwplan:" + path, 10 * 60_000, () => getText(HW + path + "/spielplan")),
    cached("hwres:" + path, 60_000, () => getText(HW + path + "/ergebnisse")),
  ]);
  const live = await cached("hwlive", 20_000, () => getText(HW + "eishockey-liveticker"));
  const games = new Map<string, HwGame>();
  for (const g of parseHw(plan ?? "")) games.set(g.gid, g);
  for (const g of parseHw(res ?? "")) games.set(g.gid, { ...games.get(g.gid), ...g });
  for (const g of parseHw(live ?? "")) if (g.lg === path && (g.live || games.has(g.gid))) games.set(g.gid, { ...games.get(g.gid), ...g });
  return [...games.values()];
}

type Side = { id?: string; n: string; full?: string; score?: string; win?: boolean };
type DayMatch = { id: string; sport: string; comp: string; date: string; state: string; detail: string; a: Side; b: Side;
  prio: number; lg?: string; eid?: string; venue?: string; L: string };

async function day(l: string, d: string, name: string) {
  if (!/^\d{8}$/.test(d)) throw new Error("Datum");
  const past = d < ymd(new Date());
  if (l.startsWith("hw/")) {
    const path = l.slice(3);
    const out: DayMatch[] = [];
    for (const g of await hwGames(path)) {
      const local = new Date(Date.parse(g.date) + 3600_000).toISOString().slice(0, 10).replace(/-/g, "");
      if (local !== d) continue;
      const done = g.hs !== undefined && !g.live;
      const state = g.live ? "in" : done ? "post" : Date.parse(g.date) < Date.now() ? "post" : "pre";
      const hs = Number(g.hs), as = Number(g.as);
      out.push({ id: "hw" + g.gid, sport: "ih", comp: name || path, date: g.date, state, detail: state === "post" ? "Ende" : g.detail,
        prio: 0, lg: l, L: l,
        a: { id: g.home, n: g.homeShort, full: g.home, score: state === "pre" ? undefined : g.hs, win: done && hs > as },
        b: { id: g.away, n: g.awayShort, full: g.away, score: state === "pre" ? undefined : g.as, win: done && as > hs } });
    }
    return { at: new Date().toISOString(), matches: out };
  }
  const kind = l.split("/")[0], sport = ESPN_SPORT[kind];
  if (!sport || !/^[a-z]+\/[a-z0-9_.]+$/.test(l)) return { at: new Date().toISOString(), matches: [] };
  const ttl = past ? 24 * 3600_000 : d === ymd(new Date()) ? 45_000 : 30 * 60_000;
  const j: any = await cached("day:" + l + ":" + d, ttl, () => getJson(ESPN + l + "/scoreboard?limit=100&dates=" + d));
  const out: DayMatch[] = [];
  for (const ev of j?.events ?? []) {
    const c = ev.competitions?.[0];
    if (!c) continue;
    const home = c.competitors.find((x: any) => x.homeAway === "home") ?? c.competitors[0];
    const away = c.competitors.find((x: any) => x.homeAway === "away") ?? c.competitors[1];
    if (!home?.team || !away?.team) continue;
    const st = c.status ?? ev.status;
    const state = st?.type?.state ?? "pre";
    const side = (t: any): Side => ({ id: String(t.team.id), n: sport === "fb" ? de(t.team.displayName) : (t.team.shortDisplayName || t.team.displayName),
      full: t.team.displayName, win: t.winner === true, score: state === "pre" ? undefined : String(t.score ?? "") });
    const detail = sport === "fb" ? fbDetail(st)
      : state === "in" ? (st?.type?.shortDetail ?? "live")
      : state === "post" ? (/OT|SO/.test(st?.type?.shortDetail ?? "") ? "n. V." : "Ende") : "";
    out.push({ id: "s" + ev.id, sport, comp: name || l, date: ev.date, state, detail, prio: 0,
      lg: sport === "fb" ? l.split("/")[1] : l, eid: String(ev.id), venue: c.venue?.fullName, a: side(home), b: side(away), L: l });
  }
  return { at: new Date().toISOString(), matches: out };
}

/// Höchstens n Abrufe gleichzeitig – ESPN sperrt sonst mit HTTP 403 (29.11.: ~200 parallele Abrufe bei „Alle Sportarten“)
async function pool<T>(items: string[], n: number, f: (x: string) => Promise<T>): Promise<T[]> {
  const out: T[] = new Array(items.length);
  let i = 0;
  await Promise.all(Array.from({ length: Math.min(n, items.length) }, async () => {
    while (i < items.length) { const k = i++; out[k] = await f(items[k]); }
  }));
  return out;
}

/// Spiele eines Tages in mehreren Wettbewerben. US-Sport zusätzlich mit dem Vortag (ESPN zählt nach US-Zeit,
/// Spiele nach Mitternacht deutscher Zeit stehen dort am Vortag) – die App filtert nach deutschem Datum.
async function days(ls: string[], d: string) {
  const prev = ymd(new Date(Date.UTC(+d.slice(0, 4), +d.slice(4, 6) - 1, +d.slice(6, 8)) - 24 * 3600_000));
  const jobs = ls.slice(0, 40).flatMap((l) => l.startsWith("soccer/") || l.startsWith("hw/") ? [l + "|" + d] : [l + "|" + d, l + "|" + prev]);
  const lists = await pool(jobs, 4, (job) => {
    const [l, day1] = job.split("|");
    return day(l, day1, "").then((r) => r.matches).catch(() => [] as DayMatch[]);
  });
  const seen = new Set<string>();
  return { at: new Date().toISOString(), matches: lists.flat().filter((m) => !seen.has(m.id) && seen.add(m.id)) };
}

type H2HGame = { id?: string; date: string; h: Side; a: Side; comp?: string };

/// Gespielte Spiele eines ESPN-Teams in diesem Wettbewerb (Saison leer = laufende)
async function espnSchedule(l: string, team: string, season?: number): Promise<H2HGame[]> {
  const q = season ? "?season=" + season : "";
  const j: any = await cached("sched:" + l + ":" + team + q, season ? 24 * 3600_000 : 30 * 60_000,
    () => getJson(ESPN + l + "/teams/" + team + "/schedule" + q));
  const sport = ESPN_SPORT[l.split("/")[0]];
  return (j?.events ?? []).filter((e: any) => e.competitions?.[0]?.status?.type?.completed).map((e: any) => {
    const cs = e.competitions[0].competitors ?? [];
    const home = cs.find((c: any) => c.homeAway === "home") ?? cs[0], away = cs.find((c: any) => c.homeAway === "away") ?? cs[1];
    const side = (c: any): Side => ({ id: String(c?.team?.id ?? c?.id ?? ""),
      n: sport === "fb" ? de(c?.team?.displayName ?? "") : (c?.team?.shortDisplayName || c?.team?.displayName || ""),
      score: String(c?.score?.displayValue ?? c?.score?.value ?? c?.score ?? ""), win: c?.winner === true });
    return { id: "s" + e.id, date: e.date, h: side(home), a: side(away) };
  });
}

async function h2h(l: string, a: string, b: string) {
  let games: H2HGame[] = [];
  let older: H2HGame[] = [];
  if (l.startsWith("hw/")) {
    games = (await hwGames(l.slice(3))).filter((g) => g.hs !== undefined && !g.live).map((g) => {
      const hs = Number(g.hs), as = Number(g.as);
      return { id: "hw" + g.gid, date: g.date, h: { id: g.home, n: g.homeShort, score: g.hs, win: hs > as },
        a: { id: g.away, n: g.awayShort, score: g.as, win: as > hs } };
    });
  } else if (/^[a-z]+\/[a-z0-9_.]+$/.test(l) && ESPN_SPORT[l.split("/")[0]]) {
    const [ga, gb] = await Promise.all([espnSchedule(l, a), espnSchedule(l, b)]);
    const seen = new Set<string>();
    games = [...ga, ...gb].filter((g) => !seen.has(g.id!) && seen.add(g.id!));
    // Direkte Duelle auch aus den 2 vorigen Saisons
    const year = new Date().getUTCFullYear();
    const prev = await Promise.all([year - 1, year - 2].map((y) => espnSchedule(l, a, y).catch(() => [] as H2HGame[])));
    older = prev.flat();
  } else {
    return { lastA: [], lastB: [], duels: [] };
  }
  const newest = (x: H2HGame, y: H2HGame) => Date.parse(y.date) - Date.parse(x.date);
  const has = (g: H2HGame, t: string) => g.h.id === t || g.a.id === t;
  const all = [...games].sort(newest);
  const seen = new Set<string>();
  const duels = [...games, ...older].filter((g) => has(g, a) && has(g, b)).sort(newest)
    .filter((g) => !seen.has(g.id ?? g.date) && seen.add(g.id ?? g.date)).slice(0, 10);
  return { lastA: all.filter((g) => has(g, a)).slice(0, 10), lastB: all.filter((g) => has(g, b)).slice(0, 10), duels };
}

// ============================================================
// TEAM- UND WETTBEWERBSSEITEN (Etappe 3)
//   GET .../spiel/team?l=<wettbewerbe>&t=<team>   ganze Saison (Ergebnisse + Spielplan) und Kader
//   GET .../spiel/cal?l=<wettbewerb>               Spieltermine der Saison (YYYYMMDD)
// ============================================================

/// Wettbewerbe außerhalb des Katalogs (Sammel-Spielplan „soccer/all“): deutscher Name
const COMP_DE: Record<string, string> = {
  "club.friendly": "Testspiel", "fifa.friendly": "Länderspiel", "ger.super_cup": "Supercup",
  "ger.dfb_pokal": "DFB-Pokal", "uefa.super_cup": "UEFA Super Cup", "fifa.cwc": "Klub-WM",
};

/// Ein ESPN-Ereignis (Scoreboard oder Teamspielplan) im Spiel-Format der App.
/// l = „soccer/all“: Wettbewerb aus dem Ereignis selbst (Liga, Pokal, Europapokal, Testspiel …)
function evMatch(ev: any, l: string): DayMatch | null {
  if (l.endsWith("/all")) {
    const slug = ev.league?.slug ?? ev.competitions?.[0]?.league?.slug;
    if (!slug) return null;
    const m = evMatch(ev, l.slice(0, -3) + slug);
    if (m) m.comp = COMP_DE[slug] ?? ev.league?.shortName ?? ev.league?.name ?? m.comp;
    return m;
  }
  const sport = ESPN_SPORT[l.split("/")[0]];
  const c = ev.competitions?.[0];
  if (!c || !sport) return null;
  const cs = c.competitors ?? [];
  const home = cs.find((x: any) => x.homeAway === "home") ?? cs[0];
  const away = cs.find((x: any) => x.homeAway === "away") ?? cs[1];
  if (!home?.team || !away?.team) return null;
  const st = c.status ?? ev.status;
  const state = st?.type?.state ?? "pre";
  const score = (t: any) => {
    const v = t.score;
    return v == null ? "" : typeof v === "object" ? String(v.displayValue ?? v.value ?? "") : String(v);
  };
  const side = (t: any): Side => ({ id: String(t.team.id), n: sport === "fb" ? de(t.team.displayName) : (t.team.shortDisplayName || t.team.displayName),
    full: t.team.displayName, win: t.winner === true, score: state === "pre" ? undefined : score(t) });
  const detail = sport === "fb" ? fbDetail(st)
    : state === "in" ? (st?.type?.shortDetail ?? "live")
    : state === "post" ? (/OT|SO/.test(st?.type?.shortDetail ?? "") ? "n. V." : "Ende") : "";
  return { id: "s" + ev.id, sport, comp: l, date: ev.date ?? c.date, state, detail, prio: 0,
    lg: sport === "fb" ? l.split("/")[1] : l, eid: String(ev.id), venue: c.venue?.fullName, a: side(home), b: side(away), L: l };
}

function hwMatch(g: HwGame, l: string): DayMatch {
  const done = g.hs !== undefined && !g.live;
  const state = g.live ? "in" : done ? "post" : Date.parse(g.date) < Date.now() ? "post" : "pre";
  const hs = Number(g.hs), as = Number(g.as);
  return { id: "hw" + g.gid, sport: "ih", comp: l, date: g.date, state, detail: state === "post" ? "Ende" : g.detail, prio: 0, lg: l, L: l,
    a: { id: g.home, n: g.homeShort, full: g.home, score: state === "pre" ? undefined : g.hs, win: done && hs > as },
    b: { id: g.away, n: g.awayShort, full: g.away, score: state === "pre" ? undefined : g.as, win: done && as > hs } };
}

type Player = { id: string; n: string; nr?: string; pos?: string; g: string; age?: number; c?: string };
const FB_GROUP: Record<string, string> = { G: "Tor", D: "Abwehr", M: "Mittelfeld", F: "Angriff" };
const IH_GROUP: Record<string, string> = { G: "Torhüter", D: "Verteidigung" };

async function team(ls: string[], t: string) {
  if (!t || t.length > 80) throw new Error("Team");
  const espnLs = ls.filter((l) => /^[a-z]+\/[a-z0-9_.]+$/.test(l) && ESPN_SPORT[l.split("/")[0]]).slice(0, 6);
  const hwLs = ls.filter((l) => /^hw\/[a-z0-9-]+$/.test(l)).slice(0, 3);
  const out: DayMatch[] = [];
  const info: { n?: string; logo?: string } = {};
  for (const l of hwLs) {
    for (const g of await hwGames(l.slice(3)).catch(() => [] as HwGame[])) if (g.home === t || g.away === t) out.push(hwMatch(g, l));
  }
  if (espnLs.length && !/^\d+$/.test(t)) throw new Error("Team");
  // Ergebnisse (gleicher Speicher wie H2H/Form) und kommende Spiele je Wettbewerb, höchstens 2 Abrufe gleichzeitig
  const jobs = espnLs.flatMap((l) => [l + "|r", l + "|f"]);
  const pages = await pool(jobs, 2, async (job) => {
    const [l, k] = job.split("|");
    const j: any = k === "r"
      ? await cached("sched:" + l + ":" + t, 30 * 60_000, () => getJson(ESPN + l + "/teams/" + t + "/schedule"))
      : await cached("fix:" + l + ":" + t, 30 * 60_000, () => getJson(ESPN + l + "/teams/" + t + "/schedule?fixture=true"));
    return { l, j };
  });
  for (const { l, j } of pages) {
    if (j?.team && !info.n) { info.n = j.team.displayName; info.logo = j.team.logo ?? j.team.logos?.[0]?.href; }
    for (const ev of j?.events ?? []) { const m = evMatch(ev, l); if (m) out.push(m); }
  }
  const seen = new Set<string>();
  const matches = out.filter((m) => !seen.has(m.id) && seen.add(m.id)).sort((x, y) => Date.parse(x.date) - Date.parse(y.date));

  // Kader aus dem ersten ESPN-Wettbewerb (bei US-Sport nach Position gruppiert geliefert)
  let squad: Player[] = [];
  if (espnLs.length) {
    let l = espnLs[0];
    if (l.endsWith("/all")) {
      const count = new Map<string, number>();
      for (const m of matches) if (m.L && !m.L.endsWith("friendly")) count.set(m.L, (count.get(m.L) ?? 0) + 1);
      l = [...count.entries()].sort((a, b) => b[1] - a[1])[0]?.[0] ?? l;
    }
    const sport = ESPN_SPORT[l.split("/")[0]];
    const j: any = await cached("roster:" + l + ":" + t, 24 * 3600_000, () => getJson(ESPN + l + "/teams/" + t + "/roster"));
    const flat: any[] = (j?.athletes ?? []).flatMap((a: any) => Array.isArray(a.items) ? a.items : [a]);
    squad = flat.filter((a) => a?.displayName).map((a) => {
      const ab: string = a.position?.abbreviation ?? "";
      const g = sport === "fb" ? (FB_GROUP[ab[0]] ?? "Weitere")
        : sport === "ih" ? (IH_GROUP[ab] ?? "Sturm")
        : (a.position?.displayName ?? a.position?.name ?? "Weitere");
      const c = a.citizenship ?? a.flag?.alt;
      return { id: String(a.id ?? a.displayName), n: a.displayName, nr: a.jersey ?? undefined, pos: ab || undefined, g,
        age: typeof a.age === "number" ? a.age : undefined, c: c ? de(String(c)) : undefined };
    });
  }
  return { at: new Date().toISOString(), team: info, matches, squad };
}

async function cal(l: string) {
  if (/^hw\/[a-z0-9-]+$/.test(l)) {
    const days = new Set<string>();
    for (const g of await hwGames(l.slice(3))) days.add(new Date(Date.parse(g.date) + 3600_000).toISOString().slice(0, 10).replace(/-/g, ""));
    return { l, days: [...days].sort() };
  }
  if (!/^[a-z]+\/[a-z0-9_.]+$/.test(l) || !ESPN_SPORT[l.split("/")[0]]) return { l, days: [] };
  const j: any = await cached("cal:" + l, 6 * 3600_000, () => getJson(ESPN + l + "/scoreboard?limit=1"));
  const raw: any[] = j?.leagues?.[0]?.calendar ?? [];
  const days = new Set<string>();
  for (const e of raw) {
    if (typeof e === "string") { days.add(e.slice(0, 10).replace(/-/g, "")); continue; }
    // US-Ligen: Wochen mit Start und Ende → jeden Tag der Woche
    for (const w of e?.entries ?? []) {
      const a = Date.parse(w.startDate), b = Date.parse(w.endDate);
      if (!(a && b) || b - a > 10 * 24 * 3600_000) continue;
      for (let t = a; t <= b; t += 24 * 3600_000) days.add(new Date(t).toISOString().slice(0, 10).replace(/-/g, ""));
    }
  }
  return { l, days: [...days].sort() };
}

/// Nächstes Spiel je Team (vorne auf der Sport-Kachel, wie die nächste Folge bei Filme & Serien).
///   GET .../spiel/next?t=<team>@<wettbewerb>,<wettbewerb>&t=…   höchstens 8 Teams, je 4 Wettbewerbe
/// Quelle: Spielplan der kommenden Spiele (30 min gespeichert, derselbe wie auf der Teamseite), HockeyWeb-Saison.
async function next(items: string[]) {
  const list = items.slice(0, 8).map((s) => {
    const i = s.lastIndexOf("@");
    return { t: i > 0 ? s.slice(0, i) : "", ls: i > 0 ? s.slice(i + 1).split(",").filter(Boolean).slice(0, 4) : [] };
  }).filter((x) => x.t && x.t.length <= 80 && x.ls.length);
  const jobs = list.flatMap((x) => x.ls.map((l) => x.t + "\u0001" + l));
  const found = await pool(jobs, 2, async (job) => {
    const [t, l] = job.split("\u0001");
    if (/^hw\/[a-z0-9-]+$/.test(l)) {
      return (await hwGames(l.slice(3)).catch(() => [] as HwGame[])).filter((g) => g.home === t || g.away === t).map((g) => ({ t, m: hwMatch(g, l) }));
    }
    if (!/^\d+$/.test(t) || !/^[a-z]+\/[a-z0-9_.]+$/.test(l) || !ESPN_SPORT[l.split("/")[0]]) return [];
    const j: any = await cached("fix:" + l + ":" + t, 30 * 60_000, () => getJson(ESPN + l + "/teams/" + t + "/schedule?fixture=true"));
    return (j?.events ?? []).map((ev: any) => evMatch(ev, l)).filter((m: DayMatch | null): m is DayMatch => m !== null).map((m: DayMatch) => ({ t, m }));
  });
  const all = found.flat();
  const out: { t: string; m: DayMatch }[] = [];
  for (const x of list) {
    const cands = all.filter((r) => r.t === x.t && r.m.state !== "post" && Date.parse(r.m.date) > Date.now() - 4 * 3600_000)
      .map((r) => r.m).sort((a, b) => Date.parse(a.date) - Date.parse(b.date));
    if (cands[0]) out.push({ t: x.t, m: cands[0] });
  }
  return { at: new Date().toISOString(), next: out };
}

// ============================================================
// FAVORITEN (wie Flashscore: nur Teilnehmer, Wettbewerbe automatisch)
//   GET .../spiel/favs?p=<sport>|<art>|<id>|<hinweis-ligen>&p=…
//   → { matches: Spiele gestern bis +8 Tage, teams: [{ k, last, next }] }
// Fußball: Sammel-Spielplan aller Wettbewerbe. US-Sport: Liga des Teams. HockeyWeb: Ligen aus dem Hinweis.
// Design: docs/specs/2026-11-29-sport-favoriten-design.md
// ============================================================
async function favs(items: string[]) {
  const parts = items.slice(0, 30).map((s) => {
    const [sport, kind, id, hint] = s.split("|");
    return { k: s, sport: sport ?? "", kind: kind ?? "", id: id ?? "", ls: (hint ?? "").split(",").filter(Boolean).slice(0, 6) };
  }).filter((p) => p.id && p.id.length <= 80);
  const jobs: string[] = [];
  for (const p of parts) {
    if (p.sport === "fb") { if (/^\d+$/.test(p.id)) jobs.push(p.k + "\u0001soccer/all"); continue; }
    for (const l of p.ls) {
      if (/^hw\/[a-z0-9-]+$/.test(l) || (/^\d+$/.test(p.id) && /^[a-z]+\/[a-z0-9_.]+$/.test(l) && ESPN_SPORT[l.split("/")[0]])) jobs.push(p.k + "\u0001" + l);
    }
  }
  const found = await pool(jobs, 2, async (job) => {
    const [k, l] = job.split("\u0001");
    const id = parts.find((p) => p.k === k)!.id;
    if (l.startsWith("hw/")) {
      return (await hwGames(l.slice(3)).catch(() => [] as HwGame[])).filter((g) => g.home === id || g.away === id).map((g) => ({ k, m: hwMatch(g, l) }));
    }
    const [r, f]: any[] = await Promise.all([
      cached("sched:" + l + ":" + id, 30 * 60_000, () => getJson(ESPN + l + "/teams/" + id + "/schedule")),
      cached("fix:" + l + ":" + id, 30 * 60_000, () => getJson(ESPN + l + "/teams/" + id + "/schedule?fixture=true")),
    ]);
    const out: { k: string; m: DayMatch }[] = [];
    for (const ev of [...(r?.events ?? []), ...(f?.events ?? [])]) { const m = evMatch(ev, l); if (m) out.push({ k, m }); }
    return out;
  });
  const all = found.flat();
  // Spiele rund um jetzt: frischer Stand aus dem Tages-Scoreboard (45 s gespeichert, wie Alle Spiele)
  const now = Date.now();
  const hot = [...new Set(all.filter((x) => !x.m.L.startsWith("hw/") && Math.abs(Date.parse(x.m.date) - now) < 4 * 3600_000)
    .map((x) => x.m.L + "|" + ymd(new Date(x.m.date))))];
  const fresh = new Map<string, DayMatch>();
  for (const job of hot.slice(0, 8)) {
    const [l, d] = job.split("|");
    for (const m of (await day(l, d, "").catch(() => ({ matches: [] as DayMatch[] }))).matches) fresh.set(m.id, m);
  }
  const upd = (m: DayMatch) => { const f = fresh.get(m.id); return f ? { ...f, comp: m.comp } : m; };

  const from = now - 36 * 3600_000, to = now + 8 * 24 * 3600_000;
  const seen = new Set<string>();
  const matches = all.map((x) => upd(x.m)).filter((m) => { const t = Date.parse(m.date); return t >= from && t <= to; })
    .filter((m) => !seen.has(m.id) && seen.add(m.id)).sort((a, b) => Date.parse(a.date) - Date.parse(b.date));
  const teams = parts.map((p) => {
    const mine = all.filter((x) => x.k === p.k).map((x) => upd(x.m));
    const past = mine.filter((m) => m.state === "post").sort((a, b) => Date.parse(b.date) - Date.parse(a.date));
    const coming = mine.filter((m) => m.state !== "post").sort((a, b) => Date.parse(a.date) - Date.parse(b.date));
    return { k: p.k, last: past[0], next: coming[0] };
  });
  return { at: new Date().toISOString(), matches, teams };
}

/// HockeyWeb-Tabelle (z. B. Oberliga Süd mit den Selber Wölfen). Jede Zeile: <th> mit Platz, Logo, Name
/// (lang + kurz) und Zonen-Markierung, dann 9 Zahlen: Pkt, Sp, S, SnV, NnV, N, Tore+, Tore−, Diff.
const HW_ZONE: Record<string, { c: string; t: string }> = {
  positive1: { c: "#34C759", t: "Playoffs" }, positive2: { c: "#0A84FF", t: "Pre-Playoffs" },
  negative1: { c: "#FF9500", t: "Playdowns" }, negative2: { c: "#FF3B30", t: "Abstieg" },
};
const plain = (h: string) => unhtml(h.replace(/<[^>]+>/g, " ").replace(/\s+/g, " "));

async function hwTable(l: string) {
  const path = l.slice(3);
  if (!/^[a-z0-9-]+$/.test(path)) throw new Error("Liga unbekannt");
  const games = await hwGames(path).catch(() => [] as HwGame[]);
  const live = games.some((g) => g.live);
  const raw: string = (await cached("hwtab:" + path + (live ? ":live" : ""), live ? 60_000 : 10 * 60_000,
    () => getText(HW + path + "/tabelle"))) ?? "";
  const html = raw.replace(/<script[\s\S]*?<\/script>/g, "").replace(/<svg[\s\S]*?<\/svg>/g, "");

  // Legende der Farbmarken, falls die Seite eine hat (sonst die Standard-Bezeichnungen oben)
  const legend: Record<string, string> = {};
  for (const m of html.matchAll(/<(\w+)[^>]*class="[^"]*marker-((?:positive|negative)\d)[^"]*"[^>]*>/g)) {
    if (m[1] === "th") continue;
    const next = /^(?:\s*<[^>]+>)*\s*([^<]{3,80})/.exec(html.slice(m.index! + m[0].length, m.index! + m[0].length + 600));
    const txt = next ? unhtml(next[1].replace(/\s+/g, " ")) : "";
    if (/[a-zäöü]{3}/i.test(txt) && txt.length <= 60) legend[m[2]] ??= txt;
  }

  const zones: { c: string; t: string }[] = [];
  const zoneIdx = (k?: string) => {
    if (!k || !HW_ZONE[k]) return undefined;
    const t = legend[k] ?? HW_ZONE[k].t;
    let i = zones.findIndex((z) => z.t === t);
    if (i < 0) { zones.push({ c: HW_ZONE[k].c, t }); i = zones.length - 1; }
    return i;
  };

  const starts = [...html.matchAll(/<table\b/g)].map((m) => m.index!);
  const heads: string[] = [];
  let prevEnd = 0;
  const groups = starts.map((st) => {
    const end = html.indexOf("</table>", st);
    const chunk = html.slice(st, end < 0 ? undefined : end);
    const before = html.slice(prevEnd, st);
    prevEnd = end < 0 ? st : end;
    const hs = [...before.matchAll(/<(h[1-4]|caption)[^>]*>([\s\S]*?)<\/\1>/g)].map((x) => plain(x[2])).filter(Boolean);
    const cap = /<caption[^>]*>([\s\S]*?)<\/caption>/.exec(chunk)?.[1];
    const head = cap ? plain(cap) : hs[hs.length - 1] ?? "";
    heads.push(head);
    const rows = [...chunk.matchAll(/<tr[^>]*>\s*<th([^>]*)>([\s\S]*?)<\/th>([\s\S]*?)<\/tr>/g)].map((r) => {
      const names = [...r[2].matchAll(/data-team-name[^>]*>([^<]*)</g)].map((x) => unhtml(x[1]));
      const nums = [...r[3].matchAll(/<td[^>]*data-sort="(-?\d+)"/g)].map((x) => Number(x[1]));
      const rank = Number(/data-sort="(\d+)"/.exec(r[1])?.[1] ?? 0);
      if (!names.length || nums.length < 9) return null;
      const [pk, sp, s, ow, ol, nl, tf, tg, td] = nums;
      return { id: names[0], n: names[0], k: names[1] ?? names[0], p: rank, sp, s, u: 0, ow, ol, nl, tf, tg, td, pk,
        z: zoneIdx(/marker-((?:positive|negative)\d)/.exec(r[1])?.[1]) };
    }).filter((r): r is NonNullable<typeof r> => r !== null);
    rows.forEach((r, i) => { if (!r.p) r.p = i + 1; });
    return { n: head || undefined, rows };
  }).filter((g) => g.rows.length > 1);
  if (groups.length === 1) groups[0].n = undefined;

  // Form: letzte fünf Spiele je Team aus Spielplan und Ergebnissen
  const done = games.filter((g) => g.hs !== undefined && !g.live).sort((x, y) => Date.parse(y.date) - Date.parse(x.date));
  const form: Record<string, string[]> = {};
  for (const r of groups.flatMap((g) => g.rows)) {
    const f = done.filter((g) => g.home === r.id || g.away === r.id).slice(0, 5).map((g) => {
      const me = Number(g.home === r.id ? g.hs : g.as), them = Number(g.home === r.id ? g.as : g.hs);
      return me > them ? "S" : me < them ? "N" : "U";
    });
    if (f.length) form[r.id] = f;
  }

  if (!cache.has("hwtabdiag2:" + path)) {
    cache.set("hwtabdiag2:" + path, { at: Date.now(), val: true });
    const known = new Set(games.flatMap((g) => [g.home, g.away]));
    console.log("HWTAB2", JSON.stringify({ path, len: html.length, tables: starts.length, heads,
      rows: groups.map((g) => g.rows.length), legend, zones,
      unmatched: groups.flatMap((g) => g.rows.map((r) => r.id)).filter((n) => !known.has(n)) }));
  }
  return { l, at: new Date().toISOString(), live, groups, zones, form };
}

// ============================================================
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  const url = new URL(req.url);
  const what = url.pathname.split("/").filter(Boolean).pop() ?? "";
  if (!["match", "table", "teams", "day", "days", "h2h", "team", "cal", "next", "favs"].includes(what)) return new Response("Unbekannte Abfrage", { status: 404, headers: cors });
  if (!(await keyOk(req.headers.get("x-kueche-key"))) && !(await userOk(req.headers.get("authorization")))) {
    return new Response("Kein Zugang", { status: 401, headers: cors });
  }
  const q = url.searchParams;
  let body: unknown;
  try {
    body = what === "match" ? await match(q.get("lg") ?? "", q.get("id") ?? "")
      : what === "teams" ? await teamLogos(q.get("l") ?? "")
      : what === "day" ? await day(q.get("l") ?? "", q.get("d") ?? "", q.get("n") ?? "")
      : what === "days" ? await days((q.get("l") ?? "").split(",").filter(Boolean), q.get("d") ?? "")
      : what === "h2h" ? await h2h(q.get("l") ?? "", q.get("a") ?? "", q.get("b") ?? "")
      : what === "team" ? await team((q.get("l") ?? "").split(",").filter(Boolean), q.get("t") ?? "")
      : what === "cal" ? await cal(q.get("l") ?? "")
      : what === "next" ? await next(q.getAll("t"))
      : what === "favs" ? await favs(q.getAll("p"))
      : (q.get("l") ?? "").startsWith("hw/") ? await hwTable(q.get("l") ?? "")
      : await table(q.get("l") ?? "");
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), { status: 400, headers: { ...cors, "Content-Type": "application/json" } });
  }
  return new Response(JSON.stringify(body), { headers: { ...cors, "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" } });
});
