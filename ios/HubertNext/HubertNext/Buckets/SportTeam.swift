import SwiftUI

// ============================================================
// Sport-App Etappe 3: Team- und Wettbewerbsseiten (wie Flashscore)
// Teamseite: Ergebnisse · Spielplan (ganze Saison) · Tabelle · Kader
// Wettbewerbsseite: Spiele nach Datum (Spieltermine blockweise) · Tabelle
// Design: docs/specs/2026-11-29-sport-app-etappe3-design.md
// ============================================================

private enum SportDates {
    static let day: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EE, dd.MM."; return f
    }()
    static let month: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "LLLL yyyy"; return f
    }()
}

/// Auswahl-Chip (Wettbewerb)
private struct SportChip: View {
    let title: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(on ? Theme.accent : Color(UIColor.secondarySystemFill)))
                .foregroundColor(on ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: Teamseite

@available(iOS 16, *)
struct SportTeamView: View {
    let league: String     // Wettbewerb, aus dem man kommt (Katalog-ID)
    let team: String       // Team-ID (HockeyWeb: Name)
    let name: String

    @EnvironmentObject var store: AppStore
    @ObservedObject private var feed = FeedService.shared
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var tab: Tab = .results
    @State private var comp: String?
    @State private var tableMode = 0

    enum Tab: Hashable { case results, fixtures, table, squad }

    private var sport: String { SportBucket.sport(of: league) }
    private var nat: Bool { SportBucket.natLeagues.contains(league) }
    private var follows: [SportFollow] { SportFavs.list(store) }
    private var side: Match.Side {
        Match.Side(n: name, id: team, full: name, c: nil, score: nil, win: nil, sets: nil, tb: nil, r: nil)
    }
    /// Wettbewerbe des Teams: wie beim Folgen gespeichert, sonst Liga + Pokal + Europapokal
    private var leagues: [String] {
        if let f = follows.first(where: { !$0.isLeague && $0.kind != "match" && $0.matches(side) }), !f.leagues.isEmpty { return f.leagues }
        return SportBucket.defaultLeagues(team: league, nat: nat)
    }
    private var key: String { FeedService.teamKey(leagues, team) }
    private var page: TeamPage? { feed.teamPages[key] }
    /// Tabelle: nur die des ersten Wettbewerbs mit Tabelle (Europapokal-Tabellen laden die Form aller Teams – zu viele Abrufe)
    private var tableLeague: String? {
        let cands = [league] + leagues
        return cands.first { ($0.hasPrefix("soccer/") && !$0.contains("pokal") && !SportBucket.intlLeagues.contains($0) && !nat) || $0.hasPrefix("hw/") }
    }
    private var table: LeagueTable? {
        guard let l = tableLeague, let t = feed.tables[l], !t.isEmpty, t.row(team) != nil else { return nil }
        return t
    }
    private var follow: SportFollow {
        SportFollow(kind: nat ? "nat" : "team", ref: team, name: name, sport: sport, emoji: SportBucket.emoji[sport] ?? "🏆",
                    sub: (SportBucket.sportName[sport] ?? "") + " · " + (nat ? "Nationalmannschaft" : SportBucket.leagueName(league)),
                    leagues: leagues)
    }

    private var tabs: [Tab] {
        var out: [Tab] = [.results, .fixtures]
        if table != nil { out.append(.table) }
        if !(page?.squad.isEmpty ?? true) { out.append(.squad) }
        return out
    }
    private var current: Tab { tabs.contains(tab) ? tab : .results }

    /// Wettbewerbe, in denen das Team Spiele hat (Reihenfolge wie gespeichert)
    private var comps: [String] {
        let have = Set((page?.matches ?? []).compactMap(\.L))
        return leagues.filter { have.contains($0) }
    }
    private func filtered(_ list: [Match]) -> [Match] {
        guard let c = comp, comps.contains(c) else { return list }
        return list.filter { $0.L == c }
    }

    var body: some View {
        List {
            Section { header.listRowBackground(Color.clear) }
            Picker("", selection: $tab) {
                ForEach(tabs, id: \.self) { Text(title($0)).tag($0) }
            }
            .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())

            if page == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            } else {
                switch current {
                case .results: gameList(past: true)
                case .fixtures: gameList(past: false)
                case .table: tableSection
                case .squad: squadSections
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshing(id: key, every: { FeedService.shared.teamInterval(key) }) {
            await FeedService.shared.loadTeam(leagues: leagues, team: team)
            await SportLogos.shared.load(leagues)
            if let l = tableLeague { await FeedService.shared.loadTable(l) }
        }
    }

    private func title(_ t: Tab) -> String {
        switch t {
        case .results: return "Ergebnisse"
        case .fixtures: return "Spielplan"
        case .table: return "Tabelle"
        case .squad: return "Kader"
        }
    }

    // MARK: Kopf

    private var header: some View {
        let fav = SportFavs.isTeam(follows, side)
        return VStack(spacing: 8) {
            TeamLogo(league: league, side: side, size: 72)
            HStack(spacing: 6) {
                Text(name).font(.title2.weight(.bold)).multilineTextAlignment(.center)
                Button { withAnimation { SportFavs.toggleTeam(store, follow: follow, side: side) } } label: {
                    Image(systemName: fav ? "star.fill" : "star")
                        .foregroundColor(fav ? .yellow : Color(UIColor.tertiaryLabel))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(fav ? "Nicht mehr folgen" : "Folgen")
            }
            if let t = table, let r = t.row(team) {
                HStack(spacing: 8) {
                    Text("\(r.p). Platz · \(SportBucket.leagueName(t.l))").font(.subheadline).foregroundColor(Theme.secondary)
                    if let f = t.form[r.id], !f.isEmpty { FormDots(form: f, size: 15) }
                }
            } else {
                Text((SportBucket.sportName[sport] ?? "") + " · " + SportBucket.leagueName(league))
                    .font(.subheadline).foregroundColor(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    // MARK: Ergebnisse und Spielplan

    @ViewBuilder private func gameList(past: Bool) -> some View {
        let all = page?.matches ?? []
        let list = filtered(all.filter { past ? $0.state == "post" : $0.state != "post" })
            .sorted { past ? $0.start > $1.start : $0.start < $1.start }
        if comps.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    SportChip(title: "Alle", on: comp == nil) { withAnimation { comp = nil } }
                    ForEach(comps, id: \.self) { c in
                        SportChip(title: SportBucket.leagueName(c), on: comp == c) { withAnimation { comp = c } }
                    }
                }
                .padding(.vertical, 2)
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }
        if list.isEmpty {
            Section { Text(past ? "Noch keine Ergebnisse in dieser Saison." : "Keine weiteren Spiele angesetzt.").foregroundColor(Theme.secondary) }
        }
        // Nach Monat gruppiert, darin je Spiel Datum und Wettbewerb
        let months = list.reduce(into: [String]()) { out, m in
            let k = SportDates.month.string(from: m.start)
            if out.last != k { out.append(k) }
        }
        ForEach(months, id: \.self) { mo in
            Section(header: Text(mo)) {
                ForEach(list.filter { SportDates.month.string(from: $0.start) == mo }) { m in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(SportDates.day.string(from: m.start) + " · " + SportBucket.leagueName(m.L ?? league))
                            .font(.caption).foregroundColor(Theme.secondary)
                        SportGameRow(match: m, follows: follows)
                    }
                }
            }
        }
    }

    // MARK: Tabelle

    @ViewBuilder private var tableSection: some View {
        if let t = table, let g = t.group(with: team) {
            if !t.form.isEmpty {
                Picker("", selection: $tableMode) { Text("Gesamt").tag(0); Text("Form").tag(1) }
                    .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            TableSection(table: t, group: g, title: g.n ?? SportBucket.leagueName(t.l), highlight: [team],
                         favs: SportBucket.favTeams(follows), wide: hSize == .regular, formView: tableMode == 1)
        }
    }

    // MARK: Kader

    @ViewBuilder private var squadSections: some View {
        let squad = page?.squad ?? []
        let groups = squad.reduce(into: [String]()) { out, p in if !out.contains(p.g) { out.append(p.g) } }
        ForEach(groups, id: \.self) { g in
            Section(header: Text(g)) {
                ForEach(squad.filter { $0.g == g }) { p in
                    HStack(spacing: 10) {
                        Text(p.nr ?? "").font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundColor(Theme.secondary).frame(width: 28, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.n)
                            if let c = p.c { Text(c).font(.caption).foregroundColor(Theme.secondary) }
                        }
                        Spacer(minLength: 4)
                        if let a = p.age { Text("\(a) J.").font(.subheadline.monospacedDigit()).foregroundColor(Theme.secondary) }
                    }
                }
            }
        }
    }
}

// MARK: Wettbewerbsseite

@available(iOS 16, *)
struct SportLeagueView: View {
    let league: String
    @EnvironmentObject var store: AppStore
    @ObservedObject private var feed = FeedService.shared
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var tab = 0
    @State private var lo: Int?
    @State private var hi: Int?

    private var follows: [SportFollow] { SportFavs.list(store) }
    private var catalogEntry: (SportCatalog, SportCatalog.League)? {
        for s in feed.catalog { if let l = s.leagues.first(where: { $0.id == league }) { return (s, l) } }
        return nil
    }
    /// Tennis und Formel 1 haben keinen Spielkalender – dort wie bisher gestern bis +7 Tage
    private var usesCalendar: Bool { !league.hasPrefix("tennis/") && league != "f1" }
    private var canTable: Bool { league.hasPrefix("soccer/") || league.hasPrefix("hw/") }
    private var table: LeagueTable? { feed.tables[league].flatMap { $0.isEmpty ? nil : $0 } }
    private var days: [String]? { feed.calendars[league] }

    /// Sichtbare Spieltermine: ab dem letzten vor heute, je 5 weitere per Knopf
    private func window(_ d: [String]) -> Range<Int> {
        let today = FeedService.ymd(Date())
        let i0 = d.firstIndex { $0 >= today } ?? d.count
        let a = lo ?? max(0, i0 - 1), b = hi ?? min(d.count, i0 + 4)
        return min(a, d.count)..<max(min(b, d.count), min(a, d.count))
    }
    private var windowKey: String {
        guard let d = days else { return league }
        let w = window(d)
        return league + ":\(w.lowerBound)-\(w.upperBound)"
    }

    var body: some View {
        let on = SportFavs.isLeague(follows, league)
        List {
            if canTable && table != nil {
                Picker("", selection: $tab) { Text("Spiele").tag(0); Text("Tabelle").tag(1) }
                    .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if tab == 1, let t = table {
                tableSections(t)
            } else if usesCalendar {
                calendarGames
            } else {
                weekGames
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
        .refreshing(id: windowKey, every: { usesCalendar ? 60 : FeedService.shared.sportInterval(FeedService.key([league])) }) {
            await load()
        }
    }

    private func load() async {
        let feed = FeedService.shared
        await SportLogos.shared.load([league])
        guard usesCalendar else { await feed.loadSport(leagues: [league]); return }
        await feed.loadCalendar(league)
        // Je Spieltermin ein Abruf; vergangene Tage lädt der Feed nur einmal am Tag neu
        if let d = feed.calendars[league] {
            for k in d[window(d)] { if let date = FeedService.date(ymd: k) { await feed.loadDayFeed(leagues: [league], date: date) } }
        }
        if canTable { await feed.loadTable(league) }
    }

    // MARK: Spiele nach Spieltermin

    @ViewBuilder private var calendarGames: some View {
        if let d = days {
            let w = window(d)
            let all = Set(d)
            if d.isEmpty {
                Section { Text("Keine Spieltermine gefunden.").foregroundColor(Theme.secondary) }
            }
            if w.lowerBound > 0 {
                Section {
                    Button { withAnimation { lo = max(0, w.lowerBound - 5); hi = w.upperBound } } label: {
                        Label("Frühere Spiele", systemImage: "chevron.up")
                    }
                }
            }
            ForEach(Array(d[w]), id: \.self) { k in
                let date = FeedService.date(ymd: k) ?? Date()
                Section(header: Text(Fmt.dayLabel(date))) {
                    if let list = feed.dayFeeds[feed.dayKey([league], date)] {
                        // US-Ligen: Spiele nach Mitternacht (deutsche Zeit) stehen beim Termin davor
                        let ms = list.filter { m in
                            let own = FeedService.ymd(m.start)
                            return own == k || (!all.contains(own) && FeedService.ymd(m.start.addingTimeInterval(-86400)) == k)
                        }.sorted { $0.start < $1.start }
                        if ms.isEmpty { Text("Keine Spiele").foregroundColor(Theme.secondary) }
                        ForEach(ms) { m in SportGameRow(match: m, follows: follows) }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
            }
            if w.upperBound < d.count {
                Section {
                    Button { withAnimation { lo = w.lowerBound; hi = min(d.count, w.upperBound + 5) } } label: {
                        Label("Weitere Spiele", systemImage: "chevron.down")
                    }
                }
            }
        } else {
            Section { ProgressView().frame(maxWidth: .infinity) }
        }
    }

    // MARK: Tennis, Formel 1: gestern bis +7 Tage (wie bisher)

    @ViewBuilder private var weekGames: some View {
        let key = FeedService.key([league])
        let matches = feed.sportFeeds[key]?.matches ?? []
        if feed.sportFeeds[key] == nil {
            Section { ProgressView().frame(maxWidth: .infinity) }
        } else if matches.isEmpty {
            Section { Text("Zwischen gestern und nächster Woche keine Spiele.").foregroundColor(Theme.secondary) }
        }
        let dd = Array(Set(matches.map { Fmt.dayDiff($0.start) })).sorted()
        ForEach(dd, id: \.self) { d in
            Section(header: Text(Fmt.dayLabel(Calendar.current.date(byAdding: .day, value: d, to: Date()) ?? Date()))) {
                ForEach(matches.filter { Fmt.dayDiff($0.start) == d }.sorted { $0.start < $1.start }) { m in
                    SportGameRow(match: m, follows: follows)
                }
            }
        }
    }

    // MARK: Tabelle

    @ViewBuilder private func tableSections(_ t: LeagueTable) -> some View {
        let favs = SportBucket.favTeams(follows)
        ForEach(Array(t.groups.enumerated()), id: \.offset) { _, g in
            TableSection(table: t, group: g, title: g.n ?? SportBucket.leagueName(league), favs: favs, wide: hSize == .regular)
        }
    }
}
