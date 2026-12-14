-- @description Stigge: Panelen – din låt steg för steg
-- @author Stig Lindbom
-- Ett fönster med stora knappar. Panelen tittar på projektet och visar
-- vad som är klart, vad som är nästa steg och förklarar varje steg.
-- Håll musen över ett steg för att läsa mer.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
local AI = dofile(mapp .. "/stigge_ai.lua")
local RES = r.GetResourcePath()
local EXT = "Stigge"

---------------------------------------------------------------- hjälp
local function las_fil(sokvag)
  local f = io.open(sokvag, "r")
  if not f then return "" end
  local t = f:read("*a")
  f:close()
  return t
end

local function kor_skript(fil)
  local id = r.AddRemoveReaScript(true, 0, mapp .. "/" .. fil, true)
  if id and id ~= 0 then r.Main_OnCommand(id, 0) end
end

---------------------------------------------------------------- systemkoll (görs sällan)
local system = {}
local function kolla_system()
  local vst = las_fil(RES .. "/reaper-vstplugins64.ini"):lower()
  local ini = las_fil(r.get_ini_file())
  system = {
    { namn = "SWS", ok = r.CF_GetClipboard ~= nil,
      hjalp = "SWS är ett gratis tillägg till REAPER. Med det kan telepromtern hämta låttexten direkt från urklipp (kopiera texten i Suno → klistra in). Utan SWS väljer du en .txt-fil i stället. Ladda ner på sws-extension.org." },
    { namn = "Vital", ok = vst:find("vital", 1, true) ~= nil,
      hjalp = "Vital är en gratis synt. Den används när du gör ett nytt syntspår. Ladda ner på vital.audio, installera VST3, och gör sedan Options → Preferences → Plug-ins → VST → Re-scan i REAPER." },
    { namn = "NeuralNote", ok = vst:find("neuralnote", 1, true) ~= nil,
      hjalp = "NeuralNote är ett gratis tillägg som lyssnar på ett ljudspår (t.ex. basen) och skriver ut noterna som MIDI. Sök på NeuralNote (GitHub), installera VST3 och gör Re-scan i REAPER." },
    { namn = "Claude", ok = r.GetExtState("Stigge", "claude_nyckel") ~= "", skript = "Stigge_Nycklar.lua",
      hjalp = "Claude-nyckeln gör att Claude kan användas inne i Stigge Studio. Klicka här för att klistra in den: kopiera först nyckeln i backoffice → 🔐 Valv → \"Claude API-nyckel\" → Kopiera. Den kontrolleras och sparas bara på den här datorn." },
    { namn = "fal", ok = r.GetExtState("Stigge", "fal_nyckel") ~= "", skript = "Stigge_Nycklar.lua",
      hjalp = "fal.ai-nyckeln behövs för att dela upp en låt i stems och skapa AI-andningar. Klicka här för att klistra in den (kopiera först i backoffice → 🔐 Valv). Du behöver också credits på fal.ai." },
    { namn = "iPad", skript = "Stigge_Telepromter_3_visa_iPad-adress.lua", ok = ini:find("csurf_%d+=HTTP") ~= nil and r.file_exists(RES .. "/reaper_www_root/telepromter.html"),
      hjalp = "REAPERs webbgränssnitt måste vara påslaget för att iPaden ska kunna visa texten. Det görs en gång: klicka på steget \"Koppla iPaden\" så får du instruktioner." },
  }
end

---------------------------------------------------------------- projektkoll (varje sekund)
local projekt = {}
local function kolla_projekt()
  local p = { suno = false, midi = false, vital = false, sang = false, latnamn = nil }
  for i = 0, r.CountTracks(0) - 1 do
    local spar = r.GetTrack(0, i)
    local _, namn = r.GetSetMediaTrackInfo_String(spar, "P_NAME", "", false)
    local lat = namn:match("^(.-) %(Suno%)$") or namn:match("^(.-) %(stems%)$")
    if lat then p.suno = true; p.latnamn = p.latnamn or lat end
    if namn:match("^Sång") and r.CountTrackMediaItems(spar) > 0 then p.sang = true end
    if namn == "Andningar" and r.CountTrackMediaItems(spar) > 0 then p.andningar = true end
    if namn:match("^Allt utom ") then p.plockat = true end
    if namn == "MIDI – Sångmelodi (guide)" then p.ombyggd = true end
    if namn:match("%(remix [%d%.]+ BPM%)$") then p.remix = true end
    if namn == "Refräng (sampel)" and r.CountTrackMediaItems(spar) > 0 then p.sampel = true end
    if namn == "FRAM" or namn == "MITTEN" or namn == "BAK" then p.mixad = true end
    for f = 0, r.TrackFX_GetCount(spar) - 1 do
      local _, fx = r.TrackFX_GetFXName(spar, f, "")
      if fx:match("^%w+i:") and namn:match("^MIDI") then p.vital = true end
    end
  end
  for i = 0, r.CountMediaItems(0) - 1 do
    local take = r.GetActiveTake(r.GetMediaItem(0, i))
    if take and r.TakeIsMIDI(take) then p.midi = true break end
  end
  p.rader = #G.las_rader()
  p.tider = #G.textmarkorer()
  local _, ton = r.GetProjExtState(0, EXT, "tonart")
  p.tonart = ton ~= "" and ton or nil
  p.bpm = r.Master_GetTempo()
  p.exporterad = select(2, r.GetProjExtState(0, EXT, "exporterad")) == "1"
  p.tomt = r.CountMediaItems(0) == 0
  projekt = p
