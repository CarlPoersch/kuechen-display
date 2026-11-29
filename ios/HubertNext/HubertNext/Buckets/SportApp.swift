import SwiftUI

// ============================================================
// Sport-App (ab iOS 16) – aufgebaut wie Flashscore:
// Vollbild mit Leiste unten (Alle Spiele · Live · Favoriten · Wettbewerbe),
// jeder Reiter mit eigenem Verlauf. Auch auf dem iPad alles untereinander
// (keine Seitenleiste, Carl 29.11.).
// Design: docs/specs/2026-11-29-sport-app-etappe1-design.md
// Auf iOS 15 (Küchen-iPad) bleibt die bisherige Sport-Ansicht.
// ============================================================

/// Ziel eines Tipps in der Sport-App
enum SportRoute: Hashable {
    case match(String)      // Spiel-ID
    case league(String)     // Wettbewerb, z. B. "soccer/ger.1"
    /// Spiele eines Tages: Sportart, Wettbewerb (nil = alle der Sportart), Tag (0 = heute)
    case games(String, String?, Int)
}

/// Merkt sich Spiele, damit ein Ziel nur die ID braucht
enum SportNav {
    private static var seen: [String: Match] = [:]
    static func remember(_ m: Match) { seen[m.id] = m }
    static func match(_ id: String) -> Match? { FeedService.shared.current(id) ?? seen[id] }
}

@available(iOS 16, *)
struct SportApp: View {
    /// Direkt auf diesem Spiel öffnen (Tipp auf ein Spiel in der Sport-Karte)
    var start: Match? = nil
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var feed = FeedService.shared
    @State private var tab: Tab = .games

    enum Tab: Hashable { case games, live, favs, comps }

    private var follows: [SportFollow] { SportFavs.list(store) }
    private var leagues: [String] { SportBucket.leagues(follows) }
    private var key: String { FeedService.key(leagues) }

    var body: some View {
        TabView(selection: $tab) {
            SportColumn(title: "Alle Spiele", start: start.map { SportRoute.match($0.id) }, close: close) {
                SportAllGamesView()
            }
            .tabItem { Label("Alle Spiele", systemImage: "sportscourt") }.tag(Tab.games)

            SportColumn(title: "Live", close: close) {
                SportGamesList(mode: .live)
            }
            .tabItem { Label("Live", systemImage: "dot.radiowaves.left.and.right") }.tag(Tab.live)

            SportColumn(title: "Favoriten", close: close) {
                SportFavoritesView()
            }
            .tabItem { Label("Favoriten", systemImage: "star") }.tag(Tab.favs)

            SportColumn(title: "Wettbewerbe", close: close) {
                SportCompetitionsView()
            }
            .tabItem { Label("Wettbewerbe", systemImage: "trophy") }.tag(Tab.comps)
        }
        .tint(Theme.accent)
        .onAppear {
            if let m = start { SportNav.remember(m) }
            SportFavs.prepare(store)
        }
        .refreshing(id: key, every: { FeedService.shared.sportInterval(key) }) {
            await FeedService.shared.loadSport(leagues: leagues)
            await SportLogos.shared.load(leagues)
        }
    }

    private func close() { dismiss() }
}

/// Ein Reiter mit eigenem Verlauf – auf iPhone und iPad untereinander
@available(iOS 16, *)
struct SportColumn<Content: View>: View {
    let title: String
    var start: SportRoute? = nil
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var path = NavigationPath()
    @State private var started = false

    var body: some View {
        NavigationStack(path: $path) {
            content()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) { Button("Schließen", action: close) }
                }
                .navigationDestination(for: SportRoute.self) { SportDestination(route: $0) }
        }
        .onAppear {
            guard !started, let s = start else { return }
            started = true
            path.append(s)
        }
    }
}

/// Was hinter einem Ziel steckt
@available(iOS 16, *)
struct SportDestination: View {
    let route: SportRoute
    @EnvironmentObject var store: AppStore

