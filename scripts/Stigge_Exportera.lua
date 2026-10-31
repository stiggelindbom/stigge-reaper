-- @description Stigge: Exportera färdig låt (med förklaring)
-- @author Stig Lindbom

local r = reaper
local EXT = "Stigge"

if r.GetExtState(EXT, "visat_exporttips") ~= "1" then
  local svar = r.ShowMessageBox(
    "Exportfönstret öppnas nu. Det här ska du välja:\n\n" ..
    "• Source: Master mix\n" ..
    "• Bounds: Entire project (hela låten)\n" ..
    "• Directory/File name: var filen hamnar och vad den heter\n" ..
    "• Format:\n" ..
    "     WAV, 24 bit – för master och utgivning (Spotify m.m.)\n" ..
    "     MP3, 320 kbps – för att lyssna eller spela som DJ\n\n" ..
    "Klicka sedan \"Render 1 file\".\n\n" ..
    "Vill du se det här tipset nästa gång också?", "Exportera", 3)
  if svar == 2 then return end
  if svar == 7 then r.SetExtState(EXT, "visat_exporttips", "1", true) end
end

r.SetProjExtState(0, EXT, "exporterad", "1")
r.Main_OnCommand(40015, 0) -- File: Render project to disk
