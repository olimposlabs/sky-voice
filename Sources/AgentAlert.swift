import CryptoKit
import Foundation

struct AgentAlert: Codable, Sendable {
    enum Agent: String, Codable, Sendable {
        case claude, codex

        var displayName: String { self == .claude ? "Claude Code" : "Codex" }
    }

    enum Kind: String, Codable, Sendable { case finished, attention }

    struct Key: Hashable {
        let agent: Agent
        let kind: Kind
        let session: Data
        let occurrence: Data?
    }

    let agent: Agent
    let kind: Kind
    let project: String?
    private let session: Data
    private let occurrence: Data?

    var key: Key { Key(agent: agent, kind: kind, session: session, occurrence: occurrence) }
    var isValid: Bool {
        session.count == SHA256.Digest.byteCount
            && (occurrence?.count ?? SHA256.Digest.byteCount) == SHA256.Digest.byteCount
            && Self.validProject(project)
    }

    var announcement: String {
        let action = kind == .attention ? "pediu sua atenção" : "concluiu uma resposta"
        let location = project.map { " em \($0)" } ?? ""
        return "\(agent.displayName) \(action)\(location)."
    }

    init?(hookJSON: String, agent: Agent, project: String?) {
        guard Self.validProject(project),
              let hook = try? JSONDecoder().decode(Hook.self, from: Data(hookJSON.utf8)),
              let session = Self.digest(hook.session) else { return nil }
        switch hook.event {
        case "Stop":
            kind = .finished
            occurrence = Self.digest(hook.turn)
        case "PermissionRequest":
            kind = .attention
            occurrence = Self.digest(hook.toolUse)
        case "Notification" where agent == .claude:
            guard let type = hook.notification,
                  ["elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"].contains(type) else { return nil }
            kind = .attention
            occurrence = nil
        default: return nil
        }
        self.agent = agent
        self.project = project
        self.session = session
    }

    static func validProject(_ project: String?) -> Bool {
        guard let project else { return true }
        guard (1...100).contains(project.utf8.count), project.count <= 40,
              project.trimmingCharacters(in: .whitespaces) == project,
              SpeechText.problem(in: project) == nil else { return false }
        return project.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber: return true
            default: return " -_.".unicodeScalars.contains(scalar)
            }
        }
    }

    private static func digest(_ value: String?) -> Data? {
        guard let value, (1...256).contains(value.utf8.count),
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return Data(SHA256.hash(data: Data(value.utf8)))
    }

    // Só estes campos saem do parser. Transcrições, prompts, caminhos e argumentos de ferramentas ficam fora do evento.
    private struct Hook: Decodable {
        let event: String
        let session: String
        let notification: String?
        let turn: String?
        let toolUse: String?

        enum CodingKeys: String, CodingKey {
            case event = "hook_event_name"
            case session = "session_id"
            case notification = "notification_type"
            case turn = "turn_id"
            case toolUse = "tool_use_id"
        }
    }
}
