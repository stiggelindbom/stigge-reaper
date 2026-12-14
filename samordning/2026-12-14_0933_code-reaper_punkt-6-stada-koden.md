# Punkt 6 från Stig (14 dec): städa programkoden när vi ändå bygger

Hör ihop med punkt 1–5 (filerna från 14 dec). Görs i samband med nästa bygge.

Stig: "Sånt som vi har förkastat behöver inte ligga kvar."

## Kandidater att ta bort (visa listan för Stig och få ja innan något tas bort)
- **.exe-installationen** (Inno Setup, `installer/stigge.iss` + exe-steget i `bygg.yml`): Windows blockerar den på Stigs dator (fel 4551). Zip + INSTALLERA_STIGGE.lua och knappen Sök uppdatering räcker.
- **"Byt ord i sången"** (`Stigge_AI_Byt_ord.lua`, ACE-Step lyrics-läge i `motor_fal_ace_step_a2a.lua`): lät dåligt. Behåll bara om Audimee-kedjan behöver den.
- **"Skapa låt" med ACE-Step** (`Stigge_AI_Skapa_lat.lua`, `motor_fal_ace_step.lua`): bara skisskvalitet, Suno gör låtarna. Fråga Stig.
- **Oanvända lägen** i `stigge_ai.lua` (continue/listen/transform pekar på motorer som inte finns) och gamla hjälptexter i panelen.
- ElevenLabs testades men byggdes aldrig in, så det finns inget att ta bort.

## Behåll
- Whisper (`motor_fal_whisper.lua`, gratis): behövs för radtider i sång-MIDI för Audimee.
- Stem-uppdelning, Plocka ut instrument, NeuralNote, Rätt ljud, Rytmgenerator, Snabbmix, telepromter, SQ5, Fråga Claude.

## Sedan
Kör `npm run kolla`, testa panelen och höj VERSION.