    var body: some View {
        switch route {
        case .match(let id):
            if let m = SportNav.match(id) {
                MatchDetailView(match: m, follows: SportFavs.list(store))
            } else {
                Text("Dieses Spiel ist nicht mehr in der Liste").foregroundColor(Theme.secondary)
            }
        case .league(let id):
            SportLeagueView(league: id)
        case .games(let sport, let league, let day):
            SportDayGamesView(sport: sport, league: league, day: day)
        }
    }
}

// MARK: Spiellisten

/// Spiele, gruppiert nach Wettbewerb (wie in Flashscore)
struct SportGroup: Identifiable {
    let id: String          // Wettbewerb
    let comp: String
    let sport: String
    let matches: [Match]
}

enum SportGrouping {
    /// Favoriten-Wettbewerbe und Wettbewerbe mit Favoriten-Spielen zuerst, dann deutsche, dann der Rest (nach erstem Anstoß)
    static func groups(_ list: [Match], _ follows: [SportFollow]) -> [SportGroup] {
        let by = Dictionary(grouping: list) { $0.L ?? $0.lg ?? $0.comp }
        let groups = by.map { k, v in
            SportGroup(id: k, comp: SportBucket.leagueName(k) != k ? SportBucket.leagueName(k) : (v.first?.comp ?? k), sport: v.first?.sport ?? "fb",
                       matches: v.sorted { $0.start < $1.start })
        }
        // Favoriten zuerst, dann in der Reihenfolge des Katalogs (Bundesliga, 2. Bundesliga, … wie Flashscore nach Bedeutung)
        func fav(_ g: SportGroup) -> Bool {
            follows.contains { $0.isLeague && $0.ref == g.id } || g.matches.contains { SportBucket.isFav($0, follows) }
        }
        let catalog = FeedService.shared.catalog
        return groups.sorted { a, b in
            let fa = fav(a), fb = fav(b)
            if fa != fb { return fa }
            let oa = SportPick.order(a.id, catalog), ob = SportPick.order(b.id, catalog)
            if oa != ob { return oa < ob }
            return (a.matches.first?.start ?? .distantFuture) < (b.matches.first?.start ?? .distantFuture)
        }
    }
}

enum SportPick {
    static func standard(_ follows: [SportFollow]) -> String { follows.first?.sport ?? "fb" }
    static func date(_ day: Int) -> Date { Calendar.current.date(byAdding: .day, value: day, to: Date()) ?? Date() }

    /// Spiele eines Tages: Mannschaftssport aus „spiel/days“ (nur dieser Tag), Tennis und Formel 1 aus „sport/feed“.
    /// nil = noch nicht geladen.
    static func games(_ leagues: [String], day: Int, feed: FeedService) -> [Match]? {
        let team = FeedService.dayLeagues(leagues)
        let other = leagues.filter { !team.contains($0) }
        let a: [Match]? = team.isEmpty ? [] : feed.dayFeeds[feed.dayKey(team, date(day))]
        let b: [Match]? = other.isEmpty ? [] : feed.sportFeeds[FeedService.key(other)]?.matches
        guard let x = a, let y = b else { return nil }
        return (x + y).filter { Fmt.dayDiff($0.start) == day }
    }

    static func load(_ leagues: [String], day: Int) async {
        let feed = FeedService.shared
        await feed.loadDayFeed(leagues: leagues, date: date(day))
        let other = leagues.filter { !FeedService.dayLeagues(leagues).contains($0) }
        if !other.isEmpty { await feed.loadSport(leagues: other) }
        await SportLogos.shared.load(leagues)
    }

    static func interval(_ leagues: [String], day: Int) -> TimeInterval {
        let feed = FeedService.shared
        let team = FeedService.dayLeagues(leagues)
        let other = leagues.filter { !team.contains($0) }
        let a = team.isEmpty ? 600 : feed.dayInterval(feed.dayKey(team, date(day)), date: date(day))
        let b = other.isEmpty ? 600 : feed.sportInterval(FeedService.key(other))
        return min(a, b)
    }

