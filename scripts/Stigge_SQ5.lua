-- @description Stigge: SQ-bryggan (Allen & Heath SQ5+ / SQ-5 ↔ REAPER)
-- @author Stig Lindbom
-- SQ5+ (och äldre SQ-5) har ett inbyggt ljudkort (USB-B, 32 in / 32 ut vid både 48 och 96 kHz)
-- och tar emot MIDI.
-- Den här bryggan gör det enkelt att:
--  • spela in hela spelningen, en kanal per spår, med rätt namn
--  • spela upp backing/stems från REAPER genom mixern
--  • köra virtuell soundcheck (spela upp inspelningen genom SQ:n igen)
--  • byta scen och tysta/öppna kanaler automatiskt på rätt ställe i låten
-- MIDI-meddelanden enligt Allen & Heaths SQ MIDI Protocol (scen = bank + program change,
-- mute = NRPN MSB 0x00 / LSB = kanal-1).

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
local EXT = "Stigge"

---------------------------------------------------------------- hjälp
local function ljudkort()
  local _, in_namn = r.GetAudioDeviceInfo("IDENT_IN", "")
  local _, ut_namn = r.GetAudioDeviceInfo("IDENT_OUT", "")
  local namn = (in_namn or "") .. " " .. (ut_namn or "")
  local ar_sq = namn:lower():find("sq", 1, true) or namn:lower():find("allen", 1, true)
  return ar_sq, (in_namn ~= "" and in_namn or ut_namn or "okänt"), r.GetNumAudioInputs(), r.GetNumAudioOutputs()
end

local function kolla_ljudkort(behov_in, behov_ut, bara_hjalp)
  local ar_sq, namn, antal_in, antal_ut = ljudkort()
  if not bara_hjalp and ar_sq and antal_in >= (behov_in or 0) and antal_ut >= (behov_ut or 0) then return true end
  local text = bara_hjalp and (ar_sq and ("✓ REAPER pratar redan med SQ:n (" .. namn .. ", " .. antal_in .. " in / " .. antal_ut .. " ut).\n\n") or "") or ar_sq
    and ("REAPER pratar med SQ:n (" .. namn .. "), men ser bara " .. antal_in .. " ingångar och " .. antal_ut .. " utgångar.\n\n")
    or ("REAPER använder just nu ljudkortet \"" .. namn .. "\" – inte SQ5+.\n\n")
  text = text ..
    "Så kopplar du in SQ5+ (en gång):\n" ..
    "1. USB-kabel från SQ:ns USB-B-uttag (bak) till datorn.\n" ..
    "2. Installera Allen & Heaths drivrutin \"SQ USB Audio Driver\" (ASIO) från allen-heath.com.\n" ..
    "3. SQ5+ ger 32 kanaler på USB-B både vid 48 och 96 kHz. (Äldre SQ-5: välj 48 kHz under Setup → Audio för alla 32.)\n" ..
    "4. I REAPER: Options → Preferences → Audio → Device:\n" ..
    "   Audio system: ASIO   ·   ASIO Driver: SQ (Allen & Heath)\n" ..
    "   Klicka \"ASIO Configuration\" om du vill ändra buffert (256 är lagom).\n" ..
    "5. OK – och kör det här igen."
  if bara_hjalp then r.ShowMessageBox(text, "SQ5+-bryggan", 0) return false end
  return r.ShowMessageBox(text .. "\n\nFortsätta ändå?", "SQ5+-bryggan", 4) == 6
end

