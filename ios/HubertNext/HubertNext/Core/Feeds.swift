import SwiftUI
import Combine

// ============================================================
// Sport kommt über die Supabase-Funktion "sport", News über "feeds"
// (dieselbe Quelle wie in der Web-Version, angemeldet per Login).
// ============================================================

// MARK: Datum und Zeit

enum Fmt {
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let iso = ISO8601DateFormatter()
    private static let isoShort: DateFormatter = {   // ESPN: "2026-11-20T19:30Z"
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mmXXXXX"; return f
    }()
    private static let de = Locale(identifier: "de_DE")

    static func date(_ s: String?) -> Date? {
        guard let s = s else { return nil }
        return isoFrac.date(from: s) ?? iso.date(from: s) ?? isoShort.date(from: s)
    }

    static func hhmm(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = de; f.dateFormat = "HH:mm"; return f.string(from: d)
    }

    static func dayDiff(_ d: Date) -> Int {
        let c = Calendar.current
        return c.dateComponents([.day], from: c.startOfDay(for: Date()), to: c.startOfDay(for: d)).day ?? 0
    }

    /// "20:30", "morgen 20:30", "gestern", "Di 18:45", "Mo 17.11."
    static func when(_ d: Date) -> String {
        let dd = dayDiff(d)
        if dd == 0 { return hhmm(d) }
        if dd == 1 { return "morgen " + hhmm(d) }
        if dd == -1 { return "gestern" }
        let f = DateFormatter(); f.locale = de; f.dateFormat = dd < 0 ? "EEEEEE d.M." : "EEEEEE HH:mm"
        return f.string(from: d)
    }

    /// "Heute", "Morgen", "Gestern", "Montag, 24.11."
    static func dayLabel(_ d: Date) -> String {
        switch dayDiff(d) {
        case 0: return "Heute"
        case 1: return "Morgen"
        case -1: return "Gestern"
        default:
            let f = DateFormatter(); f.locale = de; f.dateFormat = "EEEE, d.M."; return f.string(from: d)
        }
    }

    /// "vor 5 Min", "vor 2 Std", "Mo 14:20"
    static func ago(_ d: Date) -> String {
        let m = Int(Date().timeIntervalSince(d) / 60)
        if m < 1 { return "gerade eben" }
        if m < 60 { return "vor \(m) Min" }
        if m < 12 * 60 { return "vor \(m / 60) Std" }
        let f = DateFormatter(); f.locale = de; f.dateFormat = "EEEEEE HH:mm"; return f.string(from: d)
    }
}

// MARK: Modelle

struct SportFeed: Decodable { let matches: [Match] }

struct Match: Decodable, Identifiable {
    struct Side: Decodable {
        let n: String
        let id: String?            // Team-/Spieler-ID (für Favoriten)
        let full: String?          // voller Name (Tennis)
        let c: String?
        let score: String?
        let win: Bool?
        let sets: [Double]?
        let tb: [Double?]?
        let r: Int?
        var flag: String { c == "GER" ? " 🇩🇪" : "" }
    }
    /// Formel 1: Platzierung im Rennen
    struct Driver: Decodable, Hashable { let id: String?; let n: String; let pos: Int; let t: String?; let c: String? }
    struct Session: Decodable, Hashable { let n: String; let t: String; var date: Date { Fmt.date(t) ?? .distantPast } }

    let id: String
    let sport: String          // fb Fußball, tn Tennis, bb Basketball, ih Eishockey, af American Football, bs Baseball, f1 Formel 1
    let comp: String
    let round: String?
    let date: String
    let state: String          // pre, in, post
    let detail: String
    let a: Side
    let b: Side
    let prio: Int?
    let lg: String?
    let eid: String?
    let venue: String?
    let note: String?
    let L: String?             // Liga wie im Katalog (z. B. "soccer/ger.1")
    let de: Bool?              // deutscher Verein beteiligt
    let late: Bool?            // Tennis: ab Halbfinale bzw. Finals
    let field: [Driver]?
    let sessions: [Session]?

    var start: Date { Fmt.date(date) ?? .distantPast }
    var isLive: Bool { state == "in" }
    var isRace: Bool { sport == "f1" }
    /// Mannschaftssport mit Spielstand (alles außer Tennis und Formel 1)
    var hasScore: Bool { !["tn", "f1"].contains(sport) }

