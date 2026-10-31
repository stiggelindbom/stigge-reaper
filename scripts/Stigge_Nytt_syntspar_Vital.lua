-- @description Stigge: Nytt syntspår med Vital
-- @author Stig Lindbom
-- Skapar ett MIDI-spår under det valda spåret, laddar synten Vital,
-- armar spåret och lyssnar på alla MIDI-keyboards.

local r = reaper

local valt = r.GetSelectedTrack(0, 0)
local index = valt and math.floor(r.GetMediaTrackInfo_Value(valt, "IP_TRACKNUMBER")) or r.CountTracks(0)

r.Undo_BeginBlock()
r.InsertTrackAtIndex(index, true)
local spar = r.GetTrack(0, index)
r.GetSetMediaTrackInfo_String(spar, "P_NAME", "Synt (Vital)", true)
r.SetTrackColor(spar, r.ColorToNative(150, 90, 255))

local fx = r.TrackFX_AddByName(spar, "Vital", false, -1)
if fx < 0 then
  r.Undo_EndBlock("Stigge: nytt syntspår", -1)
  r.ShowMessageBox(
    "Spåret är skapat, men Vital hittades inte.\n\n" ..
    "1. Ladda ner Vital gratis på vital.audio och installera (VST3).\n" ..
    "2. I REAPER: Options → Preferences → Plug-ins → VST → \"Re-scan\".\n" ..
    "3. Kör den här åtgärden igen.", "Nytt syntspår", 0)
  return
end

-- Ingång: alla MIDI-enheter, alla kanaler. Armat och medhörning på.
r.SetMediaTrackInfo_Value(spar, "I_RECINPUT", 4096 | (63 << 5))
r.SetMediaTrackInfo_Value(spar, "I_RECMODE", 0)
r.SetMediaTrackInfo_Value(spar, "I_RECMON", 1)
r.SetMediaTrackInfo_Value(spar, "I_RECARM", 1)
r.SetOnlyTrackSelected(spar)
r.TrackFX_Show(spar, fx, 3) -- öppna Vital i eget fönster
r.TrackList_AdjustWindows(false)
r.Undo_EndBlock("Stigge: nytt syntspår med Vital", -1)
