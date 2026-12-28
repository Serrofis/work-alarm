import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) {
    print(ok ? "ok    \(name)" : "FAIL  \(name)")
    if !ok { failures += 1 }
}
func box<T: Decodable>(_ type: T.Type, _ text: String) -> T? { try? JSONDecoder().decode(type, from: Data(text.utf8)) }
let soon = Date(timeIntervalSince1970: 1_798_542_400), later = Date(timeIntervalSince1970: 1_798_570_800)

// His feed.
let feedText = #"""
{"at":1798542360000,"looked":null,"face":"report","style":"red","used":{"today":3,"max":120},"show":["c2"],"cards":[
 {"label":"Wed 30 Dec","title":"Headline: metro strike","detail":"Not checked yet.","why":"Early shift.","buttons":[{"id":"fe","kind":"lookup","label":"Check strike","question":"Q"}],"id":"c1","at":1798542360000,"until":1798606800000,"topic":"metro","state":"open"},
 {"label":"Tonight","title":"Both free","detail":"","why":"","buttons":[],"answered":true,"answer":{"label":"Two that fit","text":"Both fit.","rows":[{"title":"Perfect Days","detail":"2 h 4","add":{"id":"51","kind":"event","label":"Add","title":"Perfect Days","when":"2026-12-29T19:00","done":true}},{"title":"Nothing to add","detail":"","add":null}],"buttons":[],"sources":["https://example.com/a","http://example.com/b","javascript:alert(1)"]},"id":"c2","at":1798538700000,"until":1798570800000,"topic":"t","state":"answered"},
 {"label":"","title":"Train","detail":"Platform 2","why":"","buttons":[{"id":"x","kind":"dismiss","label":"Done"}],"id":"c3","at":1798538700000,"until":1798550000000,"topic":"t","state":"open","pinned":true,"countTo":1798549000000}]}
