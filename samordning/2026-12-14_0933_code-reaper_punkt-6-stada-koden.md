# Punkt 6 från Stig (14 dec): städa programkoden när vi ändå bygger

Hör ihop med punkt 1–5 (filerna från 14 dec). Görs i samband med nästa bygge.

Stig: "Sånt som vi har förkastat behöver inte ligga kvar."

## Kandidater att ta bort (visa listan för Stig och få ja innan något tas bort)
- **.exe-installationen** (Inno Setup, `installer/stigge.iss` + exe-steget i `bygg.yml`): Windows blockerar den på Stigs dator (fel 4551). Zip + INSTALLERA_STIGGE.lua och knappen Sök uppdatering räcker.
- **"Byt ord i sången"** (`Stigge_AI_Byt_ord.lua`, ACE-Step lyrics-läge i `motor_fal_ace_step_a2a.lua`): testades 13 dec på **hela låten** ("Ny text v1/v2 (AI, hela låten)") och lät dåligt. Det är fel sätt att använda den. **Gör ett rättvist test först:** en rad (5–20 s) på Original-sång, sedan Audimee Convert vocals. Ta bort bara om det också låter dåligt.
- **"Skapa låt" (ACE-Step generate)** har troligen aldrig testats på riktigt.
- **"Skapa låt" med ACE-Step** (`Stigge_AI_Skapa_lat.lua`, `motor_fal_ace_step.lua`): ger enligt fal bara skisskvalitet och Suno gör låtarna. Fråga Stig, gärna efter ett snabbt test (ca 0,1 kr för 30 s).
- **Oanvända lägen** i `stigge_ai.lua` (continue/listen/transform pekar på motorer som inte finns) och gamla hjälptexter i panelen.
- ElevenLabs testades men byggdes aldrig in, så det finns inget att ta bort.

## Behåll
- Whisper (`motor_fal_whisper.lua`, gratis): behövs för radtider i sång-MIDI för Audimee.
- Stem-uppdelning, Plocka ut instrument, NeuralNote, Rätt ljud, Rytmgenerator, Snabbmix, telepromter, SQ5, Fråga Claude.

## Sedan
Kör `npm run kolla`, testa panelen och höj VERSION.
