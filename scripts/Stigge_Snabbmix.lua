-- @description Stigge: Snabbmix – sortera i Fram/Mitten/Bak och balansera nivåerna
-- @author Stig Lindbom
-- Samma tänk som sonible smart:chain, i enkel och gratis form:
--  1. Spåren sorteras i tre grupper: Fram (sång), Mitten (bas, trummor, instrument), Bak (kör, pad, effekter).
--  2. Varje grupp går till ett eget samlingsspår ("buss") – tre reglage styr hela ljudbilden.
--  3. Programmet mäter hur starkt varje spår spelar (tystnad räknas inte) och ställer volymen.
--  4. Finns smart:chain installerat läggs den på varje spår.
-- Allt kan ångras med Ctrl+Z.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
local RUBRIK = "Snabbmix"

---------------------------------------------------------------- 1. Vilken sorts mix?
local val = G.meny({
  "#Vad ska höras mest?",
  "Sången tydligt fram   (pop, schlager, ballad)",
  "Kompet och basen fram   (dans, club, DJ-version)",
  "Hur fungerar det här?",
})
if val < 2 then return end
if val == 4 then
  r.ShowMessageBox(
    "Snabbmix gör en bra grundmix på några sekunder:\n\n" ..
    "• Spåren sorteras i Fram (sång), Mitten (bas, trummor, gitarr, piano, synt) och Bak (kör, pad, effekter, andningar).\n" ..
    "• Varje grupp går till ett samlingsspår längst ner: \"FRAM\", \"MITTEN\" och \"BAK\". Dra i dem för att ändra hela ljudbilden.\n" ..
    "• Programmet lyssnar igenom varje spår och ställer volymen så att sången (eller kompet) hörs bäst.\n" ..
    "• Har du sonible smart:chain installerat läggs den på varje spår och finslipar ljudet.\n\n" ..
    "Kör det igen när du vill – det börjar om från början. Ctrl+Z ångrar.\n" ..
    "Efteråt: kör \"Exportera\" (eller \"Mastra\" när det finns).", RUBRIK, 0)
  return
end
local stil = val == 2 and "pop" or "club"

---------------------------------------------------------------- 2. Grupper och målnivåer
-- Målnivå = genomsnittlig styrka när spåret spelar (dBFS). Skillnaden mellan spåren är det som räknas.
local TYPER = {
  { ord = { "backing", "kör", "bgv", "choir", "harmony" }, typ = "kör", grupp = "BAK" },
  { ord = { "andning" }, typ = "andningar", grupp = "BAK", behall = true },
  { ord = { "sång", "vocal", "vox", "acapella", "lead vocal", "refräng" }, typ = "sång", grupp = "FRAM" },
  { ord = { "bas", "bass" }, typ = "bas", grupp = "MITTEN" },
  { ord = { "trum", "drum", "kick", "snare", "perc", "rytm" }, typ = "trummor", grupp = "MITTEN" },
  { ord = { "pad", "matta", "string", "stråk" }, typ = "pad", grupp = "BAK" },
  { ord = { "fx", "effekt", "riser", "ljudeffekt" }, typ = "fx", grupp = "BAK" },
  { ord = { "gitarr", "guitar" }, typ = "gitarr", grupp = "MITTEN" },
  { ord = { "piano", "keys", "orgel", "organ" }, typ = "piano", grupp = "MITTEN" },
  { ord = { "synt", "synth", "lead", "övrigt", "other", "midi", "variant" }, typ = "synt", grupp = "MITTEN" },
}
local MAL = {
  pop  = { ["sång"] = -14, bas = -18, trummor = -17, gitarr = -21, piano = -21, synt = -21, pad = -25, ["kör"] = -22, fx = -26 },
  club = { ["sång"] = -16, bas = -16, trummor = -15, gitarr = -20, piano = -20, synt = -20, pad = -24, ["kör"] = -23, fx = -25 },
}
local HOPPA = { ["SQ-styrning"] = true, FRAM = true, MITTEN = true, BAK = true }

local function typ_for(namn)
  local l = namn:lower()
  for _, t in ipairs(TYPER) do
    for _, o in ipairs(t.ord) do if l:find(o, 1, true) then return t end end
  end
  return { typ = "synt", grupp = "MITTEN" }
end

-- Lyssna igenom ett spårs ljudklipp: genomsnittlig styrka när det spelar (tystnad räknas inte)
local function styrka(spar)
  local SR, F = 8000, 400 -- 50 ms
  local summa, antal = 0, 0
  for i = 0, r.CountTrackMediaItems(spar) - 1 do
    local item = r.GetTrackMediaItem(spar, i)
    local take = r.GetActiveTake(item)
    if take and not r.TakeIsMIDI(take) and r.GetMediaItemInfo_Value(item, "B_MUTE") == 0 then
      local gain = r.GetMediaItemInfo_Value(item, "D_VOL") * r.GetMediaItemTakeInfo_Value(take, "D_VOL")
      local langd = math.min(r.GetMediaItemInfo_Value(item, "D_LENGTH"), 600)
      local acc = r.CreateTakeAudioAccessor(take)
      local buf = r.new_array(SR)
      local t = 0
      while t < langd do
        buf.clear()
        r.GetAudioAccessorSamples(acc, SR, 1, t, SR, buf)
        local b = buf.table()
        for w = 0, SR // F - 1 do
          local s = 0
          for k = 1, F do local v = (b[w * F + k] or 0) * gain; s = s + v * v end
          local p = s / F
          if p > 1e-5 then summa, antal = summa + p, antal + 1 end -- över ca −50 dBFS räknas som "spelar"
        end
        t = t + 1
      end
      r.DestroyAudioAccessor(acc)
    end
  end
  if antal < 10 then return nil end
  return 10 * math.log(summa / antal, 10)