    /// Reihenfolge der Wettbewerbe wie im Katalog (Bundesliga vor 2. Bundesliga …)
    static func order(_ id: String, _ catalog: [SportCatalog]) -> Int {
        catalog.flatMap { $0.leagues.map(\.id) }.firstIndex(of: id) ?? 999
    }

    /// "all" = alle Sportarten
    static func leagues(_ sport: String, _ catalog: [SportCatalog]) -> [String] {
        if sport == "all" { return catalog.flatMap { $0.leagues.map(\.id) } }
        return catalog.first { $0.id == sport }?.leagues.map(\.id) ?? []
    }
}

/// Auswahl der Sportart als Dropdown (wie Flashscore „Tennis ▼“) – als eigener Knopf über der Tageszeile,
/// nicht in der Titelleiste (dort war er auf dem iPad unsichtbar, 29.11.)
struct SportPickerTitle: View {
    let catalog: [SportCatalog]
    @Binding var sport: String
    /// Eintrag „Alle Sportarten“ anbieten (Live)
    var allowAll = false

    var body: some View {
        Menu {
            Picker("Sportart", selection: $sport) {
                if allowAll { Text("Alle Sportarten").tag("all") }
                ForEach(catalog) { s in Text(s.emoji + " " + s.name).tag(s.id) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(sport == "all" ? "Alle Sportarten" : (SportBucket.emoji[sport] ?? "") + " " + (SportBucket.sportName[sport] ?? sport))
                    .font(.title3.weight(.bold)).foregroundColor(.primary)
                Image(systemName: "chevron.down").font(.subheadline.weight(.bold)).foregroundColor(Theme.accent)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Sportart wählen")
    }
}

/// Tageszeile wie Flashscore: GESTERN · HEUTE 29.11. · MO 30.11. … (+7), seitlich wischbar, Standard heute
struct SportDayStrip: View {
    @Binding var day: Int

    private static let wd: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EE"; return f }()
    private static let dm: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "dd.MM."; return f }()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(-1...7, id: \.self) { d in item(d).id(d) }
                }
                .padding(.horizontal, 8)
            }
            .onAppear { proxy.scrollTo(day, anchor: .center) }
            .onChange(of: day) { d in withAnimation { proxy.scrollTo(d, anchor: .center) } }
        }
        .padding(.top, 4)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func item(_ d: Int) -> some View {
        let date = Calendar.current.date(byAdding: .day, value: d, to: Date()) ?? Date()
        let on = d == day
        let top = d == -1 ? "GESTERN" : d == 0 ? "HEUTE" : d == 1 ? "MORGEN" : Self.wd.string(from: date).replacingOccurrences(of: ".", with: "").uppercased()
        return Button { day = d } label: {
            VStack(spacing: 2) {
                Text(top).font(.caption.weight(.semibold))
                Text(Self.dm.string(from: date)).font(.subheadline.weight(.semibold).monospacedDigit())
                Capsule().fill(on ? Theme.accent : Color.clear).frame(height: 3).padding(.top, 4)
            }
            .foregroundColor(on ? Theme.accent : .primary)
            .frame(minWidth: 72)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Anzahl laufender Spiele (rot) und aller Spiele, wie Flashscore
struct SportCounts: View {
    let live: Int
    let total: Int
    var body: some View {
        HStack(spacing: 10) {
            if live > 0 {
                Text("\(live)").font(.subheadline.weight(.bold).monospacedDigit()).foregroundColor(.white)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.red))
            }
            Text("\(total)").font(.subheadline.monospacedDigit()).foregroundColor(Theme.secondary).frame(minWidth: 24, alignment: .trailing)
        }
    }
}

