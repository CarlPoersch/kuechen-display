import SwiftUI
import Combine
import UniformTypeIdentifiers

// ============================================================
// Startseite: oben das Briefing (Widgets im Raster),
// darunter die Apps als App-Symbole, immer 4 pro Zeile.
// Jeder Bucket ist eine App; Widget und App-Symbol sind pro Gerät einzeln ein-/ausblendbar.
// Ein Tipp aufs Widget öffnet die App.
// Das Raster passt sich der Breite an: iPhone 2 Spalten, iPad hoch 4, iPad quer 6.
// ============================================================
struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @State private var showSettings = false
    @State private var collapsed = false        // große Kopfkarte weggescrollt → schmale Leiste
    @State private var editing = false          // Startseite bearbeiten (wackeln, verschieben)
    @State private var dragging: String?        // Bucket, der gerade gezogen wird
    @ObservedObject private var look = ThemeStore.shared
    @ObservedObject private var night = NightClock.shared   // Standby-Knopf ein/aus

    private var glances: [BucketInstance] {
        store.visibleBuckets.filter { BucketRegistry.kind($0.bucket)?.art == .glance }
    }
    /// App-Symbole auf diesem Gerät
    private var tools: [BucketInstance] { store.appBuckets }
    /// Runde Knöpfe unten rechts (z. B. Gäste-WLAN), auf diesem Gerät eingeblendet
    private var buttons: [BucketInstance] {
        store.visibleBuckets.filter { BucketRegistry.kind($0.bucket)?.art == .button }
    }

    var body: some View {
        NavigationView {
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        BriefingGrid(items: glances, width: geo.size.width - 2 * pad(geo.size.width), dragging: $dragging)
                        if glances.isEmpty {
                            emptyHint
                        }
                        toolsSection
                    }
                    // Neues Farbthema → alle Karten neu zeichnen (sie lesen die Akzentfarbe beim Zeichnen)
                    .id(look.refreshKey)
                    .padding(.horizontal, pad(geo.size.width))
                    .padding(.vertical, 12)
                    // Platz unten für den runden Knopf (rechts) und die Inseln (Timer, Kochen, Fokus) –
                    // sonst liegen die Inseln über der letzten App-Reihe
                    .modifier(BottomClearance(button: !buttons.isEmpty || night.standbyButton))
                    // Liest die Scroll-Position direkt aus UIKit (die SwiftUI-Messung
                    // hat auf dem iPad mit iOS 15 nicht zuverlässig ausgelöst)
                    .background(ScrollOffsetReader { y in
                        let c = y > (look.compactHeader ? 95 : 130)
                        if c != collapsed { collapsed = c }
                    })
                }
                .refreshable { await store.reload() }
                // Große Kopfkarte weggescrollt → schmale Leiste bleibt oben stehen
                .overlay(alignment: .top) {
                    if editing { editBar(pad(geo.size.width)).transition(.move(edge: .top).combined(with: .opacity)) }
                    else if collapsed { compactBar(pad(geo.size.width)).transition(.move(edge: .top).combined(with: .opacity)) }
                }
                // Runde Knöpfe unten rechts (Gäste-WLAN) – im Bearbeiten-Modus ausgeblendet
                .overlay(alignment: .bottomTrailing) {
                    if !editing && (!buttons.isEmpty || night.standbyButton) {
                        FloatingBucketButtons(buttons: buttons)
                            .padding(.trailing, pad(geo.size.width) + 4)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                // Loslassen irgendwo auf der Startseite (zwischen Karten, auf Leisten) beendet das Ziehen.
                // Warum: iOS meldet ein Loslassen ohne Ziel nicht – die Karte blieb sonst ausgegraut.
                .onDrop(of: [UTType.text], delegate: EndDrag(dragging: $dragging, store: store))
                .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
                    // Sicherheitsnetz: länger als 5 Sek. keine Bewegung über der Startseite → Ziehen ist vorbei
                    if dragging != nil && DragWatch.idle > 5 { dragging = nil; store.saveBuckets() }
                }
                .onChange(of: editing) { _ in dragging = nil }
                .animation(.easeOut(duration: 0.2), value: collapsed)
                .animation(.easeOut(duration: 0.2), value: editing)
                .environment(\.homeEditing, editing)
                .environment(\.startHomeEditing, { withAnimation { editing = true } })
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationBarHidden(true)
            .modifier(NewBucketsPrompt())   // „Neu in Hubert“ – einmal je neuem Bucket
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(store) }
    }

    private func pad(_ w: CGFloat) -> CGFloat { w < 600 ? 16 : 24 }

    // Kopf: farbige Karte (Thema aus Einstellungen → Darstellung)
    private var header: some View {
        HeroHeader(name: store.profile?.name.map { firstName($0) }, onSettings: { showSettings = true })
    }

    /// Leiste im Bearbeiten-Modus, wie auf dem iPhone-Home-Bildschirm
    private func editBar(_ pad: CGFloat) -> some View {
        HStack {
            Button { showSettings = true } label: { Label("Hinzufügen", systemImage: "plus") }
            Spacer()
            Text("Ziehen zum Verschieben").font(.subheadline).foregroundColor(Theme.secondary)
            Spacer()
            Button { withAnimation { editing = false }; store.saveBuckets() } label: {
                Text("Fertig").font(.body.weight(.semibold)).foregroundColor(.white)
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .background(Capsule().fill(Theme.accent))
            }
        }
        .padding(.horizontal, pad + 4).padding(.vertical, 10)
        .background(Rectangle().fill(.regularMaterial).ignoresSafeArea(edges: .top))
    }

    /// Schmale Leiste: Uhr, Datum, Einstellungen
    private func compactBar(_ pad: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 12) {
                Text(ctx.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    .font(.system(size: 24, weight: .semibold)).monospacedDigit()
                Text(ctx.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: "de_DE"))))
                    .font(.subheadline.weight(.medium)).opacity(0.9)
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape.fill").font(.system(size: 15, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(look.current.onHeaderFill))
                }
                .accessibilityLabel("Einstellungen")
            }
            .foregroundColor(look.current.onHeader)
            .padding(.horizontal, pad + 6).padding(.vertical, 10)
            .background(look.current.gradient.ignoresSafeArea(edges: .top))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        }
    }

    private var emptyHint: some View {
        Button { showSettings = true } label: {
            Label("Buckets hinzufügen", systemImage: "plus.circle.fill")
                .frame(maxWidth: .infinity).padding()
                .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.card))
        }
    }

    @ViewBuilder private var toolsSection: some View {
        if !tools.isEmpty {
            Text("APPS").font(.footnote.weight(.semibold)).foregroundColor(Theme.secondary).padding(.top, 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 18) {
                ForEach(tools) { inst in
                    if let kind = BucketRegistry.kind(inst.bucket) {
                        ToolIcon(instance: inst, kind: kind)
                            .disabled(editing)
                            .overlay(alignment: .topLeading) {
                                // Minus: Hat der Bucket ein Widget, verschwindet nur das Symbol hier; sonst ganz entfernen
                                if editing {
                                    RemoveBadge {
                                        if kind.hasWidget { store.setApp(inst.id, false) } else { store.removeBucket(id: inst.id) }
                                    }
                                    .offset(x: 2, y: -6)
                                }
                            }
                            .modifier(Wiggle(on: editing))
                            .contextMenu(editing ? nil : ContextMenu {
                                Button { afterMenu { withAnimation { editing = true } } } label: { Label("Startseite bearbeiten", systemImage: "square.grid.2x2") }
                                if kind.hasWidget && store.hiddenHere.contains(inst.id) {
                                    Button { let id = inst.id; afterMenu { withAnimation { store.setHidden(id, false) } } } label: { Label("Widget zeigen", systemImage: "rectangle.on.rectangle") }
                                }
                                Button { let id = inst.id; afterMenu { withAnimation { store.setApp(id, false) } } } label: { Label("Symbol auf diesem " + AppStore.deviceName + " ausblenden", systemImage: "eye.slash") }
                                Button(role: .destructive) { let id = inst.id; afterMenu { withAnimation { store.removeBucket(id: id) } } } label: { Label("Entfernen", systemImage: "trash") }
                            })
                            // Kein Wechsel in den Bearbeiten-Modus beim Ziehen: Das entfernte das Kontextmenü,
                            // während es noch offen war → Absturz.
                            .opacity(dragging == inst.id ? 0.3 : 1)
                            // Beim Ziehen hebt sich nur das abgerundete Symbol ab – wie auf dem iPhone-Home-Bildschirm
                            .onDrag({ dragging = inst.id; DragWatch.ping(); return NSItemProvider(object: inst.id as NSString) },
                                    preview: { AppIconTile(kind: kind).contentShape(.dragPreview, RoundedRectangle(cornerRadius: 16, style: .continuous)) })
                            .onDrop(of: [UTType.text], delegate: BucketDrop(target: inst.id, dragging: $dragging, store: store))
                    }
                }
            }
        }
    }

    private func greeting(_ d: Date) -> String {
        let h = Calendar.current.component(.hour, from: d)
        return h < 5 ? "Gute Nacht" : h < 11 ? "Guten Morgen" : h < 18 ? "Guten Tag" : "Guten Abend"
    }
    private func firstName(_ n: String) -> String { n.split(separator: " ").first.map(String.init) ?? n }
}

