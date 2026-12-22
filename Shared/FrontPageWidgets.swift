import AppIntents
import SwiftUI
import WidgetKit

/// The spot next to sleep, which can hold different things.
enum OpenSpot: String, AppEnum {
    case bothOff, hours, mail, power
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Open spot"
    static let caseDisplayRepresentations: [OpenSpot: DisplayRepresentation] = [
        .bothOff: "Next day off together", .hours: "Hours this week", .mail: "Unread mail", .power: "Power cost today",
    ]
}

struct FrontPageOptions: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Front page"
    @Parameter(title: "Next to sleep", default: .bothOff) var spot: OpenSpot
    @Parameter(title: "Colours", default: .app) var colours: Colours
}

struct FrontPageProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: Timelines.sample) }
    func snapshot(for options: FrontPageOptions, in context: Context) async -> Entry {
        var entry = await Timelines.current(colours: options.colours, preview: context.isPreview)
        entry.spot = options.spot
        return entry
    }
    func timeline(for options: FrontPageOptions, in context: Context) async -> Timeline<Entry> {
        let timeline = await Timelines.timeline(colours: options.colours)
        let entries = timeline.entries.map { entry in
            var entry = entry
            entry.spot = options.spot
            return entry
        }
        return Timeline(entries: entries, policy: timeline.policy)
    }
}

struct FrontPageWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "frontPage", intent: FrontPageOptions.self, provider: FrontPageProvider()) { entry in
            Frame(entry: entry) { snapshot, _ in FrontPageView(now: entry.date, snapshot: snapshot, spot: entry.spot) }
        }
        .configurationDisplayName("Front page")
        .description("Your day, the next seven days, tasks and more in one place.")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

struct FrontPageView: View {
    @Environment(\.palette) private var palette
    var now: Date
    var snapshot: Snapshot
    var spot: OpenSpot
    private let calendar = Calendar.current

