local a=require(GetScriptDirectory()..'/FuncLib/systems/defend')local b=GetBot()function GetDesire()if ShouldSkipBotThink(b)then return 0 end;return a.GetDefendDesire(b,LANE_TOP)end;if SafeCall then local c=GetDesire;local d=Think;if c then GetDesire=SafeCall(c,0,'DEFEND_TOWER_TOP_GetDesire')end;if d then Think=SafeCall(d,nil,'DEFEND_TOWER_TOP_Think')end end
-- Local tweak (2026-11-26): nudge only, see FuncLib/local_tweaks.lua
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local orig=GetDesire;function GetDesire()local d=orig();local ok,v=pcall(LT.LaneBias,GetBot(),LANE_TOP,d,false);if ok and v~=nil then d=v end;ok,v=pcall(LT.DefendOutnumbered,GetBot(),d);if ok and v~=nil then d=v end;return d end end

-- Commitment bonus (2026-12-06): see local_tweaks T.Sticky.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local d=o();local ok,v=pcall(LT.Sticky,GetBot(),BOT_MODE_DEFEND_TOWER_TOP,d);if ok and v~=nil then return v end;return d end end end
-- Read the room (2026-12-17): errand/solo trips cut when enemies are near or the bot is far ahead alone; see local_tweaks T.RoomCheck.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local d=o();local ok,v=pcall(LT.RoomCheck,GetBot(),d,'defend',LANE_TOP);if ok and v~=nil then return v end;return d end end end
-- E29 (2026-12-26): the recorder notes this file's answer (FuncLib/recorder.lua). Must stay the last wrapper of GetDesire. Changes nothing.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local k,a=pcall(LT.RecOpen);local d=o();if k and a then pcall(LT.RecClose,GetBot(),BOT_MODE_DEFEND_TOWER_TOP,d)end;return d end end end
