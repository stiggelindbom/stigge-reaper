-- Installerar Stigge-verktygen inifrån REAPER (utan .exe – fungerar även när Windows
-- blockerar osignerade program).
-- Så här: packa upp zip-filen, och i REAPER: Actions (tryck ?) → sök "run reascript" →
-- "ReaScript: Run ReaScript (EEL2 or lua)..." → välj den här filen.

local r = reaper
local _, sokvag = r.get_action_context()
local kalla = sokvag:match("^(.*)[/\\]")
local RES = r.GetResourcePath()
local MAL = RES .. "/Scripts/Stigge"
local WWW = RES .. "/reaper_www_root"

local UPPDATERING = r.GetExtState("Stigge", "uppdatering_pagar") == "1"
r.DeleteExtState("Stigge", "uppdatering_pagar", false)

local function kopiera(fran, till)
  local f = io.open(fran, "rb")
  if not f then return false end
  local data = f:read("*a")
  f:close()
  local u = io.open(till, "wb")
  if not u then return false end
  u:write(data)
  u:close()
  return true
end

local function installera()
-- Hitta skriptmappen bredvid den här filen
local skript_mapp = kalla .. "/scripts"
if not r.file_exists(skript_mapp .. "/stigge_gemensamt.lua") then
  r.ShowMessageBox("Hittar inte mappen \"scripts\" bredvid installationsfilen.\n\n" ..
    "Packa upp HELA zip-filen först (högerklicka → Extrahera alla), och kör INSTALLERA_STIGGE.lua från den uppackade mappen.",
    "Installera Stigge-verktyg", 0)
  return
end
r.RecursiveCreateDirectory(MAL, 0)
r.RecursiveCreateDirectory(WWW, 0)
kopiera(kalla .. "/VERSION", MAL .. "/version.txt")

local antal, fel = 0, {}
local i = 0
while true do
  local f = r.EnumerateFiles(skript_mapp, i)
  if not f then break end
  if f:match("%.lua$") then
    if kopiera(skript_mapp .. "/" .. f, MAL .. "/" .. f) then antal = antal + 1 else fel[#fel + 1] = f end
  end
  i = i + 1
end
if not kopiera(kalla .. "/www/telepromter.html", WWW .. "/telepromter.html") then fel[#fel + 1] = "telepromter.html" end
os.remove(MAL .. "/Stigge_Nytt_syntspar_Vital.lua") -- gammal version

-- Starta verktygen automatiskt när REAPER startar
local start = RES .. "/Scripts/__startup.lua"
local f = io.open(start, "rb")
local innehall = f and f:read("*a") or ""
if f then f:close() end
if not innehall:find("stigge_registrera.lua", 1, true) then
  local u = io.open(start, "ab")
  if u then
    u:write('\nlocal f = reaper.GetResourcePath() .. "/Scripts/Stigge/stigge_registrera.lua"; if reaper.file_exists(f) then dofile(f) end -- Stigge-verktyg\n')
    u:close()
  else
    fel[#fel + 1] = "__startup.lua"
  end
end

if #fel > 0 then
  r.ShowMessageBox("Det mesta installerades (" .. antal .. " filer), men det här gick inte:\n" .. table.concat(fel, "\n") ..
    "\n\nSkicka en skärmbild av det här till Claude.", "Installera Stigge-verktyg", 0)
end

-- Registrera åtgärderna och öppna panelen direkt (ingen omstart behövs)
dofile(MAL .. "/stigge_registrera.lua")

local version = "?"
local vf = io.open(MAL .. "/version.txt")
if vf then version = (vf:read("*l") or "?"):match("^%s*(.-)%s*$"); vf:close() end
if UPPDATERING then
  r.AddRemoveReaScript(false, 0, sokvag, true) -- ta bort den tillfälliga installationsåtgärden
  if #fel == 0 then r.ShowMessageBox("Uppdaterat till version " .. version .. "!", "Stigge Studio", 0) end
elseif #fel == 0 then
  r.ShowMessageBox("Klart! " .. antal .. " filer installerade (version " .. version .. ").\n\n" ..
    "Stigge Studio-panelen öppnas nu – och varje gång du startar REAPER.\n" ..
    "Alla verktyg finns också i Actions-listan (tryck ?) – sök på \"Stigge\".\n\n" ..
    "Uppdatering senare: ladda ner nya zip-filen och kör installationen igen på samma sätt.",
    "Installera Stigge-verktyg", 0)
end
end

if UPPDATERING then r.defer(installera) else installera() end
