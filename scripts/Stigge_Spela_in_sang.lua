-- @description Stigge: Spela in sång – nytt sångspår redo för Record
-- @author Stig Lindbom

local r = reaper
local EXT = "Stigge"

-- Räkna befintliga sångspår så att det nya får nästa nummer
local antal = 0
for i = 0, r.CountTracks(0) - 1 do
  local _, namn = r.GetSetMediaTrackInfo_String(r.GetTrack(0, i), "P_NAME", "", false)
  if namn:match("^Sång") then antal = antal + 1 end
end

r.Undo_BeginBlock()
-- Avarma alla andra spår så att bara sången spelas in
for i = 0, r.CountTracks(0) - 1 do
  r.SetMediaTrackInfo_Value(r.GetTrack(0, i), "I_RECARM", 0)
end
local index = r.CountTracks(0)
r.InsertTrackAtIndex(index, true)
local spar = r.GetTrack(0, index)
r.GetSetMediaTrackInfo_String(spar, "P_NAME", "Sång " .. (antal + 1), true)
r.SetTrackColor(spar, r.ColorToNative(255, 80, 130))
r.SetMediaTrackInfo_Value(spar, "I_RECINPUT", 0)   -- mono, ingång 1
r.SetMediaTrackInfo_Value(spar, "I_RECMODE", 0)    -- spela in ljudet
r.SetMediaTrackInfo_Value(spar, "I_RECMON", 1)     -- hör dig själv i lurarna
r.SetMediaTrackInfo_Value(spar, "I_RECARM", 1)
r.SetOnlyTrackSelected(spar)
r.TrackList_AdjustWindows(false)
r.Undo_EndBlock("Stigge: nytt sångspår", -1)

if r.GetExtState(EXT, "visat_sangtips") ~= "1" then
  r.SetExtState(EXT, "visat_sangtips", "1", true)
  r.ShowMessageBox(
    "Sångspåret är klart och armat (rött) – mikrofonen ska sitta i ingång 1 på ljudkortet.\n\n" ..
    "Så här spelar du in:\n" ..
    "1. Sätt på hörlurar (annars läcker låten in i mikrofonen).\n" ..
    "2. Sjung en rad och titta på mätaren på spåret: den ska röra sig, men inte slå i rött.\n" ..
    "   För högt eller lågt? Vrid på gain-ratten på ljudkortet.\n" ..
    "3. Ställ markören där du vill börja och tryck Ctrl+R för att spela in.\n" ..
    "4. Tryck mellanslag för att stoppa.\n\n" ..
    "Ny tagning? Tryck Ctrl+R igen – tagningarna läggs ovanpå varandra och du väljer den bästa senare.\n\n" ..
    "(Det här tipset visas bara första gången.)", "Spela in sång", 0)
end
