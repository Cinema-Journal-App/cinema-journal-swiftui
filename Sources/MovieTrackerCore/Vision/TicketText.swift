import Foundation
import CoreGraphics

/// 本机文字识别读出的一行字，和它在图里的位置（左上角为原点；单位不限，只用来比大小、比上下）
public struct OCRLine: Equatable, Sendable {
    public var text: String
    public var box: CGRect

    public init(text: String, box: CGRect) {
        self.text = text
        self.box = box
    }
}

/// 票面文字按规则解析成各栏：本机识别（不用 AI）时用。
/// 规则移植自网页版 src/lib/ocr.ts 的 parseTicketText，另外补了几条：
/// - 只有「12月20日」没有年份时按今天推年份（淘票票、猫眼的场次常这样写）
/// - 有好几个日期时挑后面跟着星期或时间、前面不是「下单」「支付」的那个，免得拿成购票日期
/// - 「IMAX3D」这种连写也认得出 3D；影院那行去掉「影院：」这类标签
/// - 票面上出现去过的城市时填进 city
public enum TicketText {
    public static func parse(
        _ fullText: String,
        lines: [OCRLine],
        knownRegions: [String] = [],
        today: Date = .now
    ) -> TicketDraft {
        let text = fullText
            .replacingOccurrences(of: "(", with: "（")
            .replacingOccurrences(of: ")", with: "）")
            .replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)

        var draft = TicketDraft()

        if let date = screeningDate(in: text, lines: lines, today: today) {
            draft.date = date.value
            if date.uncertain { draft.uncertain.insert(.date) }
        }

        // 主票和副券会重复印座位。纸票上的「4排12号」也记作「4排12座」。
        var seats: [String] = []
        for m in text.allMatches(#"(?<!\d)(\d{1,2}|[A-Za-z]) *排 *(\d{1,3}) *[座号]"#) {
            let seat = "\(m[1].uppercased())排\(m[2])座"
            if !seats.contains(seat) { seats.append(seat) }
        }
        if seats.isEmpty {
            for m in text.allMatches(#"(?:座位|座号|Seats?) *[:：]?\s*([A-Z]-?\d{1,2}(?: +[A-Z]-?\d{1,2})*)"#, caseInsensitive: true) {
                for code in m[1].uppercased().replacingOccurrences(of: "-", with: "").components(separatedBy: " ") {
                    if !seats.contains(code) { seats.append(code) }
                }
            }
        }
        draft.seat = seats.joined(separator: " ")

        readPrice(in: text, into: &draft)

        let blocks = lines.isEmpty ? text.components(separatedBy: .newlines) : lines.map(\.text)
        readCinema(in: blocks, into: &draft)
        draft.hall = hallName(in: text)

        // 影院招牌上的 IMAX 不代表这场电影的放映制式。
        let screening = text.replacingOccurrences(of: #"IMAX *(?:影城|电影院|影院)"#, with: "", options: [.regularExpression, .caseInsensitive])
        let dimension = screening.matches("(?<![0-9])3D(?![A-Za-z0-9])", caseInsensitive: true) ? "3D" : "2D"
        (draft.format, draft.special) = formatAndSpecial(screening, dimension: dimension)
        if draft.format == "2D", !screening.matches(#"(?<![0-9])2D(?![A-Za-z0-9])"#, caseInsensitive: true) {
            draft.uncertain.insert(.format)
        }

        // 备注关键词
        let notes = ["点映", "路演", "观影团", "国语", "粤语", "配音", "首映", "零点场", "包场"].filter { text.contains($0) }
        draft.note = notes.isEmpty ? nil : notes.joined(separator: " ")

        // 片名交给片库校正，未匹配时提示核对。
        draft.title = guessTitle(lines)
        if !draft.title.isEmpty { draft.uncertain.insert(.title) }

        // 城市：票面上出现了去过的城市（长的先比，「东莞」不会被「东」抢先）
        draft.city = knownRegions
            .filter { $0.count >= 2 }
            .sorted { $0.count > $1.count }
            .first { text.contains($0) } ?? ""

        return draft
    }

    // MARK: - 票价