    /// Live-Anzeige auf Deutsch („1:42 - 4th“ → „1:42 · 4.“, „Halftime“ → „Halbzeit“)
    var detailDE: String {
        var d = detail
        for (en, deu) in [("Halftime", "Halbzeit"), ("End of ", "Ende "), ("1st", "1."), ("2nd", "2."), ("3rd", "3."), ("4th", "4."),
                          ("Top ", "▲ "), ("Bot ", "▼ "), ("Mid ", "Mitte "), (" - ", " · "), ("OT", "Verl."), ("Final", "Ende")] {
            d = d.replacingOccurrences(of: en, with: deu)
        }
        return d
    }
}

struct SportCatalog: Codable, Identifiable, Hashable {
    struct League: Codable, Hashable, Identifiable { let id: String; let name: String; let kind: String? }
    let id: String
    let name: String
    let emoji: String
    let leagues: [League]
}

struct TeamRef: Decodable, Hashable, Identifiable { let id: String; let n: String }

/// Treffer der Sport-Suche: Verein, Nationalteam, Sportler, Fahrer, Liga oder Land
struct SportHit: Decodable, Hashable {
    let kind: String        // team · nat · player · driver · league · country
    let id: String
    let name: String
    let sub: String
    let emoji: String
    let sport: String
    let leagues: [String]
    var uid: String { kind + ":" + sport + ":" + id }
}

struct NewsFeed: Decodable {
    let breaking: [NewsItem]
    let de: [NewsItem]
    let welt: [NewsItem]
    let ki: [NewsItem]

    func list(_ topic: String) -> [NewsItem] { topic == "de" ? de : topic == "welt" ? welt : topic == "ki" ? ki : [] }
}

struct NewsItem: Decodable, Identifiable, Hashable {
    let t: String
    let top: String?
    let d: String
    let u: String
    let s: String?
    let b: Bool?
    let x: String?
    var id: String { u }
    /// Was die Funktion zum Laden des Artikels braucht (Tagesschau: API-Link, heise: Seite)
    var key: String { x ?? u }
    var date: Date { Fmt.date(d) ?? Date() }
}

struct Article: Decodable {
    struct Block: Decodable, Hashable { let k: String; let t: String }
    let t: String?
    let top: String?
    let d: String?
    let img: String?
    let blocks: [Block]
    let src: String?
    let plus: Bool?
}

struct MatchDetail: Decodable {
    struct Side: Decodable { let n: String; let id: String?; let score: String?; let win: Bool?; let ht: String? }
    struct Event: Decodable, Hashable { let min: String; let kind: String; let side: String; let who: String; let extra: String }
    /// Ereignis eines Spielers: goal · pen · own · yellow · yellowred · red · in · out, dazu die Minute („73'“)
    struct PlayerEvent: Decodable, Hashable { let k: String; let m: String }
    struct Player: Decodable, Hashable {
        let n: String; let nr: String; let pos: String
        let id: String?
        let ln: String?            // Nachname fürs Spielfeld
        let fp: Int?               // Platz in der Formation (0 = Bank)
        let ev: [PlayerEvent]?
        var last: String { (ln?.isEmpty == false ? ln : nil) ?? n.split(separator: " ").last.map(String.init) ?? n }
        var events: [PlayerEvent] { ev ?? [] }
        func has(_ k: String) -> Bool { events.contains { $0.k == k } }
        var goals: Int { events.filter { $0.k == "goal" || $0.k == "pen" }.count }
        var subMinute: String? { events.first { $0.k == "in" || $0.k == "out" }?.m }
    }
    struct Lineup: Decodable { let form: String; let xi: [Player]; let bench: [Player] }
    struct Lineups: Decodable { let h: Lineup?; let a: Lineup? }
    let state: String
    let detail: String
    let h: Side
    let a: Side
    let events: [Event]
    let stats: [[String]]
    let lineups: Lineups
    let venue: String?
    let ref: String?
}

