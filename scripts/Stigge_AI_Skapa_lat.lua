-- @description Stigge AI: Skapa låt (skriv stil + text → AI gör en låt med sång)
-- @author Stig Lindbom
-- Motorn är ACE-Step via fal.ai. Det blir en skiss – inte Suno-kvalitet – men snabbt och billigt.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local AI = dofile(mapp .. "/stigge_ai.lua")
local G = AI.G
local RUBRIK = "Skapa låt med AI"

if not AI.nyckel("fal") then
  if r.ShowMessageBox("För att skapa låtar behövs fal-nyckeln.\n\nKopiera den i backoffice → 🔐 Valv → \"fal.ai API-nyckel\", och tryck OK för att klistra in den.", RUBRIK, 1) == 1 then
    G.kor_skript("Stigge_Nycklar.lua")
  end
  return
end

---------------------------------------------------------------- 1. Vilken text?
local projtext = G.las_rader()
local urklipp = r.CF_GetClipboard and (r.CF_GetClipboard() or "") or ""
local val = G.meny({
  "#Vad ska sjungas?",
  (#projtext > 0 and "" or "#") .. "Låttexten som finns i projektet" .. (#projtext > 0 and (" (" .. #projtext .. " rader)") or " (ingen inlagd)"),
  (urklipp:match("%S") and "" or "#") .. "Texten jag har kopierat" .. (urklipp:match("%S") and "" or " (urklipp är tomt)"),
  "En textfil …",
  "Ingen sång – bara musik",
})
if val < 2 then return end
local lattext = ""
if val == 2 then lattext = table.concat(projtext, "\n")
elseif val == 3 then lattext = urklipp
elseif val == 4 then
  local ok, fil = r.GetUserFileNameForRead("", "Välj textfilen med låttexten", "*.txt")
  if not ok or fil == "" then return end
  lattext = (G.las(fil) or ""):gsub("^\239\187\191", "")
end

---------------------------------------------------------------- 2. Stil, längd, versioner
local tempo = math.floor(r.Master_GetTempo() + 0.5)
local forra_stil = r.GetExtState("Stigge", "ai_senaste_stil")
local stil_forslag = forra_stil ~= "" and forra_stil or ("swedish pop, female vocals, happy, " .. tempo .. " bpm")
local kr = AI.pris("generate", { langd_s = 180, varianter = 2 })
local ok, svar = r.GetUserInputs(RUBRIK .. "  –  ca " .. AI.kr(kr) .. " för 2 versioner à 3 min", 3,
  "Stil (på engelska – genre, röst, känsla)|Längd i sekunder (högst 240)|Hur många versioner (1–3)|extrawidth=320|separator=|",
  stil_forslag .. "|180|2")
if not ok then return end
local stil, langd, antal = svar:match("^(.-)|([^|]*)|([^|]*)$")
stil = (stil or ""):match("^%s*(.-)%s*$")
if stil == "" then r.ShowMessageBox("Skriv en stil, t.ex. \"swedish pop, female vocals, happy\".", RUBRIK, 0) return end
r.SetExtState("Stigge", "ai_senaste_stil", stil, true)
langd = math.max(5, math.min(240, tonumber(langd) or 180))
antal = math.max(1, math.min(3, tonumber(antal) or 2))
local pris = AI.pris("generate", { langd_s = langd, varianter = antal })

---------------------------------------------------------------- 3. Kör
local jobb, fel = AI.starta("generate", { text = stil, lattext = lattext, langd_s = langd, varianter = antal }, {})
if not jobb then r.ShowMessageBox("Kunde inte starta: " .. tostring(fel), RUBRIK, 0) return end

local titel = string.format("Skapar %d version%s à %d:%02d  ·  ca %s", antal, antal > 1 and "er" or "",
  math.floor(langd / 60), langd % 60, AI.kr(pris))

AI.vanta(jobb, titel, function(res)
  if #res.filer == 0 then r.ShowMessageBox("AI:n gav inget ljud tillbaka. Försök igen.", RUBRIK, 0) return end
  AI.ljud_till_spar("AI-låt " .. os.date("%d/%m %H:%M"), res.filer, function(i)
    return "Version " .. i .. " (seed " .. tostring(res.seeds[i] or "?") .. ")"
  end, 0)
  r.ShowMessageBox(
    "Klart! " .. #res.filer .. " version" .. (#res.filer > 1 and "er" or "") .. " ligger i den lila mappen \"AI-låt\".\n\n" ..
    (#res.filer == 2 and "• Version 2 är tystad. Klicka på M-knappen på spåren för att växla mellan dem.\n" or "") ..
    (#res.filer == 3 and "• Version 2 och 3 är tystade. Klicka på M-knappen på spåren för att växla mellan dem.\n" or "") ..
    "• Gillar du en? Klicka på den och kör \"Lägg in låten\" → dela upp i stems → gör MIDI, andningar osv.\n" ..
    "• Dålig? Ta bort mappen (markera → Delete) och prova en annan stil.\n\n" ..
    "Kostade ca " .. AI.kr(res.kostnad_kr) .. ". Filerna sparades i projektets mapp \"AI-låtar\".\n\n" ..
    "Tänk på: det här är en skiss. Svensk sång kan bli ojämn. En bra skiss kan laddas upp i Suno som \"Cover\".",
    RUBRIK, 0)
end)
