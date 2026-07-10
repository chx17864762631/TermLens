import Foundation

actor ExplanationCache {
    static let shared = ExplanationCache()

    private var values: [String: Explanation] = [:]
    private var order: [String] = []
    private let capacity = 128

    func value(for key: String) -> Explanation? {
        values[key]
    }

    func insert(_ explanation: Explanation, for key: String) {
        values[key] = explanation
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > capacity {
            let removed = order.removeFirst()
            values.removeValue(forKey: removed)
        }
    }
}
