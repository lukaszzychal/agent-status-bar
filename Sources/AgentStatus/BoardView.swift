import SwiftUI
import AgentStatusCore

/// Kanban board: one card per session, subagents nested inside their parent's card.
/// Finished sessions idle for longer than `dormantAfterHours` move to the narrow "Uśpione" column.
struct BoardView: View {
    @ObservedObject var store: StatusStore

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(BoardLane.allCases, id: \.self) { lane in
                BoardColumn(lane: lane, title: title(lane), sessions: store.sessions(in: lane))
                    .frame(maxWidth: lane == .dormant ? 260 : .infinity)
            }
        }
        .padding(14)
        .frame(minWidth: 1000, minHeight: 420)
        .toolbar {
            ToolbarItem {
                Text(store.lastRefresh.map { "Odświeżono o \($0.formatted(date: .omitted, time: .standard))" } ?? "")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func title(_ lane: BoardLane) -> String {
        switch lane {
        case .done: return "Zrobione (\(Int(store.dormantAfter / 3600)) h)"
        default: return lane.label
        }
    }
}

extension BoardLane {
    var label: String {
        switch self {
        case .running: return "W trakcie"
        case .needsInput: return "Czeka na Ciebie"
        case .done: return "Zrobione"
        case .error: return "Błąd"
        case .dormant: return "Uśpione"
        }
    }

    var color: Color {
        switch self {
        case .running: return SessionStatus.running.color
        case .needsInput: return SessionStatus.needsInput.color
        case .done: return SessionStatus.done.color
        case .error: return SessionStatus.error.color
        case .dormant: return .gray
        }
    }
}

struct BoardColumn: View {
    let lane: BoardLane
    let title: String
    let sessions: [AgentSession]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(lane.color).frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(.black.opacity(0.2), lineWidth: 1))
                Text(title).font(.headline).lineLimit(1)
                Text("\(sessions.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: lane == .dormant ? 4 : 8) {
                    ForEach(sessions) { session in
                        if lane == .dormant { DormantCard(session: session) } else { BoardCard(session: session) }
                    }
                    if sessions.isEmpty {
                        Text("Pusto").font(.caption).foregroundStyle(.tertiary).padding(.top, 4)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(10)
        .background(lane.color.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// One line per sleeping session: enough to find it again; resuming moves it back to "W trakcie".
struct DormantCard: View {
    let session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(session.name).font(.caption.weight(.semibold)).lineLimit(1)
            Text([session.project, relative(session.updatedAt)].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 5).padding(.horizontal, 8)
        .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .help(session.summary.isEmpty ? session.name : session.summary)
        .contextMenu { SessionContextMenu(session: session) }
    }
}

struct BoardCard: View {
    let session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(session.name).font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            SessionMeta(session: session)
            if !session.summary.isEmpty {
                Text(session.summary).font(.caption).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if !session.subagents.isEmpty {
                SubagentList(subagents: session.subagents).padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8).fill(session.status.color).frame(width: 3)
        }
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
        .contextMenu { SessionContextMenu(session: session) }
    }
}
