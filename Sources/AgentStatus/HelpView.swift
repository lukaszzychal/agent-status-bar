import SwiftUI
import AgentStatusCore

/// A short manual: what the menu bar and each board column mean, and what the author can do by hand.
/// Times come from the running config, so the text matches what the app really does.
struct HelpView: View {
    @ObservedObject var store: StatusStore

    private var dormantHours: Int { Int(store.dormantAfter / 3600) }
    private var staleMinutes: Int { Int(SessionAssembler.defaultStaleAfter / 60) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section(tr("Pasek menu", "Menu bar")) {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            HelpImage(name: "menubar", maxWidth: 120)
                            paragraph(tr("Kropki z liczbami: żółta – sesje czekają na Ciebie, czerwona – błąd, niebieska – w trakcie. Szara pauza – konto wykorzystało limit (przy kilku kontach z liczbą takich kont). Bez liczby: nic nie wymaga uwagi.",
                                         "Dots with numbers: yellow – sessions waiting for you, red – error, blue – in progress. Grey pause sign – an account used up its limit (with several accounts, the number of such accounts). No number: nothing needs you."))
                            paragraph(tr("Za dużo miejsca? W okienku kliknij „Telefon i ustawienia” i wybierz „Wygląd na pasku”: kafelki z liczbami, same kolorowe liczby (1 1 5 albo 1/1/5), tylko najpilniejszy stan albo stany na przemian co kilka sekund.",
                                         "Too wide? In the panel click “Phone and settings” and pick “Menu bar look”: number tiles, coloured numbers only (1 1 5 or 1/1/5), the most urgent state only, or the states in turn every few seconds."))
                            paragraph(tr("Kliknij ikonę, by zobaczyć listę sesji (obok). Prawy klik na sesji daje skróty: wznowienie, Terminal, Finder, uśpienie. Na dole: tablica, telefon i ustawienia, ta pomoc.",
                                         "Click the icon for the list of sessions (on the right). Right-click a session for shortcuts: resume, Terminal, Finder, put to sleep. At the bottom: the board, phone and settings, this help."))
                        }
                        HelpImage(name: "popover", maxWidth: 260, framed: false)
                    }
                }

                section(tr("Kolumny tablicy", "Board columns")) {
                    HelpImage(name: "board")
                    lane(.running, tr("Agent pracuje. Karta zostaje tu, dopóki Claude coś robi.",
                                      "The agent is working. The card stays while Claude is busy."))
                    lane(.needsInput, tr("Claude czeka na Twoją odpowiedź albo zgodę (okienko z pytaniem o uprawnienia). Przychodzi powiadomienie, a potem przypomnienia, dopóki nie odpowiesz.",
                                         "Claude waits for your answer or approval (a permission prompt). You get a notification, then reminders until you answer."))
                    lane(.done, tr("Sesja skończyła turę. Zostaje tu \(dormantHours) h od ostatniej wiadomości, potem sama przechodzi do „Uśpione”.",
                                   "The session finished its turn. It stays here for \(dormantHours) h after its last message, then moves to “Dormant” by itself."))
                    lane(.error, tr("Coś poszło nie tak: zadanie zgłosiło błąd lub zostało przerwane, albo sesja „w trakcie” nie ma procesu i milczy dłużej niż \(staleMinutes) min (dopisek „brak sygnału”), zwykle po zamknięciu terminala. Wychodzi stąd sama, gdy sesja znów coś zrobi.",
                                    "Something went wrong: the job reported an error or was stopped, or an “in progress” session has no process and has been silent for over \(staleMinutes) min (“no signal”), usually after its terminal was closed. It leaves by itself once the session does something again."))
                    lane(.dormant, tr("Archiwum: stare zakończone sesje i te, które uśpiłeś ręcznie. Nie liczą się na pasku menu i nie wysyłają powiadomień.",
                                      "Archive: old finished sessions and the ones you put to sleep. They do not count in the menu bar and send no notifications."))
                }

                section(tr("Ręczne przenoszenie", "Moving cards by hand")) {
                    HStack(alignment: .top, spacing: 16) {
                        HelpVideo(name: "drag", maxWidth: 300)
                        VStack(alignment: .leading, spacing: 8) {
                            bullet(tr("Uśpij: przeciągnij kartę (za tytuł) do „Uśpione” albo prawy klik → Uśpij. Działa dla kart „Czeka na Ciebie”, „Zrobione” i „Błąd”.",
                                      "Put to sleep: drag a card (by its title) to “Dormant”, or right-click → Put to sleep. Works for “Waiting for you”, “Done” and “Error” cards."))
                            bullet(tr("Wybudź: przeciągnij ją z powrotem albo prawy klik → Wybudź. Karta wraca do swojej kolumny, nie do dowolnej.",
                                      "Wake up: drag it back, or right-click → Wake up. The card returns to its own column, not to any column."))
                            bullet(tr("Uśpiona sesja budzi się sama, gdy znów coś zrobi (np. ją wznowisz).",
                                      "A slept session wakes up by itself when it does something again (e.g. you resume it)."))
                        }
                    }
                    HStack(alignment: .top, spacing: 16) {
                        HelpImage(name: "menu", maxWidth: 225)
                        paragraph(tr("To samo bez przeciągania: prawy klik na karcie → Uśpij albo Wybudź. Działa też na liście pod ikoną paska menu.",
                                     "The same without dragging: right-click a card → Put to sleep or Wake up. Works in the menu bar list too."))
                    }
                    bullet(tr("Innych przeniesień nie ma: kolumny pokazują prawdziwy stan, więc np. „Błąd” → „Zrobione” jest odrzucane i karta wraca na miejsce. Karty „W trakcie” nie da się uśpić – agent właśnie pracuje.",
                              "There are no other moves: columns show the real state, so e.g. “Error” → “Done” is refused and the card goes back. An “In progress” card cannot be put to sleep – the agent is working."))
                }

                section(tr("Limit konta", "Account usage limit")) {
                    paragraph(tr("Gdy konto wykorzysta limit Claude (np. 5-godzinny), jego sesje stają do godziny odblokowania. Karty zostają w swoich kolumnach z dopiskiem „⏸ Limit konta, wstrzymane do 21:00”, nie trafiają do „Błąd” i nie liczą się na pasku menu – tam pojawia się szara pauza (przy kilku kontach z liczbą zablokowanych kont). Nad tablicą i w okienku paska menu widać jedną linię na konto, np. „konto2: limit do 21:00”.",
                                 "When an account uses up its Claude limit (e.g. the 5-hour one), its sessions stop until the reset. Cards stay in their columns with “⏸ Account limit, paused until 21:00”, do not go to “Error” and do not count in the menu bar – a grey pause sign shows there instead (with several accounts, with the number of paused accounts). Above the board and in the menu bar panel there is one line per account, e.g. “konto2: limit until 21:00”."))
                    paragraph(tr("Powiadomienia przychodzą dwa na konto: gdy limit zostaje osiągnięty i gdy minie. Claude sam nie wznowi sesji – po odblokowaniu karty mają dopisek „Limit minął… Wznów sesję” i trafiają do „Zrobione”.",
                                 "You get two notifications per account: when the limit is reached and when it is over. Claude does not resume sessions by itself – after the reset the cards say “The limit ended… Resume the session” and move to “Done”."))
                }

                section(tr("Powiadomienia i wyciszanie", "Notifications and muting")) {
                    paragraph(tr("Powiadomienie przychodzi, gdy sesja zaczyna czekać, kończy się albo zgłasza błąd; opcjonalnie także na telefon (ntfy). „Wycisz” w okienku paska menu wstrzymuje je na kilka godzin lub do Twojego powrotu – potem dostajesz jedno podsumowanie. Odstępy przypomnień ustawisz w oknie „Przypomnienia”.",
                                 "You get a notification when a session starts waiting, finishes or fails; optionally on your phone too (ntfy). “Mute” in the menu bar panel pauses them for a few hours or until you are back – then you get one summary. Set reminder intervals in the “Reminders” window."))
                }

                Link(tr("Pełna instrukcja (README)", "Full guide (README)"), destination: Author.repository)
                    .font(.callout)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 460, idealWidth: 520, minHeight: 420, idealHeight: 640)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3.weight(.semibold))
            content()
        }
    }

    private func lane(_ lane: BoardLane, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(lane.color).frame(width: 9, height: 9)
                .overlay(Circle().strokeBorder(.black.opacity(0.2), lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(lane.title).font(.callout.weight(.semibold))
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("•")
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}
