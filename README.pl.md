# Agent Status

[English](README.md) · **Polski**

Aplikacja na pasek menu macOS, która pokazuje, co robią sesje Claude Code, więc możesz odejść od biurka. Gdy agent czeka na Twoją decyzję, trafi na błąd albo skończy pracę, dostajesz powiadomienie na Macu i na telefonie.

![Tablica wszystkich sesji](docs/images/board.webp)

## Co robi

- **Liczniki w pasku menu**: kolorowa kropka i liczba dla każdego stanu, który nie jest zerem, np. 🟡1 🔴1 🔵2; jedna kropka, gdy nic nie czeka i nic nie pracuje. Gdy na pasku brakuje miejsca, w ustawieniach przełączysz na kafelki z liczbami, same kolorowe liczby (`1 1 5` albo `1/1/5`), tylko najpilniejszy stan albo stany na przemian co 4 sekundy.
  🟡 czeka na Twoją decyzję · 🔴 błąd · 🔵 w trakcie · 🟢 zrobione. Żółty kolor zmienisz w konfiguracji kluczem `needsInputColor`, np. `"#FF2D92"`.
- **Okienko pod kropką**: aktywne sesje z nazwą, projektem, kontem i jednym zdaniem o tym, co zrobiły; kliknięcie wiersza pokazuje całość. Wyciszenie jednym kliknięciem: na 1/4/8/12 godzin albo do Twojego powrotu.
- **Tablica** (osobne okno): kolumny *W trakcie / Czeka na Ciebie / Zrobione / Błąd / Uśpione*. Podagenci są w karcie swojej sesji, każdy z własną kropką. Zakończone sesje bez wiadomości przez `dormantAfterHours` (domyślnie 6 h) trafiają do *Uśpione*; wznowiona sesja wraca. Kartę czekającą lub z błędem możesz też sam przeciągnąć do *Uśpione* (albo prawy klik → *Uśpij*): przestaje się liczyć na pasku menu i nie wysyła przypomnień, dopóki sesja nie da znaku życia. Przeciągnięta z powrotem (albo *Wybudź*) wraca do swojej kolumny. Pozostałe kolumny pokazują prawdziwy stan, więc między nimi kart się nie przenosi.
- **Limity konta**: gdy konto wykorzysta limit Claude, jego karty zostają w swoich kolumnach z dopiskiem „wstrzymane do 21:00”, nie liczą się na pasku menu i nie stają się błędem. Zamiast tego pasek pokazuje szarą pauzę, przy kilku kontach z liczbą zablokowanych kont. Jedno powiadomienie na konto przy osiągnięciu limitu i jedno, gdy minie (sesje czekają wtedy na wznowienie).
- **Pomoc** (*Pomoc* w okienku paska menu albo *?* na tablicy): co znaczy każda kolumna i jak przenosić karty, ze zrzutami ekranu i krótkim filmem, po polsku i angielsku.
- **Powiadomienia**: banery macOS oraz powiadomienia na telefon przez [ntfy](https://ntfy.sh) dla „czeka” i „błąd” (opcjonalnie też „zrobione”). Sesja, która nadal czeka, przypomina się co 10 minut, a im dłużej czeka, tym rzadziej (×2 co godzinę, najrzadziej co godzinę).
- **Bez godzin zegarowych**: przypomnienia zależą od Twojej aktywności (klawiatura lub mysz na Macu albo wiadomość do Claude z dowolnego urządzenia). Po 30 minutach bez aktywności „nie ma Cię”, a wtedy aplikacja może *powiadamiać* (na telefon) albo zachować *ciszę* (jedno podsumowanie po powrocie). Działa tak samo przy pracy zmianowej, w nocy i w dni wolne.
- **Kilka kont Claude**: czyta każdy katalog `~/.claude*`; sesja widoczna z dwóch kont pojawia się raz, pod swoim prawdziwym tytułem.
- **Claude Desktop** (zakładka Code): jego sesje też są widoczne.
- **Polski i angielski**: aplikacja mówi językiem macOS. Osobno dla tej aplikacji: Ustawienia systemowe → Ogólne → Język i region → Aplikacje.

Tylko odczyt: aplikacja nigdy nie zapisuje do plików Claude.

<img src="docs/images/popover.webp" alt="Okienko pod kropką w pasku menu" width="360"> <img src="docs/images/phone.webp" alt="Powiadomienie na telefonie przez ntfy" width="420">

## Instalacja

Wymaga macOS 14 (Sonoma) lub nowszego, na procesorze Apple albo Intel. Jedno polecenie pobiera najnowsze wydanie, sprawdza jego sumę SHA-256 i instaluje `~/Applications/Agent Status.app`:

```sh
curl -fsSL https://raw.githubusercontent.com/lukaszzychal/agent-status-bar/main/install.sh | bash
```

Skrypt zapyta, czy dodać hook do Claude Code (zalecane, patrz „Po co hook”; potrzebuje `jq`, wbudowanego w macOS 15, w starszych `brew install jq`). To samo polecenie aktualizuje aplikację. Opcje: `AGENT_STATUS_VERSION=v0.3.0` dla konkretnego wydania, `AGENT_STATUS_HOOKS=yes|no`, by odpowiedzieć z góry. Skrypt jest krótki, możesz go najpierw przeczytać: [install.sh](install.sh).

Aplikacja ma podpis ad hoc, bez notaryzacji Apple: zainstalowana w ten sposób działa, ale zip pobrany przez przeglądarkę zablokuje Gatekeeper. Uruchamianie przy logowaniu: okienko → *Telefon i ustawienia* → *Uruchamiaj przy logowaniu*.

Odinstalowanie: zamknij aplikację, usuń `~/Applications/Agent Status.app` i `~/.agent-status`, a hook usuń poleceniem `scripts/install-hooks.sh --remove` (z klonu tego repo).

### Budowanie z kodu

Wymaga Xcode albo narzędzi Swift (Swift 5.10+):

```sh
git clone https://github.com/lukaszzychal/agent-status-bar.git
cd agent-status-bar
scripts/build-app.sh --install        # buduje i uruchamia ~/Applications/Agent Status.app
scripts/install-hooks.sh              # zalecane; --remove cofa zmianę
```

Wydania: podbij `VERSION`, scal, potem wypchnij tag `v<VERSION>`; workflow *Release* testuje, buduje aplikację uniwersalną i publikuje `AgentStatus-macos.zip` z sumą kontrolną.

### Powiadomienia na telefon

1. Zainstaluj aplikację ntfy (iOS / Android).
2. Okienko → *Telefon i ustawienia* → *Kopiuj*, potem zasubskrybuj ten adres w ntfy.
3. *Wyślij test*.

Temat jest losowy i zapisany w `~/.config/agent-status-bar/config.json` (prawa 600). Kto go zna, może czytać powiadomienia, a wiadomości (nazwa sesji i skrót) idą przez publiczny serwer ntfy.sh, chyba że ustawisz `ntfy.server` na własny.

### Po co hook

Claude nigdzie nie zapisuje, że czeka na zgodę: zadanie dalej jest „working”, a proces „busy”. `scripts/install-hooks.sh` dodaje mały hook (`PermissionRequest`, `Notification`, `UserPromptSubmit`, `PostToolUse(Failure)`, `PermissionDenied`, `Stop`, `SessionEnd`), który zapisuje `~/.agent-status/events/<sesja>.json`. Nic nie wypisuje, więc nigdy nie odpowiada na prośbę o zgodę za Ciebie. Instalator najpierw robi kopię `settings.json` i można go uruchomić ponownie bez szkody.

### Brak ikony na MacBooku z wycięciem ekranu

macOS chowa ikony, które nie mieszczą się obok wycięcia. Przy pierwszym uruchomieniu aplikacja stawia ikonę około 120 pt od prawej krawędzi; potem możesz ją przesunąć z Cmd. Reset: `defaults delete dev.lukaszzychal.agent-status "NSStatusItem Preferred Position AgentStatus"`.

## Konfiguracja

`~/.config/agent-status-bar/config.json` powstaje przy pierwszym uruchomieniu:

| Klucz | Domyślnie | Znaczenie |
|---|---|---|
| `accounts` | każdy katalog `~/.claude*` | katalogi Claude do czytania, z nazwą |
| `ntfy.enabled`, `ntfy.server`, `ntfy.topic`, `ntfy.notifyDone` | wł., ntfy.sh, losowy, wył. | powiadomienia na telefon |
| `reminders` | 10 min, ×2/h do 60 min, nieobecność po 30 min, powiadamiaj | też w aplikacji: *Przypomnienia i nieobecność…* |
| `retentionHours` | 72 | po tylu godzinach znika zakończona sesja bez procesu |
| `dormantAfterHours` | 6 | po tylu godzinach zakończona sesja trafia do *Uśpione* |
| `refreshSeconds` | 3 | co ile sekund czytać pliki |
| `needsInputColor` | `#FFD60A` | kolor „czeka na Ciebie” |

## Skąd dane

| Plik | Co daje |
|---|---|
| `<config>/sessions/<pid>.json` | działające procesy, busy/idle, nazwa, katalog |
| `<config>/jobs/<id>/state.json` | zadania w tle: working/blocked/done, opis, wynik |
| `projects/<projekt>/<sesja>/subagents/*.meta.json` | podagenci: typ, opis, czy skończyli |
| `projects/<projekt>/<sesja>.jsonl` | czas i treść ostatniej wiadomości, tytuły sesji |
| `~/Library/Application Support/Claude/claude-code-sessions/*/*/local_*.json` | sesje Claude Desktop |
| `~/.agent-status/events/*.json` | prośby o zgodę i working/idle, z hooka |

To wewnętrzne pliki Claude Code i mogą się zmienić; każde pole jest opcjonalne, a nieznany stan traktowany jest jak „working”.

## Rozwój

```sh
swift test                         # wszystkie testy
swift run AgentStatus --dump       # wypisuje, co widzi aplikacja, bez okien
```

- `AgentStatusCore`: dziedzina (statusy, łączenie kont, przypomnienia, cisza). Czysta: bez plików, sieci i tekstów interfejsu. Testy sprawdzają wyniki, a nie wywołania (`Tests/AgentStatusCoreTests`).
- `AgentStatus`: adaptery i interfejs. Pliki Claude i tryb pokazowy to dwa `SessionSource`; ntfy i powiadomienia macOS; widoki SwiftUI; teksty polskie i angielskie obok siebie w `tr("…", "…")` (`Localization.swift`, `Labels.swift`). Testy adapterów działają na prawdziwych plikach tymczasowych (`Tests/AgentStatusTests`).
- CI uruchamia `swift test` przy każdym pushu i pull requeście.

### Tryb pokazowy (zrzuty i film)

```sh
scripts/build-app.sh
open -n "build/Agent Status.app" --args --demo --demo-backdrop --open-board
```

`--demo` pokazuje wymyślone sesje z historią, która dzieje się sama (po 12 s sesja zaczyna czekać, po 30 s dostaje odpowiedź, po 42 s inna kończy pracę). Na dwie minuty zastępuje działającą kopię, niczego nie zapisuje i nie wysyła powiadomień na telefon, chyba że dodasz `--demo-ntfy`. Inne flagi: `--demo-backdrop` (jednolite tło zamiast Twoich okien), `--open-popover`, `--open-settings`, `--open-board`, `--open-reminders`, `--open-help`, `--demo-tour` (okienko, a po 21 s tablica). Dla wersji angielskiej dodaj `-AppleLanguages "(en)"`.

## Autor

**Łukasz Zychal** · [lukaszzychal.dev](https://lukaszzychal.dev/pl/) · [LinkedIn](https://www.linkedin.com/in/lukaszzychal/)

Powstało z pomocą Claude Code.

## Licencja

[GNU GPL v3.0](LICENSE) z jednym dodatkowym warunkiem (patrz [NOTICE](NOTICE)): możesz za darmo używać, kopiować i zmieniać aplikację; zmienioną wersję, którą udostępniasz, musisz wydać na tej samej licencji, razem z kodem źródłowym, z nazwiskiem autora i linkiem do tego repozytorium.