local function las_namn()
  local s = r.GetExtState(EXT, "sq_namn")
  local t = {}
  for n in (s .. ","):gmatch("([^,]*),") do t[#t + 1] = n:match("^%s*(.-)%s*$") end
  return t, s
end

local function ny_mapp(namn, farg)
  local index = r.CountTracks(0)
  r.InsertTrackAtIndex(index, true)
  local m = r.GetTrack(0, index)
  r.GetSetMediaTrackInfo_String(m, "P_NAME", namn, true)
  r.SetMediaTrackInfo_Value(m, "I_FOLDERDEPTH", 1)
  r.SetTrackColor(m, r.ColorToNative(farg[1], farg[2], farg[3]))
  return m, index
end

-- Valda spår, eller spåren i den markerade mappen
local function valda_spar()
  local t = {}
  for i = 0, r.CountSelectedTracks(0) - 1 do
    local s = r.GetSelectedTrack(0, i)
    if r.GetMediaTrackInfo_Value(s, "I_FOLDERDEPTH") == 1 and r.CountSelectedTracks(0) == 1 then
      -- en mapp: ta alla spår i den
      local idx = math.floor(r.GetMediaTrackInfo_Value(s, "IP_TRACKNUMBER"))
      local djup = 1
      while djup > 0 and idx < r.CountTracks(0) do
        local b = r.GetTrack(0, idx)
        t[#t + 1] = b
        djup = djup + r.GetMediaTrackInfo_Value(b, "I_FOLDERDEPTH")
        idx = idx + 1
      end
      return t
    end
    t[#t + 1] = s
  end
  return t
end

-- Skickar spåret till en hårdvaruutgång på SQ:n (0-baserad kanal), mono eller stereo
local function till_utgang(spar, kanal0, stereo)
  for i = r.GetTrackNumSends(spar, 1) - 1, 0, -1 do r.RemoveTrackSend(spar, 1, i) end
  local s = r.CreateTrackSend(spar, nil)
  r.SetTrackSendInfo_Value(spar, 1, s, "I_DSTCHAN", kanal0 | (stereo and 0 or 1024))
  r.SetTrackSendInfo_Value(spar, 1, s, "I_SRCCHAN", stereo and 0 or 1024)
  r.SetMediaTrackInfo_Value(spar, "B_MAINSEND", 0)
end

---------------------------------------------------------------- MIDI till SQ:n
local function midi_kanal() return (tonumber(r.GetExtState(EXT, "sq_midikanal")) or 1) - 1 end

local function hitta_midiport()
  local sparad = r.GetExtState(EXT, "sq_midiport")
  local namn = {}
  local basta
  for i = 0, 63 do
    local ok, n = r.GetMIDIOutputName(i, "")
    if ok then
      namn[#namn + 1] = { i = i, n = n }
      if n == sparad then basta = i end
      local l = n:lower()
      if not basta and (l:find("sq", 1, true) or l:find("allen", 1, true) or l:find("midi control", 1, true) or l:find("daw control", 1, true)) then
        basta = i
      end
    end
  end
  return basta, namn
end

local function valj_midiport()
  local basta, alla = hitta_midiport()
  if #alla == 0 then
    r.ShowMessageBox(
      "REAPER ser inga MIDI-utgångar.\n\n" ..
      "För att REAPER ska kunna styra SQ:n behövs Allen & Heaths gratisprogram \"MIDI Control\" (eller \"DAW Control\") på datorn. " ..
      "Det kopplar upp sig mot SQ:n via nätverket (samma nätverk, SQ:ns IP-adress står under Setup → Network) och visas sedan som en MIDI-port.\n\n" ..
      "Därefter i REAPER: Options → Preferences → MIDI Devices → högerklicka på porten under \"MIDI outputs\" → Enable.",
      "SQ5+-bryggan", 0)
    return nil
  end
  if basta and r.GetExtState(EXT, "sq_midiport") ~= "" then return basta end
  local rader = { "#Vilken MIDI-port går till SQ:n?" }
  for _, p in ipairs(alla) do rader[#rader + 1] = (p.i == basta and "!" or "") .. p.n end
  local v = G.meny(rader)
  if v < 2 then return nil end
  local p = alla[v - 1]
  r.SetExtState(EXT, "sq_midiport", p.n, true)
  return p.i
end

local function scen_bytes(scen)
  local ch = midi_kanal()
  local s = scen - 1
  return { { 0xB0 | ch, 0x00, (s >> 7) & 0x0F }, { 0xC0 | ch, s & 0x7F } }
end

local function mute_bytes(kanal, pa)
  local ch = midi_kanal()
  local B = 0xB0 | ch
  local nrpn = kanal - 1 -- ingångskanal: MSB 0x00, LSB 0x00 + kanal-1
  return { { B, 0x63, (nrpn >> 7) & 0x7F }, { B, 0x62, nrpn & 0x7F }, { B, 0x06, 0x00 }, { B, 0x26, pa and 1 or 0 } }
end

local function skicka_nu(port, meddelanden)
  if not r.SendMIDIMessageToHardware then return false end
  for _, m in ipairs(meddelanden) do
    local s = ""
    for _, b in ipairs(m) do s = s .. string.char(b) end
    r.SendMIDIMessageToHardware(port, s)
  end
  return true
end

-- Spåret "SQ-styrning" skickar sina MIDI-händelser till SQ:n när låten spelas
local function styrspar(port)
  for i = 0, r.CountTracks(0) - 1 do
    local t = r.GetTrack(0, i)
    local _, n = r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false)
    if n == "SQ-styrning" then
      r.SetMediaTrackInfo_Value(t, "I_MIDIHWOUT", (port << 5))
      return t
    end
  end
  r.InsertTrackAtIndex(0, true)
  local t = r.GetTrack(0, 0)
  r.GetSetMediaTrackInfo_String(t, "P_NAME", "SQ-styrning", true)
  r.SetTrackColor(t, r.ColorToNative(90, 200, 255))
  r.SetMediaTrackInfo_Value(t, "I_MIDIHWOUT", (port << 5)) -- kanal = som i händelserna
  r.SetMediaTrackInfo_Value(t, "B_MAINSEND", 0)
  r.SetMediaTrackInfo_Value(t, "I_HEIGHTOVERRIDE", 40)
  return t
end

local function lagg_midi(spar, pos, etikett, meddelanden)
  local item = r.CreateNewMIDIItemInProj(spar, pos, pos + 0.25, false)
  local take = r.GetActiveTake(item)
  r.GetSetMediaItemTakeInfo_String(take, "P_NAME", etikett, true)
  for i, m in ipairs(meddelanden) do
    local status, ch = m[1] & 0xF0, m[1] & 0x0F
    r.MIDI_InsertCC(take, false, false, i - 1, status, ch, m[2], m[3] or 0) -- en tick isär = rätt ordning
  end
  r.MIDI_Sort(take)
  r.SetMediaItemInfo_Value(item, "I_CUSTOMCOLOR", r.ColorToNative(90, 200, 255) | 0x1000000)
end

---------------------------------------------------------------- 1. spela in spelningen
local function spela_in()
  local namn, csv = las_namn()
  local ok, svar = r.GetUserInputs("Spela in från SQ5+", 2,
    "Antal kanaler (1–32),Kanalnamn i ordning (komma emellan),extrawidth=420",
    (#namn > 1 and #namn or 16) .. "," .. csv)
  if not ok then return end
  local antal_s, namnlista = svar:match("^([^,]*),(.*)$")
  local antal = math.max(1, math.min(32, tonumber(antal_s) or 16))
  r.SetExtState(EXT, "sq_namn", namnlista, true)
  namn = las_namn()
  if not kolla_ljudkort(antal, 0) then return end

  r.Undo_BeginBlock()
  r.PreventUIRefresh(1)
  local mappspar, index = ny_mapp("SQ5+ inspelning " .. os.date("%Y-%m-%d"), { 90, 200, 255 })
  for k = 1, antal do
    r.InsertTrackAtIndex(index + k, true)
    local t = r.GetTrack(0, index + k)
    local n = namn[k] and namn[k] ~= "" and namn[k] or ("Kanal " .. k)
    r.GetSetMediaTrackInfo_String(t, "P_NAME", string.format("%02d %s", k, n), true)
    r.SetMediaTrackInfo_Value(t, "I_RECINPUT", k - 1) -- mono, USB-kanal k
    r.SetMediaTrackInfo_Value(t, "I_RECMODE", 0)
    r.SetMediaTrackInfo_Value(t, "I_RECMON", 0)      -- ingen medhörning – SQ:n sköter det
    r.SetMediaTrackInfo_Value(t, "I_RECARM", 1)
    if k == antal then r.SetMediaTrackInfo_Value(t, "I_FOLDERDEPTH", -1) end
  end
  r.SetOnlyTrackSelected(mappspar)
  r.PreventUIRefresh(-1)
  r.TrackList_AdjustWindows(false)
  r.Undo_EndBlock("Stigge: SQ5+ inspelning (" .. antal .. " kanaler)", -1)

  r.ShowMessageBox(
    antal .. " spår är klara och armade (röda), ett per kanal på SQ:n.\n\n" ..
    "Kontrollera på SQ:n: Setup → Audio → USB-B → att kanal 1–" .. antal .. " skickar Input 1–" .. antal ..
    " (standard). Välj \"Pre-fader / Direct Out\" så påverkar inte faderrörelser inspelningen.\n\n" ..
    "• Spela in: Ctrl+R   ·   Stoppa: mellanslag\n" ..
    "• Titta på mätarna innan – de ska röra sig men aldrig slå i rött.\n" ..
    "• Spara projektet först (Ctrl+S) så hamnar filerna i projektmappen.\n\n" ..
    "Namnen sparas till nästa spelning.", "SQ5+-bryggan", 0)
end

---------------------------------------------------------------- 2. backing genom SQ:n
local function backing()
  local spar = valda_spar()
  if #spar == 0 then
    r.ShowMessageBox("Markera spåren som ska spelas genom SQ:n – t.ex. hela stem-mappen (klicka på mappen) eller några spår (Ctrl+klick).", "SQ5+-bryggan", 0)
    return
  end
  local ok, svar = r.GetUserInputs("Backing till SQ5+", 1, "Första USB-kanal på SQ:n (t.ex. 25),extrawidth=60",
    r.GetExtState(EXT, "sq_backing_start") ~= "" and r.GetExtState(EXT, "sq_backing_start") or "25")
  if not ok then return end
  local start = math.max(1, math.min(31, tonumber(svar) or 25))
  r.SetExtState(EXT, "sq_backing_start", tostring(start), true)
  local ljudspar = {}
  for _, t in ipairs(spar) do if r.GetMediaTrackInfo_Value(t, "I_FOLDERDEPTH") ~= 1 then ljudspar[#ljudspar + 1] = t end end
  if not kolla_ljudkort(0, start + #ljudspar * 2 - 2) then return end

  r.Undo_BeginBlock()
  local lista = {}
  for i, t in ipairs(ljudspar) do
    local kanal = start + (i - 1) * 2
    if kanal > 31 then break end
    till_utgang(t, kanal - 1, true)
    local _, n = r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false)
    lista[#lista + 1] = string.format("• %s → USB %d/%d", n, kanal, kanal + 1)
  end
  r.Undo_EndBlock("Stigge: backing till SQ5+", -1)
  r.ShowMessageBox(
    "Spåren går nu var för sig till SQ:n (stereo):\n" .. table.concat(lista, "\n") ..
    "\n\nPå SQ:n: välj en stereokanal per rad ovan → Processing → Preamp → Source: USB → välj samma USB-kanaler.\n" ..
    "Då kan du mixa backingen på riktiga faders – t.ex. bas lite lägre i lokalen, click bara i in-ears.\n\n" ..
    "Tillbaka till vanligt: markera spåren och kör \"Ångra\" (Ctrl+Z).", "SQ5+-bryggan", 0)
end

---------------------------------------------------------------- 3. virtuell soundcheck
local function soundcheck()
  local spar = valda_spar()
  local ljudspar = {}
  for _, t in ipairs(spar) do if r.GetMediaTrackInfo_Value(t, "I_FOLDERDEPTH") ~= 1 then ljudspar[#ljudspar + 1] = t end end
  if #ljudspar == 0 then
    r.ShowMessageBox("Markera mappen med en inspelad spelning (\"SQ5+ inspelning …\") och kör igen.", "SQ5+-bryggan", 0)
    return
  end
  if not kolla_ljudkort(0, #ljudspar) then return end
  r.Undo_BeginBlock()
  for _, t in ipairs(ljudspar) do
    local nr = tonumber((select(2, r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false))):match("^(%d+)")) or 1
    till_utgang(t, nr - 1, false)
    r.SetMediaTrackInfo_Value(t, "I_RECARM", 0)
  end
  r.Undo_EndBlock("Stigge: virtuell soundcheck", -1)
  r.ShowMessageBox(
    "Klart för virtuell soundcheck: varje inspelat spår spelas tillbaka till samma kanal på SQ:n.\n\n" ..
    "På SQ:n: för varje kanal → Processing → Preamp → Source: USB (samma kanalnummer).\n" ..
    "Tryck play i REAPER – nu låter det som att bandet spelar, och du kan ställa EQ, komp och effekter i lugn och ro.\n\n" ..
    "Glöm inte att byta tillbaka Source till Local på SQ:n före spelningen!\n" ..
    "(Spara gärna två scener: \"Live\" och \"Soundcheck\".)", "SQ5+-bryggan", 0)
end

---------------------------------------------------------------- 4. scenbyte / mute i låten
local function scenbyte(test)
  local port = valj_midiport()
  if not port then return end
  local ok, svar = r.GetUserInputs("Byt scen på SQ5+", 1, "Scennummer (1–300),extrawidth=40", r.GetExtState(EXT, "sq_senaste_scen"))
  if not ok then return end
  local scen = math.max(1, math.min(300, tonumber(svar) or 1))
  r.SetExtState(EXT, "sq_senaste_scen", tostring(scen), true)
  if test then
    if not skicka_nu(port, scen_bytes(scen)) then
      r.ShowMessageBox("Din REAPER-version kan inte skicka MIDI direkt. Uppdatera REAPER, eller använd \"Lägg in scenbyte i låten\".", "SQ5+-bryggan", 0)
    end
    return
  end
  r.Undo_BeginBlock()
  local t = styrspar(port)
  lagg_midi(t, r.GetCursorPosition(), "SQ scen " .. scen, scen_bytes(scen))
  r.Undo_EndBlock("Stigge: SQ scen " .. scen, -1)
  r.UpdateArrange()
end

local function mute_i_lat()
  local port = valj_midiport()
  if not port then return end
  local ok, svar = r.GetUserInputs("Tysta/öppna kanal på SQ5+", 2,
    "Kanal (1–48),Tysta? (ja/nej),extrawidth=40", "1,ja")
  if not ok then return end
  local k, j = svar:match("^([^,]*),(.*)$")
  local kanal = math.max(1, math.min(48, tonumber(k) or 1))
  local pa = (j or ""):lower():find("^j") ~= nil
  r.Undo_BeginBlock()
  local t = styrspar(port)
  lagg_midi(t, r.GetCursorPosition(), (pa and "Tysta " or "Öppna ") .. "kanal " .. kanal, mute_bytes(kanal, pa))
  r.Undo_EndBlock("Stigge: SQ mute kanal " .. kanal, -1)
  r.UpdateArrange()
end

---------------------------------------------------------------- 5. SQ:ns faders styr REAPER
local function faders_hjalp()
  r.ShowMessageBox(
    "SQ5+ kan styra REAPER med sina faders och SoftKeys (play, stopp, spela in):\n\n" ..
    "1. Installera Allen & Heaths gratisprogram \"DAW Control\" på datorn och koppla det till SQ:n (nätverk eller USB).\n" ..
    "   Det skapar MIDI-portar som låtsas vara en Mackie Control-panel.\n" ..
    "2. I REAPER: Options → Preferences → Control/OSC/web → Add →\n" ..
    "   Control surface mode: \"Mackie Control Universal\"\n" ..
    "   MIDI input och output: DAW Control-portarna → OK.\n" ..
    "3. På SQ:n: Setup → Control → välj ett fader-lager som \"DAW Control\" (eller MIDI-strips),\n" ..
    "   och lägg Play / Stop / Record på några SoftKeys.\n\n" ..
    "Nu flyttar SQ:ns faders volymen på REAPER-spåren, och du kan starta inspelningen från mixern.",
    "SQ5+-bryggan", 0)
end

---------------------------------------------------------------- meny
local ar_sq, namn = ljudkort()
local val = G.meny({
  "#SQ5+-bryggan  ·  ljudkort: " .. (ar_sq and "SQ ✓" or namn),
  "Spela in hela spelningen (en kanal per spår)",
  "Spela backing/stems genom SQ:n (egna kanaler)",
  "Virtuell soundcheck (spela upp inspelningen genom SQ:n)",
  "Lägg in scenbyte här i låten",
  "Lägg in tysta/öppna kanal här i låten",
  "Testa: byt scen på SQ:n nu",
  "SQ:ns faders styr REAPER – så gör du",
  "Koppla in SQ5+ första gången – så gör du",
  "Byt MIDI-port / MIDI-kanal",
})
if val == 2 then spela_in()
elseif val == 3 then backing()
elseif val == 4 then soundcheck()
elseif val == 5 then scenbyte(false)
elseif val == 6 then mute_i_lat()
elseif val == 7 then scenbyte(true)
elseif val == 8 then faders_hjalp()
elseif val == 9 then kolla_ljudkort(0, 0, true)
elseif val == 10 then
  r.DeleteExtState(EXT, "sq_midiport", true)
  local ok, k = r.GetUserInputs("SQ5+ MIDI", 1, "MIDI-kanal på SQ:n (Setup → Control → MIDI; standard 1)", tostring(midi_kanal() + 1))
  if ok then r.SetExtState(EXT, "sq_midikanal", tostring(math.max(1, math.min(16, tonumber(k) or 1))), true) end
  valj_midiport()
end