/// Reiter „Alle Spiele“: Sportart (Dropdown), Tag (Zeile), darunter die Wettbewerbe des Tages mit Anzahl
@available(iOS 16, *)
struct SportAllGamesView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var feed = FeedService.shared
    @State private var sport: String?
    @State private var day = 0

    private var follows: [SportFollow] { SportFavs.list(store) }
    private var current: String { sport ?? SportPick.standard(follows) }
    private var leagues: [String] { SportPick.leagues(current, feed.catalog) }
    private var key: String { FeedService.key(leagues) }
    private var loadedGames: [Match]? { SportPick.games(leagues, day: day, feed: feed) }
    private var games: [Match] { loadedGames ?? [] }

    var body: some View {
        List {
            if feed.catalog.isEmpty || loadedGames == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            } else if games.isEmpty {
                Section { Text("An diesem Tag keine Spiele.").foregroundColor(Theme.secondary) }
            } else {
                Section {
                    NavigationLink(value: SportRoute.games(current, nil, day)) {
                        HStack(spacing: 12) {
                            Image(systemName: "list.bullet").foregroundColor(Theme.secondary).frame(width: 28)
                            Text("Alle Spiele").font(.headline)
                            Spacer()
                            SportCounts(live: games.filter(\.isLive).count, total: games.count)
                        }
                    }
                }
                let groups = SportGrouping.groups(games, follows)
                    .sorted { SportPick.order($0.id, feed.catalog) < SportPick.order($1.id, feed.catalog) }
                let mine = groups.filter { g in follows.contains { $0.isLeague && $0.ref == g.id } || g.matches.contains { SportBucket.isFav($0, follows) } }
                let rest = groups.filter { g in !mine.contains { $0.id == g.id } }
                if !mine.isEmpty { Section(header: Text("Meine Wettbewerbe")) { ForEach(mine) { compRow($0) } } }
                if !rest.isEmpty { Section(header: Text(mine.isEmpty ? "Wettbewerbe" : "Weitere Wettbewerbe")) { ForEach(rest) { compRow($0) } } }
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                SportPickerTitle(catalog: feed.catalog, sport: Binding(get: { current }, set: { sport = $0 }), allowAll: true)
                SportDayStrip(day: $day)
            }
            .background(.bar)
        }
        .task { if feed.catalog.isEmpty { await feed.loadCatalog() } }
        .refreshing(id: key + "@\(day)", every: { SportPick.interval(leagues, day: day) }) {
            guard !leagues.isEmpty else { return }
            await SportPick.load(leagues, day: day)
        }
    }

    private func compRow(_ g: SportGroup) -> some View {
        NavigationLink(value: SportRoute.games(current, g.id, day)) {
            HStack(spacing: 12) {
                Text(SportBucket.emoji[g.sport] ?? "🏆").frame(width: 28)
                Text(g.comp).lineLimit(1)
                if current == "all" { Text(SportBucket.sportName[g.sport] ?? "").font(.caption).foregroundColor(Theme.secondary) }
                Spacer(minLength: 6)
                SportCounts(live: g.matches.filter(\.isLive).count, total: g.matches.count)
            }
        }
    }
}

/// Spiele eines Tages – eines Wettbewerbs oder aller Wettbewerbe der Sportart
@available(iOS 16, *)
struct SportDayGamesView: View {
    let sport: String
    let league: String?
    let day: Int
    @EnvironmentObject var store: AppStore
    @ObservedObject private var feed = FeedService.shared

    private var follows: [SportFollow] { SportFavs.list(store) }
    private var leagues: [String] { SportPick.leagues(sport, feed.catalog) }
    private var key: String { FeedService.key(leagues) }
    private var loadedGames: [Match]? { SportPick.games(leagues, day: day, feed: feed) }
    private var games: [Match] {
        (loadedGames ?? []).filter { league == nil || ($0.L ?? $0.lg) == league }
    }
    private var title: String {
        let d = Fmt.dayLabel(Calendar.current.date(byAdding: .day, value: day, to: Date()) ?? Date())
        return (league.map { SportBucket.leagueName($0) } ?? "Alle Spiele") + " · " + d
    }

