-- Stigge AI – API-lagret mellan panelen/stegen och AI-motorerna (fal, Claude …)
-- Stegen pratar BARA med det här lagret, aldrig direkt med fal eller Claude.
--
--   AI.starta(lage, indata, inst) → jobb (eller nil, felmeddelande)
--   AI.status(jobb)               → "köar"|"kör"|"klar"|"fel", procent, meddelande
--   AI.resultat(jobb)             → { typ = "wav"|"midi"|"rapport", filer = {...}, varianter = {...}, seeds = {...}, kostnad_kr }
--   AI.pris(lage, indata, inst)   → uppskattning i kr
--   AI.avbryt(jobb)
--
-- Indata (samma form för alla motorer): ljud, text, lattext, langd_s, styrka, varianter,
-- tempo, tonart, taktart, midi_kontext, beskrivning, instrument, takter
--
-- En motor = scripts/motor_<namn>.lua med funktionerna starta/status/resultat/pris.
-- Ny modell = ny motorfil + byt namn i MOTORER nedan. Panelen behöver inte ändras.

local r = reaper
local AI = {}
local mapp = ({ r.get_action_context() })[2]:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
AI.G = G

AI.KR_PER_USD = 10.5

AI.MOTORER = {
  generate  = "fal_ace_step",
  continue  = "fal_ace_step_outpaint",
  transform = "fal_ace_step_a2a",
  listen    = "lokal_analys_claude",
  stamma    = "claude_midi",
  resing    = "fal_ace_step_a2a",
  transkribera = "fal_whisper",
  plocka    = "fal_sam_audio",
}

AI.LAGEN = {
  generate  = "Skapa låt (text + stil → låt med sång)",
  continue  = "Förläng markerat ljud",
  transform = "Gör om markerat ljud (\"mörkare\", ny stil …)",
  listen    = "Lyssna och analysera (tempo, tonart, ackord, delar)",
  stamma    = "Ny stämma: bas, trummor, synt, keys …",
  resing    = "Byt ord i sången (samma melodi och röst)",
  transkribera = "Lyssna ut orden i sången",
  plocka    = "Plocka ut ett instrument (stråkar, synt, kör …)",
}

local laddade = {}
local function motor(lage)
  local namn = AI.MOTORER[lage]
  if not namn then return nil, "okänt läge: " .. tostring(lage) end
  if laddade[namn] then return laddade[namn] end
  local fil = mapp .. "/motor_" .. namn .. ".lua"
  if not r.file_exists(fil) then return nil, "\"" .. (AI.LAGEN[lage] or lage) .. "\" kommer i en senare version." end
  local ok, m = pcall(dofile, fil)
  if not ok then G.logg("Motor " .. namn .. " kunde inte laddas: " .. tostring(m)) return nil, "motorn kunde inte laddas" end
  laddade[namn] = m
  return m
end
function AI.finns(lage) return r.file_exists(mapp .. "/motor_" .. (AI.MOTORER[lage] or "?") .. ".lua") end

---------------------------------------------------------------- nycklar (läses bara här, loggas aldrig)
function AI.nyckel(tjanst)
  local id = tjanst == "claude" and "claude_nyckel" or "fal_nyckel"
  local k = r.GetExtState("Stigge", id)
  if k == "" then return nil end
  return k
end

---------------------------------------------------------------- kostnader
-- Sparas per tjänst och månad i ExtState. Saldo: senast inskrivna saldo minus det som förbrukats sedan dess.
local function manad() return os.date("%Y-%m") end

