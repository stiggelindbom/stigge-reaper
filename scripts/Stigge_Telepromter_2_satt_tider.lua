-- @description Stigge: Telepromter 2 – sätt tider på textraderna
-- @author Stig Lindbom
-- Spela låten och tryck MELLANSLAG precis när varje rad börjar.
-- Varje tryck blir en gul markör "♪ textrad" som iPaden läser.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")

local REAKTION = 0.10 -- sekunder: vi trycker alltid lite sent

local rader = G.las_rader()
if #rader == 0 then
  r.ShowMessageBox("Det finns ingen låttext i projektet ännu.\n\nKör först \"Stigge: Telepromter 1 – lägg in låttexten\".", "Telepromter", 0)
  return
end

local nasta = 1 -- nästa rad som ska få en tid
local tillagda = {} -- markörnummer i den ordning de lades till (för ångra)

local befintliga = G.textmarkorer()
if #befintliga > 0 then
  local svar = r.ShowMessageBox("Det finns redan " .. #befintliga .. " texttider.\n\nJa = börja om (de gamla tas bort)\nNej = fortsätt där du slutade", "Telepromter", 3)
  if svar == 2 then return end
  if svar == 6 then
    r.Undo_BeginBlock()
    for _, m in ipairs(befintliga) do r.DeleteProjectMarker(0, m.nummer, false) end
    r.Undo_EndBlock("Stigge: ta bort texttider", -1)
  else
    nasta = math.min(#befintliga + 1, #rader + 1)
  end
end

local function spelar()
  return r.GetPlayState() & 5 ~= 0 -- spelar eller spelar in
end

local function nu()
  if spelar() then return r.GetPlayPosition() end
  return r.GetCursorPosition()
end

local function tidtext(s)
  if s < 0 then s = 0 end
  return string.format("%d:%04.1f", math.floor(s / 60), s % 60)
end

local function markera()
  if nasta > #rader then return end
  local pos = nu()
  if spelar() then pos = math.max(0, pos - REAKTION) end
  r.Undo_BeginBlock()
  local nr = r.AddProjectMarker2(0, false, pos, 0, G.PREFIX .. rader[nasta], -1, G.FARG)
  r.Undo_EndBlock("Stigge: texttid rad " .. nasta, -1)
  tillagda[#tillagda + 1] = nr
  nasta = nasta + 1
end

local function angra()
  if nasta <= 1 then return end
  local nr = table.remove(tillagda)
  if not nr then
    local lista = G.textmarkorer()
    if #lista == 0 then return end
    nr = lista[#lista].nummer
  end
  r.DeleteProjectMarker(0, nr, false)
  nasta = nasta - 1
end

local B, H = 900, 460
gfx.init("Stigge – sätt texttider", B, H)
gfx.setfont(1, "Arial", 18)
gfx.setfont(2, "Arial", 40, string.byte("b"))
gfx.setfont(3, "Arial", 26)

local function skriv(text, y, font, rr, gg, bb)
  gfx.setfont(font)
  gfx.set(rr, gg, bb, 1)
  local w = gfx.measurestr(text)
  gfx.x = math.max(10, (gfx.w - w) / 2)
  gfx.y = y
  gfx.drawstr(text)
end

local function rita()
  gfx.set(0.07, 0.07, 0.09, 1)
  gfx.rect(0, 0, gfx.w, gfx.h, 1)

  skriv("MELLANSLAG = raden börjar nu    ENTER = spela/stoppa    BACKSTEG = ångra    ESC = stäng", 14, 1, 0.6, 0.6, 0.65)

  local mitt = gfx.h / 2 - 30
  if nasta > 1 then skriv(rader[nasta - 1], mitt - 70, 3, 0.4, 0.4, 0.45) end
  if nasta <= #rader then
    skriv("Nästa rad:", mitt - 22, 1, 1, 0.78, 0)
    skriv(rader[nasta], mitt + 4, 2, 1, 0.85, 0.2)
    if rader[nasta + 1] then skriv(rader[nasta + 1], mitt + 64, 3, 0.75, 0.75, 0.8) end
    if rader[nasta + 2] then skriv(rader[nasta + 2], mitt + 100, 3, 0.5, 0.5, 0.55) end
  else
    skriv("Klart! Alla rader har tider.", mitt, 2, 0.3, 0.9, 0.4)
    skriv("Öppna telepromtern på iPaden och spela låten.", mitt + 60, 3, 0.75, 0.75, 0.8)
  end

  local status = (spelar() and "▶ spelar  " or "■ stoppad  ") .. tidtext(nu()) ..
    "     rad " .. math.min(nasta, #rader) .. " av " .. #rader
  skriv(status, gfx.h - 36, 1, 0.6, 0.6, 0.65)
  gfx.update()
end

local function loop()
  local c = gfx.getchar()
  if c < 0 or c == 27 then gfx.quit() return end
  if c == 32 then markera()
  elseif c == 13 then r.Main_OnCommand(40044, 0) -- Transport: Play/stop
  elseif c == 8 then angra()
  end
  rita()
  r.defer(loop)
end

loop()