    var body: some View {
        let front = snapshot.front?.fresh(at: now, calendar)
        VStack(alignment: .leading, spacing: 7) {
            header(front?.weather)
            HStack(spacing: 15) {
                DayDial(day: now, events: Day.ahead(snapshot.events, now: now, calendar), alarms: Day.ahead(snapshot.alarms.map(\.fireDate), now: now, calendar), now: now, showsHours: false)
                    .overlay { dialText.padding(27) }
                    .frame(width: 116, height: 116)
                VStack(alignment: .leading, spacing: 9) {
                    let coming = snapshot.comingUp(after: now, calendar).prefix(2)
                    ForEach(coming) { comingRow($0) }
                    if coming.isEmpty { Text("Nothing planned").foregroundStyle(palette.muted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            line
            WeekStrip(now: now, snapshot: snapshot)
            line
            VStack(alignment: .leading, spacing: 8) {
                let tasks = snapshot.openTasks
                ForEach(tasks.prefix(2)) { TaskLine(task: $0, now: now) }
                if tasks.isEmpty { Text("No tasks").foregroundStyle(palette.muted) }
            }
            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            line
            HStack(spacing: 6) {
                cell("Slept", front?.sleep?.label ?? "–")
                openSpot(front)
                cell("Steps", front?.steps?.formatted() ?? "–")
                let box = front?.box
                cell("Box", box.map { $0.ok ? "OK" : "\($0.down ?? 1) down" } ?? "–", box.map { $0.ok ? palette.accent : palette.event } ?? palette.text)
            }
        }
        .font(.manrope(13))
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
    }

    private var line: some View { palette.line.frame(height: 1) }

    private func header(_ weather: FrontPage.Weather?) -> some View {
        HStack(spacing: 7) {
            Text(now, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated)).font(.manrope(18, .bold))
            Spacer()
            if let weather {
                if let rain = weather.rainFrom.flatMap(Day.instant), rain > now.addingTimeInterval(-3 * 3600) {
                    Text(rain <= now ? "Rain now" : "Rain from \(rain.clock)").font(.manrope(12)).foregroundStyle(palette.muted)
                }
                Image(systemName: weather.symbol).foregroundStyle(palette.accent)
                Text("\(Int(weather.now.rounded()))°").font(.manrope(17, .bold))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    /// The countdown is kept right by iOS, so it doesn't wait for the next refresh.
    private var dialText: some View {
        VStack(spacing: 0) {
            if let shift = snapshot.shifts.first(where: { $0.end > now }) {
                let started = shift.start <= now
                Text(started ? "Work ends in" : "Work in").font(.manrope(9)).foregroundStyle(palette.muted)
                Text(started ? shift.end : shift.start, style: .relative).font(.manrope(15, .semibold)).multilineTextAlignment(.center)
                Text(shift.start.clock + "–" + shift.end.clock).font(.manrope(9)).foregroundStyle(palette.accent)
            } else {
                Text("No shifts").font(.manrope(14, .semibold))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private func comingRow(_ event: CalendarEvent) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(palette.color(event)).frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.displayTitle)
                Text(when(event)).font(.manrope(12)).foregroundStyle(palette.muted)
            }
            .lineLimit(1)
        }
    }

    private func when(_ event: CalendarEvent) -> String {
        if event.start <= now { return event.isAllDay ? "Today" : "Until \(event.end.clock)" }
        let day = calendar.isDate(event.start, inSameDayAs: now) ? "Today" : event.start.formatted(.dateTime.weekday(.abbreviated))
        guard !event.isAllDay else { return day }
        let alarm = event.isShift ? snapshot.alarms.first { $0.shiftStart == event.start } : nil
        return "\(day) \(event.start.clock)" + (alarm.map { ", alarm \($0.fireDate.clock)" } ?? "")
    }

    @ViewBuilder private func openSpot(_ front: FrontPage?) -> some View {
        switch spot {
        case .bothOff:
            let day = snapshot.nextBothOff(from: now, calendar)
            cell("Both off", day.map { $0.formatted(.dateTime.weekday(.abbreviated).day()) } ?? "–", heart: day != nil)
        case .hours:
            let monday = Day.monday(now, calendar)
            let hours = AlarmPlanner.hours(snapshot.events, from: monday, to: calendar.date(byAdding: .day, value: 7, to: monday)!)
            cell("This week", hours.formatted(.number.precision(.fractionLength(0...1))) + " h")
        case .mail:
            cell("Mail", front?.unreadMail.map { "\($0) new" } ?? "–")
        case .power:
            cell("Power", front?.power.map { $0.today.formatted(.currency(code: $0.currency ?? "EUR")) } ?? "–")
        }
    }

    private func cell(_ title: String, _ value: String, _ color: Color? = nil, heart: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.manrope(11)).foregroundStyle(palette.muted)
            HStack(spacing: 3) {
                if heart { Image(systemName: "heart.fill").font(.system(size: 10)).foregroundStyle(palette.heart) }
                Text(value).font(.manrope(16, .bold)).foregroundStyle(color ?? palette.text)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Seven days with the time each shift starts.
struct WeekStrip: View {
    @Environment(\.palette) private var palette
    var now: Date
    var snapshot: Snapshot

    var body: some View {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        HStack(spacing: 4) {
            ForEach((0..<7).map { calendar.date(byAdding: .day, value: $0, to: today)! }, id: \.self) { day in
                let shift = snapshot.shifts.first { calendar.isDate($0.start, inSameDayAs: day) }
                VStack(spacing: 0) {
                    Text(day, format: .dateTime.weekday(.abbreviated)).font(.manrope(10)).foregroundStyle(palette.muted)
                    Text(day, format: .dateTime.day()).font(.manrope(14, .bold)).foregroundStyle(shift == nil ? palette.muted : palette.text)
                    Text(shift?.start.clock ?? "off").font(.manrope(10, .semibold)).foregroundStyle(shift == nil ? palette.muted : palette.accent)
                }
                .lineLimit(1)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity)
                .background(shift == nil ? Color.clear : palette.track, in: .rect(cornerRadius: 9))
            }
        }
    }
}

struct NewsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "news", intent: ColourOptions.self, provider: Provider()) { entry in
            Frame(entry: entry) { snapshot, _ in NewsWidgetView(now: entry.date, snapshot: snapshot) }
        }
        .configurationDisplayName("News")
        .description("The newest headlines from the sites you follow.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct NewsWidgetView: View {
    @Environment(\.palette) private var palette
    var now: Date
    var snapshot: Snapshot

    var body: some View {
        let news = snapshot.front?.news ?? []
        VStack(alignment: .leading, spacing: 6) {
            Text("News").font(.manrope(16, .bold))
            ForEach(news.prefix(3)) { item in
                if let link = item.link { Link(destination: link) { row(item) } } else { row(item) }
            }
            if news.isEmpty { Text("No headlines yet").foregroundStyle(palette.muted) }
            Spacer(minLength: 0)
        }
        .font(.manrope(13))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
    }

    private func row(_ item: FrontPage.Headline) -> some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 2).fill(palette.accentDeep).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title)
                Text([item.site, item.at.flatMap(Day.instant).map(age)].compactMap { $0 }.joined(separator: ", ")).font(.manrope(11)).foregroundStyle(palette.muted)
            }
            .lineLimit(1)
        }
    }

    private func age(_ date: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        return minutes < 60 ? "\(minutes) min ago" : minutes < 1440 ? "\(minutes / 60) h ago" : "\(minutes / 1440) d ago"
    }
}

extension FrontPage.Headline {
    /// Widgets can only open their own app, which passes the address on to the browser.
    var link: URL? {
        guard let url, url.hasPrefix("https://") else { return nil }
        var link = URLComponents()
        link.scheme = "workalarm"
        link.host = "open"
        link.queryItems = [URLQueryItem(name: "url", value: url)]
        return link.url
    }

    static func address(in link: URL) -> URL? {
        guard link.host() == "open",
              let text = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
              let url = URL(string: text), url.scheme == "https" else { return nil }
        return url
    }
}

extension FrontPage.Weather {
    var symbol: String {
        let code = code ?? ""
        let night = code.hasSuffix("N")
        return switch code.trimmingCharacters(in: CharacterSet(charactersIn: "DN")) {
        case "Clear": night ? "moon.stars.fill" : "sun.max.fill"
        case "FewClouds", "ThinClouds", "PartlyCloudy": night ? "cloud.moon.fill" : "cloud.sun.fill"
        case "Fog": "cloud.fog.fill"
        case "LightRain": "cloud.drizzle.fill"
        case "Rain": "cloud.rain.fill"
        case "Storm": "cloud.bolt.rain.fill"
        case "Sleet": "cloud.sleet.fill"
        case "LightSnow", "Snow": "cloud.snow.fill"
        default: "cloud.fill"
        }
    }
}
