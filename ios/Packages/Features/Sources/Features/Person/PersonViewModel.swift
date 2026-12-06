import Foundation
import Observation
import Domain

/// Everything between you and one person, oldest first like a chat,
/// grouped by day.
@MainActor
@Observable
final class PersonViewModel {
    struct DaySection: Identifiable, Equatable {
        let id: Date
        let title: String
        let items: [PersonActivity]
    }

    let person: Person
    let services: RequestServices
    private(set) var activity: [PersonActivity] = []
    private(set) var isFirstLoad = true
    private(set) var errorMessage: String?

    private let getActivity: GetPersonActivityUseCase
    private let now: () -> Date
    private let calendar: Calendar

    init(
        person: Person,
        getActivity: GetPersonActivityUseCase,
        services: RequestServices,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.person = person
        self.getActivity = getActivity
        self.services = services
        self.now = now
        self.calendar = calendar
    }

    var sections: [DaySection] {
        var sections: [DaySection] = []
        let today = now()
        for item in activity {
            let day = calendar.startOfDay(for: item.date)
            if let last = sections.last, last.id == day {
                sections[sections.count - 1] = DaySection(id: day, title: last.title, items: last.items + [item])
            } else {
                sections.append(DaySection(id: day, title: KoshDateText.day(day, now: today, calendar: calendar), items: [item]))
            }
        }
        return sections
    }

    /// Net money between you: positive means they've paid you more than you've paid them.
    var netPaise: Int64 {
        activity.reduce(0) { total, item in
            guard case .transaction(let transaction) = item else { return total }
            return total + transaction.signedPaise
        }
    }

    func time(of date: Date) -> String {
        KoshDateText.time(date, calendar: calendar)
    }

    func load() async {
        do {
            activity = try await getActivity.execute(personID: person.id)
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = "We couldn't load your history with \(person.name). Try again."
        }
        isFirstLoad = false
    }

    func decline(_ request: PaymentRequest) async {
        do {
            _ = try await services.declineRequest.execute(request)
            errorMessage = nil
        } catch TransferError.rejected(let message) {
            errorMessage = message
        } catch {
            errorMessage = "We couldn't decline the request. Try again."
        }
        await load()
    }
}
