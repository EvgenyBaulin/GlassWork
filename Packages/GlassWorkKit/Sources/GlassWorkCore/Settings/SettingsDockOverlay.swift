import Foundation

/// Keeps unknown Dock fields attached to their items when migration merges paths or inserts Finder.
enum SettingsDockOverlay {
    static func overlay(_ new: [String: Any], on old: [String: Any]) -> [String: Any] {
        var result = SettingsFile.removingCleared(from: old, keeping: new)
        for (key, value) in new {
            // These are model-owned path keys. Retaining an old spelling would count its launches again.
            if key == "launchCounts" {
                result[key] = value
            } else if SettingsFile.entryMaps.contains(key), let inner = value as? [String: Any],
                      let existing = old[key] as? [String: Any]
            {
                result[key] = SettingsFile.overlayEntries(inner, on: existing)
            } else if let inner = value as? [String: Any], let existing = old[key] as? [String: Any] {
                result[key] = overlay(inner, on: existing)
            } else if ["items", "apps", "folders", "presets", "schedule"].contains(key),
                      let rows = value as? [[String: Any]], let existing = old[key] as? [[String: Any]]
            {
                result[key] = merge(rows, with: existing, preservingUnreadableItems: key == "items")
            } else {
                result[key] = value
            }
        }
        return result
    }

    private static func merge(
        _ rows: [[String: Any]],
        with existing: [[String: Any]],
        preservingUnreadableItems: Bool
    ) -> [[String: Any]] {
        let merged = rows.map { row in
            existing.filter { matches(row, $0) }.reduce(row) { merged, previous in
                overlay(merged, on: previous)
            }
        }
        guard preservingUnreadableItems else { return merged }
        // Lossy decoding hides future item kinds; saving this version must not delete their settings.
        let unreadable = existing.filter { row in
            guard let data = try? JSONSerialization.data(withJSONObject: row) else { return false }
            return (try? JSONDecoder().decode(DockItem.self, from: data)) == nil
        }
        return merged + unreadable
    }

    private static func matches(_ new: [String: Any], _ old: [String: Any]) -> Bool {
        if let newID = identity(new), newID == identity(old) { return true }
        // Folders from older settings may lack an id; their decoder supplies a new one.
        if old["id"] == nil, new["apps"] != nil, let name = new["name"] as? String {
            return name == old["name"] as? String
        }
        if let lhs = (new["folder"] as? [String: Any])?["_0"] as? [String: Any],
           let rhs = (old["folder"] as? [String: Any])?["_0"] as? [String: Any]
        {
            return matches(lhs, rhs)
        }
        return false
    }

    private static func identity(_ object: [String: Any]) -> String? {
        if let path = object["path"] as? String { return "path-" + DockApp.normalizedPath(path) }
        if let id = object["id"] as? String { return "id-" + (UUID(uuidString: id)?.uuidString ?? id) }
        if let widget = object["widget"] as? [String: Any], let module = widget["_0"] as? String {
            return "widget-" + module
        }
        for kind in ["app", "folder", "stack"] {
            if let wrapper = object[kind] as? [String: Any], let value = wrapper["_0"] as? [String: Any],
               let identity = identity(value)
            {
                return kind + "-" + identity
            }
        }
        return nil
    }
}