    var body: some View {
        List {
            if loadedGames == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            } else if games.isEmpty {
                Section { Text("Keine Spiele.").foregroundColor(Theme.secondary) }
            }
            ForEach(SportGrouping.groups(games, follows)) { g in
                Section {
                    if league == nil { SportGroupHeader(group: g) }
                    ForEach(g.matches) { m in SportGameRow(match: m, follows: follows) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if let l = league {
                    NavigationLink(value: SportRoute.league(l)) { Image(systemName: "info.circle") }
                        .accessibilityLabel("Wettbewerb öffnen")
                }
            }
        }
        .refreshing(id: key + "@\(day)", every: { SportPick.interval(leagues, day: day) }) {
            guard !leagues.isEmpty else { return }
            await SportPick.load(leagues, day: day)
        }
    }
}

/// Live (Sportart per Dropdown, laufende Spiele direkt) und Favoriten (Tage untereinander, nur Favoriten)
@available(iOS 16, *)
struct SportGamesList: View {
    enum Mode { case live, favs }
    let mode: Mode

    @EnvironmentObject var store: AppStore
    @ObservedObject private var feed = FeedService.shared
    @State private var sport: String?
    @State private var scrolled = false

    private var follows: [SportFollow] { SportFavs.list(store) }
    /// Live zeigt standardmäßig alle Sportarten (Carl, 29.11.)
    private var current: String { sport ?? "all" }
    private var leagues: [String] { mode == .favs ? SportBucket.leagues(follows) : SportPick.leagues(current, feed.catalog) }
    private var key: String { FeedService.key(leagues) }
    /// Favoriten: Tag für Tag (heute und gestern zuerst, dann die nächsten 7 Tage)
    private static let favDays = [0, -1, 1, 2, 3, 4, 5, 6, 7]
    /// Live: nur heute (und gestern, für Spiele über Mitternacht) aus „spiel/days“; Favoriten: dasselbe für gestern bis +7.
    /// Erst wenn heute und gestern da sind, gilt die Liste als geladen (sonst springt sie beim Nachladen von gestern).
    private var loaded: [Match]? {
        if mode == .favs {
            guard let today = SportPick.games(leagues, day: 0, feed: feed),
                  let yesterday = SportPick.games(leagues, day: -1, feed: feed) else { return nil }
            return yesterday + today + Self.favDays.dropFirst(2).flatMap { SportPick.games(leagues, day: $0, feed: feed) ?? [] }
        }
        guard let today = SportPick.games(leagues, day: 0, feed: feed) else { return nil }
        return today + (SportPick.games(leagues, day: -1, feed: feed) ?? [])
    }
    private var shown: [Match] {
        let list = loaded ?? []
        return mode == .live ? list.filter(\.isLive) : SportBucket.filter(list, follows)
    }
    private func dayDate(_ d: Int) -> Date { Calendar.current.date(byAdding: .day, value: d, to: Date()) ?? Date() }

