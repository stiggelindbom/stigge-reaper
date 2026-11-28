# Stigge-verktyg för REAPER

Egna verktyg för REAPER (Windows) för De Evigt Unga å Vackra / DJ Stigge.

| Åtgärd i REAPER (sök "Stigge" i Actions) | Vad den gör |
|---|---|
| **Stigge: Panelen** | Öppnas när REAPER startar. Visar låtens steg, bockar av det som är klart, markerar nästa steg i gult och förklarar allt när du håller musen över. Systemkoll av SWS, Vital, NeuralNote och iPad-kopplingen. |
| **Stigge: Suno-import** | Välj en stem-fil från Suno – alla stems i mappen blir spår med namn och färg i en mapp med låtens namn. Frågar efter BPM och tonart (gissar från filnamnet). |
| **Stigge: Telepromter 1 – lägg in låttexten** | Texten från urklipp (kräver SWS) eller en .txt-fil. `[Chorus]`-taggar och tomma rader hoppas över. |
| **Stigge: Telepromter 2 – sätt tider** | Spela låten (Enter) och tryck Mellanslag när varje rad börjar. Backsteg ångrar. Raderna blir gula ♪-markörer. |
| **Stigge: Lägg in andningar** | Körs automatiskt efter Suno-import/stem-uppdelning (frågar först). Lyssnar på AI-sångspåret, hittar pauserna där sången börjar igen och lägger ett andetag i varje paus (djupt efter långa pauser, kort mellan täta fraser) på ett eget spår. Utan sångspår används telepromterns texttider. Ljuden skapas med AI (ElevenLabs via fal, under 1 öre), eller används från egna inspelningar (markera klipp → spara som andningsljud). |
| **Stigge: Telepromter 3 – visa iPad-adress** | Visar adressen att skriva i Safari på iPaden (samma wifi). |
| **Stigge: Dela upp låten i stems** | Markera en Suno-WAV – fal.ai (Demucs) delar upp den i sång, trummor, bas, gitarr, piano och övrigt (ca 1,50 kr). Spåren hamnar i linje med originalet, som tystas. Körs i bakgrunden. fal-nyckeln sparas bara lokalt. |
| **Stigge: Sampla refrängen** | Gammal refräng + ny musik och verser. Tidsmarkera refrängen i originalet (gärna Original-sång efter stem-uppdelning), välj antal takter → programmet räknar ut originalets tempo, sträcker refrängen till projektets tempo (tonhöjden behålls), transponerar mellan tonarterna och lägger den på jämn takt på spåret "Refräng (sampel)". Ger även en Suno-mall för nya verser i samma tempo/tonart. |
| **Stigge: Gör MIDI av spåret (NeuralNote)** | Markera en stem – NeuralNote läggs på den och ett nytt MIDI-spår med rätt instrument skapas under. |
| **Stigge: Ge MIDI-spåret rätt ljud** | Meny med bas, synt, pad, piano, stråkar, gitarr, trummor. Föreslår utifrån spårets namn och laddar bästa installerade instrumentet (Vital, LABS, MT Power Drum Kit, annars ReaSynth). |
| **Stigge: Spela in sång** | Nytt sångspår på ingång 1, armat, med inspelningstips första gången. |
| **Stigge: Exportera färdig låt** | Öppnar exportfönstret med förklaring av WAV/MP3. |

## 🤖 AI-producenten
Raden **AI-producenten** i panelen öppnar en meny:
- **Skapa en ny låt** – skriv stil (engelska) och välj text (projektets låttext, urklipp, textfil eller ingen sång). ACE-Step via fal gör 1–3 versioner med olika seed som nya spår (v2+ tystade) i projektmappen `AI-låtar`. Suno-taggar översätts ([Verse 1] → [verse] …), instruktioner i hakparentes flyttas till stilen. Ca 0,38 kr per 3-minutersversion.
- **Skriv en ny stämma** – bas, trummor, synt, keys eller pad. Claude (Sonnet 5.5, structured outputs) läser tempo, taktart, tonart (gissas från noterna om den saknas) och befintliga MIDI-noter i de markerade takterna och skriver 1–3 varianter som MIDI-spår med rätt ljud. Toner kläms till rimligt omfång, kvantiseras till sextondelar och följer tempokartan.
- **Byt ord i sången** (som Audimees Re-Sing) – markera sångklippet och dra en tidsmarkering över raden. Biten sparas som WAV, Whisper (via fal) lyssnar ut orden och fyller i dem, du ändrar texten, och ACE-Step audio-to-audio i läget `lyrics` sjunger om raden med samma melodi. Två versioner (olika seed) läggs som tagningar på ett nytt spår direkt under originalet, på exakt samma ställe (byt version med T). Max 90 sekunder per gång.
- **Rytmgenerator** – trumkomp med euklidiska rytmer (house, disco, schlager, techno, latin, afro, ballad eller egna slag per trumma), mänsklig känsla och swing. Ett MIDI-spår på kanal 10 med MT Power Drum Kit. Gratis, ingen AI.
- Förläng, Gör om och Lyssna kommer i nästa version.

