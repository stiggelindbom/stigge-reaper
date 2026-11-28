-- @description Stigge AI: Byt ord i sången – AI:n sjunger om med samma melodi och röst
-- @author Stig Lindbom
-- 1. Markera sångklippet och dra en tidsmarkering över raden du vill ändra.
-- 2. Programmet lyssnar ut orden som sjungs nu.
-- 3. Du ändrar orden – AI:n (ACE-Step via fal) sjunger om raden.
-- 4. Nya versioner hamnar på ett spår under originalet, på exakt samma ställe.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local AI = dofile(mapp .. "/stigge_ai.lua")
local G = AI.G
local RUBRIK = "Byt ord i sången"
local MAX_S = 90

if not AI.nyckel("fal") then
  if r.ShowMessageBox("För att byta ord i sången behövs fal-nyckeln.\n\nKopiera den i backoffice → 🔐 Valv → \"fal.ai API-nyckel\", och tryck OK för att klistra in den.", RUBRIK, 1) == 1 then
    G.kor_skript("Stigge_Nycklar.lua")
  end
  return
end

---------------------------------------------------------------- 1. Vad ska sjungas om?
local item = r.GetSelectedMediaItem(0, 0)
local take = item and r.GetActiveTake(item)
if not take or r.TakeIsMIDI(take) then
  r.ShowMessageBox(
    "Så byter du ord i sången:\n\n" ..
    "1. Klicka på sångklippet (t.ex. \"Original-sång\" efter stem-uppdelningen – eller hela låten).\n" ..
    "2. Dra med musen i tidslinjen (överst) över raden du vill ändra. Ta gärna med en liten bit före och efter.\n" ..
    "3. Kör det här igen.\n\n" ..
    "Tips: en rad i taget (5–20 sekunder) blir bäst.", RUBRIK, 0)
  return
end
local ipos = r.GetMediaItemInfo_Value(item, "D_POSITION")
local ilen = r.GetMediaItemInfo_Value(item, "D_LENGTH")
local ts_start, ts_slut = r.GetSet_LoopTimeRange(false, false, 0, 0, false)
if ts_slut - ts_start < 0.5 then ts_start, ts_slut = ipos, ipos + ilen end
ts_start = math.max(ts_start, ipos)
ts_slut = math.min(ts_slut, ipos + ilen)
local langd = ts_slut - ts_start
if langd < 1 then r.ShowMessageBox("Markeringen är för kort. Dra över hela raden i tidslinjen.", RUBRIK, 0) return end
if langd > MAX_S then
  r.ShowMessageBox(string.format("Markeringen är %d sekunder – det blir bäst med en rad i taget (högst %d sekunder).\n\nDra en kortare markering i tidslinjen och kör igen.", math.floor(langd), MAX_S), RUBRIK, 0)
  return
end

-- Spara just den biten som en egen ljudfil
local fil = G.TMP .. "/byt-ord-" .. os.time() .. ".wav"
if not G.skriv_wav(fil, take, ts_start - ipos, langd) then
  r.ShowMessageBox("Kunde inte spara ljudbiten. Försök igen.", RUBRIK, 0)
  return
end
local kallspar = r.GetMediaItem_Track(item)

