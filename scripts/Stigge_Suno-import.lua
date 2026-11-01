-- @description Stigge: Suno-import – lägg in alla stems som spår
-- @author Stig Lindbom
-- Välj en av stem-filerna – alla ljudfiler i samma mapp läggs in,
-- ett spår per stem, med namn och färg, i en mapp-spår med låtens namn.

local r = reaper
local G = dofile(({r.get_action_context()})[2]:match("^(.*)[/\\]") .. "/stigge_gemensamt.lua")

local LJUD = { wav = 4, flac = 3, aif = 2, aiff = 2, mp3 = 1, ogg = 1, m4a = 1 }

-- Ordning, sökord och färg per typ av stem. Första träffen vinner,
-- därför ligger "backing" före "vocal".
local TYPER = {
  { ord = { "backing", "kör", "bgv", "harmony", "choir" }, farg = { 255, 160, 200 } },
  { ord = { "vocal", "sång", "vox", "lead vocal", "acapella", "a cappella" }, farg = { 255, 80, 130 } },
  { ord = { "drum", "trum", "kick", "snare", "hat", "beat" }, farg = { 245, 185, 40 } },
  { ord = { "perc" }, farg = { 245, 130, 40 } },
  { ord = { "bass", "bas" }, farg = { 60, 130, 255 } },
  { ord = { "synth", "keyboard", "keys", "piano", "pad", "organ", "orgel" }, farg = { 150, 90, 255 } },
  { ord = { "guitar", "gitarr" }, farg = { 60, 200, 120 } },
  { ord = { "string", "stråk", "brass", "bleck", "horn", "wind" }, farg = { 40, 200, 210 } },
  { ord = { "fx", "effect", "effekt" }, farg = { 170, 170, 170 } },
}
local OVRIGT = { farg = { 120, 120, 140 } }

local function typ_for(namn)
  local l = namn:lower()
  for i, t in ipairs(TYPER) do
    for _, o in ipairs(t.ord) do
      if l:find(o, 1, true) then return i, t end
    end
  end
  return #TYPER + 1, OVRIGT
end

-- Filen kan komma från panelen (dragen och släppt) – annars frågar vi
local ok, fil = true, r.GetExtState("Stigge", "suno_import_fil")
r.DeleteExtState("Stigge", "suno_import_fil", false)
if fil == "" then
  ok, fil = r.GetUserFileNameForRead("", "Välj EN av stem-filerna – hela mappen läggs in", "*.wav;*.flac;*.aif;*.aiff;*.mp3;*.ogg;*.m4a")
end
if not ok or fil == "" then return end
local mapp = fil:match("^(.*)[/\\]")
if not mapp then return end

-- Samla ljudfiler. Finns samma stem både som WAV och MP3 tas WAV.
local basta = {}
local i = 0
while true do
  local f = r.EnumerateFiles(mapp, i)
  if not f then break end
  local bas, ext = f:match("^(.*)%.([^.]+)$")
  local prio = ext and LJUD[ext:lower()]
  if prio then
    if not basta[bas] or basta[bas].prio < prio then
      basta[bas] = { fil = f, bas = bas, prio = prio }
    end
  end
  i = i + 1
end

local stems = {}
for _, s in pairs(basta) do
  -- Suno döper stems till "Låtnamn (Vocals).wav" – plocka ut det inom parentes
  local lat, del = s.bas:match("^(.-)%s*%(([^()]*)%)%s*$")
  s.lat = lat ~= "" and lat or nil
  s.namn = del or s.bas
  s.ordning, s.typ = typ_for(s.namn)
  stems[#stems + 1] = s
end
if #stems == 0 then
  r.ShowMessageBox("Hittade inga ljudfiler i mappen:\n" .. mapp, "Suno-import", 0)
  return
end
table.sort(stems, function(a, b)
  if a.ordning ~= b.ordning then return a.ordning < b.ordning end
  return a.namn:lower() < b.namn:lower()
end)

local latnamn = stems[1].lat or mapp:match("([^/\\]+)$") or "Suno"

local tempo_nu = r.Master_GetTempo()

-- Gissa tempo och tonart om de står i fil- eller mappnamnet, t.ex. "126 bpm" eller "A minor"
local hela = (mapp .. " " .. fil):lower()
local gissad_bpm = hela:match("(%d%d%d?)%s*bpm") or ""
local _, sparad_ton = r.GetProjExtState(0, "Stigge", "tonart")

local svarat, svar = r.GetUserInputs("Suno-import – " .. #stems .. " stems hittade", 2,
  "Tempo i BPM (står i Suno-prompten),Tonart (t.ex. A-moll – valfritt),extrawidth=80",
  gissad_bpm .. "," .. sparad_ton)
if not svarat then return end
local svar_bpm, svar_ton = svar:match("^([^,]*),(.*)$")
local bpm = tonumber(((svar_bpm or ""):gsub("%s", "")))
r.SetProjExtState(0, "Stigge", "tonart", (svar_ton or ""):match("^%s*(.-)%s*$"))

local pos = r.GetCursorPosition()

r.Undo_BeginBlock()
r.PreventUIRefresh(1)

if bpm and bpm > 20 and bpm < 400 and math.abs(bpm - tempo_nu) > 0.001 then
  r.SetCurrentBPM(0, bpm, true)
end

local index = r.CountTracks(0)
r.InsertTrackAtIndex(index, true)
local mappspar = r.GetTrack(0, index)
r.GetSetMediaTrackInfo_String(mappspar, "P_NAME", latnamn .. " (Suno)", true)
r.SetMediaTrackInfo_Value(mappspar, "I_FOLDERDEPTH", 1)
r.SetTrackColor(mappspar, r.ColorToNative(70, 70, 90))

local sista
for n, s in ipairs(stems) do
  local idx = index + n
  r.InsertTrackAtIndex(idx, true)
  local spar = r.GetTrack(0, idx)
  r.GetSetMediaTrackInfo_String(spar, "P_NAME", s.namn, true)
  r.SetTrackColor(spar, r.ColorToNative(s.typ.farg[1], s.typ.farg[2], s.typ.farg[3]))
  r.SetOnlyTrackSelected(spar)
  r.Main_OnCommand(40914, 0) -- gör valt spår till "senast rört"
  r.SetEditCurPos(pos, false, false)
  r.InsertMedia(mapp .. "/" .. s.fil, 0)
  sista = spar
end
if sista then r.SetMediaTrackInfo_Value(sista, "I_FOLDERDEPTH", -1) end

r.SetEditCurPos(pos, false, false)
r.SetOnlyTrackSelected(mappspar)
r.PreventUIRefresh(-1)
r.TrackList_AdjustWindows(false)
r.UpdateArrange()
r.Undo_EndBlock("Stigge: Suno-import (" .. #stems .. " stems)", -1)

G.fraga_andningar()
