-- @description Stigge: Rytmgenerator – trumkomp med euklidiska rytmer och mänsklig känsla
-- @author Stig Lindbom
-- Euklidiska rytmer (Toussaint 2005): sprid N slag så jämnt som möjligt över en takt.
-- Det ger musikaliska grooves direkt – från house till latin och afro.
-- Resultatet blir ett MIDI-spår med trummor (MT Power Drum Kit om det finns).

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
local RUBRIK = "Rytmgenerator"

-- General MIDI-trummor (kanal 10)
local KICK, RIM, SNARE, CLAP, HH, OHH, CRASH, RIDE, COWBELL, CONGA_H, CONGA_L, SHAKER = 36, 37, 38, 39, 42, 46, 49, 51, 56, 62, 64, 70

-- Varje röst: ton, steg per takt, antal slag, förskjutning, grundstyrka
local STILAR = {
  { namn = "House", swing = 8, roster = {
    { KICK, 16, 4, 0, 112 }, { CLAP, 16, 2, 4, 100 }, { HH, 16, 4, 2, 86 }, { SHAKER, 16, 16, 0, 55 } } },
  { namn = "Disco", swing = 0, roster = {
    { KICK, 16, 4, 0, 112 }, { SNARE, 16, 2, 4, 104 }, { HH, 16, 8, 0, 78 }, { OHH, 16, 4, 2, 88 } } },
  { namn = "Schlager / dansgolv", swing = 0, roster = {
    { KICK, 16, 4, 0, 110 }, { CLAP, 16, 2, 4, 102 }, { SNARE, 16, 2, 4, 80 }, { HH, 16, 8, 1, 80 }, { CRASH, 64, 1, 0, 90 } } },
  { namn = "Techno", swing = 0, roster = {
    { KICK, 16, 4, 0, 118 }, { OHH, 16, 4, 2, 84 }, { HH, 16, 16, 0, 58 }, { RIM, 16, 3, 2, 82 }, { CLAP, 16, 2, 4, 92 } } },
  { namn = "Latin (tresillo och clave)", swing = 0, roster = {
    { KICK, 8, 3, 0, 108 }, { RIM, 16, 5, 0, 96 }, { HH, 16, 8, 0, 72 }, { CONGA_H, 16, 7, 1, 84 }, { CONGA_L, 8, 2, 3, 92 } } },
  { namn = "Afro (triolkänsla)", swing = 0, roster = {
    { KICK, 12, 4, 0, 108 }, { COWBELL, 12, 7, 0, 86 }, { SHAKER, 12, 12, 0, 60 }, { CONGA_H, 12, 5, 2, 84 }, { CLAP, 12, 2, 3, 96 } } },
  { namn = "Lugn pop / ballad", swing = 0, roster = {
    { KICK, 8, 2, 0, 100 }, { SNARE, 16, 2, 4, 92 }, { HH, 16, 8, 0, 66 }, { RIDE, 16, 4, 0, 60 } } },
}

-- Euklidisk rytm: true på de steg där det ska slå
local function euklid(steg, slag, forskjut)
  local m = {}
  for i = 0, steg - 1 do
    m[i + 1] = slag > 0 and ((i * slag) % steg) < slag
  end
  local ut = {}
  for i = 1, steg do ut[i] = m[((i - 1 - forskjut) % steg) + 1] end
  return ut
end

