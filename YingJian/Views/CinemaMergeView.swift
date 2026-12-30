import SwiftUI
import MovieTrackerCore

/// 影院合并与纠错：列出可能是同一家的影院，选一个名字合并；也能点「不是同一家」忽略
struct CinemaMergeView: View {
    @Environment(MovieStore.self) private var store
    @AppStorage(IgnoreList.cinemaMerges) private var ignored = IgnoreList()

    var body: some View {
        let pending = store.cleanup?.pendingCinemaMerges(ignoring: ignored, in: store.library) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("同一城市里，这些名字可能指向同一家影院。选一个要保留的名字，合并后会同步到其他设备。")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if store.cleanup == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                } else if pending.isEmpty {
                    ContentUnavailableView(
                        "没发现重复的影院",
                        systemImage: "checkmark.seal",
                        description: Text("名字写错了、或者两家其实是同一家，可以在影院总览里打开影院，用右上角的菜单改名或并入")
                    )
                    .padding(.top, 20)
                } else {
                    ForEach(pending) { merge in
                        MergeCard(merge: merge) {
                            withAnimation { ignored.insert(merge.id) }
                        }
                    }
                }

                if !ignored.ids.isEmpty {
                    Button("恢复已忽略的 \(ignored.ids.count) 组") {
                        withAnimation { ignored = IgnoreList() }
                    }
                    .font(.system(size: 14))
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        .navigationTitle("影院合并与纠错")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.revision) { await store.refreshCleanup() }
    }
}

private struct MergeCard: View {
    let merge: CinemaMerge
    let onIgnore: () -> Void

    @Environment(MovieStore.self) private var store
    @State private var keep: String
    @State private var confirming = false

    init(merge: CinemaMerge, onIgnore: @escaping () -> Void) {
        self.merge = merge
        self.onIgnore = onIgnore
        _keep = State(initialValue: merge.names[0])
    }

    private func id(_ name: String) -> CinemaID { CinemaID(city: merge.city, name: name) }
    private func visits(_ name: String) -> Int { store.library.records(atCinema: id(name)).count }
    private var total: Int { merge.names.reduce(0) { $0 + visits($1) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("\(id(keep).cityLabel) · \(reason)", systemImage: merge.reason == .sameName ? "equal.circle" : "questionmark.circle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(merge.reason == .sameName ? Palette.accent : Palette.muted)

            VStack(spacing: 0) {
                ForEach(Array(merge.names.enumerated()), id: \.element) { i, name in
                    Button { keep = name } label: { option(name) }
                        .buttonStyle(.plain)
                    if i < merge.names.count - 1 {
                        Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 40)
                    }
                }
            }

            HStack(spacing: 12) {
                Button {
                    confirming = true
                } label: {
                    Text("合并为所选")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(.black.opacity(0.85))
                Button(action: onIgnore) {
                    Text("不是同一家")
                        .font(.system(size: 14))
                        .padding(.vertical, 10)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .card()
        .confirmationDialog("合并成「\(keep)」？", isPresented: $confirming, titleVisibility: .visible) {
            Button("合并") {
                withAnimation { _ = store.renameCinemas(Set(merge.names), in: merge.city, to: keep) }
            }
        } message: {
            Text("「\(id(keep).cityLabel)」下的 \(total - visits(keep)) 条记录会改成「\(keep)」，合并后共 \(total) 场。会同步到其他设备。")
        }
    }

    private var reason: String {
        switch merge.reason {
        case .sameName: "只差全角半角、大小写或空格"
        case .similarName: "同城同院线，名字相近，确认一下是不是同一家"
        }
    }

    private func option(_ name: String) -> some View {
        let s = store.library.cinemaSummary(for: id(name))
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: keep == name ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 20))
                .foregroundStyle(keep == name ? Palette.accent : Palette.muted.opacity(0.6))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.system(size: 15, weight: keep == name ? .semibold : .regular))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                if let s {
                    Text("\(s.visits) 场 · \(dateSpan(s.firstDate, s.lastDate))")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
