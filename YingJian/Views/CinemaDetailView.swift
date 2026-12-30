import SwiftUI
import MovieTrackerCore

/// 一家影院：概况、常看的制式和影厅、在这里看过的片；右上角可以改名、并入别的影院、设置城市
struct CinemaDetailView: View {
    let zoom: Namespace.ID

    @Environment(MovieStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.usesUnifiedTopBar) private var usesUnifiedTopBar
    @Environment(MainNavigation.self) private var navigation
    /// 改名、合并或修改城市后，详情跟随保存后的分店。
    @State private var cinema: CinemaID
    @State private var locationSite: CinemaSite?

    enum Sheet: String, Identifiable {
        case rename, merge, region
        var id: String { rawValue }
    }

    init(cinema: CinemaID, zoom: Namespace.ID) {
        _cinema = State(initialValue: cinema)
        self.zoom = zoom
    }

    private var wide: Bool { sizeClass == .regular }

    var body: some View {
        @Bindable var navigation = navigation
        let library = store.library
        let records = library.records(atCinema: cinema)
        Group {
            if let summary = library.cinemaSummary(for: cinema) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        header(summary)
                        if !summary.region.isEmpty && !summary.isUnknown {
                            let site = CinemaSite(city: cinema.city, name: cinema.name, visits: summary.visits)
                            Button {
                                locationSite = site
                            } label: {
                                Label("查看或校正影院位置", systemImage: "map")
                            }
                        }
                        stats(summary, records: records)
                        tags(records)
                        films(records, library: library)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                    .frame(maxWidth: 1100)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ContentUnavailableView("这家影院已经没有记录", systemImage: "popcorn", description: Text("可能已经改名或并入了别的影院"))
            }
        }
        .background(Palette.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !usesUnifiedTopBar {
                ToolbarItem(placement: .topBarTrailing) {
                    CinemaMenu(sheet: $navigation.cinemaSheet)
                        .disabled(records.isEmpty)
                }
            }
        }
        .onChange(of: records.isEmpty, initial: true) { _, empty in
            navigation.canEditCinema = !empty
        }
        .sheet(item: $locationSite) { site in
            CinemaLocationSheet(site: site, center: nil)
                .environment(store)
                .task { await store.cinemaLocator.locate([site], center: nil, store: store) }
        }
        .sheet(item: $navigation.cinemaSheet) { sheet in
            Group {
                switch sheet {
                case .rename: CinemaRenameSheet(cinema: cinema) { cinema = $0 }
                case .merge: CinemaMergeSheet(cinema: cinema) { cinema = $0 }
                case .region: CinemaRegionSheet(cinema: cinema) { cinema = $0 }
                }
            }
            .environment(store)
        }
    }

    // MARK: - 头部

    private func header(_ c: CinemaSummary) -> some View {
        HStack(alignment: .center, spacing: 16) {
            ChainBadge(chain: c.chain, size: 60, date: c.lastDate)
            VStack(alignment: .leading, spacing: 8) {
                Text(c.displayName)
                    .font(.system(size: wide ? 30 : 24, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if !c.chain.isEmpty { tag(c.chain, color: chainColor(c.chain)) }
                    tag(c.id.cityLabel, color: Palette.muted)
                }
            }
        }
    }

    private func tag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(color)
            .overlay(Capsule().strokeBorder(color.opacity(0.5), lineWidth: 1))
    }

    private func stats(_ c: CinemaSummary, records: [MovieRecord]) -> some View {
        let foreign = records.contains { $0.price != nil && $0.currency != "CNY" }
        let spend = c.spend > 0 ? (foreign ? "约 ¥" : "¥") + Int(c.spend.rounded()).formatted() : "—"
        return HStack(spacing: 0) {
            stat(String(c.visits), "场")
            divider
            stat(displayDate(c.firstDate), "第一次来")
            divider
            stat(displayDate(c.lastDate), "最近一次")
            divider
            stat(spend, "花费")
        }
        .padding(.vertical, 16)
        .card()
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(width: 1, height: 34)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(verbatim: value)
                .font(value.count > 6 ? Typeface.mono(13, weight: .medium) : Typeface.numeral(24, weight: .regular))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private func displayDate(_ date: String) -> String {
        date.replacingOccurrences(of: "?", with: "？")
    }

    // MARK: - 特效厅、制式、影厅

    /// 特效厅（在什么厅看的）和制式（拷贝的版本）分开数：特效厅也会放普通拷贝
    @ViewBuilder
    private func tags(_ records: [MovieRecord]) -> some View {
        let specials = counted(records.map { ($0.special ?? "").trimmingCharacters(in: .whitespaces) })
        let formats = counted(records.map { $0.format.trimmingCharacters(in: .whitespaces) })
        let halls = counted(records.map(\.hall))
        if !specials.isEmpty || !formats.isEmpty || !halls.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                if !specials.isEmpty {
                    Text("特效厅").eyebrow()
                    FlowLayout(spacing: 8) {
                        ForEach(specials, id: \.value) { item in
                            let hall = specialHall(item.value)
                            brandCountTag(brand: hall?.brand, text: hall?.caption ?? item.value, sound: [],
                                          color: hall?.colorHex ?? 0, count: item.count, spoken: "特效厅 \(item.value)")
                        }
                    }
                }
                if !formats.isEmpty {
                    Text("制式").eyebrow().padding(.top, specials.isEmpty ? 0 : 6)
                    FlowLayout(spacing: 8) {
                        ForEach(formats, id: \.value) { item in
                            let film = filmFormat(item.value)
                            brandCountTag(brand: film.brand, text: film.caption, sound: film.sound,
                                          color: film.colorHex, count: item.count, spoken: "制式 \(item.value)")
                        }
                    }
                }
                if !halls.isEmpty {
                    Text("影厅").eyebrow().padding(.top, 6)
                    FlowLayout(spacing: 8) {
                        ForEach(halls, id: \.value) { item in
                            countTag(item.value, item.count, color: Palette.muted)
                        }
                    }
                }
            }
        }
    }

    private func counted(_ values: [String]) -> [(value: String, count: Int)] {
        var counts: [String: Int] = [:]
        for v in values where !v.isEmpty { counts[v, default: 0] += 1 }
        return rankedValues(values).map { ($0, counts[$0] ?? 0) }
    }

    /// 有品牌的画 Logo（品牌色）加小字，没品牌的照旧是色点加字
    @ViewBuilder
    private func brandCountTag(
        brand: FormatBrand?, text: String, sound: [FormatBrand], color: UInt32, count: Int, spoken: String
    ) -> some View {
        if brand == nil && sound.isEmpty {
            countTag(text, count, color: brandTint(color))
        } else {
            HStack(spacing: 6) {
                BrandLabel(brand: brand, text: text, fontSize: 12.5)
                    .foregroundStyle(brandTint(color))
                ForEach(sound, id: \.self) { brand in
                    FormatLogo(brand: brand, height: 10).foregroundStyle(brandTint(brand.colorHex))
                }
                Text(verbatim: "×\(count)")
                    .font(Typeface.mono(11))
                    .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 11)
            .frame(minHeight: 30)
            .card(radius: 14)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(spoken)，\(count) 场")
        }
    }

    private func countTag(_ text: String, _ count: Int, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
            Text(verbatim: "×\(count)")
                .font(Typeface.mono(11))
                .foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .card(radius: 14)
    }

    // MARK: - 看过的片

    private func films(_ records: [MovieRecord], library: Library) -> some View {
        let years = Dictionary(grouping: records, by: Library.viewingYear)
        let columns = [GridItem(.adaptive(minimum: wide ? 132 : 100, maximum: wide ? 180 : 150), spacing: 14, alignment: .top)]
        return VStack(alignment: .leading, spacing: 18) {
            Text("在这里看过的电影").eyebrow()
            ForEach(years.keys.sorted(by: >), id: \.self) { year in
                let rs = years[year]!
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .lastTextBaseline, spacing: 10) {
                        Text(verbatim: String(year))
                            .font(Typeface.numeral(28))
                            .foregroundStyle(Palette.ink)
                        Text("\(rs.count) 场")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.muted)
                    }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                        ForEach(rs) { record in
                            let source = "cinema-\(record.id)"
                            let detail = DetailRoute(recordID: record.id, sourceID: source, scope: .cinema(cinema))
                            NavigationLink(value: MainRoute.detail(detail)) {
                                PosterTile(record: record, match: library.poster(for: record), zoom: zoom, sourceID: source)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

struct CinemaMenu: View {
    @Binding var sheet: CinemaDetailView.Sheet?

    var body: some View {
        Menu {
            Button("改名", systemImage: "pencil") { sheet = .rename }
            Button("并入其他影院", systemImage: "arrow.triangle.merge") { sheet = .merge }
            Button("设置城市", systemImage: "mappin.and.ellipse") { sheet = .region }
        } label: {
            MainBarIcon(symbol: "ellipsis")
        }
        .accessibilityLabel("整理这家影院")
    }
}

// MARK: - 改名

/// 同城已有目标名称时，改名会并入那家影院。
struct CinemaRenameSheet: View {
    let cinema: CinemaID
    let onDone: (CinemaID) -> Void

    @Environment(MovieStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var focused: Bool

    init(cinema: CinemaID, onDone: @escaping (CinemaID) -> Void) {
        self.cinema = cinema
        self.onDone = onDone
        _text = State(initialValue: isUnknownCinema(cinema.name) ? "" : cinema.name)
    }

    private var target: CinemaID { CinemaID(city: cinema.city, name: cleanedName(text)) }

    var body: some View {
        let library = store.library
        let count = library.records(atCinema: cinema).count
        let existing = target == cinema || target.name.isEmpty ? 0 : library.records(atCinema: target).count
        NavigationStack {
            Form {
                Section {
                    TextField("影院名", text: $text, axis: .vertical)
                        .focused($focused)
                } footer: {
                    if existing > 0 {
                        Text("\(cinema.cityLabel)的「\(target.name)」已有 \(existing) 场。这 \(count) 场并入后共 \(count + existing) 场。")
                    } else {
                        Text("只修改「\(cinema.cityLabel)」下的 \(count) 条记录，并同步到其他设备。")
                    }
                }
                .listRowBackground(Palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle(isUnknownCinema(cinema.name) ? "填写影院" : "影院改名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing > 0 ? "合并" : "保存") {
                        guard store.renameCinemas([cinema.name], in: cinema.city, to: target.name) > 0 else { return }
                        onDone(target)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(target.name.isEmpty || target == cinema || count == 0)
                }
            }
        }
        .tint(Palette.accent)
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }
}

// MARK: - 并入其他影院

/// 只能并入同一城市的影院。
struct CinemaMergeSheet: View {
    let cinema: CinemaID
    let onDone: (CinemaID) -> Void

    @Environment(MovieStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var target: CinemaSummary?

    var body: some View {
        let library = store.library
        let me = library.cinemaSummary(for: cinema)
        let q = comparableName(query)
        let others = library.cinemaIDs.filter {
            $0.city == cinema.city && $0 != cinema && !isUnknownCinema($0.name)
                && (q.isEmpty || comparableName($0.name).contains(q))
        }.compactMap { library.cinemaSummary(for: $0) }
        NavigationStack {
            List {
                Section {
                    Text("「\(me?.displayName ?? cinema.name)」的 \(me?.visits ?? 0) 场将并入所选影院，保留所选影院的名字。")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.muted)
                        .listRowBackground(Color.clear)
                }
                Section(cinema.cityLabel) {
                    if others.isEmpty {
                        Text(q.isEmpty ? "没有可合并的其他影院。若城市填错了，请先设置城市。" : "没有符合条件的影院")
                            .foregroundStyle(Palette.muted)
                            .listRowBackground(Palette.surface)
                    } else {
                        rows(others)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索影院")
            .navigationTitle("并入其他影院")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .confirmationDialog(
                "并入「\(target?.name ?? "")」？",
                isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
                titleVisibility: .visible,
                presenting: target
            ) { t in
                Button("合并") {
                    guard store.renameCinemas([cinema.name], in: cinema.city, to: t.name) > 0 else { return }
                    onDone(t.id)
                    dismiss()
                }
            } message: { t in
                Text("「\(cinema.cityLabel)」下的 \(me?.visits ?? 0) 场将并入「\(t.name)」，合并后共 \((me?.visits ?? 0) + t.visits) 场。会同步到其他设备。")
            }
        }
        .tint(Palette.accent)
    }

    private func rows(_ list: [CinemaSummary]) -> some View {
        ForEach(list) { c in
            Button { target = c } label: {
                CinemaRow(cinema: c)
            }
            .buttonStyle(.plain)
            .listRowBackground(Palette.surface)
        }
    }
}

// MARK: - 城市

/// 一家影院所有记录的城市
struct CinemaRegionSheet: View {
    let cinema: CinemaID
    let onDone: (CinemaID) -> Void

    @Environment(MovieStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        let library = store.library
        let count = library.records(atCinema: cinema).count
        let target = CinemaID(city: text, name: cinema.name)
        let existing = target == cinema || target.city.isEmpty ? 0 : library.records(atCinema: target).count
        NavigationStack {
            Form {
                Section {
                    TextField("城市", text: $text)
                } footer: {
                    if existing > 0 {
                        Text("「\(target.city)」已有 \(existing) 场同名影院记录。将「\(cinema.cityLabel)」的 \(count) 场移入后，共 \(count + existing) 场。")
                    } else {
                        Text("只移动「\(cinema.cityLabel)」下的 \(count) 条记录，并同步到其他设备。")
                    }
                }
                .listRowBackground(Palette.surface)
                if !library.regions.isEmpty {
                    Section("常用") {
                        FlowLayout(spacing: 8) {
                            ForEach(library.regions, id: \.self) { region in
                                FilterChip(title: region, selected: text == region) { text = region }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Palette.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle("设置城市")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing > 0 ? "移动并合并" : "保存") {
                        guard store.setRegion(target.city, forCinema: cinema) > 0 else { return }
                        onDone(target)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(target.city.isEmpty || target == cinema || count == 0)
                }
            }
        }
        .tint(Palette.accent)
        .presentationDetents([.medium, .large])
        .onAppear { text = cinema.city }
    }
}

// MARK: - 自动换行的标签排布

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if !row.indices.isEmpty, row.width + spacing + size.width > width {
                rows.append(row)
                row = Row()
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(i)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
