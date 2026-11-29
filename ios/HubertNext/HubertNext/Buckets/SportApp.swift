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
                SportGamesList(mode: .all)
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
            SportGroup(id: k, comp: v.first?.comp ?? SportBucket.leagueName(k), sport: v.first?.sport ?? "fb",
                       matches: v.sorted { $0.start < $1.start })
        }
        func rank(_ g: SportGroup) -> Int {
            if follows.contains(where: { $0.isLeague && $0.ref == g.id }) || g.matches.contains(where: { SportBucket.isFav($0, follows) }) { return 0 }
            if g.id.contains("ger") || g.id.hasPrefix("hw/") { return 1 }
            return 2
        }
        return groups.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            if ra != rb { return ra < rb }
            return (a.matches.first?.start ?? .distantFuture) < (b.matches.first?.start ?? .distantFuture)
        }
    }
}

@available(iOS 16, *)
struct SportGamesList: View {
    /// all = Alle Spiele (alle Sportarten oder eine) · live = laufende Spiele ·
    /// favs = nur Favoriten (Teams und Wettbewerbe). Immer alle Tage untereinander nach Datum und Uhrzeit (Carl, 29.11.).
    enum Mode { case all, live, favs }
    let mode: Mode

    @EnvironmentObject var store: AppStore
    @ObservedObject private var feed = FeedService.shared
    @State private var sport = "all"                 // Filter Sportart, "all" = alle
    @State private var back = 0                      // zusätzlich geladene Tage vor gestern (0…6)
    @State private var dayFilter: Int?               // nil = alle Tage untereinander, sonst nur dieser Tag (0 = heute)
    @State private var collapsed: Set<String> = []
    @State private var scrolled = false

    private var follows: [SportFollow] { SportFavs.list(store) }

    /// Wettbewerbe: alle (bzw. die der Sportart) für Alle Spiele und Live, die eigenen für Favoriten
    private var leagues: [String] {
        if mode == .favs { return SportBucket.leagues(follows) }
        let sports = sport == "all" ? feed.catalog : feed.catalog.filter { $0.id == sport }
        return sports.flatMap { $0.leagues.map(\.id) }
    }
    private var key: String { FeedService.key(leagues) }
    private var loaded: [Match] { feed.sportFeeds[key]?.matches ?? [] }
    /// Ältere Tage gibt es nur für Mannschaftssport (ESPN, HockeyWeb)
    private var olderLeagues: [String] { leagues.filter { !$0.hasPrefix("tennis/") && $0 != "f1" } }
    private var canGoBack: Bool { mode != .live && dayFilter == nil && !olderLeagues.isEmpty && back < 6 }
    /// Frühester wählbarer Tag im Filter
    private var earliest: Int { mode == .live || olderLeagues.isEmpty ? -1 : -7 }

    private func dayDate(_ d: Int) -> Date { Calendar.current.date(byAdding: .day, value: d, to: Date()) ?? Date() }
    private func onDay(_ m: Match, _ d: Int) -> Bool { Fmt.dayDiff(m.start) == d }

    /// Alle Spiele, die gezeigt werden (laufender Feed ab gestern + geladene ältere Tage)
    private var shown: [Match] {
        var list = loaded
        if back > 0 {
            for d in (-1 - back)...(-2) { list += feed.dayFeeds[feed.dayKey(olderLeagues, dayDate(d))] ?? [] }
        }
        if let d = dayFilter { list = list.filter { onDay($0, d) } }
        switch mode {
        case .all: return list
        case .live: return list.filter(\.isLive)
        case .favs: return SportBucket.filter(list, follows)
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            List { rows }
                .listStyle(.insetGrouped)
                .onChange(of: feed.sportFeeds[key] != nil) { ready in
                    // Beim Öffnen zu „Heute“ springen (gestern steht darüber)
                    guard ready, !scrolled else { return }
                    scrolled = true
                    proxy.scrollTo("tag0", anchor: .top)
                }
        }
        .task { if feed.catalog.isEmpty { await feed.loadCatalog() } }
        .refreshing(id: key, every: { FeedService.shared.sportInterval(key) }) {
            guard !leagues.isEmpty else { return }
            await FeedService.shared.loadSport(leagues: leagues)
            await SportLogos.shared.load(leagues)
        }
        .task(id: key + "@\(back)") {
            guard back > 0 else { return }
            for d in (-1 - back)...(-2) { await FeedService.shared.loadDay(leagues: olderLeagues, date: dayDate(d)) }
        }
        .onChange(of: sport) { _ in back = 0; scrolled = false; if let d = dayFilter, d < earliest { dayFilter = nil } }
        // Ein Tag vor gestern im Filter: die Tage bis dorthin nachladen
        .onChange(of: dayFilter) { d in if let d = d, d < -1 { back = max(back, -1 - d) } }
    }

