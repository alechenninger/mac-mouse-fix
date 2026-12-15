import Foundation

/// Older builds assume that every entry in Remaps has a known effect, and
/// reset all preferences on a version downgrade. Keep the extra rows in an
/// optional section on disk. Both targets use the normal remap table in memory.
@objc(MFRadialMenuConfig) final class RadialMenuConfig: NSObject {
    private static let key = "RadialMenus"

    @objc(configForStorage:)
    static func forStorage(_ config: NSDictionary) -> NSDictionary {
        guard let rows = config[kMFConfigKeyRemaps] as? NSArray else { return config }
        var menus: [[String: Any]] = []
        let ordinary = NSMutableArray()
        for (index, row) in rows.enumerated() {
            if let effect = (row as? NSDictionary)?[kMFRemapsKeyEffect] as? NSDictionary,
               effect[kMFActionDictKeyType] as? String == kMFActionDictTypeRadialMenu {
                menus.append(["index": index, "remap": row])
            } else {
                ordinary.add(row)
            }
        }
        guard !menus.isEmpty else { return config }
        let stored = config.mutableCopy() as! NSMutableDictionary
        stored[kMFConfigKeyRemaps] = ordinary
        stored[key] = menus
        return stored
    }

    @objc(restoreMappingsIn:)
    static func restoreMappings(in config: NSMutableDictionary) {
        guard let menus = config[key] as? NSArray,
              let rows = (config[kMFConfigKeyRemaps] as? NSArray)?.mutableCopy() as? NSMutableArray else { return }
        config.removeObject(forKey: key)
        for case let menu as NSDictionary in menus {
            guard let row = menu["remap"] as? NSDictionary,
                  let trigger = row[kMFRemapsKeyTrigger] as? NSDictionary,
                  trigger[kMFButtonTriggerKeyDuration] as? String == kMFButtonTriggerDurationHold,
                  let button = trigger[kMFButtonTriggerKeyButtonNumber] as? Int, (3...Int(kMFMaxButtonNumber)).contains(button),
                  let level = trigger[kMFButtonTriggerKeyClickLevel] as? Int, (1...3).contains(level),
                  let modifiers = row[kMFRemapsKeyModificationPrecondition] as? NSDictionary,
                  let effect = row[kMFRemapsKeyEffect] as? NSDictionary,
                  effect[kMFActionDictKeyType] as? String == kMFActionDictTypeRadialMenu else { continue }
            // A newer choice made in an older build wins for the same trigger.
            let duplicate = rows.contains { candidate in
                guard let other = candidate as? NSDictionary else { return false }
                return other[kMFRemapsKeyTrigger] as? NSDictionary == trigger
                    && other[kMFRemapsKeyModificationPrecondition] as? NSDictionary == modifiers
            }
            if duplicate { continue }
            let index = menu["index"] as? Int ?? rows.count
            rows.insert(row.mutableCopy(), at: min(max(0, index), rows.count))
        }
        config[kMFConfigKeyRemaps] = rows
    }
}
