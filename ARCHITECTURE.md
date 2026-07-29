# Architektur: jf-lint (Jellyfin Lint)

PowerShell 7+ Tooling, das die Episoden auflistet, die Jellyfin selbst als
"fehlend" kennt - ausgelesen über die Jellyfin-API, gruppiert nach Serie und
Staffel oder alternativ in einem interaktiven `Out-GridView`-Fenster.

## Dateien

- `jf-lint.ps1` – Hauptscript
- `jf-lint-config.template.ps1` – Vorlage für die Config (stellt `GetConfig()` bereit)
- `jf-lint-config.ps1` – die echte Config, per Dot-Sourcing geladen.
  NICHT im Repo (steht in `.gitignore`) – Template dorthin kopieren und Werte eintragen.
- `jf-lint.cmd` – Doppelklick-Launcher, ruft das Script mit `-GridView` auf.
- `lang/en.json`, `lang/de.json` – Oberflächentexte (siehe „Sprache")
- `CHANGELOG.md` – Änderungshistorie (Keep a Changelog); die Version steht zusätzlich
  im `.NOTES`-Block des Hauptscripts
- `_git_hooks/pre-commit` – versionierte Hook-Vorlage; bricht den Commit ab, wenn
  `jf-lint.ps1` ohne `CHANGELOG.md`-Eintrag committet wird (`git commit --no-verify` umgeht das)
- `install-git-hooks.ps1` – kopiert `_git_hooks/*` nach `.git/hooks/`
  (einmal nach Klon/Kopie ausführen, da `.git/hooks` nicht versioniert ist)

Script und Config liegen standardmässig im selben Ordner. Die Config wird neben dem
Script gesucht, sonst per `-ConfigPath` übergeben.

## Lesen mit Fortschritt

Die Missing-Abfrage wird seitenweise gelesen (`StartIndex`/`Limit`, 500 pro Seite).
Die erste Antwort liefert `TotalRecordCount`; daraus zeigt `Write-Progress` den
Lesefortschritt in Prozent, statt mehrere Sekunden stumm zu warten.

## Gesamtzahlen (Serien-Ebene)

Serien-Header zeigen `<fehlend> / <gesamt>`. Die vorhandenen Episoden pro Serie
kommen aus EINER Bulk-Abfrage über die Series-Items (`RecursiveItemCount`, schnell,
~3 s); gesamt = vorhanden + fehlend. `EnableUserData=false` NICHT setzen – es nullt
`RecursiveItemCount`.

Pro-Staffel-Totals werden bewusst NICHT geholt – die API ist dafür zu langsam und,
schlimmer, sie beantwortet die Frage gar nicht. Nachgemessen am 2026-07-29 gegen
10.11.11: eine Abfrage je Serie kostet im Mittel **136 ms** (Stichprobe 25 über die
ganze Grössenspanne, Max 1,9 s), macht **~71 s für 522 Serien**. Alle Staffeln auf
einmal (`IncludeItemTypes=Season&Fields=RecursiveItemCount`) läuft inzwischen durch,
braucht aber **56,6 s** für 2.151 Staffeln – und liefert `RecursiveItemCount = 0`.
Staffel-Header zeigen daher nur die Fehlend-Zahl.

Die früher hier notierten Werte („läuft in den Timeout", „~254 s für 165 Serien")
stimmen so nicht mehr; die Grössenordnung schon. **Das ist der nächste lohnende
Endpunkt am JFLint-Plugin**: eine Datenbankabfrage statt Hunderter HTTP-Runden.

## Kernmechanismus

Ist auf einer TV-Bibliothek "Fehlende Episoden innerhalb von Staffeln anzeigen"
aktiv, legt Jellyfin für jede laut Metadaten-Anbieter (TheTVDB/TMDB) existierende,
aber lokal fehlende Episode ein virtuelles Item an (`LocationType: Virtual`). Genau
diese ausgegrauten Episoden fragt das Script ab:

```
GET /Items?Recursive=true&IncludeItemTypes=Episode&IsMissing=true
          &Fields=PremiereDate&SortBy=SeriesSortName,ParentIndexNumber,IndexNumber
          &userId=<id>
```

`IsMissing=true` liefert die fehlenden Episoden. Eigentlich sollen das nur bereits
ausgestrahlte sein – in der Praxis liefert Jellyfin hier aber auch Episoden mit
Ausstrahlungsdatum in der Zukunft und solche ganz ohne Datum (TBA) mit. Deshalb
wird nach dem Lesen zusätzlich nach `PremiereDate` gefiltert: es bleiben nur
Episoden mit echtem Datum, das heute oder früher liegt. Zukunfts- und TBA-Episoden
(auch ganze Serien, die nur aus solchen bestehen) fallen damit weg – man kann sie
ohnehin noch nicht haben. Der Filter greift vor den Zählungen, also zählen die
`<fehlend> / <gesamt>`-Header nur ausgestrahlte Episoden.
Auth-Header: `Authorization: MediaBrowser Token="<ApiKey>"`.

## Warum nur Episoden, keine Filme

Serien haben beim Anbieter eine vollständige, durchnummerierte Episodenliste;
Jellyfin füllt die Lücken darin mit virtuellen Items. Filme haben keinen solchen
Container: Jellyfin zieht die TMDB-Collection-Mitgliedschaft nicht als Soll-Bestand
und legt keine virtuellen "fehlenden Film"-Items an. Empirisch bestätigt: `IsMissing`
für `Movie` liefert 0, und die Kinder aller BoxSets sind ausschliesslich vorhandene
Dateien (`LocationType: FileSystem`). Fehlende Sequels bräuchten eine externe Quelle
(TMDB-Collections bzw. Radarr) und sind hier bewusst nicht abgedeckt.

## User-Kontext

`/Items` ohne User-Kontext kann einen inkonsistenten Satz zurückgeben, der Items
still auslässt. Deshalb ist die Abfrage user-scoped. Auflösungsreihenfolge:
Config `UserId`, Config `UserName` (über `/Users` aufgelöst), sonst der erste
Administrator. Wichtig: `/Users` wird erst einer Variablen zugewiesen und dann
gepiped – ein direktes Pipen von `Invoke-RestMethod` würde die Liste als ein einziges
nicht-enumeriertes Objekt weiterreichen (dann greift `Where-Object`/`Select -First 1`
nicht wie erwartet).

## Ausgabe (`-OutView`)

Für `GridView` und `WPF` wird eine flache Zeile pro Episode gebaut (`Series, Season,
Episode, Code, Title, Aired`); `Console` nutzt die Roh-Items direkt.

- `Console` (default): Konsolen-Ausgabe, gruppiert nach Serie → Staffel → Episode
  (`Sxx Eyy  Titel  (Datum)`), clientseitig sortiert.
- `GridView`: die flachen Zeilen an `Out-GridView` – sortier- und filterbar, aber
  ohne Gruppen.
- `WPF`: ein Fenster mit zwei aufklappbaren Ebenen – Serie aufklappen zeigt ihre
  Staffeln, Staffel aufklappen zeigt ihre Episoden (DataGrid mit zwei
  `GroupDescription`s Serie→Staffel und zwei `GroupStyle`s mit verschachtelten
  `Expander`n; Header = Name + Anzahl); oben ein Textfeld, das live nach
  Seriennamen filtert. Spaltenbreiten (Episode 100, Titel `*`, Aired 100) berechnet
  das DataGrid erst, wenn Datenzeilen realisiert sind – bei eingeklappten Gruppen
  gibt es keine, dann kollabieren alle Spalten aufs Minimum. Deshalb wird zuerst
  FLACH gebunden, dann **ein synchroner `UpdateLayout()`** erzwungen (Zeilen
  realisieren, Spalten messen) und erst danach gruppiert – so bleiben die Breiten
  erhalten und der Zeitpunkt ist deterministisch (eine frühere Variante hängte die
  Gruppierung an einen `ContextIdle`-Callback; wann der drankommt, entscheidet der
  Dispatcher, und ein still ungruppierter Tab ist schlimmer als schmale Spalten).
  `MinWidth` pro Spalte als zusätzliche Absicherung.
  **`VirtualizingPanel.IsVirtualizingWhenGrouping="True"` ist auf allen gruppierten
  Grids Pflicht**: WPF schaltet die UI-Virtualisierung für ein gruppiertes
  `ItemsControl` per Default AB. Ohne das Attribut dauerte das Gruppieren der ~5k
  Zeilen **9,2 s statt 1,2 s** (gemessen, Fenster 1795×1188 bei 140 % Zoom). Oben eine Sortier-Auswahl
  (ComboBox), die NUR die Serien-Gruppen umordnet: nach Fehlend oder nach
  Episoden-Gesamtzahl, je auf-/absteigend. Umgesetzt über die `SortDescriptions`
  der View mit einem serien-weiten Wert (`SeriesMissing`/`SeriesTotal`, auf jeder
  Zeile einer Serie gleich) als primärem Schlüssel, danach `Series`/`Season`/
  `Episode` als Tie-Breaker – so bleiben die Serien zusammenhängend (der Baum
  bleibt heil) und nur die Reihenfolge der Serien ändert sich. WPF braucht einen STA-Thread –
  pwsh läuft per Default MTA, daher wird das Fenster in einem eigenen STA-Runspace
  gebaut und angezeigt (`Show-MissingWpf`). Binding funktioniert direkt gegen die
  `PSCustomObject`-Zeilen (PSObject implementiert `ICustomTypeDescriptor`).

## Laden & Aktualisieren (nur WPF)

Fünf Tabs: **Missing Episodes**, **Episoden ohne Staffel**, **Verwaiste Extras**,
**Name ≠ Ordner** und **Ohne Provider-ID**. Der letzte listet Serien und Filme, die
Jellyfin bei keinem Anbieter gefunden hat (keine der IDs `Tmdb/Tvdb/Imdb/AniList/AniDb/
AniSearch/TvRage/Zap2It`; `TvdbCollection`/`TvdbSlug`/`TmdbCollection` zählen nicht, die
kommen nur zusammen mit einer echten ID). Diese Einträge fallen durch alle anderen Raster:
ohne Anbieter gibt es keine Soll-Liste, also fehlt nie etwas; die Dateien liegen in
ordentlichen Staffeln; und der Ordnername passt meist zum abgeleiteten Namen – genau
deshalb hat die Suche ja versagt. Wie der Mismatch-Scan fragt er **ohne `userId`** ab,
damit zusammengeführte und verwaiste Einträge sichtbar bleiben.

### Tab 2 fragt das JFLint-Plugin, mit Rückfallkette

„Episoden ohne Staffel" sucht Episoden **ohne** `ParentIndexNumber`. Über `/Items` ist
das nicht formulierbar (der Parameter ist `int?`, `null` heisst „nicht filtern"), also
musste früher die ganze Bibliothek herübergeschaufelt und hier gefiltert werden – der
mit Abstand teuerste Tab. Das
[JFLint-Plugin](https://github.com/MarcFauser/jellyfin-plugin-jflint) beantwortet die
Frage jetzt auf dem Server. Drei Stufen, schnellste zuerst, alle drei am 2026-07-29
gegen 30.077 Episoden gemessen und Zeile für Zeile miteinander verglichen:

| Stufe | Weg | Zeit |
|---|---|---:|
| 1 | `GET /JFLint/EpisodesWithoutSeasonDB` (direkt aus der Datenbank) | **0,2 s** |
| 2 | `GET /JFLint/EpisodesWithoutSeason` (über `ILibraryManager`) | 2,9 s |
| 3 | alle Episoden holen und hier filtern | 19–47 s |

Stufe 2 ist nicht überflüssig: der Datenbankweg ist kein zugesagter Plugin-Vertrag und
kann einer künftigen Schema-Änderung zum Opfer fallen. Stufe 3 trägt einen Server ohne
Plugin. **Wird eine Stufe übersprungen, sagt der Tab das** – eine orange Zeile über dem
Grid nennt Grund und Preis, sonst wäre das Werkzeug bloss unerklärlich langsam.

Zwei Fälle sind ausdrücklich keine Fehler bzw. dürfen nicht ausweichen: `200` mit `[]`
heisst „Mediathek sauber" und ist die gewünschte Antwort; `401`/`403` **brechen ab**,
statt still auf Stufe 3 zu rutschen – ein abgelaufener Schlüssel soll nach kaputt
aussehen, nicht nach langsam.

**Alle fünf Tabs laden im Hintergrund** – auch Tab 1. Das Fenster geht sofort auf, jeder
Tab-Header zeigt seinen eigenen Fortschritt (`… (lädt… 42 %)`) und bindet, sobald *sein*
Scan zurückkommt; ein langsamer Tab hält keinen schnellen auf. Getrieben wird das von der
Tabelle `$script:scans` (pro Tab: Scriptblock, synchronisiertes Fortschritts-Hashtable,
Tab-Header, plus Runspace/Handle solange er läuft) und drei Scriptblocks: `$startScans`
(startet Scans für die angegebenen Tab-Indizes, stoppt vorher eine noch laufende Runde
desselben Tabs), ein `DispatcherTimer`, der alle laufenden Scans pollt, und `$bindScan`,
das die fertigen Zeilen bindet. Initialer Load, **Aktualisieren** (alle Tabs) und
**Tab aktualisieren** (nur der aktive) gehen alle durch `$startScans` – es gibt genau
einen Ladepfad, und das Fenster schliesst nie zum Neuladen. Filtertext, Sortierung,
Spaltenbreiten, Splitter-Position und der aktive Tab bleiben dadurch von allein erhalten.

Drei Fallen, die dabei zwingend zu beachten sind:

- **Gespeicherte Spaltenbreiten erst beim `LoadingRow` setzen.** Eine `DataGridColumn`
  übernimmt eine neue `Width` erst, wenn das Gitter echte Zellen ausgelegt hat; vorher
  zeigt sie ihre `MinWidth`, und die Zuweisung ist verloren. Beim Start sind alle Gruppen
  eingeklappt, es existiert also keine einzige Zelle – die beim Öffnen aus dem State-File
  gesetzten Breiten wären damit wirkungslos. `$applyStoredWidths` setzt sie deshalb im
  `LoadingRow`-Ereignis erneut, genau einmal pro Gitter (sonst würde ein seither vom
  Nutzer gezogener Rand beim nächsten Refresh zurückspringen). Tab 1 ist nicht betroffen,
  weil dort flach gebunden und erst danach gruppiert wird – dabei entstehen kurz echte
  Zeilen.
- **Erst binden, dann sortieren.** Wird eine bereits gebundene `ItemsSource` ersetzt,
  verwirft die `DataGrid` die `SortDescriptions` der neuen View. Beim allerersten Bind
  passiert das nicht – ein Fehler hier fällt darum erst beim ersten Refresh auf.
- **Kein `GetNewClosure()` in Handlern, die Views zuweisen.** Eine Closure bekommt eine
  eigene private Modul-Scope; selbst `$script:view2 = …` darin erreicht die echte
  Script-Scope nicht, und `$applySort2`/die Filter-Handler arbeiten weiter auf der alten
  View. Die Scan-Scriptblocks laufen in eigenen MTA-Runspaces und dürfen deshalb weder
  `Write-Progress`/`Write-Host` noch `exit` benutzen – Fortschritt läuft ausschliesslich
  über das `$State`-Hashtable.

## Toolbar & Doppelklick (nur WPF)

Oben eine Toolbar mit Buttons, die auf die **markierte** Zeile wirken:
**Ordner öffnen** (Explorer), **Ordner kopieren** (Windows-Pfad in die Zwischenablage),
**URL öffnen** (Jellyfin-Season-Link im Browser), **URL kopieren**, sowie zwei
**Everything**-Buttons: „Serie" sucht nach dem aus dem Release-Ordnernamen
abgeleiteten Seriennamen (`Get-SeriesSearchTerm`: alles vor dem ersten Jahr/`Sxx`),
„Staffel" nach dem kompletten Staffelordnernamen. `Start-EverythingSearch` ruft
`Everything.exe -newwindow -search "<term>"` (Pfad aus Config `EverythingPath`; fehlt
er, meldet der Button das). Die Logik steckt in
wiederverwendbaren Funktionen im STA-Scope: `Get-SeasonUrl` (baut den Web-Link aus
`SeasonId`/`ServerId`), `Resolve-SeasonFolder` (Server-Abfrage + `ConvertTo-LocalPath`,
liefert den Windows-Ordner) und `Set-Clipboard-Text` (`[System.Windows.Clipboard]`,
braucht den STA-Thread). Alle Button-Handler und der Doppelklick sind normale
Scriptblocks (kein `GetNewClosure()`), damit sie diese Funktionen und die Runspace-
Variablen sehen. Jede Aktion meldet sich über `Set-Status` (Statuszeile + Konsole);
übergeben wird ein Sprachschlüssel, kein fertiger Text – siehe „Sprache".

Doppelklick auf eine Episoden-Zeile öffnet den Ordner dieser Staffel im Explorer.
Die fehlende Episode ist virtuell (keine eigene Datei), und die Staffel-Objekte
haben oft gar keinen eigenen Ordner (die vorhandenen Folgen liegen in einem
Release-Ordner pro Staffel). Deshalb wird beim Klick über die `SeriesId` der Zeile
eine **vorhandene** Episode derselben Staffel (`IsMissing=false`, `Fields=Path`)
gesucht und der Ordner ihrer Datei geöffnet. Hat die Staffel keine vorhandene Folge
(rein virtuell), passiert nichts – wie gewünscht. Ein Doppelklick auf einen Gruppen-
Header trifft keine `DataGridRow` (der Handler läuft über einen VisualTree-Walk von
`e.OriginalSource` bis zur `DataGridRow`), also tun Serien-/Staffel-Header nichts.

Jellyfin läuft auf Linux und liefert server-seitige Pfade (`/…/nas-example/…`).
`ConvertTo-LocalPath` übersetzt sie per Config-`PathMappings` (längstes passendes
Präfix) zurück in einen Windows-Pfad (UNC/Laufwerk) für den Explorer. Der Handler ist
ein normaler Scriptblock (KEIN `GetNewClosure()`) – nur so sieht er sowohl die
Funktion `ConvertTo-LocalPath` als auch die Variablen im Runspace-Scope; eine Closure
kopiert nur Variablen, keine Funktionen. Die Mappings werden nur im WPF-Modus gebaut
(`GetPathMappings`, ~0,3 s, braucht SMB) und an `Show-MissingWpf` übergeben.

Specials (Staffel 0, `ParentIndexNumber = 0`) werden standardmässig herausgefiltert;
`-IncludeSpecials` nimmt sie mit.

## Sprache

Alle Oberflächentexte stehen in `lang/<culture>.json`. `Get-UiLanguage` lädt zuerst
`en.json` (Basis **und** Fallback) und legt die Datei der gewünschten Kultur darüber –
eine Übersetzung muss also nur die Schlüssel enthalten, die sie wirklich übersetzt.
Reihenfolge: `-Language` schlägt die Config (`Language = 'de'`), die Config schlägt
`CurrentUICulture`. Fehlt ein Schlüssel überall, bleibt sein Name stehen; die Lücke
zeigt sich damit selbst, statt sich zu verstecken.

Die XAML trägt `{{Schlüssel}}`-Platzhalter, die beim Laden ersetzt und dabei
XML-maskiert werden (ein `&` in einer Übersetzung kann das Markup nicht zerreissen).
Im Code kommen die Texte aus `$Lang.<Schlüssel>`; die Scan-Runspaces bekommen die
Tabelle als eigenes Argument, weil sie ihre Gruppenbeschriftungen selbst bauen.

**Zweisprachig ist nur die Statuszeile.** `Set-Status` bekommt einen Schlüssel plus
Format-Argumente und schreibt den übersetzten Text ins Fenster, den **englischen**
aber auf die Konsole (`[jf-lint] …`). Dazu wird neben `$Lang` auch die reine
englische Tabelle `$LangEn` in die STA-Runspace gereicht. Alles, was zum Weitergeben
gedacht ist, ist damit unabhängig von der eingestellten Sprache englisch: die
Konsolenausgabe, der Strg+D-Diagnoseblock (dessen Texte stehen fest im Code, nicht in
den Sprachdateien) und die `Console`/`GridView`-Ausgabe.

Die Typ-Spalte zeigt `Kind` (übersetzt, „Film"/„Serie"), die Diagnose und die
Fetcher-Abfrage arbeiten mit `Type` (`Movie`/`Series`, unübersetzt) – sonst hinge die
Auswertung an der eingestellten Sprache.

## Config-Struktur (`GetConfig()` liefert PSCustomObject)

- `ServerUrl` (string)
- `ApiKey` (string)
- `UserId` / `UserName` (optional) – pinnt den User für die Abfrage
- `EverythingPath` (optional) – Pfad zu `Everything.exe` für die Everything-Buttons

Optional zusätzlich eine Funktion `GetPathMappings()` in der Config-PS1 (nur für den
Doppelklick-Ordner-Öffnen im WPF-Modus): liefert ein Array aus
`@{ LocalPath; JellyfinPath }`. Die echte Config baut es dynamisch wie das
Notify-Jellyfin-Projekt (NAS-Admin-Shares `D$..Z$` + `drive-info.txt` → Plattenname
als Jellyfin-Unterordner). Fehlt die Funktion oder liefert sie `@()`, ist das
Ordner-Öffnen still deaktiviert.

## Parameter

- `-ServerUrl`, `-ApiKey` – optional, überschreiben die Config
- `-ConfigPath` – alternative Config
- `-IncludeSpecials` – listet auch fehlende Specials (Staffel 0)
- `-OutView` – `Console` (default) / `GridView` / `WPF` (siehe Ausgabe)

## Code-Stil (bitte beibehalten)

- Allman-Braces, Klammern auf gleichem Level
- Single Quotes für Strings ohne Variablen, Double Quotes nur bei Interpolation
- Code, Kommentare und User-Ausgaben (Host-Output) sind durchgängig Englisch.
  Konsistent halten. (Nur diese Datei und der CHANGELOG-Kontext sind bewusst Deutsch.)

## Voraussetzungen

- PowerShell 7+
- "Fehlende Episoden innerhalb von Staffeln anzeigen" auf der TV-Bibliothek aktiv
  und ein Metadaten-Refresh gelaufen, sonst existieren die virtuellen Items nicht.
- `Out-GridView` (Teil von `Microsoft.PowerShell.Utility`) für `-GridView`.
