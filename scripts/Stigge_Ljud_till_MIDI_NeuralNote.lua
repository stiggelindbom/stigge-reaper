-- @description Stigge: Gör MIDI av spåret (NeuralNote) – med rätt ljud direkt
-- @author Stig Lindbom
-- Markera en stem (t.ex. Bas). Programmet:
--  1. lägger NeuralNote på stemmen (den lyssnar och skriver ut noterna)
--  2. skapar ett nytt MIDI-spår under, med rätt instrument redan laddat
-- Sedan drar du MIDI:n från NeuralNote till det nya spåret.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")

local spar = r.GetSelectedTrack(0, 0)
if not spar then
  r.ShowMessageBox("Markera först spåret du vill göra MIDI av – t.ex. Bas, Piano eller Övrigt.\n\n(Klicka på spårets namn till vänster så att det blir markerat.)", "Gör MIDI", 0)
  return
end
local _, namn = r.GetSetMediaTrackInfo_String(spar, "P_NAME", "", false)
local ljud = G.gissa_ljud(namn)

if ljud.id == "trummor" then
  local svar = r.ShowMessageBox(
    "Det här ser ut att vara trummor.\n\n" ..
    "NeuralNote är byggd för toner (bas, melodier, ackord) – trummor blir oftast fel.\n" ..
    "Tips: behåll trum-stemmen som ljud, eller spela in egna trummor.\n\nFörsöka ändå?", "Gör MIDI", 4)
  if svar ~= 6 then return end
end

if r.TrackFX_AddByName(spar, "NeuralNote", false, 0) < 0 and not G.installerade_plugins():find("neuralnote", 1, true) then
  r.ShowMessageBox(
    "NeuralNote saknas (gratis).\n\n" ..
    "1. Sök på \"NeuralNote\" – den finns på GitHub (DamRsn/NeuralNote) – och installera VST3-versionen.\n" ..
    "2. I REAPER: Options → Preferences → Plug-ins → VST → Re-scan.\n" ..
    "3. Kör det här igen.", "Gör MIDI", 0)
  return
end

r.Undo_BeginBlock()
-- 1. NeuralNote på stemmen
local nn = r.TrackFX_AddByName(spar, "NeuralNote", false, 1)

-- 2. Nytt MIDI-spår direkt under, med rätt ljud
local index = math.floor(r.GetMediaTrackInfo_Value(spar, "IP_TRACKNUMBER"))
-- Ligger stemmen sist i en mapp? Då ska det nya spåret också hamna i mappen.
local djup = r.GetMediaTrackInfo_Value(spar, "I_FOLDERDEPTH")
r.InsertTrackAtIndex(index, true)
local midi = r.GetTrack(0, index)
if djup < 0 then
  r.SetMediaTrackInfo_Value(spar, "I_FOLDERDEPTH", 0)
  r.SetMediaTrackInfo_Value(midi, "I_FOLDERDEPTH", djup)
end
r.GetSetMediaTrackInfo_String(midi, "P_NAME", "MIDI – " .. namn, true)
local fx, plugin = G.satt_ljud(midi, ljud)
G.midi_redo(midi)
r.TrackList_AdjustWindows(false)
r.Undo_EndBlock("Stigge: gör MIDI av " .. namn, -1)

if nn >= 0 then r.TrackFX_Show(spar, nn, 3) end

r.ShowMessageBox(
  "Klart att göra MIDI av \"" .. namn .. "\".\n" ..
  "Ett nytt spår \"MIDI – " .. namn .. "\" med " .. plugin .. " (" .. ljud.namn .. ") ligger under.\n\n" ..
  "Så här gör du nu:\n" ..
  "1. Klicka på den runda inspelningsknappen i NeuralNote.\n" ..
  "2. Spela låten i REAPER (mellanslag) – hela, eller bara den del du vill ha.\n" ..
  "3. Stoppa med mellanslag och klicka på NeuralNotes inspelningsknapp igen. Noterna visas.\n" ..
  "4. Dra MIDI-filen från NeuralNote (knappen med pilen/filen) till spåret \"MIDI – " .. namn .. "\", där du startade uppspelningen (oftast låtens början).\n" ..
  "5. Tysta (mute) originalstemmen så hör du ditt nya ljud i stället.\n\n" ..
  "Fel sorts ljud? Markera MIDI-spåret och kör \"Ge MIDI-spåret rätt ljud\".", "Gör MIDI", 0)
