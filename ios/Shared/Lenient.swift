import Foundation

/// A coding key that accepts any string. WLED's JSON changes a little between
/// firmware versions, so every model decodes field-by-field and simply skips
/// anything it does not understand instead of failing the whole response.
struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init(_ string: String) {
        self.stringValue = string
        self.intValue = nil
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

extension KeyedDecodingContainer where Key == AnyKey {
    func int(_ key: String) -> Int? {
        let k = AnyKey(key)
        if let v = try? decodeIfPresent(Int.self, forKey: k) { return v }
        if let v = try? decodeIfPresent(Double.self, forKey: k) { return Int(v) }
        if let v = try? decodeIfPresent(Bool.self, forKey: k) { return v ? 1 : 0 }
        if let v = try? decodeIfPresent(String.self, forKey: k) { return Int(v) }
        return nil
    }

    func double(_ key: String) -> Double? {
        let k = AnyKey(key)
        if let v = try? decodeIfPresent(Double.self, forKey: k) { return v }
        if let v = try? decodeIfPresent(Int.self, forKey: k) { return Double(v) }
        return nil
    }

    func bool(_ key: String) -> Bool? {
        let k = AnyKey(key)
        if let v = try? decodeIfPresent(Bool.self, forKey: k) { return v }
        if let v = try? decodeIfPresent(Int.self, forKey: k) { return v != 0 }
        if let v = try? decodeIfPresent(String.self, forKey: k) {
            return ["true", "1", "yes", "on"].contains(v.lowercased())
        }
        return nil
    }

    func string(_ key: String) -> String? {
        let k = AnyKey(key)
        if let v = try? decodeIfPresent(String.self, forKey: k) { return v }
        if let v = try? decodeIfPresent(Int.self, forKey: k) { return String(v) }
        if let v = try? decodeIfPresent(Double.self, forKey: k) { return String(v) }
        return nil
    }

    func ints(_ key: String) -> [Int]? {
        let k = AnyKey(key)
        if let v = try? decodeIfPresent([Int].self, forKey: k) { return v }
        if let v = try? decodeIfPresent([Double].self, forKey: k) { return v.map { Int($0) } }
        if let v = int(key) { return [v] }
        return nil
    }

    func object<T: Decodable>(_ key: String, as type: T.Type = T.self) -> T? {
        try? decodeIfPresent(T.self, forKey: AnyKey(key))
    }
}

/// Helpers for working with the loosely-typed `[String: Any]` dictionaries
/// that we send to WLED as JSON.
enum JSON {
    static func data(_ object: Any) -> Data? {
        guard JSONSerialization.isValidJSONObject(object) else { return nil }
        return try? JSONSerialization.data(withJSONObject: object, options: [])
    }

    static func object(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    static func dict(_ data: Data) -> [String: Any]? {
        object(data) as? [String: Any]
    }

    static func string(_ object: Any) -> String? {
        guard let d = data(object) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func int(_ any: Any?) -> Int? {
        switch any {
        case let v as Int: return v
        case let v as Double: return Int(v)
        case let v as NSNumber: return v.intValue
        case let v as String: return Int(v)
        case let v as Bool: return v ? 1 : 0
        default: return nil
        }
    }

    static func bool(_ any: Any?) -> Bool? {
        switch any {
        case let v as Bool: return v
        case let v as NSNumber: return v.intValue != 0
        case let v as Int: return v != 0
        case let v as String: return ["true", "1", "yes", "on"].contains(v.lowercased())
        default: return nil
        }
    }
}
