import SwiftUI
import WidgetKit

// Phase 9 iOS widgets (WidgetKit).
//
// STATUS, honestly: the PrayerWidget target IS wired into
// Runner.xcodeproj (embedded, App Group entitlement, privacy
// manifest), but no iOS build has been verified yet (no Mac in
// this environment). First Mac build: ios/SIGNING.md.
//
// Data: AppDelegate writes Dart's payload (home_widget_service.dart)
// into the App Group suite below and reloads timelines on every
// schedule/reschedule publish. Timeline entries are generated at
// each prayer instant in the payload (iOS horizon: 8 days), so the
// next-prayer widget rolls over by itself even if the app is not
// opened; after the payload runs out it shows the open-app state
// instead of a stale time. The countdown uses
// Text(timerInterval:countsDown:) on iOS 16+ (Text(_:style:.timer)
// on iOS 15) and ticks without reloads.

let appGroupId = "group.com.masjedy.app"
let payloadKey = "widget_payload_v1"

struct WidgetPrayer: Decodable {
    let name: String
    let epochMs: Int64
    var date: Date { Date(timeIntervalSince1970: Double(epochMs) / 1000) }
}

struct WidgetDay: Decodable {
    let date: String
    let prayers: [WidgetPrayer]
}

struct WidgetPayload: Decodable {
    let v: Int
    let language: String
    let timezone: String
    let days: [WidgetDay]

    var isArabic: Bool { language == "ar" }
    var flat: [WidgetPrayer] {
        days.flatMap { $0.prayers }.sorted { $0.epochMs < $1.epochMs }
    }

    func next(after now: Date) -> WidgetPrayer? {
        flat.first { $0.date > now }
    }

    func currentDay(after now: Date) -> [WidgetPrayer]? {
        days.first { ($0.prayers.last?.date ?? .distantPast) > now }?.prayers
    }

    /// True when [date] is on a later calendar day than [now] at
    /// the prayer place (payload timezone): after Isha the next
    /// Fajr / rolled table are tomorrow's and must be labelled.
    func isTomorrow(_ date: Date, after now: Date) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        if let tz = TimeZone(identifier: timezone) { cal.timeZone = tz }
        return cal.startOfDay(for: date) > cal.startOfDay(for: now)
    }

    static func load() -> WidgetPayload? {
        guard let raw = UserDefaults(suiteName: appGroupId)?.string(forKey: payloadKey),
              let data = raw.data(using: .utf8),
              let payload = try? JSONDecoder().decode(WidgetPayload.self, from: data),
              payload.v == 1, !payload.days.isEmpty
        else { return nil }
        return payload
    }
}

func localizedName(_ name: String, arabic: Bool) -> String {
    guard arabic else { return name }
    switch name {
    case "Fajr": return "الفجر"
    case "Sunrise": return "الشروق"
    case "Dhuhr": return "الظهر"
    case "Asr": return "العصر"
    case "Maghrib": return "المغرب"
    case "Isha": return "العشاء"
    default: return name
    }
}

func formatTime(_ prayer: WidgetPrayer, payload: WidgetPayload) -> String {
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: payload.isArabic ? "ar" : "en")
    fmt.dateFormat = "h:mm a"
    // Wall-clock at the prayer place, matching the app screen even
    // for a manually picked city in another timezone.
    if let tz = TimeZone(identifier: payload.timezone) {
        fmt.timeZone = tz
    }
    return fmt.string(from: prayer.date)
}

struct PrayerEntry: TimelineEntry {
    let date: Date
    let payload: WidgetPayload?
}

struct PrayerProvider: TimelineProvider {
    func placeholder(in context: Context) -> PrayerEntry {
        PrayerEntry(date: Date(), payload: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (PrayerEntry) -> Void) {
        completion(PrayerEntry(date: Date(), payload: WidgetPayload.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PrayerEntry>) -> Void) {
        let now = Date()
        let payload = WidgetPayload.load()
        var entries = [PrayerEntry(date: now, payload: payload)]
        // One entry at each upcoming prayer instant: the widget
        // advances to the following prayer on its own.
        if let payload {
            for prayer in payload.flat where prayer.date > now {
                entries.append(PrayerEntry(date: prayer.date, payload: payload))
            }
        }
        // Reload just after the last FUTURE prayer so an exhausted
        // payload flips to the open-app state. When there is no
        // future prayer (empty/stale payload) entries holds only
        // `now`, so keying off entries.last reloaded every 60s
        // forever, burning the widget refresh budget; retry hourly
        // instead until the app publishes a fresh payload.
        let lastFuture = payload?.flat.last { $0.date > now }?.date
        let reload = lastFuture?.addingTimeInterval(60)
            ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: entries, policy: .after(reload)))
    }
}

