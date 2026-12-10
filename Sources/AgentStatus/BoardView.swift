import SwiftUI
import AgentStatusCore

/// Kanban board: one card per session, subagents nested inside their parent's card.
/// Finished sessions idle for longer than `dormantAfterHours` move to the narrow "dormant" column.
/// The author can also drag a card there (or pick "Put to sleep") and drag it back out.
struct BoardView: View {
    @ObservedObject var store: StatusStore
    var openHelp: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PausedAccountsNote(store: store)
            columns
        }
        .padding(14)
        .frame(minWidth: 1000, minHeight: 420)
        .toolbar { toolbar }
    }

    private var columns: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(BoardLane.allCases, id: \.self) { lane in
                BoardColumn(lane: lane, title: title(lane), store: store)
                    .frame(maxWidth: lane == .dormant ? 260 : .infinity)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem {
            Text(store.lastRefresh.map { tr("Odświeżono o ", "Updated at ") + $0.formatted(date: .omitted, time: .standard) } ?? "")
                .font(.caption).foregroundStyle(.secondary)
        }
        ToolbarItem {
            Button(action: openHelp) { Image(systemName: "questionmark.circle") }
                .help(tr("Pomoc: co znaczą kolumny i jak przenosić karty", "Help: what the columns mean and how to move cards"))
        }
    }

    private func title(_ lane: BoardLane) -> String {
        switch lane {
        case .done: return "\(lane.title) (\(Int(store.dormantAfter / 3600)) h)"
        default: return lane.title
        }
    }
}

extension BoardLane {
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
    @ObservedObject var store: StatusStore
    @State private var isTargeted = false

    private var sessions: [AgentSession] { store.sessions(in: lane) }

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
                        Group {
                            if lane == .dormant {
                                DormantCard(session: session, laneAction: store.laneAction(for: session))
                            } else {
                                BoardCard(session: session, laneAction: store.laneAction(for: session))
                            }
                        }
                        .draggable(session.id)
                    }
                    if sessions.isEmpty {
                        Text(lane == .dormant ? tr("Przeciągnij tu kartę, by ją uśpić", "Drag a card here to put it to sleep")
                                              : tr("Pusto", "Empty"))
                            .font(.caption).foregroundStyle(.tertiary).padding(.top, 4)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(10)
        .background(lane.color.opacity(isTargeted ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 10))
        // Moves the board does not allow (see BoardLane.canMove) are refused and the card goes back.
        .dropDestination(for: String.self) { ids, _ in
            ids.reduce(false) { moved, id in store.moveSession(id: id, to: lane) || moved }
        } isTargeted: { isTargeted = $0 }
    }
}

/// One line per sleeping session: enough to find it again; resuming moves it back to "in progress".
struct DormantCard: View {
    let session: AgentSession
    var laneAction: LaneAction?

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
        .help(session.displaySummary.isEmpty ? session.name : session.displaySummary)
        .contextMenu { SessionContextMenu(session: session, laneAction: laneAction) }
    }
}

struct BoardCard: View {
    let session: AgentSession
    var laneAction: LaneAction?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(session.name).font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            SessionMeta(session: session)
            if !session.displaySummary.isEmpty {
                Text(session.displaySummary).font(.caption).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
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
        .contextMenu { SessionContextMenu(session: session, laneAction: laneAction) }
    }
}