/// Meldet, wie weit die umgebende Scrollfläche gescrollt ist (0 = ganz oben).
/// Sucht dazu die echte UIScrollView und beobachtet deren Position.
struct ScrollOffsetReader: UIViewRepresentable {
    let onChange: (CGFloat) -> Void

    func makeUIView(context: Context) -> Reader { let v = Reader(); v.onChange = onChange; return v }
    func updateUIView(_ v: Reader, context: Context) { v.onChange = onChange }

    final class Reader: UIView {
        var onChange: ((CGFloat) -> Void)?
        private var observation: NSKeyValueObservation?

        override func didMoveToWindow() { super.didMoveToWindow(); attach() }
        override func layoutSubviews() { super.layoutSubviews(); attach() }

        private func attach() {
            guard observation == nil, window != nil else { return }
            var v = superview
            while let s = v, !(s is UIScrollView) { v = s.superview }
            guard let scroll = v as? UIScrollView else { return }
            observation = scroll.observe(\.contentOffset, options: [.initial, .new]) { [weak self] sv, _ in
                let y = sv.contentOffset.y + sv.adjustedContentInset.top
                DispatchQueue.main.async { self?.onChange?(y) }
            }
        }
    }
}

/// App-Symbol, das seine App öffnet (unsichtbarer Link, per Knopf ausgelöst – wie bei den Karten)
struct ToolIcon: View {
    let instance: BucketInstance
    let kind: BucketKind
    @State private var open = false
    var body: some View {
        Button { if kind.detail != nil { open = true } } label: {
            AppIcon(kind: kind, title: instance.config["title"]?.string.flatMap { $0.isEmpty ? nil : $0 })
        }
            .buttonStyle(.plain)
            .modifier(BucketOpener(open: $open, instance: instance, kind: kind))
    }
}

