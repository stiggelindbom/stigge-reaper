-- Motor: Lyssna ut orden i sången – taligenkänning (Whisper) via fal
-- POST https://queue.fal.run/fal-ai/whisper  { audio_url, task = "transcribe", language = "sv" }
-- Svar: { text = "...", chunks = [ { timestamp = [start, slut], text = "..." } ] }
-- Ljudet laddas upp en gång; adressen följer med i resultatet så att nästa steg kan återanvända den.

local M = {}
local MODELL = "fal-ai/whisper"
local USD_PER_SEK = 0 -- fal anger "$0 per compute second" för fal-ai/whisper (kontrollerat 2026-12-13)

function M.pris(indata) return (tonumber(indata.langd_s) or 30) * USD_PER_SEK end

function M.starta(indata, inst, AI)
  if not AI.nyckel("fal") then return nil end
  local j = AI.fal_nytt("text" .. os.time(), MODELL,
    { task = "transcribe", language = indata.sprak or "sv", chunk_level = "segment" }, indata.ljud, "audio_url")
  j.bara_data = true
  j.langd = tonumber(indata.langd_s) or 30
  return j
end

function M.status(j, AI)
  AI.fal_steg(j)
  if j.tillstand == "klar" and not j.betalt then
    j.betalt = true
    AI.kostnad("fal", j.langd * USD_PER_SEK, "Lyssna ut orden (Whisper)")
  end
  return j.tillstand, 0, j.tillstand == "kör" and "Lyssnar ut orden …" or j.meddelande
end

function M.resultat(j, AI)
  local d = j.data or {}
  local rader = {}
  if type(d.chunks) == "table" then
    for _, c in ipairs(d.chunks) do
      if type(c.text) == "string" and c.text:match("%S") then rader[#rader + 1] = c.text:match("^%s*(.-)%s*$") end
    end
  end
  local text = #rader > 0 and table.concat(rader, "\n") or (type(d.text) == "string" and d.text:match("^%s*(.-)%s*$") or "")
  return { typ = "rapport", text = text, ljud_url = j.body.audio_url, kostnad_kr = j.langd * USD_PER_SEK * AI.KR_PER_USD }
end

return M