private let navy = Color(red: 0x0F / 255, green: 0x1B / 255, blue: 0x33 / 255)
private let gold = Color(red: 0xD4 / 255, green: 0xAF / 255, blue: 0x52 / 255)
private let cream = Color(red: 0xE4 / 255, green: 0xE0 / 255, blue: 0xD6 / 255)
private let muted = Color(red: 0x9A / 255, green: 0xA4 / 255, blue: 0xB8 / 255)

struct EmptyWidgetView: View {
    let arabic: Bool
    var body: some View {
        Text(arabic ? "افتح مسجدي لتحديث المواقيت" : "Open Masjedy to update prayer times")
            .font(.footnote)
            .foregroundColor(muted)
            .multilineTextAlignment(.center)
            .padding()
    }
}

/// Live countdown to the next prayer. `Text(timerInterval:)`
/// is iOS 16+; PrayerWidget deploys to iOS 15, so older systems
/// use the iOS 14+ timer date style, which also ticks live in
/// widgets and counts down to a future date.
@ViewBuilder
func countdownText(from start: Date, to end: Date) -> some View {
    if #available(iOS 16.0, *) {
        Text(timerInterval: start...end, countsDown: true)
    } else {
        Text(end, style: .timer)
    }
}

struct NextPrayerWidgetView: View {
    let entry: PrayerEntry

    var body: some View {
        if let payload = entry.payload, let next = payload.next(after: entry.date) {
            VStack(spacing: 2) {
                Text(
                    (payload.isArabic ? "الصلاة التالية" : "Next prayer")
                        + (payload.isTomorrow(next.date, after: entry.date)
                            ? " · " + (payload.isArabic ? "غدًا" : "Tomorrow")
                            : "")
                )
                    .font(.caption)
                    .foregroundColor(muted)
                Text(localizedName(next.name, arabic: payload.isArabic))
                    .font(.title2.bold())
                    .foregroundColor(gold)
                Text(formatTime(next, payload: payload))
                    .font(.subheadline)
                    .foregroundColor(cream)
                countdownText(from: entry.date, to: next.date)
                    .font(.headline)
                    .foregroundColor(gold)
                    .multilineTextAlignment(.center)
            }
            .environment(\.layoutDirection, payload.isArabic ? .rightToLeft : .leftToRight)
        } else {
            EmptyWidgetView(arabic: entry.payload?.isArabic ?? false)
        }
    }
}

struct PrayerTimesWidgetView: View {
    let entry: PrayerEntry

    var body: some View {
        if let payload = entry.payload, let day = payload.currentDay(after: entry.date) {
            let next = payload.next(after: entry.date)
            VStack(alignment: .leading, spacing: 3) {
                Text(
                    (payload.isArabic ? "مواقيت الصلاة" : "Prayer times")
                        + ((day.first.map {
                            payload.isTomorrow($0.date, after: entry.date)
                        } ?? false)
                            ? " · " + (payload.isArabic ? "غدًا" : "Tomorrow")
                            : "")
                )
                    .font(.subheadline.bold())
                    .foregroundColor(gold)
                ForEach(day, id: \.name) { prayer in
                    HStack {
                        Text(localizedName(prayer.name, arabic: payload.isArabic))
                        Spacer()
                        Text(formatTime(prayer, payload: payload))
                    }
                    .font(.footnote)
                    .foregroundColor(prayer.epochMs == next?.epochMs ? gold : cream)
                }
            }
            .padding()
            .environment(\.layoutDirection, payload.isArabic ? .rightToLeft : .leftToRight)
        } else {
            EmptyWidgetView(arabic: entry.payload?.isArabic ?? false)
        }
    }
}

@available(iOS 17.0, *)
struct WidgetBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.containerBackground(navy, for: .widget)
    }
}

extension View {
    @ViewBuilder
    func widgetBackground() -> some View {
        if #available(iOS 17.0, *) {
            modifier(WidgetBackgroundModifier())
        } else {
            background(navy)
        }
    }
}

struct NextPrayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MasjedyNextPrayer", provider: PrayerProvider()) { entry in
            NextPrayerWidgetView(entry: entry).widgetBackground()
        }
        .configurationDisplayName("Masjedy: Next prayer")
        .description("Next prayer and countdown")
        .supportedFamilies([.systemSmall])
    }
}

struct PrayerTimesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MasjedyPrayerTimes", provider: PrayerProvider()) { entry in
            PrayerTimesWidgetView(entry: entry).widgetBackground()
        }
        .configurationDisplayName("Masjedy: Prayer times")
        .description("Today's prayer times")
        .supportedFamilies([.systemMedium])
    }
}

@main
struct MasjedyWidgetBundle: WidgetBundle {
    var body: some Widget {
        NextPrayerWidget()
        PrayerTimesWidget()
    }
}
