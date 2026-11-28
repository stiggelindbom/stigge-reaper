-- @description Stigge AI: AI-producenten – välj vad AI:n ska göra
-- @author Stig Lindbom

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local AI = dofile(mapp .. "/stigge_ai.lua")
local G = AI.G

local VAL = {
  { lage = "generate", text = "Skapa en ny låt   (du skriver stil och text – AI:n sjunger och spelar)", skript = "Stigge_AI_Skapa_lat.lua" },
  { lage = "stamma", text = "Skriv en ny stämma   (bas, trummor, synt, keys – som följer låten)", skript = "Stigge_AI_Ny_stamma.lua" },
  { lage = "rytm", text = "Rytmgenerator   (trumkomp: house, disco, latin, afro … – gratis)", skript = "Stigge_Rytmgenerator.lua", gratis = true },
  { lage = "resing", text = "Byt ord i sången   (markera raden – AI:n sjunger den nya texten)", skript = "Stigge_AI_Byt_ord.lua" },
  { lage = "continue", text = "Förläng markerat ljud", skript = nil },
  { lage = "transform", text = "Gör om markerat ljud   (\"gör mörkare\", ny stil …)", skript = nil },
  { lage = "listen", text = "Lyssna och analysera   (tempo, tonart, ackord, delar)", skript = nil },
}

local rader = { "#Vad ska AI:n göra?" }
for _, v in ipairs(VAL) do
  local finns = v.skript and (v.gratis or AI.finns(v.lage))
  local pris = (finns and not v.gratis) and AI.pris(v.lage, { langd_s = 180, varianter = 2 }) or 0
  rader[#rader + 1] = (finns and "" or "#") .. v.text ..
    (finns and (v.gratis and "" or ("   · ca " .. AI.kr(pris))) or "   (kommer snart)")
end
rader[#rader + 1] = "Hur fungerar det här?"

local val = G.meny(rader)
if val < 2 then return end
if val == #rader then
  r.ShowMessageBox(
    "AI-producenten gör jobbet åt dig – du väljer bara vad.\n\n" ..
    "• Skapa en ny låt: skriv vilken stil du vill ha (t.ex. \"swedish pop, female vocals\") och välj vilken text som ska sjungas. " ..
    "Efter några minuter ligger 1–3 versioner som nya spår. Det blir en skiss, inte Suno-kvalitet. Kräver fal-nyckeln.\n\n" ..
    "• Skriv en ny stämma: välj bas, trummor, synt, keys eller pad. Claude läser noterna som redan finns och skriver 3 varianter " ..
    "som MIDI-spår med rätt ljud. Markera först gärna de takter det gäller (dra i tidslinjen) – annars blir det 8 takter från markören. Kräver Claude-nyckeln.\n\n" ..
    "• Byt ord i sången: markera sångklippet och dra en tidsmarkering över raden. Programmet lyssnar ut orden, du ändrar dem, och AI:n sjunger om raden med samma melodi (2 versioner). Kräver fal-nyckeln.\n\n" ..
    "• Rytmgeneratorn: välj en stil (house, disco, latin, afro …) så skrivs ett trumkomp med mänsklig känsla. Gratis, ingen AI behövs.\n\n" ..
    "Före varje körning ser du ungefär vad det kostar. Kostnaden för det du gjort syns längst ner i panelen.\n\n" ..
    "Allt kan ångras med Ctrl+Z.", "AI-producenten", 0)
  return
end
local v = VAL[val - 1]
if v and v.skript then G.kor_skript(v.skript) end
