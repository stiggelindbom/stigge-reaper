-- Motor: Stämma – Claude skriver en ny stämma (bas, trummor, synt, keys …) som MIDI
-- Claude får tempo, taktart, tonart och befintliga noter som kontext och svarar
-- med noter i ett fast JSON-schema (structured outputs = alltid giltig JSON).

local M = {}
local MODELL = "claude-sonnet-5-5"
local PRIS_IN, PRIS_UT = 2.0, 10.0 -- USD per miljon tokens

local SYSTEM = [[Du är en erfaren producent och arrangör som skriver MIDI-stämmor åt DJ Stigge (svensk pop/dans/schlager-remixer).
Du får tempo, taktart, tonart, antal takter och befintliga noter i låten (om det finns). Skriv stämman som efterfrågas så att den låter musikalisk och följer harmoniken i de befintliga noterna.

Regler för noterna:
- "takt" börjar på 1. "slag" börjar på 1.0 och räknas i taktartens slag (i 4/4: 1.0, 1.5, 2.0 … 4.75). Använd sextondelar som minsta enhet (steg om 0.25 i 4/4).
- "langd_slag" är längden i slag (minst 0.25).
- "ton" är MIDI-nummer (60 = C4). Rimliga omfång: bas 28–55, keys/piano 48–84, pad 48–79, lead 60–91.
- Trummor enligt General MIDI: 36 bastrumma, 38 virvel, 39 handklapp, 42 stängd hihat, 46 öppen hihat, 49 crash, 51 ride, 45/47/50 tom-tom.
- "styrka" 1–127. Variera styrkan lite så att det låter levande.
- Skriv olika varianter: t.ex. en enkel, en rytmisk och en med mer rörelse. Ge varje variant ett kort svenskt namn som beskriver den.]]

local SCHEMA = {
  type = "object",
  additionalProperties = false,
  required = { "varianter" },
  properties = {
    varianter = {
      type = "array",
      items = {
        type = "object",
        additionalProperties = false,
        required = { "namn", "instrument", "noter" },
        properties = {
          namn = { type = "string" },
          instrument = { type = "string", enum = { "bas", "keys", "pad", "lead", "trummor" } },
          noter = {
            type = "array",
            items = {
              type = "object",
              additionalProperties = false,
              required = { "takt", "slag", "langd_slag", "ton", "styrka" },
              properties = {
                takt = { type = "integer" },
                slag = { type = "number" },
                langd_slag = { type = "number" },
                ton = { type = "integer" },
                styrka = { type = "integer" },
              },
            },
          },
        },
      },
    },
  },
}

function M.pris(indata, inst)
  -- grov uppskattning: ca 3 000 tokens in, 1 500 ut per variant
  local v = tonumber(indata.varianter) or 3
  return (3000 * PRIS_IN + 1500 * v * PRIS_UT) / 1e6
end

function M.starta(indata, inst, AI)
  local G = AI.G
  local kontext = {}
  kontext[#kontext + 1] = string.format("Tempo: %.1f BPM. Taktart: %s. Tonart: %s. Antal takter: %d.",
    indata.tempo or 120, indata.taktart or "4/4", indata.tonart or "okänd – gissa från noterna", indata.takter or 8)
  kontext[#kontext + 1] = "Önskad stämma: " .. (indata.instrument or "bas") .. ". Beskrivning: " .. (indata.beskrivning ~= "" and indata.beskrivning or "passande stämma") .. "."
  kontext[#kontext + 1] = "Antal varianter: " .. (indata.varianter or 3) .. "."
  if indata.midi_kontext and #indata.midi_kontext > 0 then
    kontext[#kontext + 1] = "\nBefintliga noter i samma takter (spår: takt.slag ton längd):"
    for _, rad in ipairs(indata.midi_kontext) do kontext[#kontext + 1] = rad end
  else
    kontext[#kontext + 1] = "Det finns inga befintliga noter – skriv en stämma som fungerar i tonarten."
  end
  local jobb = AI.claude_nytt("midi" .. os.time(), {
    model = MODELL,
    max_tokens = 16000,
    system = SYSTEM,
    output_config = { effort = "medium", format = { type = "json_schema", schema = SCHEMA } },
    fallbacks = "default",
    messages = G.lista({ { role = "user", content = table.concat(kontext, "\n") } }),
  })
  jobb.indata = indata
  return jobb
end

function M.status(jobb, AI)
  AI.claude_steg(jobb)
  if jobb.tillstand == "klar" and not jobb.betalt then
    jobb.betalt = true
    local u = jobb.data.usage or {}
    jobb.usd = (tonumber(u.input_tokens) or 0) / 1e6 * PRIS_IN + (tonumber(u.output_tokens) or 0) / 1e6 * PRIS_UT
    AI.kostnad("claude", jobb.usd, "Ny stämma (" .. (jobb.indata.instrument or "?") .. ")")
  end
  return jobb.tillstand, 0, jobb.meddelande
end

function M.resultat(jobb, AI)
  local d = AI.G.json(AI.claude_text(jobb.data)) or {}
  return { typ = "midi", varianter = d.varianter or {}, kostnad_kr = (jobb.usd or 0) * AI.KR_PER_USD }
end

return M