/// Letzte Spiele beider Teams und direkte Duelle (Funktion „spiel“, nur gespielte Spiele im selben Wettbewerb)
/// Teamseite: ganze Saison (Ergebnisse und Spielplan aller Wettbewerbe) und Kader (Etappe 3)
struct TeamPage: Decodable {
    struct Info: Decodable { let n: String?; let logo: String? }
    struct Player: Decodable, Identifiable, Hashable {
        let id: String
        let n: String
        let nr: String?
        let pos: String?
        let g: String              // Gruppe: Tor, Abwehr, Mittelfeld, Angriff …
        let age: Int?
        let c: String?             // Nationalität
    }
    let team: Info
    let matches: [Match]
    let squad: [Player]
}

/// Favoriten (wie Flashscore: nur Teilnehmer): Spiele gestern bis +8 Tage, letztes und nächstes Spiel je Teilnehmer
struct FavFeed: Decodable {
    struct Team: Decodable { let k: String; let last: Match?; let next: Match? }
    let matches: [Match]
    let teams: [Team]
}

/// Nächstes Spiel je Team (Sport-Kachel)
struct NextGames: Decodable {
    struct Item: Decodable { let t: String; let m: Match }
    let next: [Item]
}

/// Spieltermine eines Wettbewerbs (YYYYMMDD)
struct LeagueCalendar: Decodable { let l: String; let days: [String] }

struct H2H: Decodable {
    struct Side: Decodable, Hashable { let id: String?; let n: String; let score: String?; let win: Bool? }
    struct Game: Decodable, Hashable {
        let id: String?
        let date: String
        let h: Side      // Heimteam
        let a: Side      // Gastteam
        var key: String { id ?? date }
        var start: Date { Fmt.date(date) ?? .distantPast }
        /// Ergebnis aus Sicht eines Teams: S, U oder N
        func result(for team: String?) -> String {
            let me = h.id == team ? h : a, them = h.id == team ? a : h
            if me.win == true { return "S" }
            if them.win == true { return "N" }
            let x = Int(me.score ?? "") ?? 0, y = Int(them.score ?? "") ?? 0
            return x > y ? "S" : x < y ? "N" : "U"
        }
    }
    let lastA: [Game]
    let lastB: [Game]
    let duels: [Game]
    var isEmpty: Bool { lastA.isEmpty && lastB.isEmpty && duels.isEmpty }
}

/// Tabelle eines Wettbewerbs (Funktion „spiel“): eine oder mehrere Gruppen, Zonen, Form je Team-ID
struct LeagueTable: Decodable {
    struct Row: Decodable, Identifiable, Hashable {
        let id: String
        let n: String              // Name (deutsch, wie im Spielplan)
        let k: String?             // Kürzel
        let p: Int                 // Platz
        let sp: Int; let s: Int; let u: Int; let nl: Int
        let tf: Int; let tg: Int; let td: Int; let pk: Int
        let z: Int?                // Zone (Index in zones)
        let ow: Int?; let ol: Int? // Eishockey: Siege / Niederlagen nach Verlängerung oder Penaltys
    }
    struct Group: Decodable { let n: String?; let rows: [Row] }
    struct Zone: Decodable, Hashable { let c: String; let t: String; var color: Color { Color(hex: c.replacingOccurrences(of: "#", with: "")) } }
    let l: String
    let live: Bool?
    let groups: [Group]
    let zones: [Zone]
    let form: [String: [String]]

    var isEmpty: Bool { groups.isEmpty }
    /// Gruppe, in der dieses Team steht (bei Ligen die eine Tabelle)
    func group(with team: String?) -> Group? {
        guard let t = team else { return groups.first }
        return groups.first { $0.rows.contains { $0.id == t } }
    }
    func row(_ team: String?) -> Row? {
        guard let t = team else { return nil }
        for g in groups { if let r = g.rows.first(where: { $0.id == t }) { return r } }
        return nil
    }
}

// MARK: Laden

final class FeedService: ObservableObject {
    static let shared = FeedService()
    @Published private(set) var news: NewsFeed?
    @Published private(set) var newsAt: Date?

    private func get<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        let data = try await SupabaseClient.shared.raw("GET", "/functions/v1/feeds/" + path, query: query)
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Eigene Funktion „sport“: Ligen, Suche, Spiele (Fußball, Tennis, Eishockey, US-Sport, Formel 1)
    private func sportGet<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        let data = try await SupabaseClient.shared.raw("GET", "/functions/v1/sport/" + path, query: query)
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: Sport, personalisiert