    var body: some View {
        ScrollViewReader { proxy in
            List { rows }
                .listStyle(.insetGrouped)
                .onChange(of: loaded != nil) { ready in
                    // Favoriten: beim Öffnen zu „Heute“ springen (gestern steht darüber)
                    guard ready, !scrolled, mode == .favs else { return }
                    scrolled = true
                    // Zu heute springen – oder zum nächsten Tag mit Spielen, wenn heute keins ist
                    let target = Array(Set(shown.map { Fmt.dayDiff($0.start) })).sorted().first { $0 >= 0 }
                    if let t = target { DispatchQueue.main.async { proxy.scrollTo("tag\(t)", anchor: .top) } }
                }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if mode == .live {
                SportPickerTitle(catalog: feed.catalog, sport: Binding(get: { current }, set: { sport = $0 }), allowAll: true)
                    .background(.bar)
                    .overlay(alignment: .bottom) { Divider() }
            }
        }
        .task { if feed.catalog.isEmpty { await feed.loadCatalog() } }
        .refreshing(id: key, every: { mode == .live ? min(30, SportPick.interval(leagues, day: 0)) : SportPick.interval(leagues, day: 0) }) {
            guard !leagues.isEmpty else { return }
            if mode == .live {
                await SportPick.load(leagues, day: 0)
                // Gestern nur einmal (für Spiele, die über Mitternacht laufen)
                await FeedService.shared.loadDayFeed(leagues: leagues, date: SportPick.date(-1))
            } else {
                // Heute samt Tennis/F1 und Wappen zuerst, dann Tag für Tag (zukünftige Tage lädt der Feed höchstens alle 10 min neu)
                await SportPick.load(leagues, day: 0)
                for d in Self.favDays.dropFirst() { await FeedService.shared.loadDayFeed(leagues: leagues, date: SportPick.date(d)) }
            }
        }
    }

    @ViewBuilder private var rows: some View {
        if mode == .favs && follows.isEmpty {
            Section { Text("Noch keine Favoriten. Setz einen Stern an einer Mannschaft oder einem Wettbewerb.").foregroundColor(Theme.secondary) }
        } else if leagues.isEmpty || loaded == nil {
            Section { ProgressView().frame(maxWidth: .infinity) }
        } else {
            let list = shown
            if list.isEmpty {
                Section {
                    Text(mode == .live ? "Gerade läuft kein Spiel." : "Zwischen gestern und nächster Woche keine Spiele deiner Favoriten.")
                        .foregroundColor(Theme.secondary)
                }
            }
            if mode == .live {
                groupSections(list)
            } else {
                // Tage untereinander: Tag als Überschrift, darin nach Wettbewerb und Uhrzeit
                let days = Array(Set(list.map { Fmt.dayDiff($0.start) })).sorted()
                ForEach(days, id: \.self) { d in
                    Section {
                        Text(Fmt.dayLabel(dayDate(d)))
                            .font(.title3.weight(.bold))
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 0))
                            .id("tag\(d)")
                    }
                    groupSections(list.filter { Fmt.dayDiff($0.start) == d })
                }
            }
        }
    }

    @ViewBuilder private func groupSections(_ list: [Match]) -> some View {
        ForEach(SportGrouping.groups(list, follows)) { g in
            Section {
                SportGroupHeader(group: g)
                ForEach(g.matches) { m in SportGameRow(match: m, follows: follows) }
            }
        }
    }
}

/// Kopfzeile eines Wettbewerbs: Sportart und Name, Tipp öffnet den Wettbewerb
@available(iOS 16, *)
struct SportGroupHeader: View {
    let group: SportGroup

    var body: some View {
        NavigationLink(value: SportRoute.league(group.id)) {
            HStack(spacing: 8) {
                Text(SportBucket.emoji[group.sport] ?? "🏆")
                Text(group.comp.uppercased())
                    .font(.caption.weight(.semibold)).foregroundColor(Theme.secondary).lineLimit(1)
            }
        }
        .listRowBackground(Color(UIColor.tertiarySystemGroupedBackground))
    }
}

/// Ein Spiel: Stern, Wappen und Teams, Status und Stand
@available(iOS 16, *)
struct SportGameRow: View {
    let match: Match
    let follows: [SportFollow]
    @EnvironmentObject var store: AppStore