    private static func readPrice(in text: String, into draft: inout TicketDraft) {
        let units = [
            ("HKD", #"HK\$|HKD|港币|港幣"#), ("MOP", #"MOP\$?|澳门币|澳門幣"#),
            ("TWD", #"NT\$|TWD|新台币|新台幣"#), ("USD", #"US\$|USD|美元"#),
            ("JPY", "JP[¥￥]|JPY|日元"), ("EUR", "€|EUR|欧元"), ("KRW", "₩|KRW|韩元"),
            ("CNY", "[¥￥]|CNY|人民币"),
        ]
        let symbol = "(?:" + units.map(\.1).joined(separator: "|") + ")"
        let number = #"(?:\d{1,3}(?:[,，]\d{3})+|\d+)(?:\.\d{1,2})?(?![\d.排号座年月日厅:/：-])"#
        let amount = #"(\#(symbol))? *(\#(number))"#
        let separator = #" *[:：]? *(?:\n *)?"#
        let labelled = ["实付(?:金额)?|实际支付", "应付|合计|总价|支付金额|付款金额|(?<!优惠)金额", "票 *价|Price"]
        for label in labelled {
            let prices = text.allMatchesWithRanges(#"(?:\#(label))\#(separator)\#(amount)"#, caseInsensitive: true)
            guard let (m, range) = prices.first else { continue }
            // 中英文标签错行时，同一栏可能读出两笔不同的钱；不把其中一笔服务费填成票价。
            let prefix = String(text[..<range.lowerBound].suffix(16))
            if prefix.matches(#"(?:服务费|手续费)[^\d\n]*$"#) ||
                prices.contains(where: { amountValue($0.groups[2]) != amountValue(m[2]) }) { return }
            setPrice(m[2], unit: m[1], uncertain: false)
            return
        }

        // 识别不出票价栏时，不把服务费、券面额或立减金额当票价。
        let fares = text.replacingOccurrences(
            of: #"(?:服务费|服务費|手续费|优惠(?:券|金额)?|立减|抵扣|平台券)\#(separator)\#(amount) *元?"#,
            with: "", options: .regularExpression
        )
        for m in fares.allMatches(#"(\#(symbol)) *(\#(number))|(\#(number)) *元"#, caseInsensitive: true) {
            setPrice(m[1].isEmpty ? m[3] : m[2], unit: m[1], uncertain: true)
            if draft.price != nil { return }
        }
        // 有些纸票在座位右侧只印两位小数的票款。
        if let m = fares.firstMatch(#"排 *\d{1,3}[座号] +(\d{1,4}\.\d\d)(?:\s|$)"#) {
            setPrice(m[1], unit: "", uncertain: true)
        }

        func amountValue(_ digits: String) -> Double? {
            Double(digits.replacingOccurrences(of: "[,，]", with: "", options: .regularExpression))
        }

        func setPrice(_ digits: String, unit: String, uncertain: Bool) {
            let source = unit.isEmpty ? text : unit
            let currency = units.first { source.matches($0.1, caseInsensitive: true) }?.0 ?? "CNY"
            let limit: Double = currency == "KRW" ? 200000 : 20000
            guard let value = amountValue(digits), value < limit, !uncertain || value > 0 else { return }
            draft.price = value
            draft.currency = currency
            if uncertain { draft.uncertain.insert(.price) }
        }
    }

    // MARK: - 影院与影厅

    private static func readCinema(in blocks: [String], into draft: inout TicketDraft) {
        let venue = #"影城|电影院|影院|戏院|戲院|电影城|電影城|电影中心|電影中心|电影资料馆"#
        let branch = #"（[^）]{1,25}）|[-·]?[\p{Han}A-Za-z0-9]{2,24}店"#
        var chinese = "", english = "", branchOnly = ""
        for block in blocks {
            let line = block.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: #"^(?:影院名称|电影院|影院|影城|地址)(?: *[:：] *| +)"#, with: "", options: .regularExpression)
            if line.matches(#"^[A-Z][A-Z0-9 .&'-]+ CINEMAS?(?: [\p{Han}A-Z0-9 ]+)?$"#, caseInsensitive: true) {
                if line.count > english.count { english = line }
                continue
            }
            let t = line.replacingOccurrences(of: "(", with: "（").replacingOccurrences(of: ")", with: "）")
                .replacingOccurrences(of: #"\s"#, with: "", options: .regularExpression)
            // 热敏纸上的「影城」容易糊掉；院线和分店仍清楚时，用这两部分和片库对照。
            if let suffix = t.firstMatch(#"（[^）]{1,24}店）$"#), cinemaChainKeyword(t) != nil {
                branchOnly = cinemaChain(t) + suffix[0]
            }
            guard !t.matches(#"^(?:影厅|片名|影片|特效厅|\d*号?(?:杜比|球幕|飞行)影院)"#),
                  let m = t.firstMatch(#"^[\p{Han}A-Za-z0-9·&+]{1,30}?(?:\#(venue))(?:\#(branch))?"#),
                  !m[0].matches(#"(?:杜比|球幕|飞行)影院$"#),
                  m[0].count > chinese.count else { continue }
            chinese = m[0]
        }
        draft.cinema = chinese.isEmpty ? english : chinese
        if draft.cinema.isEmpty, !branchOnly.isEmpty {
            draft.cinema = branchOnly
            draft.uncertain.insert(.cinema)
        }
    }

    private static func hallName(in text: String) -> String {
        // 横票的厅名紧跟标签，竖票的「影厅 座位」下面一行才是值。
        let label = #"(?<![号\d])(?:影 *厅(?:名称)?|放映厅|厅号)(?!服务) *[:：]? *(?:座位 *)?(?:\n *)?"#
        let name = #"(?:\d{1,2} *号 *)?(?:CINITY *LED|IMAX *激光|激光 *IMAX|[A-Za-z0-9\p{Han}+·]{1,14}?) *厅"#
        let house = #"House *\d{1,2}"#
        let auditorium = #"(?:杜比|球幕|飞行)影院"#
        if let m = text.firstMatch(#"\#(label)(?!影厅|放映厅|特效厅)(\#(name)|\#(house)|(?:\d{1,2}号)?\#(auditorium))"#, caseInsensitive: true) {
            return m[1]
        }
        // 副券可能把厅名折成两行，优先采用主票上带厅号的完整写法。
        var fallback = ""
        for m in text.allMatches(#"\#(house)|\d{1,2}号\#(auditorium)|\#(name)"#, caseInsensitive: true) {
            let hall = m[0]
            if hall.matches("影城|电影城|电影中心|戏院|戲院|服务费|检票|候场|大厅|^(?:影|放映|特效) *厅$") { continue }
            if hall.matches(#"^(?:\d{1,2} *(?:号|厅)|House)"#, caseInsensitive: true) { return hall }
            if fallback.isEmpty { fallback = hall }
        }
        return fallback
    }

    // MARK: - 日期

    /// 放映日期优先。只有售票时间时留空，避免把提前买票那天当作观影日。
    private static func screeningDate(in text: String, lines: [OCRLine], today: Date) -> (value: String, uncertain: Bool)? {
        var source = text
        // 连续八位数也可能是取票码，只读紧跟日期标签或在它正下方的值。右侧副券常会插在两行之间。
        let label = #"(?:放映|观影|场次)日期 *[:：]?"#
        if let heading = lines.first(where: { $0.text.matches(#"^\#(label)$"#) }),
           let below = lines.first(where: {
               $0.box.midY > heading.box.midY && $0.box.minY - heading.box.maxY < heading.box.height &&
               $0.box.minX <= heading.box.midX && $0.box.maxX >= heading.box.midX && $0.text.matches(#"^20\d{6}$"#)
           }) {
            source = heading.text + below.text + "\n" + source
        }
        source = source.replacingOccurrences(of: #"\#(label)\s*(20\d\d)(\d\d)(\d\d)(?!\d)"#,
                                             with: "放映日期 $1.$2.$3", options: .regularExpression)
        // 港澳英文票按日/月/年印刷，日月可能混淆时提示核对。
        source = source.replacingOccurrences(of: #"(?i)\bDate *[:：]? *(\d{1,2})/(\d{1,2})/(20\d\d)"#,
                                             with: "Date $3.$2.$1", options: .regularExpression)
        let pattern = #"(20\d{2})\s*[年.\-/]\s*(\d{1,2})\s*[月.\-/]\s*(\d{1,2})|(\d{1,2}) *月 *(\d{1,2}) *日"#
        var first: (String, Bool)?, timed: (String, Bool)?
        for (m, range) in source.allMatchesWithRanges(pattern) {
            let before = String(source[..<range.lowerBound].suffix(16))
            if before.matches(#"(?:售票|下单|购买|购票|支付|订单|付款|有效期)(?:时间|日期|至)?\s*[:：]?\s*$"#) { continue }
            let candidate: (String, Bool)
            if m[1].isEmpty {
                guard let value = inferYear(month: Int(m[4]) ?? 0, day: Int(m[5]) ?? 0, today: today) else { continue }
                candidate = (value, true)
            } else {
                guard let year = Int(m[1]), let month = Int(m[2]), let day = Int(m[3]),
                      DateComponents(year: year, month: month, day: day).isValidDate(in: Calendar(identifier: .gregorian)) else { continue }
                candidate = (normalizeDate("\(year).\(month).\(day)"), before.hasSuffix("Date ") && day <= 12)
            }
            if before.matches(#"(?:放映|观影|场次|开场)(?:时间|日期)?\s*[:：]?\s*$"#) { return candidate }
            let after = String(source[range.upperBound...].prefix(16))
            if timed == nil, after.matches(#"^日? *(?:周[一二三四五六日天]|星期|\d{1,2}[:：]\d{2})"#) { timed = candidate }
            if first == nil { first = candidate }
        }
        return timed ?? first
    }

    /// 只有月日时推年份：今年这天在两个月以内的未来（买了还没看）或已经过去，就是今年；再远就是去年的票
    static func inferYear(month: Int, day: Int, today: Date) -> String? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let year = calendar.component(.year, from: today)
        guard let candidate = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              calendar.component(.day, from: candidate) == day else { return nil }
        let ahead = calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: candidate).day ?? 0
        return normalizeDate("\(ahead > 62 ? year - 1 : year).\(month).\(day)")
    }

    // MARK: - 制式

    /// 与网页版一致：特效厅关键词决定制式前缀和特效厅；IMAX 看不出氙灯还是激光，特效厅留给用户
    static func formatAndSpecial(_ text: String, dimension: String) -> (format: String, special: String?) {
        if text.matches("杜比影院|杜比视界") {
            // 「杜比影院」是旧标注，制式统一记成新标注「杜比视界」
            return ("杜比视界 \(dimension)", text.contains("杜比影院") ? "杜比影院" : "杜比视界·全景声厅")
        }
        if text.matches("CINITY\\s*LED", caseInsensitive: true) { return ("CINITY LED \(dimension)", "CINITY LED") }
        if text.matches("CINITY", caseInsensitive: true) { return ("CINITY \(dimension)", "CINITY") }
        if text.matches("中国巨幕|CGS", caseInsensitive: true) { return ("中国巨幕 CGS \(dimension)", "中国巨幕 CGS") }
        if text.matches("MX4D", caseInsensitive: true) { return ("MX4D \(dimension)", "MX4D") }
        if text.matches("4DX", caseInsensitive: true) { return ("4DX \(dimension)", "4DX") }
        // LUXE、Onyx 没有专门的拷贝制式，只标特效厅
        if text.matches("LUXE", caseInsensitive: true) { return (dimension, "LUXE 巨幕") }
        if text.matches("ScreenX", caseInsensitive: true) { return ("ScreenX", "ScreenX") }
        if text.matches("Onyx", caseInsensitive: true) { return (dimension, "Onyx LED") }
        if text.matches("IMAX", caseInsensitive: true) {
            if text.matches("胶片|15/70|70\\s*mm", caseInsensitive: true) {
                return ("IMAX 70mm 胶片", "IMAX GT 胶片")
            }
            if text.matches("球幕|OMNIMAX|Dome", caseInsensitive: true) {
                return ("IMAX \(dimension)", "IMAX 球幕")
            }
            if let type = text.firstMatch(#"IMAX *(Xenon|COLA|XT|GT)\b"#, caseInsensitive: true) {
                let kind = type[1].lowercased() == "xenon" ? "Xenon" : type[1].uppercased()
                return ("IMAX \(dimension)", "IMAX \(kind)")
            }
            if text.matches(#"IMAX(?:厅)? *[（(]?(?:激光|Laser)|(?:激光|Laser) *IMAX"#, caseInsensitive: true) {
                return ("IMAX \(dimension)", "IMAX 激光")
            }
            return ("IMAX \(dimension)", nil)
        }
        if text.matches("杜比全景声|全景声|Dolby\\s*Atmos", caseInsensitive: true) {
            return (dimension, "杜比全景声厅")
        }
        if text.matches("球幕|Dome", caseInsensitive: true) { return ("球幕 \(dimension)", "球幕影院") }
        if text.matches("天象") { return (dimension, "天象厅") }
        if text.matches("飞行影院") { return (dimension, "飞行影院") }
        if text.matches("环幕|弧幕|穹幕") { return (dimension, "360° 环幕") }
        if text.matches("70\\s*mm", caseInsensitive: true) { return ("70mm 胶片", nil) }
        if text.matches("35\\s*mm", caseInsensitive: true) { return ("35mm 胶片", nil) }
        if text.matches("16\\s*mm", caseInsensitive: true) { return ("16mm 胶片", nil) }
        return (dimension, nil)
    }

    // MARK: - 片名

    /// 取票页上常见、但不会是片名的字
    private static let appNoise = "淘票票|猫眼|取票|订单|票根|二维码|验票|购票|影评|想看|看过|小程序|凭此|检票|入场|副券|售票|票价|服务费|爆米花"

    /// 片名标签优先，其次是紧挨着制式、语言标注的片名。没有这些线索时才按字号和位置猜。
    static func guessTitle(_ lines: [OCRLine]) -> String {
        guard !lines.isEmpty else { return "" }
        let maxY = max(lines.map(\.box.maxY).max() ?? 1, 1)
        let heights = lines.map(\.box.height).sorted()
        let median = heights[heights.count / 2] > 0 ? heights[heights.count / 2] : 1
        let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
        let label = #"^(?:(?:片名|影片名称|电影名称) *[:：]? *|Movie *[:：] *)"#
        var followsLabel = false
        var annotated: String?
        var best: (text: String, score: CGFloat)?
        for line in lines {
            let height = line.box.height
            let raw = line.text.trimmingCharacters(in: .whitespaces)
            let value = raw.replacingOccurrences(of: label, with: "", options: options)
            let labelled = raw != value || followsLabel
            followsLabel = value.isEmpty
            let t = value
                .replacingOccurrences(of: #"^(?:杜比视界|IMAX|CINITY)? *[23]D *[-—] *"#, with: "", options: options)
                .replacingOccurrences(of: #" *[（(] *(?:国语|粤语|英语|原声|配音|[23]D|数字|IMAX|杜比|CINITY|4DX|中国巨幕).*"#, with: "", options: options)
                .trimmingCharacters(in: .whitespaces)
            if labelled, (1...60).contains(t.count), !t.matches(#"^(?:日期|影院|影厅|座位|时间|House:|Seat:)"#) { return t }
            guard (2...30).contains(t.count),
                  !t.matches(appNoise),
                  !t.matches(#"^(?:国语|粤语|英语|原声|配音|普通话|[23]D)(?:\s|[）)]|$)"#),
                  !t.matches(#"影城|影院|电影城|电影中心|戏院|戲院|厅|排|座|¥|￥|\d{4}\s*[年.\-/]|CINEMAS?$|^(?:IMAX|CINITY|House|Seat|Date|Time)\b"#, caseInsensitive: true),
                  t.matches(#"[\p{Han}A-Za-z]"#) else { continue }
            if t != value, annotated == nil { annotated = t }
            guard line.box.minY <= maxY * 0.5, height >= median * 1.1 else { continue }
            let score = height - line.box.minY * 0.02
            if best == nil || score > best!.score { best = (t, score) }
        }
        return annotated ?? best?.text ?? ""
    }
}

// MARK: - 正则

extension String {
    /// 第一处匹配的各个分组（0 是整段，没参与匹配的分组为空串）；没匹配到为 nil
    func firstMatch(_ pattern: String, caseInsensitive: Bool = false) -> [String]? {
        allMatchesWithRanges(pattern, caseInsensitive: caseInsensitive, limit: 1).first?.groups
    }

    func allMatches(_ pattern: String, caseInsensitive: Bool = false) -> [[String]] {
        allMatchesWithRanges(pattern, caseInsensitive: caseInsensitive).map(\.groups)
    }

    func allMatchesWithRanges(
        _ pattern: String,
        caseInsensitive: Bool = false,
        limit: Int = .max
    ) -> [(groups: [String], range: Range<String.Index>)] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []) else {
            return []
        }
        var results: [(groups: [String], range: Range<String.Index>)] = []
        for match in regex.matches(in: self, range: NSRange(startIndex..., in: self)) {
            guard let whole = Range(match.range, in: self) else { continue }
            let groups = (0..<match.numberOfRanges).map { i in
                Range(match.range(at: i), in: self).map { String(self[$0]) } ?? ""
            }
            results.append((groups, whole))
            if results.count >= limit { break }
        }
        return results
    }

    func matches(_ pattern: String, caseInsensitive: Bool = false) -> Bool {
        range(of: pattern, options: caseInsensitive ? [.regularExpression, .caseInsensitive] : .regularExpression) != nil
    }
}
