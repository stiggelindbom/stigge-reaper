-- @description Stigge: Plocka ut ett instrument ur låten (stråkar, synt, kör, blås …) med AI
-- @author Stig Lindbom
-- Markera ett ljudklipp (hela låten eller t.ex. stemmen "Övrigt") och kör.
-- Välj instrument i menyn – AI:n (SAM Audio via fal) lyfter ut just det ljudet.
-- Resultatet läggs på ett nytt spår under, exakt i linje. "Allt utom" läggs tyst under det.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local AI = dofile(mapp .. "/stigge_ai.lua")
local G = AI.G
local RUBRIK = "Plocka ut ett instrument"

if not AI.nyckel("fal") then
  if r.ShowMessageBox("För att plocka ut instrument behövs fal-nyckeln.\n\nTryck OK för att klistra in den (kopiera den först i backoffice → 🔐 Valv).", RUBRIK, 1) == 1 then
    G.kor_skript("Stigge_Nycklar.lua")
  end
  return
end

---------------------------------------------------------------- 1. Vilket ljud?
local item = r.GetSelectedMediaItem(0, 0)
local take = item and r.GetActiveTake(item)
if not take or r.TakeIsMIDI(take) then
  r.ShowMessageBox(
    "Så plockar du ut ett instrument:\n\n" ..
    "1. Klicka på ett ljudklipp på tidslinjen – hela låten, eller en stem som \"Övrigt\" (där hamnar stråkar, synt, blås och kör).\n" ..
    "2. Klicka på steget igen och välj instrument.\n\n" ..
    "Tips: börja med \"Övrigt\" om låten redan är uppdelad – då blir resultatet renare.", RUBRIK, 0)
  return
end
local kalla = r.GetMediaItemTake_Source(take)
local foralder = r.GetMediaSourceParent(kalla)
if foralder then kalla = foralder end
local fil = r.GetMediaSourceFileName(kalla, "")
if fil == "" or not r.file_exists(fil) then
  r.ShowMessageBox("Klippet har ingen ljudfil på disken (det kan vara inspelat men inte sparat). Spara projektet och försök igen.", RUBRIK, 0)
  return
end
local langd = r.GetMediaSourceLength(kalla)
local start = r.GetMediaItemInfo_Value(item, "D_POSITION") - r.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS")
local kallspar = r.GetMediaItem_Track(item)
local _, kallnamn = r.GetSetMediaTrackInfo_String(kallspar, "P_NAME", "", false)

