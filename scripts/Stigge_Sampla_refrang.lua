-- @description Stigge: Sampla refrängen från en gammal låt (ny musik + nya verser)
-- @author Stig Lindbom
-- Så funkar det:
--  1. Lägg in originallåten och kör "Dela upp i stems" – då får du sången för sig (acapella).
--  2. Dra en tidsmarkering exakt över refrängen (från första ordet till där nästa del börjar).
--  3. Markera klippet du vill sampla (Original-sång = bara sången, eller hela låten) och kör.
-- Programmet räknar ut originalets tempo från refrängens längd, sträcker refrängen till
-- ditt projekts tempo (utan att ändra tonhöjden), transponerar om du vill och lägger den
-- på ett eget spår – på jämn takt där markören står.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
local EXT = "Stigge"

---------------------------------------------------------------- vad ska samplas?
local item = r.GetSelectedMediaItem(0, 0)
local take = item and r.GetActiveTake(item)
local ts_start, ts_slut = r.GetSet_LoopTimeRange(false, false, 0, 0, false)

if not take or r.TakeIsMIDI(take) or ts_slut - ts_start < 2 then
  r.ShowMessageBox(
    "Så samplar du en refräng:\n\n" ..
    "1. Dra in originallåten i REAPER. Vill du bara ha sången: kör \"Lägg in låten\" (dela upp i stems) först.\n" ..
    "2. Dra med musen i tidslinjen (överst, där siffrorna står) så att en ljus ruta täcker refrängen –\n" ..
    "   från första ordet i refrängen till precis där nästa del börjar.\n" ..
    "   Tips: zooma in och lyssna. Ju exaktare, desto bättre tempo räknar programmet ut.\n" ..
    "3. Klicka på klippet du vill sampla, t.ex. \"Original-sång\" (bara rösten) eller hela låten.\n" ..
    "4. Ställ markören där refrängen ska in i din nya låt – och kör det här igen.",
    "Sampla refrängen", 0)
  return
end

local ipos = r.GetMediaItemInfo_Value(item, "D_POSITION")
local ilen = r.GetMediaItemInfo_Value(item, "D_LENGTH")
if ts_start < ipos - 0.01 or ts_slut > ipos + ilen + 0.01 then
  r.ShowMessageBox("Tidsmarkeringen (refrängen) måste ligga inom det markerade klippet.", "Sampla refrängen", 0)
  return
end
local pr = r.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")
local offs = r.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS")
local kalla_start = offs + (ts_start - ipos) * pr      -- i originalfilens tid
local kalla_langd = (ts_slut - ts_start) * pr          -- refrängens längd i originalets tempo