"""#
var feed = try JSONDecoder().decode(AssistantFeed.self, from: Data(feedText.utf8))
check(feed.style == .red && feed.looked == nil && feed.cards.count == 3, "his feed is read")
check(feed.cards[2].pinned && feed.cards[2].countTo == Date(timeIntervalSince1970: 1_798_549_000) && !feed.cards[0].pinned, "a countdown is read")
check(feed.featured(at: soon)?.id == "c2" && feed.featured(at: later)?.id == "c1", "an answer goes first, until it is over")
check(feed.cards[1].answer?.links.map(\.absoluteString) == ["https://example.com/a"], "only encrypted web addresses open")
check(try JSONDecoder().decode(AssistantFeed.self, from: JSONEncoder().encode(feed)) == feed, "the feed survives saving")
feed.cards[1].change("51") { $0.done = false }
check(feed.cards[1].button("51")?.isDone == false, "what was added can be added again after Undo")
check(box(AssistantFeed.self, #"{"error":"not allowed"}"#) == nil, "an error is never read as an empty feed")
check(box(AssistantFeed.self, #"{"at":1,"looked":null,"face":"new","style":"new","cards":[]}"#)?.face == .watch, "an unknown face or style is no problem")

// What he puts on the live card.
check(feed.chosen(at: soon, pressed: nil).map(\.id) == ["c2", "c3"], "he chooses, and what was asked for is there too")
check(feed.chosen(at: soon, pressed: "c1").map(\.id) == ["c1", "c2", "c3"], "a pressed card goes first")
check(feed.chosen(at: later, pressed: nil).isEmpty, "nothing when he chose only what is over")
var old = feed
old.show = nil
check(old.chosen(at: soon, pressed: nil).map(\.id) == ["c2"], "a box that doesn't choose yet gets the main thing")

// The live card.
let things = feed.chosen(at: soon, pressed: nil)
let reply = LiveCard.Reply(asked: "eggs?", text: "Six minutes.", at: soon)
check(LiveCard(now: soon).main(at: soon) == .home && LiveCard(now: soon).changes == nil, "Talk is there with nothing to say")
let two = LiveCard(things: things, now: soon)
check(two.main(at: soon) == .thing(things[0].trimmed) && two.second(at: soon)?.id == "c3", "his choice, one below the other")
check(two.changes == feed.cards[2].countTo && two.second(at: feed.cards[2].until!) == nil && two.main(at: later) == .home, "both go when they are over")
let answered = LiveCard(reply: reply, things: things, now: soon)
check(answered.main(at: soon) == .reply(reply) && answered.second(at: soon)?.id == "c2", "an answer goes first")
check(answered.main(at: soon.addingTimeInterval(1801)) == .thing(things[0].trimmed), "for half an hour")
let asking = LiveCard(reply: reply, asked: "and duck eggs?", askedAt: soon, now: soon)
check(asking.main(at: soon) == .thinking("and duck eggs?") && asking.main(at: asking.changes!) == .reply(reply), "he looks, but not for ever")
for main in [two.main(at: soon), answered.main(at: soon), asking.main(at: soon), .home] { check(LiveCard.height(of: main) + 4 + 38 <= 160, "there is room for one more below") }

// iOS allows 4 KB.
let long = String(repeating: "Ω", count: 5000)
let longButton = AssistantButton(id: UUID().uuidString, kind: "lookup", label: long, title: long, when: long)
let longAnswer = AssistantAnswer(label: long, text: long, rows: Array(repeating: .init(title: long, detail: long, add: longButton), count: 5), buttons: [longButton, longButton], sources: [long], short: long)
let longCard = AssistantCard(id: UUID().uuidString, at: soon, until: later, state: .answered, label: long, title: long, detail: long, why: long, buttons: [longButton, longButton], answer: longAnswer, pinned: true, countTo: later)
let biggest = LiveCard(reply: .init(asked: long, text: long, at: soon, button: longButton), asked: long, askedAt: soon, things: [longCard, longCard, longCard], now: soon)
let size = try JSONEncoder().encode(biggest).count
check(size < 3700, "the biggest live card fits (\(size) bytes)")

// Adding.
let pressed = box(AssistantReply.self, #"{"do":{"type":"task","title":"Call the bank","when":"2026-12-31"}}"#)
check(pressed?.wish?.due == "2026-12-31" && pressed?.card == nil && pressed?.reply == nil, "a task to add")
check(AssistantWish(type: "task", title: "Call", when: nil).due == "", "a task without a day")
func moments(_ when: String?) -> [String?] {
    let event = AssistantWish(type: "event", title: "Film", when: when).event
    return ["start", "end"].map { (event?[$0] as? [String: String]).flatMap { $0["dateTime"] ?? $0["date"] } }
}
check(moments("2026-12-29T19:00") == ["2026-12-29T17:00:00Z", "2026-12-29T18:00:00Z"], "an event lasts an hour, in Athens time")
check(moments("2026-07-01T19:00")[0] == "2026-07-01T16:00:00Z", "also in summer")
check(moments("2026-12-31") == ["2026-12-31", "2027-01-01"], "or the whole day")
for when in [nil, "soon", "2026-13-01", "2026-02-30", "2026-12-29T25:00", "2026-12-29T", ""] { check(moments(when) == [nil, nil], "an event isn't guessed from \(when ?? "nothing")") }

// The talk.
let line = box(AssistantMessage.self, #"{"n":1,"at":1798542360000,"who":"serr","text":"hi"}"#)
check(line?.mine == true && line?.answer.text == "hi", "a line of the talk")
let talked = box(AssistantReply.self, #"{"reply":{"label":"","text":"Long answer.","short":"Short.","rows":[],"buttons":[],"sources":[],"cards":[{"id":"p","at":1798539526223,"until":1798562700000,"topic":"pinned","state":"open","label":"Departs 18:40","title":"Train","detail":"","why":"You asked for it.","pinned":true,"countTo":1798562400000,"buttons":[{"id":"c2","kind":"dismiss","label":"Done"}]}],"show":["p"]}}"#)
check(talked?.reply?.answer.short == "Short." && talked?.cards?.first?.pinned == true && talked?.show == ["p"], "a reply with a short form and new cards")
check(box(AssistantReply.self, #"{"reply":{"text":"Hi."}}"#)?.cards == nil, "and without")
let before = box(AssistantAbout.self, #"{"tell":["films"],"never":[],"read":{"sleep":true,"mail":false},"quiet":true,"perDay":5,"claudeMax":120,"style":"black","names":[]}"#)!
var after = before
after.style = .red
after.read["sleep"] = false
let changes = after.changes(from: before)
check(changes.count == 2 && changes["style"] as? String == "red" && changes["read"] as? [String: Bool] == ["sleep": false], "only what changed is sent")

// Connecting.
let link = Connection(link: URL(string: "boxassistant://connect?url=https%3A%2F%2Fbox.example%2F&token=abc&scope=assistant")!)
check(link?.token == "abc" && link?.feed.url?.absoluteString == "https://box.example/api/cal/assistant/feed", "the web calendar's link")
check(link?.feed.value(forHTTPHeaderField: "Authorization") == "Bearer abc", "with its key")
for bad in ["workalarm://connect?url=https%3A%2F%2Fbox.example&token=a", "boxassistant://connect?url=ftp%3A%2F%2Fbox.example&token=a", "boxassistant://connect?url=https%3A%2F%2Fbox.example&token=", "boxassistant://connect?url=https%3A%2F%2Fbox.example"] {
    check(Connection(link: URL(string: bad)!) == nil, "refuses \(bad)")
}
let workAlarm = Data(#"{"connection":{"base":"https:\/\/box.example","token":"wa","opensCalendar":true},"hidden":[],"leads":[30],"skipped":[],"alarmsOff":[],"theme":"forest"}"#.utf8).base64EncodedString()
check(Connection(code: workAlarm)?.token == "wa", "Work Alarm's widget key works here")
check(Connection(code: WidgetAccess(connection: link!).code) == link && Connection(code: "hello") == nil && Connection(code: "") == nil, "and so does its own")
let press = link!.press("51", card: "c2", undone: true)
let body = try JSONSerialization.jsonObject(with: press.httpBody!) as? [String: Any]
check(press.httpMethod == "POST" && body?["button"] as? String == "51" && body?["card"] as? String == "c2" && body?["undone"] as? Bool == true, "Undo is told")
check(link!.remove("a/b", isEvent: true).url?.absoluteString.hasSuffix("/api/cal/calendars/personal/events/a%2Fb") == true, "names are escaped")
check(link!.add(AssistantWish(type: "mail", title: "x", when: nil)) == nil, "only tasks and events are added")

check(LiveCard.height(of: .reply(reply), alone: true) <= 160, "an answer alone may be taller")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
