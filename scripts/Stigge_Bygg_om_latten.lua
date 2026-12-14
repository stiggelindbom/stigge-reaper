-- @description Stigge: Bygg om hela låten till MIDI med egna ljud (Suno/originalet som mall)
-- @author Stig Lindbom
-- Efter "Lägg in låten" (stem-uppdelningen):
--  1. NeuralNote läggs på varje stem (bas, piano, gitarr, övrigt, sång).
--  2. Under varje stem skapas ett MIDI-spår med rätt instrument laddat.
--     Sången får ett pianospår som melodiguide – sången spelas in på riktigt sedan.
--  3. Trummorna behåller stemmen som ljud (NeuralNote klarar inte trummor).
--  4. Originalet ligger kvar tystat överst som mall att jämföra med.
-- Sedan spelar man låten EN gång – alla NeuralNote lyssnar samtidigt.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
local RUBRIK = "Bygg om hela låten"

---------------------------------------------------------------- 1. Hitta stemmarna
-- Markerade spår om man markerat några, annars alla spår i mappen "<låt> (stems)"
local function namn_pa(t) local _, n = r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false) return n end
local function har_ljud(t)
  for i = 0, r.CountTrackMediaItems(t) - 1 do
    local tk = r.GetActiveTake(r.GetTrackMediaItem(t, i))
    if tk and not r.TakeIsMIDI(tk) then return true end
  end
end