    var body: some View {
        // Stern = Mannschaft folgen (Carl, 29.11.: nicht das einzelne Spiel). Bei zwei Teams fragt ein Menü, welches.
        let favA = SportFavs.isTeam(follows, match.a), favB = SportFavs.isTeam(follows, match.b)
        HStack(spacing: 10) {
            if match.isRace {
                Color.clear.frame(width: 28, height: 36)
            } else {
                Menu {
                    Button { withAnimation { SportFavs.toggleTeam(store, match.a, in: match) } } label: {
                        Label((favA ? "Nicht mehr folgen: " : "Folgen: ") + match.a.n, systemImage: favA ? "star.slash" : "star")
                    }
                    Button { withAnimation { SportFavs.toggleTeam(store, match.b, in: match) } } label: {
                        Label((favB ? "Nicht mehr folgen: " : "Folgen: ") + match.b.n, systemImage: favB ? "star.slash" : "star")
                    }
                } label: {
                    Image(systemName: favA || favB ? "star.fill" : "star")
                        .foregroundColor(favA || favB ? .yellow : Color(UIColor.tertiaryLabel))
                        .frame(width: 28, height: 36)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Mannschaft folgen")
            }
            NavigationLink(value: SportRoute.match(match.id)) {
                SportGameLine(match: match, follows: follows)
            }
        }
        .onAppear { SportNav.remember(match) }
    }
}

/// Inhalt einer Spielzeile (ohne Stern)
struct SportGameLine: View {
    let match: Match
    let follows: [SportFollow]

    var body: some View {
        if match.sport == "tn" || match.isRace {
            MatchRow(match: match, compact: true, follows: follows, timeOnly: true)
        } else {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    side(match.a)
                    side(match.b)
                }
                Spacer(minLength: 4)
                status
                if match.state != "pre" {
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(match.a.score ?? "-").fontWeight(.semibold)
                        Text(match.b.score ?? "-").fontWeight(.semibold)
                    }
                    .font(.body.monospacedDigit())
                    .foregroundColor(match.isLive ? .red : .primary)
                    .frame(minWidth: 24, alignment: .trailing)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func side(_ s: Match.Side) -> some View {
        let fav = SportBucket.isFav(s, in: match, follows)
        return HStack(spacing: 8) {
            TeamLogo(league: match.L ?? match.lg, side: s, size: 22)
            Text(s.n + s.flag)
                .fontWeight(s.win == true || fav ? .semibold : .regular)
                .lineLimit(1)
            if fav { Image(systemName: "star.fill").font(.system(size: 9)).foregroundColor(.yellow) }
        }
    }

    @ViewBuilder private var status: some View {
        if match.isLive {
            Text(match.detailDE).font(.caption.weight(.bold).monospacedDigit()).foregroundColor(.red)
        } else if match.state == "pre" {
            Text(Fmt.hhmm(match.start)).font(.subheadline.monospacedDigit()).foregroundColor(Theme.secondary)
        } else if !match.detail.isEmpty && match.detail != "Ende" && match.detail != "Final" {
            Text(match.detailDE).font(.caption).foregroundColor(Theme.secondary)
        }
    }
}

// MARK: Favoriten

@available(iOS 16, *)
struct SportFavoritesView: View {
    @EnvironmentObject var store: AppStore
    @State private var part = 0       // 0 Spiele · 1 Teams & Wettbewerbe verwalten

    var body: some View {
        Group {
            if part == 0 {
                SportGamesList(mode: .favs)
            } else {
                SportFollowView(config: SportFavs.binding(store))
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $part) {
                    Text("Spiele").tag(0)
                    Text("Verwalten").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }
        }
    }
}

// MARK: Wettbewerbe

@available(iOS 16, *)
struct SportCompetitionsView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var feed = FeedService.shared
    @State private var query = ""

    private var follows: [SportFollow] { SportFavs.list(store) }

    var body: some View {
        List { rows }
        .listStyle(.insetGrouped)
        .searchable(text: $query, prompt: "Wettbewerb suchen")
        .task { await feed.loadCatalog() }
    }

