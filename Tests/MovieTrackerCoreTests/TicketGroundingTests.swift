import Foundation
import Testing
@testable import MovieTrackerCore

private let history = [
    MovieRecord(title: "沙丘3", date: "2026.12.01", format: "IMAX 2D", cinema: "万达影城 (华南 MALL 店)",
                hall: "激光IMAX厅", seat: "7排8座", special: "IMAX GT", region: "东莞"),
    MovieRecord(title: "奥德赛", date: "2026.07.20", format: "IMAX 2D", cinema: "万达影城 (华南 MALL 店)",
                hall: "激光IMAX厅", seat: "6排9座", special: "IMAX GT", region: "东莞"),
    MovieRecord(title: "星海归途", date: "2026.05.02", format: "2D", cinema: "万达影城 (华南 MALL 店)",
                hall: "3号厅", seat: "5排5座", region: "东莞"),
    MovieRecord(title: "星海归途", date: "2026.05.09", format: "2D", cinema: "万达影城 (华南 MALL 店)",
                hall: "3号厅", seat: "5排6座", special: "LUXE 巨幕", region: "东莞"),
    MovieRecord(title: "长夜", date: "2026.03.01", format: "2D", cinema: "示例影城（测试广场店）",
                hall: "1号厅", seat: "1排1座", region: "深圳"),
]

private func draft(title: String = "", cinema: String = "", hall: String = "", city: String = "") -> TicketDraft {
    var d = TicketDraft()
    d.title = title
    d.date = "2026.12.20"
    d.cinema = cinema
    d.hall = hall
    d.city = city
    return d
}

@Test func knownNamesRememberSpecialHallsByMajority() {
    let known = KnownNames(records: history)
    let id = history[0].cinemaID
    #expect(known.specialByHall[id]?["激光IMAX厅"] == "IMAX GT")
    // 一次普通、一次 LUXE：不算这个厅的特效
    #expect(known.specialByHall[id]?["3号厅"] == nil)
    #expect(known.titles.first == "星海归途")
    #expect(known.hallsByCinema[id] == ["激光IMAX厅", "3号厅"])
}

@Test func groundingUsesYourSpellingAndRemembersTheHall() {
    var scanned = draft(title: "沙丘 3", cinema: "万达影城（东莞华南MALL店）", hall: "IMAX激光厅")
    scanned.uncertain = [.title]
    let g = groundTicket(scanned, known: KnownNames(records: history))
    #expect(g.draft.title == "沙丘3")
    // 猜出的片名是记过的片，不再标没把握
    #expect(!g.draft.uncertain.contains(.title))
    #expect(g.draft.cinema == "万达影城 (华南 MALL 店)")
    #expect(g.cinemaNote == .replaced(original: "万达影城（东莞华南MALL店）"))
    #expect(g.draft.hall == "激光IMAX厅")
    #expect(g.draft.special == "IMAX GT")
    #expect(g.rememberedSpecial)
    #expect(g.draft.uncertain.contains(.special))
    #expect(g.region == "东莞")
    #expect(g.recognized.cinema == "万达影城（东莞华南MALL店）")
}

@Test func groundingKeepsASpecialHallFromTheTicket() {
    var d = draft(cinema: "万达影城(华南MALL店)", hall: "激光IMAX厅")
    d.special = "IMAX 激光"
    let g = groundTicket(d, known: KnownNames(records: history))
    #expect(g.draft.special == "IMAX 激光")
    #expect(!g.rememberedSpecial)
    #expect(g.cinemaNote == nil)
}

@Test func ticketCityIsNotReplacedByOtherBranches() {
    let cinema = "时代影院"
    let beijing = MovieRecord(title: "甲", date: "2026.01.01", cinema: cinema, hall: "1厅", special: "IMAX GT", region: "北京")
    let shanghai = MovieRecord(title: "乙", date: "2026.01.02", cinema: cinema, hall: "1厅", special: "杜比影院", region: "上海")
    let ticket = draft(cinema: cinema, hall: "1厅", city: "上海")
    #expect(groundTicket(ticket, known: KnownNames(records: [beijing])).region == "上海")
    let both = KnownNames(records: [beijing, shanghai])
    #expect(groundTicket(ticket, known: both).region == "上海")
    #expect(groundTicket(ticket, known: both).draft.special == "杜比影院")
    let noCity = groundTicket(draft(cinema: cinema, hall: "1厅"), known: both)
    #expect(noCity.region.isEmpty)
    #expect(noCity.draft.special == nil)
}

