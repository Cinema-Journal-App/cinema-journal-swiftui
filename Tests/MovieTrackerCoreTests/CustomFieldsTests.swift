import Foundation
import Testing
@testable import MovieTrackerCore

@Suite struct CustomFieldsTests {
    let fields = [
        RecordCustomField(name: "同行人", value: "小林"),
        RecordCustomField(name: "票类", value: "会员,\"早鸟\"\nA/B"),
        RecordCustomField(name: "同行人", value: "小金"),
    ]

    @Test func emptyAndPartialRows() throws {
        let empty = RecordCustomField(name: " ", value: "\n")
        #expect(try RecordCustomField.cleaned([empty]) == nil)
        #expect(try RecordCustomField.cleaned([empty, .init(name: " 同行人 ", value: " 小林\n")]) == [fields[0]])
        for row in [RecordCustomField(name: "票类", value: " "), .init(name: "", value: "会员")] {
            #expect(throws: RecordCustomField.Incomplete.self) {
                try RecordCustomField.cleaned([fields[0], row])
            }
        }
    }

    @Test(arguments: [true, false])
    func ticketScanPreservesCustomFields(fillingGaps: Bool) {
        var record = MovieRecord(title: "花样年华", date: "2027.01.02", customFields: fields)
        var ticket = TicketDraft()
        ticket.seat = "8排5座"
        _ = ticket.apply(to: &record, fillingGaps: fillingGaps)
        #expect(record.seat == "8排5座")
        #expect(record.customFields == fields)
    }

    @Test func roundTripsAndSearch() throws {
        let ticket = MovieRecord(title: "花样年华", date: "2027.01.02", note: "首映", customFields: fields)
        let legacy = MovieRecord(title: "花样年华", date: "2026.11.03")
        let records = [ticket, legacy]
        #expect(RecordFilter(query: "同行人 小金 2027").apply(to: records) == [ticket])
        #expect(try RecordTransfer.parseJSON(RecordTransfer.exportJSON(records)).records == records)
        let csv = try RecordTransfer.exportCSV(records)
        let imported = try RecordTransfer.parseCSV(csv).records
        #expect(imported.map(\.customFields) == [fields, nil])
        #expect(imported.first?.note == "首映")
        let windows = String(decoding: csv, as: UTF8.self).replacingOccurrences(of: "\n", with: "\r\n")
        #expect(try RecordTransfer.parseCSV(Data(windows.utf8)).records.first?.customFields == fields)
        let payload = SyncPayload(records: records, apiKeys: SyncedAPIKeys(tmdb: .init(value: "secret", updatedAt: 10)))
        let backup = try RecordTransfer.exportFullBackup(payload: payload, settings: nil)
        #expect(try JSONDecoder().decode(FullBackup.self, from: backup).schema == 6)
        #expect(!String(decoding: backup, as: UTF8.self).contains("secret"))
        let restored = try RecordTransfer.parseJSON(backup).records
        #expect(restored == records)
        #expect(RecordTransfer.mergeInto(existing: [], incoming: restored, now: 1).records.first?.customFields == fields)
        #expect(RecordTransfer.replacePayload(payload, with: [legacy], now: 2).schema == 5)
    }

    @Test func malformedImportIsReported() {
        #expect(throws: RecordTransferError.invalidCustomFields("花样年华")) {
            try RecordTransfer.parseCSV(Data("影片,自定义栏\n花样年华,同行人".utf8))
        }
        #expect(throws: RecordTransferError.invalidCustomFields("花样年华")) {
            try RecordTransfer.parseJSON(Data(#"[{"title":"花样年华","customFields":[{"name":"场次","value":""}]}]"#.utf8))
        }
    }

    @Test func localSaveAndSyncSchemaFollowEdits() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalStore(directory: directory)
        var payload = SyncPayload(records: [MovieRecord(title: "花样年华", date: "2027.01.02")])
        #expect(payload.schema == 3)
        #expect(!String(decoding: try JSONEncoder().encode(payload), as: UTF8.self).contains("customFields"))
        payload.records[0].customFields = fields
        payload.seedAPIKeys(tmdb: "key", omdb: "")
        #expect(payload.schema == 6)
        try store.save(payload)
        let restored = try store.load()
        #expect(restored.schema == 6)
        #expect(restored.apiKeys == nil)
        #expect(restored.records == payload.records)
        let remote = try parseSyncPayload(JSONEncoder().encode(payload))
        payload.records[0].customFields = nil
        payload.records[0].updatedAt = 10
        #expect(payload.schema == 5)
        #expect(mergeSyncPayloads(remote, payload).records.first?.customFields == nil)
        payload.apiKeys = nil
        #expect(payload.schema == 3)
        #expect(mergeSyncPayloads(restored, payload).schema == 3)
    }
}