---------------------------------------------------------------- originalets tempo
-- En refräng är nästan alltid 4, 8 eller 16 takter. Längden avslöjar då tempot.
local alternativ, rader = {}, { "#Hur många takter är refrängen? (räkna 1-2-3-4 = en takt)" }
for _, takter in ipairs({ 4, 8, 12, 16, 32 }) do
  local bpm = takter * 4 * 60 / kalla_langd
  if bpm >= 60 and bpm <= 200 then
    alternativ[#alternativ + 1] = bpm
    rader[#rader + 1] = string.format("%d takter  →  originalet går i %.1f BPM", takter, bpm)
  end
end
alternativ[#alternativ + 1] = "eget"
rader[#rader + 1] = "Jag vet originalets tempo själv …"
local v = G.meny(rader)
if v < 2 then return end
local orig_bpm = alternativ[v - 1]
if orig_bpm == "eget" then
  local ok, s = r.GetUserInputs("Originalets tempo", 1, "BPM (t.ex. 118),extrawidth=40", "")
  if not ok then return end
  orig_bpm = tonumber((s:gsub(",", ".")))
  if not orig_bpm or orig_bpm < 30 then return end
end

---------------------------------------------------------------- tonart
local NOTER = { c = 0, ["c#"] = 1, db = 1, d = 2, ["d#"] = 3, eb = 3, e = 4, f = 5, ["f#"] = 6, gb = 6,
  g = 7, ["g#"] = 8, ab = 8, a = 9, ["a#"] = 10, bb = 10, b = 11, h = 11 }
local function grundton(text)
  local t = (text or ""):lower():gsub("%s", "")
  local n = t:match("^([a-h][#b]?)")
  if n and NOTER[n] then return NOTER[n] end
  n = t:match("^([a-h])")
  return n and NOTER[n]
end

local proj_bpm = r.Master_GetTempo()
local _, proj_ton = r.GetProjExtState(0, EXT, "tonart")
local ok, svar = r.GetUserInputs("Sampla refrängen – tonart", 2,
  "Originalets tonart (t.ex. Am – tomt = ändra inte),Nya låtens tonart,extrawidth=120",
  r.GetExtState(EXT, "sampel_orig_ton") .. "," .. proj_ton)
if not ok then return end
local orig_ton, ny_ton = svar:match("^([^,]*),(.*)$")
r.SetExtState(EXT, "sampel_orig_ton", orig_ton or "", false)
if ny_ton and ny_ton:match("%S") and ny_ton ~= proj_ton then r.SetProjExtState(0, EXT, "tonart", ny_ton) end
local halvtoner = 0
local a, b = grundton(orig_ton), grundton(ny_ton)
if a and b then
  halvtoner = (b - a) % 12
  if halvtoner > 6 then halvtoner = halvtoner - 12 end -- kortaste vägen: max ±6
end

---------------------------------------------------------------- lägg in
local fart = proj_bpm / orig_bpm
local ny_langd = kalla_langd / fart

-- På jämn takt: närmaste taktstart vid markören
local markor = r.GetCursorPosition()
local _, takt = r.TimeMap2_timeToBeats(0, markor)
local takt_start = r.TimeMap2_beatsToTime(0, 0, takt)
local nasta_takt = r.TimeMap2_beatsToTime(0, 0, takt + 1)
local pos = (markor - takt_start) > (nasta_takt - takt_start) / 2 and nasta_takt or takt_start

r.Undo_BeginBlock()
r.PreventUIRefresh(1)
local kallspar = r.GetMediaItem_Track(item)
local index = math.floor(r.GetMediaTrackInfo_Value(kallspar, "IP_TRACKNUMBER"))
local spar
for i = 0, r.CountTracks(0) - 1 do
  local t = r.GetTrack(0, i)
  local _, n = r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false)
  if n == "Refräng (sampel)" then spar = t end
end
if not spar then
  r.InsertTrackAtIndex(r.CountTracks(0), true)
  spar = r.GetTrack(0, r.CountTracks(0) - 1)
  r.GetSetMediaTrackInfo_String(spar, "P_NAME", "Refräng (sampel)", true)
  r.SetTrackColor(spar, r.ColorToNative(255, 140, 60))
end

local nytt = r.AddMediaItemToTrack(spar)
local ntake = r.AddTakeToMediaItem(nytt)
r.SetMediaItemTake_Source(ntake, r.GetMediaItemTake_Source(take))
r.SetMediaItemTakeInfo_Value(ntake, "D_STARTOFFS", kalla_start)
r.SetMediaItemTakeInfo_Value(ntake, "D_PLAYRATE", fart)
r.SetMediaItemTakeInfo_Value(ntake, "B_PPITCH", 1)          -- behåll tonhöjden när tempot ändras
r.SetMediaItemTakeInfo_Value(ntake, "D_PITCH", halvtoner)
r.SetMediaItemInfo_Value(nytt, "D_POSITION", pos)
r.SetMediaItemInfo_Value(nytt, "D_LENGTH", ny_langd)
r.SetMediaItemInfo_Value(nytt, "D_FADEINLEN", 0.01)
r.SetMediaItemInfo_Value(nytt, "D_FADEOUTLEN", 0.05)
local _, kallnamn = r.GetSetMediaTrackInfo_String(kallspar, "P_NAME", "", false)
r.GetSetMediaItemTakeInfo_String(ntake, "P_NAME", "Refräng – " .. kallnamn, true)
r.AddProjectMarker2(0, true, pos, pos + ny_langd, "Refräng (sampel)", -1, r.ColorToNative(255, 140, 60) | 0x1000000)

r.SetOnlyTrackSelected(spar)
r.SetMediaItemSelected(item, false)
r.SetMediaItemSelected(nytt, true)
r.PreventUIRefresh(-1)
r.TrackList_AdjustWindows(false)
r.UpdateArrange()
r.Undo_EndBlock("Stigge: sampla refrängen", -1)

---------------------------------------------------------------- Suno-mall för nya verser och musik
local takter = math.floor(kalla_langd * orig_bpm / 240 + 0.5)
local mall =
  "STYLE OF MUSIC:\n" ..
  "<din genre, t.ex. modern dance pop>, " .. string.format("%g", math.floor(proj_bpm + 0.5)) .. " BPM" ..
  ((ny_ton and ny_ton:match("%S")) and (", " .. ny_ton) or "") .. "\n\n" ..
  "LYRICS:\n" ..
  "[Intro]\n\n[Verse 1]\n<nya rader>\n<nya rader>\n<nya rader>\n<nya rader>\n\n" ..
  "[Pre-Chorus]\n<nya rader>\n\n" ..
  "[Chorus – instrumental, " .. takter .. " bars]\n\n" ..
  "[Verse 2]\n<nya rader>\n<nya rader>\n<nya rader>\n<nya rader>\n\n" ..
  "[Chorus – instrumental, " .. takter .. " bars]\n\n[Outro]\n"
if r.CF_SetClipboard then r.CF_SetClipboard(mall) end

r.ShowMessageBox(string.format(
  "Refrängen ligger nu på spåret \"Refräng (sampel)\" (orange område).\n\n" ..
  "• Originalet: %.1f BPM → din låt: %.1f BPM (tonhöjden behålls)\n" ..
  "• Transponerad: %s\n" ..
  "• Längd: %d takter, startar på jämn takt\n\n" ..
  "Fler refränger: markera klippet, Ctrl+C, ställ markören, Ctrl+V.\n" ..
  "Fel tonart? Markera klippet → F2 → ändra \"Pitch adjust\" (halvtoner).\n\n" ..
  "NÄSTA STEG – ny musik och nya verser i Suno:\n" ..
  "Använd samma tempo och tonart, och lämna plats för refrängen (instrumental) så att samplet passar in.%s\n\n" ..
  "Obs: att släppa låten med originalinspelningen kräver tillstånd från både upphovspersonerna och skivbolaget. Att testa den som DJ går bra.",
  orig_bpm, proj_bpm, halvtoner == 0 and "nej" or ((halvtoner > 0 and "+" or "") .. halvtoner .. " halvtoner"), takter,
  r.CF_SetClipboard and "\n(En färdig Suno-mall ligger i urklipp – klistra in i ett dokument och fyll i.)" or ""),
  "Sampla refrängen", 0)
