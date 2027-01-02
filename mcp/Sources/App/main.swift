import Foundation

/// kilog's iCloud store. Reaching it takes the entitlement in kilogMCP.entitlements.
final class ICloudStore: KeyValueStore {
    private let store = NSUbiquitousKeyValueStore.default

    var contents: [String: Any] { store.dictionaryRepresentation }
    func set(_ value: [String: Any], forKey key: String) { store.set(value, forKey: key) }
    func synchronize() { store.synchronize() }
}

let store = ICloudStore()
// Asks for the data before the first call needs it.
store.synchronize()
let server = MCPServer(tools: PlanTools(store: PlanStore(store: store)))

// Requests are read on a thread of their own, so that the main one is free for
// changes from iCloud. They are answered on the main one, one after the other.
Thread.detachNewThread {
    while let line = readLine() {
        guard !line.isEmpty else { continue }
        DispatchQueue.main.sync {
            guard let answer = server.answer(to: line) else { return }
            FileHandle.standardOutput.write(Data((answer + "\n").utf8))
        }
    }
    DispatchQueue.main.async {
        // The system sends saved changes on, also after the server has ended.
        store.synchronize()
        exit(0)
    }
}
RunLoop.main.run()
