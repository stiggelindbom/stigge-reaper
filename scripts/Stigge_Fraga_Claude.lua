-- @description Stigge: Fråga Claude – chatta med Claude inne i REAPER
-- @author Stig Lindbom
-- Ett chattfönster. Claude ser projektet (spår, tempo, tonart, låttext) och hjälper
-- med låttexter, Suno-prompter, mix och frågor. Svarar på svenska.
-- Enter = skicka · Shift+Enter = ny rad · Ctrl+V = klistra in · Ctrl+C = kopiera senaste svaret

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
local AI = dofile(mapp .. "/stigge_ai.lua")
local EXT = "Stigge"

local MODELL = "claude-opus-5-5"
local PRIS_IN, PRIS_UT = 4.0, 20.0 -- USD per miljon tokens (Claude Opus 5.5)
local KR_PER_USD = 10.5
local HISTORIK = G.TMP .. "/claude-chatt.json"

---------------------------------------------------------------- nyckel
local nyckel = r.GetExtState(EXT, "claude_nyckel")
if nyckel == "" then
  local svar = r.ShowMessageBox("Claude-nyckeln saknas.\n\nKopiera den i backoffice → 🔐 Valv → \"Claude API-nyckel\" → Kopiera, och tryck OK för att klistra in den.", "Fråga Claude", 1)
  if svar ~= 1 then return end
  G.kor_skript("Stigge_Nycklar.lua")
  nyckel = r.GetExtState(EXT, "claude_nyckel")
  if nyckel == "" then return end
end

---------------------------------------------------------------- vad Claude ska veta
local SYSTEM = [[Du är Claude, inbyggd i "Stigge Studio" – ett eget tillägg till REAPER som DJ Stigge (Stig Lindbom) använder för att göra musik med bandet De Evigt Unga å Vackra. Stig är musiker och DJ, inte programmerare.

Så svarar du:
- Alltid på svenska, kort och konkret. Ett steg i taget när något ska göras. Använd inte tekniska ord utan att förklara dem.
- Tider skrivs med 24-timmarsklocka.
- Du ser en sammanfattning av REAPER-projektet i varje meddelande (under "Projektet just nu"). Använd den – t.ex. tempo, tonart, spårens namn och låttexten – i stället för att fråga.
- Du kan inte själv ändra något i REAPER än. Förklara i stället exakt vad Stig ska klicka på, eller vilket steg i Stigge-panelen som gör det.

Stigge-panelens verktyg (steg Stig kan köra): Lägg in låten (dela upp en Suno-WAV i stems med AI, eller lägg in Suno-stems), Sampla refrängen från en gammal låt (räknar ut tempo, byter tonart), Gör MIDI av ett spår (NeuralNote) med rätt instrument, Ge MIDI-spåret rätt ljud (Vital, LABS, MT Power Drum Kit), Lägg in låttexten + Sätt tider (telepromter på iPad), Lägg in andningar, Spela in sång, Exportera, SQ5+-bryggan (Allen & Heath-mixern: inspelning, backing, scenbyten).

Låttexter och Suno:
- Svenska texter ska sjungas naturligt: räkna stavelser och betoningar. När Stig vill ha en ny vers "med samma rytm" – matcha stavelser per rad och var betoningarna ligger, och visa gärna stavelseantalet.
- En Suno-prompt består av två delar: "Style of Music" (genre, stämning, instrument, BPM, tonart – på engelska, kort) och "Lyrics" (texten med taggar som [Intro], [Verse 1], [Pre-Chorus], [Chorus], [Bridge], [Outro]). Ge dem i två separata kodblock så att de är lätta att kopiera.
- Skriv aldrig av skyddade låttexter. Egna texter i samma rytm som en känd låt går bra.

Upphovsrätt: att spela egna edits som DJ går bra; att släppa låtar med andras inspelningar kräver tillstånd från upphovspersoner och skivbolag – nämn det kort när det är relevant, utan att tjata.]]