@Test func groundingNewCinemaUsesTheTicketCity() {
    let g = groundTicket(draft(cinema: "博纳影城（滨江店）", city: "杭州"), known: KnownNames(records: history))
    #expect(g.draft.cinema == "博纳影城（滨江店）")
    #expect(g.cinemaNote == nil)
    #expect(g.region == "杭州")
}

@Test func hallCorrectionsBelongToOneCity() throws {
    let rows = [
        MovieRecord(title: "甲", date: "2026.01.01", cinema: "时代影院", hall: "北厅", special: "IMAX", region: "北京"),
        MovieRecord(title: "乙", date: "2026.01.02", cinema: "时代影院", hall: "南厅", special: "杜比影院", region: "上海"),
    ]
    let both = KnownNames(records: rows)
    var aliases = TicketAliases()
    aliases.halls["时代影院|错字"] = "北厅"
    aliases.cinemas["城东"] = "时代影院"
    let scan = draft(cinema: "时代影院", hall: "错字", city: "上海")
    #expect(groundTicket(scan, known: both, aliases: aliases).draft.hall == "错字")
    #expect(groundTicket(draft(cinema: "城东", city: "上海"), known: KnownNames(records: [rows[0]]), aliases: aliases).draft.cinema == "城东")
    let north = draft(cinema: "时代影院", hall: "错字", city: "北京")
    #expect(groundTicket(north, known: KnownNames(records: [rows[0]]), aliases: aliases).draft.hall == "北厅")
    for row in rows { aliases.learn(recognized: draft(cinema: row.cinema, hall: "模糊"), saved: row) }
    let restored = try JSONDecoder().decode(TicketAliases.self, from: JSONEncoder().encode(aliases))
    for row in rows {
        let read = groundTicket(draft(cinema: row.cinema, hall: "模糊", city: row.region), known: both, aliases: restored)
        #expect(read.draft.hall == row.hall)
        #expect(read.draft.special == row.special)
    }
    let noCity = groundTicket(draft(cinema: "时代影院", hall: "模糊"), known: both, aliases: restored)
    #expect(noCity.draft.hall == "模糊")
    #expect(noCity.draft.special == nil)
}

@Test func cinemaCorrectionsUseTheCityPrintedOnTheTicket() {
    let rows = [
        MovieRecord(title: "甲", date: "2026.01.01", cinema: "北城影城", region: "北京"),
        MovieRecord(title: "乙", date: "2026.01.02", cinema: "南城影城", region: "上海"),
    ]
    let known = KnownNames(records: rows)
    var aliases = TicketAliases()
    for row in rows {
        aliases.learn(recognized: draft(cinema: "城市剧院", city: row.region), saved: row)
    }
    for row in rows {
        let scan = draft(cinema: "城市剧院", city: row.region)
        #expect(groundTicket(scan, known: known, aliases: aliases).draft.cinema == row.cinema)
    }
    #expect(groundTicket(draft(cinema: "城市剧院"), known: known, aliases: aliases).draft.cinema == "城市剧院")
}

@Test func groundingOnlySuggestsAShortBranchMatch() {
    let records = history + [MovieRecord(title: "长夜", date: "2026.01.01", cinema: "万达影城（宝安大仟里店）")]
    let g = groundTicket(draft(cinema: "万达影城（宝安店）"), known: KnownNames(records: records))
    #expect(g.draft.cinema == "万达影城（宝安店）")
    #expect(g.cinemaNote == .suggestion("万达影城（宝安大仟里店）"))
}

@Test func aliasesAreLearnedAppliedAndForgotten() {
    var aliases = TicketAliases()
    let recognized = draft(title: "星海归逢", cinema: "WANDA CINEMA 华南", hall: "3厅")
    var saved = MovieRecord(title: "星海归途", date: "2026.12.20", cinema: "万达影城 (华南 MALL 店)", hall: "3号厅")
    let learned = aliases.learn(recognized: recognized, saved: saved)
    #expect(learned)

    let g = groundTicket(recognized, known: KnownNames(records: history), aliases: aliases)
    #expect(g.draft.title == "星海归途")
    #expect(g.draft.cinema == "万达影城 (华南 MALL 店)")
    #expect(g.cinemaNote == .remembered(original: "WANDA CINEMA 华南"))
    #expect(g.draft.hall == "3号厅")

    // 照认出的样子保存：之前记的改法作废
    saved.title = "星海归逢"
    let forgot = aliases.learn(recognized: recognized, saved: saved)
    #expect(forgot)
    #expect(aliases.titles.isEmpty)
    #expect(!aliases.cinemas.isEmpty)
    let again = aliases.learn(recognized: recognized, saved: saved)
    #expect(!again)
}