end

---------------------------------------------------------------- 3. Vilka spår?
local spar_lista = {}
for i = 0, r.CountTracks(0) - 1 do
  local t = r.GetTrack(0, i)
  local _, namn = r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false)
  local ar_mapp = r.GetMediaTrackInfo_Value(t, "I_FOLDERDEPTH") == 1
  if not ar_mapp and not HOPPA[namn] and r.GetMediaTrackInfo_Value(t, "B_MUTE") == 0 and r.CountTrackMediaItems(t) > 0 then
    -- hoppa över spår där alla klipp är tystade (t.ex. originalet efter stem-uppdelning)
    local spelar = false
    for k = 0, r.CountTrackMediaItems(t) - 1 do
      if r.GetMediaItemInfo_Value(r.GetTrackMediaItem(t, k), "B_MUTE") == 0 then spelar = true end
    end
    if spelar then spar_lista[#spar_lista + 1] = { spar = t, namn = namn ~= "" and namn or ("Spår " .. (i + 1)) } end
  end
end
if #spar_lista == 0 then
  r.ShowMessageBox("Hittade inga spår att mixa. Lägg in en låt först (t.ex. \"Lägg in låten\").", RUBRIK, 0)
  return
end

---------------------------------------------------------------- 4. Mixa
local smartchain
do
  local inst = G.installerade_plugins()
  if inst:find("smart:chain", 1, true) or inst:find("smartchain", 1, true) or inst:find("smart chain", 1, true) then smartchain = "smart:chain" end
end

r.Undo_BeginBlock()
r.PreventUIRefresh(1)

-- Samlingsspåren (skapas en gång, återanvänds)
local FARG = { FRAM = { 255, 90, 130 }, MITTEN = { 70, 140, 255 }, BAK = { 140, 120, 200 } }
local bussar = {}
for i = 0, r.CountTracks(0) - 1 do
  local t = r.GetTrack(0, i)
  local _, n = r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false)
  if FARG[n] then bussar[n] = t end
end
for _, g in ipairs({ "FRAM", "MITTEN", "BAK" }) do
  if not bussar[g] then
    r.InsertTrackAtIndex(r.CountTracks(0), true)
    local t = r.GetTrack(0, r.CountTracks(0) - 1)
    r.GetSetMediaTrackInfo_String(t, "P_NAME", g, true)
    r.SetTrackColor(t, r.ColorToNative(FARG[g][1], FARG[g][2], FARG[g][3]))
    bussar[g] = t
  end
end

local rapport = {}
for _, s in ipairs(spar_lista) do
  local typ = typ_for(s.namn)
  local buss = bussar[typ.grupp]
  -- ta bort gamla skickningar till bussarna och skicka till rätt grupp
  for k = r.GetTrackNumSends(s.spar, 0) - 1, 0, -1 do
    local dest = r.GetTrackSendInfo_Value(s.spar, 0, k, "P_DESTTRACK")
    for _, b in pairs(bussar) do if dest == b then r.RemoveTrackSend(s.spar, 0, k) break end end
  end
  r.CreateTrackSend(s.spar, buss)
  r.SetMediaTrackInfo_Value(s.spar, "B_MAINSEND", 0)

  -- nivå
  local rad = string.format("%-22s → %-6s", s.namn:sub(1, 22), typ.grupp)
  local mal = MAL[stil][typ.typ]
  if typ.behall then
    rad = rad .. "  (oförändrad)"
  elseif mal then
    local nu = styrka(s.spar)
    if nu then
      local db = math.max(-18, math.min(12, mal - nu))
      r.SetMediaTrackInfo_Value(s.spar, "D_VOL", 10 ^ (db / 20))
      rad = rad .. string.format("  %+.1f dB", db):gsub("%.", ",")
    else
      rad = rad .. "  (MIDI/tyst – volym oförändrad)"
    end
  end
  if smartchain and r.TrackFX_AddByName(s.spar, "smart:chain", false, 0) < 0 then
    r.TrackFX_AddByName(s.spar, "smart:chain", false, -1)
  end
  rapport[#rapport + 1] = rad
end

r.PreventUIRefresh(-1)
r.TrackList_AdjustWindows(false)
r.UpdateArrange()
r.Undo_EndBlock("Stigge: snabbmix (" .. (stil == "pop" and "sången fram" or "kompet fram") .. ")", -1)

r.ShowMessageBox(
  "Klart! " .. #spar_lista .. " spår är mixade (" .. (stil == "pop" and "sången tydligt fram" or "kompet och basen fram") .. "):\n\n" ..
  table.concat(rapport, "\n") ..
  "\n\nLängst ner finns tre nya reglage: FRAM, MITTEN och BAK. Dra i dem för att ändra helheten –\n" ..
  "t.ex. MITTEN lite ner om sången drunknar.\n\n" ..
  (smartchain and "smart:chain är tillagd på varje spår – öppna den och välj profil (t.ex. Vocals) för finslipning.\n"
    or "Tips: med sonible smart:chain (30 dagars provperiod) läggs den automatiskt på varje spår nästa gång.\n") ..
  "Ångra allt: Ctrl+Z.", RUBRIK, 0)
