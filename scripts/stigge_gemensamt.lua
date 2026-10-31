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

return M
