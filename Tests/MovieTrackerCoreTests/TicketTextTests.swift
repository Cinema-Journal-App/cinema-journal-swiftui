import Foundation
import CoreGraphics
import Testing
@testable import MovieTrackerCore

// 前 11 条移植自网页版 src/lib/ocr.test.ts（日期改成补零的写法），后面是原生版补的规则

private func line(_ text: String, _ y0: CGFloat, _ height: CGFloat) -> OCRLine {
    OCRLine(text: text, box: CGRect(x: 0, y: y0, width: 100, height: height))
}

private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

@Test func ocrTaopiaopiaoStyleTicketFillsEveryField() {
    let text = "流浪地球3 2026年8月15日 19:30 万达影城（CBD万达广场店） 1号激光IMAX厅 5排13座 实付：¥68.00 淘票票 取票码 1234"
    let lines = [
        line("流浪地球3", 10, 40),
        line("2026年8月15日 19:30", 60, 20),
        line("万达影城（CBD万达广场店）", 90, 20),
        line("1号激光IMAX厅 5排13座", 120, 20),
        line("实付：¥68.00", 150, 20),
    ]
    let r = TicketText.parse(text, lines: lines)
    #expect(r.title == "流浪地球3")
    #expect(r.date == "2026.08.15")
    #expect(r.cinema == "万达影城（CBD万达广场店）")
    #expect(r.seat == "5排13座")
    #expect(r.price == 68)
    #expect(r.currency == "CNY")
    #expect(r.format == "IMAX 2D")
    #expect(r.hall == "1号激光IMAX厅")
}

@Test func ocrDateWrittenThreeWays() {
    #expect(TicketText.parse("2026年8月15日 某影城", lines: []).date == "2026.08.15")
    #expect(TicketText.parse("2026-08-15 某影城", lines: []).date == "2026.08.15")
    #expect(TicketText.parse("2026.08.15 某影城", lines: []).date == "2026.08.15")
}

@Test func ocrSeatsMergedWithoutDuplicates() {
    #expect(TicketText.parse("5排13座 5排14座 5排13座 某影城", lines: []).seat == "5排13座 5排14座")
}

@Test func ocrHongKongDollarTicket() {
    let r = TicketText.parse("某電影 2026年1月1日 百老匯戲院 HK$110", lines: [])
    #expect(r.price == 110)
    #expect(r.currency == "HKD")
}

@Test func ocrPricePrefersAmountPaid() {
    let r = TicketText.parse("票价¥45 服务费¥5 实付¥50 某影城", lines: [])
    #expect(r.price == 50)
    #expect(!r.uncertain.contains(.price))
}

@Test func ocrOldDolbyCinemaLabelUsesNewFormat() {
    let r = TicketText.parse("某片 2026年1月1日 某影城 杜比影院 3D", lines: [])
    #expect(r.format == "杜比视界 3D")
    #expect(r.special == "杜比影院")
}

@Test func ocrCinityLedBeatsCinity() {
    let r = TicketText.parse("某片 2026年1月1日 某影城 CINITY LED厅", lines: [])
    #expect(r.format == "CINITY LED 2D")
    #expect(r.special == "CINITY LED")
}

@Test func ocrImaxLeavesSpecialHallToTheUser() {
    let r = TicketText.parse("某片 2026年1月1日 某影城 IMAX 3D", lines: [])
    #expect(r.format == "IMAX 3D")
    #expect(r.special == nil)
}

@Test func ocrDolbyAtmosHallSetsSpecialOnly() {
    let r = TicketText.parse("某片 2026年1月1日 某影城 杜比全景声厅 3D", lines: [])
    #expect(r.format == "3D")
    #expect(r.special == "杜比全景声厅")

    let cinity = TicketText.parse("某片 2026年1月1日 某影城 CINITY 3D 全景声", lines: [])
    #expect(cinity.format == "CINITY 3D")
    #expect(cinity.special == "CINITY")
}

@Test func ocrSpecialScienceAndFilmFormats() {
    let imaxFilm = TicketText.parse("奥本海默 2024年1月1日 某影城 IMAX 70mm 胶片", lines: [])
    #expect(imaxFilm.format == "IMAX 70mm 胶片")
    #expect(imaxFilm.special == "IMAX GT 胶片")

    let imaxDome = TicketText.parse("宇宙探秘 2024年1月1日 科技馆 IMAX 球幕 2D", lines: [])
    #expect(imaxDome.format == "IMAX 2D")
    #expect(imaxDome.special == "IMAX 球幕")

    let dome = TicketText.parse("穹顶星空 2024年1月1日 天文馆 球幕影院 2D", lines: [])
    #expect(dome.format == "球幕 2D")
    #expect(dome.special == "球幕影院")

    let film35 = TicketText.parse("花样年华 2024年1月1日 资料馆 35mm 胶片", lines: [])
    #expect(film35.format == "35mm 胶片")
    #expect(film35.special == nil)
}