function AI.kostnad(tjanst, usd, steg)
  usd = tonumber(usd) or 0
  if usd <= 0 then return end
  local nyckel = "kostnad_" .. tjanst .. "_" .. manad()
  local tot = (tonumber(r.GetExtState("Stigge", nyckel)) or 0) + usd
  r.SetExtState("Stigge", nyckel, string.format("%.6f", tot), true)
  r.SetExtState("Stigge", "kostnad_" .. tjanst .. "_senaste", string.format("%.6f", usd), true)
  local sedan = (tonumber(r.GetExtState("Stigge", "saldo_" .. tjanst .. "_forbrukat")) or 0) + usd
  r.SetExtState("Stigge", "saldo_" .. tjanst .. "_forbrukat", string.format("%.6f", sedan), true)
  -- de 10 senaste körningarna
  local logg = G.json(r.GetExtState("Stigge", "kostnad_logg")) or {}
  table.insert(logg, 1, { d = os.date("%d/%m %H:%M"), t = tjanst, s = steg or "", kr = usd * AI.KR_PER_USD })
  while #logg > 10 do table.remove(logg) end
  r.SetExtState("Stigge", "kostnad_logg", G.json_skriv(G.lista(logg)), true)
  G.logg(string.format("Kostnad %s (%s): %.4f USD", tjanst, steg or "", usd))
end

function AI.satt_saldo(tjanst, usd)
  r.SetExtState("Stigge", "saldo_" .. tjanst, string.format("%.2f", usd), true)
  r.SetExtState("Stigge", "saldo_" .. tjanst .. "_forbrukat", "0", true)
end

function AI.kostnadsinfo(tjanst)
  local senaste = (tonumber(r.GetExtState("Stigge", "kostnad_" .. tjanst .. "_senaste")) or 0) * AI.KR_PER_USD
  local denna = (tonumber(r.GetExtState("Stigge", "kostnad_" .. tjanst .. "_" .. manad())) or 0) * AI.KR_PER_USD
  local saldo = tonumber(r.GetExtState("Stigge", "saldo_" .. tjanst))
  if saldo then saldo = saldo - (tonumber(r.GetExtState("Stigge", "saldo_" .. tjanst .. "_forbrukat")) or 0) end
  return senaste, denna, saldo
end

function AI.kostnadslogg()
  local l = G.json(r.GetExtState("Stigge", "kostnad_logg"))
  return type(l) == "table" and l or {}
end

function AI.kr(kr) return (string.format("%.2f", kr or 0):gsub("%.", ",")) .. " kr" end

---------------------------------------------------------------- felöversättning (svenska)
function AI.fel_text(tjanst, svar, curlfel)
  if type(svar) ~= "table" then
    if curlfel and curlfel:match("%S") then return "Ingen kontakt med " .. tjanst .. " (internet?). " .. curlfel:sub(1, 120) end
    return "Fick inget begripligt svar från " .. tjanst .. ". Försök igen om en stund."
  end
  local d = svar.detail or (svar.error and (svar.error.message or svar.error.type)) or svar.message
  if type(d) == "table" then d = (d[1] and d[1].msg) or d.message or G.json_skriv(d) end
  d = tostring(d or "okänt fel")
  local l = d:lower()
  if l:find("locked") then return tjanst .. "-kontot är låst. Kontakta " .. tjanst .. "s support." end
  if l:find("balance") or l:find("credit") or l:find("insufficient") or l:find("payment") then
    return "Saldot hos " .. tjanst .. " är slut – fyll på under Billing."
  end
  if l:find("key") or l:find("auth") or l:find("unauthor") or l:find("no user") then
    return tjanst .. " godkände inte nyckeln. Klicka på punkten \"" .. tjanst .. "\" i panelens systemkoll och klistra in den igen."
  end
  if l:find("overload") or l:find("rate") then return tjanst .. " är upptagen just nu – försök igen om en halv minut." end
  return tjanst .. " svarade: " .. d:sub(1, 200)
end

---------------------------------------------------------------- fal: uppladdning + kö (icke-blockerande)
-- Ett fal-jobb går stegvis: (ladda upp) → skicka → kolla status → hämta svar → ladda ner filer.
-- AI.fal_steg(jobb) flyttar jobbet ett steg när förra bakgrundsjobbet är klart.

local function curl(arg, bas)
  return 'curl.exe -sS --retry 2 ' .. arg .. ' -o "' .. G.win(bas) .. '.ut" 2> "' .. G.win(bas) .. '.fel"'
end
local function svar_fran(bas)
  local t = G.las(bas .. ".ut") or ""
  return G.json(t), G.las(bas .. ".fel")
