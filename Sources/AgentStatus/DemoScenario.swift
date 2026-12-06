import Foundation
import AgentStatusCore

/// `AgentStatus --demo`: made-up sessions for screenshots and the portfolio video, so no real
/// project, client or session name is shown. The story plays out on its own:
///   0 s   one session waits, one failed, two work, one finished, two sleep
///   12 s  "api-rezerwacje" asks for permission (yellow, notification)
///   30 s  permission given, it works again (blue)
///   42 s  "kawiarnia-web" finishes (green, notification)
struct DemoScenario: SessionSource {
    let start: Date

    func read(now: Date) -> SessionReading {
        SessionReading(sessions: sessions(now: now), lastPrompt: nil, hookInstalled: true)
    }

    func sessions(now: Date) -> [AgentSession] {
        let t = now.timeIntervalSince(start)
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        func sub(_ id: String, _ type: String, _ text: String, _ status: SessionStatus) -> Subagent {
            Subagent(id: id, type: type, description: text, status: status)
        }
        func session(_ id: String, _ name: String, _ project: String, _ account: String, _ kind: SessionKind,
                     _ status: SessionStatus, _ summary: String, note: SessionNote? = nil, _ updatedAt: Date,
                     _ subagents: [Subagent] = []) -> AgentSession {
            AgentSession(id: id, name: name, project: project, cwd: nil, accounts: [account], kind: kind, status: status,
                         summary: summary, note: note, updatedAt: updatedAt, subagents: subagents)
        }

        let cafeDone = t >= 42
        let cafe = session("demo-cafe", tr("Sklep kawiarni: koszyk i płatności", "Café shop: cart and payments"),
                           "kawiarnia-web", "konto1", .background, cafeDone ? .done : .running,
                           cafeDone ? tr("Koszyk i płatność testowa działają, 24 testy przechodzą. Zostało: teksty regulaminu od właściciela.",
                                         "Cart and test payment work, 24 tests pass. Left: the terms text from the owner.")
                                    : tr("Piszę testy koszyka: rabaty i darmowa dostawa od 150 zł.",
                                         "Writing cart tests: discounts and free delivery over 150 PLN."),
                           cafeDone ? ago(0) : ago(0.2),
                           [sub("a1", "Explore", tr("Znajdź obsługę koszyka w kodzie", "Find the cart code"), .done),
                            sub("a2", "Plan", tr("Plan integracji płatności testowych", "Plan for test payments"), .done),
                            sub("a3", "test-runner", tr("Testy koszyka i rabatów", "Cart and discount tests"), cafeDone ? .done : .running)])

        let apiAsking = t >= 12 && t < 30
        let api = session("demo-api", tr("API rezerwacji: migracja bazy", "Booking API: database migration"),
                          "api-rezerwacje", "konto2", .interactive, apiAsking ? .needsInput : .running,
                          apiAsking ? "Bash: php artisan migrate --force"
                                    : (t >= 30 ? tr("Migracja przeszła; dopisuję indeks na datę rezerwacji.", "Migration done; adding an index on the booking date.")
                                               : tr("Przygotowuję migrację: nowa tabela terminów.", "Preparing the migration: a new slots table.")),
                          note: apiAsking ? .permissionRequest : nil, ago(0.1))

        let waiting = session("demo-shop", tr("Sklep z ceramiką: wybór dostawcy płatności", "Pottery shop: choosing a payment provider"),
                              "ceramika-sklep", "konto1", .background, .needsInput,
                              tr("Który wariant płatności wybierasz: A (Przelewy24) czy B (Stripe)? Porównanie kosztów jest w docs/payments.md.",
                                 "Which payment option do you pick: A (Przelewy24) or B (Stripe)? The cost comparison is in docs/payments.md."),
                              ago(14), [sub("b1", "web-fetch", tr("Cenniki operatorów płatności", "Payment provider price lists"), .done)])

        let failed = session("demo-mobile", tr("Aplikacja mobilna: testy e2e", "Mobile app: e2e tests"), "salon-app", "konto2",
                             .background, .error,
                             tr("3 z 42 testów e2e nie przechodzą: logowanie przekracza limit czasu na Androidzie.",
                                "3 of 42 e2e tests fail: sign-in times out on Android."), ago(6))

        let blog = session("demo-blog", tr("Blog: szkic wpisu o wydajności", "Blog: draft post on performance"), "blog", "konto1",
                           .desktop, .running,
                           tr("Mierzę czas ładowania przed i po zmianach obrazów.", "Measuring load time before and after the image changes."), ago(0.5))

        let landing = session("demo-landing", tr("Strona pracowni: poprawki SEO", "Studio website: SEO fixes"), "pracownia-www", "konto1",
                              .background, .done,
                              tr("Meta opisy, mapa strony i dane strukturalne gotowe; Lighthouse SEO 100.",
                                 "Meta descriptions, sitemap and structured data done; Lighthouse SEO 100."), ago(48))

        let dormant = [
            session("demo-docs", tr("Porządki w dokumentacji", "Documentation clean-up"), "docs", "konto2", .interactive, .done,
                    tr("README i instrukcja wdrożenia zaktualizowane.", "README and deployment guide updated."), ago(26 * 60)),
            session("demo-mail", tr("Newsletter: szablon maila", "Newsletter: email template"), "newsletter", "konto1", .background, .done,
                    tr("Szablon działa w Gmailu, Outlooku i Apple Mail.", "The template works in Gmail, Outlook and Apple Mail."), ago(52 * 60)),
        ]

        return ([waiting, api, failed, cafe, blog, landing] + dormant).sorted(by: AgentSession.mostUrgentFirst)
    }
}