local stems = {}
if r.CountSelectedTracks(0) > 1 then
  for i = 0, r.CountSelectedTracks(0) - 1 do stems[#stems + 1] = r.GetSelectedTrack(0, i) end
else
  for i = 0, r.CountTracks(0) - 1 do
    local t = r.GetTrack(0, i)
    if namn_pa(t):match(" %(stems%)$") and r.GetMediaTrackInfo_Value(t, "I_FOLDERDEPTH") == 1 then
      local niva = 1
      for j = i + 1, r.CountTracks(0) - 1 do
        local b = r.GetTrack(0, j)
        stems[#stems + 1] = b
        niva = niva + r.GetMediaTrackInfo_Value(b, "I_FOLDERDEPTH")
        if niva <= 0 then break end
      end
      break
    end
  end
end

-- Bara ljudspår som inte redan har ett MIDI-spår och inte är MIDI själva
local att_gora, trummor = {}, {}
for _, t in ipairs(stems) do
  local n = namn_pa(t)
  if har_ljud(t) and not n:match("^MIDI") then
    if G.gissa_ljud(n).id == "trummor" then trummor[#trummor + 1] = n else att_gora[#att_gora + 1] = t end
  end
end

if #att_gora == 0 then
  r.ShowMessageBox(
    "Hittar inga stems att bygga om.\n\n" ..
    "Gör först steget \"Lägg in låten\" så att låten delas upp (mappen \"… (stems)\" med Sång, Bas, Övrigt …).\n" ..
    "Du kan också markera de stem-spår du vill bygga om (Ctrl+klick på namnen) och köra igen.", RUBRIK, 0)
  return
end

local har_nn = G.installerade_plugins():find("neuralnote", 1, true)
if not har_nn then
  r.ShowMessageBox(
    "NeuralNote saknas (gratis).\n\n" ..
    "1. Sök på \"NeuralNote\" – den finns på GitHub (DamRsn/NeuralNote) – och installera VST3-versionen.\n" ..
    "2. I REAPER: Options → Preferences → Plug-ins → VST → Re-scan.\n" ..
    "3. Kör det här igen.", RUBRIK, 0)
  return
end

---------------------------------------------------------------- 2. Bekräfta
local lista = {}
for _, t in ipairs(att_gora) do lista[#lista + 1] = "• " .. namn_pa(t) end
if r.ShowMessageBox(
    "Det här byggs om till MIDI med egna ljud:\n" .. table.concat(lista, "\n") ..
    (#trummor > 0 and ("\n\nTrummorna (" .. table.concat(trummor, ", ") .. ") behåller stemmen som ljud.") or "") ..
    "\n\nUnder varje stem kommer ett MIDI-spår med rätt instrument. Sången får ett pianospår som melodiguide.\n" ..
    "Originalet ligger kvar tystat som mall. Allt kan ångras med Ctrl+Z.\n\nKör?", RUBRIK, 1) ~= 1 then return end

---------------------------------------------------------------- 3. Bygg (nerifrån och upp så att numreringen håller)
local PIANO
for _, x in ipairs(G.LJUD) do if x.id == "piano" then PIANO = x end end

r.Undo_BeginBlock()
r.PreventUIRefresh(1)
local nn_spar, klara = {}, {}
for i = #att_gora, 1, -1 do
  local spar = att_gora[i]
  local namn = namn_pa(spar)
  local ar_sang = namn:lower():find("sång", 1, true) or namn:lower():find("vocal", 1, true)
  local ljud = ar_sang and PIANO or G.gissa_ljud(namn)

  -- NeuralNote på stemmen (bara en gång)
  if r.TrackFX_AddByName(spar, "NeuralNote", false, 0) < 0 then r.TrackFX_AddByName(spar, "NeuralNote", false, 1) end
  nn_spar[#nn_spar + 1] = spar

  -- MIDI-spår direkt under
  local index = math.floor(r.GetMediaTrackInfo_Value(spar, "IP_TRACKNUMBER"))
  local djup = r.GetMediaTrackInfo_Value(spar, "I_FOLDERDEPTH")
  r.InsertTrackAtIndex(index, true)
  local midi = r.GetTrack(0, index)
  if djup < 0 then
    r.SetMediaTrackInfo_Value(spar, "I_FOLDERDEPTH", 0)
    r.SetMediaTrackInfo_Value(midi, "I_FOLDERDEPTH", djup)
  end
  r.GetSetMediaTrackInfo_String(midi, "P_NAME", ar_sang and "MIDI – Sångmelodi (guide)" or ("MIDI – " .. namn), true)
  local _, plugin = G.satt_ljud(midi, ljud)
  G.midi_redo(midi)
  r.SetMediaTrackInfo_Value(midi, "I_RECARM", 0)
  table.insert(klara, 1, (ar_sang and "Sångmelodi (guide)" or namn) .. " → " .. plugin .. " (" .. ljud.namn .. ")")
end
r.PreventUIRefresh(-1)
r.TrackList_AdjustWindows(false)
r.UpdateArrange()
r.Undo_EndBlock("Stigge: bygg om hela låten till MIDI", -1)

-- Visa alla NeuralNote-fönster så att man kan starta inspelningen i alla
for _, s in ipairs(nn_spar) do
  local f = r.TrackFX_AddByName(s, "NeuralNote", false, 0)
  if f >= 0 then r.TrackFX_Show(s, f, 3) end
end

r.ShowMessageBox(
  "Klart! MIDI-spår med ljud:\n• " .. table.concat(klara, "\n• ") .. "\n\n" ..
  "Nu skriver NeuralNote ut noterna – alla samtidigt:\n" ..
  "1. Klicka på den runda inspelningsknappen i VARJE NeuralNote-fönster.\n" ..
  "2. Ställ markören i låtens början och spela hela låten (mellanslag).\n" ..
  "3. Stoppa och klicka på inspelningsknapparna igen – noterna visas.\n" ..
  "4. Dra MIDI-filen från varje NeuralNote (knappen med filen) till sitt MIDI-spår, i låtens början.\n" ..
  "5. Tysta stemmarna (M) och lyssna på dina egna ljud.\n\n" ..
  "Tips: noterna behöver städas lite (mest i ackord och synt). Det kan AI-producenten hjälpa till med.\n" ..
  "Sångmelodin är bara en guide för den som ska sjunga – stäng av den innan export.", RUBRIK, 0)
