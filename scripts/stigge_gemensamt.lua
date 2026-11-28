-- Gemensamma funktioner för Stigge-verktygen (inte en egen åtgärd)
local r = reaper
local M = {}

M.SEKTION = "Stigge_Telepromter"
M.PREFIX = "♪ "
M.FARG = r.ColorToNative(255, 200, 0) | 0x1000000

function M.las_rader()
  local rader = {}
  local _, antal = r.GetProjExtState(0, M.SEKTION, "antal")
  for i = 1, tonumber(antal) or 0 do
    local _, rad = r.GetProjExtState(0, M.SEKTION, "rad" .. i)
    rader[i] = rad
  end
  return rader
end

function M.spara_rader(rader)
  r.SetProjExtState(0, M.SEKTION, "", "") -- töm sektionen
  r.SetProjExtState(0, M.SEKTION, "antal", tostring(#rader))
  for i, rad in ipairs(rader) do
    r.SetProjExtState(0, M.SEKTION, "rad" .. i, rad)
  end
end

-- Delar upp en låttext i rader. Tomma rader och Suno-taggar som [Chorus] hoppas över.
function M.tolka_text(text)
  local rader = {}
  for rad in (text .. "\n"):gmatch("([^\r\n]*)\r?\n") do
    rad = rad:gsub("^%s+", ""):gsub("%s+$", "")
    if rad ~= "" and not rad:match("^%[.*%]$") and not rad:match("^#") then
      rader[#rader + 1] = rad
    end
  end
  return rader
end

-- Alla texttidsmarkörer (namn som börjar med ♪), sorterade efter tid
function M.textmarkorer()
  local lista = {}
  local _, nm, nr = r.CountProjectMarkers(0)
  for i = 0, nm + nr - 1 do
    local _, region, pos, _, namn, nummer = r.EnumProjectMarkers(i)
    if not region and namn:sub(1, #M.PREFIX) == M.PREFIX then
      lista[#lista + 1] = { pos = pos, nummer = nummer, namn = namn }
    end
  end
  table.sort(lista, function(a, b) return a.pos < b.pos end)
  return lista
end

function M.skriptmapp()
  local _, sokvag = r.get_action_context()
  return sokvag:match("^(.*)[/\\]")
end

---------------------------------------------------------------- filer
function M.las(fil)
  local f = io.open(fil, "rb")
  if not f then return nil end
  local t = f:read("*a")
  f:close()
  return t
end

function M.skriv(fil, text)
  local dir = fil:match("^(.*)[/\\]")
  if dir then r.RecursiveCreateDirectory(dir, 0) end -- mappen måste finnas innan filen skrivs
  local f = io.open(fil, "wb")
  if not f then return false end
  f:write(text)
  f:close()
  return true
end

---------------------------------------------------------------- JSON (läsning och skrivning)
M.ARRAY = { __jsontyp = "array" }
function M.json(s)
  local i = 1
  local function ws() i = s:find("[^ \t\r\n]", i) or #s + 1 end
  local varde
  local function strang()
    local delar = {}
    i = i + 1
    while true do
      local c = s:sub(i, i)
      if c == "" then error("JSON: sträng slutar inte") end
      if c == '"' then i = i + 1 break end
      if c == "\\" then
        local e = s:sub(i + 1, i + 1)
        local m = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
        if e == "u" then
          local kod = tonumber(s:sub(i + 2, i + 5), 16) or 63
          delar[#delar + 1] = utf8.char(kod)
          i = i + 6
        else
          delar[#delar + 1] = m[e] or e
          i = i + 2
        end
      else
        local j = s:find('["\\]', i) or #s + 1
        delar[#delar + 1] = s:sub(i, j - 1)
        i = j
      end
    end
    return table.concat(delar)
  end
  function varde()
    ws()
    local c = s:sub(i, i)
    if c == "{" then
      local t = {}
      i = i + 1; ws()
      if s:sub(i, i) == "}" then i = i + 1 return t end
      while true do
        ws()
        local k = strang()
        ws(); i = i + 1 -- :
        t[k] = varde()
        ws()
        local d = s:sub(i, i); i = i + 1
        if d == "}" then return t end
      end
    elseif c == "[" then
      local t = setmetatable({}, M.ARRAY)
      i = i + 1; ws()
      if s:sub(i, i) == "]" then i = i + 1 return t end
      local n = 0
      while true do
        n = n + 1
        t[n] = varde()
        ws()
        local d = s:sub(i, i); i = i + 1
        if d == "]" then return t end
      end
    elseif c == '"' then return strang()
    elseif s:sub(i, i + 3) == "true" then i = i + 4 return true
    elseif s:sub(i, i + 4) == "false" then i = i + 5 return false
    elseif s:sub(i, i + 3) == "null" then i = i + 4 return nil
    else
      local num = s:match("^-?[%d%.eE+-]+", i)
      if not num then error("JSON: oväntat tecken vid " .. i) end
      i = i + #num
      return tonumber(num)
    end
  end
  local ok, res = pcall(varde)
  if ok then return res end
  return nil, res
end

function M.json_strang(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    local m = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
    return m[c] or string.format("\\u%04x", c:byte())
  end) .. '"'
end

---------------------------------------------------------------- bakgrundsjobb (curl i Windows)
-- Kör kommandon i en dold .bat-fil så att REAPER inte fryser.
-- Klart när filen <namn>.klar finns. Utdata i <namn>.ut, fel i <namn>.fel.
M.TMP = r.GetResourcePath() .. "/Stigge-tmp"

function M.starta(namn, rader)
  r.RecursiveCreateDirectory(M.TMP, 0)
  local bas = M.TMP .. "/" .. namn
  os.remove(bas .. ".klar"); os.remove(bas .. ".ut"); os.remove(bas .. ".fel")
  local bat = "@echo off\r\nchcp 65001 >nul\r\n" ..
    table.concat(rader, "\r\n"):gsub("%%", "%%%%") .. -- % betyder variabel i .bat – dubbla dem
    '\r\necho klar > "' .. bas:gsub("/", "\\") .. '.klar"\r\n'
  M.skriv(bas .. ".bat", bat)
  r.ExecProcess('cmd.exe /C "' .. (bas .. ".bat"):gsub("/", "\\") .. '"', -2)
  return bas
end

function M.klart(bas)
  if not r.file_exists(bas .. ".klar") then return false end
  os.remove(bas .. ".bat") -- innehåller nyckeln – städa bort direkt
  return true
end

function M.win(sokvag) return (sokvag:gsub("/", "\\")) end

---------------------------------------------------------------- fal-nyckeln (sparas bara på den här datorn)
function M.fal_nyckel(fraga_igen)
  local k = r.GetExtState("Stigge", "fal_nyckel")
  if k == "" or fraga_igen then
    local ok, svar = r.GetUserInputs("fal.ai-nyckel", 1,
      "Klistra in din fal-nyckel (sparas bara på den här datorn),extrawidth=260", "")
    if not ok or not svar:match("%S") then return nil end
    k = svar:match("^%s*(.-)%s*$")
    r.SetExtState("Stigge", "fal_nyckel", k, true)
  end
  return k
end

---------------------------------------------------------------- instrument
-- Installerade plugins (namn i små bokstäver) för att se vad som finns
function M.installerade_plugins()
  local t = (M.las(r.GetResourcePath() .. "/reaper-vstplugins64.ini") or "") ..
            (M.las(r.GetResourcePath() .. "/reaper-vstplugins_arm64.ini") or "")
  return t:lower()
end

-- Ljudtyper och vilka instrument som provas (första som finns installerat används)
M.LJUD = {
  { id = "bas", namn = "Bas", plugins = { "Vital" }, farg = { 60, 130, 255 },
    tips = "Välj ett basljud i Vital: klicka på ljudets namn högst upp i mitten → bläddra med pilarna, eller sök på \"bass\"." },
  { id = "synt", namn = "Synt / melodi (lead)", plugins = { "Vital" }, farg = { 150, 90, 255 },
    tips = "Välj ett lead-ljud i Vital: klicka på ljudets namn högst upp i mitten → sök på \"lead\"." },
  { id = "pad", namn = "Pad / mattor", plugins = { "Vital" }, farg = { 120, 110, 230 },
    tips = "Välj en pad i Vital: klicka på ljudets namn högst upp i mitten → sök på \"pad\"." },
  { id = "piano", namn = "Piano / keys", plugins = { "LABS", "Keyzone", "Vital" }, farg = { 200, 120, 255 },
    tips = "I LABS: välj \"Soft Piano\" eller \"Electric Piano\". I Vital: sök på \"keys\"." },
  { id = "strakar", namn = "Stråkar", plugins = { "BBC Symphony Orchestra", "LABS", "Vital" }, farg = { 40, 200, 210 },
    tips = "I LABS: välj \"Strings\". I Vital: sök på \"string\" eller \"pad\"." },
  { id = "gitarr", namn = "Gitarr / pluck", plugins = { "Vital" }, farg = { 60, 200, 120 },
    tips = "I Vital: sök på \"pluck\" – låter närmast en gitarr bland syntljuden." },
  { id = "trummor", namn = "Trummor", plugins = { "MT Power Drum Kit", "MT-PowerDrumKit", "Sitala", "ReaSamplOmatic5000" }, farg = { 245, 185, 40 },
    tips = "Trummor från NeuralNote blir ofta fel – för trummor är det bättre att behålla trum-stemmen som ljud, eller spela in egna trummor i MT Power Drum Kit (gratis)." },
}

function M.gissa_ljud(spar_namn)
  local l = (spar_namn or ""):lower()
  local regler = {
    { "bas", "bas" }, { "bass", "bas" }, { "piano", "piano" }, { "keys", "piano" }, { "organ", "piano" },
    { "gitarr", "gitarr" }, { "guitar", "gitarr" }, { "trum", "trummor" }, { "drum", "trummor" },
    { "perc", "trummor" }, { "stråk", "strakar" }, { "string", "strakar" }, { "pad", "pad" },
    { "sång", "synt" }, { "vocal", "synt" }, { "synth", "synt" }, { "övrigt", "synt" }, { "other", "synt" },
  }
  for _, rg in ipairs(regler) do
    if l:find(rg[1], 1, true) then
      for _, x in ipairs(M.LJUD) do if x.id == rg[2] then return x end end
    end
  end
  return M.LJUD[2]
end

-- Vilket plugin blir det för en ljudtyp? (namn att söka på, eller ReaSynth som reserv)
function M.plugin_for(ljud, installerat)
  installerat = installerat or M.installerade_plugins()
  for _, p in ipairs(ljud.plugins) do
    if installerat:find(p:lower(), 1, true) or p == "ReaSamplOmatic5000" then return p end
  end
  return "ReaSynth"
end

-- Lägger rätt instrument på spåret (tar bort gamla instrument först). Returnerar fx-index och pluginnamn.
function M.satt_ljud(spar, ljud)
  for f = r.TrackFX_GetCount(spar) - 1, 0, -1 do
    local _, n = r.TrackFX_GetFXName(spar, f, "")
    if n:match("^%w+i:") then r.TrackFX_Delete(spar, f) end
  end
  local plugin = M.plugin_for(ljud)
  local fx = r.TrackFX_AddByName(spar, plugin, false, -1000) -- -1000 = först i kedjan
  if fx < 0 then plugin = "ReaSynth"; fx = r.TrackFX_AddByName(spar, plugin, false, -1000) end
  r.SetTrackColor(spar, r.ColorToNative(ljud.farg[1], ljud.farg[2], ljud.farg[3]))
  return fx, plugin
end

-- Gör spåret redo för MIDI-keyboard
function M.midi_redo(spar)
  r.SetMediaTrackInfo_Value(spar, "I_RECINPUT", 4096 | (63 << 5))
  r.SetMediaTrackInfo_Value(spar, "I_RECMODE", 0)
  r.SetMediaTrackInfo_Value(spar, "I_RECMON", 1)
end

-- Liten meny vid musen. Returnerar valt nummer (1..) eller 0.
function M.meny(rader)
  local x, y = r.GetMousePosition()
  gfx.init("", 0, 0, 0, x, y)
  gfx.x, gfx.y = gfx.mouse_x, gfx.mouse_y
  local val = gfx.showmenu(table.concat(rader, "|"))
  gfx.quit()
  return val
end

-- Kör ett annat Stigge-verktyg som egen åtgärd (eget fönster, egen bakgrundsloop)
function M.kor_skript(fil)
  local id = r.AddRemoveReaScript(true, 0, M.skriptmapp() .. "/" .. fil, true)
  if id and id ~= 0 then r.Main_OnCommand(id, 0) end
end

-- Efter Suno-import / stem-uppdelning: lägga in andningar direkt?
function M.fraga_andningar()
  local senast = r.GetExtState("Stigge", "andningar_val")
  local VAL = { "kvinna", "man", "egna" }
  local rader = { "#Lägga in naturliga andetag i sången?" }
  local text = { "Ja – kvinnoröst", "Ja – mansröst", "Ja – mina egna andningsljud" }
  for i, t in ipairs(text) do rader[#rader + 1] = (VAL[i] == senast and "!" or "") .. t end
  rader[#rader + 1] = "Nej, inte nu"
  local val = M.meny(rader)
  local v = VAL[val - 1]
  if not v then return end
  r.SetExtState("Stigge", "andningar_val", v, true)
  r.SetExtState("Stigge", "andningar_auto", v, false)
  M.kor_skript("Stigge_Andningar.lua")
end

-- Logg som "Rapport till Claude" tar med (för felsökning). Inga nycklar här!
function M.logg(text)
  r.RecursiveCreateDirectory(M.TMP, 0)
  local f = io.open(M.TMP .. "/logg.txt", "ab")
  if f then f:write(os.date("%Y-%m-%d %H:%M:%S ") .. tostring(text):gsub("\n", " | ") .. "\n") f:close() end
end

-- Gör om Lua-värden till JSON. Tabeller med markeringen M.ARRAY (eller 1..n) blir [ ].
function M.json_skriv(v)
  local t = type(v)
  if t == "string" then return M.json_strang(v)
  elseif t == "number" then return (v == math.floor(v) and string.format("%d", v)) or string.format("%.14g", v)
  elseif t == "boolean" then return v and "true" or "false"
  elseif t == "nil" then return "null"
  elseif t == "table" then
    local ar_lista = getmetatable(v) == M.ARRAY or (#v > 0 and next(v, #v) == nil)
    local delar = {}
    if ar_lista then
      for i = 1, #v do delar[i] = M.json_skriv(v[i]) end
      return "[" .. table.concat(delar, ",") .. "]"
    end
    local nycklar = {}
    for k in pairs(v) do nycklar[#nycklar + 1] = tostring(k) end
    table.sort(nycklar)
    for _, k in ipairs(nycklar) do delar[#delar + 1] = M.json_strang(k) .. ":" .. M.json_skriv(v[k]) end
    return "{" .. table.concat(delar, ",") .. "}"
  end
  return "null"
end
function M.lista(t) return setmetatable(t or {}, M.ARRAY) end

-- Skriver en bit av ett ljudklipp till en egen WAV-fil (16 bit, 44,1 kHz, stereo).
-- start_s och langd_s räknas från klippets början. Används när AI:n ska få just en del av ett spår.
function M.skriv_wav(fil, take, start_s, langd_s)
  local SR, KAN = 44100, 2
  local acc = r.CreateTakeAudioAccessor(take)
  local totalt = math.floor(langd_s * SR)
  local bitar = {}
  local BLOCK = 4096
  local buf = r.new_array(BLOCK * KAN)
  local klart = 0
  while klart < totalt do
    local n = math.min(BLOCK, totalt - klart)
    buf.clear()
    r.GetAudioAccessorSamples(acc, SR, KAN, start_s + klart / SR, n, buf)
    local t = buf.table(1, n * KAN)
    for i = 1, n * KAN do
      local v = math.floor((t[i] or 0) * 32767 + 0.5)
      t[i] = v > 32767 and 32767 or (v < -32768 and -32768 or v)
    end
    bitar[#bitar + 1] = string.pack("<" .. string.rep("i2", n * KAN), table.unpack(t, 1, n * KAN))
    klart = klart + n
  end
  r.DestroyAudioAccessor(acc)
  local data = table.concat(bitar)
  local huvud = "RIFF" .. string.pack("<I4", 36 + #data) .. "WAVE" ..
    "fmt " .. string.pack("<I4I2I2I4I4I2I2", 16, 1, KAN, SR, SR * KAN * 2, KAN * 2, 16) ..
    "data" .. string.pack("<I4", #data)
  return M.skriv(fil, huvud .. data)
end

return M
