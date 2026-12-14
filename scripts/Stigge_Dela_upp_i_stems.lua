-- @description Stigge: Dela upp låten i stems (AI via fal.ai)
-- @author Stig Lindbom
-- Markera Suno-låten (WAV/MP3) på tidslinjen och kör. Låten skickas till
-- fal.ai (Demucs) som delar upp den i sång, trummor, bas, gitarr, piano och övrigt.
-- Varje del blir ett eget spår, exakt i linje med originalet.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")

local MODELL = "fal-ai/demucs"
local PRIS_PER_SEK = 0.0007 -- USD
local KR_PER_USD = 10.5

local SVENSKA = {
  vocals = "Original-sång", drums = "Trummor", bass = "Bas", guitar = "Gitarr",
  piano = "Piano", other = "Övrigt",
}
local FARG = {
  vocals = { 255, 80, 130 }, drums = { 245, 185, 40 }, bass = { 60, 130, 255 },
  guitar = { 60, 200, 120 }, piano = { 150, 90, 255 }, other = { 120, 120, 140 },
}
local ORDNING = { vocals = 1, drums = 2, bass = 3, guitar = 4, piano = 5, other = 6 }

---------------------------------------------------------------- 1. Vilken fil?
local item = r.GetSelectedMediaItem(0, 0)
local fil, start, langd
if item then
  local take = r.GetActiveTake(item)
  if take and not r.TakeIsMIDI(take) then
    local kalla = r.GetMediaItemTake_Source(take)
    local foralder = r.GetMediaSourceParent(kalla)
    if foralder then kalla = foralder end
    fil = r.GetMediaSourceFileName(kalla, "")
    langd = r.GetMediaSourceLength(kalla)
    start = r.GetMediaItemInfo_Value(item, "D_POSITION") - r.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS")
  end
end
if not fil or fil == "" then
  local ok, vald = r.GetUserFileNameForRead("", "Välj låten som ska delas upp (WAV/MP3)", "*.wav;*.mp3;*.flac;*.aif;*.aiff")
  if not ok or vald == "" then return end
  fil = vald
  start = r.GetCursorPosition()
  item = nil
end
if not r.file_exists(fil) then
  r.ShowMessageBox("Hittar inte filen:\n" .. fil, "Dela upp i stems", 0)
  return
end
local ext = (fil:match("%.([^.]+)$") or "wav"):lower()
local TYP = { wav = "audio/wav", mp3 = "audio/mpeg", flac = "audio/flac", aif = "audio/aiff", aiff = "audio/aiff" }
local filnamn = fil:match("([^/\\]+)$")
local latnamn = filnamn:gsub("%.[^.]+$", "")

---------------------------------------------------------------- 2. Nyckel och pris
local nyckel = G.fal_nyckel()
if not nyckel then return end

if not langd then
  local src = r.PCM_Source_CreateFromFile(fil)
  if src then langd = r.GetMediaSourceLength(src); r.PCM_Source_Destroy(src) end
end
langd = langd or 240
local kr = langd * PRIS_PER_SEK * KR_PER_USD -- grundpris; justeras efter vald kvalitet
-- Kvalitet: den finjusterade modellen ger renare sång/trummor/bas; 6-delarsmodellen ger även gitarr och piano men läcker mer
local kval = G.meny({
  "#Hur ska låten delas upp?",
  "!Bästa kvalitet – 4 delar: sång, trummor, bas, övrigt   (rekommenderas)",
  "Fler delar – 6: sång, trummor, bas, gitarr, piano, övrigt   (mer läckage mellan delarna)",
})
if kval < 2 then return end
-- OBS: htdemucs_ft har bara 4 delar – utan "stems" ber fal om gitarr/piano och svarar med fel (upptäckt 14 dec)
local DEMUCS = kval == 2 and { model = "htdemucs_ft", shifts = 4, overlap = 0.5, delar = "sång · trummor · bas · övrigt",
                               stems = '["vocals","drums","bass","other"]' }
                          or { model = "htdemucs_6s", shifts = 2, overlap = 0.25, delar = "sång · trummor · bas · gitarr · piano · övrigt",
                               stems = '["vocals","drums","bass","guitar","piano","other"]' }
kr = kr * (kval == 2 and 2 or 1.5) -- fler genomräkningar tar längre tid; uppskattning

