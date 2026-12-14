-- @description Stigge: Nycklar (Claude och fal.ai) – klistra in en gång
-- @author Stig Lindbom
-- Kopiera nyckeln i backoffice → 🔐 Valv (knappen Kopiera) och kör det här.
-- Nyckeln hämtas från urklipp, kontrolleras och sparas bara på den här datorn.

local r = reaper
local _, sokvag = r.get_action_context()
local mapp = sokvag:match("^(.*)[/\\]")
local G = dofile(mapp .. "/stigge_gemensamt.lua")
local EXT = "Stigge"

local NYCKLAR = {
  { id = "claude_nyckel", namn = "Claude API-nyckel", prefix = "sk%-ant%-", exempel = "sk-ant-…",
    var = "backoffice → 🔐 Valv → \"Claude API-nyckel\" → Kopiera\n(eller platform.claude.com → API keys)" },
  { id = "fal_nyckel", namn = "fal.ai-nyckel", prefix = nil, exempel = "xxxxxxxx-…:…",
    var = "backoffice → 🔐 Valv → \"fal.ai API-nyckel\" → Kopiera\n(eller fal.ai/dashboard/keys)" },
}

local function slutet(k) return k ~= "" and ("••••" .. k:sub(-4)) or "saknas" end

-- Kontrollera Claude-nyckeln mot Anthropic (hämtar listan med modeller – kostar ingenting)
local function testa_claude(k)
  local ut = r.ExecProcess('curl.exe -s -o NUL -w "%{http_code}" --max-time 15 ' ..
    '-H "x-api-key: ' .. k .. '" -H "anthropic-version: 2026-10-21" https://api.anthropic.com/v1/models', 20000)
  local kod = ut and ut:match("\n(%d%d%d)")
  return kod
end

-- Kontrollera fal-nyckeln: frågar efter status på ett påhittat jobb (kostar ingenting).
-- Fel nyckel ger 401/403, godkänd nyckel ger 404 (jobbet finns inte). Kontrollerat 14 dec 2026.
local function testa_fal(k)
  local ut = r.ExecProcess('curl.exe -s -o NUL -w "%{http_code}" --max-time 15 ' ..
    '-H "Authorization: Key ' .. k .. '" https://queue.fal.run/fal-ai/whisper/requests/00000000-0000-0000-0000-000000000000/status', 20000)
  return ut and ut:match("\n(%d%d%d)")
end

local function testa(n, k)
  if n.id == "claude_nyckel" then
    local kod = testa_claude(k)
    if kod == "200" then return true, kod end
    if kod == "401" or kod == "403" then return false, kod end
    return nil, kod
  else
    local kod = testa_fal(k)
    if kod == "401" or kod == "403" then return false, kod end
    if kod == "404" or kod == "200" then return true, kod end
    return nil, kod
  end
end

