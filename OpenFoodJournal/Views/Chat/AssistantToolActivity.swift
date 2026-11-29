import SwiftUI

/// Read-only transcript projection. Keep provider replay and the underlying tool records intact.
struct AssistantActivityRow: Identifiable {
    let id: UUID
    let message: ChatMessage
    var calls: [Call] = []

    struct Call: Identifiable {
        let id: UUID
        var record: ChatToolRecord
    }

    private struct Invocation: Hashable {
        let turn: String?
        let name: String
        let call: String
    }

    static func project(_ messages: [ChatMessage]) -> [Self] {
        var rows: [Self] = []
        var activityIndex: Int?
        var currentRun: UUID?
        var indices: [Invocation: Int] = [:]
        for message in messages {
            guard message.role == .tool, let record = message.toolRecord else {
                rows.append(Self(id: message.id, message: message))
                if message.role == .user { activityIndex = nil }
                continue
            }
            let runID = record.runID ?? message.runID
            if activityIndex == nil || runID != currentRun {
                currentRun = runID
                activityIndex = rows.count
                indices.removeAll(keepingCapacity: true)
                rows.append(Self(id: message.id, message: message))
            }
            guard let activityIndex else { continue }
            let key = Invocation(turn: record.modelTurnID, name: record.name,
                                 call: record.callID.isEmpty ? message.id.uuidString : record.callID)
            if let existing = indices[key] {
                let previous = rows[activityIndex].calls[existing].record
                if previous.status.activityRank <= record.status.activityRank {
                    rows[activityIndex].calls[existing].record = record
                }
            } else {
                indices[key] = rows[activityIndex].calls.count
                rows[activityIndex].calls.append(Call(id: message.id, record: record))
            }
        }
        return rows
    }
}

private extension ChatToolRecord.Status {
    var activityRank: Int {
        switch self {
        case .queued: 0
        case .running: 1
        default: 2
        }
    }
}

struct AssistantToolActivity: View {
    let calls: [AssistantActivityRow.Call]
    let run: ChatAgentRun?
    @State private var expanded = false

    private var title: String {
        let count = calls.count == 1 ? "1 tool call" : "\(calls.count) tool calls"
        let issues = calls.filter {
            switch $0.record.status {
            case .failed, .denied, .cancelled, .interrupted: true
            default: false
            }
        }.count
        if issues > 0 { return "\(count) · \(issues) unfinished" }
        if run?.state == .running || run?.state == .awaitingApproval,
           let latest = calls.last(where: { $0.record.status == .running || $0.record.status == .queued }) {
            return description(latest.record)
        }
        if let run, let end = run.completedAt {
            let seconds = Int(end.timeIntervalSince(run.createdAt).rounded())
            if seconds > 0 { return "Worked for \(seconds)s" }
        }
        return count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Text(title)
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.medium))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("assistant.tool-activity")
            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(calls) { call in
                        Text(description(call.record))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func description(_ record: ChatToolRecord) -> String {
        let action = record.name.replacingOccurrences(of: "_", with: " ")
        switch record.status {
        case .queued: return "Queued · \(action)"
        case .running: return "Running · \(action)"
        case .failed: return "Failed · \(action)"
        case .denied: return "Denied · \(action)"
        case .cancelled: return "Cancelled · \(action)"
        case .interrupted: return "Interrupted · \(action)"
        case .completed:
            let count = Set(record.sourceArtifactIDs ?? []).count
            let summary = record.summary.isEmpty ? action.capitalized : record.summary
            return count == 0 ? summary : "\(summary) · \(count) \(count == 1 ? "source" : "sources")"
        }
    }
}
