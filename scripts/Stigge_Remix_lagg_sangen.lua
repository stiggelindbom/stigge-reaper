-- @description Stigge: Remix – lägg originalsången i takt på en ny instrumental
-- @author Stig Lindbom
-- 1. Lägg remixens instrumental (t.ex. från Suno) i projektet och ställ projektets tempo efter den.
-- 2. Klicka på acapellan (t.ex. "Sång" ur originalet efter "Lägg in låten").
-- 3. Ställ markören på ett "ETT" i sången – helst där första raden börjar på en taktstart.
-- 4. Kör. Hela sången får remixens tempo (tonhöjden behålls), kan byta tonart,
--    hamnar med "ettan" på närmaste taktstart och delas upp i fraser vid pauserna.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
local EXT = "Stigge"
local RUBRIK = "Remix – lägg sången i takt"

---------------------------------------------------------------- 1. Vilken sång?
local item = r.GetSelectedMediaItem(0, 0)
local take = item and r.GetActiveTake(item)
if not take or r.TakeIsMIDI(take) then
  r.ShowMessageBox(
    "Så lägger du originalsången på en remix:\n\n" ..
    "1. Lägg in remixens instrumental (t.ex. en instrumental Suno-remix) och ställ projektets tempo efter den.\n" ..
    "2. Dela upp originallåten (\"Lägg in låten\") så att du får sången för sig.\n" ..
    "3. Klicka på sångklippet.\n" ..
    "4. Ställ markören på ett \"ETT\" i sången – t.ex. precis där första raden börjar, om den börjar på en taktstart.\n" ..
    "5. Kör det här igen.\n\n" ..
    "Tips: vet du inte originalets tempo? Dra en tidsmarkering över 8 takter i sången (räkna 1-2-3-4 åtta gånger) – då räknar programmet ut det.",
    RUBRIK, 0)
  return
end

local ipos = r.GetMediaItemInfo_Value(item, "D_POSITION")
local ilen = r.GetMediaItemInfo_Value(item, "D_LENGTH")
local pr = r.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")
local offs = r.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS")
local kalla = r.GetMediaItemTake_Source(take)
local kallfil = r.GetMediaSourceFileName(r.GetMediaSourceParent(kalla) or kalla, "")
local nyckel_bpm = "remix_bpm_" .. (kallfil:match("([^/\\]+)$") or "x")

