import AppIntents
import Foundation
import Observation

enum RemoteDestination: String, AppEnum {
    case remote
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "מסך" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [.remote: "שלט"]
    }
}

@MainActor @Observable final class RemoteRequests {
    static let shared = RemoteRequests()
    var pending: UUID?
}

struct OpenRemote: OpenIntent {
    static var title: LocalizedStringResource { "פתיחת השלט" }
    @Parameter(title: "מסך") var target: RemoteDestination
    init() {}
    init(destination: RemoteDestination) { target = destination }

    @MainActor
    func perform() async throws -> some IntentResult {
        RemoteRequests.shared.pending = UUID()
        return .result()
    }
}
