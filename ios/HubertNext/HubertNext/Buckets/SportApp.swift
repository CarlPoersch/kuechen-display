import SwiftUI

// ============================================================
// Sport-App (ab iOS 16) – aufgebaut wie Flashscore:
// Vollbild mit Leiste unten (Spiele · Live · Favoriten · Wettbewerbe),
// jeder Reiter mit eigenem Verlauf; iPad: Liste links, Seite rechts.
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
            SportColumn(title: "Spiele", start: start.map { SportRoute.match($0.id) }, close: close) { sel in
                SportGamesList(mode: .games, selection: sel)
            }
            .tabItem { Label("Spiele", systemImage: "sportscourt") }.tag(Tab.games)

            SportColumn(title: "Live", close: close) { sel in
                SportGamesList(mode: .live, selection: sel)
            }
            .tabItem { Label("Live", systemImage: "dot.radiowaves.left.and.right") }.tag(Tab.live)

            SportColumn(title: "Favoriten", close: close) { sel in
                SportFavoritesView(selection: sel)
            }
            .tabItem { Label("Favoriten", systemImage: "star") }.tag(Tab.favs)

            SportColumn(title: "Wettbewerbe", close: close) { sel in
                SportCompetitionsView(selection: sel)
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

/// Ein Reiter: iPhone = Stapel, iPad (breit) = Liste links und Seite rechts
@available(iOS 16, *)
struct SportColumn<Content: View>: View {
    let title: String
    var start: SportRoute? = nil
    let close: () -> Void
    @ViewBuilder let content: (Binding<SportRoute?>?) -> Content

    @Environment(\.horizontalSizeClass) private var hSize
    @State private var selection: SportRoute?
    @State private var path = NavigationPath()
    @State private var started = false

    var body: some View {
        Group {
            if hSize == .regular {
                NavigationSplitView {
                    content($selection)
                        .navigationTitle(title)
                        .toolbar { closeButton }
                } detail: {
                    NavigationStack(path: $path) {
                        Group {
                            if let s = selection {
                                SportDestination(route: s)
                            } else {
                                Text("Wähle links ein Spiel").foregroundColor(Theme.secondary)
                            }
                        }
                        .navigationDestination(for: SportRoute.self) { SportDestination(route: $0) }
                    }
                }
                .onChange(of: selection) { _ in path = NavigationPath() }
            } else {
                NavigationStack(path: $path) {
                    content(nil)
                        .navigationTitle(title)
                        .toolbar { closeButton }
                        .navigationDestination(for: SportRoute.self) { SportDestination(route: $0) }
                }
            }
        }
        .onAppear {
            guard !started, let s = start else { return }
            started = true
            if hSize == .regular { selection = s } else { path.append(s) }
        }
    }

    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button("Schließen", action: close)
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
    /// Wettbewerbe mit Favoriten-Spielen zuerst, dann deutsche, dann der Rest (nach erstem Anstoß)
    static func groups(_ list: [Match], _ follows: [SportFollow]) -> [SportGroup] {
        let by = Dictionary(grouping: list) { $0.L ?? $0.lg ?? $0.comp }
        let groups = by.map { k, v in
            SportGroup(id: k, comp: v.first?.comp ?? SportBucket.leagueName(k), sport: v.first?.sport ?? "fb",
                       matches: v.sorted { $0.start < $1.start })
        }
        func rank(_ g: SportGroup) -> Int {
            if g.matches.contains(where: { SportBucket.isFav($0, follows) }) { return 0 }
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
    enum Mode { case games, live, favs }
    let mode: Mode
    let selection: Binding<SportRoute?>?

    @EnvironmentObject var store: AppStore
    @ObservedObject private var feed = FeedService.shared
    @State private var day = 0                       // 0 = heute, -1 = gestern …
    @State private var collapsed: Set<String> = []

    private var follows: [SportFollow] { SportFavs.list(store) }
    private var key: String { FeedService.key(SportBucket.leagues(follows)) }
    private var all: [Match] { SportBucket.filter(feed.sportFeeds[key]?.matches ?? [], follows) }

    private func onDay(_ m: Match, _ d: Int) -> Bool { Fmt.dayDiff(m.start) == d }

    var body: some View {
        Group {
            if let sel = selection {
                List(selection: sel) { rows }
            } else {
                List { rows }
            }
        }
        .listStyle(.insetGrouped)
    }

    @ViewBuilder private var rows: some View {
        if mode == .games {
            Section { SportDayBar(day: $day) }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        }
        if follows.isEmpty {
            Section { Text("Du folgst noch niemandem. Unter „Favoriten“ oder „Wettbewerbe“ einen Stern setzen.").foregroundColor(Theme.secondary) }
        } else if feed.sportFeeds[key] == nil {
            Section { ProgressView().frame(maxWidth: .infinity) }
        } else {
            switch mode {
            case .games:
                let list = all.filter { onDay($0, day) }
                if list.isEmpty { emptyDay } else { sections(list) }
            case .live:
                let list = all.filter(\.isLive)
                if list.isEmpty {
                    Section { Text("Gerade läuft in deinen Wettbewerben kein Spiel.").foregroundColor(Theme.secondary) }
                } else { sections(list) }
            case .favs:
                let favs = all.filter { SportBucket.isFav($0, follows) }
                if favs.isEmpty {
                    Section { Text("Keine Spiele deiner Favoriten zwischen gestern und nächster Woche.").foregroundColor(Theme.secondary) }
                }
                let days = Array(Set(favs.map { Fmt.dayDiff($0.start) })).sorted()
                ForEach(days, id: \.self) { d in
                    Section {
                        Text(Fmt.dayLabel(Calendar.current.date(byAdding: .day, value: d, to: Date()) ?? Date()))
                            .font(.title3.weight(.bold))
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 0))
                    }
                    sections(favs.filter { onDay($0, d) })
                }
            }
        }
    }

    /// Kein Spiel am gewählten Tag: auf den nächsten Tag mit Spielen hinweisen
    @ViewBuilder private var emptyDay: some View {
        Section {
            Text(day == 0 ? "Heute keine Spiele in deinen Wettbewerben." : "An diesem Tag keine Spiele in deinen Wettbewerben.")
                .foregroundColor(Theme.secondary)
            if let next = all.map({ Fmt.dayDiff($0.start) }).filter({ $0 > day }).min() {
                Button("Nächste Spiele: " + Fmt.dayLabel(Calendar.current.date(byAdding: .day, value: next, to: Date()) ?? Date())) {
                    withAnimation { day = next }
                }
            }
        }
    }

    @ViewBuilder private func sections(_ list: [Match]) -> some View {
        ForEach(SportGrouping.groups(list, follows)) { g in
            Section {
                SportGroupHeader(group: g, collapsed: collapsed.contains(g.id)) {
                    withAnimation { if collapsed.contains(g.id) { collapsed.remove(g.id) } else { collapsed.insert(g.id) } }
                }
                if !collapsed.contains(g.id) {
                    ForEach(g.matches) { m in SportGameRow(match: m, follows: follows) }
                }
            }
        }
    }
}

/// Tagesleiste: Gestern · Heute · Morgen · … (+7 Tage)
struct SportDayBar: View {
    @Binding var day: Int

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(-1...7, id: \.self) { d in
                        let on = d == day
                        Button { withAnimation { day = d } } label: {
                            Text(label(d))
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .foregroundColor(on ? .white : .primary)
                                .background(Capsule().fill(on ? Theme.accent : Theme.card))
                        }
                        .buttonStyle(.plain)
                        .id(d)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
            }
            .onAppear { proxy.scrollTo(day, anchor: .center) }
        }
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
        let marked = SportBucket.isMarked(match, follows)
        HStack(spacing: 10) {
            Button { withAnimation { SportFavs.toggleMatch(store, match) } } label: {
                Image(systemName: marked ? "star.fill" : "star")
                    .foregroundColor(marked ? .yellow : Color(UIColor.tertiaryLabel))
                    .frame(width: 28, height: 36)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(marked ? "Spiel nicht mehr merken" : "Spiel merken")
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
    let selection: Binding<SportRoute?>?
    @EnvironmentObject var store: AppStore
    @State private var part = 0       // 0 Spiele · 1 Teams

    var body: some View {
        Group {
            if part == 0 {
                SportGamesList(mode: .favs, selection: selection)
            } else {
                SportFollowView(config: SportFavs.binding(store))
                    .navigationTitle("Favoriten")
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $part) {
                    Text("Spiele").tag(0)
                    Text("Teams").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
            }
        }
    }
}

// MARK: Wettbewerbe

@available(iOS 16, *)
struct SportCompetitionsView: View {
    let selection: Binding<SportRoute?>?
    @EnvironmentObject var store: AppStore
    @ObservedObject private var feed = FeedService.shared
    @State private var query = ""

    private var follows: [SportFollow] { SportFavs.list(store) }

    var body: some View {
        Group {
            if let sel = selection { List(selection: sel) { rows } } else { List { rows } }
        }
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
