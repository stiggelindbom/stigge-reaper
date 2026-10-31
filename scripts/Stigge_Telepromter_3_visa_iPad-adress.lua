-- @description Stigge: Telepromter 3 – visa adressen till iPaden
-- @author Stig Lindbom
-- Letar upp datorns adress på wifi:t och REAPERs webbport och visar
-- vad du ska skriva i Safari på iPaden.

local r = reaper
local SIDA = "telepromter.html"

-- Hitta porten för REAPERs webbgränssnitt i reaper.ini
local port
local f = io.open(r.get_ini_file(), "r")
if f then
  for rad in f:lines() do
    local p = rad:match("^csurf_%d+=HTTP%s+%-?%d+%s+(%d+)")
    if p then port = p break end
  end
  f:close()
end

if not port then
  r.ShowMessageBox(
    "Webbgränssnittet är inte påslaget ännu. Gör så här (en gång):\n\n" ..
    "1. Options → Preferences (Ctrl+P)\n" ..
    "2. Klicka på \"Control/OSC/web\" i listan till vänster\n" ..
    "3. Klicka \"Add\"\n" ..
    "4. Control surface mode: välj \"Web browser interface\"\n" ..
    "5. Port: 8080\n" ..
    "6. Default interface: välj \"" .. SIDA .. "\"\n" ..
    "7. OK, OK – och om Windows frågar om brandväggen: Tillåt (privata nätverk)\n\n" ..
    "Kör sedan den här åtgärden igen.", "Telepromter – iPad", 0)
  return
end

-- Datorns lokala adress (bara på det egna nätverket, sparas ingenstans)
local adresser = {}
local ut = r.ExecProcess('cmd.exe /C ipconfig', 5000) or ""
for ip in ut:gmatch("IPv4[^:\r\n]*:%s*(%d+%.%d+%.%d+%.%d+)") do
  if not ip:match("^127%.") and not ip:match("^169%.254%.") then
    adresser[#adresser + 1] = ip
  end
end

local text
if #adresser == 0 then
  text = "Hittade inte datorns adress. Kontrollera att datorn är ansluten till wifi/nätverk.\n\n" ..
    "Adressen ser ut så här: http://<datorns-adress>:" .. port .. "/" .. SIDA
else
  local lankar = {}
  for _, ip in ipairs(adresser) do
    lankar[#lankar + 1] = "http://" .. ip .. ":" .. port .. "/" .. SIDA
  end
  text = "Skriv det här i Safari på iPaden:\n\n" .. table.concat(lankar, "\n") ..
    (#lankar > 1 and "\n\n(Datorn har flera nätverk – prova den översta först.)" or "") ..
    "\n\nTips:\n" ..
    "• iPaden och datorn måste vara på samma wifi.\n" ..
    "• Tryck på dela-knappen i Safari → \"Lägg till på hemskärmen\" så slipper du skriva nästa gång.\n" ..
    "• Stäng av automatisk skärmlåsning på iPaden: Inställningar → Skärm och ljusstyrka → Autolås → Aldrig."
  if r.CF_SetClipboard then
    r.CF_SetClipboard(lankar[1])
    text = text .. "\n\n(Adressen är kopierad till urklipp.)"
  end
end

r.ShowMessageBox(text, "Telepromter – iPad", 0)
