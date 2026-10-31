-- @description Stigge: Telepromter 1 – lägg in låttexten
-- @author Stig Lindbom
-- Tar texten från urklipp (om SWS finns) eller från en .txt-fil
-- och sparar den i projektet. Sedan öppnas fönstret där du sätter tiderna.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")

local text

if r.CF_GetClipboard then
  local urklipp = r.CF_GetClipboard()
  if urklipp and urklipp:match("%S") then
    local forsta = G.tolka_text(urklipp)[1] or ""
    local svar = r.ShowMessageBox(
      "Vill du använda låttexten som ligger i urklipp?\n\nFörsta raden:\n" .. forsta ..
      "\n\nJa = använd urklipp\nNej = välj en textfil i stället", "Telepromter", 3)
    if svar == 2 then return end
    if svar == 6 then text = urklipp end
  end
end

if not text then
  local ok, fil = r.GetUserFileNameForRead("", "Välj textfilen med låttexten (.txt)", "*.txt")
  if not ok or fil == "" then return end
  local f = io.open(fil, "rb")
  if not f then
    r.ShowMessageBox("Kunde inte öppna filen:\n" .. fil, "Telepromter", 0)
    return
  end
  text = f:read("*a")
  f:close()
  text = text:gsub("^\239\187\191", "") -- ta bort ev. BOM
end

local rader = G.tolka_text(text)
if #rader == 0 then
  r.ShowMessageBox("Hittade ingen text.", "Telepromter", 0)
  return
end

G.spara_rader(rader)
r.MarkProjectDirty(0)

local svar = r.ShowMessageBox(#rader .. " rader är sparade i projektet.\n\nVill du sätta tiderna nu?", "Telepromter", 4)
if svar == 6 then
  dofile(mapp .. "/Stigge_Telepromter_2_satt_tider.lua")
end
