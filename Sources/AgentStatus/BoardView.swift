import SwiftUI
import AgentStatusCore

/// Kanban board: one card per session, subagents nested inside their parent's card.
struct BoardView: View {
    @ObservedObject var store: StatusStore

    private let columns: [SessionStatus] = [.running, .needsInput, .done, .error]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(columns, id: \.self) { status in
                BoardColumn(status: status, sessions: store.sessions.filter { $0.status == status })
            }
        }
        .padding(14)
        .frame(minWidth: 860, minHeight: 420)
        .toolbar {
            ToolbarItem {
                Text(store.lastRefresh.map { "Odświeżono \(relative($0))" } ?? "")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct BoardColumn: View {
    let status: SessionStatus
    let sessions: [AgentSession]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                StatusDot(status: status)
                Text(status.label).font(.headline)
                Text("\(sessions.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(sessions) { BoardCard(session: $0) }
                    if sessions.isEmpty {
                        Text("Pusto").font(.caption).foregroundStyle(.tertiary).padding(.top, 4)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(10)
        .background(status.color.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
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