    @ViewBuilder private var rows: some View {
        if feed.catalog.isEmpty {
            Section { ProgressView().frame(maxWidth: .infinity) }
        }
        // Gefolgte Wettbewerbe oben
        let mine = follows.filter(\.isLeague)
        if !mine.isEmpty && query.isEmpty {
            Section(header: Text("Meine Wettbewerbe")) {
                ForEach(mine, id: \.uid) { f in
                    row(id: f.ref, name: SportBucket.leagueName(f.ref), kind: nil, emoji: f.emoji)
                }
            }
        }
        ForEach(feed.catalog) { s in
            let list = s.leagues.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
            if !list.isEmpty {
                Section(header: Text(s.emoji + " " + s.name)) {
                    ForEach(list) { l in row(id: l.id, name: l.name, kind: l.kind, emoji: nil) }
                }
            }
        }
    }

    private func row(id: String, name: String, kind: String?, emoji: String?) -> some View {
        let on = SportFavs.isLeague(follows, id)
        return HStack(spacing: 10) {
            Button { withAnimation { SportFavs.toggleLeague(store, id, kind: kind) } } label: {
                Image(systemName: on ? "star.fill" : "star")
                    .foregroundColor(on ? .yellow : Color(UIColor.tertiaryLabel))
                    .frame(width: 28, height: 32)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(on ? "Nicht mehr folgen" : "Folgen")
            NavigationLink(value: SportRoute.league(id)) {
                HStack(spacing: 8) {
                    if let e = emoji { Text(e) }
                    Text(name)
                }
            }
        }
    }
}

/// Einfache Wettbewerbsseite (Etappe 1): Stern, Spiele der nächsten Tage, Vereine zum Folgen.
/// Die richtige Wettbewerbsseite mit Spieltagen und Tabelle kommt in Etappe 3.
@available(iOS 16, *)
struct SportLeagueView: View {
    let league: String
    @EnvironmentObject var store: AppStore
    @ObservedObject private var feed = FeedService.shared

    private var follows: [SportFollow] { SportFavs.list(store) }
    private var key: String { FeedService.key([league]) }
    private var matches: [Match] { feed.sportFeeds[key]?.matches ?? [] }
    private var catalogEntry: (SportCatalog, SportCatalog.League)? {
        for s in feed.catalog { if let l = s.leagues.first(where: { $0.id == league }) { return (s, l) } }
        return nil
    }

    var body: some View {
        let on = SportFavs.isLeague(follows, league)
        List {
            if feed.sportFeeds[key] == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            } else if matches.isEmpty {
                Section { Text("Zwischen gestern und nächster Woche keine Spiele.").foregroundColor(Theme.secondary) }
            }
            let days = Array(Set(matches.map { Fmt.dayDiff($0.start) })).sorted()
            ForEach(days, id: \.self) { d in
                Section(header: Text(Fmt.dayLabel(Calendar.current.date(byAdding: .day, value: d, to: Date()) ?? Date()))) {
                    ForEach(matches.filter { Fmt.dayDiff($0.start) == d }.sorted { $0.start < $1.start }) { m in
                        SportGameRow(match: m, follows: follows)
                    }
                }
            }
            if let entry = catalogEntry, entry.0.id != "tn" {
                Section {
                    NavigationLink(destination: BrowseLeagueView(config: SportFavs.binding(store), sport: entry.0, league: entry.1)) {
                        Label(entry.0.id == "f1" ? "Fahrer folgen" : "Vereine folgen", systemImage: "star")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(SportBucket.leagueName(league))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { withAnimation { SportFavs.toggleLeague(store, league, kind: catalogEntry?.1.kind) } } label: {
                    Image(systemName: on ? "star.fill" : "star").foregroundColor(on ? .yellow : Theme.accent)
                }
                .accessibilityLabel(on ? "Wettbewerb nicht mehr folgen" : "Wettbewerb folgen")
            }
        }
        .task { if feed.catalog.isEmpty { await feed.loadCatalog() } }
        .refreshing(id: key, every: { FeedService.shared.sportInterval(key) }) {
            await FeedService.shared.loadSport(leagues: [league])
            await SportLogos.shared.load([league])
        }
    }
}