---------------------------------------------------------------- 2. Lyssna ut orden
local function fraga_och_sjung(gammal_text, ljud_url)
  local forra_stil = r.GetExtState("Stigge", "ai_senaste_rost")
  local en_rad = (gammal_text or ""):gsub("\n", " / ")
  local ok, svar = r.GetUserInputs(RUBRIK .. string.format("  –  %d sek, ca %s för 2 versioner", math.floor(langd + 0.5),
      AI.kr(AI.pris("resing", { langd_s = langd, varianter = 2 }))), 3,
    "Det som sjungs nu (rätta om det blev fel)|Ny text (ändra orden här)|Röst och stil (engelska, t.ex. female pop vocals)|extrawidth=420|separator=|",
    en_rad .. "|" .. en_rad .. "|" .. (forra_stil ~= "" and forra_stil or "pop vocals"))
  if not ok then return end
  local gammal, ny, stil = svar:match("^(.-)|(.-)|(.*)$")
  gammal, ny, stil = (gammal or ""):match("^%s*(.-)%s*$"), (ny or ""):match("^%s*(.-)%s*$"), (stil or ""):match("^%s*(.-)%s*$")
  if ny == "" then r.ShowMessageBox("Skriv den nya texten i rutan \"Ny text\".", RUBRIK, 0) return end
  if ny == gammal then r.ShowMessageBox("Den nya texten är samma som den gamla – ändra minst ett ord.", RUBRIK, 0) return end
  if stil == "" then stil = "pop vocals" end
  r.SetExtState("Stigge", "ai_senaste_rost", stil, true)
  local function rader(t) return (t:gsub("%s*/%s*", "\n")) end

  local jobb, fel = AI.starta("resing", {
    edit_mode = "lyrics", ljud = (not ljud_url) and fil or nil, ljud_url = ljud_url,
    original_lattext = rader(gammal), lattext = rader(ny),
    original_tags = stil, text = stil, langd_s = langd, varianter = 2,
  }, {})
  if not jobb then r.ShowMessageBox("Kunde inte starta: " .. tostring(fel), RUBRIK, 0) return end

  AI.vanta(jobb, "AI:n sjunger den nya texten (2 versioner)", function(res)
    if #res.filer == 0 then r.ShowMessageBox("AI:n gav inget ljud tillbaka. Försök igen.", RUBRIK, 0) return end
    r.Undo_BeginBlock()
    r.PreventUIRefresh(1)
    local index = math.floor(r.GetMediaTrackInfo_Value(kallspar, "IP_TRACKNUMBER"))
    local djup = r.GetMediaTrackInfo_Value(kallspar, "I_FOLDERDEPTH")
    r.InsertTrackAtIndex(index, true)
    local nytt = r.GetTrack(0, index)
    if djup < 0 then
      r.SetMediaTrackInfo_Value(kallspar, "I_FOLDERDEPTH", 0)
      r.SetMediaTrackInfo_Value(nytt, "I_FOLDERDEPTH", djup)
    end
    local kort = ny:gsub("\n", " / ")
    r.GetSetMediaTrackInfo_String(nytt, "P_NAME", "Ny text: " .. (utf8.len(kort) and utf8.len(kort) > 30 and (kort:sub(1, utf8.offset(kort, 31) - 1) .. "…") or kort), true)
    r.SetTrackColor(nytt, r.ColorToNative(150, 110, 230))
    -- version 1 hörs, version 2 ligger som en extra tagning på samma klipp (byt med T)
    r.SetOnlyTrackSelected(nytt)
    r.Main_OnCommand(40914, 0)
    r.SetEditCurPos(ts_start, false, false)
    r.InsertMedia(res.filer[1], 0)
    local nytt_item = r.GetTrackMediaItem(nytt, r.CountTrackMediaItems(nytt) - 1)
    if nytt_item and res.filer[2] then
      local tk = r.AddTakeToMediaItem(nytt_item)
      r.SetMediaItemTake_Source(tk, r.PCM_Source_CreateFromFile(res.filer[2]))
      r.GetSetMediaItemTakeInfo_String(tk, "P_NAME", "Version 2 (seed " .. tostring(res.seeds[2] or "?") .. ")", true)
      r.SetActiveTake(r.GetMediaItemTake(nytt_item, 0))
    end
    if nytt_item then
      r.GetSetMediaItemTakeInfo_String(r.GetMediaItemTake(nytt_item, 0), "P_NAME", "Version 1 (seed " .. tostring(res.seeds[1] or "?") .. ")", true)
      r.SetMediaItemInfo_Value(nytt_item, "D_FADEINLEN", 0.02)
      r.SetMediaItemInfo_Value(nytt_item, "D_FADEOUTLEN", 0.05)
    end
    r.PreventUIRefresh(-1)
    r.TrackList_AdjustWindows(false)
    r.UpdateArrange()
    r.Undo_EndBlock("Stigge AI: byt ord i sången", -1)
    r.ShowMessageBox(
      "Klart! Den nya texten ligger på spåret \"Ny text: …\" direkt under originalet, på exakt samma ställe.\n\n" ..
      "• Jämför: tysta originalet (M) och lyssna på det nya – eller tvärtom.\n" ..
      (res.filer[2] and "• Två versioner: klicka på det nya klippet och tryck T för att byta mellan dem.\n" or "") ..
      "• Bra? Tysta originalet under just den raden (dela klippet med S och tysta biten).\n" ..
      "• Inte bra? Ctrl+Z, prova en annan röst-/stilbeskrivning eller en kortare markering.\n\n" ..
      "Kostade ca " .. AI.kr(res.kostnad_kr) .. ".\n" ..
      "OBS: AI:n kan ändra rösten lite. Svensk sång är inte testad än – säg till Claude hur det lät.",
      RUBRIK, 0)
  end)
end

-- Först taligenkänning (ger texten + laddar upp ljudet en gång). Misslyckas den får man skriva själv.
local tjobb = AI.starta("transkribera", { ljud = fil, langd_s = langd, sprak = "sv" }, {})
if not tjobb then
  fraga_och_sjung("", nil)
  return
end
AI.vanta(tjobb, "Lyssnar ut orden i sången …", function(res)
  fraga_och_sjung(res.text or "", res.ljud_url)
end, function(_)
  -- taligenkänningen gick inte – fortsätt ändå, man skriver texten själv
  fraga_och_sjung("", nil)
end)
