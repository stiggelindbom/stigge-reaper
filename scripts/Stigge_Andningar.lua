-- @description Stigge: Lägg in andningar före varje sångrad
-- @author Stig Lindbom
-- AI-sång (t.ex. från Suno) saknar ofta naturliga andetag. Det här verktyget
-- lägger ett inandningsljud precis före varje textrad, med hjälp av
-- programmet lyssnar på sångspåret och hittar var sången börjar efter en paus
-- (eller använder telepromterns texttider om det inte finns något sångspår).
-- Andningsljuden tas från mappen "Andningar" – egna inspelningar eller
-- skapade med AI (ElevenLabs via fal.ai, kostar under 1 öre).

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")

local ANDMAPP = r.GetResourcePath() .. "/Scripts/Stigge/Andningar"
local SPARNAMN = "Andningar"
local MARGINAL = 0.04 -- andningen slutar så här långt före raden (sek)

-- Körs automatiskt efter Suno-import / stem-uppdelning? (val: kvinna, man, egna)
local AUTO = r.GetExtState("Stigge", "andningar_auto")
if AUTO ~= "" then r.DeleteExtState("Stigge", "andningar_auto", false) end

---------------------------------------------------------------- när börjar sångfraserna?
-- Hitta AI-sångspåret (Original-sång från stem-uppdelningen eller Vocals från Suno).
-- Egna inspelningar ("Sång 1", "Sång 2" …) har redan riktiga andetag och hoppas över.
local function hitta_sangspar()
  local basta, poang = nil, 0
  for i = 0, r.CountTracks(0) - 1 do
    local t = r.GetTrack(0, i)
    local _, n = r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false)
    local l = n:lower()
    local ar_sang = l:find("sång", 1, true) or l:find("vocal", 1, true) or l:find("acapella", 1, true)
    local ar_kor = l:find("backing", 1, true) or l:find("kör", 1, true)
    if ar_sang and not ar_kor and n ~= SPARNAMN and not n:match("^Sång %d") and r.CountTrackMediaItems(t) > 0 then
      local take = r.GetActiveTake(r.GetTrackMediaItem(t, 0))
      if take and not r.TakeIsMIDI(take) then
        local p = (l:find("original", 1, true) or l:find("vocal", 1, true)) and 2 or 1
        if p > poang then basta, poang = t, p end
      end
    end
  end
  return basta
end

