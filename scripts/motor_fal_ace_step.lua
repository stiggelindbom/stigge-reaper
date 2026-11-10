-- Motor: Generate – ACE-Step via fal (text + stil → låt med sång)
-- POST https://queue.fal.run/fal-ai/ace-step
--   tags (krävs): genre, stämning, röst, bpm – kommaseparerat
--   lyrics: [verse]/[chorus]/[bridge] …, tom eller "[inst]" = instrumental
--   duration: 5–240 s · seed: sparas alltid
--   number_of_steps 27, guidance_scale 15, lyric_guidance_scale 1.5 (standard, visas inte)
-- Svar: {"audio":{"url":…}, "seed":…}  ·  Pris 0,0002 USD per sekund ljud.

local M = {}
local MODELL = "fal-ai/ace-step"
local USD_PER_SEK = 0.0002

-- Suno-taggar → ACE-Step. Instruktioner i hakparentes (t.ex. "[male vocals, playful]") flyttas till tags.
local SEKTIONER = {
  { "pre%-?chorus", "[verse]" }, { "post%-?chorus", "[chorus]" },
  { "verse", "[verse]" }, { "vers", "[verse]" }, { "chorus", "[chorus]" }, { "refräng", "[chorus]" }, { "hook", "[chorus]" },
  { "bridge", "[bridge]" }, { "stick", "[bridge]" },
  { "intro", "[inst]" }, { "outro", "[inst]" }, { "instrumental", "[inst]" }, { "inst", "[inst]" },
  { "break", "[inst]" }, { "drop", "[inst]" }, { "solo", "[inst]" }, { "interlude", "[inst]" },
}

function M.oversatt(text, tags)
  local ut, extra = {}, {}
  for rad in ((text or "") .. "\n"):gmatch("([^\r\n]*)\r?\n") do
    local inne = rad:match("^%s*%[(.-)%]%s*$")
    if inne then
      local l = inne:lower()
      local tagg
      for _, s in ipairs(SEKTIONER) do
        if l:match("^%s*" .. s[1]) then tagg = s[2] break end
      end
      if tagg then ut[#ut + 1] = tagg
      elseif inne:match("%S") then extra[#extra + 1] = inne:match("^%s*(.-)%s*$") end
    else
      ut[#ut + 1] = rad
    end
  end
  local lyrics = table.concat(ut, "\n"):gsub("^%s+", ""):gsub("%s+$", "")
  local alla = { tags }
  for _, e in ipairs(extra) do alla[#alla + 1] = e end
  return lyrics ~= "" and lyrics or "[inst]", table.concat(alla, ", ")
end

function M.pris(indata, inst)
  return (tonumber(indata.langd_s) or 180) * (tonumber(indata.varianter) or 1) * USD_PER_SEK
end

function M.starta(indata, inst, AI)
  if not AI.nyckel("fal") then return nil end
  local langd = math.max(5, math.min(240, math.floor(tonumber(indata.langd_s) or 180)))
  local antal = math.max(1, math.min(3, math.floor(tonumber(indata.varianter) or 2)))
  local tags = indata.text or ""
  if indata.tempo and not tags:lower():find("bpm") then tags = tags .. ", " .. math.floor(indata.tempo + 0.5) .. " bpm" end
  local lyrics, alla_tags = M.oversatt(indata.lattext, tags)
  local mapp = AI.projektmapp("AI-låtar")
  local jobb = { delar = {}, langd = langd, tags = alla_tags, lyrics = lyrics }
  math.randomseed(os.time())
  for v = 1, antal do
    local seed = math.random(1, 2147483646)
    local del = AI.fal_nytt("ace" .. os.time() .. "-" .. v, MODELL, {
      tags = alla_tags, lyrics = lyrics, duration = langd, seed = seed,
      number_of_steps = 27, guidance_scale = 15, lyric_guidance_scale = 1.5,
    })
    del.ut_mapp = mapp
    del.ut_namn = "ACE " .. os.date("%Y-%m-%d %H%M") .. " " .. seed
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
  if fel > 0 and klara + fel == #jobb.delar then
    if klara == 0 then return "fel", 0, msg end
    return "klar", 100, "Klar (" .. klara .. " av " .. #jobb.delar .. " versioner)"
  end
  if klara == #jobb.delar then
    if not jobb.betalt then
      jobb.betalt = true
      AI.kostnad("fal", jobb.langd * klara * USD_PER_SEK, "Skapa låt (ACE-Step)")
    end
    return "klar", 100, "Klar"
  end
  local t = "kör"
  for _, d in ipairs(jobb.delar) do if d.tillstand == "köar" then t = "köar" end end
  return t, 0, (msg or "AI:n skapar låten …") .. "  (" .. klara .. "/" .. #jobb.delar .. " versioner klara)"
end

function M.resultat(jobb, AI)
  local filer, seeds = {}, {}
  for _, d in ipairs(jobb.delar) do
    if d.tillstand == "klar" and d.filer and d.filer[1] then
      filer[#filer + 1] = d.filer[1]
      seeds[#seeds + 1] = (d.data and d.data.seed) or d.seed
    end
  end
  return { typ = "wav", filer = filer, seeds = seeds, kostnad_kr = jobb.langd * #filer * USD_PER_SEK * AI.KR_PER_USD,
    tags = jobb.tags }
end

return M
