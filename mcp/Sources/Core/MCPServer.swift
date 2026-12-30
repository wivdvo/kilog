import Foundation

/// The Model Context Protocol over single lines of JSON, as far as a server with
/// only tools needs it.
struct MCPServer {
    let tools: PlanTools
    private static let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    /// The answer to one line, or nil for a notification.
    func answer(to line: String) -> String? {
        guard let request = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
            return text(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Not a JSON object."]])
        }
        guard let id = request["id"], let method = request["method"] as? String else { return nil }
        let parameters = request["params"] as? [String: Any] ?? [:]

        let result: [String: Any]
        switch method {
        case "initialize":
            let asked = parameters["protocolVersion"] as? String ?? ""
            result = ["protocolVersion": Self.versions.contains(asked) ? asked : Self.versions[0],
                      "capabilities": ["tools": [String: Any]()],
                      "serverInfo": ["name": "kilog", "version": "1.0"],
                      "instructions": PlanTools.instructions]
        case "ping":
            result = [:]
        case "tools/list":
            result = ["tools": PlanTools.definitions]
        case "tools/call":
            result = call(parameters)
        default:
            return text(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Unknown method \(method)."]])
        }
        return text(["jsonrpc": "2.0", "id": id, "result": result])
    }

    /// Failures are results too, so that the agent reads them and can correct the call.
    private func call(_ parameters: [String: Any]) -> [String: Any] {
        func result(_ text: String, isError: Bool) -> [String: Any] {
            ["content": [["type": "text", "text": text]], "isError": isError]
        }
        do {
            let name = parameters["name"] as? String ?? ""
            return result(try tools.call(name, parameters["arguments"] as? [String: Any] ?? [:]), isError: false)
        } catch {
            return result((error as? ToolError)?.message ?? error.localizedDescription, isError: true)
        }
    }

    private func text(_ object: [String: Any]) -> String? { try? JSONText.string(object) }
}
