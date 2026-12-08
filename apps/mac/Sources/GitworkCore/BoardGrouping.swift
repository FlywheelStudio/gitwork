import Foundation

/// Tasks grouped by the kanban field's options, in the field's order, then "No status" (the
/// list's group headers and the board's columns).
public struct TaskGroup: Sendable, Equatable {
    /// The option id, or nil for tasks without a value.
    public var optionId: String?
    public var name: String
    public var color: String?
    public var tasks: [TaskView]
}

public enum BoardGrouping {
    public static func kanbanField(_ board: LinkedBoard) -> FieldView? {
        guard let id = board.mapping.kanbanFieldId else { return nil }
        return board.fields.first { $0.id == id && $0.dataType == "SINGLE_SELECT" }
    }

    public static func optionId(of task: TaskView, field: FieldView?) -> String? {
        guard let field, case .singleSelect(let id, _)? = task.fields[field.id] else { return nil }
        return id
    }

    /// `query` filters by title or short id, case-insensitive. Empty groups stay (board columns).
    public static func groups(_ board: LinkedBoard, query: String = "") -> [TaskGroup] {
        let field = kanbanField(board)
        let q = query.trimmingCharacters(in: .whitespaces)
        let tasks = q.isEmpty ? board.tasks : board.tasks.filter {
            $0.title.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil || $0.shortId.range(of: q, options: .caseInsensitive) != nil
        }
        guard let field, let options = field.options else {
            return [TaskGroup(optionId: nil, name: "Tasks", color: nil, tasks: tasks)]
        }
        var byOption: [String: [TaskView]] = [:]
        var none: [TaskView] = []
        let known = Set(options.map(\.id))
        for t in tasks {
            if let id = optionId(of: t, field: field), known.contains(id) { byOption[id, default: []].append(t) } else { none.append(t) }
        }
        var out = options.map { TaskGroup(optionId: $0.id, name: $0.name, color: $0.color, tasks: byOption[$0.id] ?? []) }
        if !none.isEmpty { out.append(TaskGroup(optionId: nil, name: "No \(field.name.lowercased())", color: nil, tasks: none)) }
        return out
    }

    /// The web's "Copy branch name": "12-fix-sign-in". Nil for drafts.
    public static func branchName(_ task: TaskView) -> String? {
        guard let number = task.number else { return nil }
        var slug = ""
        var dash = false
        for u in task.title.lowercased().unicodeScalars {
            if (u >= "a" && u <= "z") || (u >= "0" && u <= "9") {
                if dash && !slug.isEmpty { slug += "-" }
                dash = false
                slug.unicodeScalars.append(u)
            } else {
                dash = true
            }
        }
        return "\(number)-\(slug.prefix(40))"
    }

    /// "owner/repo#12", or the title for drafts (the web's "Copy ID").
    public static func reference(_ task: TaskView) -> String {
        guard let repo = task.repo, let number = task.number else { return task.title }
        return "\(repo.fullName)#\(number)"
    }
}

/// The board field each task command edits (command-layer.tsx `useRoleFields`).
public struct RoleFields: Sendable {
    public var status: FieldView?
    public var priority: FieldView?
    public var estimate: FieldView?
    public var due: FieldView?
    public var cycle: FieldView?

    public init(_ board: LinkedBoard) {
        func byId(_ id: String?) -> FieldView? { board.fields.first { $0.id == id } }
        func byName(_ type: String, _ names: [String]) -> FieldView? {
            board.fields.first { $0.dataType == type && names.contains($0.name.lowercased()) }
        }
        status = byId(board.mapping.kanbanFieldId)
        priority = byName("SINGLE_SELECT", ["priority"])
        estimate = byName("NUMBER", ["estimate", "points", "story points"])
        due = byId(board.mapping.targetFieldId)
        cycle = byId(board.mapping.iterationFieldId)
    }
}
