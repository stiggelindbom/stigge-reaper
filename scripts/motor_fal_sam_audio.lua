-- Motor: Plocka ut ett instrument med en beskrivning i ord (SAM Audio via fal)
-- POST https://queue.fal.run/fal-ai/sam-audio/separate
--   audio_url, prompt ("piano playing"), acceleration ("fast"|"balanced"|"quality"),
--   reranking_candidates (1–7), output_format ("wav"|"mp3")
-- Svar: { target = {url}, residual = {url}, duration, sample_rate }
-- Pris: 0,05 USD per 30 s ljud ut (+0,025 USD per 30 s per extra kandidat) – enligt fal, kontrollerat 2026-12-13.

local M = {}
local MODELL = "fal-ai/sam-audio/separate"
local USD_PER_30S = 0.05

function M.pris(indata)
  local s = tonumber(indata.langd_s) or 30
  return math.ceil(s / 30) * USD_PER_30S
end

function M.starta(indata, inst, AI)
  if not AI.nyckel("fal") then return nil end
  local j = AI.fal_nytt("plocka" .. os.time(), MODELL, {
    prompt = indata.text or "piano playing",
    acceleration = "quality",
    reranking_candidates = 1,
    output_format = "wav",
  }, indata.ljud, "audio_url")
  j.ut_mapp = AI.projektmapp("Instrument")
  j.ut_namn = (indata.namn or "Instrument"):gsub('[<>:"/\\|?*]', "_") .. " " .. os.date("%H%M%S")
  j.langd = tonumber(indata.langd_s) or 30
  return j
end

function M.status(j, AI)
  AI.fal_steg(j)
  if j.tillstand == "klar" and not j.betalt then
    j.betalt = true
    AI.kostnad("fal", M.pris({ langd_s = j.langd }), "Plocka ut instrument (SAM Audio)")
  end
  return j.tillstand, 0, j.tillstand == "kör" and (j.meddelande or "AI:n letar efter instrumentet …") or j.meddelande
end

function M.resultat(j, AI)
  local mal, rest
  for _, f in ipairs(j.filer or {}) do
    if f:find(" target%.%w+$") then mal = f elseif f:find(" residual%.%w+$") then rest = f end
  end
  return { typ = "wav", instrument = mal, resten = rest, kostnad_kr = M.pris({ langd_s = j.langd }) * AI.KR_PER_USD }
end

return M
