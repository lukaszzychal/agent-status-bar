import Foundation
import AgentStatusCore

/// `AgentStatus --demo`: made-up sessions for screenshots and the portfolio video, so no real
/// project, client or session name is shown. The story plays out on its own:
///   0 s   one session waits, one failed, two work, one finished, two sleep
///   12 s  "api-rezerwacje" asks for permission (yellow, notification)
///   30 s  permission given, it works again (blue)
///   42 s  "kawiarnia-web" finishes (green, notification)
struct DemoScenario {
    let start: Date

    func sessions(now: Date) -> [AgentSession] {
        let t = now.timeIntervalSince(start)
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        func sub(_ id: String, _ type: String, _ text: String, _ status: SessionStatus) -> Subagent {
            Subagent(id: id, type: type, description: text, status: status)
        }

        let cafeDone = t >= 42
        let cafe = AgentSession(
            id: "demo-cafe", name: "Sklep kawiarni: koszyk i płatności", project: "kawiarnia-web", cwd: nil,
            accounts: ["konto1"], kind: .background,
            status: cafeDone ? .done : .running,
            summary: cafeDone
                ? "Koszyk i płatność testowa działają, 24 testy przechodzą. Zostało: teksty regulaminu od właściciela."
                : "Piszę testy koszyka: rabaty i darmowa dostawa od 150 zł.",
            updatedAt: cafeDone ? ago(0) : ago(0.2),
            subagents: [
                sub("a1", "Explore", "Znajdź obsługę koszyka w kodzie", .done),
                sub("a2", "Plan", "Plan integracji płatności testowych", .done),
                sub("a3", "test-runner", "Testy koszyka i rabatów", cafeDone ? .done : .running),
            ])

        let apiAsking = t >= 12 && t < 30
        let api = AgentSession(
            id: "demo-api", name: "API rezerwacji: migracja bazy", project: "api-rezerwacje", cwd: nil,
            accounts: ["konto2"], kind: .interactive,
            status: apiAsking ? .needsInput : .running,
            summary: apiAsking
                ? "Zgoda: Bash: php artisan migrate --force"
                : (t >= 30 ? "Migracja przeszła; dopisuję indeks na datę rezerwacji." : "Przygotowuję migrację: nowa tabela terminów."),
            updatedAt: ago(0.1), subagents: [])

        let waiting = AgentSession(
            id: "demo-shop", name: "Sklep z ceramiką: wybór dostawcy płatności", project: "ceramika-sklep", cwd: nil,
            accounts: ["konto1"], kind: .background, status: .needsInput,
            summary: "Który wariant płatności wybierasz: A (Przelewy24) czy B (Stripe)? Porównanie kosztów jest w docs/payments.md.",
            updatedAt: ago(14), subagents: [sub("b1", "web-fetch", "Cenniki operatorów płatności", .done)])

        let failed = AgentSession(
            id: "demo-mobile", name: "Aplikacja mobilna: testy e2e", project: "salon-app", cwd: nil,
            accounts: ["konto2"], kind: .background, status: .error,
            summary: "3 z 42 testów e2e nie przechodzą: logowanie przekracza limit czasu na Androidzie.",
            updatedAt: ago(6), subagents: [])

        let blog = AgentSession(
            id: "demo-blog", name: "Blog: szkic wpisu o wydajności", project: "blog", cwd: nil,
            accounts: ["konto1"], kind: .desktop, status: .running,
            summary: "Mierzę czas ładowania przed i po zmianach obrazów.", updatedAt: ago(0.5), subagents: [])

        let landing = AgentSession(
            id: "demo-landing", name: "Strona pracowni: poprawki SEO", project: "pracownia-www", cwd: nil,
            accounts: ["konto1"], kind: .background, status: .done,
            summary: "Meta opisy, mapa strony i dane strukturalne gotowe; Lighthouse SEO 100.",
            updatedAt: ago(48), subagents: [])

        let dormant = [
            AgentSession(id: "demo-docs", name: "Porządki w dokumentacji", project: "docs", cwd: nil, accounts: ["konto2"],
                         kind: .interactive, status: .done, summary: "README i instrukcja wdrożenia zaktualizowane.",
                         updatedAt: ago(26 * 60), subagents: []),
            AgentSession(id: "demo-mail", name: "Newsletter: szablon maila", project: "newsletter", cwd: nil, accounts: ["konto1"],
                         kind: .background, status: .done, summary: "Szablon działa w Gmailu, Outlooku i Apple Mail.",
                         updatedAt: ago(52 * 60), subagents: []),
        ]

        return ([waiting, api, failed, cafe, blog, landing] + dormant).sorted {
            $0.status.urgency != $1.status.urgency ? $0.status.urgency < $1.status.urgency : $0.updatedAt > $1.updatedAt
        }
    }
}