Alla AI-anrop går via `scripts/stigge_ai.lua` (motorer i `scripts/motor_*.lua`). Kostnaden syns före körning och i den grå kostnadsraden i panelen (hovra = 10 senaste, klicka = skriv in saldo).

## 🎚 Snabbmix
Steget **Snabbmix** i panelen (samma tänk som sonible smart:chain, gratis): spåren sorteras i **Fram** (sång, samplad refräng), **Mitten** (bas, trummor, gitarr, piano, synt) och **Bak** (kör, pad, effekter, andningar) och skickas till tre samlingsspår FRAM/MITTEN/BAK. Varje ljudspårs styrka mäts när det spelar (tystnad räknas inte) och volymen sätts mot målnivåer för *sången fram* (pop) eller *kompet fram* (club). MIDI-spår och Andningar behåller sin volym. Finns smart:chain installerat läggs den på varje spår. Kan köras om; Ctrl+Z ångrar.

## 💬 Fråga Claude
Knappen **Fråga Claude** överst i panelen öppnar ett chattfönster. Claude (Opus 5.5) ser projektets spår, tempo, tonart och låttext och hjälper med nya verser i samma rytm, Suno-prompter, mixråd och REAPER-frågor – på svenska. Enter skickar, Shift+Enter ger ny rad, Ctrl+V klistrar in, Ctrl+C kopierar senaste svaret. Chatten sparas tills du trycker *Ny chatt*. Kostnaden visas (oftast några tiotals öre per fråga). Kräver Claude-nyckeln (punkten *Claude* i systemkollen → klistra in).

## 🎚 SQ5+-bryggan (Allen & Heath SQ5+, fungerar även med äldre SQ-5)
Knappen **SQ5+** längst ner i panelen (eller åtgärden "Stigge: SQ-bryggan"):
- **Spela in hela spelningen** – ett armat spår per kanal (USB 1–32), med kanalnamn som sparas till nästa gång. Ingen medhörning i REAPER (SQ:n sköter den).
- **Backing/stems genom SQ:n** – markerade spår (eller en hel stem-mapp) går till egna stereokanaler på SQ:n (t.ex. USB 25/26, 27/28 …) så de kan mixas på riktiga faders.
- **Virtuell soundcheck** – en inspelad spelning spelas tillbaka till samma kanaler på SQ:n.
- **Scenbyte / tysta–öppna kanal i låten** – MIDI-händelser på spåret "SQ-styrning" som skickas till SQ:n när låten spelas (scen = bank + program change, mute = NRPN, enligt SQ MIDI Protocol). "Testa: byt scen nu" skickar direkt.
- **Faders styr REAPER** och **koppla in första gången** – steg-för-steg-hjälp (ASIO-drivrutin, 48 kHz, DAW Control / Mackie Control).

SQ5+ ger 32×32 kanaler på USB-B vid både 48 och 96 kHz. Kräver Allen & Heaths ASIO-drivrutin för ljudet och programmet MIDI Control/DAW Control för MIDI över nätverket (port 51325).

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

## Uppdatera och felsöka
- **Uppdatera:** panelen kollar själv efter nya versioner när den startar. Finns en ny visas en gul knapp *Uppdatera till x.y.z* uppe till höger – ett klick så laddas den ner och installeras (kräver att GitHub-projektet är publikt).
- **Till Claude:** knappen längst ner i panelen samlar versioner, ljudkort, tillägg, projektets spår och verktygens logg och lägger det i urklipp. Klistra in i chatten med Claude. Inga nycklar tas med.

## Utveckling
- `npm install && npm run kolla` – syntaxkontroll av Lua-skripten.
- Push till `main` bygger en test-installer (Actions → artefakter). En tagg `v0.1.0` gör en release.
