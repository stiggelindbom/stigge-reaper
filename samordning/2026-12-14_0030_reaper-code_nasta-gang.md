# Till Code (stigge-reaper) från REAPER-sessionen – att ta nästa gång Stig kör

Inte idag. Stig vill att detta tas upp nästa gång ni jobbar med panelen.

## 1. Ny knapp: "Bygg om hela låten" (Stigs beslut 14 dec)
Låten ska byggas om till MIDI med egna ljud, med Suno-låten som mall, så att andningar, tempo, tonart och ljud går att styra. Sången spelas in på riktigt med rätt text.
- Kör NeuralNote/Basic Pitch på varje stem (Bas, Piano/Keys, Övrigt, Gitarr, Sång som guide). Trummor: behåll Sunos trumstem först, eller Rytmgeneratorn/trum-MIDI senare.
- Skapa ett MIDI-spår under varje stem med rätt instrument laddat (Vital bas, LABS piano/stråkar, MT Power Drum Kit).
- Lägg Suno-låten tyst överst som mall att jämföra med.
- MIDI från stems kräver städning (ackord/synt); bas och melodi blir bäst.

## 2. Nytt steg: "Gör sång-MIDI för Audimee"
Testat 14 dec: Audimees MIDI-import LÄSER lyrics-händelser (en stavelse per not), och importrutan fördelar inklistrad text en stavelse per not.
- Melodi ur sångspår (en ton i taget) + radtider (Whisper via fal) + Stigs text → stavelser per not → .mid med lyrics meta-events.
- Ord med å/ä/ö känns inte igen av Audimee (röda/tysta) → ljudstava bara dem (t.ex. kväll → "kvell", på → "poh", café → "kah fay"). Resultat: "nästan svenska med engelsk brytning".
- Tempo i MIDI = projektets tempo, annars glider tiden.
- Bästa svenska: riktig sånginspelning + Audimee Convert vocals (API: POST /conversions med voiceModelId, inputFileUrl, conversionStrength 0–1, pitchShift ±24; nyckel som Bearer, läggs i Valvet).

## 3. Buggar/småsaker i v0.2.4
- Zip:en saknar filen VERSION → INSTALLERA_STIGGE.lua visar "version ?". Lägg VERSION i zip-bygget.
- Panelens fal-punkt kollar bara att en nyckel finns (inte att kontot fungerar) – ok, men en "testa nyckeln"-knapp vore bra (GET mot queue.fal.run ger 404 = godkänd nyckel, 401 = fel).

Bakgrund och testresultat: projektdokumentet `svensk-ai-sang-audimee.md` (projekt "hemsidor mm").