@Test func applyingANewTicketOverwritesOnlyRecognizedFields() {
    var r = MovieRecord(title: "", date: "2026.12.17", format: "2D", seat: "手填的", note: "自己写的")
    var d = draft(title: "星海归途", cinema: "示例影城")
    d.format = "IMAX 2D"
    d.price = 45
    let changed = d.apply(to: &r, region: "深圳", fillingGaps: false)
    #expect(r.title == "星海归途")
    #expect(r.date == "2026.12.20")
    #expect(r.seat == "手填的")
    #expect(r.note == "自己写的")
    #expect(r.region == "深圳")
    #expect(changed == [.title, .date, .cinema, .format, .price, .city])
}

@Test func missingPriceAndFormatKeepManualSelections() {
    var r = MovieRecord(title: "", date: "", format: "IMAX 3D", currency: "HKD")
    let scan = TicketText.parse("影厅：5号厅", lines: [])
    let changed = scan.apply(to: &r, fillingGaps: false)
    #expect(changed == [.hall])
    #expect(r.format == "IMAX 3D")
    #expect(r.currency == "HKD")
    let printed = TicketText.parse("制式 2D", lines: [])
    #expect(printed.apply(to: &r, fillingGaps: false) == [.format])
    #expect(r.format == "2D")
}

@Test func scanningTheSameAmountInAnotherCurrency() {
    var r = MovieRecord(title: "", date: "", format: "2D", price: 75)
    let ticket = TicketText.parse("票价 HK$75", lines: [])
    #expect(ticket.apply(to: &r, fillingGaps: true).isEmpty)
    #expect(r.currency == "CNY")
    let changed = ticket.apply(to: &r, fillingGaps: false)
    #expect(changed == [.currency])
    #expect(r.currency == "HKD")
    #expect(r.price == 75)
}

@Test func completingARecordFillsOnlyItsGaps() {
    var planned = MovieRecord(title: "星海归途", date: "2026.12.?", format: "2D", cinema: "示例影城（测试广场店）", region: "深圳")
    var d = draft(title: "星海归途", cinema: "万达影城", hall: "5号厅")
    d.seat = "7排8座"
    d.format = "IMAX 2D"
    d.price = 45
    d.currency = "HKD"
    let changed = d.apply(to: &planned, region: "东莞", fillingGaps: true)
    #expect(planned.date == "2026.12.20")
    #expect(planned.cinema == "示例影城（测试广场店）")
    #expect(planned.region == "深圳")
    #expect(planned.hall == "5号厅")
    #expect(planned.seat == "7排8座")
    #expect(planned.format == "IMAX 2D")
    #expect(planned.price == 45)
    #expect(planned.currency == "HKD")
    #expect(changed == [.date, .hall, .seat, .format, .price, .currency])

    // 影院「?」、地区「未知」也算空着
    var unknown = MovieRecord(title: "星海归途", date: "2018.07.?", format: "2D", cinema: "?", region: "未知")
    let filled = d.apply(to: &unknown, region: "东莞", fillingGaps: true)
    #expect(unknown.cinema == "万达影城")
    #expect(unknown.region == "东莞")
    #expect(filled.isSuperset(of: [.cinema, .city]))

    // 已经齐全的记录没什么可补
    var full = planned
    let nothing = d.apply(to: &full, region: "东莞", fillingGaps: true)
    #expect(nothing.isEmpty)
}

@Test func titleAliasOnlyForMisreads() {
    var aliases = TicketAliases()
    let wrongLine = draft(title: "限时优惠")
    aliases.learn(recognized: wrongLine, saved: MovieRecord(title: "星海归途", date: "2026.12.20"))
    #expect(aliases.titles.isEmpty)
    aliases.learn(recognized: draft(title: "星海归逢"), saved: MovieRecord(title: "星海归途", date: "2026.12.20"))
    #expect(aliases.titles == [comparableName("星海归逢"): "星海归途"])
}