@Test func ocrEventKeywordsGoToNote() {
    let note = TicketText.parse("某片 2026年1月1日 某影城 超前点映场 主创路演", lines: []).note ?? ""
    #expect(note.contains("点映"))
    #expect(note.contains("路演"))
}

@Test func ocrTitleIsTheLargestLineNearTheTop() {
    let lines = [
        line("淘票票", 0, 20),
        line("长安的荔枝", 30, 44),
        line("2026年8月1日", 90, 18),
        line("幸福蓝海影城（江宁店）", 120, 18),
    ]
    let r = TicketText.parse(lines.map(\.text).joined(separator: " "), lines: lines)
    #expect(r.title == "长安的荔枝")
    #expect(r.uncertain.contains(.title))
}

@Test func ocrNoiseLineIsNotATitle() {
    let lines = [line("取票二维码", 0, 30), line("2026年8月1日", 40, 18)]
    #expect(TicketText.parse(lines.map(\.text).joined(separator: " "), lines: lines).title == "")
}

// MARK: - 原生版补的规则

@Test func ocrMonthDayOnlyInfersTheYear() {
    let today = day(2026, 12, 18)
    let soon = TicketText.parse("沙丘3 12月20日 周日 19:30 某影城", lines: [], today: today)
    #expect(soon.date == "2026.12.20")
    #expect(soon.uncertain.contains(.date))
    #expect(TicketText.parse("11月3日 某影城", lines: [], today: today).date == "2026.11.03")
    // 年初看到一张六月的票：是去年的；两个月内的是今年还没看的
    #expect(TicketText.parse("6月1日 某影城", lines: [], today: day(2026, 1, 10)).date == "2025.06.01")
    #expect(TicketText.parse("3月1日 某影城", lines: [], today: day(2026, 1, 10)).date == "2026.03.01")
    #expect(TicketText.parse("2月30日 某影城", lines: [], today: today).date == "")
}

@Test func ocrNewYearPresale() {
    let today = day(2026, 12, 30)
    let ticket = TicketText.parse("下单时间 2026-12-30\n放映日期 1月1日 周五 19:30", lines: [], today: today)
    #expect(ticket.date == "2027.01.01")
    #expect(ticket.uncertain.contains(.date))
    #expect(TicketText.parse("放映日期 2026年1月1日", lines: [], today: today).date == "2026.01.01")
    #expect(TicketText.parse("3月2日", lines: [], today: today).date == "2027.03.02")
    #expect(TicketText.parse("3月3日", lines: [], today: today).date == "2026.03.03")
    #expect(TicketText.parse("2月29日", lines: [], today: day(2027, 12, 30)).date == "2028.02.29")
    #expect(TicketText.parse("2月29日", lines: [], today: day(2024, 12, 30)).date == "2024.02.29")
    #expect(TicketText.parse("2月29日", lines: [], today: today).date.isEmpty)
}

@Test func ocrPrefersScreeningDateOverOrderDate() {
    let text = "下单时间 2026-12-01 10:02 沙丘3 2026年12月20日 周日 19:30 万达影城"
    #expect(TicketText.parse(text, lines: []).date == "2026.12.20")
    // 都没有星期、时间时取先出现的（与网页版一致）
    #expect(TicketText.parse("2026.08.15 2026.08.16", lines: []).date == "2026.08.15")
}

@Test func ocrCinemaLabelIsStripped() {
    let lines = [line("影院：万达影城(华南MALL店)", 0, 20)]
    #expect(TicketText.parse("影院：万达影城(华南MALL店)", lines: lines).cinema == "万达影城（华南MALL店）")
}

@Test func ocrCanMatchAChainAndBranchWhenTheVenueWordIsBlurry() {
    let r = TicketText.parse("中影□城（星河店）\n4号厅", lines: [])
    #expect(r.cinema == "中影（星河店）")
    #expect(r.uncertain.contains(.cinema))
    let known = KnownNames(cinemas: ["中影影城（星河店）", "中影影城（山海店）"])
    #expect(groundTicket(r, known: known).draft.cinema == "中影影城（星河店）")
}

