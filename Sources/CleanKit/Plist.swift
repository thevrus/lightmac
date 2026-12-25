import Foundation

public enum Plist {
    public static func dictionary(_ data: Data) -> [String: Any]? {
        (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    public static func dictionary(at path: String) -> [String: Any]? {
        FileManager.default.contents(atPath: path).flatMap(dictionary(_:))
    }
}