---------------------------------------------------------------- 1. Stil
local rader = { "#Vilken sorts komp?" }
for _, s in ipairs(STILAR) do rader[#rader + 1] = s.namn end
rader[#rader + 1] = "Ställ in själv …"
rader[#rader + 1] = "Hur fungerar det här?"
local val = G.meny(rader)
if val < 2 then return end
if val == #rader then
  r.ShowMessageBox(
    "Rytmgeneratorn sprider trumslagen så jämnt som möjligt över takten (\"euklidiska rytmer\").\n" ..
    "Det låter enkelt, men ger direkt de grooves som finns i house, disco, latin och afro.\n\n" ..
    "• Välj en stil – eller \"Ställ in själv\" och skriv hur många slag varje trumma ska ha per takt.\n" ..
    "• Mänsklig känsla: 0 = som en maskin, 100 = som en lite slarvig trummis. 30 är lagom.\n" ..
    "• Swing: 0 = rakt, 30 = gungigt.\n\n" ..
    "Kompet hamnar på ett nytt MIDI-spår. Gör om så många gånger du vill – varje gång blir känslan lite annorlunda.\n" ..
    "Gratis – ingen AI eller internet behövs.", RUBRIK, 0)
  return
end

local stil
if val == #rader - 1 then
  local ok, svar = r.GetUserInputs(RUBRIK .. " – ställ in själv (slag per takt, 0 = av)", 5,
    "Bastrumma (av 16)|Klapp / virvel (av 16)|Hihat (av 16)|Öppen hihat (av 16)|Slagverk – cowbell (av 16)|extrawidth=60|separator=|",
    "4|2|8|4|0")
  if not ok then return end
  local f = {}
  for v in (svar .. "|"):gmatch("([^|]*)|") do f[#f + 1] = math.max(0, math.min(16, math.floor(tonumber(v) or 0))) end
  stil = { namn = "Egen rytm", swing = 0, roster = {
    { KICK, 16, f[1] or 4, 0, 110 },
    { CLAP, 16, f[2] or 2, (f[2] or 2) <= 2 and 4 or 0, 100 },
    { HH, 16, f[3] or 8, (f[3] or 8) == 4 and 2 or 0, 78 },
    { OHH, 16, f[4] or 0, (f[4] or 0) == 4 and 2 or 0, 86 },
    { COWBELL, 16, f[5] or 0, 1, 80 } } }
else
  stil = STILAR[val - 1]
end

---------------------------------------------------------------- 2. Var och hur
local ts_start, ts_slut = r.GetSet_LoopTimeRange(false, false, 0, 0, false)
local start_tid = ts_slut - ts_start > 0.5 and ts_start or r.GetCursorPosition()
local _, takt0 = r.TimeMap2_timeToBeats(0, start_tid)
start_tid = r.TimeMap2_beatsToTime(0, 0, takt0)
local num, denom = r.TimeMap_GetTimeSigAtTime(0, start_tid)
local qn_per_takt = num * 4 / denom
local start_qn = r.TimeMap2_timeToQN(0, start_tid)
local takter_forslag = 4
if ts_slut - ts_start > 0.5 then
  takter_forslag = math.max(1, math.floor((r.TimeMap2_timeToQN(0, ts_slut) - start_qn) / qn_per_takt + 0.5))
end

local ok, svar = r.GetUserInputs(RUBRIK .. " – " .. stil.namn, 3,
  "Hur många takter|Mänsklig känsla (0–100)|Swing (0–50)|extrawidth=40|separator=|",
  takter_forslag .. "|30|" .. stil.swing)
if not ok then return end
local f = {}
for v in (svar .. "|"):gmatch("([^|]*)|") do f[#f + 1] = tonumber(v) end
local takter = math.max(1, math.min(64, math.floor(f[1] or takter_forslag)))
local kansla = math.max(0, math.min(100, f[2] or 30)) / 100
local swing = math.max(0, math.min(50, f[3] or stil.swing)) / 100
local slut_qn = start_qn + takter * qn_per_takt

---------------------------------------------------------------- 3. Skriv kompet
math.randomseed(os.time())
local function slump() return math.random() * 2 - 1 end

r.Undo_BeginBlock()
r.PreventUIRefresh(1)
local index = r.CountTracks(0)
r.InsertTrackAtIndex(index, true)
local spar = r.GetTrack(0, index)
r.GetSetMediaTrackInfo_String(spar, "P_NAME", "Trummor – " .. stil.namn, true)
local item = r.CreateNewMIDIItemInProj(spar, start_qn, slut_qn, true)
local take = r.GetActiveTake(item)
r.GetSetMediaItemTakeInfo_String(take, "P_NAME", "Rytm: " .. stil.namn, true)

local antal = 0
for takt = 0, takter - 1 do
  for _, rost in ipairs(stil.roster) do
    local ton, steg, slag, forskjut, styrka = rost[1], rost[2], rost[3], rost[4], rost[5]
    -- crash (64 steg = en gång per 4 takter) bara på första takten i varje fyrtakt
    local takter_per_monster = steg > 16 and steg // 16 or 1
    local steg_i_takt = steg > 16 and 16 or steg
    if takt % takter_per_monster == 0 then
      local monster = euklid(steg, slag, forskjut)
      local steg_qn = qn_per_takt / steg_i_takt
      for i = 1, steg_i_takt do
        if monster[i] then
          local qn = start_qn + takt * qn_per_takt + (i - 1) * steg_qn
          -- swing: varannan sextondel (eller åttondel) skjuts lite senare
          if steg_i_takt == 16 and (i % 2 == 0) then qn = qn + swing * steg_qn end
          -- mänsklig känsla: lite osäker tajming och styrka
          qn = qn + slump() * kansla * 0.02
          local vel = styrka
          if (i - 1) % (steg_i_takt // 4 > 0 and steg_i_takt // 4 or 1) == 0 then vel = vel + 8 end -- betoning på taktslagen
          vel = math.floor(vel + slump() * kansla * 22 + 0.5)
          vel = math.max(20, math.min(127, vel))
          qn = math.max(start_qn, qn)
          if qn < slut_qn then
            local s = r.MIDI_GetPPQPosFromProjQN(take, qn)
            local e = r.MIDI_GetPPQPosFromProjQN(take, math.min(qn + steg_qn * 0.5, slut_qn))
            r.MIDI_InsertNote(take, false, false, s, e, 9, ton, vel, true)
            antal = antal + 1
          end
        end
      end
    end
  end
end
r.MIDI_Sort(take)

local trummor
for _, l in ipairs(G.LJUD) do if l.id == "trummor" then trummor = l end end
local _, plugin = G.satt_ljud(spar, trummor)
r.SetOnlyTrackSelected(spar)
r.PreventUIRefresh(-1)
r.TrackList_AdjustWindows(false)
r.UpdateArrange()
r.Undo_EndBlock("Stigge: rytmgenerator (" .. stil.namn .. ")", -1)

r.ShowMessageBox(
  "Klart! " .. stil.namn .. " – " .. takter .. (takter == 1 and " takt" or " takter") .. " (" .. antal .. " trumslag) på spåret \"Trummor – " .. stil.namn .. "\".\n\n" ..
  "• Tryck mellanslag för att lyssna.\n" ..
  "• Inte rätt? Ctrl+Z och kör igen – känslan blir lite annorlunda varje gång.\n" ..
  "• Ändra enstaka slag: dubbelklicka på MIDI-klippet.\n" ..
  ((plugin == "ReaSamplOmatic5000" or plugin == "ReaSynth")
    and "\nOBS: trummorna hörs inte än! Installera gratis-trumpluginet MT Power Drum Kit (sök på \"MT Power Drum Kit\"), " ..
        "gör Re-scan i REAPER (Ctrl+P → Plug-ins → VST), markera spåret och kör \"Ge MIDI-spåret rätt ljud\" → Trummor." or ""),
  RUBRIK, 0)
