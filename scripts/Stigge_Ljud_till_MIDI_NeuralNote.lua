-- @description Stigge: Ljud till MIDI med NeuralNote
-- @author Stig Lindbom
-- Lägger NeuralNote på det valda spåret (t.ex. bas-stemmen) och öppnar den.

local r = reaper

local spar = r.GetSelectedTrack(0, 0)
if not spar then
  r.ShowMessageBox("Markera först spåret du vill göra MIDI av (t.ex. basen).", "Ljud till MIDI", 0)
  return
end

local fx = r.TrackFX_AddByName(spar, "NeuralNote", false, 1) -- 1 = lägg till om den inte redan finns
if fx < 0 then
  r.ShowMessageBox(
    "NeuralNote hittades inte.\n\n" ..
    "1. Ladda ner NeuralNote gratis (sök på \"NeuralNote\", den finns på GitHub) och installera VST3-versionen.\n" ..
    "2. I REAPER: Options → Preferences → Plug-ins → VST → \"Re-scan\".\n" ..
    "3. Kör den här åtgärden igen.", "Ljud till MIDI", 0)
  return
end

r.TrackFX_Show(spar, fx, 3)
r.ShowMessageBox(
  "NeuralNote är öppen på spåret.\n\n" ..
  "1. Klicka på den röda inspelningsknappen i NeuralNote.\n" ..
  "2. Spela upp den del av låten du vill ha som MIDI i REAPER.\n" ..
  "3. Stoppa – NeuralNote visar noterna.\n" ..
  "4. Dra MIDI-filen från NeuralNote rakt ut på ett nytt spår i REAPER\n" ..
  "   (t.ex. det du skapar med \"Stigge: Nytt syntspår med Vital\").\n\n" ..
  "Bäst resultat: ett instrument i taget, t.ex. bas eller melodi.", "Ljud till MIDI", 0)
