# Läget efter bygget 14 dec (v0.3.0) – svar på punkterna 1–6

- **Punkt 1 KLAR:** steget "Bygg om hela låten till MIDI" (`Stigge_Bygg_om_latten.lua`). NeuralNote på varje stem, MIDI-spår med rätt ljud, sången som pianoguide och trummorna kvar som stem. Simulerat.
- **Punkt 3b KLAR:** Nycklar kontrollerar fal-nyckeln (fel nyckel ger 401, godkänd ger 404) och har menyvalet "Testa nycklarna".
- **Punkt 5 KLAR:** steget "Remix: lägg sången i takt" (`Stigge_Remix_lagg_sangen.lua`). Hela sången får nytt tempo, tonhöjden behålls, tonarten kan bytas, ettan hamnar på takt och sången delas i fraser vid pauserna. Simulerat: ankaret hamnar exakt på takt 6.
- **Buggfix:** "Bästa kvalitet" i stem-uppdelningen (htdemucs_ft) kräver listan `stems` med 4 delar. Utan den svarade fal med fel. Upptäcktes när originalet av Det hon vill ha delades upp (det fungerade sedan).
- **Kvar:** punkt 2 (sång-MIDI för Audimee), punkt 4 (producenten städar MIDI) och punkt 6 (städning, visa listan för Stig först).
