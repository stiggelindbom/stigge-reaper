-- @description Stigge: Rapport till Claude (för felsökning och vidareutveckling)
-- @author Stig Lindbom
-- Samlar ihop allt Claude behöver veta – versioner, ljudkort, tillägg, projektets spår,
-- inställningar och verktygens logg – och lägger det i urklipp.
-- Klistra sedan in det i chatten med Claude (Ctrl+V).
-- Nycklar och lösenord tas ALDRIG med.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
local RES = r.GetResourcePath()

local ut = {}
local function rad(t) ut[#ut + 1] = t end
local function rensa(t) -- ta bort allt som liknar en nyckel
  return (t or ""):gsub("[Kk]ey%s+[%w%-_:]+", "Key ***"):gsub("[Bb]earer%s+[%w%-_.]+", "Bearer ***")
end

local function las(fil)
  local f = io.open(fil, "rb")
  if not f then return nil end
  local t = f:read("*a")
  f:close()
  return t
end

rad("=== Stigge-rapport till Claude " .. os.date("%Y-%m-%d %H:%M") .. " ===")
rad("Stigge-verktyg: " .. ((las(mapp .. "/version.txt") or "?"):match("^%s*(.-)%s*$")))
rad("REAPER: " .. r.GetAppVersion() .. "  ·  OS: " .. r.GetOS())

-- Ljudkort
local _, ljud_in = r.GetAudioDeviceInfo("IDENT_IN", "")
local _, ljud_ut = r.GetAudioDeviceInfo("IDENT_OUT", "")
local _, srate = r.GetAudioDeviceInfo("SRATE", "")
local _, buff = r.GetAudioDeviceInfo("BSIZE", "")
rad(string.format("Ljudkort: in=%s ut=%s  ·  %s Hz  ·  buffert %s  ·  %d in / %d ut",
  ljud_in, ljud_ut, srate, buff, r.GetNumAudioInputs(), r.GetNumAudioOutputs()))

-- MIDI-portar
local midi = {}
for i = 0, 63 do
  local ok, n = r.GetMIDIOutputName(i, "")
  if ok then midi[#midi + 1] = i .. ":" .. n end
end
rad("MIDI ut: " .. (#midi > 0 and table.concat(midi, ", ") or "inga"))

-- Tillägg
local vst = G.installerade_plugins()
local tillagg = {}
for _, n in ipairs({ "vital", "neuralnote", "labs", "mt power", "sitala", "keyzone" }) do
  tillagg[#tillagg + 1] = n .. "=" .. (vst:find(n, 1, true) and "ja" or "nej")
end
tillagg[#tillagg + 1] = "SWS=" .. (r.CF_GetClipboard and "ja" or "nej")
tillagg[#tillagg + 1] = "claude-nyckel=" .. (r.GetExtState("Stigge", "claude_nyckel") ~= "" and "sparad" or "saknas")
tillagg[#tillagg + 1] = "fal-nyckel=" .. (r.GetExtState("Stigge", "fal_nyckel") ~= "" and "sparad" or "saknas")
local ini = las(r.get_ini_file()) or ""
tillagg[#tillagg + 1] = "webbgränssnitt=" .. (ini:match("csurf_%d+=(HTTP[^\r\n]*)") or "av")
rad("Tillägg: " .. table.concat(tillagg, ", "))

-- Projektet
local _, projnamn = r.EnumProjects(-1, "")
rad("")
rad("Projekt: " .. (projnamn ~= "" and projnamn or "(osparat)") ..
  string.format("  ·  %.2f BPM  ·  längd %.1f s", r.Master_GetTempo(), r.GetProjectLength(0)))
local _, ton = r.GetProjExtState(0, "Stigge", "tonart")
local _, antal_rader = r.GetProjExtState(0, "Stigge_Telepromter", "antal")
rad("Tonart: " .. (ton ~= "" and ton or "-") .. "  ·  textrader: " .. (antal_rader ~= "" and antal_rader or "0") ..
  "  ·  texttider: " .. #G.textmarkorer())
rad("Spår (" .. r.CountTracks(0) .. "):")
for i = 0, math.min(r.CountTracks(0), 60) - 1 do
  local t = r.GetTrack(0, i)
  local _, n = r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false)
  local fx = {}
  for f = 0, r.TrackFX_GetCount(t) - 1 do
    local _, fn = r.TrackFX_GetFXName(t, f, "")
    fx[#fx + 1] = fn:gsub("^%w+i?:%s*", ""):gsub("%s*%(.-%)$", "")
  end
  local midi_items, ljud_items = 0, 0
  for k = 0, r.CountTrackMediaItems(t) - 1 do
    local take = r.GetActiveTake(r.GetTrackMediaItem(t, k))
    if take and r.TakeIsMIDI(take) then midi_items = midi_items + 1 else ljud_items = ljud_items + 1 end
  end
  rad(string.format("  %2d. %-28s mapp=%d  ljud=%d midi=%d  arm=%d in=%d%s",
    i + 1, n ~= "" and n or "(namnlöst)",
    r.GetMediaTrackInfo_Value(t, "I_FOLDERDEPTH"), ljud_items, midi_items,
    r.GetMediaTrackInfo_Value(t, "I_RECARM"), r.GetMediaTrackInfo_Value(t, "I_RECINPUT"),
    #fx > 0 and ("  fx: " .. table.concat(fx, ", ")) or ""))
end

-- Senaste bakgrundsjobb (svar och fel – .bat-filerna med nyckeln raderas alltid och tas aldrig med)
rad("")
rad("Senaste bakgrundsjobb:")
local i, jobb = 0, {}
while true do
  local f = r.EnumerateFiles(G.TMP, i)
  if not f then break end
  if f:match("%.fel$") or f:match("%.ut$") then jobb[#jobb + 1] = f end
  i = i + 1
end
table.sort(jobb)
for _, f in ipairs(jobb) do
  local t = las(G.TMP .. "/" .. f) or ""
  if t:match("%S") and not t:match("^RIFF") and not t:match("^ID3") then
    rad("  " .. f .. ": " .. rensa(t:gsub("%s+", " ")):sub(1, 300))
  end
end

-- Verktygens logg
local logg = las(G.TMP .. "/logg.txt")
if logg and logg:match("%S") then
  rad("")
  rad("Logg (senaste):")
  local alla = {}
  for l in logg:gmatch("[^\n]+") do alla[#alla + 1] = l end
  for k = math.max(1, #alla - 40), #alla do rad("  " .. rensa(alla[k])) end
end
rad("=== slut ===")

local text = table.concat(ut, "\n")
G.skriv(G.TMP .. "/rapport.txt", text)

if r.CF_SetClipboard then
  r.CF_SetClipboard(text)
  r.ShowMessageBox(
    "Rapporten ligger i urklipp.\n\n" ..
    "Gå till chatten med Claude, klicka i skrivrutan och tryck Ctrl+V – skriv gärna en rad om vad du ville göra.\n\n" ..
    "(Inga nycklar eller lösenord finns med.)", "Rapport till Claude", 0)
else
  r.ShowMessageBox("Rapporten är sparad i:\n" .. G.TMP .. "/rapport.txt\n\nÖppna filen, markera allt (Ctrl+A), kopiera och klistra in i chatten med Claude.", "Rapport till Claude", 0)
end