local svar = r.ShowMessageBox(string.format(
  "Låt: %s (%d:%02d)\n\n" ..
  "Den skickas till fal.ai, där AI:n (Demucs) delar upp den i:\n" ..
  DEMUCS.delar .. "\n\n" ..
  "Kostnad: ca %.2f kr (dras från dina fal-credits)\n" ..
  "Tid: ca 2–6 minuter. Du kan jobba vidare i REAPER under tiden.\n\n" ..
  "Obs: filen ligger kvar på fal.ai:s server i ca 7 dagar.\n\nStarta?",
  filnamn, math.floor(langd / 60), math.floor(langd % 60), kr), "Dela upp i stems", 1)
if svar ~= 1 then return end

---------------------------------------------------------------- 3. Stegen i bakgrunden
local AUTH = '-H "Authorization: Key ' .. nyckel .. '"'
local JSON = '-H "Content-Type: application/json"'
local function curl(argument, bas)
  return 'curl.exe -sS --retry 2 ' .. argument .. ' -o "' .. G.win(bas) .. '.ut" 2> "' .. G.win(bas) .. '.fel"'
end
local function bas(namn) return G.TMP .. "/" .. namn end

local steg, jobb, upload, fil_url, stems = "uppladdning-start", nil, nil, nil, {}
local status = "Förbereder uppladdning …"
local t0 = r.time_precise()
local aktivt, nasta_paus
local nedladdningar, mal_mapp

local function avbryt(meddelande)
  G.logg("Dela upp i stems – fel: " .. meddelande)
  steg = "fel"
  status = meddelande
  gfx.quit()
  r.ShowMessageBox(meddelande, "Dela upp i stems", 0)
end

local function las_svar(namn)
  local t = G.las(bas(namn) .. ".ut") or ""
  local data = G.json(t)
  if type(data) ~= "table" then
    local fel = G.las(bas(namn) .. ".fel") or ""
    return nil, (t ~= "" and t or fel):sub(1, 400)
  end
  if data.detail or data.error then
    local d = data.detail or data.error
    if type(d) == "table" then d = (d[1] and d[1].msg) or d.message or "okänt fel" end
    return nil, tostring(d)
  end
  return data
end