end

local function ipad_ok()
  for _, s in ipairs(system) do if s.namn == "iPad-koppling" then return s.ok end end
end

---------------------------------------------------------------- stegen
local STEG = {
  { titel = "Lägg in låten",
    kort = "En Suno-WAV delas upp med AI – eller stems direkt",
    lang = "Har du bara en färdig WAV från Suno? Dra in den på ett spår, markera den och klicka – AI:n på fal.ai delar upp den – välj 4 delar (bäst kvalitet) eller 6 delar (även gitarr och piano). Ca 2–4 kr, 2–6 min. Har du redan stems från Suno? Kör i stället \"Stigge: Suno-import\" i Actions och välj en av stem-filerna.",
    klar = function(p) return p.suno end,
    skript = "Stigge_Dela_upp_i_stems.lua" },
  { titel = "Plocka ut ett instrument", valfri = true,
    kort = "Stråkar, synt, kör, blås, orgel … ur låten",
    lang = "Markera hela låten eller stemmen \"Övrigt\" och klicka. Välj instrument i menyn (eller beskriv ljudet själv) – AI:n lyfter ut just det ljudet till ett eget spår. Du får också \"allt utom\" instrumentet, om du vill ta bort det ur låten. Kostar ca 50 öre per halvminut ljud (en låt på 4 min ≈ 4–5 kr) – du ser priset innan.",
    klar = function(p) return p.plockat end,
    skript = "Stigge_Plocka_ut_instrument.lua" },
  { titel = "Bygg om hela låten till MIDI", valfri = true,
    kort = "Egna ljud på varje stem – originalet som mall",
    lang = "Efter \"Lägg in låten\": NeuralNote läggs på varje stem och ett MIDI-spår med rätt instrument skapas under (Vital, LABS …). Sången får ett pianospår som melodiguide för den som ska sjunga. Trummorna behåller stemmen. Spela låten en gång så skriver alla NeuralNote ut noterna samtidigt – dra sedan in dem på MIDI-spåren. Då kan du byta ljud, tempo och tonart och lägga andningar fritt.",
    klar = function(p) return p.ombyggd end,
    skript = "Stigge_Bygg_om_latten.lua" },
  { titel = "Remix: lägg sången i takt", valfri = true,
    kort = "Originalsången på en ny instrumental – rätt tempo",
    lang = "Lägg in remixens instrumental (t.ex. en instrumental Suno-remix) och originalets sång (ur \"Lägg in låten\"). Klicka på sången, ställ markören på ett ETT i sången och klicka här. Hela sången får remixens tempo utan att tonhöjden ändras, kan byta tonart, hamnar på takt och delas upp i fraser vid pauserna – så att du kan flytta, kopiera och loopa. Vet du inte originalets tempo: dra en tidsmarkering över 8 takter först.",
    klar = function(p) return p.remix end,
    skript = "Stigge_Remix_lagg_sangen.lua" },
  { titel = "AI-producenten", valfri = true,
    kort = "Skapa en låt, eller låt AI:n skriva bas, trummor, synt …",
    lang = "AI-producenten gör jobbet åt dig – du väljer bara vad. \"Skapa en ny låt\": skriv stil och välj text, så gör AI:n 1–3 versioner med sång (en skiss, kräver fal). \"Skriv en ny stämma\": Claude läser noterna som finns och skriver bas, trummor, synt, keys eller pad i 3 varianter som nya MIDI-spår med rätt ljud. Du ser kostnaden innan, och allt kan ångras med Ctrl+Z.",
    klar = function() return false end,
    skript = "Stigge_AI_producent.lua" },
  { titel = "Sampla refrängen från en gammal låt", valfri = true,
    kort = "Gammal refräng + ny musik och nya verser",
    lang = "Dela upp originallåten i stems (steget ovanför) så får du sången för sig. Dra en tidsmarkering över refrängen, klicka på Original-sång och klicka här. Programmet räknar ut originalets tempo från refrängens längd, sträcker den till din låts tempo utan att ändra tonhöjden, byter tonart om du vill och lägger den på jämn takt. Du får också en Suno-mall för nya verser och musik i samma tempo och tonart.",
    klar = function(p) return p.sampel end,
    skript = "Stigge_Sampla_refrang.lua" },
  { titel = "Gör MIDI av ett spår", valfri = true,
    kort = "Markera t.ex. Bas – noter + rätt ljud direkt",
    lang = "Markera en stem (t.ex. Bas, Piano eller Övrigt) och klicka. NeuralNote läggs på stemmen och ett nytt MIDI-spår med rätt instrument skapas under. Spela låten, så skriver NeuralNote ut noterna – dra dem till MIDI-spåret. Varför? Då kan du byta Sunos ljud mot ett eget, ändra noter och göra egna versioner. (Fungerar inte bra på trummor.)",
    klar = function(p) return p.midi end,
    skript = "Stigge_Ljud_till_MIDI_NeuralNote.lua" },
  { titel = "Ge MIDI-spåret rätt ljud", valfri = true,
    kort = "Bas, synt, pad, piano, stråkar, trummor …",
    lang = "Markera ett MIDI-spår och klicka. En meny visar ljudtyper – förslaget (bocken) gissas från spårets namn. Programmet laddar bästa instrumentet du har: Vital för bas/synt/pad, LABS för piano och stråkar, MT Power Drum Kit för trummor. Inget spår markerat? Då skapas ett nytt MIDI-spår.",
    klar = function(p) return p.vital end,
    skript = "Stigge_Ratt_ljud.lua" },
  { titel = "Lägg in låttexten",
    kort = "Texten som sångarna ska läsa på iPaden",
    lang = "Kopiera låttexten (t.ex. från Suno) och klicka här – eller välj en .txt-fil. Rader som [Chorus] och tomma rader hoppas över automatiskt. Texten sparas i projektet.",
    klar = function(p) return p.rader > 0 end,
    skript = "Stigge_Telepromter_1_lagg_in_text.lua" },
  { titel = "Sätt tider på texten",
    kort = "Tryck mellanslag när varje rad börjar",
    lang = "Ett fönster öppnas. Tryck ENTER för att spela låten och MELLANSLAG precis när varje rad börjar sjungas. Blev det fel? BACKSTEG ångrar. Raderna blir gula markörer i REAPER. Du behöver bara göra detta en gång per låt.",
    klar = function(p) return p.rader > 0 and p.tider >= p.rader end,
    status = function(p) if p.rader > 0 and p.tider > 0 and p.tider < p.rader then return p.tider .. " av " .. p.rader .. " rader klara" end end,
    skript = "Stigge_Telepromter_2_satt_tider.lua" },
  { titel = "Lägg in andningar", valfri = true,
    kort = "Görs automatiskt när låten läggs in – eller här",
    lang = "AI-sång (t.ex. Suno) saknar ofta andetag och låter då konstgjord. När du lägger in en låt frågar programmet om andningar ska läggas in: det lyssnar på sångspåret, hittar varje paus där sången börjar igen och lägger ett andetag i pausen – djupt efter långa pauser, kort mellan täta fraser. Ljuden skapas med AI (under 1 öre) eller – bäst – spelas in av sångaren själv. Klicka här för att göra om det eller byta ljud.",
    klar = function(p) return p.andningar end,
    skript = "Stigge_Andningar.lua" },
  { titel = "Koppla iPaden",
    kort = "Visar adressen att skriva i Safari",
    lang = "Första gången får du instruktioner för att slå på REAPERs webbgränssnitt (en gång för alltid). Sedan visas adressen du skriver i Safari på iPaden. iPad och dator måste vara på samma wifi. Tips: lägg sidan på hemskärmen.",
    klar = function() return ipad_ok() end,
    skript = "Stigge_Telepromter_3_visa_iPad-adress.lua" },
  { titel = "Spela in sång",
    kort = "Nytt sångspår – redo att trycka Record",
    lang = "Skapar ett sångspår kopplat till mikrofonen (ingång 1). Tryck sedan Ctrl+R (eller den röda knappen) för att spela in och mellanslag för att stoppa. Varje ny tagning hamnar ovanpå – du väljer bästa senare. Använd hörlurar så att låten inte läcker in i mikrofonen.",
    klar = function(p) return p.sang end,
    skript = "Stigge_Spela_in_sang.lua" },
  { titel = "Snabbmix", valfri = true,
    kort = "Fram / Mitten / Bak + automatisk nivåbalans",
    lang = "Samma tänk som sonible smart:chain, gratis: spåren sorteras i Fram (sång), Mitten (bas, trummor, instrument) och Bak (kör, pad, effekter). Varje grupp får ett eget samlingsspår – tre reglage styr hela ljudbilden. Programmet lyssnar igenom varje spår och ställer volymen så att sången (eller kompet) hörs bäst. Har du smart:chain installerat läggs den på varje spår. Ctrl+Z ångrar.",
    klar = function(p) return p.mixad end,
    skript = "Stigge_Snabbmix.lua" },
  { titel = "Exportera färdig låt",
    kort = "Spara som WAV/MP3",
    lang = "Öppnar REAPERs exportfönster med förklaring av vad du ska välja. WAV är bäst för master och Spotify-utgivning, MP3 för att lyssna i bilen eller spela som DJ.",
    klar = function(p) return p.exporterad end,
    skript = "Stigge_Exportera.lua" },
}

