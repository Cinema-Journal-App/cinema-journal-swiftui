import SwiftUI
import UIKit
import MovieTrackerCore

extension View {
    func mainNavigationBar(unified: Bool) -> some View {
        background {
            if #available(iOS 26.0, *) {
                MainNavigationBar(unified: unified)
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(unified ? .hidden : .automatic, for: .navigationBar)
    }
}

/// 仅遮住系统栏的绘制，保留侧滑返回和手势取消时的安全区布局。
private struct MainNavigationBar: UIViewControllerRepresentable {
    let unified: Bool
    @Environment(MainNavigation.self) private var navigation

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.navigation = navigation
        controller.unified = unified
        controller.updateBar()
    }

    final class Controller: UIViewController {
        var unified = false
        weak var navigation: MainNavigation?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            updateBar()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard unified, let navigation, let transition = navigationController?.transitionCoordinator,
                  transition.isInteractive else { return }
            let depth = navigation.path.count
            transition.notifyWhenInteractionChanges { context in
                if !context.isCancelled, navigation.path.count == depth {
                    navigation.finishingPop = true
                }
            }
        }

        func updateBar() {
            guard let bar = navigationController?.navigationBar else { return }
            let masked = bar.mask != nil
            guard masked != unified else { return }
            bar.mask = unified ? UIView() : nil
            bar.isUserInteractionEnabled = !unified
            bar.accessibilityElementsHidden = unified
        }
    }
}

/// 系统工具栏自己决定按钮尺寸；浮动栏把完整的 44pt 触控区域放在标签里，菜单也能点到边缘。
struct MainBarIcon: View {
    let symbol: String
    var color = Palette.ink
    var diameter: CGFloat?
    @Environment(\.usesUnifiedTopBar) private var unified

    var body: some View {
        let icon = Image(systemName: symbol).foregroundStyle(color)
        if let diameter = diameter ?? (unified ? 44 : nil) {
            icon.font(.system(size: 17, weight: .medium))
                .imageScale(.large)
                .frame(width: diameter, height: diameter)
                .contentShape(Rectangle())
        } else {
            icon
        }
    }
}

struct DetailBarActions: View {
    let pager: DetailPagerState
    var diameter: CGFloat = 44

    var body: some View {
        Group {
            Button(action: pager.play) { MainBarIcon(symbol: "play.rectangle", diameter: diameter) }
                .accessibilityLabel("放映全部")
            Button(action: pager.share) { MainBarIcon(symbol: "square.and.arrow.up", diameter: diameter) }
                .accessibilityLabel("分享票根")
            Button(action: pager.edit) { MainBarIcon(symbol: "pencil", diameter: diameter) }
                .accessibilityLabel("编辑")
        }
        .buttonStyle(.plain)
        .disabled(pager.record == nil)
    }
}

/// 首页、同树详情与导航栈共用两侧的玻璃。右端固定，只改变胶囊宽度和内部操作。
@available(iOS 26.0, *)
struct UnifiedTopBarOverlay<HomeMenus: View>: View {
    let controller: TicketTransitionController
    let safeAreaInsets: EdgeInsets
    @ViewBuilder let homeMenus: () -> HomeMenus