local function projektet()
  local rader = {}
  local _, projnamn = r.EnumProjects(-1, "")
  local _, ton = r.GetProjExtState(0, EXT, "tonart")
  rader[#rader + 1] = string.format("Projekt: %s · tempo %.1f BPM · tonart %s · längd %d:%02d",
    (projnamn ~= "" and projnamn:match("([^/\\]+)$")) or "(osparat)", r.Master_GetTempo(), ton ~= "" and ton or "okänd",
    math.floor(r.GetProjectLength(0) / 60), math.floor(r.GetProjectLength(0) % 60))
  local n = r.CountTracks(0)
  if n == 0 then rader[#rader + 1] = "Inga spår ännu." end
  for i = 0, math.min(n, 40) - 1 do
    local t = r.GetTrack(0, i)
    local _, namn = r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false)
    local fx = {}
    for f = 0, r.TrackFX_GetCount(t) - 1 do
      local _, fn = r.TrackFX_GetFXName(t, f, "")
      fx[#fx + 1] = (fn:gsub("^%w+i?:%s*", ""):gsub("%s*%(.-%)$", ""))
    end
    local midi, ljud = 0, 0
    for k = 0, r.CountTrackMediaItems(t) - 1 do
      local take = r.GetActiveTake(r.GetTrackMediaItem(t, k))
      if take and r.TakeIsMIDI(take) then midi = midi + 1 else ljud = ljud + 1 end
    end
    local vol = r.GetMediaTrackInfo_Value(t, "D_VOL")
    rader[#rader + 1] = string.format("- %s%s: %s%s, volym %+.1f dB%s%s",
      r.GetMediaTrackInfo_Value(t, "I_FOLDERDEPTH") == 1 and "[mapp] " or "", namn ~= "" and namn or ("spår " .. (i + 1)),
      ljud > 0 and (ljud .. " ljudklipp") or "", midi > 0 and ((ljud > 0 and ", " or "") .. midi .. " MIDI-klipp") or (ljud == 0 and "tomt" or ""),
      vol > 0 and 20 * math.log(vol, 10) or -150,
      r.GetMediaTrackInfo_Value(t, "B_MUTE") == 1 and ", tystad" or "",
      #fx > 0 and (" · " .. table.concat(fx, ", ")) or "")
  end
  local text = G.las_rader()
  if #text > 0 then
    rader[#rader + 1] = "Låttext (" .. #text .. " rader):"
    for i = 1, math.min(#text, 80) do rader[#rader + 1] = "  " .. text[i] end
  end
  return table.concat(rader, "\n")
end

---------------------------------------------------------------- konversationen
-- meddelanden = det som skickas till Claude (alltid bara läggs till – ändras aldrig i efterhand)
-- visning = det som ritas i fönstret
local meddelanden, visning = G.lista({}), {}
local kostnad_usd = 0

local function spara()
  G.skriv(HISTORIK, G.json_skriv({ meddelanden = meddelanden, visning = visning, kostnad = kostnad_usd }))
end
do
  local d = G.json(G.las(HISTORIK) or "")
  if type(d) == "table" and type(d.meddelanden) == "table" then
    meddelanden = setmetatable(d.meddelanden, G.ARRAY)
    visning = d.visning or {}
    kostnad_usd = tonumber(d.kostnad) or 0
  end
end

local function ny_chatt()
  meddelanden, visning, kostnad_usd = G.lista({}), {}, 0
  os.remove(HISTORIK)
end

---------------------------------------------------------------- anrop till Claude (i bakgrunden)
local jobb, vantar_sedan = nil, nil
local status = nil

local function skicka(text)
  local innehall = text .. "\n\n---\nProjektet just nu (automatiskt bifogat):\n" .. projektet()
  meddelanden[#meddelanden + 1] = { role = "user", content = innehall }
  visning[#visning + 1] = { vem = "du", text = text }
  local body = G.json_skriv({
    model = MODELL,
    max_tokens = 16000,
    system = SYSTEM,
    output_config = { effort = "medium" },
    fallbacks = "default", -- om modellen avböjer: Anthropic provar automatiskt en annan modell
    messages = meddelanden,
  })
  G.skriv(G.TMP .. "/claude-fraga.json", body)
  local ut = G.TMP .. "/claude-svar.json"
  os.remove(ut)
  jobb = G.starta("claude", {
    'curl.exe -sS --max-time 300 -X POST https://api.anthropic.com/v1/messages' ..
    ' -H "Content-Type: application/json" -H "x-api-key: ' .. nyckel .. '"' ..
    ' -H "anthropic-version: 2026-10-21" -H "anthropic-beta: server-side-fallback-2026-07-01"' ..
    ' --data-binary "@' .. G.win(G.TMP .. "/claude-fraga.json") .. '" -o "' .. G.win(ut) .. '"' ..
    ' 2> "' .. G.win(G.TMP .. "/claude.fel") .. '"' })
  vantar_sedan = r.time_precise()
  status = "Claude tänker"
  spara()
end

local function ta_emot()
  local svar = G.json(G.las(G.TMP .. "/claude-svar.json") or "")
  jobb, status = nil, nil
  local function fel(t)
    table.remove(meddelanden) -- frågan fick inget svar – ta bort den så kan den skickas igen
    visning[#visning + 1] = { vem = "fel", text = t }
    G.logg("Fråga Claude – fel: " .. t)
    spara()
  end
  if type(svar) ~= "table" then
    return fel("Inget svar från Claude. Kontrollera internet och försök igen. " .. ((G.las(G.TMP .. "/claude.fel") or ""):sub(1, 200)))
  end
  if svar.type == "error" then
    local e = svar.error or {}
    local typ, txt = tostring(e.type), tostring(e.message)
    if typ == "authentication_error" then return fel("Claude-nyckeln godkändes inte. Klicka på \"Claude\" i panelens systemkoll och klistra in den igen.") end
    if typ == "overloaded_error" or typ == "rate_limit_error" then return fel("Claude är upptagen just nu. Vänta en halv minut och skicka igen.") end
    if txt:lower():find("credit") then return fel("Det finns inga credits kvar i Claude Console (platform.claude.com → Billing).") end
    return fel("Claude svarade med ett fel: " .. txt)
  end
  local u = svar.usage or {}
  local denna = (tonumber(u.input_tokens) or 0) / 1e6 * PRIS_IN + (tonumber(u.output_tokens) or 0) / 1e6 * PRIS_UT
  kostnad_usd = kostnad_usd + denna
  AI.kostnad("claude", denna, "Fråga Claude")
  if svar.stop_reason == "refusal" then
    return fel("Claude kunde inte svara på just det här. Försök formulera frågan på ett annat sätt.")
  end
  -- Hela svaret läggs tillbaka oförändrat (inklusive tankeblock) så att samtalet hänger ihop
  meddelanden[#meddelanden + 1] = { role = "assistant", content = svar.content }
  local text = {}
  for _, b in ipairs(svar.content or {}) do
    if b.type == "text" and type(b.text) == "string" then text[#text + 1] = b.text end
  end
  local svarstext = table.concat(text, "\n\n")
  if svar.stop_reason == "max_tokens" then svarstext = svarstext .. "\n\n(Svaret blev för långt och klipptes av – skriv \"fortsätt\".)" end
  visning[#visning + 1] = { vem = "claude", text = svarstext ~= "" and svarstext or "(tomt svar)" }
  spara()
end

---------------------------------------------------------------- fönstret
local B, H = 760, 720
gfx.init("Stigge – Fråga Claude", B, H, tonumber(r.GetExtState(EXT, "chatt_dock")) or 0)
gfx.setfont(1, "Segoe UI", 22, string.byte("b"))
gfx.setfont(2, "Segoe UI", 17)
gfx.setfont(3, "Segoe UI", 14)
gfx.setfont(4, "Consolas", 16)

local function farg(hex, a) gfx.set(((hex >> 16) & 255) / 255, ((hex >> 8) & 255) / 255, (hex & 255) / 255, a or 1) end
local function text(t, x, y) gfx.x, gfx.y = x, y; gfx.drawstr(t) end

-- Radbryter text (med radbrytningar och långa ord) till en lista med rader
local function bryt(t, bredd)
  local ut = {}
  for stycke in (t .. "\n"):gmatch("(.-)\n") do
    if stycke == "" then ut[#ut + 1] = "" else
      local rad = ""
      for ord in stycke:gmatch("%S+") do
        local prov = rad == "" and ord or (rad .. " " .. ord)
        if gfx.measurestr(prov) <= bredd then rad = prov else
          if rad ~= "" then ut[#ut + 1] = rad end
          rad = ord
          while gfx.measurestr(rad) > bredd and utf8.len(rad) and utf8.len(rad) > 1 do -- jättelånga ord
            local n = utf8.len(rad)
            local cut = utf8.offset(rad, math.max(1, n // 2))
            ut[#ut + 1] = rad:sub(1, cut - 1)
            rad = rad:sub(cut)
          end
        end
      end
      ut[#ut + 1] = rad
    end
  end
  return ut
end

local inmatning = ""
local skroll = 0          -- pixlar från botten
local mus = { x = 0, y = 0, ner = false, klick = false }
local function inom(x, y, w, h) return mus.x >= x and mus.x < x + w and mus.y >= y and mus.y < y + h end

local FORSLAG = {
  "Skriv vers 2 med samma rytm och antal stavelser som vers 1",
  "Gör en Suno-prompt för en ny version av låten",
  "Vad ska jag göra härnäst med det här projektet?",
  "Varför låter sången burkig, och hur fixar jag det?",
}

local function knapp(etikett, x, y, w, h, betona)
  local over = inom(x, y, w, h)
  farg(betona and (over and 0xffd54a or 0xf5c518) or (over and 0x4a4a58 or 0x383844))
  gfx.rect(x, y, w, h, 1)
  gfx.setfont(3); farg(betona and 0x111111 or 0xffffff)
  local tw, th = gfx.measurestr(etikett)
  text(etikett, x + (w - tw) / 2, y + (h - th) / 2)
  return over and mus.klick
end

local function senaste_svar()
  for i = #visning, 1, -1 do if visning[i].vem == "claude" then return visning[i].text end end
end

local function rita()
  local W, Hh = gfx.w, gfx.h
  farg(0x15151b); gfx.rect(0, 0, W, Hh, 1)

  -- Inmatningsrutan (växer med texten)
  gfx.setfont(2)
  local in_bredd = W - 150
  local in_rader = bryt(inmatning ~= "" and inmatning or " ", in_bredd - 20)
  local _, radh = gfx.measurestr("Åg")
  local in_h = math.min(#in_rader, 6) * (radh + 2) + 20
  local in_y = Hh - in_h - 16

  -- Meddelandena
  local omr_y, omr_h = 66, in_y - 76
  local bredd = W - 140
  local block = {}
  local total = 0
  for _, m in ipairs(visning) do
    gfx.setfont(2)
    local rader = bryt(m.text, bredd - 24)
    local h = #rader * (radh + 2) + 34
    block[#block + 1] = { m = m, rader = rader, h = h }
    total = total + h + 10
  end
  if status then total = total + 50 end

  -- Tom chatt: förslag
  if #visning == 0 and not status then
    gfx.setfont(2); farg(0xd8d8e0)
    text("Skriv en fråga nedan – eller välj ett förslag:", 24, omr_y + 10)
    local y = omr_y + 44
    for _, f in ipairs(FORSLAG) do
      local over = inom(24, y, W - 48, 34)
      farg(over and 0x2a2614 or 0x20202a); gfx.rect(24, y, W - 48, 34, 1)
      farg(over and 0xf5d36a or 0xbbbbc5); gfx.setfont(2); text("→  " .. f, 36, y + 7)
      if over and mus.klick then inmatning = f end
      y = y + 42
    end
    gfx.setfont(3); farg(0x6a6a78)
    text("Claude ser projektets spår, tempo, tonart och låttext. Inget skickas förrän du trycker Enter.", 24, y + 10)
  end

  -- Rita bubblorna nerifrån och upp
  local max_skroll = math.max(0, total - omr_h)
  skroll = math.max(0, math.min(skroll, max_skroll))
  local y = omr_y + omr_h - total + skroll
  if total < omr_h then y = omr_y end
  for _, b in ipairs(block) do
    local du = b.m.vem == "du"
    local x = du and (W - bredd - 24) or 24
    if y + b.h > omr_y and y < omr_y + omr_h then
      farg(du and 0x2a2614 or (b.m.vem == "fel" and 0x3a1c1c or 0x20202a)); gfx.rect(x, y, bredd, b.h, 1)
      gfx.setfont(3); farg(du and 0xf5c518 or (b.m.vem == "fel" and 0xe0503a or 0x9a9aff))
      text(du and "Du" or (b.m.vem == "fel" and "Något gick fel" or "Claude"), x + 12, y + 8)
      gfx.setfont(2); farg(0xe8e8ee)
      local ry = y + 28
      for _, rad in ipairs(b.rader) do
        if ry > omr_y - radh and ry < omr_y + omr_h then text(rad, x + 12, ry) end
        ry = ry + radh + 2
      end
    end
    y = y + b.h + 10
  end
  if status then
    local prickar = string.rep(".", math.floor((r.time_precise() * 3) % 4))
    local sek = math.floor(r.time_precise() - (vantar_sedan or r.time_precise()))
    gfx.setfont(2); farg(0x9a9aff)
    text(status .. prickar .. "  (" .. sek .. " s)", 36, math.min(y + 8, omr_y + omr_h - 30))
  end
  -- täck överskjutande rader
  farg(0x15151b); gfx.rect(0, 0, W, omr_y - 4, 1); gfx.rect(0, omr_y + omr_h, W, Hh, 1)
  -- Rubrik (ritas sist så att den ligger överst)
  gfx.setfont(1); farg(0xffffff); text("Fråga Claude", 18, 12)
  gfx.setfont(3); farg(0x8a8a98)
  text((string.format("Claude Opus 5.5 · denna chatt ca %.2f kr", kostnad_usd * KR_PER_USD):gsub("%.", ",", 1)), 20, 42)
  if knapp("Ny chatt", W - 110, 14, 92, 26) then ny_chatt(); skroll = 0 end
  if knapp("Kopiera svaret", W - 236, 14, 118, 26) then
    local s = senaste_svar()
    if s and r.CF_SetClipboard then r.CF_SetClipboard(s) end
  end

  -- Inmatning
  farg(0x20202a); gfx.rect(18, in_y, in_bredd, in_h, 1)
  farg(0xf5c518); gfx.rect(18, in_y, in_bredd, in_h, 0)
  gfx.setfont(2)
  if inmatning == "" then
    farg(0x6a6a78); text("Skriv här …  (Enter = skicka · Shift+Enter = ny rad · Ctrl+V = klistra in)", 30, in_y + 10)
  else
    farg(0xffffff)
    local forsta = math.max(1, #in_rader - 5)
    for i = forsta, #in_rader do text(in_rader[i], 30, in_y + 10 + (i - forsta) * (radh + 2)) end
    if math.floor(r.time_precise() * 2) % 2 == 0 then -- blinkande markör
      local sista = in_rader[#in_rader]
      local cx = 30 + gfx.measurestr(sista)
      local cy = in_y + 10 + (#in_rader - forsta) * (radh + 2)
      gfx.line(cx + 1, cy, cx + 1, cy + radh)
    end
  end
  if knapp(status and "Väntar …" or "Skicka", W - 122, in_y, 104, in_h, not status) and not status and inmatning:match("%S") then
    skicka(inmatning:match("^%s*(.-)%s*$")); inmatning = ""; skroll = 0
  end
  gfx.update()
end

---------------------------------------------------------------- tangentbord
local function ta_bort_sista_tecken(s)
  if s == "" then return s end
  local n = utf8.len(s)
  if not n then return s:sub(1, -2) end
  return s:sub(1, utf8.offset(s, n) - 1)
end

local function tangent(c)
  local ctrl = gfx.mouse_cap & 4 == 4
  local shift = gfx.mouse_cap & 8 == 8
  if c == 13 then
    if shift then inmatning = inmatning .. "\n"
    elseif not status and inmatning:match("%S") then
      skicka(inmatning:match("^%s*(.-)%s*$")); inmatning = ""; skroll = 0
    end
  elseif c == 8 then inmatning = ta_bort_sista_tecken(inmatning)
  elseif c == 22 or (ctrl and (c == 118 or c == 86)) then -- Ctrl+V
    if r.CF_GetClipboard then inmatning = inmatning .. (r.CF_GetClipboard() or ""):gsub("\r", "") end
  elseif c == 3 or (ctrl and (c == 99 or c == 67)) then -- Ctrl+C
    local s = senaste_svar()
    if s and r.CF_SetClipboard then r.CF_SetClipboard(s) end
  elseif c == 30064 then skroll = skroll + 60 -- pil upp
  elseif c == 1685026670 then skroll = skroll - 60 -- pil ner
  elseif c >= 0x75000000 then inmatning = inmatning .. utf8.char(c - 0x75000000) -- unicode (å, ä, ö …)
  elseif c >= 32 and c < 256 and not ctrl then inmatning = inmatning .. utf8.char(c)
  end
end

local function loop()
  local c = gfx.getchar()
  if c < 0 or (c == 27 and inmatning == "") then
    r.SetExtState(EXT, "chatt_dock", tostring(gfx.dock(-1)), true)
    gfx.quit()
    return
  end
  if c == 27 then inmatning = "" elseif c > 0 then tangent(c) end
  -- fler tecken som kommit samtidigt (snabbt skrivande)
  for _ = 1, 30 do
    local c2 = gfx.getchar()
    if c2 <= 0 then break end
    if c2 ~= 27 then tangent(c2) end
  end
  if gfx.mouse_wheel ~= 0 then skroll = skroll + gfx.mouse_wheel / 2; gfx.mouse_wheel = 0 end
  mus.x, mus.y = gfx.mouse_x, gfx.mouse_y
  local ner = gfx.mouse_cap & 1 == 1
  mus.klick = ner and not mus.ner
  mus.ner = ner
  if jobb and G.klart(jobb) then ta_emot() end
  local ok, fel = xpcall(rita, debug.traceback)
  if not ok then
    G.logg("Fråga Claude kraschade: " .. tostring(fel))
    gfx.quit()
    r.ShowMessageBox("Chattfönstret stötte på ett fel. Tryck \"Till Claude\" i panelen och klistra in rapporten här i chatten med Claude.", "Fråga Claude", 0)
    return
  end
  r.defer(loop)
end

loop()