-- Hitta alla ljudfiler i svaret, med nyckeln de ligger under (vocals, drums …)
local function hitta_stems(o, nyckelnamn, ut)
  if type(o) ~= "table" then return end
  if type(o.url) == "string" then
    ut[#ut + 1] = { namn = nyckelnamn or ("stem" .. (#ut + 1)), url = o.url }
    return
  end
  for k, v in pairs(o) do
    hitta_stems(v, type(k) == "string" and k or nyckelnamn, ut)
  end
end

local function satt_in_stems()
  table.sort(nedladdningar, function(a, b)
    return (ORDNING[a.namn] or 9) < (ORDNING[b.namn] or 9)
  end)
  r.Undo_BeginBlock()
  r.PreventUIRefresh(1)
  local index = r.CountTracks(0)
  if item then
    index = math.floor(r.GetMediaTrackInfo_Value(r.GetMediaItem_Track(item), "IP_TRACKNUMBER"))
    r.SetMediaItemInfo_Value(item, "B_MUTE", 1) -- originalet tystas, stems tar över
  end
  r.InsertTrackAtIndex(index, true)
  local foralder = r.GetTrack(0, index)
  r.GetSetMediaTrackInfo_String(foralder, "P_NAME", latnamn .. " (stems)", true)
  r.SetMediaTrackInfo_Value(foralder, "I_FOLDERDEPTH", 1)
  r.SetTrackColor(foralder, r.ColorToNative(70, 70, 90))
  local sista
  for n, s in ipairs(nedladdningar) do
    r.InsertTrackAtIndex(index + n, true)
    local spar = r.GetTrack(0, index + n)
    r.GetSetMediaTrackInfo_String(spar, "P_NAME", SVENSKA[s.namn] or s.namn, true)
    local f = FARG[s.namn] or { 120, 120, 140 }
    r.SetTrackColor(spar, r.ColorToNative(f[1], f[2], f[3]))
    r.SetOnlyTrackSelected(spar)
    r.Main_OnCommand(40914, 0)
    r.SetEditCurPos(start, false, false)
    r.InsertMedia(s.fil, 0)
    sista = spar
  end
  if sista then r.SetMediaTrackInfo_Value(sista, "I_FOLDERDEPTH", -1) end
  r.SetOnlyTrackSelected(foralder)
  r.PreventUIRefresh(-1)
  r.TrackList_AdjustWindows(false)
  r.UpdateArrange()
  r.Undo_EndBlock("Stigge: dela upp i stems", -1)
end

local function nasta_steg()
  if aktivt and not G.klart(aktivt) then return end
  local sek = r.time_precise() - t0

  if steg == "uppladdning-start" then
    local body = '{"content_type":"' .. (TYP[ext] or "audio/wav") .. '","file_name":' ..
      G.json_strang("stigge-" .. os.time() .. "." .. ext) .. '}'
    G.skriv(bas("init-body") .. ".json", body)
    aktivt = G.starta("init", { curl('-X POST ' .. AUTH .. ' ' .. JSON .. ' --data-binary "@' ..
      G.win(bas("init-body")) .. '.json" "https://rest.alpha.fal.ai/storage/upload/initiate?storage_type=fal-cdn-v3"', bas("init")) })
    steg = "uppladdning"
    status = "Förbereder uppladdning …"

  elseif steg == "uppladdning" then
    local data, fel = las_svar("init")
    if not data or not data.upload_url then
      local l = (fel or ""):lower()
      if l:find("auth") or l:find("key") or l:find("401") or l:find("unauthor") then
        r.DeleteExtState("Stigge", "fal_nyckel", true)
        return avbryt("fal.ai godkände inte nyckeln.\n\nKör verktyget igen och klistra in nyckeln på nytt (den finns i backoffice → 🔐 Valv).")
      end
      return avbryt("Kunde inte starta uppladdningen till fal.ai:\n\n" .. tostring(fel))
    end
    upload, fil_url = data.upload_url, data.file_url
    aktivt = G.starta("put", { curl('-f -X PUT -H "Content-Type: ' .. (TYP[ext] or "audio/wav") .. '" --data-binary "@' ..
      G.win(fil) .. '" "' .. upload .. '"', bas("put")) })
    steg = "skicka-jobb"
    status = "Laddar upp låten till fal.ai …"

  elseif steg == "skicka-jobb" then
    local fel = G.las(bas("put") .. ".fel") or ""
    if fel:match("%S") then return avbryt("Uppladdningen misslyckades:\n\n" .. fel:sub(1, 400)) end
    -- WAV ger bättre kvalitet än standardvalet MP3 (fal-ai/demucs: output_format "wav" | "mp3")
    G.skriv(bas("jobb-body") .. ".json", '{"audio_url":' .. G.json_strang(fil_url) ..
      ',"output_format":"wav","model":"' .. DEMUCS.model .. '","shifts":' .. DEMUCS.shifts .. ',"overlap":' .. DEMUCS.overlap .. ',"stems":' .. DEMUCS.stems .. '}')
    aktivt = G.starta("jobb", { curl('-X POST ' .. AUTH .. ' ' .. JSON .. ' --data-binary "@' ..
      G.win(bas("jobb-body")) .. '.json" "https://queue.fal.run/' .. MODELL .. '"', bas("jobb")) })
    steg = "vanta-jobb"
    status = "Skickar till AI:n …"

  elseif steg == "vanta-jobb" then
    local data, fel = las_svar("jobb")
    if not data or not data.status_url then return avbryt("fal.ai tog inte emot jobbet:\n\n" .. tostring(fel)) end
    jobb = data
    steg = "kolla-status"
    status = "AI:n delar upp låten …"
    aktivt = nil

  elseif steg == "kolla-status" then
    if not aktivt then
      aktivt = G.starta("status", { curl(AUTH .. ' "' .. jobb.status_url .. '"', bas("status")) })
      return
    end
    local data, fel = las_svar("status")
    aktivt = nil
    if not data then return avbryt("Kunde inte läsa status från fal.ai:\n\n" .. tostring(fel)) end
    if data.status == "COMPLETED" then
      aktivt = G.starta("svar", { curl(AUTH .. ' "' .. jobb.response_url .. '"', bas("svar")) })
      steg = "hamta-svar"
      status = "Klart! Hämtar resultatet …"
    else
      status = data.status == "IN_QUEUE"
        and ("I kö" .. (data.queue_position and (" (plats " .. (data.queue_position + 1) .. ")") or "") .. " …")
        or "AI:n delar upp låten …"
      if sek > 20 * 60 then return avbryt("Det har tagit över 20 minuter. Kolla på fal.ai under Requests.") end
      -- vänta ca 3 s mellan kollarna
      local vanta_till = r.time_precise() + 3
      steg = "paus"
      local function vidare() if r.time_precise() < vanta_till then return false end steg = "kolla-status" return true end
      nasta_paus = vidare
    end

  elseif steg == "paus" then
    nasta_paus()

  elseif steg == "hamta-svar" then
    local data, fel = las_svar("svar")
    if not data then return avbryt("fal.ai svarade inte som väntat:\n\n" .. tostring(fel)) end
    hitta_stems(data, nil, stems)
    if #stems == 0 then return avbryt("fal.ai svarade utan några ljudfiler.") end
    local projmapp = r.GetProjectPath("")
    mal_mapp = projmapp .. "/Stems/" .. latnamn:gsub('[<>:"/\\|?*]', "_")
    r.RecursiveCreateDirectory(mal_mapp, 0)
    local rader = {}
    nedladdningar = {}
    for _, s in ipairs(stems) do
      local e = (s.url:match("%.(%w+)$") or s.url:match("%.(%w+)%?") or "wav"):lower()
      if not ({ wav = 1, mp3 = 1, flac = 1, ogg = 1 })[e] then e = "wav" end
      local ut = mal_mapp .. "/" .. (SVENSKA[s.namn] or s.namn) .. "." .. e
      rader[#rader + 1] = 'curl.exe -sS -f --retry 2 -L -o "' .. G.win(ut) .. '" "' .. s.url .. '"'
      nedladdningar[#nedladdningar + 1] = { namn = s.namn, fil = ut }
    end
    aktivt = G.starta("ladda-ner", rader)
    steg = "satt-in"
    status = "Laddar ner " .. #stems .. " stems …"

  elseif steg == "satt-in" then
    local finns = {}
    for _, s in ipairs(nedladdningar) do if r.file_exists(s.fil) then finns[#finns + 1] = s end end
    if #finns == 0 then return avbryt("Kunde inte ladda ner stems från fal.ai:\n\n" .. (G.las(bas("ladda-ner") .. ".fel") or "")) end
    nedladdningar = finns
    satt_in_stems()
    steg = "klar"
    gfx.quit()
    local lista = {}
    for _, s in ipairs(nedladdningar) do lista[#lista + 1] = "• " .. (SVENSKA[s.namn] or s.namn) end
    r.ShowMessageBox(
      "Klart! Låten är uppdelad i " .. #nedladdningar .. " spår:\n" .. table.concat(lista, "\n") ..
      "\n\nOriginalet är tystat (mute) så att inget låter dubbelt.\n" ..
      "Filerna sparades i:\n" .. mal_mapp ..
      "\n\nNu kan du välja att lägga in naturliga andetag i sången.", "Dela upp i stems", 0)
    G.fraga_andningar()
  end
end

---------------------------------------------------------------- 4. Ett litet fönster som visar hur det går
gfx.init("Stigge – delar upp i stems", 520, 150)
gfx.setfont(1, "Segoe UI", 20, string.byte("b"))
gfx.setfont(2, "Segoe UI", 15)

local function loop()
  if steg == "klar" or steg == "fel" then return end
  local c = gfx.getchar()
  if c < 0 then
    -- Fönstret stängt: jobbet fortsätter ändå tyst i bakgrunden
  else
    local sek = r.time_precise() - t0
    gfx.set(0.08, 0.08, 0.1, 1); gfx.rect(0, 0, gfx.w, gfx.h, 1)
    gfx.setfont(1); gfx.set(1, 1, 1, 1); gfx.x, gfx.y = 20, 20; gfx.drawstr(latnamn)
    gfx.setfont(2); gfx.set(0.96, 0.77, 0.1, 1); gfx.x, gfx.y = 20, 58; gfx.drawstr(status)
    gfx.set(0.6, 0.6, 0.65, 1); gfx.x, gfx.y = 20, 90
    gfx.drawstr(string.format("%d:%02d   ·   du kan jobba vidare i REAPER under tiden", math.floor(sek / 60), math.floor(sek % 60)))
    -- pulserande stapel
    local p = (sek % 2) / 2
    gfx.set(0.25, 0.25, 0.3, 1); gfx.rect(20, 120, gfx.w - 40, 6, 1)
    gfx.set(0.96, 0.77, 0.1, 1); gfx.rect(20 + (gfx.w - 100) * p, 120, 60, 6, 1)
    gfx.update()
  end
  local ok, fel = pcall(nasta_steg)
  if not ok then return avbryt("Något gick fel:\n\n" .. tostring(fel)) end
  r.defer(loop)
end

loop()