-- Lyssnar igenom sångspåret och hittar var sången börjar efter en paus.
-- Returnerar { {pos = sekunder, paus = pausens längd}, … }
local function fraser_i(spar)
  local SR, F = 8000, 160 -- 20 ms-fönster
  local niv = {}
  for it = 0, r.CountTrackMediaItems(spar) - 1 do
    local item = r.GetTrackMediaItem(spar, it)
    local take = r.GetActiveTake(item)
    if take and not r.TakeIsMIDI(take) and r.GetMediaItemInfo_Value(item, "B_MUTE") == 0 then
      local ipos = r.GetMediaItemInfo_Value(item, "D_POSITION")
      local ilen = r.GetMediaItemInfo_Value(item, "D_LENGTH")
      local acc = r.CreateTakeAudioAccessor(take)
      local buf = r.new_array(SR)
      local t = 0
      while t < ilen do
        buf.clear()
        r.GetAudioAccessorSamples(acc, SR, 1, t, SR, buf)
        local b = buf.table()
        for w = 0, SR // F - 1 do
          local sum = 0
          for k = 1, F do local v = b[w * F + k] or 0; sum = sum + v * v end
          niv[#niv + 1] = { t = ipos + t + w * F / SR, db = 10 * math.log(sum / F + 1e-12, 10) }
        end
        t = t + 1
      end
      r.DestroyAudioAccessor(acc)
    end
  end
  if #niv < 50 then return {} end

  -- Tröskel: en bit under sångens normala styrka (tål läckage från komp i stemmen)
  local sorterat = {}
  for i, x in ipairs(niv) do sorterat[i] = x.db end
  table.sort(sorterat)
  local topp = sorterat[math.floor(#sorterat * 0.95)]
  local trosk = math.max(topp - 24, -55)

  local fraser, tyst = {}, 0
  for i, x in ipairs(niv) do
    if x.db < trosk then
      tyst = tyst + 1
    else
      -- Ljudet måste hålla i sig (minst 6 av 8 fönster) – annars är det ett klick eller ett andetag
      local haller = 0
      for k = i, math.min(i + 7, #niv) do if niv[k].db >= trosk then haller = haller + 1 end end
      local paus = tyst * F / SR
      if haller >= 6 and paus >= 0.3 then
        local forra = fraser[#fraser]
        if not forra or x.t - forra.pos >= 1.0 then
          fraser[#fraser + 1] = { pos = x.t, paus = paus }
        end
      end
      tyst = 0
    end
  end
  return fraser
end

-- Var ska andningarna in? Helst där sången faktiskt börjar efter pauser;
-- annars telepromterns texttider.
local function hamta_tider()
  local sang = hitta_sangspar()
  if sang then
    local f = fraser_i(sang)
    if #f > 0 then return f, sang end
  end
  local tider = {}
  for n, m in ipairs(G.textmarkorer()) do
    local glapp = n == 1 and 3 or (m.pos - tider[n - 1].pos)
    tider[n] = { pos = m.pos, paus = math.min(glapp * 0.35, 1.5) }
  end
  return tider, nil
end

---------------------------------------------------------------- andningsljud
local function hitta_ljud(filter)
  local lista = {}
  local i = 0
  while true do
    local f = r.EnumerateFiles(ANDMAPP, i)
    if not f then break end
    local passar = not filter or (filter == "egna" and not f:match("^AI%-")) or f:match("^AI%-" .. filter)
    if passar and (f:lower():match("%.wav$") or f:lower():match("%.mp3$")) then
      local src = r.PCM_Source_CreateFromFile(ANDMAPP .. "/" .. f)
      if src then
        local l = r.GetMediaSourceLength(src)
        r.PCM_Source_Destroy(src)
        if l > 0.1 and l < 3 then lista[#lista + 1] = { fil = ANDMAPP .. "/" .. f, langd = l } end
      end
    end
    i = i + 1
  end
  table.sort(lista, function(a, b) return a.langd < b.langd end)
  return lista
end

---------------------------------------------------------------- placera
local function placera(ljud)
  local tider, sang = hamta_tider()
  if #tider == 0 then
    r.ShowMessageBox(
      "Hittade inget sångspår att lyssna på, och inga texttider.\n\n" ..
      "Andningarna läggs där sången börjar efter en paus. Det behövs antingen:\n" ..
      "• ett sångspår från Suno (t.ex. \"Original-sång\" efter \"Dela upp i stems\"), eller\n" ..
      "• texttider från telepromtern (\"Lägg in låttexten\" + \"Sätt tider\").", "Andningar", 0)
    return
  end
  -- Hitta eller skapa spåret "Andningar" (läggs under sångspåret)
  local spar
  for i = 0, r.CountTracks(0) - 1 do
    local t = r.GetTrack(0, i)
    local _, n = r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false)
    if n == SPARNAMN then spar = t end
  end

  r.Undo_BeginBlock()
  r.PreventUIRefresh(1)
  if spar then
    if r.CountTrackMediaItems(spar) > 0 then
      local svar = AUTO ~= "" and 1 or r.ShowMessageBox("Det finns redan andningar. Ersätta dem med nya?", "Andningar", 1)
      if svar ~= 1 then r.PreventUIRefresh(-1) r.Undo_EndBlock("", -1) return end
      for i = r.CountTrackMediaItems(spar) - 1, 0, -1 do
        r.DeleteTrackMediaItem(spar, r.GetTrackMediaItem(spar, i))
      end
    end
  else
    local index = sang and math.floor(r.GetMediaTrackInfo_Value(sang, "IP_TRACKNUMBER")) or r.CountTracks(0)
    local djup = sang and r.GetMediaTrackInfo_Value(sang, "I_FOLDERDEPTH") or 0
    r.InsertTrackAtIndex(index, true)
    spar = r.GetTrack(0, index)
    if sang and djup < 0 then
      r.SetMediaTrackInfo_Value(sang, "I_FOLDERDEPTH", 0)
      r.SetMediaTrackInfo_Value(spar, "I_FOLDERDEPTH", djup)
    end
    r.GetSetMediaTrackInfo_String(spar, "P_NAME", SPARNAMN, true)
    r.SetTrackColor(spar, r.ColorToNative(255, 190, 210))
    r.SetMediaTrackInfo_Value(spar, "D_VOL", 10 ^ (-10 / 20)) -- −10 dB, andningar ska höras lite
  end

  math.randomseed(os.time())
  local korta, langa = {}, {}
  for _, l in ipairs(ljud) do
    if l.langd < 0.8 then korta[#korta + 1] = l else langa[#langa + 1] = l end
  end
  if #korta == 0 then korta = ljud end
  if #langa == 0 then langa = ljud end

  local antal, forra_slut, senaste = 0, -1, nil
  for _, rad in ipairs(tider) do
    -- Lång paus före frasen = djupt andetag, kort paus = snabbt andetag
    local grupp = rad.paus > 1.2 and langa or korta
    local val
    repeat val = grupp[math.random(#grupp)] until #grupp == 1 or val ~= senaste
    senaste = val
    -- Andetaget måste få plats i pausen
    local langd = math.min(val.langd, rad.paus - 0.08)
    local pos = rad.pos - MARGINAL - langd
    if langd >= 0.2 and pos >= 0 and pos > forra_slut + 0.05 then
      local item = r.AddMediaItemToTrack(spar)
      local take = r.AddTakeToMediaItem(item)
      r.SetMediaItemTake_Source(take, r.PCM_Source_CreateFromFile(val.fil))
      -- Ta slutet av ljudet om vi kortar (själva inandningen ligger sist)
      r.SetMediaItemTakeInfo_Value(take, "D_STARTOFFS", val.langd - langd)
      r.SetMediaItemInfo_Value(item, "D_POSITION", pos)
      r.SetMediaItemInfo_Value(item, "D_LENGTH", langd)
      r.SetMediaItemInfo_Value(item, "D_FADEINLEN", math.min(0.08, langd / 3))
      r.SetMediaItemInfo_Value(item, "D_FADEOUTLEN", 0.02)
      r.SetMediaItemTakeInfo_Value(take, "D_VOL", 0.75 + math.random() * 0.4) -- lite olika styrka, låter mänskligt
      forra_slut = pos + langd
      antal = antal + 1
    end
  end

  r.PreventUIRefresh(-1)
  r.TrackList_AdjustWindows(false)
  r.UpdateArrange()
  r.Undo_EndBlock("Stigge: andningar (" .. antal .. ")", -1)

  local sangnamn
  if sang then _, sangnamn = r.GetSetMediaTrackInfo_String(sang, "P_NAME", "", false) end
  r.ShowMessageBox(
    antal .. " andningar är inlagda på spåret \"" .. SPARNAMN .. "\", precis där sången börjar efter en paus" ..
    (sangnamn and (" (programmet lyssnade på \"" .. sangnamn .. "\")") or " (enligt texttiderna)") .. ".\n\n" ..
    "• För starka/svaga? Dra i volymen på spåret Andningar.\n" ..
    "• En andning på fel ställe? Dra den, eller markera och tryck Delete.\n" ..
    "• Låter för likt? Lägg fler egna andningsljud i mappen och kör igen.\n" ..
    "• Ångra allt: Ctrl+Z.\n\n" ..
    "Djupa andetag hamnar efter längre pauser, korta mellan täta fraser – precis som en riktig sångare.\n" ..
    "Har Suno-sången redan egna andetag kan det bli dubbelt – sänk då spåret Andningar eller ta bort dem som stör.",
    "Andningar", 0)
end

---------------------------------------------------------------- skapa andningar med AI (fal / ElevenLabs)
local function skapa_med_ai(roest)
  local nyckel = G.fal_nyckel()
  if not nyckel then return end
  local vem = roest == "man" and "male" or "female"
  local PROMPTAR = {
    { "kort-1", 0.6, "a single short quick inhale breath of a " .. vem .. " pop singer just before singing a line, close microphone, dry studio recording, no music, no voice" },
    { "kort-2", 0.6, "a single soft gentle inhale breath through the mouth of a " .. vem .. " singer, close mic, dry vocal booth, no music, no words" },
    { "kort-3", 0.7, "one quick sharp breath in of a " .. vem .. " vocalist before a phrase, intimate close microphone, dry, isolated, no music" },
    { "lang-1", 1.2, "one deep slow inhale breath of a " .. vem .. " singer preparing to sing a long phrase, close microphone, dry studio, isolated, no music, no voice" },
    { "lang-2", 1.0, "a single relaxed deep breath in through the mouth of a " .. vem .. " vocalist, close mic, dry, isolated, no music" },
  }
  r.RecursiveCreateDirectory(ANDMAPP, 0)
  local rad = {}
  for _, p in ipairs(PROMPTAR) do
    local body = G.TMP .. "/andning-" .. p[1] .. ".json"
    G.skriv(body, '{"text":' .. G.json_strang(p[3]) .. ',"duration_seconds":' .. p[2] .. ',"prompt_influence":0.6}')
    rad[#rad + 1] = 'curl.exe -sS --retry 2 -X POST -H "Authorization: Key ' .. nyckel .. '" -H "Content-Type: application/json" --data-binary "@' ..
      G.win(body) .. '" "https://fal.run/fal-ai/elevenlabs/sound-effects/v2" -o "' .. G.win(G.TMP .. "/andning-" .. p[1] .. ".ut") .. '"'
  end
  local jobb = G.starta("andningar-skapa", rad)
  local steg, t0 = "skapar", r.time_precise()

  local function hitta_url(o)
    if type(o) ~= "table" then return nil end
    if type(o.url) == "string" then return o.url end
    for _, v in pairs(o) do local u = hitta_url(v) if u then return u end end
  end

  local function loop()
    if r.time_precise() - t0 > 180 then
      r.ShowMessageBox("Det tog för lång tid att skapa andningarna. Försök igen om en stund.", "Andningar", 0)
      return
    end
    if not G.klart(jobb) then r.defer(loop) return end
    if steg == "skapar" then
      local ner, fel = {}, nil
      for _, p in ipairs(PROMPTAR) do
        local data = G.json(G.las(G.TMP .. "/andning-" .. p[1] .. ".ut") or "")
        local url = hitta_url(data)
        if url then
          ner[#ner + 1] = 'curl.exe -sS -f -L -o "' .. G.win(ANDMAPP .. "/AI-" .. roest .. "-" .. p[1] .. ".mp3") .. '" "' .. url .. '"'
        elseif type(data) == "table" and data.detail then
          fel = type(data.detail) == "string" and data.detail or "okänt fel"
        end
      end
      if #ner == 0 then
        local l = (fel or ""):lower()
        if l:find("key") or l:find("auth") then r.DeleteExtState("Stigge", "fal_nyckel", true) end
        r.ShowMessageBox("fal.ai kunde inte skapa andningarna:\n\n" .. (fel or "inget svar") ..
          "\n\nKolla att det finns credits på fal.ai (Billing) och att nyckeln stämmer.", "Andningar", 0)
        return
      end
      jobb = G.starta("andningar-ladda", ner)
      steg = "laddar"
      r.defer(loop)
    else
      local ljud = hitta_ljud(roest)
      if #ljud == 0 then
        r.ShowMessageBox("Andningarna kunde inte laddas ner. Försök igen.", "Andningar", 0)
        return
      end
      placera(ljud)
    end
  end
  loop()
end

---------------------------------------------------------------- start
if AUTO ~= "" then
  local egna = hitta_ljud(AUTO)
  if #egna > 0 then placera(egna)
  elseif AUTO == "egna" then
    r.ShowMessageBox("Det finns inga egna andningsljud ännu. Kör \"Lägg in andningar\" i panelen och välj hur du vill skapa dem.", "Andningar", 0)
  else skapa_med_ai(AUTO) end
  return
end

local ljud = hitta_ljud()
local val = G.meny({
  (#ljud > 0 and "!" or "") .. "Lägg in andningar (" .. #ljud .. " andningsljud i mappen)",
  "Skapa nya andningar med AI – kvinnoröst (under 1 öre)",
  "Skapa nya andningar med AI – mansröst (under 1 öre)",
  "Använd markerade klipp som andningsljud (egna inspelningar)",
  "Öppna mappen med andningsljud",
  "Bäst av allt: spela in riktiga andningar – så gör du",
})
if val == 1 then
  if #ljud == 0 then
    r.ShowMessageBox("Mappen med andningsljud är tom. Välj \"Skapa nya andningar med AI\" eller lägg in egna först.", "Andningar", 0)
  else
    placera(ljud)
  end
elseif val == 2 then skapa_med_ai("kvinna")
elseif val == 3 then skapa_med_ai("man")
elseif val == 4 then
  -- Limma ihop markerade klipp till egna filer och kopiera dem till mappen
  local antal_valda = r.CountSelectedMediaItems(0)
  if antal_valda == 0 then
    r.ShowMessageBox("Markera först andetagen på tidslinjen (klicka, Ctrl+klicka för flera).", "Andningar", 0)
    return
  end
  r.RecursiveCreateDirectory(ANDMAPP, 0)
  r.Undo_BeginBlock()
  r.Main_OnCommand(40362, 0) -- Item: Glue items (varje klipp blir en egen fil)
  local kopierade = 0
  for i = 0, r.CountSelectedMediaItems(0) - 1 do
    local take = r.GetActiveTake(r.GetSelectedMediaItem(0, i))
    if take and not r.TakeIsMIDI(take) then
      local fil = r.GetMediaSourceFileName(r.GetMediaItemTake_Source(take), "")
      local data = G.las(fil)
      if data then
        local ext = fil:match("%.(%w+)$") or "wav"
        G.skriv(ANDMAPP .. "/Egen-" .. os.date("%Y%m%d-%H%M%S") .. "-" .. i .. "." .. ext, data)
        kopierade = kopierade + 1
      end
    end
  end
  r.Undo_EndBlock("Stigge: spara andningsljud", -1)
  r.ShowMessageBox(kopierade .. " andningsljud sparade. Kör \"Lägg in andningar\" nu.\n\n(Ljud som är 3 sekunder eller längre används inte – klipp dem kortare.)", "Andningar", 0)
elseif val == 5 then
  r.RecursiveCreateDirectory(ANDMAPP, 0)
  r.ExecProcess('explorer.exe "' .. G.win(ANDMAPP) .. '"', -2)
elseif val == 6 then
  r.ShowMessageBox(
    "Riktiga andetag låter alltid bäst – och tar två minuter:\n\n" ..
    "1. Kör \"Spela in sång\" i panelen.\n" ..
    "2. Be sångaren andas in som inför en sångrad, ca 10 gånger – några korta, några djupa. Paus emellan.\n" ..
    "3. Dela upp inspelningen: ställ markören mellan andetagen och tryck S. Ta bort tystnaden emellan (markera, Delete).\n" ..
    "4. Markera alla andetag (Ctrl+klick) och välj \"Använd markerade klipp som andningsljud\" i den här menyn.\n" ..
    "5. Välj \"Lägg in andningar\".\n\n" ..
    "Tips: samma sångare som ska sjunga låten = mest naturligt. Andningar kortare än 3 sekunder används.",
    "Andningar", 0)
end
