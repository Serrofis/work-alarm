import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) {
    print(ok ? "ok    \(name)" : "FAIL  \(name)")
    if !ok { failures += 1 }
}

let base = Date(timeIntervalSince1970: 1_800_000_000)
func at(_ minutes: Double) -> Date { base.addingTimeInterval(minutes * 60) }
func shifts(_ times: (Double, Double)...) -> [Shift] {
    AlarmPlanner.shifts(from: ShiftFeed(updated: nil, items: times.map { .init(start: at($0.0), end: at($0.1)) }))
}

let one = shifts((60, 540))
let alarms = AlarmPlanner.alarms(for: one, now: base)
check(alarms.map(\.fireDate) == [at(30), at(40), at(50)], "alarms ring 30, 20 and 10 minutes before")
check(alarms.map(\.minutesBefore) == [30, 20, 10], "alarms carry the right lead time")
check(AlarmPlanner.alarms(for: one, now: at(35)).map(\.minutesBefore) == [20, 10], "alarms already past are left out")
check(AlarmPlanner.alarms(for: one, now: at(61)).isEmpty, "no alarms once the shift has started")
check(AlarmPlanner.alarms(for: one, skipping: [at(60)], now: base).isEmpty, "a skipped shift has no alarms")

check(shifts((240, 480), (0, 240)) == [Shift(start: at(0), end: at(480))], "back-to-back entries join, in any order")
check(shifts((0, 480), (60, 90), (400, 600)) == [Shift(start: at(0), end: at(600))], "a nested entry doesn't shorten the shift")
check(shifts((0, 240), (300, 480)).count == 2, "a split shift counts as two")

let ids = Set(alarms.map(\.id))
check(ids.count == 3, "IDs are distinct")
check(Set(AlarmPlanner.alarms(for: one, now: base).map(\.id)) == ids, "IDs are stable between syncs")
let same = AlarmPlanner.changes(existing: ids, wanted: alarms)
check(same.cancel.isEmpty && same.add.isEmpty, "an unchanged schedule changes nothing")
let moved = AlarmPlanner.alarms(for: shifts((90, 540)), now: base)
let change = AlarmPlanner.changes(existing: ids, wanted: moved)
check(change.cancel == ids && change.add == moved, "a moved shift replaces its alarms")
check(AlarmPlanner.changes(existing: ids, wanted: []).cancel == ids, "a deleted shift cancels its alarms")

let json = #"{"updated":"2026-12-21T22:30:00.123Z","items":[{"start":"2026-12-22T23:00:00+02:00","end":"2026-12-23T07:00:00+02:00"}]}"#
let feed = try ShiftFeed.decode(Data(json.utf8))
check(feed.items.first?.start == ISO8601DateFormatter().date(from: "2026-12-22T21:00:00Z"), "times keep their offset, overnight included")
check(feed.updated != nil, "fractional seconds are accepted")
check((try? ShiftFeed.decode(Data(#"{"error":"calendar unreachable"}"#.utf8))) == nil, "an error is never read as an empty schedule")
check((try? ShiftFeed.decode(Data(#"{"items":[{"start":"tomorrow","end":"later"}]}"#.utf8))) == nil, "an unreadable time is an error")

let link = Connection(link: URL(string: "workalarm://connect?url=https%3A%2F%2Fexample.com&token=abc")!)
check(link?.request.url?.absoluteString == "https://example.com/api/cal/shifts", "a connect link gives the feed address")
check(link?.request.value(forHTTPHeaderField: "Authorization") == "Bearer abc", "the token goes in the header")
check(Connection(link: URL(string: "workalarm://connect?url=http%3A%2F%2Fexample.com&token=abc")!) == nil, "plain http is refused")
check(Connection(link: URL(string: "workalarm://connect?url=https%3A%2F%2Fexample.com")!) == nil, "a link without a token is refused")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
