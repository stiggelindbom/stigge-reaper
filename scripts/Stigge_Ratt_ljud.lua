-- @description Stigge: Ge MIDI-spåret rätt ljud
-- @author Stig Lindbom
-- Markera ett MIDI-spår och kör. Du får en meny med ljudtyper (bas, synt, pad,
-- piano, stråkar, gitarr, trummor). Programmet föreslår typ utifrån spårets
-- namn och laddar bästa instrumentet du har installerat.
-- Inget spår markerat? Då skapas ett nytt MIDI-spår.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")

local spar = r.GetSelectedTrack(0, 0)
local spar_namn = ""
if spar then _, spar_namn = r.GetSetMediaTrackInfo_String(spar, "P_NAME", "", false) end
local forslag = G.gissa_ljud(spar_namn)
local installerat = G.installerade_plugins()

local rader = {}
for i, l in ipairs(G.LJUD) do
  local p = G.plugin_for(l, installerat)
  rader[i] = (l == forslag and "!" or "") .. l.namn .. "   →  " .. p .. (l == forslag and "   (förslag)" or "")
end
rader[#rader + 1] = "Vad betyder det här?"

local val = G.meny(rader)
if val == 0 then return end
if val == #G.LJUD + 1 then
  r.ShowMessageBox(
    "Ett MIDI-spår är bara noter – det låter inte förrän det får ett instrument.\n\n" ..
    "Välj vilken sorts ljud noterna ska spelas med. Programmet tar det bästa instrumentet du har:\n" ..
    "• Vital (gratis synt) – bas, synt, pad, gitarr/pluck\n" ..
    "• LABS (gratis från Spitfire) – piano och stråkar, låter mer akustiskt\n" ..
    "• MT Power Drum Kit (gratis) – trummor\n" ..
    "• ReaSynth – REAPERs egen enkla synt, om inget annat finns\n\n" ..
    "Förslaget (bocken) gissas från spårets namn, t.ex. \"MIDI – Bas\" → Bas.\n" ..
    "Gamla instrument på spåret byts ut. Effekter (eko, rumsklang) får vara kvar.", "Rätt ljud", 0)
  return
end
local ljud = G.LJUD[val]

-- Är det markerade spåret ett ljudspår (t.ex. en stem)? Då skapas ett nytt MIDI-spår under det.
local function ar_ljudspar(t)
  if spar_namn:match("^MIDI") then return false end
  for i = 0, r.CountTrackMediaItems(t) - 1 do
    local take = r.GetActiveTake(r.GetTrackMediaItem(t, i))
    if take and not r.TakeIsMIDI(take) then return true end
  end
  return false
end

r.Undo_BeginBlock()
if not spar or ar_ljudspar(spar) then
  local index = spar and math.floor(r.GetMediaTrackInfo_Value(spar, "IP_TRACKNUMBER")) or r.CountTracks(0)
  local djup = spar and r.GetMediaTrackInfo_Value(spar, "I_FOLDERDEPTH") or 0
  r.InsertTrackAtIndex(index, true)
  local nytt = r.GetTrack(0, index)
  if spar and djup < 0 then
    r.SetMediaTrackInfo_Value(spar, "I_FOLDERDEPTH", 0)
    r.SetMediaTrackInfo_Value(nytt, "I_FOLDERDEPTH", djup)
  end
  spar, spar_namn = nytt, ""
  r.SetOnlyTrackSelected(spar)
end
if spar_namn == "" or spar_namn:match("^MIDI") then
  r.GetSetMediaTrackInfo_String(spar, "P_NAME", "MIDI – " .. ljud.namn, true)
end
local fx, plugin = G.satt_ljud(spar, ljud)
G.midi_redo(spar)
r.TrackList_AdjustWindows(false)
r.Undo_EndBlock("Stigge: rätt ljud (" .. ljud.namn .. ")", -1)

if fx >= 0 then r.TrackFX_Show(spar, fx, 3) end

local tips = ljud.tips
if plugin == "ReaSynth" then
  tips = "Inget av de bättre instrumenten är installerat, så REAPERs enkla ReaSynth används.\n\n" ..
    "Installera gratis: Vital (vital.audio) – sedan Options → Preferences → Plug-ins → VST → Re-scan, och kör det här igen."
end
if r.GetExtState("Stigge", "visa_ljudtips") ~= "0" then
  local svar = r.ShowMessageBox(ljud.namn .. " → " .. plugin .. "\n\n" .. tips ..
    "\n\nTips: spela på ditt MIDI-keyboard för att höra ljudet medan du letar.\n\nVisa sådana här tips även nästa gång?",
    "Rätt ljud", 4)
  if svar == 7 then r.SetExtState("Stigge", "visa_ljudtips", "0", true) end
end
