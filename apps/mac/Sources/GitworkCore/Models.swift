import Foundation

// Mirrors of the /api/v1 JSON (packages/server/src/services/*). Decoding only: the app never
// invents these shapes, it renders what the server's permission and visibility checks let through.

public struct User: Codable, Sendable, Equatable {
    public var id: String
    public var email: String
    public var name: String?
}

public struct WorkspaceSummary: Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var name: String
    public var accountId: String
    public var accountName: String
    public var role: String
}

public struct Me: Codable, Sendable {
    public var user: User
    public var workspaces: [WorkspaceSummary]
}

public struct SelectOption: Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var name: String
    public var color: String?
}

public struct Iteration: Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var title: String
    public var startDate: String
    public var duration: Int
}

public struct FieldView: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var dataType: String
    public var options: [SelectOption]?
    public var iterations: [Iteration]?
}

public struct FieldMapping: Codable, Sendable, Equatable {
    public var kanbanFieldId: String?
    public var startFieldId: String?
    public var targetFieldId: String?
    public var iterationFieldId: String?
}

public enum FieldValue: Codable, Sendable, Equatable {
    case text(String)
    case number(Double)
    case date(String)
    case singleSelect(optionId: String, name: String)
    case iteration(iterationId: String, title: String)

    private enum Keys: String, CodingKey { case type, text, number, date, optionId, name, iterationId, title }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "text": self = .text(try c.decode(String.self, forKey: .text))
        case "number": self = .number(try c.decode(Double.self, forKey: .number))
        case "date": self = .date(try c.decode(String.self, forKey: .date))
        case "single_select": self = .singleSelect(optionId: try c.decode(String.self, forKey: .optionId), name: try c.decode(String.self, forKey: .name))
        case "iteration": self = .iteration(iterationId: try c.decode(String.self, forKey: .iterationId), title: try c.decode(String.self, forKey: .title))
        case let other: throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown field type \(other)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .text(let t): try c.encode("text", forKey: .type); try c.encode(t, forKey: .text)
        case .number(let n): try c.encode("number", forKey: .type); try c.encode(n, forKey: .number)
        case .date(let d): try c.encode("date", forKey: .type); try c.encode(d, forKey: .date)
        case let .singleSelect(id, name):
            try c.encode("single_select", forKey: .type); try c.encode(id, forKey: .optionId); try c.encode(name, forKey: .name)
        case let .iteration(id, title):
            try c.encode("iteration", forKey: .type); try c.encode(id, forKey: .iterationId); try c.encode(title, forKey: .title)
        }
    }

    public var display: String {
        switch self {
        case .text(let t): return t
        case .number(let n): return n.rounded() == n ? String(Int(n)) : String(n)
        case .date(let d): return d
        case .singleSelect(_, let name): return name
        case .iteration(_, let title): return title
        }
    }
}

public struct Label: Codable, Sendable, Equatable { public var name: String; public var color: String }
public struct Assignee: Codable, Sendable, Equatable { public var login: String; public var avatarUrl: String }
public struct RepoRef: Codable, Sendable, Equatable, Hashable { public var nodeId: String; public var fullName: String }

public struct TaskView: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: String
    public var title: String
    public var state: String?
    public var stateReason: String?
    public var number: Int?
    public var repo: RepoRef?
    public var url: String?
    public var labels: [Label]
    public var assignees: [Assignee]
    public var fields: [String: FieldValue]
    public var parentId: String?
    public var blockedBy: [String]
    public var updatedAt: String

    public var isClosed: Bool { state == "closed" }

    /// "app#12", or "Draft" for draft items.
    public var shortId: String {
        guard let repo, let number else { return "Draft" }
        return "\(repo.fullName.split(separator: "/").last ?? "")#\(number)"
    }
}

public struct TaskDetail: Codable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var body: String?
}

public struct LinkedBoard: Codable, Sendable, Equatable {
    public struct Board: Codable, Sendable, Equatable { public var title: String; public var url: String; public var available: Bool }
    public var board: Board
    public var repos: [RepoRef]
    public var fields: [FieldView]
    public var mapping: FieldMapping
    public var tasks: [TaskView]
    public var lastRepoNodeId: String?
}

/// `BoardView` in tasks.ts: `{ linked: false }` or a linked board.
public enum BoardView: Codable, Sendable, Equatable {
    case unlinked
    case linked(LinkedBoard)

    private enum Keys: String, CodingKey { case linked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        self = try c.decode(Bool.self, forKey: .linked) ? .linked(try LinkedBoard(from: decoder)) : .unlinked
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .unlinked:
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(false, forKey: .linked)
        case .linked(let b):
            try b.encode(to: encoder)
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(true, forKey: .linked)
        }
    }
}

public struct BoardSnapshot: Codable, Sendable, Equatable {
    public struct Viewer: Codable, Sendable, Equatable { public var githubLinked: Bool }
    public var role: String
    public var canWrite: Bool
    public var viewer: Viewer
    public var board: BoardView
}

// MARK: Docs

public struct DocFile: Codable, Sendable, Equatable {
    public struct Pending: Codable, Sendable, Equatable { public var number: Int; public var url: String }
    public var path: String
    public var size: Int
    public var kind: String
    public var pending: Pending?
}

public struct DocRepo: Codable, Sendable, Equatable {
    public var repoNodeId: String
    public var fullName: String
    public var root: String
    public var branch: String
    public var status: String
    public var truncated: Bool
    public var files: [DocFile]
}

public struct DocsList: Codable, Sendable, Equatable {
    public var linked: Bool
    public var repos: [DocRepo]
}

public struct DocEditor: Codable, Sendable, Equatable { public var userId: String; public var name: String }

public struct Doc: Codable, Sendable, Equatable {
    public struct Pending: Codable, Sendable, Equatable { public var number: Int; public var url: String; public var branch: String }
    public var repoNodeId: String
    public var fullName: String
    public var path: String
    public var name: String
    public var root: String
    public var branch: String
    public var sha: String
    public var text: String?
    public var size: Int
    public var editable: Bool
    public var canDelete: Bool
    public var pending: Pending?
    public var editors: [DocEditor]
}

/// `WriteResult` in docs.ts.
public struct DocWriteResult: Codable, Sendable, Equatable {
    public struct PR: Codable, Sendable, Equatable { public var number: Int; public var url: String; public var branch: String }
    public var status: String
    public var sha: String?
    public var commitSha: String?
    public var pr: PR?
}

/// The `doc_conflict` error's data: the file as it is on GitHub now.
public struct DocConflict: Codable, Sendable, Equatable {
    public struct Current: Codable, Sendable, Equatable { public var sha: String; public var text: String? }
    public var current: Current
}
