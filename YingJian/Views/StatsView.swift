import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import Charts
import MovieTrackerCore

/// 观影统计：顶部精炼年鉴刊头 + 三段原生工作台（趋势 / 偏好 / 账单与日历），支持左右滑动切换标签
struct StatsView: View {
    let zoom: Namespace.ID
    let route: MainRoute
    var initialYear: Int? = nil
    var isDrillDown: Bool = false
    @Binding var showReport: Bool

    @Environment(MovieStore.self) private var store
    @Environment(MainNavigation.self) private var navigation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.usesUnifiedTopBar) private var usesUnifiedTopBar

    @State private var selectedYear: Int?
    @State private var activeSection: StatsSection? = .trend
    @State private var trendMetric: TrendMetric = .count
    @State private var selectedTrendX: Int? = nil
    @State private var selectedAllMonthX: Int? = nil
    @State private var selectedFormat: String? = nil
    @State private var inspectFormatCategory: String? = nil
    @State private var calendarMonth: Int = 1
    @State private var calendarDay: Int? = nil
    @Namespace private var segmentNamespace

    init(
        zoom: Namespace.ID,
        route: MainRoute = .stats,
        initialYear: Int? = nil,
        isDrillDown: Bool = false,
        showReport: Binding<Bool>
    ) {
        self.zoom = zoom
        self.route = route
        self.initialYear = initialYear
        self.isDrillDown = isDrillDown
        self._showReport = showReport
        self._selectedYear = State(initialValue: initialYear)
    }

    enum StatsSection: String, CaseIterable, Hashable, Identifiable {
        case trend
        case taste
        case ledger

        var id: String { rawValue }

        func title(hasYear: Bool) -> String {
            switch self {
            case .trend: "趋势"
            case .taste: "偏好"
            case .ledger: hasYear ? "账单与日历" : "账单与足迹"
            }
        }
    }

    enum TrendMetric: String, CaseIterable, Identifiable {
        case count = "场次"
        case spend = "花费"
        var id: String { rawValue }
    }

    private var wide: Bool { sizeClass == .regular }

    var body: some View {
        let records = store.records
        let availableYears = Array(Set(records.map { MovieStats.viewingYear(of: $0) })).sorted(by: >)
        let resolvedYear = selectedYear.flatMap { availableYears.contains($0) ? $0 : nil }
        let stats = MovieStats(records: records, year: resolvedYear)
        let currentSection = activeSection ?? .trend

        Group {
            if records.isEmpty {
                ContentUnavailableView {
                    Label("还没有观影数据", systemImage: "chart.bar")
                } description: {
                    Text("记下第一场电影后，这里会汇总你的场次、花费与偏好")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    workbenchHeader(
                        stats: stats,
                        availableYears: availableYears,
                        resolvedYear: resolvedYear,
                        currentSection: currentSection
                    )

                    Rectangle()
                        .fill(Palette.hairline)
                        .frame(height: 1)

                    ScrollViewReader { pagerProxy in
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 0) {
                                TrendTabPage(
                                    stats: stats,
                                    wide: wide,
                                    trendMetric: $trendMetric,
                                    selectedTrendX: $selectedTrendX,
                                    selectedAllMonthX: $selectedAllMonthX,
                                    onSelectYear: { year in
                                        drillDown(to: year)
                                    },
                                    onJumpToCalendar: { month, day in
                                        jumpToCalendar(month: month, day: day, stats: stats)
                                    }
                                )
                                .id(StatsSection.trend)
                                .containerRelativeFrame(.horizontal)

                                TasteTabPage(
                                    stats: stats,
                                    wide: wide,
                                    zoom: zoom,
                                    selectedFormat: $selectedFormat,
                                    onInspectFormat: { category in
                                        inspectFormatCategory = category
                                    }
                                )
                                .id(StatsSection.taste)
                                .containerRelativeFrame(.horizontal)

                                LedgerTabPage(
                                    stats: stats,
                                    availableYears: availableYears,
                                    wide: wide,
                                    zoom: zoom,
                                    calendarMonth: $calendarMonth,
                                    calendarDay: $calendarDay,
                                    onSelectYear: { year in
                                        drillDown(to: year)
                                    },
                                    onShowReport: {
                                        showReport = true
                                    }
                                )
                                .id(StatsSection.ledger)
                                .containerRelativeFrame(.horizontal)
                            }
                            .scrollTargetLayout()
                            .background {
                                PagingPopBridge(isAtFirstPage: currentSection == .trend)
                            }
                        }
                        .scrollTargetBehavior(.paging)
                        .scrollIndicators(.hidden)
                        .scrollPosition(id: $activeSection)
                        .modifier(KeepsStatsPageAligned(current: currentSection, proxy: pagerProxy))
                    }
                    .clipShape(HorizontalClip())
                }
                .onChange(of: availableYears) { _, years in
                    if let current = selectedYear, !years.contains(current) {
                        if isDrillDown {
                            dismiss()
                        } else {
                            selectedYear = nil
                        }
                    }
                }
                .onChange(of: resolvedYear, initial: true) { _, newYear in
                    selectedTrendX = nil
                    selectedAllMonthX = nil
                    selectedFormat = nil
                    if let newYear {
                        if isDrillDown { navigation.statsDrillYear = newYear }
                        let yearStats = MovieStats(records: records, year: newYear)
                        resetCalendarSelection(for: yearStats)
                    }
                }
            }
        }
        .background(Palette.background)
        .navigationTitle(isDrillDown ? "\(String(resolvedYear ?? initialYear ?? 0)) 年统计" : "观影统计")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: currentSection)
        .sensoryFeedback(.selection, trigger: resolvedYear)
        .toolbar {
            if !usesUnifiedTopBar && !availableYears.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showReport = true } label: {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(Palette.ink)
                    }
                    .accessibilityLabel("年度报告")
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { showReport && navigation.path.last == route },
            set: { showReport = $0 }
        )) {
            if let year = resolvedYear ?? availableYears.first {
                SharePreviewSheet(mode: .annualReview(year: year, availableYears: availableYears))
                    .environment(store)
            }
        }
        .sheet(item: Binding(
            get: { inspectFormatCategory.map(FormatInspectTarget.init) },
            set: { inspectFormatCategory = $0?.category }
        )) { target in
            FormatRecordsSheet(
                category: target.category,
                year: resolvedYear
            )
            .environment(store)
        }
    }

    // MARK: - 顶部年鉴式固定摘要 + 三段切换

    private func workbenchHeader(
        stats: MovieStats,
        availableYears: [Int],
        resolvedYear: Int?,
        currentSection: StatsSection
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(verbatim: String(stats.totalScreenings))
                            .font(Typeface.numeral(36, weight: .regular))
                            .foregroundStyle(Palette.ink)
                            .contentTransition(.numericText())
                        Text("场")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.muted)
                    }

                    if let yoy = stats.yoy, yoy.previousCount > 0, yoy.countDelta != 0 {
                        YoYDeltaPill(delta: yoy.countDelta, percent: yoy.countPercent, unitPrefix: "")
                    }

                    Spacer(minLength: 8)

                    yearMenu(availableYears: availableYears, resolvedYear: resolvedYear)
                }

                Text(editorialSubtitle(for: stats))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .contentTransition(.numericText())
            }

            // 原生手感三段分段条（支持与下方横向分页双向同步）
            HStack(spacing: 2) {
                ForEach(StatsSection.allCases) { section in
                    let isSelected = currentSection == section
                    Button {
                        withAnimation(.snappy(duration: 0.28)) {
                            activeSection = section
                        }
                    } label: {
                        Text(section.title(hasYear: resolvedYear != nil))
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? Palette.ink : Palette.muted)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Palette.surface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .strokeBorder(Palette.hairline, lineWidth: 0.8)
                                        )
                                        .shadow(color: .black.opacity(0.07), radius: 3, y: 1)
                                        .matchedGeometryEffect(id: "statsActiveSegment", in: segmentNamespace)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(
                Palette.ink.opacity(0.065),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .animation(.snappy(duration: 0.26), value: currentSection)
        }
        .padding(.horizontal, wide ? 24 : 18)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: 1100)
        .frame(maxWidth: .infinity)
    }

    private func yearMenu(availableYears: [Int], resolvedYear: Int?) -> some View {
        Menu {
            Button {
                switchYear(to: nil)
            } label: {
                if resolvedYear == nil {
                    Label("全部年份", systemImage: "checkmark")
                } else {
                    Text("全部年份")
                }
            }
            if !availableYears.isEmpty {
                Divider()
                ForEach(availableYears, id: \.self) { year in
                    Button {
                        switchYear(to: year)
                    } label: {
                        if resolvedYear == year {
                            Label {
                                Text(verbatim: "\(year) 年")
                            } icon: {
                                Image(systemName: "checkmark")
                            }
                        } else {
                            Text(verbatim: "\(year) 年")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(verbatim: resolvedYear.map { "\($0) 年" } ?? "全部年份")
                    .font(.system(size: 13, weight: .semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .opacity(0.75)
            }
            .foregroundStyle(Palette.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Palette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
            .contentShape(Capsule())
        }
        .accessibilityLabel("切换统计年份")
    }

    private func editorialSubtitle(for stats: MovieStats) -> String {
        var parts: [String] = ["\(stats.uniqueFilms) 部影片"]
        if stats.uniqueCinemas > 0 {
            parts.append("\(stats.uniqueCinemas) 家影院")
        }
        if let primary = stats.spending.first {
            let total = formatPrice(primary.total, currency: primary.currency)
            let avg = StatsFormatting.averagePrice(primary.average, currency: primary.currency)
            if stats.spending.count > 1 {
                parts.append("累计 \(total) 等 \(stats.spending.count) 种币种")
            } else {
                parts.append("累计 \(total) · 均价 \(avg)")
            }
        }
        return parts.joined(separator: " · ")
    }

    private func switchYear(to year: Int?) {
        if isDrillDown && year == nil {
            dismiss()
            return
        }
        withAnimation(.snappy(duration: 0.24)) {
            selectedYear = year
        }
    }

    private func drillDown(to year: Int) {
        if isDrillDown {
            switchYear(to: year)
        } else {
            navigation.path.append(.statsYear(year))
        }
    }

    private func resetCalendarSelection(for stats: MovieStats) {
        if let latestKey = stats.dayCounts.keys.max(by: {
            $0.month != $1.month ? $0.month < $1.month : $0.day < $1.day
        }) {
            calendarMonth = latestKey.month
            calendarDay = latestKey.day
        } else if let latestActiveMonth = stats.monthlyTrend.last(where: { $0.count > 0 })?.month {
            calendarMonth = latestActiveMonth
            calendarDay = nil
        } else {
            calendarMonth = 1
            calendarDay = nil
        }
    }

    private func jumpToCalendar(month: Int, day: Int?, stats: MovieStats) {
        calendarMonth = month
        if let day {
            calendarDay = day
        } else {
            calendarDay = stats.dayCounts.keys
                .filter { $0.month == month }
                .map(\.day)
                .min()
        }
        withAnimation(.snappy(duration: 0.28)) {
            activeSection = .ledger
        }
    }
}

private struct FormatInspectTarget: Identifiable {
    let category: String
    var id: String { category }
}

// MARK: - Tab 1：趋势

private struct TrendTabPage: View {
    let stats: MovieStats
    let wide: Bool
    @Binding var trendMetric: StatsView.TrendMetric
    @Binding var selectedTrendX: Int?
    @Binding var selectedAllMonthX: Int?
    let onSelectYear: (Int) -> Void
    let onJumpToCalendar: (Int, Int?) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if wide && hasSecondaryTrend {
                    HStack(alignment: .top, spacing: 16) {
                        trendSection
                        secondaryTrendSection
                    }
                } else {
                    trendSection
                    secondaryTrendSection
                }

                RhythmInsightsSection(
                    stats: stats,
                    wide: wide,
                    onSelectYear: onSelectYear,
                    onJumpToCalendar: onJumpToCalendar
                )
            }
            .padding(.horizontal, wide ? 24 : 18)
            .padding(.top, 16)
            .padding(.bottom, 44)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
    }

    private var hasSecondaryTrend: Bool {
        if let yoy = stats.yoy, yoy.previousCount > 0 || yoy.previousCNYSpend > 0 {
            return true
        }
        return stats.selectedYear == nil
    }

    private var trendSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text(verbatim: stats.selectedYear.map { "\($0) 年各月节律" } ?? "年度观影节律")
                    .eyebrow()
                Spacer(minLength: 8)
                MiniMetricToggle(metric: $trendMetric)
            }

            TrendChartCard(
                selectedYear: stats.selectedYear,
                yearly: stats.yearlyTrend,
                monthly: stats.monthlyTrend,
                hasForeignCurrency: stats.hasForeignCurrency,
                metric: trendMetric,
                selectedX: $selectedTrendX,
                onSelectYear: onSelectYear,
                onJumpToMonth: { month in
                    onJumpToCalendar(month, nil)
                }
            )
        }
    }

    @ViewBuilder
    private var secondaryTrendSection: some View {
        if let yoy = stats.yoy, yoy.previousCount > 0 || yoy.previousCNYSpend > 0 {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: "同期对比 · 1–\(yoy.maxMonth) 月")
                    .eyebrow()
                YoYComparisonCard(yoy: yoy)
            }
        } else if stats.selectedYear == nil {
            VStack(alignment: .leading, spacing: 10) {
                Text("历年月份偏好")
                    .eyebrow()
                MonthlyDistributionCard(
                    monthly: stats.monthlyTrend,
                    selectedMonth: $selectedAllMonthX
                )
            }
        }
    }
}