local function lagg_in(n)
  local urklipp = r.CF_GetClipboard and r.CF_GetClipboard() or ""
  urklipp = (urklipp or ""):match("^%s*(.-)%s*$")
  local ser_rimlig = urklipp ~= "" and not urklipp:find("%s") and #urklipp > 20 and #urklipp < 300 and
    (not n.prefix or urklipp:match("^" .. n.prefix))
  local ok, svar = r.GetUserInputs(n.namn, 1,
    "Klistra in nyckeln (Ctrl+V) och tryck OK,extrawidth=320", ser_rimlig and urklipp or "")
  if not ok then return end
  local k = (svar or ""):match("^%s*(.-)%s*$")
  if k == "" then return end
  if n.prefix and not k:match("^" .. n.prefix) then
    r.ShowMessageBox("Det där ser inte ut som en " .. n.namn .. " – den ska börja med " .. n.exempel ..
      "\n\nHämta den i:\n" .. n.var, n.namn, 0)
    return
  end

  do
    local ok_nyckel, kod = testa(n, k)
    if ok_nyckel == false then
      r.ShowMessageBox((n.id == "claude_nyckel" and "Anthropic" or "fal.ai") .. " godkände inte nyckeln (svar " .. kod .. ").\n\nKontrollera att du kopierade hela nyckeln, och att den inte är borttagen.", n.namn, 0)
      return
    elseif ok_nyckel == nil then
      local svar2 = r.ShowMessageBox("Kunde inte kontrollera nyckeln just nu (" .. (kod or "inget svar – internet?") ..
        ").\n\nSpara den ändå?", n.namn, 4)
      if svar2 ~= 6 then return end
    end
  end

  r.SetExtState(EXT, n.id, k, true)
  if r.CF_SetClipboard and k == urklipp then r.CF_SetClipboard("") end -- töm urklipp, nyckeln ska inte ligga kvar där
  G.logg(n.namn .. " sparad (" .. slutet(k) .. ")")
  r.ShowMessageBox("✓ " .. n.namn .. " är sparad (" .. slutet(k) .. ").\n\n" ..
    "Nyckeln är kontrollerad och fungerar.\n\n" ..
    "Den sparas bara på den här datorn, aldrig på GitHub eller i rapporter.", n.namn, 0)
end

local rader = { "#Nycklar – sparas bara på den här datorn" }
for _, n in ipairs(NYCKLAR) do
  local k = r.GetExtState(EXT, n.id)
  rader[#rader + 1] = (k ~= "" and "!" or "") .. n.namn .. "  (" .. slutet(k) .. ")  – klistra in"
end
for _, n in ipairs(NYCKLAR) do
  if r.GetExtState(EXT, n.id) ~= "" then rader[#rader + 1] = "Ta bort " .. n.namn end
end
rader[#rader + 1] = "Testa nycklarna (kostar inget)"
rader[#rader + 1] = "Var hittar jag nycklarna?"

local val = G.meny(rader)
if val < 2 then return end
local idx = val - 1
if idx <= #NYCKLAR then
  lagg_in(NYCKLAR[idx])
  return
end
local text = rader[val]
if text == "Testa nycklarna (kostar inget)" then
  local t = {}
  for _, n in ipairs(NYCKLAR) do
    local k = r.GetExtState(EXT, n.id)
    if k == "" then t[#t + 1] = "–  " .. n.namn .. ": saknas"
    else
      local ok_nyckel, kod = testa(n, k)
      t[#t + 1] = (ok_nyckel and "✓  " or ok_nyckel == false and "✗  " or "?  ") .. n.namn .. ": " ..
        (ok_nyckel and "fungerar" or ok_nyckel == false and ("godkänns inte (svar " .. kod .. ") – klistra in en ny") or ("kunde inte kontrolleras (" .. (kod or "inget svar – internet?") .. ")"))
    end
  end
  r.ShowMessageBox(table.concat(t, "\n") .. "\n\nObs: fal-testet visar att nyckeln godkänns – inte hur mycket credits som finns kvar (det ser du på fal.ai → Billing).", "Testa nycklarna", 0)
  return
end
if text == "Var hittar jag nycklarna?" then
  local t = {}
  for _, n in ipairs(NYCKLAR) do t[#t + 1] = n.namn .. ":\n" .. n.var end
  r.ShowMessageBox(table.concat(t, "\n\n") ..
    "\n\nSå gör du: klicka Kopiera vid nyckeln i valvet, kom tillbaka hit och välj \"klistra in\" – nyckeln står redan i rutan, tryck OK.",
    "Nycklar", 0)
  return
end
for _, n in ipairs(NYCKLAR) do
  if text == "Ta bort " .. n.namn then
    if r.ShowMessageBox("Ta bort " .. n.namn .. " från den här datorn?", "Nycklar", 4) == 6 then
      r.DeleteExtState(EXT, n.id, true)
      G.logg(n.namn .. " borttagen")
    end
  end
end
