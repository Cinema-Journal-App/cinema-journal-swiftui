import Foundation
import MovieTrackerCore

/// 工具箱里各项整理工具的候选，在后台一次算好
struct CleanupReport: Sendable {
    let cinemaMerges: [CinemaMerge]
    let titles: TitleReport

    func pendingCinemaMerges(ignoring ignored: IgnoreList, in library: Library) -> [CinemaMerge] {
        cinemaMerges.filter { !$0.isIgnored(by: ignored.ids, among: library.cinemaIDs) }
    }
}

/// 用户点过「不是同一家」「忽略」的候选，只存在本机（@AppStorage 用）
struct IgnoreList: RawRepresentable, Equatable {
    static let cinemaMerges = "ignoredCinemaMerges"
    static let titleFixes = "ignoredTitleFixes"

    var ids: Set<String>

    init(ids: Set<String> = []) { self.ids = ids }

    init?(rawValue: String) {
        // 偏好按行存放。影院建议的跨端 ID 用换行分隔城市和名称组。
        ids = Set(rawValue.split(separator: "\n").map { $0.replacingOccurrences(of: "\u{1E}", with: "\n") })
    }

    var rawValue: String {
        ids.sorted().map { $0.replacingOccurrences(of: "\n", with: "\u{1E}") }.joined(separator: "\n")
    }

    func contains(_ id: String) -> Bool { ids.contains(id) }
    mutating func insert(_ id: String) { ids.insert(id) }
}

extension CinemaID {
    var cityLabel: String { city.isEmpty ? "未填城市" : city }
}

/// 一家影院的概况：影院总览和单家影院页用
struct CinemaSummary: Identifiable, Hashable {
    let id: CinemaID
    let chain: String
    let visits: Int
    let firstDate: String
    let lastDate: String
    /// 折合人民币
    let spend: Double
    /// 常看的制式（按场次）
    let formats: [String]

    var name: String { id.name }
    var region: String { id.city }
    var isUnknown: Bool { isUnknownCinema(name) }
    var displayName: String { isUnknown ? "未填写的影院" : name }
}