---------------------------------------------------------------- 2. Vilket instrument?
local VAL = {
  { "Stråkar (fioler, cello)", "string section, violins and cellos" },
  { "Synt", "synthesizer" },
  { "Kör / bakgrundssång", "backing vocals and choir" },
  { "Huvudsång", "lead vocals" },
  { "Blås (trumpet, saxofon)", "brass section, trumpet and saxophone" },
  { "Akustisk gitarr", "acoustic guitar" },
  { "Elgitarr", "electric guitar" },
  { "Piano", "piano playing" },
  { "Orgel", "organ" },
  { "Dragspel", "accordion" },
  { "Slagverk (tamburin, shaker)", "percussion, tambourine and shaker" },
  { "Bas", "bass guitar" },
  { "Trummor", "drum kit" },
}
local menyrader = { "#Vilket instrument vill du plocka ut?" }
for _, v in ipairs(VAL) do menyrader[#menyrader + 1] = v[1] end
menyrader[#menyrader + 1] = "Eget – beskriv ljudet själv …"
local val = G.meny(menyrader)
if val < 2 then return end
local namn, beskrivning
if VAL[val - 1] then
  namn, beskrivning = VAL[val - 1][1]:gsub("%s*%(.*%)", ""), VAL[val - 1][2]
else
  local ok, svar = r.GetUserInputs(RUBRIK, 2,
    "Namn på spåret (svenska)|Beskriv ljudet på engelska (t.ex. flute, female backing vocals)|extrawidth=260|separator=|",
    "|")
  if not ok then return end
  namn, beskrivning = svar:match("^(.-)|(.*)$")
  namn, beskrivning = (namn or ""):match("^%s*(.-)%s*$"), (beskrivning or ""):match("^%s*(.-)%s*$")
  if beskrivning == "" then r.ShowMessageBox("Skriv en beskrivning av ljudet, t.ex. \"flute\" eller \"hammond organ\".", RUBRIK, 0) return end
  if namn == "" then namn = beskrivning end
end

---------------------------------------------------------------- 3. Pris och start
local kr = AI.pris("plocka", { langd_s = langd })
if r.ShowMessageBox(string.format(
    "Plocka ut: %s\nUr: %s (%d:%02d)\n\n" ..
    "AI:n (SAM Audio på fal.ai) lyssnar efter ljudet och lyfter ut det.\n\n" ..
    "Kostnad: ca %s (dras från dina fal-credits)\nTid: ca 1–5 minuter. Du kan jobba vidare under tiden.\n\n" ..
    "Du får två spår: instrumentet, och \"allt utom\" (tyst) – bra om du vill ta bort instrumentet ur låten.\n\nStarta?",
    namn, kallnamn ~= "" and kallnamn or fil:match("([^/\\]+)$"), math.floor(langd / 60), math.floor(langd % 60), AI.kr(kr)),
    RUBRIK, 1) ~= 1 then return end

local jobb, fel = AI.starta("plocka", { ljud = fil, text = beskrivning, namn = namn, langd_s = langd }, {})
if not jobb then r.ShowMessageBox("Kunde inte starta: " .. tostring(fel), RUBRIK, 0) return end

---------------------------------------------------------------- 4. Resultatet → nya spår under källan
AI.vanta(jobb, "Plockar ut " .. namn:lower() .. " …", function(res)
  if not res.instrument then r.ShowMessageBox("AI:n gav inget ljud tillbaka. Försök igen, eller beskriv ljudet på ett annat sätt.", RUBRIK, 0) return end
  r.Undo_BeginBlock()
  r.PreventUIRefresh(1)
  local index = math.floor(r.GetMediaTrackInfo_Value(kallspar, "IP_TRACKNUMBER"))
  local djup = r.GetMediaTrackInfo_Value(kallspar, "I_FOLDERDEPTH")
  local spar = {}
  local filer = { { res.instrument, namn, { 230, 150, 60 } } }
  if res.resten then filer[2] = { res.resten, "Allt utom " .. namn:lower(), { 110, 110, 125 } } end
  for i, f in ipairs(filer) do
    r.InsertTrackAtIndex(index + i - 1, true)
    local t = r.GetTrack(0, index + i - 1)
    r.GetSetMediaTrackInfo_String(t, "P_NAME", f[2], true)
    r.SetTrackColor(t, r.ColorToNative(f[3][1], f[3][2], f[3][3]))
    if i == 2 then r.SetMediaTrackInfo_Value(t, "B_MUTE", 1) end
    r.SetOnlyTrackSelected(t)
    r.Main_OnCommand(40914, 0)
    r.SetEditCurPos(start, false, false)
    r.InsertMedia(f[1], 0)
    spar[i] = t
  end
  -- Låg källan sist i en mapp flyttas mappslutet till det sista nya spåret
  if djup < 0 then
    r.SetMediaTrackInfo_Value(kallspar, "I_FOLDERDEPTH", 0)
    r.SetMediaTrackInfo_Value(spar[#spar], "I_FOLDERDEPTH", djup)
  end
  r.SetOnlyTrackSelected(spar[1])
  r.PreventUIRefresh(-1)
  r.TrackList_AdjustWindows(false)
  r.UpdateArrange()
  r.Undo_EndBlock("Stigge: plocka ut " .. namn:lower(), -1)
  r.ShowMessageBox(
    "Klart! \"" .. namn .. "\" ligger på ett nytt spår under \"" .. (kallnamn ~= "" and kallnamn or "källan") .. "\".\n\n" ..
    "• Lyssna: tryck S (solo) på det nya spåret.\n" ..
    (res.resten and "• Ta bort instrumentet ur låten: tysta källan och slå på \"Allt utom " .. namn:lower() .. "\".\n" or "") ..
    "• Blev det tomt eller fel ljud? Ctrl+Z och prova \"Eget\" med en annan beskrivning.\n\n" ..
    "Kostade ca " .. AI.kr(res.kostnad_kr) .. ".", RUBRIK, 0)
end)
