import Foundation
import WidgetKit

// Only the display name and local card reference belong in the shared group.
struct WidgetSlot: Identifiable {
    static let all = (1...3).map { WidgetSlot(id: $0) }
    let id: Int
    var kind: String { "com.feiyehua.uidemulator.slot.\(id)" }
    var title: String { "Card \(id)" }
    private var store: UserDefaults? { UserDefaults(suiteName: "group.com.feiyehua.uidemulator") }
    private var value: [String: String]? { store?.dictionary(forKey: kind) as? [String: String] }
    var cardID: UUID? { value?["id"].flatMap(UUID.init(uuidString:)) }
    var name: String? { value?["name"] }

    func assign(_ cardID: UUID?, name: String?) {
        if let cardID, let name {
            store?.set(["id": cardID.uuidString, "name": name], forKey: kind)
        } else {
            store?.removeObject(forKey: kind)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }
}
