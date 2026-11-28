-- Motor: ACE-Step audio-to-audio via fal – används av två lägen:
--   resing    → edit_mode "lyrics": byt texten, behåll musiken och melodin
--   transform → edit_mode "remix":  gör om ljudet i en ny stil (kommer som eget steg)
-- POST https://queue.fal.run/fal-ai/ace-step/audio-to-audio
--   audio_url, edit_mode ("lyrics"|"remix"), original_tags, original_lyrics, tags, lyrics, seed
-- Pris: antas som ACE-Step, 0,0002 USD per sekund ljud (kontrolleras vid första riktiga körningen).

local M = {}
local MODELL = "fal-ai/ace-step/audio-to-audio"
local USD_PER_SEK = 0.0002

function M.pris(indata, inst)
  return (tonumber(indata.langd_s) or 30) * (tonumber(indata.varianter) or 2) * USD_PER_SEK
end

function M.starta(indata, inst, AI)
  if not AI.nyckel("fal") then return nil end
  local antal = math.max(1, math.min(3, math.floor(tonumber(indata.varianter) or 2)))
  local mapp = AI.projektmapp("AI-sång")
  local jobb = { delar = {}, langd = tonumber(indata.langd_s) or 30 }
  math.randomseed(os.time())
  for v = 1, antal do
    local seed = math.random(1, 2147483646)
    local body = {
      edit_mode = indata.edit_mode or "lyrics",
      original_tags = indata.original_tags or indata.text or "pop vocals",
      original_lyrics = indata.original_lattext or "",
      tags = indata.text or indata.original_tags or "pop vocals",
      lyrics = indata.lattext or "",
      seed = seed,
    }
    -- Ljudet: redan uppladdat (adress) eller en lokal fil som laddas upp först
    local del
    if indata.ljud_url then
      body.audio_url = indata.ljud_url
      del = AI.fal_nytt("a2a" .. os.time() .. "-" .. v, MODELL, body)
    else
      del = AI.fal_nytt("a2a" .. os.time() .. "-" .. v, MODELL, body, indata.ljud, "audio_url")
    end
    del.ut_mapp = mapp
    del.ut_namn = (body.edit_mode == "lyrics" and "Ny text " or "Ny version ") .. os.date("%Y-%m-%d %H%M") .. " " .. seed
    del.seed = seed
    jobb.delar[v] = del
  end
  return jobb
end

function M.status(jobb, AI)
  local klara, fel, msg = 0, 0, nil
  for _, d in ipairs(jobb.delar) do
    AI.fal_steg(d)
    if d.tillstand == "klar" then klara = klara + 1
    elseif d.tillstand == "fel" then fel = fel + 1; msg = d.meddelande
    else msg = msg or d.meddelande end
  end
  if klara + fel == #jobb.delar then
    if klara == 0 then return "fel", 0, msg end
    if not jobb.betalt then
      jobb.betalt = true
      AI.kostnad("fal", jobb.langd * klara * USD_PER_SEK, "Byt ord / gör om ljud (ACE-Step)")
    end
    return "klar", 100, "Klar"
  end
  return "kör", 0, (msg or "AI:n sjunger om …") .. "  (" .. klara .. "/" .. #jobb.delar .. " versioner klara)"
end

function M.resultat(jobb, AI)
  local filer, seeds = {}, {}
  for _, d in ipairs(jobb.delar) do
    if d.tillstand == "klar" and d.filer and d.filer[1] then
      filer[#filer + 1] = d.filer[1]
      seeds[#seeds + 1] = (d.data and d.data.seed) or d.seed
    end
  end
  return { typ = "wav", filer = filer, seeds = seeds, kostnad_kr = jobb.langd * #filer * USD_PER_SEK * AI.KR_PER_USD }
end

return M