@Test func ocrReadsLandscapeTicketWithoutMixingHallAndCinema() {
    let rows = ["雾港来信", "杜比视界 杜比影院", "日期 2026.12.22周二", "影院 万达影城（五角场店）",
                "影厅 杜比影院・6排9座", "票价 ¥78"]
    let lines = rows.enumerated().map { line($1, CGFloat($0 * 50), $0 == 0 ? 40 : 20) }
    let r = TicketText.parse(TicketOCR.fullText(lines), lines: lines)
    #expect(r.title == "雾港来信")
    #expect(r.cinema == "万达影城（五角场店）")
    #expect(r.hall == "杜比影院")
    #expect(r.seat == "6排9座")
    #expect(r.format == "杜比视界 2D")
    #expect(r.special == "杜比影院")
}

@Test func ocrReadsValuesUnderHallAndSeatHeadings() {
    let r = TicketText.parse("IMAX 激光\n影院\n万达影城（CBD店）\n影厅 座位\nIMAX厅 5排9座\n票价\n¥68", lines: [])
    #expect(r.cinema == "万达影城（CBD店）")
    #expect(r.hall == "IMAX厅")
    #expect(r.seat == "5排9座")
    #expect(r.price == 68)
    #expect(r.special == "IMAX 激光")
    #expect(TicketText.parse("影厅 座位\n杜比影院 6排9座", lines: []).hall == "杜比影院")
}

@Test func ocrHallNamesKeepNumbersAndIgnoreHeadings() {
    for (text, hall) in [
        ("影厅：3号厅", "3号厅"), ("影厅 3厅 5排6座", "3厅"), ("影厅\n5号激光IMAX厅", "5号激光IMAX厅"),
        ("影厅：CINITY LED厅", "CINITY LED厅"), ("杜比影院厅 6排9座", "杜比影院厅"),
        ("影厅 6号 IMAX 激光厅", "6号 IMAX 激光厅"), ("影厅 激光 IMAX 厅", "激光 IMAX 厅"),
        ("影厅 House 3 座位 C7", "House 3"), ("影厅：4DX厅", "4DX厅"),
        ("影厅：— 座位 6排9座", ""), ("影厅 座位\n6排9座", ""), ("特效厅 IMAX", ""),
        ("3号影厅", "3号影厅"), ("影厅", ""), ("影 厅 座位", ""),
    ] {
        #expect(TicketText.parse(text, lines: []).hall == hall, "\(text)")
    }
    let lines = [line("杜比影院", 0, 20), line("影厅 杜比影院", 30, 20)]
    #expect(TicketText.parse(TicketOCR.fullText(lines), lines: lines).cinema.isEmpty)
    #expect(TicketText.parse("杜比视界 杜比影院\n5排9座", lines: []).cinema.isEmpty)
}

@Test func ocrThreeDimensionsWrittenWithoutSpace() {
    #expect(TicketText.parse("某影城 IMAX3D", lines: []).format == "IMAX 3D")
    #expect(TicketText.parse("某影城 中国巨幕3D厅", lines: []).format == "中国巨幕 CGS 3D")
    #expect(TicketText.parse("某影城 4DX厅", lines: []).format == "4DX 2D")
}

@Test func ocrPaperTicketFavorsFullHallNameOverStub() {
    let rows = ["示例电影城-海滨店", "LED 厅 6号CINITY", "6号CINITY LED 厅 9排15号", "9排15座", "影厅服务费 3元"]
    let r = TicketText.parse(rows.joined(separator: "\n"), lines: [])
    #expect(r.cinema == "示例电影城-海滨店")
    #expect(r.hall == "6号CINITY LED 厅")
    #expect(r.seat == "9排15座")
    #expect(r.price == nil)
    #expect(TicketText.parse("影厅：\n影厅：杜比影院厅（请对号入座）", lines: []).hall == "杜比影院厅")
    #expect(TicketText.parse("7号杜比影院 4K48帧", lines: []).hall == "7号杜比影院")
    #expect(TicketText.parse("座号 G排15座 C排 7座", lines: []).seat == "G排15座 C排7座")
    #expect(TicketText.parse("山海之间（2D）\n示例IMAX影城\n1号厅", lines: []).format == "2D")
    #expect(TicketText.parse("示例IMAX影城\nIMAX厅（激光）", lines: []).special == "IMAX 激光")
}

@Test func ocrTitlePrefersMovieOverLogosAndOffers() {
    for (value, title) in [
        ("片名：雾港来信2（杜比视界 2D）", "雾港来信2"),
        ("山海之间：夏（国语）2D", "山海之间：夏"),
        ("杜比视界3D-山海之间：夏", "山海之间：夏"),
        ("夏日终曲（数字IMAX", "夏日终曲"),
    ] {
        let lines = [line("EXAMPLE CINEMA", 0, 52), line("示例影城", 48, 30),
                     line("2号厅", 90, 18), line(value, 130, 28), line("爆米花套餐", 160, 40)]
        #expect(TicketText.parse(TicketOCR.fullText(lines), lines: lines).title == title)
    }
    let split = [line("2D）（英语）", 50, 24), line("夏日终曲（IMAX", 32, 26)]
    #expect(TicketText.guessTitle(split) == "夏日终曲")
}