    @ViewBuilder private var rows: some View {
        if mode != .favs {
            Section { SportSportBar(sports: feed.catalog, sport: $sport) }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        }
        if mode != .live {
            Section { SportDayBar(day: $dayFilter, from: earliest) }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        }
        if mode == .favs && follows.isEmpty {
            Section { Text("Noch keine Favoriten. Setz einen Stern an einer Mannschaft oder einem Wettbewerb.").foregroundColor(Theme.secondary) }
        } else if leagues.isEmpty || feed.sportFeeds[key] == nil {
            Section { ProgressView().frame(maxWidth: .infinity) }
        } else {
            if canGoBack {
                Section {
                    Button { withAnimation { back += 1 } } label: {
                        Label("Frühere Spiele anzeigen", systemImage: "arrow.up.circle")
                    }
                }
            }
            let list = shown
            if list.isEmpty {
                Section {
                    Text(mode == .live ? "Gerade läuft kein Spiel."
                         : dayFilter != nil ? "An diesem Tag keine Spiele."
                         : mode == .favs ? "Zwischen gestern und nächster Woche keine Spiele deiner Favoriten."
                         : "Keine Spiele zwischen gestern und nächster Woche.")
                        .foregroundColor(Theme.secondary)
                }
            }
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
                sections(list.filter { onDay($0, d) }, day: d)
            }
        }
    }

    @ViewBuilder private func sections(_ list: [Match], day: Int) -> some View {
        ForEach(SportGrouping.groups(list, follows)) { g in
            let gid = "\(day)|" + g.id
            Section {
                SportGroupHeader(group: g, collapsed: collapsed.contains(gid)) {
                    withAnimation { if collapsed.contains(gid) { collapsed.remove(gid) } else { collapsed.insert(gid) } }
                }
                if !collapsed.contains(gid) {
                    ForEach(g.matches) { m in SportGameRow(match: m, follows: follows) }
                }
            }
        }
    }
}

/// Filter Sportart (wie in Flashscore oben)
struct SportSportBar: View {
    let sports: [SportCatalog]
    @Binding var sport: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("all", "Alle")
                ForEach(sports) { s in chip(s.id, s.emoji + " " + s.name) }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
        }
    }

    private func chip(_ id: String, _ title: String) -> some View {
        let on = id == sport
        return Button { withAnimation { sport = id } } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .foregroundColor(on ? .white : .primary)
                .background(Capsule().fill(on ? Theme.accent : Theme.card))
        }
        .buttonStyle(.plain)
    }
}

/// Filter Tag: „Alle Tage“ (untereinander) oder ein einzelner Tag von `from` bis +7
struct SportDayBar: View {
    @Binding var day: Int?
    var from = -1

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(nil, "Alle Tage").id(99)
                    ForEach(from...7, id: \.self) { d in chip(d, label(d)).id(d) }
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
            }
            .onAppear { proxy.scrollTo(day ?? 99, anchor: .center) }
        }
    }

    private func chip(_ d: Int?, _ title: String) -> some View {
        let on = d == day
        return Button { withAnimation { day = d } } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .foregroundColor(on ? .white : .primary)
                .background(Capsule().fill(on ? Theme.accent : Theme.card))
        }
        .buttonStyle(.plain)
    }

    private func label(_ d: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: d, to: Date()) ?? Date()
        if (-1...1).contains(d) { return Fmt.dayLabel(date) }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEEEEE d.M."
        return f.string(from: date)
    }
}

/// Kopfzeile eines Wettbewerbs: Sportart, Name (öffnet den Wettbewerb), Einklappen
@available(iOS 16, *)
struct SportGroupHeader: View {
    let group: SportGroup
    let collapsed: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            NavigationLink(value: SportRoute.league(group.id)) {
                HStack(spacing: 8) {
                    Text(SportBucket.emoji[group.sport] ?? "🏆")
                    Text(group.comp.uppercased())
                        .font(.caption.weight(.semibold)).foregroundColor(Theme.secondary).lineLimit(1)
                }
            }
            Button(action: toggle) {
                Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                    .font(.caption.weight(.semibold)).foregroundColor(Theme.secondary)
                    .frame(width: 32, height: 28)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(collapsed ? "Aufklappen" : "Einklappen")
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