/// App-Symbol im Stil des Home-Bildschirms
struct AppIcon: View {
    let kind: BucketKind
    var title: String? = nil      // eigener Name aus den Einstellungen
    var body: some View {
        VStack(spacing: 6) {
            AppIconTile(kind: kind)
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            Text(title ?? kind.name).font(.caption).lineLimit(1)
        }
    }
}

/// Nur das abgerundete Symbol (auch Vorschau beim Ziehen)
struct AppIconTile: View {
    let kind: BucketKind
    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: 30, weight: .medium)).foregroundColor(.white)
            .frame(width: 68, height: 68)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [kind.tint.opacity(0.85), kind.tint], startPoint: .top, endPoint: .bottom)))
    }
}

// MARK: Briefing-Raster

/// Ordnet Buckets in Reihen: Klein = 1 Einheit, Mittel = 2, Groß = ganze Breite.
/// Warum eigenes Raster: SwiftUI auf iOS 15 kann Kacheln nicht über mehrere Spalten spannen.
struct BriefingGrid: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.homeEditing) private var editing
    @Environment(\.startHomeEditing) private var startEditing
    let items: [BucketInstance]
    let width: CGFloat
    @Binding var dragging: String?
    private let gap: CGFloat = 14

    private var columns: Int { width < 560 ? 2 : (width < 1000 ? 4 : 6) }

    private func span(_ s: BucketSize) -> Int {
        switch s {
        case .s: return columns == 6 ? 2 : 1
        case .m: return columns == 6 ? 3 : 2
        case .l: return columns
        }
    }

    private var rows: [[BucketInstance]] {
        var out: [[BucketInstance]] = []; var cur: [BucketInstance] = []; var used = 0
        for it in items {
            let sp = min(span(it.size), columns)
            if used + sp > columns, !cur.isEmpty { out.append(cur); cur = []; used = 0 }
            cur.append(it); used += sp
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: gap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                // Füllt eine Reihe nicht die ganze Breite, werden ihre Karten anteilig breiter.
                // Warum: Jede Reihe endet bündig rechts → das Briefing bleibt ein Rechteck.
                let total = CGFloat(row.reduce(0) { $0 + min(span($1.size), columns) })
                let free = max(0, width - gap * CGFloat(row.count - 1))   // beim ersten Messen kann die Breite 0 sein
                HStack(alignment: .top, spacing: gap) {
                    ForEach(row) { it in
                        let w = free * CGFloat(min(span(it.size), columns)) / total
                        BucketCard(instance: it)
                            // Höchstens so viel Platz wie die Größe erlaubt – die Karte selbst ist nur so hoch wie ihr Inhalt
                            .environment(\.glanceSpace, CGSize(width: max(0, w - 32), height: contentCap(it.size)))
                            .frame(width: w)
                            .opacity(dragging == it.id ? 0.4 : 1)
                            // Im Bearbeiten-Modus: Karte ziehen und auf einer anderen loslassen
                            // Kein startEditing() beim Ziehen – siehe ToolIcon (Absturz mit offenem Kontextmenü)
                            .onDrag { dragging = it.id; DragWatch.ping(); return NSItemProvider(object: it.id as NSString) }
                            .onDrop(of: [UTType.text], delegate: BucketDrop(target: it.id, dragging: $dragging, store: store))
                    }
                }
                // Karten einer Reihe gleich hoch (die höchste bestimmt), aber nie höher als ihr Inhalt
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Größte Inhaltshöhe je Größe (Karte 170/240/340 pt minus Rand und Kopf).
    /// Groß: bis zu 6 Einträge · Mittel: 3 · Klein: einer. Wer weniger zeigt, wird entsprechend kleiner.
    private func contentCap(_ size: BucketSize) -> CGFloat {
        switch size { case .s: return 100; case .m: return 170; case .l: return 270 }
    }
}

/// Widget mit Kopfzeile. Ein Tipp öffnet die App (Detailansicht).
/// Hat das Widget eigene antippbare Einträge (Fahrten, Filme, Einkaufsliste …), öffnen die ihr Ziel
/// direkt und der Kopf („Alle ›“) die App. Warum nicht die ganze Fläche: Ein Tipp-Erkenner um die
/// Karte fängt auf iOS 15 auch Tipper auf Menüs und Eingabefelder darin ab.
/// Der Regler-Knopf (oder lange drücken) öffnet die Einstellungen direkt hier.
struct BucketCard: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.glanceSpace) private var space
    @Environment(\.homeEditing) private var homeEditing
    @Environment(\.startHomeEditing) private var startHomeEditing
    let instance: BucketInstance
    @ObservedObject private var modes = BucketModes.shared
    @State private var editing = false
    @State private var open = false   // Details geöffnet

    var body: some View {
        if let kind = BucketRegistry.kind(instance.bucket) {
            VStack(alignment: .leading, spacing: 10) {
                head(kind)
                content(kind)
            }
            .disabled(homeEditing)   // beim Bearbeiten nichts öffnen
            // Unsichtbarer Link, nur per Knopf ausgelöst. Warum: Ein sichtbarer Link um die Karte
            // fängt auf iOS 15 auch Tipper auf Menüs darin ab (ÖPNV-Auswahl öffnete die Details).
            .modifier(BucketOpener(open: $open, instance: instance, kind: kind))
            .environment(\.bucketId, instance.id)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.card))
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
            .overlay(alignment: .topLeading) {
                if homeEditing { RemoveBadge { store.removeBucket(id: instance.id) }.offset(x: -8, y: -8) }
            }
            .modifier(Wiggle(on: homeEditing))
            .contextMenu(homeEditing ? nil : ContextMenu {
                Button { afterMenu { editing = true } } label: { Label("Anpassen", systemImage: "slider.horizontal.3") }
                Button { afterMenu { startHomeEditing() } } label: { Label("Startseite bearbeiten", systemImage: "square.grid.2x2") }
                if kind.hasApp && !store.appsHere.contains(instance.id) {
                    Button { let id = instance.id; afterMenu { withAnimation { store.setApp(id, true) } } } label: { Label("Als App-Symbol zeigen", systemImage: "app.badge") }
                }
                Button { let id = instance.id; afterMenu { withAnimation { store.setHidden(id, true) } } } label: { Label("Widget auf diesem " + AppStore.deviceName + " ausblenden", systemImage: "eye.slash") }
                Button(role: .destructive) { let id = instance.id; afterMenu { withAnimation { store.removeBucket(id: id) } } } label: { Label("Entfernen", systemImage: "trash") }
            })
            .environment(\.editBucket, { editing = true })
            .environment(\.openBucketDetail, { open = true })
            .sheet(isPresented: $editing) { BucketEditSheet(bucketId: instance.id).environmentObject(store) }
        }
    }

    @ViewBuilder private func head(_ kind: BucketKind) -> some View {
        if kind.modes.isEmpty { plainHead(kind) } else { modeHead(kind) }
    }

    /// Kopf mit Umschalter: Der Titel ist ein Menü (Einkauf ⌄ → Vorrat). Menü und „Alle ›“ liegen
    /// bewusst nebeneinander statt ineinander – ein Menü in einem Knopf fängt auf iOS 15 die Tipper ab.
    @ViewBuilder private func modeHead(_ kind: BucketKind) -> some View {
        let current = modes.mode(instance.id, kind: kind) ?? kind.modes[0]
        HStack(spacing: 10) {
            Menu {
                Picker("Ansicht", selection: Binding(get: { current.id },
                                                     set: { v in withAnimation(.easeOut(duration: 0.2)) { modes.set(instance.id, v) } })) {
                    ForEach(kind.modes) { Label($0.name, systemImage: $0.symbol).tag($0.id) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: current.symbol).foregroundColor(kind.tint)
                    Text(current.name.uppercased())
                        .font(.caption.weight(.semibold)).foregroundColor(Theme.secondary).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundColor(Theme.secondary)
                }
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Ansicht: \(current.name)")
            Spacer(minLength: 0)
            if kind.detail != nil {
                Button { open = true } label: {
                    HStack(spacing: 6) {
                        Text("Alle").font(.subheadline).foregroundColor(Theme.accent)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(Theme.accent)
                    }
                    .frame(minHeight: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            editButton
        }
    }

    private var editButton: some View {
        Button { editing = true } label: {
            Image(systemName: "slider.horizontal.3").font(.subheadline.weight(.semibold)).foregroundColor(Theme.secondary)
                .frame(width: 28, height: 22)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Anpassen")
    }

    @ViewBuilder private func plainHead(_ kind: BucketKind) -> some View {
        HStack(spacing: 10) {
            let row = HStack(spacing: 6) {
                Image(systemName: kind.symbol).foregroundColor(kind.tint)
                // Eigener Name aus den Einstellungen (z. B. zwei Termine-Karten „Familie“ und „Arbeit“)
                Text((instance.config["title"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? kind.name).uppercased())
                    .font(.caption.weight(.semibold)).foregroundColor(Theme.secondary).lineLimit(1)
                Spacer(minLength: 0)
                if kind.detail != nil {
                    Text("Alle").font(.subheadline).foregroundColor(Theme.accent)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(Theme.accent)
                }
            }
            .contentShape(Rectangle())
            if kind.detail != nil {
                Button { open = true } label: { row }.buttonStyle(.plain)
            } else {
                row
            }
            // Immer da: auch ohne eigene Einstellungen gibt es Name, Größe und „Auf diesem Gerät zeigen“
            editButton
        }
    }

    /// Inhalt nur so hoch wie nötig (höchstens `glanceSpace.height`, vom Raster gesetzt).
    /// Warum nicht mehr GeometryReader: Der nahm immer die volle Höhe → leere Flächen in den Karten.
    @ViewBuilder private func content(_ kind: BucketKind) -> some View {
        let inner = kind.glance(instance, instance.size)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: space.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
        if kind.detail != nil && !kind.itemLinks {
            Button { open = true } label: { inner }.buttonStyle(.plain)
        } else {
            inner
        }
    }
}

/// Öffnet einen Bucket: eigenständige Apps (z. B. Sport, ab iOS 16) im Vollbild, alle anderen
/// über einen unsichtbaren Link (ohne Fläche: kein Tipper kann ihn treffen) wie bisher.
struct BucketOpener: ViewModifier {
    @EnvironmentObject var store: AppStore
    @Binding var open: Bool
    let instance: BucketInstance
    let kind: BucketKind

    func body(content: Content) -> some View {
        if #available(iOS 16, *) {
            if let app = kind.app {
                content.fullScreenCover(isPresented: $open) {
                    app(instance).environmentObject(store)
                }
            } else {
                link(content)
            }
        } else {
            link(content)
        }
    }

    private func link(_ content: Content) -> some View {
        content.background(
            NavigationLink(isActive: $open) { BucketDetailHost(instance: instance, kind: kind) } label: { EmptyView() }
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .hidden()
        )
    }
}

/// Detailansicht mit "Anpassen"-Knopf oben rechts
struct BucketDetailHost: View {
    @EnvironmentObject var store: AppStore
    let instance: BucketInstance
    let kind: BucketKind
    @State private var editing = false

    /// Immer die aktuelle Fassung (nach dem Anpassen sofort sichtbar)
    private var current: BucketInstance { store.buckets.first { $0.id == instance.id } ?? instance }

    var body: some View {
        (kind.detail?(current) ?? AnyView(EmptyView()))
            .navigationTitle(kind.name)
            .navigationBarHidden(false)
            .environment(\.bucketId, instance.id)
            .environment(\.editBucket, { editing = true })
            .toolbar {
                // Immer da – auch ohne eigene Einstellungen (Name, Größe, Sichtbarkeit)
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { editing = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Anpassen")
                }
            }
            .sheet(isPresented: $editing) { BucketEditSheet(bucketId: instance.id).environmentObject(store) }
    }
}

/// Bucket-Einstellungen als Blatt mit "Fertig"
struct BucketEditSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let bucketId: String
    var body: some View {
        NavigationView {
            BucketEditView(bucketId: bucketId)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: Startseite bearbeiten

/// Leichtes Wackeln wie beim iPhone-Home-Bildschirm
struct Wiggle: ViewModifier {
    let on: Bool
    @State private var phase = false
    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(on ? (phase ? 0.8 : -0.8) : 0))
            .animation(on ? .easeInOut(duration: 0.14).repeatForever(autoreverses: true) : .easeOut(duration: 0.1), value: phase)
            .onAppear { if on { phase = true } }
            .onChange(of: on) { v in phase = v }
    }
}

/// Graues Minus oben links zum Entfernen
struct RemoveBadge: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "minus").font(.system(size: 13, weight: .bold)).foregroundColor(.primary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(.regularMaterial))
                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Entfernen")
    }
}

/// Beim Darüberziehen rückt der gezogene Bucket an diese Stelle
struct BucketDrop: DropDelegate {
    let target: String
    @Binding var dragging: String?
    let store: AppStore

    func dropEntered(info: DropInfo) {
        DragWatch.ping()
        guard let id = dragging, id != target else { return }
        withAnimation(.easeInOut(duration: 0.2)) { store.moveBucket(id, to: target) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DragWatch.ping(); return DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        store.saveBuckets()
        return true
    }
}

/// Loslassen neben den Karten: Ziehen beenden und die neue Reihenfolge sichern
struct EndDrag: DropDelegate {
    @Binding var dragging: String?
    let store: AppStore

    func dropUpdated(info: DropInfo) -> DropProposal? { DragWatch.ping(); return DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        guard dragging != nil else { return false }
        dragging = nil
        store.saveBuckets()
        return true
    }
}

/// Merkt sich, wann zuletzt über der Startseite gezogen wurde
enum DragWatch {
    private static var last = Date.distantPast
    static func ping() { last = Date() }
    static var idle: TimeInterval { Date().timeIntervalSince(last) }
}

/// Aktion erst ausführen, wenn das Kontextmenü zu ist.
/// Warum: Entfernt oder verändert man die Karte, während das Menü noch zugeht, stürzt UIKit ab
/// (die Menü-Vorschau zeigt auf eine Ansicht, die es nicht mehr gibt).
func afterMenu(_ action: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: action)
}

/// Runde Knöpfe unten rechts. Eigene Ansicht, damit nur sie (nicht die ganze Startseite)
/// auf laufende Timer/Kochen reagiert: Auf dem iPhone rutschen sie dann über die Kapseln.
struct FloatingBucketButtons: View {
    let buttons: [BucketInstance]
    @ObservedObject private var night = NightClock.shared
    @ObservedObject private var session = CookSession.shared
    @ObservedObject private var center = TimerCenter.shared
    @ObservedObject private var focus = FocusCenter.shared

    private var lift: CGFloat {
        let active = (session.recipe != nil && !session.presented) || !center.timers.isEmpty || focus.state.active
        return UIDevice.current.userInterfaceIdiom == .phone && active ? 64 : 0
    }

    var body: some View {
        VStack(spacing: 14) {
            if night.standbyButton { StandbyButton() }
            ForEach(buttons) { inst in
                if inst.bucket == GuestWifiBucket.kind.id { GuestWifiButton(instance: inst) }
            }
        }
        .padding(.bottom, 16 + lift)
        .animation(.easeOut(duration: 0.2), value: lift)
    }
}


/// Abstand unten auf der Startseite: Knopf unten rechts und/oder Inseln unten in der Mitte.
/// Eigener Modifier, damit nur er (nicht die ganze Startseite) bei laufenden Timern neu rechnet.
struct BottomClearance: ViewModifier {
    let button: Bool
    @ObservedObject private var timers = TimerCenter.shared
    @ObservedObject private var cook = CookSession.shared
    @ObservedObject private var focus = FocusCenter.shared

    func body(content: Content) -> some View {
        let islands = !timers.timers.isEmpty || focus.state.active || (cook.recipe != nil && !cook.presented)
        content.padding(.bottom, islands ? 84 : button ? 72 : 0)
    }
}
