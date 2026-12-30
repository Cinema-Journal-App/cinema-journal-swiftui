import SwiftUI
import MovieTrackerCore

/// 城市和院线只限定范围，所有符合条件的影院共用一个排序。
struct CinemaOverviewView: View {
    @Binding var sort: Sort
    @Environment(MovieStore.self) private var store
    @Environment(\.usesUnifiedTopBar) private var usesUnifiedTopBar
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(IgnoreList.cinemaMerges) private var ignoredCinemas = IgnoreList()

    @State private var region: String?
    @State private var chain: String?
    @State private var query = ""

    enum Sort: String, CaseIterable, Identifiable {
        case visits = "去的次数"
        case recent = "最近去过"
        case name = "名称"
        var id: String { rawValue }
    }

    private var wide: Bool { sizeClass == .regular }
    private var allCitiesAndChains: Bool { region == nil && chain == nil }

    var body: some View {
        let all = store.library.cinemaSummaries()
        let shown = filtered(all)
        let cinemas = shown.filter { !$0.isUnknown }
        let missing = shown.filter(\.isUnknown)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if #available(iOS 26.0, *), usesUnifiedTopBar {
                    InlineSearchField(text: $query, prompt: "搜索影院")
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                }
                OverviewHeader(cinemas: all, showFavourite: allCitiesAndChains && query.isEmpty)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                CinemaMergeEntryCard(
                    pending: store.cleanup?.pendingCinemaMerges(ignoring: ignoredCinemas, in: store.library)
                )
                .padding(.horizontal, 20)
                .padding(.top, 14)
                filters(all)
                    .padding(.top, 20)
                if shown.isEmpty {
                    ContentUnavailableView.search(text: query)
                        .padding(.top, 40)
                } else {
                    if !cinemas.isEmpty {
                        list(cinemas, title: "\(cinemas.count) 家影院")
                    }
                    if !missing.isEmpty {
                        list(missing, title: "没填影院")
                    }
                }
            }
            .padding(.bottom, 40)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        .navigationTitle("影院总览")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(MainSearchDrawer(text: $query, prompt: "搜索影院"))
        .task(id: store.revision) {
            reconcileFilters(all)
            await store.refreshCleanup()
        }
        .toolbar {
            if !usesUnifiedTopBar {
                ToolbarItem(placement: .topBarTrailing) {
                    CinemaSortMenu(sort: $sort)
                }
            }
        }
    }

    // MARK: - 筛选

    private func filters(_ all: [CinemaSummary]) -> some View {
        let regions = regionCounts(all)
        let chains = chainCounts(all.filter { region == nil || $0.region == region })
        return VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    FilterChip(title: "全部城市", selected: region == nil) { select(region: nil, in: all) }
                    ForEach(regions, id: \.name) { item in
                        FilterChip(title: item.name.isEmpty ? "未填城市" : item.name, count: item.count,
                                   selected: region == item.name) { select(region: item.name, in: all) }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    FilterChip(title: "全部院线", selected: chain == nil) { chain = nil }
                    ForEach(chains, id: \.name) { item in
                        FilterChip(title: item.name, count: item.count, selected: chain == item.name) {
                            chain = chain == item.name ? nil : item.name
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func select(region value: String?, in all: [CinemaSummary]) {
        withAnimation(.snappy) {
            region = value
            reconcileFilters(all)
        }
    }

    /// 改名、并入或移走最后一家分店后，只清除已经失效的筛选。
    private func reconcileFilters(_ all: [CinemaSummary]) {
        if let region, !all.contains(where: { !$0.isUnknown && $0.region == region }) {
            self.region = nil
        }
        if let chain, !all.contains(where: {
            !$0.isUnknown && (region == nil || $0.region == region) && $0.chain == chain
        }) {
            self.chain = nil
        }
    }

    private func filtered(_ all: [CinemaSummary]) -> [CinemaSummary] {
        let q = comparableName(query)
        let list = all.filter { c in
            (allCitiesAndChains || !c.isUnknown)
                && (region == nil || c.region == region)
                && (chain == nil || c.chain == chain)
                && (q.isEmpty || comparableName(c.name).contains(q) || comparableName(c.region).contains(q))
        }
        switch sort {
        case .visits: return list
        case .recent: return list.sorted { $0.lastDate > $1.lastDate }
        case .name: return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// 城市（按场次多少），每个城市的影院数
    private func regionCounts(_ all: [CinemaSummary]) -> [(name: String, count: Int)] {
        var cinemas: [String: Int] = [:]
        var visits: [String: Int] = [:]
        for c in all where !c.isUnknown {
            cinemas[c.region, default: 0] += 1
            visits[c.region, default: 0] += c.visits
        }
        return cinemas.keys
            .sorted {
                if $0.isEmpty != $1.isEmpty { return !$0.isEmpty }
                return visits[$0]! == visits[$1]! ? $0 < $1 : visits[$0]! > visits[$1]!
            }
            .map { ($0, cinemas[$0]!) }
    }

    /// 院线（按场次多少），每个院线的影院数；只有一家的小品牌排在后面
    private func chainCounts(_ all: [CinemaSummary]) -> [(name: String, count: Int)] {
        var cinemas: [String: Int] = [:]
        var visits: [String: Int] = [:]
        for c in all where !c.isUnknown {
            cinemas[c.chain, default: 0] += 1
            visits[c.chain, default: 0] += c.visits
        }
        return cinemas.keys
            .sorted { visits[$0]! != visits[$1]! ? visits[$0]! > visits[$1]! : $0 < $1 }
            .map { ($0, cinemas[$0]!) }
    }

    @ViewBuilder
    private func list(_ cinemas: [CinemaSummary], title: String) -> some View {
        Text(title)
            .eyebrow()
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 12)
        if wide {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 14, alignment: .top)], spacing: 14) {
                ForEach(cinemas) { c in
                    NavigationLink(value: MainRoute.cinema(c.id)) { CinemaRow(cinema: c).padding(14).card() }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(Array(cinemas.enumerated()), id: \.element.id) { i, c in
                    NavigationLink(value: MainRoute.cinema(c.id)) {
                        CinemaRow(cinema: c)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    if i < cinemas.count - 1 {
                        Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 74)
                    }
                }
            }
            .card()
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - 头部

private struct OverviewHeader: View {
    let cinemas: [CinemaSummary]
    let showFavourite: Bool

    var body: some View {
        let known = cinemas.filter { !$0.isUnknown }
        let cities = Set(known.map(\.region).filter { !$0.isEmpty }).count
        let chains = Set(known.map(\.chain)).count
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 28) {
                number(known.count, "家影院")
                number(cities, "座城市")
                number(chains, "个院线")
            }
            if showFavourite, let top = known.first {
                NavigationLink(value: MainRoute.cinema(top.id)) {
                    HStack(spacing: 14) {
                        ChainBadge(chain: top.chain, size: 46, date: top.lastDate)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("最常去").eyebrow(Palette.amber)
                            Text(top.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("\(top.id.cityLabel) · \(top.visits) 场 · 从 \(yearMonth(top.firstDate)) 起")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .padding(16)
                    .background {
                        LinearGradient(
                            colors: [chainColor(top.chain).opacity(0.9), Color(hex: 0x1A1816)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 14, y: 8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func number(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: String(value))
                .font(Typeface.numeral(36))
                .foregroundStyle(Palette.ink)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
        }
    }
}

/// 影院合并与纠错入口卡片：常驻在影院总览顶部显眼位置，有疑似重复影院时显示待确认徽章
private struct CinemaMergeEntryCard: View {
    let pending: [CinemaMerge]?

    private let tint = Color(light: 0x0F766E, dark: 0x2DD4BF)

    private var detail: String {
        guard let pending else { return "正在检查重复或相近的影院…" }
        guard !pending.isEmpty else { return "没发现重复影院，点进任意影院也可手动改名或并入" }
        let same = pending.filter { $0.reason == .sameName }.count
        let similar = pending.count - same
        return [
            same > 0 ? "\(same) 组只差写法" : nil,
            similar > 0 ? "\(similar) 组名字相近" : nil,
        ]
        .compactMap { $0 }
        .joined(separator: " · ") + "，确认后合并"
    }

    var body: some View {
        NavigationLink(value: MainRoute.cinemaMerge) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.merge")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("影院合并与纠错")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 8)

                if let pending, !pending.isEmpty {
                    Text("\(pending.count) 处待确认")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .foregroundStyle(.black.opacity(0.85))
                        .background(Palette.amber, in: Capsule())
                        .fixedSize()
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.muted.opacity(0.75))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .card(radius: 16)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// 一家影院一行：院线徽标、名字、城市和最近一次，右边是场次
struct CinemaRow: View {
    let cinema: CinemaSummary

    var body: some View {
        HStack(spacing: 14) {
            ChainBadge(chain: cinema.chain, date: cinema.lastDate)
            VStack(alignment: .leading, spacing: 4) {
                Text(cinema.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(verbatim: String(cinema.visits))
                    .font(Typeface.numeral(26, weight: .regular))
                    .foregroundStyle(Palette.ink)
                Text("场")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.muted)
            }
        }
        .contentShape(Rectangle())
    }

    /// 院线已经在徽标上了，这里写城市和最近一次
    private var subtitle: String {
        "\(cinema.id.cityLabel) · 最近 \(cinema.lastDate.replacingOccurrences(of: "?", with: "？"))"
    }
}

struct CinemaSortMenu: View {
    @Binding var sort: CinemaOverviewView.Sort

    var body: some View {
        Menu {
            Picker("排序", selection: $sort) {
                ForEach(CinemaOverviewView.Sort.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            MainBarIcon(symbol: "arrow.up.arrow.down")
        }
        .accessibilityLabel("排序")
    }
}