private struct MiniMetricToggle: View {
    @Binding var metric: StatsView.TrendMetric
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(StatsView.TrendMetric.allCases) { item in
                let active = metric == item
                Button {
                    withAnimation(.snappy(duration: 0.22)) { metric = item }
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? Palette.ink : Palette.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background {
                            if active {
                                Capsule()
                                    .fill(Palette.surface)
                                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 0.7))
                                    .matchedGeometryEffect(id: "miniMetric", in: ns)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Palette.ink.opacity(0.065), in: Capsule())
    }
}

private struct YoYDeltaPill: View {
    let delta: Int
    let percent: Int?
    let unitPrefix: String

    var body: some View {
        let up = delta > 0
        let fg = up
            ? Color(light: 0x059669, dark: 0x34D399)
            : Color(light: 0xE11D48, dark: 0xFB7185)
        let arrow = up ? "↑" : "↓"
        let pctText = percent.map { " · \(up ? "+" : "")\($0)%" } ?? ""
        Text(verbatim: "\(arrow)\(unitPrefix)\(abs(delta))\(pctText)")
            .font(Typeface.mono(11, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(fg.opacity(0.13), in: Capsule())
    }
}

private struct TrendChartCard: View {
    let selectedYear: Int?
    let yearly: [MovieStats.YearTrendPoint]
    let monthly: [MovieStats.MonthTrendPoint]
    let hasForeignCurrency: Bool
    let metric: StatsView.TrendMetric
    @Binding var selectedX: Int?
    let onSelectYear: (Int) -> Void
    let onJumpToMonth: (Int) -> Void

    @State private var isScrubbing = false

    private struct Datum: Identifiable {
        let x: Int
        let label: String
        let count: Int
        let spend: Double
        var id: Int { x }
    }

    private var points: [Datum] {
        if selectedYear == nil {
            return yearly.map { Datum(x: $0.year, label: String($0.year), count: $0.count, spend: $0.cnySpend) }
        }
        return monthly.map { Datum(x: $0.month, label: "\($0.month)月", count: $0.count, spend: $0.cnySpend) }
    }

    private var resolvedSelected: Datum? {
        guard let selectedX, !points.isEmpty else { return nil }
        return points.first(where: { $0.x == selectedX })
    }

    private var spendColor: Color {
        Color(light: 0x0284C7, dark: 0x38BDF8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            readoutBar
                .frame(minHeight: 22)

            Chart {
                if let active = resolvedSelected {
                    RuleMark(x: .value("选中", active.label))
                        .foregroundStyle(Palette.ink.opacity(0.18))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }

                ForEach(points) { point in
                    if metric == .count {
                        BarMark(
                            x: .value("时间", point.label),
                            y: .value("场次", point.count),
                            width: points.count <= 4 ? .fixed(34) : .ratio(0.6)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Palette.amber, Palette.accent.opacity(0.82)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .opacity(barOpacity(for: point))
                        )
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5))
                    } else {
                        AreaMark(
                            x: .value("时间", point.label),
                            y: .value("花费", point.spend)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [spendColor.opacity(0.28), spendColor.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("时间", point.label),
                            y: .value("花费", point.spend)
                        )
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .foregroundStyle(spendColor)

                        if point.spend > 0 || resolvedSelected?.x == point.x {
                            PointMark(
                                x: .value("时间", point.label),
                                y: .value("花费", point.spend)
                            )
                            .symbolSize(resolvedSelected?.x == point.x ? 76 : 26)
                            .foregroundStyle(spendColor)
                        }
                    }
                }
            }
            .chartXScale(domain: points.map(\.label))
            .chartXAxis { xAxis }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                        .foregroundStyle(Palette.hairline)
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(verbatim: metric == .count ? "\(Int(v.rounded()))" : "¥\(Int(v.rounded()))")
                                .font(Typeface.mono(10))
                                .foregroundStyle(Palette.muted)
                        } else if let v = value.as(Int.self) {
                            Text(verbatim: metric == .count ? "\(v)" : "¥\(v)")
                                .font(Typeface.mono(10))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    ChartTouchOverlay(
                        onTap: { location in
                            isScrubbing = false
                            selectPoint(at: location, proxy: proxy, geo: geo, toggleIfSame: true, animated: true)
                        },
                        onScrub: { location in
                            if !isScrubbing { isScrubbing = true }
                            selectPoint(at: location, proxy: proxy, geo: geo, toggleIfSame: false, animated: false)
                        },
                        onScrubEnd: {
                            isScrubbing = false
                            withAnimation(.easeOut(duration: 0.16)) {
                                selectedX = nil
                            }
                        }
                    )
                }
            }
            .transaction { transaction in
                if isScrubbing {
                    transaction.animation = nil
                }
            }
            .padding(.trailing, 4)
            .frame(height: 192)
            .sensoryFeedback(.selection, trigger: selectedX)
            .onChange(of: metric) { _, _ in
                isScrubbing = false
                selectedX = nil
            }

            if hasForeignCurrency && metric == .spend {
                Text("花费趋势仅统计人民币票价，避免不同币种直接相加")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(16)
        .card(radius: 18)
    }

    private func selectPoint(
        at location: CGPoint,
        proxy: ChartProxy,
        geo: GeometryProxy,
        toggleIfSame: Bool,
        animated: Bool
    ) {
        guard let plotFrame = proxy.plotFrame else { return }
        let frame = geo[plotFrame]
        guard frame.width > 0, !points.isEmpty else { return }
        let clampedX = min(max(0, location.x - frame.origin.x), max(0, frame.width - 0.5))
        let matched: Datum?
        if let label: String = proxy.value(atX: clampedX),
           let byProxy = points.first(where: { $0.label == label }) {
            matched = byProxy
        } else {
            let idx = min(points.count - 1, max(0, Int(clampedX / frame.width * CGFloat(points.count))))
            matched = points[idx]
        }
        guard let matched else { return }
        let next: Int? = (toggleIfSame && selectedX == matched.x) ? nil : matched.x
        guard next != selectedX else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.16)) { selectedX = next }
        } else {
            var tx = Transaction(animation: nil)
            tx.disablesAnimations = true
            withTransaction(tx) { selectedX = next }
        }
    }

    private func barOpacity(for point: Datum) -> Double {
        guard let active = resolvedSelected else { return 1 }
        return active.x == point.x ? 1 : 0.30
    }

    @AxisContentBuilder
    private var xAxis: some AxisContent {
        if selectedYear == nil {
            let desired = strideYears(points.map(\.x), maxTicks: 6).map(String.init)
            AxisMarks(values: desired) { value in
                AxisValueLabel(centered: true) {
                    if let s = value.as(String.self) {
                        Text(verbatim: s)
                            .font(Typeface.mono(10))
                            .foregroundStyle(Palette.muted)
                            .fixedSize()
                    }
                }
            }
        } else {
            AxisMarks(values: ["1月", "3月", "6月", "9月", "12月"]) { value in
                AxisValueLabel(centered: true) {
                    if let s = value.as(String.self) {
                        Text(verbatim: s)
                            .font(Typeface.mono(10))
                            .foregroundStyle(Palette.muted)
                            .fixedSize()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var readoutBar: some View {
        HStack(spacing: 8) {
            if let active = resolvedSelected {
                let label = selectedYear == nil ? "\(active.x) 年" : "\(active.x) 月"
                HStack(spacing: 6) {
                    Text(verbatim: label)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                    Text(verbatim: "\(active.count) 场")
                        .font(Typeface.mono(12.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    if active.spend > 0 {
                        Text(verbatim: "¥\(Int(active.spend.rounded()))")
                            .font(Typeface.mono(12))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .contentTransition(isScrubbing ? .identity : .numericText())

                Spacer(minLength: 4)

                if !isScrubbing {
                    HStack(spacing: 10) {
                        if selectedYear == nil {
                            Button {
                                onSelectYear(active.x)
                            } label: {
                                HStack(spacing: 2) {
                                    Text("查看该年")
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Palette.accent)
                            }
                            .buttonStyle(.plain)
                        } else if active.count > 0 {
                            Button {
                                onJumpToMonth(active.x)
                            } label: {
                                HStack(spacing: 2) {
                                    Text("看月历")
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Palette.accent)
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                selectedX = nil
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(Palette.muted.opacity(0.7))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("退出选中")
                    }
                }
            } else if metric == .count, let peak = points.max(by: { $0.count < $1.count }), peak.count > 0 {
                let label = selectedYear == nil ? "\(peak.x) 年" : "\(peak.x) 月"
                Text(verbatim: "峰值 \(label) · \(peak.count) 场")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 4)
                Text("点按或长按扫查")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            } else {
                let totalSpend = Int(points.reduce(0) { $0 + $1.spend }.rounded())
                Text(verbatim: "人民币累计 ¥\(totalSpend)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 4)
                Text("点按或长按扫查")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    private func strideYears(_ years: [Int], maxTicks: Int) -> [Int] {
        guard years.count > maxTicks, let first = years.first, let last = years.last else {
            return years
        }
        let step = max(1, (years.count - 1) / (maxTicks - 1))
        var result: [Int] = []
        for idx in Swift.stride(from: 0, to: years.count, by: step) {
            result.append(years[idx])
        }
        if result.last != last, last != first {
            result.append(last)
        }
        return result
    }
}

private struct YoYComparisonCard: View {
    let yoy: MovieStats.YearOverYear

    private var spendColor: Color {
        Color(light: 0x0284C7, dark: 0x38BDF8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            comparisonRow(
                title: "观影场次",
                currentLabel: "\(yoy.count) 场",
                previousLabel: "\(yoy.previousYear) 年同期 \(yoy.previousCount) 场",
                currentValue: Double(yoy.count),
                previousValue: Double(yoy.previousCount),
                delta: yoy.countDelta,
                percent: yoy.countPercent,
                unitPrefix: "",
                barColor: Palette.amber
            )

            if yoy.previousCNYSpend > 0 || yoy.cnySpend > 0 {
                Rectangle().fill(Palette.hairline).frame(height: 1)
                comparisonRow(
                    title: "人民币花费",
                    currentLabel: "¥\(Int(yoy.cnySpend.rounded()))",
                    previousLabel: "\(yoy.previousYear) 年同期 ¥\(Int(yoy.previousCNYSpend.rounded()))",
                    currentValue: yoy.cnySpend,
                    previousValue: yoy.previousCNYSpend,
                    delta: yoy.spendDelta,
                    percent: yoy.spendPercent,
                    unitPrefix: "¥",
                    barColor: spendColor
                )
            }
        }
        .padding(16)
        .card(radius: 18)
    }

    private func comparisonRow(
        title: String,
        currentLabel: String,
        previousLabel: String,
        currentValue: Double,
        previousValue: Double,
        delta: Int,
        percent: Int?,
        unitPrefix: String,
        barColor: Color
    ) -> some View {
        let peak = max(currentValue, previousValue, 1)
        let currentRatio = max(0.04, currentValue / peak)
        let previousRatio = max(0.04, previousValue / peak)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                Text(verbatim: currentLabel)
                    .font(Typeface.mono(14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 6)
                if delta != 0 {
                    YoYDeltaPill(delta: delta, percent: percent, unitPrefix: unitPrefix)
                } else {
                    Text("持平")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Palette.ink.opacity(0.06), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.ink.opacity(0.06))
                        Capsule()
                            .fill(barColor)
                            .frame(width: currentValue > 0 ? max(8, geo.size.width * currentRatio) : 0)
                    }
                }
                .frame(height: 8)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.ink.opacity(0.04))
                        Capsule()
                            .fill(Palette.muted.opacity(0.45))
                            .frame(width: previousValue > 0 ? max(8, geo.size.width * previousRatio) : 0)
                    }
                }
                .frame(height: 5)
            }

            Text(verbatim: previousLabel)
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
        }
    }
}

private struct MonthlyDistributionCard: View {
    let monthly: [MovieStats.MonthTrendPoint]
    @Binding var selectedMonth: Int?

    @State private var isScrubbing = false

    private var violet: Color {
        Color(light: 0x7C3AED, dark: 0xA78BFA)
    }

    var body: some View {
        let active = selectedMonth.flatMap { m in monthly.first { $0.month == m } }
        let peak = monthly.max { $0.count < $1.count }

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                if let active {
                    Text(verbatim: "\(active.month) 月 · 历年共 \(active.count) 场")
                        .font(Typeface.mono(12.5, weight: .semibold))
                        .foregroundStyle(violet)
                        .contentTransition(isScrubbing ? .identity : .numericText())
                    Spacer(minLength: 8)
                    if !isScrubbing {
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                selectedMonth = nil
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(Palette.muted.opacity(0.7))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("退出选中")
                    }
                } else {
                    if let peak, peak.count > 0 {
                        Text(verbatim: "最常观影 \(peak.month) 月 · 合计 \(peak.count) 场")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.ink)
                    }
                    Spacer(minLength: 8)
                    Text("点按或长按扫查")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.muted)
                }
            }
            .frame(minHeight: 22)

            let monthLabels = (1...12).map { "\($0)月" }
            Chart {
                if let active {
                    RuleMark(x: .value("选中", "\(active.month)月"))
                        .foregroundStyle(Palette.ink.opacity(0.18))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }

                ForEach(monthly) { item in
                    BarMark(
                        x: .value("月份", "\(item.month)月"),
                        y: .value("场次", item.count),
                        width: .ratio(0.6)
                    )
                    .foregroundStyle(violet.opacity(selectedMonth == nil || selectedMonth == item.month ? 1 : 0.3))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5))
                }
            }
            .chartXScale(domain: monthLabels)
            .chartXAxis {
                AxisMarks(values: ["1月", "3月", "6月", "9月", "12月"]) { value in
                    AxisValueLabel(centered: true) {
                        if let s = value.as(String.self) {
                            Text(verbatim: s)
                                .font(Typeface.mono(10))
                                .foregroundStyle(Palette.muted)
                                .fixedSize()
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                        .foregroundStyle(Palette.hairline)
                    AxisValueLabel {
                        if let v = value.as(Int.self) {
                            Text(verbatim: "\(v)")
                                .font(Typeface.mono(10))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    ChartTouchOverlay(
                        onTap: { location in
                            isScrubbing = false
                            selectMonth(at: location, proxy: proxy, geo: geo, toggleIfSame: true, animated: true)
                        },
                        onScrub: { location in
                            if !isScrubbing { isScrubbing = true }
                            selectMonth(at: location, proxy: proxy, geo: geo, toggleIfSame: false, animated: false)
                        },
                        onScrubEnd: {
                            isScrubbing = false
                            withAnimation(.easeOut(duration: 0.16)) {
                                selectedMonth = nil
                            }
                        }
                    )
                }
            }
            .transaction { transaction in
                if isScrubbing {
                    transaction.animation = nil
                }
            }
            .padding(.trailing, 4)
            .frame(height: 176)
            .sensoryFeedback(.selection, trigger: selectedMonth)
        }
        .padding(16)
        .card(radius: 18)
    }

    private func selectMonth(
        at location: CGPoint,
        proxy: ChartProxy,
        geo: GeometryProxy,
        toggleIfSame: Bool,
        animated: Bool
    ) {
        guard let plotFrame = proxy.plotFrame else { return }
        let frame = geo[plotFrame]
        guard frame.width > 0, !monthly.isEmpty else { return }
        let clampedX = min(max(0, location.x - frame.origin.x), max(0, frame.width - 0.5))
        let matched: MovieStats.MonthTrendPoint?
        if let label: String = proxy.value(atX: clampedX),
           let byProxy = monthly.first(where: { "\($0.month)月" == label }) {
            matched = byProxy
        } else {
            let idx = min(monthly.count - 1, max(0, Int(clampedX / frame.width * CGFloat(monthly.count))))
            matched = monthly[idx]
        }
        guard let matched else { return }
        let next: Int? = (toggleIfSame && selectedMonth == matched.month) ? nil : matched.month
        guard next != selectedMonth else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.16)) { selectedMonth = next }
        } else {
            var tx = Transaction(animation: nil)
            tx.disablesAnimations = true
            withTransaction(tx) { selectedMonth = next }
        }
    }
}

private struct RhythmInsightsSection: View {
    let stats: MovieStats
    let wide: Bool
    let onSelectYear: (Int) -> Void
    let onJumpToCalendar: (Int, Int?) -> Void

    private static let weekdayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    private var favoriteWeekday: (name: String, count: Int)? {
        guard let best = stats.weekdayCounts.enumerated().max(by: { $0.element < $1.element }),
              best.element > 0 else {
            return nil
        }
        return (Self.weekdayNames[best.offset], best.element)
    }

    private var weekendPercent: Int? {
        guard stats.datedCount > 0 else { return nil }
        return Int((Double(stats.weekendCount) / Double(stats.datedCount) * 100).rounded())
    }

    private var topYear: MovieStats.YearTrendPoint? {
        stats.yearlyTrend.max { a, b in
            a.count != b.count ? a.count < b.count : a.year < b.year
        }
    }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: wide ? 4 : 2)
        VStack(alignment: .leading, spacing: 10) {
            Text("观影速写")
                .eyebrow()

            LazyVGrid(columns: columns, spacing: 12) {
                // 1. 活跃天数
                InsightTile(
                    icon: "calendar",
                    label: "观影活跃日",
                    value: stats.uniqueViewingDays > 0 ? "\(stats.uniqueViewingDays)" : "—",
                    unit: stats.uniqueViewingDays > 0 ? "天" : "",
                    footnote: activeDaysFootnote
                )

                // 2. 单日最高 / 最忙年份
                if stats.selectedYear != nil {
                    if let busiest = stats.busiestDay {
                        Button {
                            onJumpToCalendar(busiest.month, busiest.day)
                        } label: {
                            InsightTile(
                                icon: "flame",
                                label: "单日最高",
                                value: "\(busiest.count)",
                                unit: "场",
                                footnote: "\(busiest.month)月\(busiest.day)日 · 看日历",
                                accentFootnote: true,
                                linked: true
                            )
                        }
                        .buttonStyle(.plain)
                    } else {
                        InsightTile(
                            icon: "flame",
                            label: "单日最高",
                            value: "—",
                            unit: "",
                            footnote: "暂无完整日期"
                        )
                    }
                } else if let peak = topYear {
                    Button {
                        onSelectYear(peak.year)
                    } label: {
                        InsightTile(
                            icon: "sparkles",
                            label: "最忙年份",
                            value: String(peak.year),
                            unit: "年",
                            footnote: "共观影 \(peak.count) 场",
                            accentFootnote: true,
                            linked: true
                        )
                    }
                    .buttonStyle(.plain)
                }

                // 3. 周末观影占比
                InsightTile(
                    icon: "clock",
                    label: "周末观影",
                    value: weekendPercent.map { "\($0)" } ?? "—",
                    unit: weekendPercent != nil ? "%" : "",
                    footnote: favoriteWeekday.map { "最爱\($0.name) · \($0.count) 场" } ?? "暂无完整日期"
                )

                // 4. 打卡足迹（直通观影地图或影院总览）
                if stats.uniqueRegions > 0 {
                    NavigationLink(value: MainRoute.viewingMap) {
                        InsightTile(
                            icon: "map",
                            label: "观影地图",
                            value: "\(stats.uniqueRegions)",
                            unit: "城",
                            footnote: "\(stats.uniqueCinemas) 家打卡影院",
                            accentFootnote: true,
                            linked: true
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    NavigationLink(value: MainRoute.cinemas) {
                        InsightTile(
                            icon: "building.2",
                            label: "打卡影院",
                            value: "\(stats.uniqueCinemas)",
                            unit: "家",
                            footnote: "进入影院总览",
                            accentFootnote: true,
                            linked: true
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var activeDaysFootnote: String {
        guard stats.uniqueViewingDays > 0 else { return "暂无完整日期" }
        if stats.selectedYear != nil {
            let days = Calendar(identifier: .gregorian).component(.year, from: .now) == stats.selectedYear
                ? Double(Calendar(identifier: .gregorian).ordinality(of: .day, in: .year, for: .now) ?? 365)
                : 365.0
            let interval = max(1.0, days / Double(stats.uniqueViewingDays))
            return String(format: "平均约 %.1f 天看一场", interval)
        }
        let span = stats.availableYears.count
        return span > 1 ? "横跨 \(span) 个观影年份" : "单日均 \(String(format: "%.1f", Double(stats.totalScreenings) / Double(stats.uniqueViewingDays))) 场"
    }
}

private struct InsightTile: View {
    let icon: String
    let label: String
    let value: String
    let unit: String
    let footnote: String
    var accentFootnote: Bool = false
    var linked: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                Spacer(minLength: 0)
                if linked {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.accent)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: value)
                    .font(Typeface.numeral(28, weight: .regular))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText())
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                }
            }

            Text(footnote)
                .font(.system(size: 11))
                .foregroundStyle(accentFootnote ? Palette.accent : Palette.muted)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 16)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Tab 2：偏好（制式、常去影院、二刷海报架）

private struct TasteTabPage: View {
    let stats: MovieStats
    let wide: Bool
    let zoom: Namespace.ID
    @Binding var selectedFormat: String?
    let onInspectFormat: (String) -> Void

    @Environment(MovieStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if wide {
                    HStack(alignment: .top, spacing: 18) {
                        FormatPreferenceSection(
                            slices: stats.formats,
                            total: stats.totalScreenings,
                            specialCount: stats.specialFormatCount,
                            selectedFormat: $selectedFormat,
                            onInspect: onInspectFormat
                        )
                        FavoriteCinemasSection(
                            cinemas: stats.topCinemas,
                            totalCinemas: stats.uniqueCinemas,
                            totalScreenings: stats.totalScreenings
                        )
                    }
                    .padding(.horizontal, 24)
                } else {
                    FormatPreferenceSection(
                        slices: stats.formats,
                        total: stats.totalScreenings,
                        specialCount: stats.specialFormatCount,
                        selectedFormat: $selectedFormat,
                        onInspect: onInspectFormat
                    )
                    .padding(.horizontal, 18)

                    FavoriteCinemasSection(
                        cinemas: stats.topCinemas,
                        totalCinemas: stats.uniqueCinemas,
                        totalScreenings: stats.totalScreenings
                    )
                    .padding(.horizontal, 18)
                }

                RewatchedShelfSection(
                    title: stats.selectedYear.map { "\($0) 年重看收藏" } ?? "历年重看收藏",
                    emptyText: stats.selectedYear == nil ? "暂无二刷影片" : "这一年还没有二刷的影片",
                    items: stats.rewatched,
                    library: store.library,
                    zoom: zoom,
                    horizontalPadding: wide ? 24 : 18
                )
            }
            .padding(.top, 16)
            .padding(.bottom, 44)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct FormatPreferenceSection: View {
    let slices: [MovieStats.FormatSlice]
    let total: Int
    let specialCount: Int
    @Binding var selectedFormat: String?
    let onInspect: (String) -> Void

    @State private var expanded = false

    private var specialPercent: Int {
        guard total > 0 else { return 0 }
        return Int((Double(specialCount) / Double(total) * 100).rounded())
    }

    var body: some View {
        let displayed = expanded ? slices : Array(slices.prefix(6))
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text("银幕与制式")
                    .eyebrow()
                Spacer(minLength: 8)
                if specialCount > 0 {
                    Text(verbatim: "特效厅占 \(specialPercent)%")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                }
            }

            if slices.isEmpty {
                Text("暂无制式数据")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 88)
                    .card(radius: 18)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    // iOS 储存空间风格多色分段比例条（按最小可视权重归一化，保证多制式不溢出）
                    GeometryReader { geo in
                        let gap: CGFloat = slices.count > 1 ? 2 : 0
                        let usable = max(1, geo.size.width - gap * CGFloat(max(0, slices.count - 1)))
                        let weights = slices.map { max($0.share, 0.025) }
                        let weightSum = max(0.0001, weights.reduce(0, +))
                        HStack(spacing: gap) {
                            ForEach(Array(slices.enumerated()), id: \.element.id) { index, slice in
                                let isDimmed = selectedFormat != nil && selectedFormat != slice.category
                                let width = usable * CGFloat(weights[index] / weightSum)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(brandTint(slice.colorHex))
                                    .opacity(isDimmed ? 0.25 : 1)
                                    .frame(width: width)
                                    .onTapGesture {
                                        withAnimation(.snappy(duration: 0.2)) {
                                            selectedFormat = selectedFormat == slice.category ? nil : slice.category
                                        }
                                    }
                            }
                        }
                    }
                    .frame(height: 12)
                    .padding(3)
                    .background(Palette.ink.opacity(0.06), in: Capsule())

                    // 干净的制式品牌列表（直接复用 FormatLogo，点击查看该制式全部场次）
                    VStack(spacing: 0) {
                        ForEach(Array(displayed.enumerated()), id: \.element.id) { index, slice in
                            let isSelected = selectedFormat == slice.category
                            Button {
                                onInspect(slice.category)
                            } label: {
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(brandTint(slice.colorHex))
                                        .frame(width: 8, height: 8)

                                    FormatCategoryLabel(category: slice.category, colorHex: slice.colorHex)

                                    Spacer(minLength: 8)

                                    Text(verbatim: "\(slice.count) 场")
                                        .font(Typeface.mono(12.5, weight: .semibold))
                                        .foregroundStyle(Palette.ink)
                                    Text(verbatim: "\(Int((slice.share * 100).rounded()))%")
                                        .font(Typeface.mono(11))
                                        .foregroundStyle(Palette.muted)
                                        .frame(width: 34, alignment: .trailing)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Palette.muted.opacity(0.65))
                                }
                                .padding(.vertical, 10)
                                .padding(.horizontal, isSelected ? 8 : 0)
                                .background(
                                    isSelected ? Palette.amber.opacity(0.12) : .clear,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if index < displayed.count - 1 {
                                Rectangle()
                                    .fill(Palette.hairline)
                                    .frame(height: 1)
                                    .padding(.leading, 18)
                            }
                        }
                    }

                    if slices.count > 6 {
                        Button {
                            withAnimation(.snappy(duration: 0.24)) { expanded.toggle() }
                        } label: {
                            HStack(spacing: 4) {
                                Text(expanded ? "收起制式列表" : "展开其余 \(slices.count - 6) 种制式")
                                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
                .card(radius: 18)
            }
        }
    }
}

/// 在统计列表里复用影见自带的制式品牌 Logo（IMAX / 杜比 / CINITY / CGS 等）
private struct FormatCategoryLabel: View {
    let category: String
    let colorHex: UInt32

    private var mapped: (brand: FormatBrand?, suffix: String?) {
        switch category {
        case "IMAX 激光": (.imax, "激光")
        case "IMAX 氙灯": (.imax, "氙灯")
        case "IMAX 胶片": (.imax, "胶片")
        case "IMAX 球幕": (.imax, "球幕")
        case "杜比视界": (.dolbyVision, nil)
        case "CINITY": (.cinity, nil)
        case "中国巨幕": (.cgs, nil)
        case "4DX": (.fourDX, nil)
        case "MX4D": (.mx4d, nil)
        case "ScreenX": (.screenX, nil)
        case "LUXE 巨幕": (.luxe, nil)
        case "Onyx LED": (.onyx, "LED")
        default: (nil, nil)
        }
    }

    var body: some View {
        let tint = brandTint(colorHex)
        if let brand = mapped.brand {
            HStack(spacing: 6) {
                FormatLogo(brand: brand, height: brand == .dolbyVision ? 11 : 10)
                    .foregroundStyle(tint)
                if let suffix = mapped.suffix {
                    Text(suffix)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.ink)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(category)
        } else {
            Text(category)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
        }
    }
}

private struct FavoriteCinemasSection: View {
    let cinemas: [MovieStats.CinemaRank]
    let totalCinemas: Int
    let totalScreenings: Int

    @State private var showAllTop = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("常去影院")
                    .eyebrow()
                Spacer()
                NavigationLink(value: MainRoute.cinemas) {
                    HStack(spacing: 3) {
                        Text("全部 \(totalCinemas) 家")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                }
            }

            if let top = cinemas.first {
                // 影见年鉴风 NO.1 品牌渐变高光卡（与影院总览统一）
                NavigationLink(value: MainRoute.cinema(top.id)) {
                    HStack(spacing: 14) {
                        ChainBadge(chain: top.chain, size: 46, date: top.latestDate)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("最常去 · NO.1")
                                .eyebrow(Palette.amber)
                            Text(top.name)
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(topSubtitle(for: top))
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.74))
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .padding(16)
                    .background {
                        LinearGradient(
                            colors: [chainColor(top.chain).opacity(0.92), Color(hex: 0x1A1816)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                }
                .buttonStyle(.plain)

                // 第 2 名起用干净原生分组列表（去除网页风进度条）
                let rest = Array(cinemas.dropFirst())
                let visibleRest = showAllTop ? rest : Array(rest.prefix(4))
                if !visibleRest.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(visibleRest.enumerated()), id: \.element.id) { index, item in
                            NavigationLink(value: MainRoute.cinema(item.id)) {
                                HStack(spacing: 11) {
                                    Text(verbatim: String(format: "%02d", index + 2))
                                        .font(Typeface.mono(11, weight: .medium))
                                        .foregroundStyle(index < 2 ? Palette.accent : Palette.muted)
                                        .frame(width: 20, alignment: .leading)

                                    ChainBadge(chain: item.chain, size: 32, date: item.latestDate)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(Palette.ink)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Text(item.id.cityLabel)
                                            .font(.system(size: 11))
                                            .foregroundStyle(Palette.muted)
                                    }

                                    Spacer(minLength: 8)

                                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                                        Text(verbatim: String(item.count))
                                            .font(Typeface.numeral(22, weight: .regular))
                                            .foregroundStyle(Palette.ink)
                                        Text("场")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(Palette.muted)
                                    }

                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Palette.muted.opacity(0.65))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if index < visibleRest.count - 1 {
                                Rectangle()
                                    .fill(Palette.hairline)
                                    .frame(height: 1)
                                    .padding(.leading, 76)
                            }
                        }

                        if rest.count > 4 {
                            Rectangle().fill(Palette.hairline).frame(height: 1)
                            Button {
                                withAnimation(.snappy(duration: 0.24)) { showAllTop.toggle() }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(showAllTop ? "收起榜单" : "展开前 \(cinemas.count) 名")
                                    Image(systemName: showAllTop ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Palette.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .card(radius: 18)
                }
            } else {
                Text("暂无影院记录")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 84)
                    .card(radius: 18)
            }
        }
    }

    private func topSubtitle(for item: MovieStats.CinemaRank) -> String {
        let share = totalScreenings > 0 ? Int((Double(item.count) / Double(totalScreenings) * 100).rounded()) : 0
        if share > 0 {
            return "\(item.id.cityLabel) · \(item.count) 场 · 占 \(share)%"
        }
        return "\(item.id.cityLabel) · \(item.count) 场"
    }
}

/// 方案 A 编辑风：横向电影海报架展示二刷收藏（支持 iOS 18 Zoom 转场进入票根）
private struct RewatchedShelfSection: View {
    let title: String
    let emptyText: String
    let items: [MovieStats.RewatchRank]
    let library: Library
    let zoom: Namespace.ID
    let horizontalPadding: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .eyebrow()
                Spacer()
                if !items.isEmpty {
                    Text("共 \(items.count) 部二刷")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }
            }
            .padding(.horizontal, horizontalPadding)

            if items.isEmpty {
                Text(emptyText)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 84)
                    .card(radius: 18)
                    .padding(.horizontal, horizontalPadding)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(items) { item in
                            if let firstID = item.recordIDs.first, let record = library.record(id: firstID) {
                                let sourceID = "stats-rewatch-\(firstID)"
                                let detail = DetailRoute(
                                    recordID: firstID,
                                    sourceID: sourceID,
                                    scope: .list(item.recordIDs)
                                )
                                NavigationLink(value: MainRoute.detail(detail)) {
                                    VStack(alignment: .leading, spacing: 7) {
                                        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        PosterArt(path: library.poster(for: record)?.poster, title: item.title)
                                            .frame(width: 104, height: 156)
                                            .clipShape(shape)
                                            .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 0.6))
                                            .shadow(color: .black.opacity(0.16), radius: 8, y: 4)
                                            .overlay(alignment: .topTrailing) {
                                                Text(verbatim: "×\(item.count)")
                                                    .font(Typeface.mono(11, weight: .bold))
                                                    .foregroundStyle(Color.black.opacity(0.88))
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 3)
                                                    .background(Palette.amber, in: Capsule())
                                                    .padding(6)
                                            }
                                            .zoomSource(sourceID, in: zoom)

                                        Text(item.title)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(Palette.ink)
                                            .lineLimit(1)
                                            .frame(width: 104, alignment: .leading)

                                        Text(verbatim: "最近 \(RecordDate.short(item.latestDate))")
                                            .font(Typeface.mono(10.5))
                                            .foregroundStyle(Palette.muted)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

// MARK: - Tab 3：账单与日历 / 足迹

private struct LedgerTabPage: View {
    let stats: MovieStats
    let availableYears: [Int]
    let wide: Bool
    let zoom: Namespace.ID
    @Binding var calendarMonth: Int
    @Binding var calendarDay: Int?
    let onSelectYear: (Int) -> Void
    let onShowReport: () -> Void

    @Environment(MovieStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if wide {
                    HStack(alignment: .top, spacing: 18) {
                        VStack(alignment: .leading, spacing: 24) {
                            SpendingLedgerSection(
                                spending: stats.spending,
                                priceSpread: stats.priceSpread,
                                zoom: zoom
                            )
                            FootprintLinksSection(
                                stats: stats,
                                reportYear: stats.selectedYear ?? availableYears.first,
                                onShowReport: onShowReport
                            )
                        }
                        .frame(maxWidth: .infinity)

                        calendarOrYearlySection
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    SpendingLedgerSection(
                        spending: stats.spending,
                        priceSpread: stats.priceSpread,
                        zoom: zoom
                    )

                    calendarOrYearlySection

                    FootprintLinksSection(
                        stats: stats,
                        reportYear: stats.selectedYear ?? availableYears.first,
                        onShowReport: onShowReport
                    )
                }
            }
            .padding(.horizontal, wide ? 24 : 18)
            .padding(.top, 16)
            .padding(.bottom, 44)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var calendarOrYearlySection: some View {
        if let year = stats.selectedYear {
            NativeMonthCalendarSection(
                year: year,
                dayCounts: stats.dayCounts,
                dayRecordIDs: stats.dayRecordIDs,
                activeDays: stats.activeDays,
                busiestDay: stats.busiestDay,
                library: store.library,
                zoom: zoom,
                selectedMonth: $calendarMonth,
                selectedDay: $calendarDay
            )
        } else if !stats.yearlyTrend.isEmpty {
            YearlyBreakdownSection(
                yearly: stats.yearlyTrend,
                onSelectYear: onSelectYear
            )
        }
    }
}

private struct SpendingLedgerSection: View {
    let spending: [MovieStats.CurrencySpend]
    let priceSpread: MovieStats.PriceSpread?
    let zoom: Namespace.ID

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("票价账单")
                    .eyebrow()
                Spacer()
                if spending.count > 1 {
                    Text("\(spending.count) 种币种")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                if spending.isEmpty {
                    Text("暂未记录票价")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 12) {
                        ForEach(Array(spending.enumerated()), id: \.element.id) { index, item in
                            if index > 0 {
                                Rectangle().fill(Palette.hairline).frame(height: 1)
                            }
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: formatPrice(item.total, currency: item.currency))
                                        .font(Typeface.numeral(index == 0 ? 32 : 22, weight: .regular))
                                        .foregroundStyle(Palette.ink)
                                        .contentTransition(.numericText())
                                    Text("\(item.currency) · \(item.count) 场有票价")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Palette.muted)
                                }
                                Spacer(minLength: 8)
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("场均")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Palette.muted)
                                    Text(verbatim: StatsFormatting.averagePrice(item.average, currency: item.currency))
                                        .font(Typeface.mono(14, weight: .semibold))
                                        .foregroundStyle(Palette.accent)
                                        .contentTransition(.numericText())
                                }
                            }
                        }
                    }

                    // 票价分布三联条（最低 / 中位数 / 最高，最低与最高可点进票根）
                    if let spread = priceSpread, let primary = spending.first, primary.count >= 2 {
                        Rectangle().fill(Palette.hairline).frame(height: 1)

                        HStack(spacing: 0) {
                            NavigationLink(
                                value: MainRoute.detail(
                                    DetailRoute(
                                        recordID: spread.minRecordID,
                                        sourceID: "stats-price-min-\(spread.minRecordID)",
                                        scope: .list([spread.minRecordID])
                                    )
                                )
                            ) {
                                spreadColumn(
                                    label: "最低票价",
                                    price: formatPrice(spread.min, currency: spread.currency),
                                    caption: spread.minTitle,
                                    highlight: false
                                )
                            }
                            .buttonStyle(.plain)

                            Rectangle().fill(Palette.hairline).frame(width: 1, height: 34)

                            spreadColumn(
                                label: "中位数",
                                price: StatsFormatting.averagePrice(spread.median, currency: spread.currency),
                                caption: "单场中位",
                                highlight: false
                            )

                            Rectangle().fill(Palette.hairline).frame(width: 1, height: 34)

                            NavigationLink(
                                value: MainRoute.detail(
                                    DetailRoute(
                                        recordID: spread.maxRecordID,
                                        sourceID: "stats-price-max-\(spread.maxRecordID)",
                                        scope: .list([spread.maxRecordID])
                                    )
                                )
                            ) {
                                spreadColumn(
                                    label: "最高票价",
                                    price: formatPrice(spread.max, currency: spread.currency),
                                    caption: spread.maxTitle,
                                    highlight: true
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
            .card(radius: 18)
        }
    }

    private func spreadColumn(label: String, price: String, caption: String, highlight: Bool) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(Palette.muted)
            Text(verbatim: price)
                .font(Typeface.mono(13.5, weight: .semibold))
                .foregroundStyle(highlight ? Palette.accent : Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(caption)
                .font(.system(size: 10))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

/// 原生 7 列真实月历：触控面积充裕，点选日期下方直接展开当日海报与票根入口
private struct NativeMonthCalendarSection: View {
    let year: Int
    let dayCounts: [MovieStats.DayKey: Int]
    let dayRecordIDs: [MovieStats.DayKey: [String]]
    let activeDays: Int
    let busiestDay: MovieStats.BusiestDay?
    let library: Library
    let zoom: Namespace.ID
    @Binding var selectedMonth: Int
    @Binding var selectedDay: Int?

    private static let calendar = Calendar(identifier: .gregorian)
    private static let weekdays = ["日", "一", "二", "三", "四", "五", "六"]

    private var monthCountMap: [Int: Int] {
        var map: [Int: Int] = [:]
        for (key, count) in dayCounts {
            map[key.month, default: 0] += count
        }
        return map
    }

    private var firstWeekdayOffset: Int {
        guard let date = Self.calendar.date(from: DateComponents(year: year, month: selectedMonth, day: 1)) else {
            return 0
        }
        return Self.calendar.component(.weekday, from: date) - 1
    }

    private var daysInSelectedMonth: Int {
        guard let date = Self.calendar.date(from: DateComponents(year: year, month: selectedMonth, day: 1)),
              let range = Self.calendar.range(of: .day, in: .month, for: date) else {
            return 30
        }
        return range.count
    }

    private var selectedRecords: [MovieRecord] {
        guard let day = selectedDay else { return [] }
        let key = MovieStats.DayKey(month: selectedMonth, day: day)
        return (dayRecordIDs[key] ?? []).compactMap { library.record(id: $0) }
    }

    var body: some View {
        let monthCounts = monthCountMap
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: "\(year) 年观影日历")
                    .eyebrow()
                Spacer()
                if activeDays > 0 {
                    Text(verbatim: "共 \(activeDays) 个观影日")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                // 月份滚动选择器（有观影的月份带琥珀色小圆点）
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(1...12, id: \.self) { month in
                                let isCurrent = selectedMonth == month
                                let hasRecords = (monthCounts[month] ?? 0) > 0
                                Button {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        selectedMonth = month
                                        selectedDay = dayCounts.keys
                                            .filter { $0.month == month }
                                            .map(\.day)
                                            .min()
                                    }
                                } label: {
                                    VStack(spacing: 3) {
                                        Text(verbatim: "\(month)月")
                                            .font(.system(size: 12.5, weight: isCurrent ? .semibold : .medium))
                                            .foregroundStyle(
                                                isCurrent
                                                ? Color.black.opacity(0.88)
                                                : (hasRecords ? Palette.ink : Palette.muted.opacity(0.65))
                                            )
                                        Circle()
                                            .fill(
                                                hasRecords
                                                ? (isCurrent ? Color.black.opacity(0.6) : Palette.amber)
                                                : .clear
                                            )
                                            .frame(width: 4, height: 4)
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(
                                        isCurrent ? Palette.amber : Palette.ink.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                                .id(month)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: selectedMonth, initial: true) { _, target in
                        withAnimation(.snappy(duration: 0.24)) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }

                // 星期表头
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Self.weekdays, id: \.self) { w in
                        Text(w)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.muted)
                            .frame(maxWidth: .infinity)
                    }
                }

                // 7 列真实日期网格
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(0..<firstWeekdayOffset, id: \.self) { idx in
                        Color.clear
                            .frame(height: 38)
                            .id("pad-\(idx)")
                    }
                    ForEach(1...daysInSelectedMonth, id: \.self) { day in
                        let key = MovieStats.DayKey(month: selectedMonth, day: day)
                        let count = dayCounts[key] ?? 0
                        let isSelected = selectedDay == day
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                selectedDay = isSelected ? nil : day
                            }
                        } label: {
                            VStack(spacing: 1) {
                                Text(verbatim: String(day))
                                    .font(Typeface.mono(13, weight: count > 0 ? .bold : .regular))
                                    .foregroundStyle(dayTextColor(count: count))
                                if count >= 2 {
                                    Text(verbatim: "\(count)场")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(Color.black.opacity(0.75))
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .background(
                                dayBackground(count: count),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(Palette.ink, lineWidth: 1.6)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .sensoryFeedback(.selection, trigger: selectedDay)

                // 选中日期的当日票根抽屉
                dayDetailPanel

                // 底部图例与最忙日
                HStack(spacing: 8) {
                    if let busiest = busiestDay, busiest.count >= 2 {
                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                selectedMonth = busiest.month
                                selectedDay = busiest.day
                            }
                        } label: {
                            Text(verbatim: "最多 \(busiest.month)月\(busiest.day)日（\(busiest.count) 场）")
                                .foregroundStyle(Palette.accent)
                        }
                        .buttonStyle(.plain)
                    } else if activeDays == 0 {
                        Text("这一年暂无完整日期的记录")
                    } else {
                        Text("点按高亮日期查看票根")
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 6) {
                        legendDot(color: Palette.amber.opacity(0.32), label: "1场")
                        legendDot(color: Palette.amber, label: "2场+")
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
            }
            .padding(16)
            .card(radius: 18)
        }
    }

    @ViewBuilder
    private var dayDetailPanel: some View {
        if let day = selectedDay {
            let records = selectedRecords
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(verbatim: "\(selectedMonth) 月 \(day) 日")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(records.isEmpty ? Palette.muted : Palette.accent)
                    Spacer()
                    Text(records.isEmpty ? "未观影" : "\(records.count) 场")
                        .font(Typeface.mono(11, weight: .medium))
                        .foregroundStyle(Palette.muted)
                }

                if !records.isEmpty {
                    let ids = records.map(\.id)
                    VStack(spacing: 8) {
                        ForEach(records) { record in
                            let sourceID = "stats-cal-\(record.id)"
                            let route = DetailRoute(recordID: record.id, sourceID: sourceID, scope: .list(ids))
                            NavigationLink(value: MainRoute.detail(route)) {
                                HStack(spacing: 10) {
                                    PosterArt(path: library.poster(for: record)?.poster, title: record.title)
                                        .frame(width: 28, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        .zoomSource(sourceID, in: zoom)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(record.title)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(Palette.ink)
                                            .lineLimit(1)
                                        Text(dayRecordSubtitle(record))
                                            .font(.system(size: 11))
                                            .foregroundStyle(Palette.muted)
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 6)

                                    if let price = record.price {
                                        Text(verbatim: formatPrice(price, currency: record.currency))
                                            .font(Typeface.mono(11.5, weight: .medium))
                                            .foregroundStyle(Palette.ink)
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Palette.muted.opacity(0.65))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(12)
            .background(
                Palette.background.opacity(0.7),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
    }

    private func dayRecordSubtitle(_ record: MovieRecord) -> String {
        var parts: [String] = []
        if !isUnknownCinema(record.cinema) { parts.append(record.cinema) }
        if let short = record.posterFormat?.name, !short.isEmpty { parts.append(short) }
        return parts.isEmpty ? "观影记录" : parts.joined(separator: " · ")
    }

    private func dayBackground(count: Int) -> Color {
        switch count {
        case ...0: .clear
        case 1: Palette.amber.opacity(0.30)
        default: Palette.amber
        }
    }

    private func dayTextColor(count: Int) -> Color {
        switch count {
        case ...0: Palette.muted
        case 1: Palette.ink
        default: Color.black.opacity(0.88)
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .frame(width: 10, height: 10)
            Text(label)
        }
    }
}

/// 全部年份模式下，在第三栏提供可点击下钻的历年账单清单
private struct YearlyBreakdownSection: View {
    let yearly: [MovieStats.YearTrendPoint]
    let onSelectYear: (Int) -> Void

    var body: some View {
        let descending = Array(yearly.reversed())
        let maxCount = max(1, yearly.map(\.count).max() ?? 1)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("历年账单")
                    .eyebrow()
                Spacer()
                Text("点击进入单年统计")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            }

            VStack(spacing: 0) {
                ForEach(Array(descending.enumerated()), id: \.element.id) { index, point in
                    Button {
                        onSelectYear(point.year)
                    } label: {
                        HStack(spacing: 12) {
                            Text(verbatim: String(point.year))
                                .font(Typeface.numeral(22, weight: .regular))
                                .foregroundStyle(Palette.ink)
                                .frame(width: 56, alignment: .leading)

                            GeometryReader { geo in
                                let ratio = CGFloat(point.count) / CGFloat(maxCount)
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Palette.ink.opacity(0.06))
                                    Capsule()
                                        .fill(Palette.amber.opacity(0.85))
                                        .frame(width: max(8, geo.size.width * ratio))
                                }
                            }
                            .frame(height: 6)

                            VStack(alignment: .trailing, spacing: 1) {
                                Text(verbatim: "\(point.count) 场")
                                    .font(Typeface.mono(12.5, weight: .semibold))
                                    .foregroundStyle(Palette.ink)
                                if point.cnySpend > 0 {
                                    Text(verbatim: "¥\(Int(point.cnySpend.rounded()))")
                                        .font(Typeface.mono(10.5))
                                        .foregroundStyle(Palette.muted)
                                }
                            }
                            .frame(minWidth: 56, alignment: .trailing)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Palette.muted.opacity(0.65))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < descending.count - 1 {
                        Rectangle()
                            .fill(Palette.hairline)
                            .frame(height: 1)
                            .padding(.leading, 16)
                    }
                }
            }
            .card(radius: 18)
        }
    }
}

private struct FootprintLinksSection: View {
    let stats: MovieStats
    let reportYear: Int?
    let onShowReport: () -> Void

    @Environment(MovieStore.self) private var store

    var body: some View {
        let hasRegions = stats.uniqueRegions > 0 || store.library.regionCount > 0
        VStack(alignment: .leading, spacing: 10) {
            Text("足迹与回顾")
                .eyebrow()

            VStack(spacing: 0) {
                if hasRegions {
                    NavigationLink(value: MainRoute.viewingMap) {
                        linkRow(
                            icon: "map",
                            tint: Color(light: 0x059669, dark: 0x34D399),
                            title: "观影地图",
                            subtitle: "已点亮 \(max(stats.uniqueRegions, store.library.regionCount)) 座城市 · 查看城市与影院标点"
                        )
                    }
                    .buttonStyle(.plain)

                    Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 60)
                }

                NavigationLink(value: MainRoute.cinemas) {
                    linkRow(
                        icon: "building.2",
                        tint: Color(light: 0x0284C7, dark: 0x38BDF8),
                        title: "影院总览",
                        subtitle: "全部 \(store.library.cinemaCount) 家影院与院线分布"
                    )
                }
                .buttonStyle(.plain)

                if let reportYear {
                    Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 60)
                    Button(action: onShowReport) {
                        linkRow(
                            icon: "square.and.arrow.up",
                            tint: Palette.accent,
                            title: "生成 \(reportYear) 年度报告",
                            subtitle: "导出观影长图与分享卡片"
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .card(radius: 18)
        }
    }

    private func linkRow(icon: String, tint: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.muted.opacity(0.7))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

// MARK: - 制式下钻弹窗（点击任意制式查看对应场次）

private struct FormatRecordsSheet: View {
    let category: String
    let year: Int?

    @Environment(MovieStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Namespace private var sheetZoom

    private var matchingRecords: [MovieRecord] {
        store.library.records.filter { record in
            if let year, MovieStats.viewingYear(of: record) != year {
                return false
            }
            return formatCategory(format: record.format, special: record.special) == category
        }
    }

    var body: some View {
        let records = matchingRecords
        let ids = records.map(\.id)

        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                        let sourceID = "stats-fmt-\(record.id)"
                        let route = DetailRoute(recordID: record.id, sourceID: sourceID, scope: .list(ids))
                        NavigationLink(value: route) {
                            HStack(spacing: 12) {
                                PosterArt(path: store.library.poster(for: record)?.poster, title: record.title)
                                    .frame(width: 36, height: 54)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .zoomSource(sourceID, in: sheetZoom)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(record.title)
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(Palette.ink)
                                        .lineLimit(1)
                                    Text(rowSubtitle(record))
                                        .font(.system(size: 12))
                                        .foregroundStyle(Palette.muted)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 8)

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(verbatim: RecordDate.short(record.date))
                                        .font(Typeface.mono(11.5))
                                        .foregroundStyle(Palette.muted)
                                    if let price = record.price {
                                        Text(verbatim: formatPrice(price, currency: record.currency))
                                            .font(Typeface.mono(11.5, weight: .semibold))
                                            .foregroundStyle(Palette.accent)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if index < records.count - 1 {
                            Rectangle()
                                .fill(Palette.hairline)
                                .frame(height: 1)
                                .padding(.leading, 64)
                        }
                    }
                }
                .card(radius: 18)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(Palette.background)
            .navigationTitle(year.map { "\($0) 年 · \(category)" } ?? category)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("\(records.count) 场")
                        .font(Typeface.mono(12, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(Palette.accent)
                }
            }
            .navigationDestination(for: DetailRoute.self) { detail in
                MovieDetailPager(route: detail, store: store)
                    .zoomDestination(detail.sourceID, in: sheetZoom)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func rowSubtitle(_ record: MovieRecord) -> String {
        var parts: [String] = []
        if !isUnknownCinema(record.cinema) { parts.append(record.cinema) }
        let tags = [record.format, record.special ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        if !tags.isEmpty { parts.append(tags) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - 金额格式

private enum StatsFormatting {
    static func averagePrice(_ value: Double, currency: String) -> String {
        let rounded = (value * 10).rounded() / 10
        let number: String
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            number = String(format: "%.0f", rounded)
        } else {
            number = String(format: "%.1f", rounded)
        }
        return "\(currencySymbol(for: currency))\(number)"
    }
}

// MARK: - 图表原生手势层（不阻挡上下滚动、左右切页与全屏右滑返回；长按锁定后独占横向扫查）

private struct ChartTouchOverlay: UIViewRepresentable {
    let onTap: (CGPoint) -> Void
    let onScrub: (CGPoint) -> Void
    let onScrubEnd: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTap: onTap, onScrub: onScrub, onScrubEnd: onScrubEnd)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false

        let longPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        longPress.minimumPressDuration = 0.22
        longPress.allowableMovement = 12
        longPress.cancelsTouchesInView = false
        longPress.delaysTouchesBegan = false
        longPress.delegate = context.coordinator

        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(longPress)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.onScrub = onScrub
        context.coordinator.onScrubEnd = onScrubEnd
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.unlockCompetingGestures()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTap: (CGPoint) -> Void
        var onScrub: (CGPoint) -> Void
        var onScrubEnd: () -> Void
        private var didScrub = false
        private var lockedScrollViews: [(scrollView: UIScrollView, wasEnabled: Bool)] = []
        private weak var lockedContentPop: UIGestureRecognizer?
        private var contentPopWasEnabled = false
        private let haptic = UIImpactFeedbackGenerator(style: .light)

        init(
            onTap: @escaping (CGPoint) -> Void,
            onScrub: @escaping (CGPoint) -> Void,
            onScrubEnd: @escaping () -> Void
        ) {
            self.onTap = onTap
            self.onScrub = onScrub
            self.onScrubEnd = onScrubEnd
        }

        deinit {
            unlockCompetingGestures()
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let view = gestureRecognizer.view else { return true }
            var current = view.superview
            while let candidate = current {
                if let scrollView = candidate as? UIScrollView,
                   scrollView.isDragging || scrollView.isDecelerating {
                    return false
                }
                current = candidate.superview
            }
            return true
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, !didScrub else {
                didScrub = false
                return
            }
            onTap(recognizer.location(in: recognizer.view))
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                didScrub = true
                lockCompetingGestures(from: recognizer.view)
                haptic.impactOccurred()
                onScrub(recognizer.location(in: recognizer.view))
            case .changed:
                onScrub(recognizer.location(in: recognizer.view))
            case .ended, .cancelled, .failed:
                let wasScrubbing = didScrub
                unlockCompetingGestures()
                if wasScrubbing {
                    onScrubEnd()
                }
                DispatchQueue.main.async { [weak self] in
                    self?.didScrub = false
                }
            default:
                break
            }
        }

        private func lockCompetingGestures(from view: UIView?) {
            unlockCompetingGestures()
            guard let view else { return }

            var current = view.superview
            while let candidate = current {
                if let scrollView = candidate as? UIScrollView {
                    lockedScrollViews.append((scrollView, scrollView.isScrollEnabled))
                    scrollView.isScrollEnabled = false
                }
                current = candidate.superview
            }

            if #available(iOS 26.0, *) {
                var responder: UIResponder? = view.next
                while let next = responder {
                    if let nav = next as? UINavigationController,
                       let contentPop = nav.interactiveContentPopGestureRecognizer {
                        lockedContentPop = contentPop
                        contentPopWasEnabled = contentPop.isEnabled
                        contentPop.isEnabled = false
                        break
                    }
                    responder = next.next
                }
            }
        }

        func unlockCompetingGestures() {
            for entry in lockedScrollViews {
                entry.scrollView.isScrollEnabled = entry.wasEnabled
            }
            lockedScrollViews.removeAll()

            if let contentPop = lockedContentPop {
                contentPop.isEnabled = contentPopWasEnabled
                lockedContentPop = nil
                contentPopWasEnabled = false
            }
        }
    }
}

// MARK: - 分页手势与对齐辅助

/// 让横向分页 ScrollView 礼让系统返回手势：边缘返回全页可用；停在第一页（趋势）时支持全屏任意位置右滑直接触发系统返回
private struct PagingPopBridge: UIViewRepresentable {
    let isAtFirstPage: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onMoveToWindow = { [weak view] in
            guard let view else { return }
            context.coordinator.configure(from: view, isAtFirstPage: isAtFirstPage)
        }
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        uiView.onMoveToWindow = { [weak uiView] in
            guard let uiView else { return }
            context.coordinator.configure(from: uiView, isAtFirstPage: isAtFirstPage)
        }
        context.coordinator.configure(from: uiView, isAtFirstPage: isAtFirstPage)
    }

    static func dismantleUIView(_ uiView: AnchorView, coordinator: Coordinator) {
        coordinator.tearDown()
    }

    final class AnchorView: UIView {
        var onMoveToWindow: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onMoveToWindow?()
            if window != nil {
                DispatchQueue.main.async { [weak self] in
                    self?.onMoveToWindow?()
                }
            }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private let preemptor = RightSwipePopPreemptor()
        private weak var attachedScrollView: UIScrollView?
        private weak var configuredEdgePop: UIGestureRecognizer?
        private weak var configuredEdgeScrollView: UIScrollView?

        func configure(from anchor: UIView, isAtFirstPage: Bool) {
            guard let scrollView = findScrollView(from: anchor) else { return }
            scrollView.bounces = !isAtFirstPage
            scrollView.alwaysBounceHorizontal = !isAtFirstPage

            if attachedScrollView !== scrollView {
                attachedScrollView?.removeGestureRecognizer(preemptor)
                preemptor.delegate = self
                preemptor.targetScrollView = scrollView
                scrollView.addGestureRecognizer(preemptor)
                scrollView.panGestureRecognizer.require(toFail: preemptor)
                attachedScrollView = scrollView
            }

            let nav = findNavigationController(from: anchor)
            if let edgePop = nav?.interactivePopGestureRecognizer,
               configuredEdgeScrollView !== scrollView || configuredEdgePop !== edgePop {
                scrollView.panGestureRecognizer.require(toFail: edgePop)
                configuredEdgeScrollView = scrollView
                configuredEdgePop = edgePop
            }

            let hasContentPop: Bool
            if #available(iOS 26.0, *), let contentPop = nav?.interactiveContentPopGestureRecognizer {
                hasContentPop = contentPop.isEnabled
            } else {
                hasContentPop = false
            }
            preemptor.isEnabledForFirstPage = isAtFirstPage && hasContentPop
        }

        func tearDown() {
            attachedScrollView?.removeGestureRecognizer(preemptor)
            attachedScrollView = nil
            preemptor.targetScrollView = nil
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        private func findScrollView(from view: UIView) -> UIScrollView? {
            var current = view.superview
            while let candidate = current {
                if let scrollView = candidate as? UIScrollView { return scrollView }
                current = candidate.superview
            }
            return nil
        }

        private func findNavigationController(from view: UIView) -> UINavigationController? {
            var responder: UIResponder? = view.next
            while let current = responder {
                if let nav = current as? UINavigationController { return nav }
                responder = current.next
            }
            return nil
        }
    }
}

/// 在第一页（contentOffset.x ≈ 0）检测到向右滑动意图时，立刻撤销分页 ScrollView 对该次触摸的拦截，让导航栏全屏返回手势接管
private final class RightSwipePopPreemptor: UIGestureRecognizer {
    var isEnabledForFirstPage = false
    weak var targetScrollView: UIScrollView?
    private var startPoint: CGPoint = .zero

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func reset() {
        super.reset()
        startPoint = .zero
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard isEnabledForFirstPage,
              touches.count == 1,
              let touch = touches.first,
              let scrollView = targetScrollView,
              scrollView.contentOffset.x <= -scrollView.adjustedContentInset.left + 2 else {
            state = .failed
            return
        }
        startPoint = touch.location(in: view)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard isEnabledForFirstPage,
              let touch = touches.first,
              let scrollView = targetScrollView,
              scrollView.contentOffset.x <= -scrollView.adjustedContentInset.left + 2 else {
            state = .failed
            return
        }
        let point = touch.location(in: view)
        let dx = point.x - startPoint.x
        let dy = point.y - startPoint.y
        guard abs(dx) > 4 || abs(dy) > 4 else { return }

        if dx > 0 && abs(dx) > abs(dy) * 1.1 {
            scrollView.panGestureRecognizer.isEnabled = false
            scrollView.panGestureRecognizer.isEnabled = true
        }
        state = .failed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .failed
    }
}

private struct KeepsStatsPageAligned: ViewModifier {
    let current: StatsView.StatsSection
    let proxy: ScrollViewProxy

    @State private var idle = true

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollPhaseChange { _, phase in
                    idle = phase == .idle
                }
                .onScrollGeometryChange(for: StatsPagerLayout.self) { geometry in
                    StatsPagerLayout(pageWidth: geometry.containerSize.width, contentWidth: geometry.contentSize.width)
                } action: { _, _ in
                    guard idle else { return }
                    proxy.scrollTo(current, anchor: .leading)
                }
        } else {
            content
        }
    }
}

private struct StatsPagerLayout: Equatable {
    var pageWidth: CGFloat
    var contentWidth: CGFloat
}
