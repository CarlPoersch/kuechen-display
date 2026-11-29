import SwiftUI
import Combine

// ============================================================
// Sport-App: eine Favoriten-Liste und Wappen.
// Favoriten liegen weiter in der Sport-Karte (`follows`). Hat jemand
// mehrere Sport-Karten, bekommen alle dieselbe Liste (Carl, 29.11.:
// „eine Liste wie bei Flashscore“). Design: docs/specs/2026-11-29-sport-app-etappe1-design.md
// ============================================================

enum SportFavs {
    /// Alle Sport-Karten, die erste zuerst
    static func instances(_ store: AppStore) -> [BucketInstance] {
        store.buckets.filter { $0.bucket == SportBucket.kind.id }
    }

    static func list(_ store: AppStore) -> [SportFollow] {
        guard let first = instances(store).first else { return [] }
        return SportBucket.follows(first.config)
    }

    /// Schreibt die Liste in alle Sport-Karten
    static func save(_ store: AppStore, _ list: [SportFollow]) {
        for inst in instances(store) {
            store.updateConfig(inst.id) { SportBucket.store(list, in: &$0) }
        }
    }

    /// Für die bisherigen Ansichten (Suche, Stöbern, Einstellungen je Favorit), die mit der Karten-Konfiguration arbeiten
    static func binding(_ store: AppStore) -> Binding<[String: JSON]> {
        Binding(get: { instances(store).first?.config ?? [:] },
                set: { new in save(store, SportBucket.follows(new)) })
    }

    /// Einmal beim Start der Sport-App: Auswahlen aller Sport-Karten zusammenführen (ohne Doppelte)
    /// und gemerkte Spiele aufräumen, die länger als 2 Tage vorbei sind.
    static func prepare(_ store: AppStore) {
        let all = instances(store)
        guard let first = all.first else { return }
        var list = SportBucket.follows(first.config)
        var changed = false
        if all.count > 1 && first.config["favMerged"]?.bool != true {
            for inst in all.dropFirst() {
                for f in SportBucket.follows(inst.config) {
                    if let i = list.firstIndex(where: { $0.uid == f.uid }) {
                        let extra = f.leagues.filter { !list[i].leagues.contains($0) }
                        if !extra.isEmpty { list[i].leagues += extra; changed = true }
                    } else { list.append(f); changed = true }
                }
            }
            store.updateConfig(first.id) { $0["favMerged"] = .bool(true) }
        }
        // Gemerkte Einzelspiele gibt es nicht mehr – Sterne gelten Mannschaften (Carl, 29.11.)
        let before = list.count
        list.removeAll { $0.kind == "match" }
        if list.count != before { changed = true }
        if changed || (all.count > 1 && all.dropFirst().contains { SportBucket.follows($0.config).map(\.uid) != list.map(\.uid) }) {
            save(store, list)
        }
    }

    // MARK: Sterne

    static func toggleMatch(_ store: AppStore, _ m: Match) {
        var list = self.list(store)
        if let i = list.firstIndex(where: { $0.kind == "match" && $0.ref == m.id }) { list.remove(at: i) }
        else { list.append(SportBucket.matchFollow(m)) }
        save(store, list)
    }

    /// Folgt man diesem Team bzw. Spieler (egal in welchem Wettbewerb)?
    static func isTeam(_ list: [SportFollow], _ s: Match.Side) -> Bool {
        list.contains { !$0.isLeague && $0.kind != "match" && $0.matches(s) }
    }

    static func toggleTeam(_ store: AppStore, _ s: Match.Side, in m: Match) {
        var list = self.list(store)
        if isTeam(list, s) { list.removeAll { !$0.isLeague && $0.kind != "match" && $0.matches(s) } }
        else { list.append(SportBucket.teamFollow(s, in: m)) }
        save(store, list)
    }

    /// Teamseite: folgen mit fertigem Eintrag (es gibt dort kein einzelnes Spiel)
    static func toggleTeam(_ store: AppStore, follow f: SportFollow, side s: Match.Side) {
        var list = self.list(store)
        if isTeam(list, s) { list.removeAll { !$0.isLeague && $0.kind != "match" && $0.matches(s) } }
        else { list.append(f) }
        save(store, list)
    }

    static func isLeague(_ list: [SportFollow], _ id: String) -> Bool {
        list.contains { $0.isLeague && $0.ref == id }
    }

    /// Stern an einem Wettbewerb – mit derselben Voreinstellung wie beim Stöbern (Europapokal: erst nur deutsche Vereine)
    static func toggleLeague(_ store: AppStore, _ id: String, kind: String?) {
        var list = self.list(store)
        if isLeague(list, id) { list.removeAll { $0.isLeague && $0.ref == id } }
        else {
            let sp = SportBucket.sport(of: id)
            let de = kind == "intl" || (sp == "tn")
            list.append(SportBucket.league(id, mode: de ? "de" : "all"))
        }
        save(store, list)
    }
}

// MARK: Wappen

/// Wappen je Wettbewerb und Team-ID, vom Server (`spiel/teams`), einmal am Tag frisch.
/// Die Bilder selbst lädt `AsyncImage` (über den System-Zwischenspeicher).
final class SportLogos: ObservableObject {
    static let shared = SportLogos()
    @Published private(set) var logos: [String: [String: String]] = [:]
    private var loadedAt: [String: Date] = [:]
    private var running: Set<String> = []
    private let key = "sport.logos.v1"

    private struct Answer: Decodable { let l: String; let logos: [String: String] }

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([String: [String: String]].self, from: d) { logos = saved }
    }

    func url(_ league: String?, _ team: String?) -> URL? {
        guard let l = league, let t = team, let s = logos[l]?[t] else { return nil }
        return URL(string: s)
    }

    func load(_ leagues: [String]) async {
        for l in Set(leagues) where !l.hasPrefix("tennis/") && l != "f1" {
            if let t = loadedAt[l], Date().timeIntervalSince(t) < 24 * 3600 { continue }
            guard !running.contains(l) else { continue }
            running.insert(l)
            defer { running.remove(l) }
            do {
                let data = try await SupabaseClient.shared.raw("GET", "/functions/v1/spiel/teams", query: [URLQueryItem(name: "l", value: l)])
                let a = try JSONDecoder().decode(Answer.self, from: data)
                logos[l] = a.logos
                loadedAt[l] = Date()
                if let d = try? JSONEncoder().encode(logos) { UserDefaults.standard.set(d, forKey: key) }
            } catch { print("Wappen:", l, error) }
        }
    }
}

/// Wappen eines Teams; ohne Bild ein Kreis mit Kürzel
struct TeamLogo: View {
    let league: String?
    let side: Match.Side
    var size: CGFloat = 22
    @ObservedObject private var logos = SportLogos.shared

    var body: some View {
        Group {
            if let u = logos.url(league, side.id ?? side.full ?? side.n) {
                AsyncImage(url: u) { phase in
                    if let img = phase.image { img.resizable().scaledToFit() } else { initials }
                }
            } else {
                initials
            }
        }
        .frame(width: size, height: size)
    }

    private var initials: some View {
        let words = side.n.split(separator: " ").filter { $0.first?.isLetter == true }
        let short = words.count >= 2 ? String(words[0].prefix(1) + words[1].prefix(1)) : String(side.n.prefix(2))
        return Text(short.uppercased())
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundColor(Theme.secondary)
            .frame(width: size, height: size)
            .background(Circle().fill(Color(UIColor.tertiarySystemFill)))
    }
}