---------------------------------------------------------------- 2. Originalets tempo
local orig_bpm
local ts_start, ts_slut = r.GetSet_LoopTimeRange(false, false, 0, 0, false)
if ts_slut - ts_start >= 2 and ts_start >= ipos - 0.01 and ts_slut <= ipos + ilen + 0.01 then
  local langd = (ts_slut - ts_start) * pr
  local alt, rader = {}, { "#Hur många takter täcker tidsmarkeringen?" }
  for _, takter in ipairs({ 2, 4, 8, 16 }) do
    local bpm = takter * 4 * 60 / langd
    if bpm >= 60 and bpm <= 200 then
      alt[#alt + 1] = bpm
      rader[#rader + 1] = string.format("%d takter  →  originalet går i %.1f BPM", takter, bpm)
    end
  end
  rader[#rader + 1] = "Jag skriver tempot själv …"
  local v = G.meny(rader)
  if v < 2 then return end
  orig_bpm = alt[v - 1]
end

local proj_bpm = r.Master_GetTempo()
local forslag = orig_bpm and string.format("%.2f", orig_bpm) or r.GetExtState(EXT, nyckel_bpm)
local ok, svar = r.GetUserInputs(RUBRIK, 4,
  "Originalsångens tempo (BPM),Remixens tempo (BPM),Byt tonart (halvtoner +/-; 0 = samma),Dela upp i fraser? (j/n),extrawidth=80",
  forslag .. "," .. string.format("%g", math.floor(proj_bpm * 100 + 0.5) / 100) .. ",0,j")
if not ok then return end
local f1, f2, f3, f4 = svar:match("^([^,]*),([^,]*),([^,]*),(.*)$")
orig_bpm = tonumber(((f1 or ""):gsub("%s", "")))
local ny_bpm = tonumber(((f2 or ""):gsub("%s", "")))
local halvtoner = tonumber(((f3 or ""):gsub("%s", ""))) or 0
local fraser = (f4 or ""):lower():match("^%s*[jy]") ~= nil
if not orig_bpm or orig_bpm < 40 or orig_bpm > 250 or not ny_bpm or ny_bpm < 40 or ny_bpm > 250 then
  r.ShowMessageBox("Skriv tempot som en siffra, t.ex. 108 för originalet och 124 för remixen.", RUBRIK, 0)
  return
end
r.SetExtState(EXT, nyckel_bpm, string.format("%.2f", orig_bpm), true)

local skillnad = ny_bpm / orig_bpm
if skillnad > 1.25 or skillnad < 0.8 then
  if r.ShowMessageBox(string.format(
      "Tempot ändras %+d %% (%.1f → %.1f BPM). Så stor ändring kan få rösten att låta konstig.\n\n" ..
      "Tips: ibland passar halva eller dubbla tempot bättre.\n\nFortsätta ändå?", math.floor((skillnad - 1) * 100 + 0.5), orig_bpm, ny_bpm),
      RUBRIK, 4) ~= 6 then return end
end

---------------------------------------------------------------- 3. Hitta pauserna (före ändringen, i originalets tid)
-- Returnerar källtider (sekunder i filen) där sången kan delas: mitt i pauser på minst 0,45 s
local function hitta_pauser()
  local acc = r.CreateTakeAudioAccessor(take)
  local sr, kan = 22050, 2
  local block = math.floor(sr * 0.05)
  local buf = r.new_array(block * kan)
  local tyst_fran, snitt = nil, {}
  local GRANS = 10 ^ (-45 / 20)
  local t = 0
  while t < ilen do
    buf.clear()
    r.GetAudioAccessorSamples(acc, sr, kan, t, block, buf)
    local sum = 0
    for i = 1, block * kan do local x = buf[i]; sum = sum + x * x end
    local rms = math.sqrt(sum / (block * kan))
    if rms < GRANS then
      tyst_fran = tyst_fran or t
    else
      if tyst_fran and t - tyst_fran >= 0.45 then snitt[#snitt + 1] = offs + ((tyst_fran + t) / 2) * pr end
      tyst_fran = nil
    end
    t = t + 0.05
  end
  r.DestroyAudioAccessor(acc)
  return snitt
end
local pauser = fraser and hitta_pauser() or {}

---------------------------------------------------------------- 4. Lägg in i nytt tempo
r.Undo_BeginBlock()
r.PreventUIRefresh(1)
if math.abs(ny_bpm - proj_bpm) > 0.01 then r.SetCurrentBPM(0, ny_bpm, true) end

-- Ankaret: markören om den står i klippet, annars klippets början
local markor = r.GetCursorPosition()
if markor < ipos or markor > ipos + ilen then markor = ipos end
local ankare_kalla = offs + (markor - ipos) * pr -- i filens tid

-- Närmaste taktstart vid markören (i det nya tempot)
local _, takt = r.TimeMap2_timeToBeats(0, markor)
local t0 = r.TimeMap2_beatsToTime(0, 0, takt)
local t1 = r.TimeMap2_beatsToTime(0, 0, takt + 1)
local mal = (markor - t0) > (t1 - t0) / 2 and t1 or t0

local fart = ny_bpm / orig_bpm
local nypos = mal - (ankare_kalla - offs) / fart
local nyoffs = offs
if nypos < 0 then nyoffs = offs - nypos * fart; nypos = 0 end
local nylangd = (offs + ilen * pr - nyoffs) / fart

local kallspar = r.GetMediaItem_Track(item)
local _, kallnamn = r.GetSetMediaTrackInfo_String(kallspar, "P_NAME", "", false)
local index = math.floor(r.GetMediaTrackInfo_Value(kallspar, "IP_TRACKNUMBER"))
local djup = r.GetMediaTrackInfo_Value(kallspar, "I_FOLDERDEPTH")
r.InsertTrackAtIndex(index, true)
local spar = r.GetTrack(0, index)
if djup < 0 then
  r.SetMediaTrackInfo_Value(kallspar, "I_FOLDERDEPTH", 0)
  r.SetMediaTrackInfo_Value(spar, "I_FOLDERDEPTH", djup)
end
r.GetSetMediaTrackInfo_String(spar, "P_NAME", string.format("%s (remix %g BPM)", kallnamn ~= "" and kallnamn or "Sång", math.floor(ny_bpm * 10 + 0.5) / 10), true)
r.SetTrackColor(spar, r.ColorToNative(255, 80, 130))

local nytt = r.AddMediaItemToTrack(spar)
local ntake = r.AddTakeToMediaItem(nytt)
r.SetMediaItemTake_Source(ntake, kalla)
r.SetMediaItemTakeInfo_Value(ntake, "D_STARTOFFS", nyoffs)
r.SetMediaItemTakeInfo_Value(ntake, "D_PLAYRATE", fart)
r.SetMediaItemTakeInfo_Value(ntake, "B_PPITCH", 1) -- behåll tonhöjden
r.SetMediaItemTakeInfo_Value(ntake, "D_PITCH", halvtoner)
r.SetMediaItemInfo_Value(nytt, "D_POSITION", nypos)
r.SetMediaItemInfo_Value(nytt, "D_LENGTH", nylangd)
r.GetSetMediaItemTakeInfo_String(ntake, "P_NAME", "Sång i remixtempo", true)

-- Dela vid pauserna
local antal = 1
for i = #pauser, 1, -1 do
  local p = nypos + (pauser[i] - nyoffs) / fart
  if p > nypos + 0.2 and p < nypos + nylangd - 0.2 then
    local h = r.SplitMediaItem(nytt, p)
    if h then antal = antal + 1 end
  end
end
-- Korta toningar på varje fras så att snitten inte klickar
for i = 0, r.CountTrackMediaItems(spar) - 1 do
  local it = r.GetTrackMediaItem(spar, i)
  r.SetMediaItemInfo_Value(it, "D_FADEINLEN", 0.01)
  r.SetMediaItemInfo_Value(it, "D_FADEOUTLEN", 0.03)
  local tk = r.GetActiveTake(it)
  if tk and antal > 1 then r.GetSetMediaItemTakeInfo_String(tk, "P_NAME", "Fras " .. (i + 1), true) end
end

r.SetMediaTrackInfo_Value(kallspar, "B_MUTE", 1)
r.SetOnlyTrackSelected(spar)
r.PreventUIRefresh(-1)
r.TrackList_AdjustWindows(false)
r.UpdateArrange()
r.Undo_EndBlock("Stigge: remix – lägg sången i takt", -1)

r.ShowMessageBox(string.format(
  "Klart! Sången ligger på spåret \"%s (remix …)\" under originalet (som är tystat).\n\n" ..
  "• Tempo: %.1f → %.1f BPM (%+d %%), tonhöjden behålls\n" ..
  "• Tonart: %s\n" ..
  "• Ettan ligger på närmaste taktstart\n" ..
  "• %s\n\n" ..
  "Lyssna mot instrumentalen. Ligger det lite fel?\n" ..
  "– Hela sången: klicka på första frasen, Shift-klicka på sista, och dra alla tillsammans, eller Ctrl+Z och ställ markören på ett annat \"ETT\".\n" ..
  "– Glider den isär längre fram: originalets tempo var inte exakt. Ctrl+Z och prova med en tidsmarkering över 8 takter.\n\n" ..
  "Fraserna kan du flytta, kopiera (Ctrl+C/V) och loopa fritt.",
  kallnamn ~= "" and kallnamn or "Sång", orig_bpm, ny_bpm, math.floor((fart - 1) * 100 + 0.5),
  halvtoner == 0 and "samma" or ((halvtoner > 0 and "+" or "") .. halvtoner .. " halvtoner"),
  antal > 1 and ("Uppdelad i " .. antal .. " fraser vid pauserna") or "Inte uppdelad"),
  RUBRIK, 0)
