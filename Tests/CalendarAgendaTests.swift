import Testing
import Foundation
@testable import MeetingRecorder

@Suite("CalendarAgenda")
struct CalendarAgendaTests {
    typealias F = CalendarFixtures

    private func agenda(_ events: [CalendarEvent], recordings: [AgendaRecording] = [], now: Date, limit: Int = 3)
        -> CalendarAgenda
    {
        CalendarAgenda(events: events, recordings: recordings, now: now, calendar: F.calendar, limit: limit)
    }

    @Test("Upcoming includes the meeting in progress; past is most recent first; other days excluded")
    func split() {
        let early = F.event("early", F.date(8), F.date(8, 30))
        let late = F.event("late", F.date(9), F.date(9, 30))
        let now = F.event("now", F.date(10), F.date(11))
        let later = F.event("later", F.date(15), F.date(16))
        let tomorrow = F.event("tomorrow", F.date(9, day: 23), F.date(10, day: 23))

        let result = agenda([later, tomorrow, early, now, late], now: F.date(10, 15))
        #expect(result.upcoming.map(\.id) == ["now", "later"])
        #expect(result.past.map(\.id) == ["late", "early"])
    }

    @Test("Each list is capped")
    func limit() {
        let events = (8..<16).map { F.event("e\($0)", F.date($0), F.date($0, 30)) }
        let result = agenda(events, now: F.date(12, 45), limit: 2)
        #expect(result.upcoming.map(\.id) == ["e13", "e14"])
        #expect(result.past.map(\.id) == ["e12", "e11"])
    }

    @Test("Past meetings carry their recordings")
    func recordings() {
        let review = F.event("review", F.date(10), F.date(11))
        let file = F.agendaRecording(9, 58, title: "review")
        let result = agenda([review], recordings: [file, F.agendaRecording(14, 0)], now: F.date(12))
        #expect(result.past.first?.recordings == [file])
    }

    @Test("Minutes until a start are rounded up")
    func minutesUntilStart() {
        let daily = F.event("daily", F.date(10), F.date(10, 15))
        #expect(CalendarAgenda.minutesUntilStart(of: daily, at: F.date(9, 56).addingTimeInterval(50)) == 4)
        #expect(CalendarAgenda.minutesUntilStart(of: daily, at: F.date(9, 56)) == 4)
        #expect(CalendarAgenda.minutesUntilStart(of: daily, at: F.date(9, 59).addingTimeInterval(59)) == 1)
    }

    @Test("The top row names the meeting in progress, else the next one only when it starts soon")
    func nowEvent() {
        let daily = F.event("daily", F.date(10), F.date(10, 15))
        let review = F.event("review", F.date(14), F.date(15))
        let events = [daily, review]
        #expect(agenda(events, now: F.date(10, 5)).nowEvent(at: F.date(10, 5)) == daily)
        #expect(agenda(events, now: F.date(9, 56)).nowEvent(at: F.date(9, 56), lead: 600) == daily)
        #expect(agenda(events, now: F.date(9, 30)).nowEvent(at: F.date(9, 30), lead: 600) == nil)
        #expect(agenda(events, now: F.date(16)).nowEvent(at: F.date(16)) == nil)
    }

    @Test("The top row's meeting is hidden before the cap while unrecorded or being recorded, kept once recorded")
    func hiding() {
        let events = (10..<15).map { F.event("e\($0)", F.date($0), F.date($0, 30)) }
        func hide(_ isRecording: Bool, recordings: [AgendaRecording] = []) -> CalendarAgenda {
            CalendarAgenda(
                events: events, recordings: recordings, now: F.date(10, 5), calendar: F.calendar, limit: 3,
                hiding: ("e10", isRecording))
        }
        #expect(hide(false).upcoming.map(\.id) == ["e11", "e12", "e13"])
        #expect(hide(false).hidesEntry)
        let recorded = [F.agendaRecording(10, 0, title: "e10")]
        #expect(hide(true, recordings: recorded).upcoming.map(\.id) == ["e11", "e12", "e13"])
        #expect(hide(false, recordings: recorded).upcoming.map(\.id) == ["e10", "e11", "e12"])
        #expect(!hide(false, recordings: recorded).hidesEntry)
        #expect(!agenda(events, now: F.date(10, 5)).hidesEntry)
    }
}

@Suite("MeetingReminderPlanner")
struct MeetingReminderPlannerTests {
    typealias F = CalendarFixtures

    @Test("Reminders fire `lead` before events starting within the horizon, never in the past")
    func plan() {
        let events = [
            F.event("started", F.date(9), F.date(11)),
            F.event("imminent", F.date(10, 0), F.date(10, 30)),  // fire date 09:59 < now
            F.event("soon", F.date(10, 30), F.date(11)),
            F.event("tomorrow", F.date(9, day: 23), F.date(10, day: 23)),
            F.event("too far", F.date(11, day: 23), F.date(12, day: 23)),
        ]
        let reminders = MeetingReminderPlanner.plan(
            events: events, now: F.date(9, 59, day: 22).addingTimeInterval(30), lead: 60, horizon: 24 * 3600)
        #expect(reminders.map(\.eventID) == ["soon", "tomorrow"])
        #expect(reminders.first?.fireDate == F.date(10, 29))
    }
}

@Suite("MeetingAutoJoinPlanner")
struct MeetingAutoJoinPlannerTests {
    typealias F = CalendarFixtures
    let link = URL(string: "https://teams.microsoft.com/l/meetup-join/abc")!

    @Test("Next joinable event: has a link and hasn't started yet")
    func next() {
        let events = [
            F.event("in progress", F.date(9), F.date(11), meetingURL: link),
            F.event("later", F.date(11), F.date(12), meetingURL: link),
            F.event("no link", F.date(10, 30), F.date(11)),
            F.event("soon", F.date(10, 30), F.date(11), meetingURL: link),
        ]
        #expect(MeetingAutoJoinPlanner.next(in: events, now: F.date(10))?.id == "soon")
        #expect(MeetingAutoJoinPlanner.next(in: events, now: F.date(11)) == nil)
    }
}
