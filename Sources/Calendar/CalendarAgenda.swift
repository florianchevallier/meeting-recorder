import Foundation

/// A finished recording as the popover needs it: start parsed from the filename and sidecars
/// checked once per `CalendarMonitor.refresh()`, never from a view's `body`.
struct AgendaRecording: Equatable, Sendable {
    let url: URL
    let start: Date
    var hasTranscript = false
    var hasLiveTranscript = false
    var hasTranscriptJSON = false
}

/// What the popover shows at a given instant: today's meetings split into
/// upcoming (including in progress) and past, each past one with its
/// recordings. Pure, so the view can recompute it every minute for free.
struct CalendarAgenda: Equatable, Sendable {
    struct Entry: Equatable, Sendable, Identifiable {
        let event: CalendarEvent
        let recordings: [AgendaRecording]
        var id: String { event.id }
    }

    /// Soonest first; an in-progress meeting comes first.
    let upcoming: [Entry]
    /// Most recent first.
    let past: [Entry]
    /// A meeting was left out (see `hiding`): an empty list then means "no *other* meeting".
    var hidesEntry = false

    static let empty = CalendarAgenda(upcoming: [], past: [])

    init(upcoming: [Entry], past: [Entry]) {
        self.upcoming = upcoming
        self.past = past
    }

    init(
        events: [CalendarEvent],
        recordings: [AgendaRecording],
        now: Date,
        calendar: Calendar = .current,
        limit: Int = Constants.Calendar.menuEntriesLimit,
        hiding hidden: (id: String, isRecording: Bool)? = nil
    ) {
        func entry(_ event: CalendarEvent) -> Entry {
            Entry(
                event: event,
                recordings: CalendarMatcher.recordings(for: event, among: events, in: recordings)
            )
        }
        // The popover's top row already shows `hidden`: left out while it's being recorded or has no
        // recording yet; once recorded, its row keeps the recording's actions.
        let all = events.filter { calendar.isDate($0.start, inSameDayAs: now) || $0.contains(now) }.map(entry)
        let today = all.filter { $0.id != hidden?.id || !(hidden?.isRecording == true || $0.recordings.isEmpty) }
        self.upcoming = Array(
            today.filter { $0.event.end > now }
                .sorted { $0.event.start < $1.event.start }
                .prefix(limit))
        self.past = Array(
            today.filter { $0.event.end <= now }
                .sorted { $0.event.start > $1.event.start }
                .prefix(limit))
        self.hidesEntry = today.count < all.count
    }

    /// Whole minutes until `event` starts, rounded up ("in 4 min" from 3 min 10 s).
    static func minutesUntilStart(of event: CalendarEvent, at now: Date) -> Int {
        Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
    }

    /// The meeting the popover's top row is about: the one in progress, else the next one
    /// if it starts within `lead`.
    func nowEvent(at now: Date, lead: TimeInterval = Constants.Calendar.nowRowLead) -> CalendarEvent? {
        guard let event = upcoming.first?.event, event.start.timeIntervalSince(now) <= lead else { return nil }
        return event
    }
}

/// One reminder notification to schedule.
struct MeetingReminder: Equatable, Sendable {
    let eventID: String
    let title: String
    let start: Date
    let fireDate: Date
}

enum MeetingReminderPlanner {
    /// Reminders for events starting within `horizon`, `lead` before their
    /// start; reminders whose fire date already passed are skipped.
    static func plan(
        events: [CalendarEvent],
        now: Date,
        lead: TimeInterval,
        horizon: TimeInterval = Constants.Calendar.reminderHorizon
    ) -> [MeetingReminder] {
        events
            .filter { $0.start > now && $0.start <= now.addingTimeInterval(horizon) }
            .map { MeetingReminder(eventID: $0.id, title: $0.title, start: $0.start, fireDate: $0.start - lead) }
            .filter { $0.fireDate > now }
            .sorted { $0.fireDate < $1.fireDate }
    }
}
