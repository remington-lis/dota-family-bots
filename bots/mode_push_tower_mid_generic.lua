local a=require(GetScriptDirectory()..'/FuncLib/systems/push')local b=GetBot()if b.PushLaneDesire==nil then b.PushLaneDesire={0,0,0}end;function GetDesire()if ShouldSkipBotThink(b)then return 0 end;return a.GetPushDesire(b,LANE_MID)end;function Think()if ShouldSkipBotThink(b)then return end;a.PushThink(b,LANE_MID)end;if SafeCall then local c=GetDesire;local d=Think;if c then GetDesire=SafeCall(c,0,'PUSH_TOWER_MID_GetDesire')end;if d then Think=SafeCall(d,nil,'PUSH_TOWER_MID_Think')end end
-- Local tweak (2026-11-26): nudge only, see FuncLib/local_tweaks.lua
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local orig=GetDesire;function GetDesire()local d=orig();local ok,v=pcall(LT.LaneBias,GetBot(),LANE_MID,d,true);if ok and v~=nil then d=v end;ok,v=pcall(LT.AdvantageBias,GetBot(),LANE_MID,d);if ok and v~=nil then d=v end;ok,v=pcall(LT.PushDials,GetBot(),LANE_MID,d);if ok and v~=nil then d=v end;ok,v=pcall(LT.FinishTower,GetBot(),LANE_MID,d);if ok and v~=nil then d=v end;return d end end

-- Local (2026-11-27): coach link, stage 1 plumbing test. Sends snapshots only; changes no behavior.
do local CL=nil;local okr,m=pcall(require,GetScriptDirectory()..'/FuncLib/coach_link');if okr then CL=m end;local orig=GetDesire;function GetDesire()if CL then pcall(CL.Tick,GetBot())end;return orig()end end

-- Commitment bonus (2026-12-06): see local_tweaks T.Sticky.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local d=o();local ok,v=pcall(LT.Sticky,GetBot(),BOT_MODE_PUSH_TOWER_MID,d);if ok and v~=nil then return v end;return d end end end
-- Read the room (2026-12-17): errand/solo trips cut when enemies are near or the bot is far ahead alone; see local_tweaks T.RoomCheck.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local d=o();local ok,v=pcall(LT.RoomCheck,GetBot(),d,'push',LANE_MID);if ok and v~=nil then return v end;return d end end end
-- E29 (2026-12-26): the recorder notes this file's answer (FuncLib/recorder.lua). Must stay the last wrapper of GetDesire. Changes nothing.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local k,a=pcall(LT.RecOpen);local d=o();if k and a then pcall(LT.RecClose,GetBot(),BOT_MODE_PUSH_TOWER_MID,d)end;return d end end end
