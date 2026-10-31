-- Körs när REAPER startar (via Scripts/__startup.lua, som installern fixar).
-- Ser till att alla Stigge-verktyg finns i åtgärdslistan (Actions).
-- Sök på "Stigge" i Actions-listan för att hitta dem.

local r = reaper
local mapp = r.GetResourcePath() .. "/Scripts/Stigge"

local filer = {}
local i = 0
while true do
  local f = r.EnumerateFiles(mapp, i)
  if not f then break end
  if f:match("^Stigge_.*%.lua$") then filer[#filer + 1] = f end
  i = i + 1
end
table.sort(filer)

for n, f in ipairs(filer) do
  r.AddRemoveReaScript(true, 0, mapp .. "/" .. f, n == #filer)
end
