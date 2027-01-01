import Foundation
import GolfCore

/// How the owner arranged the app. Shared by every car.
struct Preferences: Codable, Equatable {
    /// Sections of the home page, in the order chosen.
    var order = [String]()
    var hidden = Set<String>()
    var start = Start.home
    /// The camera follows the line under the pointer.
    var glance = true
    /// Controls of the 3D car on the home page.
    var controls = true
    /// The command line may use the app.
    var agents = true
    /// A scan starts as soon as the cable is plugged in.
    var scan = false

    enum Start: String, Codable, CaseIterable {
        case home, state, scan, worklist
        var title: String {
            switch self {
            case .home: "Accueil"
            case .state: "État de la voiture"
            case .scan: "Scan"
            case .worklist: "Suivi des réparations"
            }
        }
        var path: [Place] {
            switch self {
            case .home: []
            case .state: [.repairs, .state]
            case .scan: [.diagnostic, .scan]
            case .worklist: [.repairs, .worklist]
            }
        }
    }

    init() {}
    /// Written by any version, older or newer.
    init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        order = (try? box.decode([String].self, forKey: .order)) ?? []
        hidden = (try? box.decode(Set<String>.self, forKey: .hidden)) ?? []
        start = (try? box.decode(Start.self, forKey: .start)) ?? .home
        glance = (try? box.decode(Bool.self, forKey: .glance)) ?? true
        controls = (try? box.decode(Bool.self, forKey: .controls)) ?? true
        agents = (try? box.decode(Bool.self, forKey: .agents)) ?? true
        scan = (try? box.decode(Bool.self, forKey: .scan)) ?? false
    }

    /// Every section, hidden ones included. One added by an update takes its usual place at the end.
    var sections: [MenuItem] {
        let known = order.compactMap { key in Place.main.first { $0.key == key } }
        return known + Place.main.filter { item in !known.contains { $0.key == item.key } }
    }
    var home: [MenuItem] {
        let shown = sections.filter { !hidden.contains($0.key) }
        return shown.isEmpty ? Place.main : shown
    }
}

extension MenuItem { var key: String { "\(place)" } }
