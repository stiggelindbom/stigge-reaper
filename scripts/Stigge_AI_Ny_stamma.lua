-- @description Stigge AI: Ny stämma (bas, trummor, synt, keys, pad) skriven av Claude som MIDI
-- @author Stig Lindbom
-- Claude läser tempo, taktart, tonart och noterna som redan finns, och skriver
-- en ny stämma i tre varianter. Varje variant blir ett eget MIDI-spår med rätt ljud.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local AI = dofile(mapp .. "/stigge_ai.lua")
local G = AI.G
local RUBRIK = "Ny stämma med AI"

if not AI.nyckel("claude") then
  if r.ShowMessageBox("Här skriver Claude stämman – då behövs Claude-nyckeln.\n\nKopiera den i backoffice → 🔐 Valv → \"Claude API-nyckel\", och tryck OK för att klistra in den.", RUBRIK, 1) == 1 then
    G.kor_skript("Stigge_Nycklar.lua")
  end
  return
end

---------------------------------------------------------------- 1. Vilken stämma?
local VAL = {
  { id = "bas", namn = "Bas", ljud = "bas" },
  { id = "trummor", namn = "Trummor", ljud = "trummor" },
  { id = "lead", namn = "Synt / melodi", ljud = "synt" },
  { id = "keys", namn = "Keys / piano", ljud = "piano" },
  { id = "pad", namn = "Pad / mattor", ljud = "pad" },
}
local rader = { "#Vad ska Claude skriva?" }
for _, v in ipairs(VAL) do rader[#rader + 1] = v.namn end
local v = G.meny(rader)
if v < 2 then return end
local vald = VAL[v - 1]

---------------------------------------------------------------- 2. Var i låten?
local ts_start, ts_slut = r.GetSet_LoopTimeRange(false, false, 0, 0, false)
local start_tid = ts_slut - ts_start > 0.5 and ts_start or r.GetCursorPosition()
-- börja på en hel takt
local _, takt0 = r.TimeMap2_timeToBeats(0, start_tid)
start_tid = r.TimeMap2_beatsToTime(0, 0, takt0)
local num, denom, tempo = r.TimeMap_GetTimeSigAtTime(0, start_tid)
local qn_per_takt = num * 4 / denom
local start_qn = r.TimeMap2_timeToQN(0, start_tid)
local takter_forslag = 8
if ts_slut - ts_start > 0.5 then
  takter_forslag = math.max(1, math.floor((r.TimeMap2_timeToQN(0, ts_slut) - start_qn) / qn_per_takt + 0.5))
end

local ok, svar = r.GetUserInputs(RUBRIK .. " – " .. vald.namn, 3,
  "Beskriv gärna (t.ex. funkig – eller lämna tomt)|Hur många takter|Hur många varianter (1–3)|extrawidth=220|separator=|",
  "|" .. takter_forslag .. "|3")
if not ok then return end
local beskrivning, takter, varianter = svar:match("^(.-)|([^|]*)|([^|]*)$")
beskrivning = (beskrivning or ""):match("^%s*(.-)%s*$")
takter = math.max(1, math.min(32, math.floor(tonumber(takter) or takter_forslag)))
varianter = math.max(1, math.min(3, math.floor(tonumber(varianter) or 3)))
local slut_qn = start_qn + takter * qn_per_takt

---------------------------------------------------------------- 3. Vad finns redan? (noter i samma takter)
local NOTNAMN = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" }
local function notnamn(p) return NOTNAMN[p % 12 + 1] .. (p // 12 - 1) end
local kontext, langd_per_ton, antal_noter = {}, {}, 0
for t = 0, r.CountTracks(0) - 1 do
  local spar = r.GetTrack(0, t)
  local _, snamn = r.GetSetMediaTrackInfo_String(spar, "P_NAME", "", false)
  if r.GetMediaTrackInfo_Value(spar, "B_MUTE") == 0 then
    local delar = {}
    for i = 0, r.CountTrackMediaItems(spar) - 1 do
      local item = r.GetTrackMediaItem(spar, i)
      local take = r.GetActiveTake(item)
      if take and r.TakeIsMIDI(take) and r.GetMediaItemInfo_Value(item, "B_MUTE") == 0 then
        local _, n = r.MIDI_CountEvts(take)
        for k = 0, n - 1 do
          local _, _, muted, sppq, eppq, chan, pitch = r.MIDI_GetNote(take, k)
          local sqn = r.MIDI_GetProjQNFromPPQPos(take, sppq)
          local eqn = r.MIDI_GetProjQNFromPPQPos(take, eppq)
          if not muted and sqn >= start_qn - 0.01 and sqn < slut_qn and antal_noter < 400 then
            local rel = sqn - start_qn
            local tk = math.floor(rel / qn_per_takt) + 1
            local slag = (rel % qn_per_takt) / (4 / denom) + 1
            delar[#delar + 1] = string.format("%d.%g %s %g", tk, math.floor(slag * 4 + 0.5) / 4, chan == 9 and ("trumma" .. pitch) or notnamn(pitch),
              math.floor((eqn - sqn) / (4 / denom) * 4 + 0.5) / 4)
            antal_noter = antal_noter + 1
            if chan ~= 9 then langd_per_ton[pitch % 12] = (langd_per_ton[pitch % 12] or 0) + (eqn - sqn) end
          end
        end
      end
    end
    if #delar > 0 then kontext[#kontext + 1] = (snamn ~= "" and snamn or ("spår " .. (t + 1))) .. ": " .. table.concat(delar, ", ") end
  end
end

---------------------------------------------------------------- 4. Tonart (projektet → noterna → fråga)
local _, tonart = r.GetProjExtState(0, "Stigge", "tonart")
if tonart == "" and next(langd_per_ton) then
  -- Krumhansl-profiler: vilken tonart passar notfördelningen bäst?
  local DUR = { 6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88 }
  local MOLL = { 6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17 }
  local basta, poang = nil, -1e9
  for grund = 0, 11 do
    for _, prof in ipairs({ { DUR, "-dur" }, { MOLL, "-moll" } }) do
      local s = 0
      for pc = 0, 11 do s = s + (langd_per_ton[pc] or 0) * prof[1][(pc - grund) % 12 + 1] end
      if s > poang then poang, basta = s, NOTNAMN[grund + 1] .. prof[2] end
    end
  end
  tonart = basta .. " (gissad från noterna)"
end
if tonart == "" then
  local ok2, t = r.GetUserInputs(RUBRIK, 1, "Vilken tonart går låten i? (t.ex. Am eller C – tomt = vet ej),extrawidth=80", "")
  if not ok2 then return end
  tonart = t
  if t:match("%S") then r.SetProjExtState(0, "Stigge", "tonart", t) end
end

if #kontext == 0 then
  local ljud_finns = false
  for t = 0, r.CountTracks(0) - 1 do
    local s = r.GetTrack(0, t)
    for i = 0, r.CountTrackMediaItems(s) - 1 do
      local tk = r.GetActiveTake(r.GetTrackMediaItem(s, i))
      if tk and not r.TakeIsMIDI(tk) then ljud_finns = true end
    end
  end
  if ljud_finns then
    local s = r.ShowMessageBox(
      "Claude kan inte höra ljudspår – bara läsa noter (MIDI).\n\n" ..
      "Bäst resultat: gör först MIDI av t.ex. pianot eller basen (\"Gör MIDI av ett spår\" i panelen), så följer den nya stämman ackorden.\n\n" ..
      "Vill du ändå fortsätta? Då skriver Claude en stämma utifrån tonart och tempo.", RUBRIK, 4)
    if s ~= 6 then return end
  end
end

---------------------------------------------------------------- 5. Kör
local jobb, fel = AI.starta("stamma", {
  instrument = vald.id, beskrivning = beskrivning, takter = takter, varianter = varianter,
  tempo = tempo, taktart = num .. "/" .. denom, tonart = tonart ~= "" and tonart or nil, midi_kontext = kontext,
}, {})
if not jobb then r.ShowMessageBox("Kunde inte starta: " .. tostring(fel), RUBRIK, 0) return end

local OMFANG = { bas = { 28, 55 }, keys = { 48, 84 }, pad = { 48, 79 }, lead = { 60, 91 }, trummor = { 35, 81 } }

AI.vanta(jobb, "Claude skriver " .. vald.namn:lower() .. " (" .. takter .. " takter, " .. varianter .. " varianter)", function(res)
  if #res.varianter == 0 then r.ShowMessageBox("Claude skickade inga noter. Försök igen.", RUBRIK, 0) return end
  r.Undo_BeginBlock()
  r.PreventUIRefresh(1)
  local index = r.CountTracks(0)
  r.InsertTrackAtIndex(index, true)
  local foralder = r.GetTrack(0, index)
  r.GetSetMediaTrackInfo_String(foralder, "P_NAME", "AI-" .. vald.namn:lower() .. (beskrivning ~= "" and (" – " .. beskrivning) or ""), true)
  r.SetMediaTrackInfo_Value(foralder, "I_FOLDERDEPTH", 1)
  r.SetTrackColor(foralder, r.ColorToNative(90, 70, 140))
  local ljud
  for _, l in ipairs(G.LJUD) do if l.id == vald.ljud then ljud = l end end
  local sista, antal_noter = nil, 0
  for i, var in ipairs(res.varianter) do
    r.InsertTrackAtIndex(index + i, true)
    local spar = r.GetTrack(0, index + i)
    r.GetSetMediaTrackInfo_String(spar, "P_NAME", "Variant " .. i .. ": " .. tostring(var.namn or ""), true)
    if i > 1 then r.SetMediaTrackInfo_Value(spar, "B_MUTE", 1) end
    local item = r.CreateNewMIDIItemInProj(spar, start_qn, slut_qn, true)
    local take = r.GetActiveTake(item)
    local om = OMFANG[var.instrument] or OMFANG[vald.id] or { 24, 96 }
    local kanal = (var.instrument == "trummor" or vald.id == "trummor") and 9 or 0
    for _, n in ipairs(var.noter or {}) do
      local tk, slag, ln = tonumber(n.takt) or 1, tonumber(n.slag) or 1, tonumber(n.langd_slag) or 0.5
      local qn = start_qn + (tk - 1) * qn_per_takt + (slag - 1) * (4 / denom)
      qn = math.floor(qn * 4 + 0.5) / 4 -- sextondelar
      local lqn = math.max(0.25, math.floor(ln * (4 / denom) * 4 + 0.5) / 4)
      local ton = tonumber(n.ton) or 60
      if kanal ~= 9 then while ton < om[1] do ton = ton + 12 end while ton > om[2] do ton = ton - 12 end end
      ton = math.max(0, math.min(127, ton))
      local sty = math.max(1, math.min(127, tonumber(n.styrka) or 100))
      if qn >= start_qn and qn < slut_qn then
        local s = r.MIDI_GetPPQPosFromProjQN(take, qn)
        local e = r.MIDI_GetPPQPosFromProjQN(take, math.min(qn + lqn, slut_qn))
        r.MIDI_InsertNote(take, false, false, s, e, kanal, ton, sty, true)
        antal_noter = antal_noter + 1
      end
    end
    r.MIDI_Sort(take)
    if ljud then G.satt_ljud(spar, ljud) end
    sista = spar
  end
  if sista then r.SetMediaTrackInfo_Value(sista, "I_FOLDERDEPTH", -1) end
  r.SetOnlyTrackSelected(foralder)
  r.PreventUIRefresh(-1)
  r.TrackList_AdjustWindows(false)
  r.UpdateArrange()
  r.Undo_EndBlock("Stigge AI: ny stämma (" .. vald.namn .. ")", -1)

  local namn = {}
  for i, var in ipairs(res.varianter) do namn[#namn + 1] = i .. ". " .. tostring(var.namn or "") end
  r.ShowMessageBox(
    "Klart! Claude skrev " .. #res.varianter .. " varianter (" .. antal_noter .. " noter):\n" .. table.concat(namn, "\n") ..
    "\n\nDe ligger i den lila mappen längst ner. Variant 1 hörs – de andra är tystade.\n" ..
    "• Lyssna på en annan: klicka på M-knappen på spåret (och tysta den du inte vill höra).\n" ..
    "• Ändra en ton: dubbelklicka på MIDI-klippet.\n" ..
    "• Fel ljud? Markera spåret och kör \"Ge MIDI-spåret rätt ljud\".\n\n" ..
    "Kostade ca " .. AI.kr(res.kostnad_kr) .. ".", RUBRIK, 0)
end)