    @Environment(MainNavigation.self) private var navigation
    @Environment(MovieStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass

    private var route: MainRoute? {
        if let destination = navigation.barRoute { return destination }
        if controller.enterLaunched, !controller.isClosing, let session = controller.session {
            return .detail(session.route)
        }
        return nil
    }

    private var title: String? {
        switch route {
        case .stats: "观影统计"
        case .statsYear(let year): "\(navigation.statsDrillYear ?? year) 年统计"
        case .cinemas: "影院总览"
        case .cinemaMerge: "影院合并与纠错"
        case .titleFix: "片名纠错"
        case .viewingMap where store.library.regionCount == 0: "观影地图"
        default: nil
        }
    }

    private func trailingWidth(in width: CGFloat) -> CGFloat {
        switch route {
        case .search: max(0, width - 60)
        case .stats, .statsYear: store.records.isEmpty ? 0 : 44
        case .cinema, .cinemas: 44
        case .viewingMap: store.library.regionCount == 0 ? 0 : 44
        case .cinemaMerge, .titleFix: 0
        case .detail: 158
        case nil: store.records.isEmpty ? 103 : 158
        }
    }

    /// 让出标题和搜索文字的位置，再显示新图标。
    private var replacement: AnyTransition {
        if reduceMotion { return .identity }
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.14).delay(0.10)),
            removal: .opacity.animation(.easeOut(duration: 0.08))
        )
    }

    var body: some View {
        GeometryReader { geo in
            let width = trailingWidth(in: geo.size.width)
            GlassEffectContainer(spacing: 10) {
                ZStack {
                    if let title {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 54)
                            .accessibilityAddTraits(.isHeader)
                            .id(title)
                            .transition(replacement)
                    }
                    HStack(spacing: 0) {
                        if route != nil || !store.records.isEmpty {
                            leadingButton
                        }
                        Spacer(minLength: 0)
                    }
                    if case .detail = route, let pager = navigation.detail {
                        pageNumber(pager, available: geo.size.width - width)
                    }
                    if width > 0 {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            ZStack(alignment: .trailing) {
                                actions
                                    .frame(width: width, height: 44, alignment: .trailing)
                                    .id(route)
                                    .transition(replacement)
                            }
                            .frame(width: width, height: 44, alignment: .trailing)
                            .clipShape(Capsule())
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .glassEffectID("trailing", in: glass)
                            .glassEffectTransition(.materialize)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.91), value: route)
        }
        .padding(.horizontal, 20)
        .padding(.leading, safeAreaInsets.leading)
        .padding(.trailing, safeAreaInsets.trailing)
        .frame(height: 44)
        .padding(.top, max(8, safeAreaInsets.top))
        .background {
            if title != nil {
                LinearGradient(colors: [Palette.background, Palette.background.opacity(0.94), .clear],
                               startPoint: .center, endPoint: .bottom)
                    .padding(.bottom, -12)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(!navigation.finishingPop)
        .ignoresSafeArea()
    }

    private var leadingButton: some View {
        let back = route != nil
        return Button {
            if !navigation.path.isEmpty {
                navigation.path.removeLast()
            } else if back {
                navigation.detail?.closeOverlay?()
            } else if !controller.blocksHomeInteraction {
                navigation.path.append(.stats)
            }
        } label: {
            MainBarIcon(symbol: back ? "chevron.left" : "chart.bar")
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        }
        .accessibilityLabel(back ? "返回" : "观影统计")
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID("leading", in: glass)
    }

    @ViewBuilder
    private func pageNumber(_ pager: DetailPagerState, available: CGFloat) -> some View {
        if pager.ids.count > 1, let current = pager.current, let index = pager.ids.firstIndex(of: current) {
            let compact = sizeClass == .compact
            Text(verbatim: "\(index + 1) / \(pager.ids.count)")
                .font(Typeface.mono(12))
                .foregroundStyle(Palette.ink.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .glassEffect(.regular, in: .capsule)
                .glassEffectID("pagePill", in: glass)
                .glassEffectTransition(.materialize)
                .accessibilityLabel("第 \(index + 1) 部，共 \(pager.ids.count) 部，左右滑动切换")
                .modifier(DetailPagePillDragFade(controller: controller))
                .frame(maxWidth: compact ? max(0, available - 68) : nil, alignment: .leading)
                .padding(.leading, compact ? 60 : 0)
                .frame(maxWidth: .infinity, alignment: compact ? .leading : .center)
        }
    }

    @ViewBuilder
    private var actions: some View {
        @Bindable var navigation = navigation
        switch route {
        case nil:
            HStack(spacing: 11) {
                if !store.records.isEmpty {
                    iconButton("magnifyingglass", "搜索与筛选") { navigation.path.append(.search) }
                }
                homeMenus()
            }
            .padding(.horizontal, 2)
            .disabled(controller.blocksHomeInteraction)
        case .detail:
            if let pager = navigation.detail {
                HStack(spacing: 11) {
                    DetailBarActions(pager: pager)
                }
                .padding(.horizontal, 2)
            }
        case .stats, .statsYear:
            iconButton("square.and.arrow.up", "年度报告") { navigation.showReport = true }
        case .search:
            HStack(spacing: 0) {
                SearchField(text: $navigation.filter.query,
                            prompt: sizeClass == .compact ? "片名、影院、城市…" : "片名、影院、城市、制式、备注",
                            active: $navigation.searchActive)
                    .accessibilityHint("也可以搜索制式和备注")
                Divider().frame(height: 20)
                SearchLayoutButton()
            }
            .padding(.leading, 15)
            .padding(.trailing, 5)
        case .cinemas:
            CinemaSortMenu(sort: $navigation.cinemaSort)
        case .cinema:
            CinemaMenu(sheet: $navigation.cinemaSheet).disabled(!navigation.canEditCinema)
        case .viewingMap:
            let full = navigation.mapFullscreen
            iconButton(full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                       full ? "退出全屏" : "全屏地图") {
                navigation.mapFullscreen.toggle()
            }
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            .animation(reduceMotion ? nil : .smooth(duration: 0.36), value: full)
        case .cinemaMerge, .titleFix:
            EmptyView()
        }
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { MainBarIcon(symbol: symbol) }
            .accessibilityLabel(label)
    }
}

/// 页码跟随下拉淡出，整条顶栏不订阅逐帧拖动进度。
private struct DetailPagePillDragFade: ViewModifier {
    let controller: TicketTransitionController

    func body(content: Content) -> some View {
        let opacity = max(0, 1 - controller.drag.progress * 2.4)
        content.visualEffect { view, _ in view.opacity(opacity) }
    }
}

@available(iOS 26.0, *)
struct InlineSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        SearchField(text: $text, prompt: prompt)
            .padding(.leading, 15)
            .frame(height: 44)
            .glassEffect(.regular, in: .capsule)
    }
}

private struct SearchField: View {
    @Binding var text: String
    let prompt: String
    var active: Binding<Bool>?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .focused($focused)
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { focused = false }
            if !text.isEmpty {
                Button {
                    text = ""
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.trailing, text.isEmpty ? 8 : 0)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: active?.wrappedValue, initial: true) { _, requested in
            if let requested { focused = requested }
        }
        .onChange(of: focused) { _, value in active?.wrappedValue = value }
    }
}
