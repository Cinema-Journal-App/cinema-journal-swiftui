import Foundation

// 认出的票按你自己的记录校正：片名、影院、影厅用你记过的写法，特效厅按这个厅以前的记录补，
// 影院历史按城市区分。都只影响表单里先填什么，保存前你都能改

/// 你记过的名字
public struct KnownNames: Sendable {
    public var titles: [String]
    /// 按去的次数排
    public var cinemas: [String]
    public var regionByCinema: [String: String]
    public var hallsByCinema: [CinemaID: [String]]
    /// 每家影院各影厅最常标注的特效厅
    public var specialByHall: [CinemaID: [String: String]]

    public init(
        titles: [String] = [],
        cinemas: [String] = [],
        regionByCinema: [String: String] = [:],
        hallsByCinema: [CinemaID: [String]] = [:],
        specialByHall: [CinemaID: [String: String]] = [:]
    ) {
        self.titles = titles
        self.cinemas = cinemas
        self.regionByCinema = regionByCinema
        self.hallsByCinema = hallsByCinema
        self.specialByHall = specialByHall
    }

    public init(records: [MovieRecord]) {
        self.init(
            titles: rankedValues(records.map(\.title)),
            cinemas: rankedValues(records.map(\.cinema).filter { !isUnknownCinema($0) }),
            regionByCinema: learnRegionMap(records)
        )
        let withHall = records.filter { !isUnknownCinema($0.cinema) && !$0.hall.isEmpty }
        for (id, visits) in Dictionary(grouping: withHall, by: \.cinemaID) {
            hallsByCinema[id] = rankedValues(visits.map(\.hall))
            // 没标特效厅的记录也算一票：这个厅多数时候是普通场就不补
            specialByHall[id] = Dictionary(grouping: visits, by: \.hall).compactMapValues { rows in
                let values = rows.map { $0.special ?? "" }
                guard let top = rankedValues(values).first,
                      values.filter({ $0 == top }).count > values.filter(\.isEmpty).count else { return nil }
                return top
            }
        }
    }

    static func hallKey(_ cinema: String, _ hall: String) -> String { "\(cinema)|\(hall)" }
}

/// 改过的识别结果：下次认出同样的字直接用改后的写法。只存在本机，不同步
public struct TicketAliases: Codable, Equatable, Sendable {
    public var titles: [String: String] = [:]
    public var cinemas: [String: String] = [:]
    /// 键是分店标识和票面影厅名。
    public var halls: [String: String] = [:]

    public init() {}

    func title(for recognized: String) -> String? { titles[comparableName(recognized)] }
    func cinema(for recognized: String, city: String, known: KnownNames) -> String? {
        let key = comparableName(recognized)
        if city.isEmpty {
            guard !known.cinemas.contains(recognized) || known.regionByCinema[recognized] != nil else { return nil }
            return cinemas[key]
        }
        if let local = cinemas[CinemaID(city: city, name: key).key] { return local }
        guard let previous = cinemas[key], known.regionByCinema[previous] == city else { return nil }
        return previous
    }

    func hall(for recognized: String, at cinema: CinemaID, known: KnownNames) -> String? {
        let hall = comparableName(recognized)
        if let alias = halls[KnownNames.hallKey(cinema.key, hall)] { return alias }
        // 旧别名没有城市，同名异地时不能判断它属于哪家分店。
        guard known.regionByCinema[cinema.name] == cinema.city || !known.cinemas.contains(cinema.name) else { return nil }
        return halls[KnownNames.hallKey(cinema.name, hall)]
    }

    /// 保存时对照：认出的写法被改成了别的，记下来；改回认出的样子就删掉。返回有没有变
    @discardableResult
    public mutating func learn(recognized: TicketDraft, saved: MovieRecord) -> Bool {
        let before = self
        // 片名只记错字式的改法：本机猜错了行（比如把广告语当片名）改成别的片，下次不能照搬
        let a = nameSkeleton(recognized.title), b = nameSkeleton(saved.title)
        let misread = a.contains(b) || b.contains(a) || bigramSimilarity(a, b) >= 0.5
        Self.remember(&titles, recognized.title, misread ? saved.title : "")
        if recognized.city.isEmpty || recognized.city == saved.region {
            Self.remember(&cinemas, recognized.cinema, saved.cinema, city: recognized.city)
        }
        if !saved.cinema.isEmpty, !recognized.hall.isEmpty {
            let key = KnownNames.hallKey(saved.cinemaID.key, comparableName(recognized.hall))
            if saved.hall.isEmpty || comparableName(saved.hall) == comparableName(recognized.hall) {
                halls[key] = nil
            } else {
                halls[key] = saved.hall
            }
        }
        return self != before
    }

    private static func remember(_ table: inout [String: String], _ recognized: String, _ saved: String, city: String = "") {
        let name = comparableName(recognized)
        guard !name.isEmpty else { return }
        let key = city.isEmpty ? name : CinemaID(city: city, name: name).key
        if saved.isEmpty || comparableName(saved) == name {
            table[key] = nil
        } else {
            table[key] = saved
            // 别让表无限长：最多记 300 条，多了丢掉任意一条旧的
            if table.count > 300, let drop = table.keys.first(where: { $0 != key }) { table[drop] = nil }
        }
    }
}