@Test func ocrEnglishTicketKeepsSpacesAndDayFirstDate() {
    let rows = ["EXAMPLE CITY CINEMA", "Movie: Summer Light", "House: House 5", "Seat: C-8", "Date: 07/10/2026 Time: 08:30 PM"]
    let lines = rows.enumerated().map { line($1, CGFloat($0 * 40), 24) }
    let r = TicketText.parse(TicketOCR.fullText(lines), lines: lines)
    #expect(r.cinema == "EXAMPLE CITY CINEMA")
    #expect(r.title == "Summer Light")
    #expect(r.hall == "House 5")
    #expect(r.seat == "C8")
    #expect(r.date == "2026.10.07")
    #expect(r.uncertain.contains(.date))
}

@Test func ocrSeparatesScreeningsFromSaleDatesAndCodes() {
    let text = "售票时间：2026-04-30 18:55\n放映日期：\n20260501"
    #expect(TicketText.parse(text, lines: []).date == "2026.05.01")
    #expect(TicketText.parse("下单时间 2026-04-29\n观影 5月1日", lines: [], today: day(2026, 4, 30)).date == "2026.05.01")
    #expect(TicketText.parse("放映日期20261206", lines: []).date == "2026.12.06")
    let columns = [line("放映日期：", 10, 25), OCRLine(text: "副券", box: CGRect(x: 300, y: 10, width: 60, height: 25)),
                   line("20261206", 42, 25)]
    #expect(TicketText.parse(TicketOCR.fullText(columns), lines: columns).date == "2026.12.06")
    for invalid in ["2026年2月29日", "2026-04-31", "取票码 20260501", "售票 2026-08-01 16:00", "放映日期：—\n取票码 20260501"] {
        #expect(TicketText.parse(invalid, lines: []).date.isEmpty, "\(invalid)")
    }
}

@Test func ocrKeepsFreeTicketsSeparateFromMissingPrices() {
    #expect(TicketText.parse("总价 ¥69 实付：¥0.00", lines: []).price == 0)
    #expect(TicketText.parse("票价 —\n3号厅 5排7座\n服务费 5元", lines: []).price == nil)
    #expect(TicketText.parse("票价\n2026-12-06 18:00", lines: []).price == nil)
    #expect(TicketText.parse("服务费 0.00元\n45.00元", lines: []).price == 45)
    #expect(TicketText.parse("服务费 PRICE 票价 4.00元 12.00元", lines: []).price == nil)
    #expect(TicketText.parse("票价 4.00元\nPRICE 12.00元\n服务费", lines: []).price == nil)
    #expect(TicketText.parse("金额：68\n优惠金额 6.00元", lines: []).price == 68)
    #expect(TicketText.parse("优惠金额 6.00元", lines: []).price == nil)
    let bare = TicketText.parse("7排2座 65.00\n0.00\n0.00", lines: [])
    #expect(bare.price == 65)
    #expect(bare.uncertain.contains(.price))
    for code in supportedCurrencies {
        let price = "票价\n" + formatPrice(42, currency: code)
        let draft = TicketText.parse(price, lines: [])
        #expect(draft.currency == code)
        #expect(draft.price == 42)
    }
    #expect(TicketText.parse("票价 ₩22,000", lines: []).price == 22000)
}

@Test func ocrLooseOrMissingPriceIsUncertain() {
    let r = TicketText.parse("某影城 ¥39.9", lines: [])
    #expect(r.price == 39.9)
    #expect(r.uncertain.contains(.price))
}

@Test func ocrFindsAKnownCity() {
    let r = TicketText.parse("万达影城（东莞华南MALL店）", lines: [], knownRegions: ["东", "深圳", "东莞"])
    #expect(r.city == "东莞")
    #expect(TicketText.parse("某影城", lines: [], knownRegions: ["深圳"]).city == "")
}

@Test func ocrTimeAndCodeLinesAreNotTitles() {
    // 放映时间字最大、还在最上面，按网页版的规则会被当成片名
    let lines = [
        line("19:30", 0, 50),
        line("沙丘3", 60, 50),
        line("1234 5678", 120, 40),
        line("某影城", 200, 20),
        line("5排6座", 230, 20),
        line("2026年12月20日", 260, 20),
        line("实付 ¥50", 290, 20),
    ]
    #expect(TicketText.parse(lines.map(\.text).joined(separator: " "), lines: lines).title == "沙丘3")
}