    /// Spiele je Liga-Auswahl (Schlüssel = sortierte Liga-IDs), damit mehrere Sport-Karten sich nicht stören
    @Published private(set) var sportFeeds: [String: SportFeed] = [:]
    private var sportFeedAt: [String: Date] = [:]

    static func key(_ leagues: [String]) -> String { Array(Set(leagues)).sorted().joined(separator: ",") }

    /// Alle 30 s, solange etwas live ist oder gleich beginnt, sonst alle 10 min
    func sportInterval(_ key: String) -> TimeInterval {
        let now = Date()
        let hot = sportFeeds[key]?.matches.contains { $0.isLive || ($0.state == "pre" && $0.start < now.addingTimeInterval(300) && $0.start > now.addingTimeInterval(-3 * 3600)) } ?? false
        return hot ? 30 : 600
    }

    func loadSport(leagues: [String]) async {
        let k = Self.key(leagues)
        guard !k.isEmpty else { return }
        if let t = sportFeedAt[k], Date().timeIntervalSince(t) < sportInterval(k) - 2 { return }
        do {
            sportFeeds[k] = try await sportGet("feed", [URLQueryItem(name: "l", value: k)])
            sportFeedAt[k] = Date()
        } catch { print("Sport:", error) }
    }

    /// Aktueller Stand eines Spiels: aus der zuletzt geladenen Auswahl, die es enthält
    /// (auch Tages-Feeds von „Alle Spiele“ und „Live“ – vorher blieb dort der Stand stehen)
    func current(_ id: String) -> Match? {
        var best: Match?
        var bestAt = Date.distantPast
        for (k, f) in sportFeeds {
            if let m = f.matches.first(where: { $0.id == id }), (sportFeedAt[k] ?? .distantPast) >= bestAt { best = m; bestAt = sportFeedAt[k] ?? .distantPast }
        }
        for (k, list) in dayFeeds {
            if let m = list.first(where: { $0.id == id }), (dayFeedAt[k] ?? .distantPast) >= bestAt { best = m; bestAt = dayFeedAt[k] ?? .distantPast }
        }
        for (k, f) in favFeeds {
            if let m = f.matches.first(where: { $0.id == id }), (favAt[k] ?? .distantPast) >= bestAt { best = m; bestAt = favAt[k] ?? .distantPast }
        }
        for (k, p) in teamPages {
            if let m = p.matches.first(where: { $0.id == id }), (teamAt[k] ?? .distantPast) >= bestAt { best = m; bestAt = teamAt[k] ?? .distantPast }
        }
        return best
    }

    /// Katalog der Sportarten und Ligen (vom Server, damit neue Ligen ohne App-Update dazukommen).
    /// Eigener Schlüssel „v2“: der alte Katalog (aus „feeds“) kannte HockeyWeb noch nicht.
    @Published private(set) var catalog: [SportCatalog] = {
        guard let d = UserDefaults.standard.data(forKey: "sport.catalog.v2"),
              let c = try? JSONDecoder().decode([SportCatalog].self, from: d) else { return [] }
        return c
    }()

    func loadCatalog() async {
        guard let data = try? await SupabaseClient.shared.raw("GET", "/functions/v1/sport/catalog"),
              let c = try? JSONDecoder().decode([SportCatalog].self, from: data) else { return }
        catalog = c
        UserDefaults.standard.set(data, forKey: "sport.catalog.v2")
    }

    private var teamCache: [String: [TeamRef]] = [:]
    func teams(_ league: String) async -> [TeamRef] {
        if let t = teamCache[league] { return t }
        let t: [TeamRef] = (try? await sportGet("teams", [URLQueryItem(name: "l", value: league)])) ?? []
        if !t.isEmpty { teamCache[league] = t }
        return t
    }