end
local TYP = { wav = "audio/wav", mp3 = "audio/mpeg", flac = "audio/flac", aif = "audio/aiff", aiff = "audio/aiff" }

-- jobb: { id, modell, body (table), ljudfil? , ljudfalt?, ut_mapp, ut_namn, ... }
function AI.fal_nytt(id, modell, body, ljudfil, ljudfalt)
  return { id = id, modell = modell, body = body, ljudfil = ljudfil, ljudfalt = ljudfalt or "audio_url",
    steg = ljudfil and "upp_init" or "skicka", tillstand = "köar", meddelande = "Förbereder …", t0 = r.time_precise() }
end

function AI.fal_steg(j)
  if j.tillstand == "klar" or j.tillstand == "fel" then return end
  if j.aktivt and not G.klart(j.aktivt) then return end
  local nyckel = AI.nyckel("fal")
  if not nyckel then j.tillstand, j.meddelande = "fel", "fal-nyckeln saknas – klicka på punkten \"fal\" i systemkollen." return end
  local AUTH = '-H "Authorization: Key ' .. nyckel .. '"'
  local JSON = '-H "Content-Type: application/json"'
  local bas = G.TMP .. "/ai-" .. j.id .. "-" .. j.steg
  local function fel(t) j.tillstand, j.meddelande = "fel", t; G.logg("AI " .. j.id .. ": " .. t) end

  if j.steg == "upp_init" then
    local ext = (j.ljudfil:match("%.([^.]+)$") or "wav"):lower()
    j.ctyp = TYP[ext] or "audio/wav"
    G.skriv(bas .. ".json", '{"content_type":"' .. j.ctyp .. '","file_name":' .. G.json_strang("stigge-" .. os.time() .. "." .. ext) .. '}')
    j.aktivt = G.starta("ai-" .. j.id .. "-init", { curl('-X POST ' .. AUTH .. ' ' .. JSON .. ' --data-binary "@' .. G.win(bas) .. '.json" "https://rest.alpha.fal.ai/storage/upload/initiate?storage_type=fal-cdn-v3"', G.TMP .. "/ai-" .. j.id .. "-init") })
    j.steg, j.tillstand, j.meddelande = "upp_put", "kör", "Laddar upp ljudet …"
  elseif j.steg == "upp_put" then
    local d, f = svar_fran(G.TMP .. "/ai-" .. j.id .. "-init")
    if type(d) ~= "table" or not d.upload_url then return fel(AI.fel_text("fal", d, f)) end
    j.body[j.ljudfalt] = d.file_url
    j.aktivt = G.starta("ai-" .. j.id .. "-put", { curl('-f -X PUT -H "Content-Type: ' .. j.ctyp .. '" --data-binary "@' .. G.win(j.ljudfil) .. '" "' .. d.upload_url .. '"', G.TMP .. "/ai-" .. j.id .. "-put") })
    j.steg = "skicka"
  elseif j.steg == "skicka" then
    if j.ljudfil then
      local f = G.las(G.TMP .. "/ai-" .. j.id .. "-put.fel") or ""
      if f:match("%S") then return fel("Uppladdningen misslyckades: " .. f:sub(1, 150)) end
    end
    G.skriv(bas .. ".json", G.json_skriv(j.body))
    j.aktivt = G.starta("ai-" .. j.id .. "-jobb", { curl('-X POST ' .. AUTH .. ' ' .. JSON .. ' --data-binary "@' .. G.win(bas) .. '.json" "https://queue.fal.run/' .. j.modell .. '"', G.TMP .. "/ai-" .. j.id .. "-jobb") })
    j.steg, j.tillstand, j.meddelande = "jobb", "kör", "Skickar till AI:n …"
  elseif j.steg == "jobb" then
    local d, f = svar_fran(G.TMP .. "/ai-" .. j.id .. "-jobb")
    if type(d) ~= "table" or not d.status_url then return fel(AI.fel_text("fal", d, f)) end
    j.status_url, j.response_url, j.aktivt, j.steg = d.status_url, d.response_url, nil, "status"
    j.nasta_koll = 0
  elseif j.steg == "status" then
    if j.aktivt then
      local d, f = svar_fran(G.TMP .. "/ai-" .. j.id .. "-status")
      j.aktivt = nil
      if type(d) ~= "table" or not d.status then return fel(AI.fel_text("fal", d, f)) end
      if d.status == "COMPLETED" then
        j.aktivt = G.starta("ai-" .. j.id .. "-svar", { curl(AUTH .. ' "' .. j.response_url .. '"', G.TMP .. "/ai-" .. j.id .. "-svar") })
        j.steg, j.meddelande = "svar", "Klar – hämtar resultatet …"
        return
      end
      j.tillstand = d.status == "IN_QUEUE" and "köar" or "kör"
      j.meddelande = d.status == "IN_QUEUE" and ("I kö" .. (d.queue_position and (" (plats " .. (d.queue_position + 1) .. ")") or "") .. " …") or "AI:n arbetar …"
      if r.time_precise() - j.t0 > 20 * 60 then return fel("Det tog över 20 minuter – kolla på fal.ai under Requests.") end
      j.nasta_koll = r.time_precise() + 2.5
      return
    end
    if r.time_precise() >= (j.nasta_koll or 0) then
      j.aktivt = G.starta("ai-" .. j.id .. "-status", { curl(AUTH .. ' "' .. j.status_url .. '"', G.TMP .. "/ai-" .. j.id .. "-status") })
    end
  elseif j.steg == "svar" then
    local d, f = svar_fran(G.TMP .. "/ai-" .. j.id .. "-svar")
    if type(d) ~= "table" or d.detail then return fel(AI.fel_text("fal", d, f)) end
    j.data = d
    if j.bara_data then j.tillstand, j.meddelande, j.aktivt = "klar", "Klar", nil return end -- t.ex. taligenkänning: inget att ladda ner
    -- hitta ljudfiler i svaret
    local urls = {}
    local function hitta(o, k)
      if type(o) ~= "table" then return end
      if type(o.url) == "string" then urls[#urls + 1] = { namn = k, url = o.url } return end
      for kk, v in pairs(o) do hitta(v, type(kk) == "string" and kk or k) end
    end
    hitta(d)
    if #urls == 0 then return fel("AI:n svarade utan ljudfil.") end
    r.RecursiveCreateDirectory(j.ut_mapp, 0)
    local rader = {}
    j.filer = {}
    for i, u in ipairs(urls) do
      local ext = (u.url:match("%.(%w+)$") or u.url:match("%.(%w+)%?") or "wav"):lower()
      if not ({ wav = 1, mp3 = 1, flac = 1, ogg = 1 })[ext] then ext = "wav" end
      local fil = j.ut_mapp .. "/" .. j.ut_namn .. (#urls > 1 and (" " .. (u.namn or i)) or "") .. "." .. ext
      rader[#rader + 1] = 'curl.exe -sS -f --retry 2 -L -o "' .. G.win(fil) .. '" "' .. u.url .. '"'
      j.filer[#j.filer + 1] = fil
    end
    j.aktivt = G.starta("ai-" .. j.id .. "-ner", rader)
    j.steg, j.meddelande = "ner", "Laddar ner …"
  elseif j.steg == "ner" then
    local finns = {}
    for _, f in ipairs(j.filer) do if r.file_exists(f) then finns[#finns + 1] = f end end
    if #finns == 0 then return fel("Resultatet kunde inte laddas ner. Försök igen.") end
    j.filer, j.tillstand, j.meddelande, j.aktivt = finns, "klar", "Klar", nil
  end
end

---------------------------------------------------------------- Claude: ett anrop (icke-blockerande)
function AI.claude_nytt(id, body)
  return { id = id, body = body, steg = "skicka", tillstand = "köar", meddelande = "Förbereder …", t0 = r.time_precise() }
end

function AI.claude_steg(j)
  if j.tillstand == "klar" or j.tillstand == "fel" then return end
  if j.aktivt and not G.klart(j.aktivt) then return end
  local nyckel = AI.nyckel("claude")
  if not nyckel then j.tillstand, j.meddelande = "fel", "Claude-nyckeln saknas – klicka på punkten \"Claude\" i systemkollen." return end
  local bas = G.TMP .. "/ai-" .. j.id .. "-claude"
  if j.steg == "skicka" then
    G.skriv(bas .. ".json", G.json_skriv(j.body))
    os.remove(bas .. ".ut")
    j.aktivt = G.starta("ai-" .. j.id .. "-claude", { 'curl.exe -sS --max-time 300 -X POST https://api.anthropic.com/v1/messages' ..
      ' -H "Content-Type: application/json" -H "x-api-key: ' .. nyckel .. '"' ..
      ' -H "anthropic-version: 2026-10-21" -H "anthropic-beta: server-side-fallback-2026-07-01"' ..
      ' --data-binary "@' .. G.win(bas) .. '.json" -o "' .. G.win(bas) .. '.ut" 2> "' .. G.win(bas) .. '.fel"' })
    j.steg, j.tillstand, j.meddelande = "svar", "kör", "Claude skriver …"
  elseif j.steg == "svar" then
    local d, f = svar_fran(bas)
    j.aktivt = nil
    if type(d) ~= "table" or d.type == "error" then
      j.tillstand, j.meddelande = "fel", AI.fel_text("Claude", d and d.type == "error" and d or nil, f)
      if type(d) == "table" and d.error then j.meddelande = AI.fel_text("Claude", { detail = d.error.message or d.error.type }, f) end
      return
    end
    if d.stop_reason == "refusal" then j.tillstand, j.meddelande = "fel", "Claude kunde inte svara på det här – formulera om och försök igen." return end
    if d.stop_reason == "max_tokens" then j.tillstand, j.meddelande = "fel", "Svaret blev för långt – be om färre takter eller varianter." return end
    j.data, j.tillstand, j.meddelande = d, "klar", "Klar"
  end
end

-- Text ur ett Claude-svar
function AI.claude_text(d)
  local t = {}
  for _, b in ipairs((d and d.content) or {}) do
    if b.type == "text" and type(b.text) == "string" then t[#t + 1] = b.text end
  end
  return table.concat(t, "\n")
end

---------------------------------------------------------------- det publika gränssnittet
function AI.starta(lage, indata, inst)
  local m, fel = motor(lage)
  if not m then return nil, fel end
  local ok, jobb = pcall(m.starta, indata or {}, inst or {}, AI)
  if not ok then G.logg("AI.starta " .. lage .. ": " .. tostring(jobb)) return nil, "kunde inte starta: " .. tostring(jobb) end
  if type(jobb) ~= "table" then return nil, tostring(jobb) end
  jobb._lage, jobb._motor = lage, m
  return jobb
end

function AI.status(jobb)
  if jobb._avbrutet then return "fel", 0, "Avbrutet" end
  local ok, t, p, msg = pcall(jobb._motor.status, jobb, AI)
  if not ok then G.logg("AI.status: " .. tostring(t)) return "fel", 0, "Internt fel: " .. tostring(t):sub(1, 150) end
  return t, p or 0, msg or ""
end

function AI.resultat(jobb) return jobb._motor.resultat(jobb, AI) end

function AI.pris(lage, indata, inst)
  local m = motor(lage)
  if not m or not m.pris then return 0 end
  return (m.pris(indata or {}, inst or {}, AI) or 0) * AI.KR_PER_USD
end

function AI.avbryt(jobb)
  jobb._avbrutet = true
  G.logg("AI-jobb avbrutet (" .. tostring(jobb._lage) .. ")")
end

---------------------------------------------------------------- hjälp: vänta med ett litet fönster
-- Visar status medan jobbet körs; anropar klar(resultat) eller fel(meddelande).
function AI.vanta(jobb, titel, klar, fel_fn)
  gfx.init("Stigge AI – " .. titel, 560, 170)
  gfx.setfont(1, "Segoe UI", 20, string.byte("b"))
  gfx.setfont(2, "Segoe UI", 15)
  local t0 = r.time_precise()
  local stangd = false
  local function loop()
    local c = stangd and 0 or gfx.getchar()
    if c < 0 then stangd = true end -- fönstret stängt: jobbet fortsätter tyst
    local tillstand, procent, msg = AI.status(jobb)
    if tillstand == "klar" then
      if not stangd then gfx.quit() end
      local ok, e = pcall(klar, AI.resultat(jobb))
      if not ok then G.logg("AI klar-fel: " .. tostring(e)); r.ShowMessageBox("Något gick fel när resultatet skulle läggas in:\n\n" .. tostring(e), "Stigge AI", 0) end
      return
    elseif tillstand == "fel" then
      if not stangd then gfx.quit() end
      if fel_fn then fel_fn(msg) else r.ShowMessageBox(msg, "Stigge AI – " .. titel, 0) end
      return
    end
    if not stangd then
      local sek = r.time_precise() - t0
      gfx.set(0.08, 0.08, 0.1, 1); gfx.rect(0, 0, gfx.w, gfx.h, 1)
      gfx.setfont(1); gfx.set(1, 1, 1, 1); gfx.x, gfx.y = 20, 18; gfx.drawstr(titel)
      gfx.setfont(2); gfx.set(0.96, 0.77, 0.1, 1); gfx.x, gfx.y = 20, 56; gfx.drawstr(msg or "")
      gfx.set(0.6, 0.6, 0.65, 1); gfx.x, gfx.y = 20, 86
      gfx.drawstr(string.format("%d:%02d  ·  du kan stänga fönstret och jobba vidare – resultatet läggs in ändå", math.floor(sek / 60), math.floor(sek % 60)))
      local p = (procent and procent > 0) and (procent / 100) or ((sek % 2) / 2)
      gfx.set(0.25, 0.25, 0.3, 1); gfx.rect(20, 124, gfx.w - 40, 6, 1)
      gfx.set(0.96, 0.77, 0.1, 1)
      if procent and procent > 0 then gfx.rect(20, 124, (gfx.w - 40) * p, 6, 1) else gfx.rect(20 + (gfx.w - 100) * p, 124, 60, 6, 1) end
      gfx.update()
    end
    r.defer(loop)
  end
  loop()
end

---------------------------------------------------------------- hjälp: resultat → spår i REAPER
-- Lägger ljudfiler som nya spår i en mapp; version 2+ tystas så man kan jämföra.
function AI.ljud_till_spar(mappnamn, filer, namn_fn, pos)
  r.Undo_BeginBlock()
  r.PreventUIRefresh(1)
  local index = r.CountTracks(0)
  r.InsertTrackAtIndex(index, true)
  local foralder = r.GetTrack(0, index)
  r.GetSetMediaTrackInfo_String(foralder, "P_NAME", mappnamn, true)
  r.SetMediaTrackInfo_Value(foralder, "I_FOLDERDEPTH", 1)
  r.SetTrackColor(foralder, r.ColorToNative(90, 70, 140))
  local sista
  for i, fil in ipairs(filer) do
    r.InsertTrackAtIndex(index + i, true)
    local t = r.GetTrack(0, index + i)
    r.GetSetMediaTrackInfo_String(t, "P_NAME", namn_fn(i, fil), true)
    r.SetTrackColor(t, r.ColorToNative(150, 110, 230))
    if i > 1 then r.SetMediaTrackInfo_Value(t, "B_MUTE", 1) end
    r.SetOnlyTrackSelected(t)
    r.Main_OnCommand(40914, 0)
    r.SetEditCurPos(pos or 0, false, false)
    r.InsertMedia(fil, 0)
    sista = t
  end
  if sista then r.SetMediaTrackInfo_Value(sista, "I_FOLDERDEPTH", -1) end
  r.SetOnlyTrackSelected(foralder)
  r.PreventUIRefresh(-1)
  r.TrackList_AdjustWindows(false)
  r.UpdateArrange()
  r.Undo_EndBlock("Stigge AI: " .. mappnamn, -1)
end

function AI.projektmapp(undermapp)
  local p = r.GetProjectPath("") .. "/" .. undermapp
  r.RecursiveCreateDirectory(p, 0)
  return p
end

return AI
