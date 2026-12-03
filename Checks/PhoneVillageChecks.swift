import Foundation

@main struct PhoneVillageChecks {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let catalog = try VillageCatalog.decode(data)
        assert(catalog.apps.contains { $0.id == "telehero" })
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        func rejected(_ transform: (inout [String: Any]) -> Void) throws {
            var modified = json
            transform(&modified)
            let badData = try JSONSerialization.data(withJSONObject: modified)
            do { _ = try VillageCatalog.decode(badData); fatalError("Invalid catalog accepted") }
            catch { }
        }
        try rejected { $0["schemaVersion"] = 2 }
        try rejected { $0["apps"] = [] }
        try rejected { value in var apps = value["apps"] as! [[String: Any]]; apps.append(apps[0]); value["apps"] = apps }
        try rejected { value in var apps = value["apps"] as! [[String: Any]]; apps[0]["website"] = "javascript:alert(1)"; value["apps"] = apps }
        try rejected { value in var apps = value["apps"] as! [[String: Any]]; apps[0]["appStoreUrl"] = "https://example.com/fake-store"; value["apps"] = apps }
        do { _ = try VillageCatalog.decode(Data(repeating: 32, count: 1_000_001)); fatalError("Oversize accepted") } catch { }
        print("Phone Village catalog checks passed (valid fallback, schema, duplicate IDs, unsafe links, oversized data).")
    }
}
