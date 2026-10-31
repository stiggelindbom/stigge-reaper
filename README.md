# Stigge-verktyg för REAPER

Egna verktyg för REAPER (Windows) för De Evigt Unga å Vackra / DJ Stigge.

| Åtgärd i REAPER (sök "Stigge" i Actions) | Vad den gör |
|---|---|
| **Stigge: Panelen** | Öppnas när REAPER startar. Visar låtens steg, bockar av det som är klart, markerar nästa steg i gult och förklarar allt när du håller musen över. Systemkoll av SWS, Vital, NeuralNote och iPad-kopplingen. |
| **Stigge: Suno-import** | Välj en stem-fil från Suno – alla stems i mappen blir spår med namn och färg i en mapp med låtens namn. Frågar efter BPM och tonart (gissar från filnamnet). |
| **Stigge: Telepromter 1 – lägg in låttexten** | Texten från urklipp (kräver SWS) eller en .txt-fil. `[Chorus]`-taggar och tomma rader hoppas över. |
| **Stigge: Telepromter 2 – sätt tider** | Spela låten (Enter) och tryck Mellanslag när varje rad börjar. Backsteg ångrar. Raderna blir gula ♪-markörer. |
| **Stigge: Telepromter 3 – visa iPad-adress** | Visar adressen att skriva i Safari på iPaden (samma wifi). |
| **Stigge: Nytt syntspår med Vital** | MIDI-spår med Vital, armat och redo för keyboard. |
| **Stigge: Ljud till MIDI med NeuralNote** | Lägger NeuralNote på valt spår och förklarar stegen. |
| **Stigge: Spela in sång** | Nytt sångspår på ingång 1, armat, med inspelningstips första gången. |
| **Stigge: Exportera färdig låt** | Öppnar exportfönstret med förklaring av WAV/MP3. |

## Installera
1. Ladda ner senaste `Stigge-verktyg-for-REAPER-x.y.z.exe` under **Releases**.
2. Dubbelklicka. Windows kan varna ("okänd utgivare") – välj **Mer information → Kör ändå**.
3. Starta om REAPER.

Installern lägger skripten i `%APPDATA%\REAPER\Scripts\Stigge`, telepromtern i `reaper_www_root`
och en rad i `Scripts\__startup.lua` som registrerar åtgärderna när REAPER startar.

## iPad-telepromtern (en gång)
Options → Preferences → Control/OSC/web → Add → *Web browser interface*, port 8080,
Default interface: `telepromter.html`. Kör sedan "Telepromter 3" för adressen.
På iPaden: tryck på skärmen för textstorlek, spegelvänd (för telepromterglas) och ljus/mörk.

## Utveckling
- `npm install && npm run kolla` – syntaxkontroll av Lua-skripten.
- Push till `main` bygger en test-installer (Actions → artefakter). En tagg `v0.1.0` gör en release.