    /// Suche nach Vereinen, Sportlern, Ligen und Ländern (offizielle Namen und IDs der Quellen)
    private var searchCache: [String: [SportHit]] = [:]
    func searchSport(_ text: String) async throws -> [SportHit] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        if let hit = searchCache[q.lowercased()] { return hit }
        let r: [SportHit] = try await sportGet("search", [URLQueryItem(name: "q", value: q)])
        searchCache[q.lowercased()] = r
        return r
    }

    func loadNews() async {
        if let t = newsAt, Date().timeIntervalSince(t) < 300 { return }
        do { news = try await get("news"); newsAt = Date() } catch { print("News:", error) }
    }

    /// Eigene Funktion „spiel“: Spieldetails mit Positionen und Tabellen (nur Fußball)
    private func spielGet<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        let data = try await SupabaseClient.shared.raw("GET", "/functions/v1/spiel/" + path, query: query)
        return try JSONDecoder().decode(T.self, from: data)
    }

    func match(lg: String, id: String) async throws -> MatchDetail {
        try await spielGet("match", [URLQueryItem(name: "lg", value: lg), URLQueryItem(name: "id", value: id)])
    }

    func h2h(l: String, a: String, b: String) async throws -> H2H {
        try await spielGet("h2h", [URLQueryItem(name: "l", value: l), URLQueryItem(name: "a", value: a), URLQueryItem(name: "b", value: b)])
    }

    // MARK: Ältere Tage (Funktion „spiel/day“, bis 7 Tage zurück)

    /// Spiele je Auswahl und Tag (Schlüssel = Liga-Schlüssel + ":" + JJJJMMTT)
    @Published private(set) var dayFeeds: [String: [Match]] = [:]

    static func ymd(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "Europe/Berlin")
        f.dateFormat = "yyyyMMdd"; return f.string(from: d)
    }
    func dayKey(_ leagues: [String], _ d: Date) -> String { Self.key(leagues) + ":" + Self.ymd(d) }
    /// "20261129" → Mittag dieses Tages (deutsche Zeit)
    static func date(ymd s: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "Europe/Berlin")
        f.dateFormat = "yyyyMMdd"
        return f.date(from: s).map { $0.addingTimeInterval(12 * 3600) }
    }

    // MARK: Team- und Wettbewerbsseiten (Etappe 3)

    @Published private(set) var teamPages: [String: TeamPage] = [:]
    private var teamAt: [String: Date] = [:]
    static func teamKey(_ leagues: [String], _ team: String) -> String { key(leagues) + "|" + team }

    /// Alle 5 Minuten, bei laufendem Spiel jede Minute
    func teamInterval(_ k: String) -> TimeInterval { (teamPages[k]?.matches.contains { $0.isLive } ?? false) ? 60 : 300 }

    func loadTeam(leagues: [String], team: String) async {
        let k = Self.teamKey(leagues, team)
        if let t = teamAt[k], Date().timeIntervalSince(t) < teamInterval(k) - 2 { return }
        do {
            teamPages[k] = try await spielGet("team", [URLQueryItem(name: "l", value: leagues.joined(separator: ",")),
                                                       URLQueryItem(name: "t", value: team)])
            teamAt[k] = Date()
        } catch { print("Team:", team, error) }
    }

    /// Favoriten je Auswahl (Schlüssel: die Teilnehmer, mit „#“ verbunden)
    @Published private(set) var favFeeds: [String: FavFeed] = [:]
    private var favAt: [String: Date] = [:]
    static func favKey(_ items: [String]) -> String { items.joined(separator: "#") }

    /// Läuft ein Spiel der Favoriten, alle 30 s, sonst alle 2 Minuten
    func favInterval(_ items: [String]) -> TimeInterval {
        let now = Date()
        let hot = favFeeds[Self.favKey(items)]?.matches.contains {
            $0.isLive || ($0.state == "pre" && $0.start < now.addingTimeInterval(300) && $0.start > now.addingTimeInterval(-3 * 3600))
        } ?? false
        return hot ? 30 : 120
    }

    func loadFavs(_ items: [String]) async {
        guard !items.isEmpty else { return }
        let k = Self.favKey(items)
        if let t = favAt[k], Date().timeIntervalSince(t) < favInterval(items) - 2 { return }
        do {
            favFeeds[k] = try await spielGet("favs", items.map { URLQueryItem(name: "p", value: $0) })
            favAt[k] = Date()
        } catch { print("Favoriten:", error) }
    }

    /// Nächste Spiele der Teams, denen man folgt – je Auswahl („132@soccer/ger.1,…|…“)
    @Published private(set) var nextGames: [String: [Match]] = [:]
    private var nextAt: [String: Date] = [:]

    /// items: „Team@Wettbewerb,Wettbewerb“. Alle 15 Minuten (der Server hält den Spielplan 30 Minuten)
    func loadNext(_ items: [String]) async {
        let k = items.joined(separator: "|")
        guard !items.isEmpty else { return }
        if let t = nextAt[k], Date().timeIntervalSince(t) < 900 { return }
        do {
            let r: NextGames = try await spielGet("next", items.map { URLQueryItem(name: "t", value: $0) })
            nextGames[k] = r.next.map(\.m)
            nextAt[k] = Date()
        } catch { print("Nächste Spiele:", error) }
    }

    @Published private(set) var calendars: [String: [String]] = [:]
    private var calendarAt: [String: Date] = [:]

    func loadCalendar(_ l: String) async {
        if let t = calendarAt[l], Date().timeIntervalSince(t) < 6 * 3600 { return }
        do {
            let c: LeagueCalendar = try await spielGet("cal", [URLQueryItem(name: "l", value: l)])
            calendars[l] = c.days
            calendarAt[l] = Date()
        } catch { print("Kalender:", l, error) }
    }

    private var dayFeedAt: [String: Date] = [:]

    /// Vergangene Tage ändern sich nicht mehr, kommende selten; heute je nach Live-Spielen
    func dayInterval(_ k: String, date: Date) -> TimeInterval {
        let dd = Fmt.dayDiff(date)
        if dd < 0 { return 24 * 3600 }
        if dd > 0 { return 600 }
        return (dayFeeds[k]?.contains { $0.isLive } ?? false) ? 30 : 120
    }

    /// Mannschaftssport, die nur einen Tag braucht (ESPN, HockeyWeb) – ein Abruf an „spiel/days“.
    /// Warum nicht „sport/feed“: der lädt 8 Tage je Wettbewerb; bei allen Sportarten sperrte ESPN (HTTP 403, 29.11.).
    static func dayLeagues(_ leagues: [String]) -> [String] { leagues.filter { !$0.hasPrefix("tennis/") && $0 != "f1" } }

    func loadDayFeed(leagues: [String], date: Date) async {
        let team = Self.dayLeagues(leagues)
        guard !team.isEmpty else { return }
        let k = dayKey(team, date)
        if let t = dayFeedAt[k], Date().timeIntervalSince(t) < dayInterval(k, date: date) - 2 { return }
        do {
            let f: SportFeed = try await spielGet("days", [URLQueryItem(name: "l", value: team.joined(separator: ",")),
                                                            URLQueryItem(name: "d", value: Self.ymd(date))])
            dayFeeds[k] = f.matches
            dayFeedAt[k] = Date()
        } catch { print("Spieltag:", error) }
    }

    // MARK: Tabellen

    /// Tabellen je Wettbewerb (z. B. "soccer/ger.1"); leere Tabelle = Wettbewerb ohne Tabelle (Pokal)
    @Published private(set) var tables: [String: LeagueTable] = [:]
    private var tableAt: [String: Date] = [:]

    /// Läuft im Wettbewerb ein Spiel, jede Minute, sonst alle 10 Minuten
    func tableInterval(_ l: String) -> TimeInterval { tables[l]?.live == true ? 60 : 600 }

    func loadTable(_ l: String) async {
        if let t = tableAt[l], Date().timeIntervalSince(t) < tableInterval(l) - 2 { return }
        do {
            tables[l] = try await spielGet("table", [URLQueryItem(name: "l", value: l)])
            tableAt[l] = Date()
        } catch { print("Tabelle:", l, error) }
    }

    func article(_ key: String) async throws -> Article {
        try await get("article", [URLQueryItem(name: "u", value: key)])
    }
}

/// Wiederholt eine Ladefunktion, solange die Ansicht sichtbar ist.
/// Ändert sich `id` (z. B. andere Haltestellen), startet die Schleife neu.
struct RefreshLoop: ViewModifier {
    let id: String
    let every: () -> TimeInterval
    let action: () async -> Void
    func body(content: Content) -> some View {
        content.task(id: id) {
            while !Task.isCancelled {
                await action()
                try? await Task.sleep(nanoseconds: UInt64(max(10, every()) * 1_000_000_000))
            }
        }
    }
}

extension View {
    func refreshing(id: String = "", every: @escaping () -> TimeInterval, _ action: @escaping () async -> Void) -> some View {
        modifier(RefreshLoop(id: id, every: every, action: action))
    }
}