/// 校正后的票和要告诉用户的事
public struct GroundedTicket: Equatable, Sendable {
    public enum CinemaNote: Equatable, Sendable {
        /// 换成了你记过的写法，票面原样是 original
        case replaced(original: String)
        /// 按你上次的改法换的，票面原样是 original
        case remembered(original: String)
        /// 可能是你去过的这家，只提示
        case suggestion(String)
    }

    /// 校正后的内容
    public var draft: TicketDraft
    /// 认出来的原样（记改法用）
    public var recognized: TicketDraft
    public var cinemaNote: CinemaNote?
    /// 特效厅是按这个厅以前的记录补的
    public var rememberedSpecial = false
    /// 票面未写城市时，只用能唯一确定的历史城市补全。
    public var region = ""
}

public func groundTicket(_ scanned: TicketDraft, known: KnownNames, aliases: TicketAliases = TicketAliases()) -> GroundedTicket {
    var d = scanned
    var result = GroundedTicket(draft: scanned, recognized: scanned)

    if !d.title.isEmpty {
        // 猜出的片名正好是你记过的片：多半没猜错
        if let alias = aliases.title(for: d.title) {
            d.title = alias
            d.uncertain.remove(.title)
        } else if let hit = matchTitle(d.title, among: known.titles) {
            d.title = hit
            d.uncertain.remove(.title)
        }
    }

    if !d.cinema.isEmpty {
        if let alias = aliases.cinema(for: d.cinema, city: d.city, known: known) {
            if comparableName(alias) != comparableName(d.cinema) { result.cinemaNote = .remembered(original: d.cinema) }
            d.cinema = alias
            d.uncertain.remove(.cinema)
        } else {
            switch matchCinema(d.cinema, among: known.cinemas, city: d.city, regionByCinema: known.regionByCinema) {
            case .same(let name):
                d.cinema = name
                d.uncertain.remove(.cinema)
            case .likely(let name):
                result.cinemaNote = .replaced(original: d.cinema)
                d.cinema = name
            case .maybe(let name):
                result.cinemaNote = .suggestion(name)
            case .none:
                break
            }
        }
    }

    result.region = d.city.isEmpty ? known.regionByCinema[d.cinema] ?? "" : d.city
    let cinema = CinemaID(city: result.region, name: d.cinema)
    if !d.hall.isEmpty, !d.cinema.isEmpty {
        if let alias = aliases.hall(for: d.hall, at: cinema, known: known) {
            d.hall = alias
        } else if let hit = matchHall(d.hall, among: known.hallsByCinema[cinema] ?? []) {
            d.hall = hit
        }
    }

    if d.special == nil, !d.cinema.isEmpty, !d.hall.isEmpty,
       let special = known.specialByHall[cinema]?[d.hall] {
        d.special = special
        d.uncertain.insert(.special)
        result.rememberedSpecial = true
    }

    result.draft = d
    return result
}

extension TicketDraft {
    /// 认出的内容并进一条记录，返回改了哪些栏。
    /// 新增时（fillingGaps 为 false）认出的栏都填上，认不出的不动，免得把已经填好的清掉；
    /// 补全已有记录时（true）只填那条空着的栏，日期只在那条没写到哪天时换成票上的
    public func apply(to r: inout MovieRecord, region: String = "", fillingGaps: Bool) -> Set<TicketField> {
        var changed: Set<TicketField> = []
        /// blank：那条里这样的值也算空着（影院「?」、地区「未知」）
        func set(
            _ path: WritableKeyPath<MovieRecord, String>, _ value: String, _ field: TicketField,
            blank: (String) -> Bool = { $0.isEmpty }
        ) {
            let current = r[keyPath: path].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, current != value, !(fillingGaps && !blank(current)) else { return }
            r[keyPath: path] = value
            changed.insert(field)
        }
        set(\.title, title, .title)
        if !date.isEmpty, r.date != date, !fillingGaps || r.date.isEmpty || r.date.hasSuffix("?") {
            r.date = date
            changed.insert(.date)
        }
        set(\.cinema, cinema, .cinema, blank: { $0.isEmpty || isUnknownCinema($0) })
        set(\.hall, hall, .hall)
        set(\.seat, seat, .seat)
        set(\.region, region, .city, blank: { $0.isEmpty || $0 == "未知" })
        // 票面没印制式时默认 2D，不盖掉手填的制式。
        let defaultFormat = format == "2D" && uncertain.contains(.format)
        if !format.isEmpty, r.format != format, r.format.isEmpty || r.format == "2D" || (!fillingGaps && !defaultFormat) {
            r.format = format
            changed.insert(.format)
        }
        if let price, !fillingGaps || r.price == nil {
            if r.price != price {
                r.price = price
                changed.insert(.price)
            }
            if r.currency != currency {
                r.currency = currency
                changed.insert(.currency)
            }
        } else if !fillingGaps, price == nil, r.price == nil, r.currency == "CNY", currency != r.currency {
            r.currency = currency
            changed.insert(.currency)
        }
        if let special, r.special != special, !fillingGaps || r.special == nil {
            r.special = special
            changed.insert(.special)
        }
        if let note, r.note != note, !fillingGaps || r.note == nil {
            r.note = note
            changed.insert(.note)
        }
        return changed
    }
}
