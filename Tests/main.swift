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
check(link?.shifts.url?.absoluteString == "https://example.com/api/cal/shifts", "a connect link gives the feed address")
check(link?.shifts.value(forHTTPHeaderField: "Authorization") == "Bearer abc", "the token goes in the header")
check(Connection(link: URL(string: "workalarm://connect?url=http%3A%2F%2Fexample.com&token=abc")!) == nil, "plain http is refused")
check(Connection(link: URL(string: "workalarm://connect?url=https%3A%2F%2Fexample.com")!) == nil, "a link without a token is refused")

check(link?.opensCalendar == false, "an old connect link opens only the shifts")
let full = Connection(link: URL(string: "workalarm://connect?url=https%3A%2F%2Fexample.com%2F&token=abc&scope=calendar")!)!
check(full.opensCalendar, "a new connect link opens the calendar")
check(try JSONDecoder().decode(Connection.self, from: JSONEncoder().encode(full)) == full, "a connection survives saving")
check((try? JSONDecoder().decode(Connection.self, from: Data(#"{"base":"https://example.com","token":"abc"}"#.utf8)))?.opensCalendar == false, "a connection saved by the first version still loads")

check(AlarmPlanner.alarms(for: one, off: [at(40)], now: base).map(\.minutesBefore) == [30, 10], "one alarm can be switched off")

var athens = Calendar(identifier: .gregorian)
athens.timeZone = TimeZone(identifier: "Europe/Athens")!
func day(_ key: String) -> Date { Day.date(key, athens)! }
func time(_ text: String) -> Date { Day.instant(text)! }

let page = try JSONDecoder().decode(EventPage.self, from: Data(#"""
{"items":[
 {"id":"a","summary":"EM Shift","description":"From EM Shifts sheet","start":{"dateTime":"2026-12-23T05:00:00Z"},"end":{"dateTime":"2026-12-23T13:30:00Z"}},
 {"id":"b","summary":"Day off","description":"From EM Shifts sheet","start":{"date":"2026-12-24"},"end":{"date":"2026-12-25"}},
 {"id":"c","status":"cancelled","start":{"date":"2026-12-24"}},
 {"id":"d_1","summary":"Gym","recurringEventId":"d","start":{"dateTime":"2026-12-24T16:00:00Z"},"end":{"dateTime":"2026-12-24T17:00:00Z"}},
 {"id":"e","summary":"EM Shift","description":"From EM Shifts sheet","start":{"dateTime":"2026-12-26T07:00:00Z"},"end":{"dateTime":"2026-12-26T15:30:00Z"}},
 {"id":"f","start":{"date":"2026-12-26"}}
]}
"""#.utf8))
let events = page.events(calendarID: "personal", calendar: athens)
check(events.map(\.eventID) == ["a", "b", "d_1", "e", "f"], "cancelled events are dropped")
check(events[0].isShift && events[0].lockedReason != nil, "a rota shift is recognised and locked")
check(!events[1].isShift && events[1].isRota, "a rota day off is not a shift")
check(events[2].lockedReason != nil, "a repeating event is locked")
check(events[4].lockedReason == nil && events[4].end == day("2026-12-27"), "an all-day event without an end lasts one day")
check(Day.events(events, on: day("2026-12-24"), athens).map(\.eventID) == ["b", "d_1"], "a day lists its events, all-day first")
check(Day.events(events, on: day("2026-12-25"), athens).isEmpty, "an all-day event ends before its end date")
check(Day.daysOff(events, athens) == ["2026-12-24", "2026-12-25"], "days off include gaps between shifts")

let other = CalendarEvent(eventID: "g", calendarID: "g1:x", title: "Early shift", location: "", notes: "", start: time("2026-12-23T05:00:00Z"), end: time("2026-12-23T13:30:00Z"), isAllDay: false, isRepeating: false)
check(Day.withoutDoubles(events + [other], athens).filter { Day.key($0.start, athens) == "2026-12-23" } == [other], "a shift shown by another calendar isn't doubled")

let arc = Day.arc(from: events[0].start, to: events[0].end, on: day("2026-12-23"), athens)!
check(abs(arc.0 - 7.0 / 24) < 1e-9 && abs(arc.1 - 15.5 / 24) < 1e-9, "a shift sits at 07:00-15:30 on the dial")
let night = Day.arc(from: time("2026-12-23T20:00:00Z"), to: time("2026-12-24T04:00:00Z"), on: day("2026-12-24"), athens)!
check(night.0 == 0 && abs(night.1 - 0.25) < 1e-9, "an overnight shift fills the morning of the next day")
let changed = Day.arc(from: time("2027-03-28T04:00:00Z"), to: time("2027-03-28T12:30:00Z"), on: day("2027-03-28"), athens)!
check(abs(changed.0 - 7.0 / 24) < 1e-9, "the dial is right on the day the clocks change")

let grid = Day.monthGrid(day("2026-12-15"), athens)
check(grid.count == 35 && grid[0] == nil && grid[1] == day("2026-12-01"), "December 2026 starts on a Tuesday")
check(Day.monday(day("2026-12-27"), athens) == day("2026-12-21"), "Sunday belongs to the week before")
let now = time("2026-12-22T21:59:00Z")
check(["2026-12-22", "2026-12-24", "2026-12-19", ""].map { Day.dueLabel($0, now: now, athens) } == ["today", "in 2d", "3d late", ""], "due dates read as today, in 2d, 3d late")
func task(_ title: String, _ due: String) -> TaskItem { TaskItem(id: title, title: title, due: due, done: false) }
check(TaskItem.ordered([task("z", ""), task("b", "2026-12-24"), task("a", "2026-12-24"), task("c", "2026-12-01")]).map(\.title) == ["c", "a", "b", "z"], "tasks sort by due date, undated last")

let request = full.events("gab:me@example.com", from: at(0), to: at(60))
check(request.url!.absoluteString.hasPrefix("https://example.com/api/cal/calendars/gab%3Ame%40example.com/events?timeMin=2027"), "calendar IDs are escaped")
check(full.deleteTask("together:../x").url!.absoluteString == "https://example.com/api/cal/tasks/together%3A..%2Fx", "an ID can't change the path")
let draft = EventDraft(title: "Trip", start: day("2026-12-24"), end: day("2026-12-25"), isAllDay: true)
check((draft.body(athens)["end"] as? [String: String])?["date"] == "2026-12-26", "an all-day event is sent with the day after")
check(draft.isValid && !EventDraft(title: "x", start: at(5), end: at(5)).isValid && !EventDraft(start: at(0), end: at(5)).isValid, "an event needs a title and must end after it starts")

check(AlarmPlanner.alarms(for: one, leads: [45, 5], now: base).map(\.fireDate) == [at(15), at(55)], "alarm times can be changed")

func shift(_ from: String, _ to: String) -> Shift { Shift(start: time(from), end: time(to)) }
let old = [shift("2026-12-23T05:00:00Z", "2026-12-23T13:30:00Z"), shift("2026-12-26T07:00:00Z", "2026-12-26T15:30:00Z"), shift("2026-12-27T05:00:00Z", "2026-12-27T13:30:00Z")]
let new = [shift("2026-12-23T05:00:00Z", "2026-12-23T13:30:00Z"), shift("2026-12-24T05:00:00Z", "2026-12-24T13:30:00Z"), shift("2026-12-26T05:00:00Z", "2026-12-26T13:30:00Z"), shift("2027-01-06T05:00:00Z", "2027-01-06T13:30:00Z")]
check(AlarmPlanner.differences(from: old, to: new, oldEnd: day("2027-01-05"), now: now, athens) == ["Thu 24 Dec: new shift 07:00–15:30", "Sat 26 Dec: now 07:00–15:30, was 09:00–17:30", "Sun 27 Dec: shift removed, was 07:00–15:30"], "shift changes are described, and far-off new days aren't")
check(AlarmPlanner.hours(events, from: day("2026-12-21"), to: day("2026-12-28")) == 17, "hours count shifts, not days off")

let dinner = CalendarEvent(eventID: "h", calendarID: "personal", title: "Dinner", location: "Home", notes: "", start: time("2026-12-23T16:00:00Z"), end: time("2026-12-23T18:00:00Z"), isAllDay: false, isRepeating: false)
var settings = ReminderSettings()
let plan = ReminderPlanner.plan(events: events + [dinner], tasks: [task("Passport", "2026-12-24"), task("Someday", "")], settings: settings, now: now, athens)
check(plan.map(\.title) == ["Dinner", "Passport", "Gym"], "events and due tasks remind, shifts and undated tasks don't")
check(plan[0].date == time("2026-12-23T15:30:00Z") && plan[0].body == "At 18:00, Home", "an event reminds 30 minutes before")
check(plan[1].date == time("2026-12-24T07:00:00Z"), "a task reminds at 09:00")
settings.own[dinner.id] = -1
settings.tasks = false
check(ReminderPlanner.plan(events: [dinner], tasks: [task("Passport", "2026-12-24")], settings: settings, now: now, athens).isEmpty, "reminders can be switched off")

var stored = Snapshot(saved: now)
stored.calendars = [HubCalendar(id: "personal"), HubCalendar(id: "g1:x")]
stored.take(calendars: [HubCalendar(id: "personal")], now: now)
check(stored.calendars.count == 2, "a calendar that drops off the list stays at first")
stored.take(calendars: [HubCalendar(id: "personal")], now: now.addingTimeInterval(90_000))
check(stored.calendars.map(\.id) == ["personal"] && stored.missing == [:], "it goes after a day")

let access = WidgetAccess(connection: Connection(link: URL(string: "workalarm://connect?url=https%3A%2F%2Fexample.com&token=k&scope=calendar")!)!,
                          hidden: ["g1:x"], leads: [30], skipped: [now], alarmsOff: [], theme: .sapphire)
check(WidgetAccess(code: " " + access.code + "\n") == access, "a pasted widget key reads back the same")
check(WidgetAccess(code: String(access.code.dropLast(9))) == nil, "half a widget key is refused")
var older = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(access)) as! [String: Any]
older["theme"] = nil
check(WidgetAccess(code: try! JSONSerialization.data(withJSONObject: older).base64EncodedString())?.leads == [30], "a key from before the colours still works")

// The front page. 22 December 2026, 12:00 in Athens.
func clock(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { athens.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }
func item(_ id: String, _ from: Date, _ to: Date, allDay: Bool = false, notes: String = "") -> CalendarEvent {
    CalendarEvent(eventID: id, calendarID: "personal", title: id, location: "", notes: notes, start: from, end: to, isAllDay: allDay, isRepeating: false)
}
let noon = clock(22, 12)
let ahead = Day.ahead([item("over", clock(22, 7), clock(22, 9)), item("tonight", clock(22, 22), clock(23, 2)), item("work", clock(23, 7), clock(23, 15, 30)), item("later", clock(23, 13), clock(23, 14))], now: noon, athens)
check(ahead.map(\.eventID) == ["tonight", "tonight+1", "work+1"], "the dial looks 24 hours ahead")
check(ahead[1].start == clock(22, 0) && ahead[1].end == clock(22, 2), "tomorrow's part sits at its own time")
check(ahead[2].start == clock(22, 7) && ahead[2].end == noon, "and stops at this time tomorrow")
check(Day.ahead([clock(22, 11), clock(23, 6, 30), clock(24, 6, 30)], now: noon, athens) == [clock(22, 6, 30)], "alarms in the next 24 hours")
var board = Snapshot(saved: noon)
board.bothOff = ["2026-12-29", "2026-12-21", "2026-12-25"]
check(board.nextBothOff(from: noon, athens) == clock(25, 0), "next day off together")
board.events = [item("off", clock(22, 0), clock(23, 0), allDay: true, notes: "From EM Shifts sheet"), item("trip", clock(22, 0), clock(24, 0), allDay: true), item("dinner", clock(22, 18), clock(22, 20)), item("past", clock(22, 8), clock(22, 9))]
check(board.comingUp(after: noon, athens).map(\.eventID) == ["dinner", "trip"], "coming up")
let answer = #"{"weather":null,"steps":null,"sleep":{"asleep":401,"start":null,"end":null},"box":{"ok":true,"down":0},"power":null,"unreadMail":3,"news":[]}"#
var front = try! JSONDecoder().decode(FrontPage.self, from: Data(answer.utf8))
check(front.weather == nil && front.unreadMail == 3 && front.box?.ok == true, "parts the box couldn't read are left out")
front.read = noon
check(front.fresh(at: noon.addingTimeInterval(3600), athens).box != nil && front.fresh(at: noon.addingTimeInterval(4 * 3600), athens).box == nil, "old status isn't shown")
check(front.fresh(at: noon.addingTimeInterval(4 * 3600), athens).sleep?.label == "6h 41m", "last night's sleep holds for the day")
check(front.fresh(at: noon.addingTimeInterval(13 * 3600), athens).sleep == nil, "and not into the next")

// Live cards, at the same noon.
func cards(_ events: [CalendarEvent], _ shifts: [Shift] = [], hides: Bool = false, off: Set<Date> = [], skipped: Set<Date> = [], rain: Date? = nil, sleep: Double? = nil, at now: Date = noon) -> [EventCard] {
    CardPlanner.plan(events: events, shifts: shifts, leads: [30, 20, 10], skipped: skipped, alarmsOff: off, sleepHours: sleep, hidesNames: hides, rainFrom: rain, now: now, athens)
}
let work = Shift(start: clock(23, 7), end: clock(23, 15, 30))
var supper = item("Supper", clock(23, 18), clock(23, 20))
supper.location = "Home"
let rota = item("EM Shift", work.start, work.end, notes: "From EM Shifts sheet")
let two = cards([supper, rota, item("Holiday", clock(23, 0), clock(24, 0), allDay: true)], [work])
check(two.map(\.title) == ["Work", "Supper"], "work and timed events get cards, all-day events don't")
check(two[0].opens == clock(23, 6, 30) && two[1].opens == clock(23, 17), "work's card comes with the first alarm, others an hour before")
check(two[0].before == ["Last alarm 06:50"] && two[1].before == ["Home"], "what the cards say")
let secret = cards([supper], [work], hides: true)
check(secret.map(\.title) == ["Work", "Event"] && secret[1].before == [], "hidden names and places are left out of the cards")
check(cards([], [work], skipped: [work.start]).isEmpty && cards([], [work], off: [clock(23, 6, 30)])[0].opens == clock(23, 6, 40), "work's card follows its alarms")
check(cards([item("my shift", clock(23, 7), clock(23, 15)), rota], [work]).map(\.kind) == [.shift], "a shift on two calendars gets one card")
check(cards((0..<9).map { item("\($0)", clock(22, 13 + $0), clock(22, 14 + $0)) }).count == 9, "a busy day gets them all")
check(cards([item("on", clock(22, 11), clock(22, 13)), item("over", clock(22, 9), clock(22, 10))]).map(\.title) == ["on"], "a card lasts until the event ends")
check(cards([item("festival", clock(22, 1), clock(24, 3))]).isEmpty, "a very long event gives up its place after twelve hours")
check(cards([item("walk", clock(22, 13), clock(22, 18))], rain: clock(22, 17))[0].before == ["Rain from 17:00"] && cards([item("walk", clock(22, 13), clock(22, 16))], rain: clock(22, 17))[0].before == [], "rain is told when it matters")

let bed = cards([], [work], sleep: 8)
check(bed.map(\.kind) == [.sleep, .shift] && bed[0].opens == clock(22, 21, 30) && bed[0].start == clock(22, 22, 30) && bed[0].end == clock(23, 6, 30), "wind down comes an hour before bedtime")
let late = Shift(start: clock(23, 17), end: clock(24, 1)), evening = Shift(start: clock(22, 14), end: clock(22, 22, 30))
check(cards([], [late], sleep: 8).map(\.kind) == [.shift] && !cards([], [evening, work], sleep: 8).contains { $0.kind == .sleep }, "not for late shifts, nor during one")
board.tasks = [task("Late", "2026-12-20"), task("Today", "2026-12-22"), task("Later", "2026-12-24"), task("Someday", "")]
check(board.cardTasks(dueOnly: true, now: noon, athens).map(\.title) == ["Late", "Today"] && board.cardTasks(dueOnly: false, now: noon, athens).count == 4, "tasks for the card")

var basket = ShoppingList(items: (1...5).map { .init(title: "\($0)") })
check(basket.rows(after: [], ticked: nil, limit: 3).map(\.id) == ["1", "2", "3"], "the shopping card starts at the top")
basket.items[1].done = true
check(basket.rows(after: ["1", "2", "3"], ticked: "2", limit: 3).map(\.id) == ["1", "2", "3"] && basket.left == 4, "what was just ticked stays, to untick")
basket.items[0].done = true
check(basket.rows(after: ["1", "2", "3"], ticked: "1", limit: 3).map(\.id) == ["1", "3", "4"], "the next tick makes room")
let known = ShoppingCategory.all.flatMap(\.items)
check(Set(known).count == known.count, "nothing is in two categories")
var tapped = ShoppingList()
tapped.pick("Milk")
tapped.pick("Eggs")
tapped.pick("Eggs")
check(tapped.items == [.init(title: "Milk")], "a second tap takes it off again")
tapped.tick("Milk")
tapped.pick("Milk")
check(tapped.left == 1, "tapping something ticked asks for it anew")
tapped.add("  dog   food ")
tapped.add("MILK")
tapped.add(" ")
check(tapped.items.map(\.title) == ["Milk", "Dog food"] && tapped.own == ["Dog food"], "typed things are tidied and kept once")
tapped.tick("Milk")
tapped.clearTicked()
check(tapped.items.map(\.title) == ["Dog food"], "ticked things can be cleared")
tapped.forget("Dog food")
check(tapped == ShoppingList(), "own things can be forgotten")
check([CardIcon.timer("Laundry"), .timer("Oven"), .timer("Nap"), .timer("Meeting")] == [.washer, .flame, .moon, .stopwatch], "timers get a fitting icon")

// The one card, with everything on it.
func part(_ id: String, _ opens: Date, _ start: Date, _ end: Date) -> EventCard { EventCard(id: id, kind: .event, title: id, start: start, end: end, opens: opens) }
let shiftPart = part("work", clock(22, 6), clock(22, 7), clock(22, 15)), dinnerPart = part("dinner", clock(22, 17), clock(22, 18), clock(22, 20)), nextDay = part("next", clock(23, 6), clock(23, 7), clock(23, 15))
check(BoardPlanner.groups([nextDay, dinnerPart, shiftPart], from: nil).map { $0.map(\.id) } == [["work", "dinner"], ["next"]], "a day shares one card")
check(BoardPlanner.groups([dinnerPart, nextDay], from: noon).map { $0.map(\.id) } == [["dinner"], ["next"]], "what comes later that day joins the card that is there")
check(BoardPlanner.groups([nextDay], from: noon).map { $0.map(\.id) } == [[], ["next"]], "and tomorrow waits for its own")
let oven = BoardTimer(id: UUID(), name: "Oven", started: noon, rings: clock(22, 13)), nap = BoardTimer(id: UUID(), name: "Nap", started: noon, rings: clock(22, 14))
let list = BoardList(items: [.init(id: "Milk", title: "Milk")], left: 1)
var busy = Board(from: noon, events: [shiftPart, dinnerPart], timers: [oven, nap], tasks: list, shopping: list)
check(busy.parts(at: noon).map(\.id) == ["work", oven.id.uuidString, "shopping", "tasks"], "four blocks, and lists go before a second timer")
busy.tasks = nil
busy.timers = [oven]
check(busy.parts(at: noon).map(\.id) == ["work", oven.id.uuidString, "shopping", "dinner"], "what comes later goes last")
check(busy.parts(at: clock(22, 17, 30)).map(\.id) == ["dinner", oven.id.uuidString, "shopping"], "finished events leave, and what is on moves up")
check(busy.nextChange(after: noon) == clock(22, 13) && busy.nextChange(after: clock(22, 13)) == clock(22, 15), "the card is drawn again when something starts or ends")

// The assistant, with what the box really answers.
let feedText = #"""
{"at":1798542360000,"looked":null,"face":"report","style":"red","used":{"today":3,"max":120},"cards":[
 {"label":"Wed 30 Dec","title":"Headline: metro strike","detail":"Not checked yet.","why":"Early shift.","buttons":[{"id":"fe","kind":"lookup","label":"Check strike","question":"Q"}],"id":"c1","at":1798542360000,"until":1798606800000,"topic":"metro","state":"open"},
 {"label":"Tonight","title":"Both free","detail":"","why":"","buttons":[],"answered":true,"answer":{"label":"Two that fit","text":"Both fit.","rows":[{"title":"Perfect Days","detail":"2 h 4","add":{"id":"51","kind":"event","label":"Add","title":"Perfect Days","when":"2026-12-29T19:00","done":true}},{"title":"Nothing to add","detail":"","add":null}],"buttons":[],"sources":["https://example.com/a","http://example.com/b","javascript:alert(1)"]},"id":"c2","at":1798538700000,"until":1798570800000,"topic":"t","state":"answered"}]}
"""#
var hisFeed = try JSONDecoder().decode(AssistantFeed.self, from: Data(feedText.utf8))
let soon = Date(timeIntervalSince1970: 1_798_542_400), later = Date(timeIntervalSince1970: 1_798_570_800)
check(hisFeed.style == .red && hisFeed.looked == nil && hisFeed.cards.count == 2, "his feed is read")
check(hisFeed.featured(at: soon)?.id == "c2" && hisFeed.featured(at: later)?.id == "c1", "an answer goes first, until it is over")
check(hisFeed.cards[1].answer?.links.map(\.absoluteString) == ["https://example.com/a"], "only encrypted web addresses open")
check(try JSONDecoder().decode(AssistantFeed.self, from: JSONEncoder().encode(hisFeed)) == hisFeed, "the feed survives saving")
check(hisFeed.cards[1].button("51")?.isDone == true, "a row that was added says so")
hisFeed.cards[1].change("51") { $0.done = false }
check(hisFeed.cards[1].button("51")?.isDone == false, "and can be added again after Undo")
hisFeed.cards[0].state = .working
check(hisFeed.face(at: soon) == .read && hisFeed.featured(at: soon)?.id == "c1", "he reads while he looks something up")
check((try? JSONDecoder().decode(AssistantFeed.self, from: Data(#"{"error":"not allowed"}"#.utf8))) == nil, "an error is never read as an empty feed")
check(try JSONDecoder().decode(AssistantFeed.self, from: Data(#"{"at":1,"looked":null,"face":"new","style":"new","cards":[]}"#.utf8)).face == .watch, "an unknown face or style is no problem")

let pressed = try JSONDecoder().decode(AssistantReply.self, from: Data(#"{"do":{"type":"task","title":"Call the bank","when":"2026-12-31"}}"#.utf8))
check(pressed.wish?.due(AssistantWish.calendar) == "2026-12-31" && pressed.card == nil && pressed.reply == nil, "a task to add")
check(try JSONDecoder().decode(AssistantReply.self, from: Data(#"{"card":null}"#.utf8)).card == nil, "a card can go")
check(AssistantWish(type: "task", title: "Call", when: nil).due(AssistantWish.calendar) == "", "a task without a day")
let film = AssistantWish(type: "event", title: "Film", when: "2026-12-29T19:00").event(AssistantWish.calendar)
check(film?.start == time("2026-12-29T17:00:00Z") && film?.end == time("2026-12-29T18:00:00Z") && film?.calendarID == "personal", "an event lasts an hour, in Athens time")
let wholeDay = AssistantWish(type: "event", title: "Trip", when: "2026-12-31").event(AssistantWish.calendar)
check((wholeDay?.body(AssistantWish.calendar)["end"] as? [String: String]) == ["date": "2027-01-01"], "or the whole day")
check(AssistantWish(type: "event", title: "Trip", when: nil).event(AssistantWish.calendar) == nil && AssistantWish(type: "event", title: "Trip", when: "soon").event(AssistantWish.calendar) == nil, "an event without a time isn't guessed")
let line = try JSONDecoder().decode(AssistantMessage.self, from: Data(#"{"n":1,"at":1798542360000,"who":"serr","text":"hi"}"#.utf8))
check(line.mine && line.answer.text == "hi" && line.answer.buttons.isEmpty, "a line of the talk")

let oldAbout = try JSONDecoder().decode(AssistantAbout.self, from: Data(#"{"tell":["films"],"never":[],"read":{"sleep":true,"mail":false},"quiet":true,"perDay":5,"claudeMax":120,"style":"black","names":[]}"#.utf8))
var newAbout = oldAbout
newAbout.style = .red
newAbout.read["sleep"] = false
let changes = newAbout.changes(from: oldAbout)
check(changes.count == 2 && changes["style"] as? String == "red" && changes["read"] as? [String: Bool] == ["sleep": false], "only what changed is sent")
let press = full.pressAssistant("51", card: "c2", undone: true)
check(press.url?.path == "/api/cal/assistant/press" && press.httpMethod == "POST", "his address")
let pressBody = try JSONSerialization.jsonObject(with: press.httpBody!) as? [String: Any]
check(pressBody?["button"] as? String == "51" && pressBody?["card"] as? String == "c2" && pressBody?["undone"] as? Bool == true, "Undo is told")

func boardWith(_ card: AssistantCard) -> Board {
    let open = part("work", soon.addingTimeInterval(-10), soon, later)
    return Board(from: soon, events: [open], timers: [BoardTimer(id: oven.id, name: "Oven", started: soon, rings: later)], tasks: list, shopping: list, assistant: AssistantSpot(card: card.trimmed, style: .red))
}
check(boardWith(hisFeed.cards[0]).parts(at: soon).map(\.id) == ["work", oven.id.uuidString, "shopping", "assistant"], "he stands below, with three others at most")
check(boardWith(hisFeed.cards[1]).parts(at: soon).map(\.id) == ["work", "assistant"], "his answer leaves room for one")
check(!boardWith(hisFeed.cards[1]).parts(at: later).map(\.id).contains("assistant") && boardWith(hisFeed.cards[1]).nextChange(after: soon) == later, "and goes when it is over")

// The biggest card there can be has to stay under the 4 KB that iOS allows.
let long = String(repeating: "Ω", count: 200)   // Two bytes each, like all Greek.
let longButton = AssistantButton(id: UUID().uuidString, kind: "lookup", label: long, title: long, when: long)
let longAnswer = AssistantAnswer(label: long, text: long, rows: Array(repeating: .init(title: long, detail: long, add: longButton), count: 5), buttons: [longButton, longButton], sources: [long])
let longCard = AssistantCard(id: UUID().uuidString, at: soon, until: later, state: .answered, label: long, title: long, detail: long, why: long, buttons: [longButton, longButton], answer: longAnswer)
let longList = BoardList(items: (0..<6).map { .init(id: "\($0)" + long.prefix(38), title: String(long.prefix(60))) }, left: 9)
var biggest = Board(from: soon, tasks: longList, shopping: longList, assistant: AssistantSpot(card: longCard.trimmed, style: .red), changes: later)
biggest.events = (0..<5).map { _ in EventCard(id: UUID().uuidString, kind: .event, title: String(long.prefix(60)), start: soon, end: later, opens: soon, before: [String(long.prefix(60))]) }
biggest.timers = (0..<4).map { _ in BoardTimer(id: UUID(), name: "Dishwasher", started: soon, rings: later) }
check(try JSONEncoder().encode(biggest).count > 4096 && JSONEncoder().encode(biggest.fitted()).count <= 3600, "the biggest live card is made to fit")
check(biggest.fitted().shopping?.items.first?.id == longList.items[0].id && busy.fitted() == busy, "without breaking its buttons, and a normal one stays as it is")

// Reading times by hand has to agree with Foundation.
let iso = ISO8601DateFormatter()
for text in ["2026-12-23T07:00:00+02:00", "2024-02-29T23:59:59Z", "2025-03-01T00:00:00Z", "2000-12-31T12:30:00-09:30", "1999-01-01T00:00:00+00:00", "2100-03-01T05:00:00Z"] {
    check(Day.instant(text) == iso.date(from: text) && Day.instant(text) != nil, "reads \(text)")
}
check(abs(Day.instant("2026-12-23T07:00:00.250Z")!.timeIntervalSince(iso.date(from: "2026-12-23T07:00:00Z")!) - 0.25) < 0.0001, "reads parts of a second")
check(["", "2026-12-23", "2026-12-23T07:00:00", "2026-13-23T07:00:00Z", "2026-12-23T07:00:00Zx", "2026-12-23 07:00:00Z"].allSatisfy { Day.instant($0) == nil }, "refuses what isn't a time")
check(Day.key(clock(3, 1), athens) == "2026-12-03", "days have two digits")
var again = board
again.saved = noon.addingTimeInterval(60)
check(again.looksLike(board), "a new reading of the same things needs no new widgets")
again.tasks[0].done = true
check(!again.looksLike(board), "a ticked task does")
let trip = EventDraft(title: "Trip", start: clock(24, 9), end: clock(25, 9), isAllDay: true).event(id: "x", athens)
check(trip.start == clock(24, 0) && trip.end == clock(26, 0), "a new all-day event shows on its own days")


// Answers written by the box's own code, with made-up texts.
func box<T: Decodable>(_ type: T.Type, _ text: String) -> T? { try? JSONDecoder().decode(type, from: Data(text.utf8)) }
let quiet = box(AssistantFeed.self, #"{"at":1798448742628,"looked":1798445190799,"face":"watch","style":"black","cards":[],"used":{"today":7,"max":60}}"#)
check(quiet?.cards.isEmpty == true && quiet?.face == .watch, "nothing to say is a normal answer")
let oneCard = box(AssistantFeed.self, #"{"at":1798445003000,"looked":1798445000000,"face":"report","style":"black","cards":[{"label":"Tonight","title":"Made-up card","detail":"Made-up detail","why":"Made-up reason","buttons":[{"id":"8db02e01","kind":"lookup","label":"Look it up","question":"A made-up public question"},{"id":"174affd4","kind":"event","label":"Add it","title":"Made-up event","when":"2026-12-29T20:00"}],"id":"b2e46891-839","at":1798448777297,"until":1798570800000,"topic":"made up","state":"open"}],"used":{"today":1,"max":120}}"#)
check(oneCard?.cards.first?.buttons.map(\.label) == ["Look it up", "Add it"], "a real card")
let added = box(AssistantReply.self, #"{"card":{"label":"Tonight","title":"Made-up card","detail":"Made-up detail","why":"Made-up reason","buttons":[{"id":"174affd4","kind":"event","label":"Add it","title":"Made-up event","when":"2026-12-29T20:00","done":true}],"answered":true,"answer":{"label":"Found","text":"Made-up answer.","rows":[{"title":"Row one","detail":"20:00","add":{"id":"eb82e8ad","kind":"task","label":"Add","title":"Made-up task","when":"2026-12-29"}},{"title":"Row two","detail":"","add":null}],"buttons":[{"id":"bc185698","kind":"dismiss","label":"Done"}],"sources":["https://example.com/a"]},"id":"b2e46891-839","at":1798448777297,"until":1798570800000,"topic":"made up","state":"answered"},"do":{"type":"event","title":"Made-up event","when":"2026-12-29T20:00"}}"#)
check(added?.card?.shownAnswer?.rows.count == 2 && added?.card?.button("174affd4")?.done == true && added?.wish?.event(AssistantWish.calendar) != nil, "a real press that adds an event")
let talked = box(AssistantReply.self, #"{"reply":{"label":"","text":"Made-up reply.","rows":[],"buttons":[{"id":"4ee0b89e","kind":"think","label":"Think","question":"Made-up"}],"sources":[]}}"#)
check(talked?.reply != nil && talked?.card == nil, "a real reply")
for line in [#"{"n":1,"at":1798448777300,"who":"serr","text":"hello"}"#, #"{"n":2,"at":1798448777301,"who":"him","label":"","text":"Made-up reply.","rows":[],"buttons":[{"id":"4ee0b89e","kind":"think","label":"Think","question":"Made-up"}],"sources":[]}"#] {
    check(box(AssistantMessage.self, line) != nil, "a real line of talk")
}
let realAbout = box(AssistantAbout.self, #"{"tell":[],"never":[],"read":{"calendar":true,"weather":true,"sleep":true,"media":true,"box":true,"news":true,"notes":false,"mail":false},"quiet":true,"perDay":20,"claudeMax":60,"style":"black","names":["a","b"]}"#)
check(realAbout?.perDay == 20 && realAbout?.claudeMax == 60 && realAbout?.quiet == true, "real settings")

// Events hidden by name.
for title in ["Live Ops Standup", "LiveOps Daily Stand-up", "live-ops stand up (weekly notes)"] { check(HiddenEvents.hides(nil, title), "hides \(title)") }
for title in ["Live concert", "Ops review", "Stand-up comedy", ""] { check(!HiddenEvents.hides(nil, title), "still shows \(title)") }
check(!HiddenEvents.hides([], "Live Ops Standup") && !HiddenEvents.hides([" - "], "Dinner"), "an empty list or name hides nothing")
func named(_ title: String, notes: String = "") -> CalendarEvent {
    CalendarEvent(eventID: title, calendarID: "g1:x", title: title, location: "", notes: notes, start: soon, end: later, isAllDay: false, isRepeating: true)
}
let daily = [named("Live Ops Standup"), named("Dinner"), named("Live Ops Standup", notes: "From EM Shifts sheet")]
check(daily.shown(hiding: [], names: nil).count == 2 && daily.shown(hiding: ["g1:x"], names: []).isEmpty, "shifts are never hidden by name")
var withDaily = Snapshot(saved: soon)
withDaily.events = Array(daily.prefix(2))
check(withDaily.withoutHidden().events.map(\.title) == ["Dinner"], "widgets leave it out, also with an older key")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