---------------------------------------------------------------- uppdateringar
-- Kollar GitHub efter en nyare version (en gång när panelen startar) och
-- uppdaterar med ett klick: laddar ner zip-filen, packar upp och installerar.
local REPO = "stiggelindbom/stigge-reaper"
local min_version = (function()
  local f = io.open(mapp .. "/version.txt")
  if not f then return "0" end
  local v = (f:read("*l") or "0"):match("^%s*(.-)%s*$")
  f:close()
  return v
end)()

local function nyare(a, b) -- är a nyare än b? ("0.1.10" > "0.1.9")
  local x, y = {}, {}
  for n in a:gmatch("%d+") do x[#x + 1] = tonumber(n) end
  for n in b:gmatch("%d+") do y[#y + 1] = tonumber(n) end
  for i = 1, math.max(#x, #y) do
    local p, q = x[i] or 0, y[i] or 0
    if p ~= q then return p > q end
  end
  return false
end

local uppd = { steg = "kollar", jobb = nil, version = nil, zip = nil, text = nil }
local function sok_uppdatering()
  os.remove(G.TMP .. "/uppdatering-koll.ut")
  uppd.steg = "kollar"
  uppd.jobb = G.starta("uppdatering-koll", {
    'curl.exe -sS -L --max-time 20 -H "Accept: application/vnd.github+json" "https://api.github.com/repos/' .. REPO ..
    '/releases/latest" -o "' .. G.win(G.TMP .. "/uppdatering-koll.ut") .. '"' })
end
sok_uppdatering()

local starta_uppdatering
local function uppdatering_tick()
  if uppd.jobb and not G.klart(uppd.jobb) then return end
  if uppd.steg == "kollar" then
    uppd.jobb = nil
    local data = G.json(G.las(G.TMP .. "/uppdatering-koll.ut") or "")
    if type(data) ~= "table" or not data.tag_name then
      uppd.steg = "privat" -- inget svar (t.ex. privat projekt eller inget nät)
      if uppd.manuell then
        uppd.manuell = false
        r.ShowMessageBox("Kunde inte nå GitHub för att söka nya versioner.\n\n" ..
          "Antingen saknas internet, eller så är projektet stigge-reaper på GitHub privat – då kan REAPER inte se versionerna.\n\n" ..
          "Tills vidare: ladda ner senaste zip-filen från github.com/stiggelindbom/stigge-reaper/releases och kör INSTALLERA_STIGGE.lua.",
          "Sök uppdatering", 0)
      end
      return
    end
    local v = data.tag_name:gsub("^v", "")
    for _, a in ipairs(data.assets or {}) do
      if type(a.name) == "string" and a.name:match("%.zip$") then uppd.zip = a.browser_download_url end
    end
    if uppd.zip and nyare(v, min_version) then uppd.version, uppd.steg = v, "finns" else uppd.steg = "senaste" end
    if uppd.manuell and uppd.steg == "senaste" then
      uppd.manuell = false
      r.ShowMessageBox("Du har redan den senaste versionen (" .. min_version .. ").", "Stigge Studio", 0)
    elseif uppd.manuell and uppd.steg == "finns" then
      uppd.manuell = false
      if r.ShowMessageBox("Version " .. uppd.version .. " finns (du har " .. min_version .. ").\n\nUppdatera nu? Panelen startar om av sig själv.", "Stigge Studio", 1) == 1 then
        starta_uppdatering()
      end
    end
  elseif uppd.steg == "laddar" then
    uppd.jobb = nil
    local inst = G.TMP .. "/uppdatering/Stigge-verktyg-for-REAPER-" .. uppd.version .. "/INSTALLERA_STIGGE.lua"
    if not r.file_exists(inst) then
      uppd.steg = "finns"
      r.ShowMessageBox("Uppdateringen kunde inte laddas ner. Försök igen om en stund – eller ladda ner zip-filen själv från GitHub.", "Stigge Studio", 0)
      return
    end
    -- Installationen körs som egen åtgärd ett ögonblick efter att panelen stängts – sedan öppnas den nya panelen
    r.SetExtState(EXT, "uppdatering_pagar", "1", false)
    local id = r.AddRemoveReaScript(true, 0, inst, true)
    uppd.steg = "installerar"
    if id and id ~= 0 then r.Main_OnCommand(id, 0) end
  end
end

starta_uppdatering = function()
  local zip = G.TMP .. "/uppdatering.zip"
  local ut = G.TMP .. "/uppdatering"
  uppd.steg = "laddar"
  uppd.jobb = G.starta("uppdatering-ladda", {
    'if exist "' .. G.win(ut) .. '" rmdir /s /q "' .. G.win(ut) .. '"',
    'mkdir "' .. G.win(ut) .. '"',
    'curl.exe -sS -L -f --max-time 120 -o "' .. G.win(zip) .. '" "' .. uppd.zip .. '"',
    'tar.exe -xf "' .. G.win(zip) .. '" -C "' .. G.win(ut) .. '"',
  })
end

local hantera_filer -- definieras under "dra och släpp"

---------------------------------------------------------------- ritning
local function farg(hex, a)
  gfx.set(((hex >> 16) & 255) / 255, ((hex >> 8) & 255) / 255, (hex & 255) / 255, a or 1)
end
local function font(n) gfx.setfont(n) end
gfx.setfont(1, "Segoe UI", 26, string.byte("b"))
gfx.setfont(2, "Segoe UI", 19, string.byte("b"))
gfx.setfont(3, "Segoe UI", 15)
gfx.setfont(4, "Segoe UI", 16)

local function text(t, x, y) gfx.x, gfx.y = x, y; gfx.drawstr(t) end

local function radbryt(t, x, y, bredd, radh)
  local rad = ""
  for ord in t:gmatch("%S+") do
    local prov = rad == "" and ord or (rad .. " " .. ord)
    if gfx.measurestr(prov) > bredd and rad ~= "" then
      text(rad, x, y); y = y + radh; rad = ord
    else rad = prov end
  end
  if rad ~= "" then text(rad, x, y); y = y + radh end
  return y
end

local function bock(cx, cy)
  farg(0x2fbf5a); gfx.circle(cx, cy, 11, 1, 1)
  farg(0xffffff)
  for d = -1, 1 do
    gfx.line(cx - 5, cy + d, cx - 1, cy + 4 + d, 1)
    gfx.line(cx - 1, cy + 4 + d, cx + 6, cy - 4 + d, 1)
  end
end

local mus = { x = 0, y = 0, ner = false, klick = false }
local function inom(x, y, w, h) return mus.x >= x and mus.x < x + w and mus.y >= y and mus.y < y + h end

local function knapp(etikett, x, y, w, h, betona)
  local over = inom(x, y, w, h)
  farg(betona and (over and 0xffd54a or 0xf5c518) or (over and 0x4a4a58 or 0x383844))
  gfx.rect(x, y, w, h, 1)
  font(4); farg(betona and 0x111111 or 0xffffff)
  local tw, th = gfx.measurestr(etikett)
  text(etikett, x + (w - tw) / 2, y + (h - th) / 2)
  return over and mus.klick
end

local hjalptext, oppna_vid_start = nil, r.GetExtState(EXT, "oppna_vid_start") ~= "0"

local function rita()
  local W = gfx.w
  farg(0x15151b); gfx.rect(0, 0, W, gfx.h, 1)
  hjalptext = nil
  if inom(W - 326, gfx.h - 38, 100, 26) then
    hjalptext = "Till Claude: samlar ihop versioner, ljudkort, tillägg, projektets spår och verktygens logg och lägger det i urklipp. Klistra in i chatten med Claude (Ctrl+V) – då ser Claude exakt hur det ser ut hos dig. Inga nycklar tas med."
  end
  if inom(W - 216, gfx.h - 38, 90, 26) then
    hjalptext = "SQ5+-bryggan: spela in hela spelningen från mixern (en kanal per spår), spela backing/stems genom SQ:n på egna kanaler, virtuell soundcheck, och scenbyten/mute som byts automatiskt på rätt ställe i låten."
  end

  -- Rubrik och låtinfo
  font(1); farg(0xffffff); text("Stigge Studio", 20, 14)
  font(3); farg(0x9a9aa8)
  local info = (projekt.latnamn or "Ingen låt ännu – dra in en WAV/MP3 här i panelen") ..
    string.format("   ·   %g BPM", math.floor(projekt.bpm * 10 + 0.5) / 10) ..
    (projekt.tonart and ("   ·   " .. projekt.tonart) or "")
  text(info, 20, 48)

  -- Fråga Claude
  if knapp("Fråga Claude", W - 340, 14, 130, 30) then kor_skript("Stigge_Fraga_Claude.lua") end
  if inom(W - 340, 14, 130, 30) then
    hjalptext = "Fråga Claude: ett chattfönster där du skriver på svenska. Claude ser projektets spår, tempo, tonart och låttext och hjälper med nya verser i samma rytm, Suno-prompter, mixråd och frågor om REAPER. Kräver Claude-nyckeln (punkten Claude i systemkollen). En fråga kostar oftast några tiotals öre."
  end

  -- Uppdatering: gul knapp uppe till höger när en ny version finns
  if uppd.steg == "finns" or uppd.steg == "laddar" then
    local etikett = uppd.steg == "laddar" and "Uppdaterar …" or ("Uppdatera till " .. uppd.version)
    if knapp(etikett, W - 196, 14, 176, 30, true) and uppd.steg == "finns" then starta_uppdatering() end
    if inom(W - 196, 14, 176, 30) then
      hjalptext = "En ny version av Stigge-verktygen finns (" .. uppd.version .. ", du har " .. min_version .. "). Klicka så laddas den ner och installeras – panelen startar om av sig själv."
    end
  else
    local etikett = uppd.steg == "kollar" and "Söker …" or "Sök uppdatering"
    if knapp(etikett, W - 196, 14, 176, 30) and uppd.steg ~= "kollar" then
      uppd.manuell = true
      sok_uppdatering()
    end
    if inom(W - 196, 14, 176, 30) then
      hjalptext = "Sök uppdatering: kollar om det finns en nyare version av Stigge-verktygen. Finns det, laddas den ner och installeras med ett klick – panelen startar om av sig själv. Du har version " .. min_version .. "."
    end
    font(3); farg(0x6a6a78)
    local vt = "v" .. min_version .. (uppd.steg == "senaste" and "  ✓ senaste" or "")
    local tw = gfx.measurestr(vt)
    text(vt, W - tw - 20, 50)
  end

  -- Hitta nästa steg (första ej klara som inte är valfritt)
  local nasta
  for i, s in ipairs(STEG) do
    if not s.valfri and not s.klar(projekt) then nasta = i break end
  end

  local y = 80
  local RH = 50
  for i, s in ipairs(STEG) do
    local klar = s.klar(projekt)
    local ar_nasta = i == nasta
    if ar_nasta then farg(0x2a2614); gfx.rect(10, y, W - 20, RH - 6, 1); farg(0xf5c518); gfx.rect(10, y, 4, RH - 6, 1) end
    if inom(10, y, W - 20, RH - 6) then
      hjalptext = s.lang
      if not ar_nasta then farg(0x1f1f28); gfx.rect(10, y, W - 20, RH - 6, 1) end
    end

    local cy = y + (RH - 6) / 2
    if klar then bock(36, cy)
    else
      farg(ar_nasta and 0xf5c518 or 0x555566); gfx.circle(36, cy, 11, 0, 1)
      font(3); local nr = tostring(i); local tw, th = gfx.measurestr(nr); text(nr, 36 - tw / 2, cy - th / 2)
    end

    font(2); farg(klar and 0x9a9aa8 or 0xffffff)
    text(s.titel .. (s.valfri and "  (valfritt)" or ""), 58, y + 4)
    font(3); farg(ar_nasta and 0xf5d36a or 0x8a8a98)
    local under = (s.status and s.status(projekt)) or (ar_nasta and ("Nästa steg: " .. s.kort)) or s.kort
    text(under, 58, y + 25)

    if knapp(klar and "Igen" or "Kör", W - 96, y + 8, 76, RH - 22, ar_nasta) then
      kor_skript(s.skript)
    end
    y = y + RH
  end

  -- Kostnadsraden (liten och grå). Hovra = de 10 senaste körningarna. Klicka = skriv in saldo.
  y = y + 4
  do
    local delar = {}
    for _, t in ipairs({ { "fal", "fal" }, { "claude", "Claude" } }) do
      local senaste, manad, saldo = AI.kostnadsinfo(t[1])
      if senaste > 0 or manad > 0 or saldo then
        delar[#delar + 1] = t[2] .. ": senaste " .. AI.kr(senaste) .. " · månaden " .. AI.kr(manad) ..
          (saldo and (" · saldo ≈ $" .. string.format("%.2f", saldo)) or "")
      end
    end
    local rad = #delar > 0 and ("Kostnad – " .. table.concat(delar, "   |   ")) or "Kostnad: inga AI-körningar ännu"
    font(3); farg(0x6a6a78); text(rad, 20, y)
    if inom(14, y - 2, W - 28, 20) then
      local l = AI.kostnadslogg()
      local t = { "De senaste AI-körningarna:" }
      for _, k in ipairs(l) do t[#t + 1] = (k.d or "") .. "  " .. (k.s or "") .. "  " .. AI.kr(k.kr) end
      if #l == 0 then t[#t + 1] = "(inga ännu)" end
      t[#t + 1] = "– Klicka på raden för att skriva in ditt saldo hos fal eller Claude, så räknas det ner."
      hjalptext = table.concat(t, "   ·   ")
      if mus.klick then
        gfx.x, gfx.y = mus.x, mus.y
        local v = gfx.showmenu("#Skriv in saldo (står under Billing på webbsidan)|fal.ai – saldo i dollar …|Claude – saldo i dollar …")
        local tj = v == 2 and "fal" or (v == 3 and "claude" or nil)
        if tj then
          local ok, svar = r.GetUserInputs("Saldo " .. (tj == "fal" and "fal.ai" or "Claude"), 1, "Saldo i dollar (t.ex. 9.62),extrawidth=60", "")
          local usd = ok and tonumber((svar:gsub(",", ".")))
          if usd then AI.satt_saldo(tj, usd) end
        end
      end
    end
    y = y + 22
  end

  -- Systemkoll
  font(3); farg(0x9a9aa8); text("Systemkoll:", 20, y)
  local x = 105
  for _, s in ipairs(system) do
    local tw = gfx.measurestr(s.namn)
    farg(s.ok and 0x2fbf5a or 0xe0503a); gfx.circle(x + 5, y + 9, 5, 1, 1)
    farg(s.ok and 0xbbbbc5 or 0xffffff); text(s.namn, x + 14, y)
    if inom(x, y - 2, tw + 18, 22) then
      hjalptext = (s.ok and "✓ Klart. " or "Saknas. ") .. s.hjalp
      if s.skript and mus.klick then kor_skript(s.skript); kolla_system() end
    end
    x = x + tw + 30
  end
  y = y + 30

  -- Hjälprutan
  local hy = y
  farg(0x20202a); gfx.rect(10, hy, W - 20, gfx.h - hy - 50, 1)
  if projekt.tomt and not hjalptext then
    -- Stor, tydlig släppyta: streckad ram, pil och text
    local bx, by, bw, bh = 24, hy + 12, W - 48, gfx.h - hy - 74
    local over = inom(bx, by, bw, bh)
    farg(over and 0x2a2614 or 0x1c1c24); gfx.rect(bx, by, bw, bh, 1)
    farg(0xf5c518)
    for x = bx, bx + bw - 12, 18 do gfx.line(x, by, x + 9, by, 1); gfx.line(x, by + bh, x + 9, by + bh, 1) end
    for yy = by, by + bh - 12, 18 do gfx.line(bx, yy, bx, yy + 9, 1); gfx.line(bx + bw, yy, bx + bw, yy + 9, 1) end
    local cx, cy = bx + bw / 2, by + bh / 2 - 26
    for d = -2, 2 do gfx.line(cx + d, cy - 22, cx + d, cy + 6, 1) end -- pil ner
    gfx.triangle(cx - 12, cy + 2, cx + 12, cy + 2, cx, cy + 16)
    font(2); farg(0xffffff)
    local t1 = "Dra in din låt hit (WAV eller MP3)"
    local tw = gfx.measurestr(t1); text(t1, cx - tw / 2, cy + 26)
    font(3); farg(0xbbbbc5)
    local t2 = "från Utforskaren – eller klicka här för att välja fil"
    tw = gfx.measurestr(t2); text(t2, cx - tw / 2, cy + 54)
    if over and mus.klick then
      local ok, fil = r.GetUserFileNameForRead("", "Välj låten (WAV/MP3) eller en Suno-stem", "*.wav;*.mp3;*.flac;*.aif;*.aiff;*.ogg;*.m4a")
      if ok and fil ~= "" then hantera_filer({ fil }) end
    end
  else
  font(4); farg(0xd8d8e0)
  radbryt(hjalptext or "Håll musen över ett steg för att läsa vad det gör och varför. Det gula steget är det du borde göra härnäst. Steg med bock är klara – du kan alltid köra dem igen.", 22, hy + 10, W - 44, 21)
  end

  -- Fot
  local fy = gfx.h - 38
  farg(0x9a9aa8); gfx.rect(20, fy + 4, 16, 16, 0)
  if oppna_vid_start then farg(0xf5c518); gfx.rect(23, fy + 7, 10, 10, 1) end
  font(3); farg(0xbbbbc5); text("Öppna panelen när REAPER startar", 44, fy + 3)
  if mus.klick and inom(18, fy, 260, 24) then
    oppna_vid_start = not oppna_vid_start
    r.SetExtState(EXT, "oppna_vid_start", oppna_vid_start and "1" or "0", true)
  end
  if knapp("Till Claude", W - 326, fy, 100, 26) then kor_skript("Stigge_Rapport_till_Claude.lua") end
  if knapp("SQ5+", W - 216, fy, 90, 26) then kor_skript("Stigge_SQ5.lua") end
  if knapp(gfx.dock(-1) & 1 == 1 and "Flytande" or "Docka", W - 116, fy, 96, 26) then
    gfx.dock(gfx.dock(-1) & 1 == 1 and 0 or 1)
  end

  gfx.update()
end

---------------------------------------------------------------- start
local dock = tonumber(r.GetExtState(EXT, "panel_dock")) or 0
gfx.init("Stigge Studio", 640, 1080, dock)
kolla_system()
kolla_projekt()

local senast, senast_system = 0, r.time_precise()
---------------------------------------------------------------- dra och släpp
local LJUDFIL = { wav = true, mp3 = true, flac = true, aif = true, aiff = true, ogg = true, m4a = true }

local function lagg_in_fil(fil)
  r.Undo_BeginBlock()
  local index = r.CountTracks(0)
  r.InsertTrackAtIndex(index, true)
  local spar = r.GetTrack(0, index)
  local namn = (fil:match("([^/\\]+)$") or fil):gsub("%.[^.]+$", "")
  r.GetSetMediaTrackInfo_String(spar, "P_NAME", namn, true)
  r.SetOnlyTrackSelected(spar)
  r.Main_OnCommand(40914, 0) -- senast rört spår
  r.Main_OnCommand(40289, 0) -- avmarkera alla klipp
  r.SetEditCurPos(0, false, false)
  r.InsertMedia(fil, 0)
  local item = r.GetTrackMediaItem(spar, 0)
  if item then r.SetMediaItemSelected(item, true) end
  r.SetEditCurPos(0, false, false)
  r.Undo_EndBlock("Stigge: lägg in " .. namn, -1)
  r.UpdateArrange()
  return item
end

local function slappta_filer()
  local filer, i = {}, 0
  while true do
    local ok, f = gfx.getdropfile(i)
    if not ok or not f or f == "" then break end
    local ext = (f:match("%.([^.]+)$") or ""):lower()
    if LJUDFIL[ext] then filer[#filer + 1] = f end
    i = i + 1
  end
  if i == 0 then return end
  gfx.getdropfile(-1) -- töm listan
  hantera_filer(filer)
end

hantera_filer = function(filer)
  if #filer == 0 then
    r.ShowMessageBox("Det där var ingen ljudfil. Dra in en WAV, MP3, FLAC eller AIFF.", "Stigge Studio", 0)
    return
  end

  if #filer > 1 then
    -- Flera filer = stems: lägg in hela mappen med Suno-importen
    r.SetExtState(EXT, "suno_import_fil", filer[1], false)
    kor_skript("Stigge_Suno-import.lua")
    return
  end

  -- Menyn visas i panelens eget fönster (G.meny skulle stänga panelen)
  gfx.x, gfx.y = gfx.mouse_x, gfx.mouse_y
  local val = gfx.showmenu(table.concat({
    "#Vad är " .. (filer[1]:match("([^/\\]+)$") or "filen") .. "?",
    "Hela låten – dela upp den i stems med AI (fal)",
    "En stem från Suno – lägg in alla stems i samma mapp",
    "Hela låten – bara lägg in den som den är",
  }, "|"))
  if val == 2 then
    if lagg_in_fil(filer[1]) then kor_skript("Stigge_Dela_upp_i_stems.lua") end
  elseif val == 3 then
    r.SetExtState(EXT, "suno_import_fil", filer[1], false)
    kor_skript("Stigge_Suno-import.lua")
  elseif val == 4 then
    lagg_in_fil(filer[1])
  end
end

local function loop()
  local c = gfx.getchar()
  if c < 0 or c == 27 then
    r.SetExtState(EXT, "panel_dock", tostring(gfx.dock(-1)), true)
    gfx.quit()
    return
  end
  local nu = r.time_precise()
  if nu - senast > 0.8 then kolla_projekt(); senast = nu end
  if nu - senast_system > 10 then kolla_system(); senast_system = nu end

  slappta_filer()
  uppdatering_tick()
  if uppd.steg == "installerar" then gfx.quit() return end -- nya panelen öppnas av installationen
  mus.x, mus.y = gfx.mouse_x, gfx.mouse_y
  local ner = gfx.mouse_cap & 1 == 1
  mus.klick = ner and not mus.ner
  mus.ner = ner
  local ok, fel = xpcall(rita, debug.traceback)
  if not ok then
    G.logg("Panelen kraschade: " .. tostring(fel))
    gfx.quit()
    r.ShowMessageBox("Oj – panelen stötte på ett fel och stängdes.\n\nTryck på \"Till Claude\" (Actions → Stigge: Rapport till Claude) och klistra in rapporten i chatten, så rättar Claude felet.", "Stigge Studio", 0)
    return
  end
  r.defer(loop)
end

r.atexit(function() r.SetExtState(EXT, "panel_dock", tostring(gfx.dock(-1)), true) end)
loop()
