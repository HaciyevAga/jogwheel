import Foundation

/// Asks another app things, and tells it what to do, with plain Apple events. Never launches the app.
/// Not AppleScript: off the main thread it can hang for good, and on it the whole player would wait.
nonisolated final class AppEvents: Sendable {
    enum Failure: Error { case denied, failed }
    typealias Item = NSAppleEventDescriptor

    private let bundleID: String
    /// One at a time and in order. The first call can wait on a permission prompt.
    private let queue = DispatchQueue(label: "jogwheel.app-events")

    init(bundleID: String) { self.bundleID = bundleID }

    func run<T: Sendable>(_ work: @escaping @Sendable (AppEvents) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in queue.async { done.resume(with: Result { try work(self) }) } }
    }

    /// `event` is the eight-letter code from the app's scripting dictionary, which `sdef` prints. So are the other codes here.
    @discardableResult func send(_ event: String, _ parameters: [String: Item] = [:], seconds: Double = 3) throws -> Item {
        let message = Item(eventClass: Self.code(event.prefix(4)), eventID: Self.code(event.suffix(4)), targetDescriptor: Item(bundleIdentifier: bundleID),
                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        for (key, value) in parameters { message.setParam(value, forKeyword: Self.code(key)) }
        var problem = 0, reply = Item.null()
        do {
            reply = try message.sendEvent(options: [.waitForReply, .neverInteract], timeout: seconds)
            problem = Int(reply.paramDescriptor(forKeyword: Self.code("errn"))?.int32Value ?? 0)
        } catch { problem = (error as NSError).code }
        guard problem == 0 else { throw problem == errAEEventNotPermitted ? Failure.denied : Failure.failed }
        return reply.paramDescriptor(forKeyword: Self.code("----")) ?? .null()
    }

    func get(_ object: Item, seconds: Double = 3) throws -> Item { try send("coregetd", ["----": object], seconds: seconds) }
    func set(_ object: Item, to value: Item) throws { try send("coresetd", ["----": object, "data": value]) }
    func text(_ object: Item) throws -> String { Self.text(try get(object)) }
    func texts(_ object: Item) throws -> [String] { Self.list(try get(object, seconds: 10)).map(Self.text) }

    // MARK: Values

    static func code(_ letters: some StringProtocol) -> OSType { letters.utf8.reduce(0) { $0 << 8 | OSType($1) } }
    static func list(_ item: Item) -> [Item] {
        guard item.descriptorType == code("list") else { return [item] }
        return item.numberOfItems == 0 ? [] : (1...item.numberOfItems).compactMap { item.atIndex($0) }
    }
    private static func text(_ item: Item) -> String { String((item.stringValue ?? "").prefix(300)) }

    // MARK: Things inside the app. Without a container, that is the app itself.

    static func property(_ name: String, of container: Item = .null()) -> Item { object("prop", "prop", Item(typeCode: code(name)), container) }
    static func item(_ kind: String, _ number: Int, of container: Item = .null()) -> Item { object(kind, "indx", Item(int32: Int32(number)), container) }
    static func every(_ kind: String, of container: Item = .null()) -> Item {
        object(kind, "indx", withUnsafeBytes(of: code("all ")) { Item(descriptorType: code("abso"), data: Data($0))! }, container)
    }
    static func items(_ kind: String, _ numbers: ClosedRange<Int>, of container: Item) -> Item {
        let here = Item(descriptorType: code("ccnt"), data: nil)!
        let range = record("rang", ["star": item(kind, numbers.lowerBound, of: here), "stop": item(kind, numbers.upperBound, of: here)])
        return object(kind, "rang", range, container)
    }
    /// The first one whose `property` is exactly `value`.
    static func first(_ kind: String, where property: String, is value: String, of container: Item = .null()) -> Item {
        let each = Item(descriptorType: code("exmn"), data: nil)!
        let test = record("cmpd", ["relo": Item(enumCode: code("=   ")), "obj1": self.property(property, of: each), "obj2": Item(string: value)])
        return item(kind, 1, of: object(kind, "test", test, container))
    }

    private static func object(_ kind: String, _ form: String, _ which: Item, _ container: Item) -> Item {
        record("obj ", ["want": Item(typeCode: code(kind)), "form": Item(enumCode: code(form)), "seld": which, "from": container])
    }
    private static func record(_ type: String, _ fields: [String: Item]) -> Item {
        let record = Item.record()
        for (key, value) in fields { record.setDescriptor(value, forKeyword: code(key)) }
        return record.coerce(toDescriptorType: code(type))!
    }
}
