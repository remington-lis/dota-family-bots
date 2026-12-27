local a=require(GetScriptDirectory()..'/FuncLib/systems/utils')local b=require(GetScriptDirectory()..'/FuncLib/func_utils')local c=require(GetScriptDirectory()..'/FuncLib/systems/version')local d=require(GetScriptDirectory()..'/FuncLib/systems/localization')local e=GetBot()local f=e:GetUnitName()if e==nil or e:IsInvulnerable()or not e:IsHero()or not e:IsAlive()or not string.find(f,"hero")or e:IsIllusion()then return end;if e.isInLanePhase==nil then e.isInLanePhase=false end;local g=nil;local h=nil;local i=nil;local j=0;local k=nil;local l=nil;local m=e:GetAttackRange()local n=e:GetAttackDamage()local o,p=b.Utils.NumHumanBotPlayersInTeam(GetOpposingTeam())local q,r=b.Utils.NumHumanBotPlayersInTeam(GetTeam())local s=false;local t=0;local u=1;local v=6;local w=false;if a.BuggyHeroesDueToValveTooLazy[f]then g=dofile(GetScriptDirectory().."/FuncLib/systems/override_generic/mode_laning_generic")end;function GetDesire()if ShouldSkipBotThink(GetBot())then return 0 end;return GetDesireRaw()end;function GetDesireRaw()PickOneAnnouncer()AnnounceMessages()e.isInLanePhase=false;local x=e:GetLevel()local y=DotaTime()m=e:GetAttackRange()h=e:GetNearbyLaneCreeps(1200,false)i=e:GetNearbyLaneCreeps(800,true)k=e:GetNearbyHeroes(1600,true,BOT_MODE_NONE)j=GetFurthestEnemyAttackRange(k)if g then l=g.GetBotTargetLane()else if IsLanMode and IsLanMode()then l=e:GetAssignedLane()else local z=b.GetPosition(e)if GetTeam()==TEAM_RADIANT then if z==2 then l=LANE_MID elseif z==1 or z==5 then l=LANE_BOT elseif z==3 or z==4 then l=LANE_TOP end else if z==2 then l=LANE_MID elseif z==1 or z==5 then l=LANE_TOP elseif z==3 or z==4 then l=LANE_BOT end end;if l==nil then l=e:GetAssignedLane()or LANE_MID end end end;if __LT_LANE_OVR then local ltOv=__LT_LANE_OVR[e:GetPlayerID()]if ltOv then l=ltOv end end;n=e:GetAttackDamage()if e:GetItemSlotType(e:FindItemSlot("item_quelling_blade"))==ITEM_SLOT_TYPE_MAIN then if e:GetAttackRange()>310 or e:GetUnitName()=="npc_dota_hero_templar_assassin"then n=n+4 else n=n+8 end end;if y<0 then return BOT_ACTION_DESIRE_NONE end;if b.GetEnemiesAroundAncient(e,3200)>0 then return BOT_MODE_DESIRE_NONE end;if e:WasRecentlyDamagedByAnyHero(3)and#b.Utils.GetLastSeenEnemyIdsNearLocation(e:GetLocation(),800)>0 then if b.GetHP(e)<0.4 and not b.WeAreStronger(e,1200)then return BOT_MODE_DESIRE_VERYLOW end end;if k~=nil and#k>=1 and(e:WasRecentlyDamagedByAnyHero(2.0)or b.IsGoingOnSomeone(e))then local A=k[1]local B=b.IsValidHero(A)and GetUnitToUnitDistance(e,A)or-1;if B>=0 and B<1000 and b.GetHP(A)<0.6 then return 0.1 end end;if b.Utils.IsTeamPushingSecondTierOrHighGround(e)then return BOT_MODE_DESIRE_NONE end;if g or b.GetPosition(e)==1 and b.IsPosxHuman(5)then if y<=9*60 then local C,D=GetBestLastHitCreep(i)if b.IsValid(C)then if b.GetPosition(e)<=2 or not b.IsThereNonSelfCoreNearby(700)then return 0.6 end end end end;if g and g.GetDesire~=nil then return g.GetDesire()end;if GetGameMode()==GAMEMODE_1V1MID or GetGameMode()==GAMEMODE_MO then return 1 end;local E={[LANE_TOP]=TOWER_TOP_2,[LANE_MID]=TOWER_MID_2,[LANE_BOT]=TOWER_BOT_2}local F=E[l]and GetTower(GetOpposingTeam(),E[l])if F==nil or not F:IsAlive()then return 0 end;local G=b.GetHP(e)local H=#k==0 or e:HasModifier('modifier_tower_aura_bonus')local I=H and 1 or RemapValClamped(G,0,0.7,0,1)if y<=10 then e.isInLanePhase=true;return 0.268*I end;if y<=10*60 then e.isInLanePhase=true;if b.IsCore(e)and H and not e:WasRecentlyDamagedByAnyHero(5.0)and not b.IsRetreating(e)then return BOT_MODE_DESIRE_HIGH+0.04 end;return(BOT_MODE_DESIRE_MODERATE-0.05)*I end;if y<=12*60 and x<=11 then return 0.2*I end;e.isInLanePhase=false;return BOT_MODE_DESIRE_NONE end;function GetFurthestEnemyAttackRange(J)local K=0;for D,L in pairs(J)do if b.IsValidHero(L)and not b.IsSuspiciousIllusion(L)then local M=L:GetAttackRange()if M>K then K=M end end end;return K end;local function N(O)local P=O:GetUnitName()if string.find(P,'ranged')then return 3 end;if string.find(P,'flagbearer')then return 2 end;return 1 end;function GetBestLastHitCreep(Q)local R=n-3;local S=nil;local T=0;for D,O in pairs(Q)do if b.IsValid(O)and b.CanBeAttacked(O)then local U=b.GetAttackProDelayTime(e,O)local V=N(O)if b.WillKillTarget(O,R,DAMAGE_TYPE_PHYSICAL,U)then if V>T then T=V;S=O end end end end;return S end;function GetBestDenyCreep(Q)local W=nil;local T=0;for D,O in pairs(Q)do if b.IsValid(O)and b.GetHP(O)<0.49 and b.CanBeAttacked(O)and O:GetHealth()<=n and b.IsInRange(e,O,m+150)then local V=N(O)if V>T then T=V;W=O end end end;return W end;local X=0;local function Y(Z)local _=e:GetNearbyTowers(900,true)if b.IsValidBuilding(_[1])and _[1]:GetAttackTarget()==e then for D,O in pairs(Z)do if b.IsValid(O)and b.IsInRange(e,O,m+100)then e:Action_AttackUnit(O,true)return true end end end;return false end;local function a0()for a1=1,#GetTeamPlayers(GetTeam())do local a2=GetTeamMember(a1)if a2~=nil and a2~=e and b.IsValidHero(a2)and (__LT_LANE_OF and __LT_LANE_OF(a2) or a2:GetAssignedLane())==l then return a2 end end;return nil end;--[[ lane fix 2026-12-07: on a team with a human, bots lane with the role-following Think below (the lane plan), not the game's built-in laning, which walks to the lane fixed at hero pick and ignores the plan ]] local ltRoleLaning=false;do local okLT,LTm=pcall(require,GetScriptDirectory()..'/FuncLib/local_tweaks')if okLT and type(LTm)=='table'and LTm.RoleLaning then local okR,v=pcall(LTm.RoleLaning,e)ltRoleLaning=okR and v==true end end;if g or b.GetPosition(e)==1 and b.IsPosxHuman(5)or ltRoleLaning then function Think()local _=e:GetNearbyTowers(1200,true)if Y(h)then return end;if b.IsValidBuilding(_[1])then local a3=GetUnitToUnitDistance(e,_[1])if a3<800 and#i<3 then if DotaTime()>=X then e:Action_MoveToLocation(b.VectorAway(e:GetLocation(),_[1]:GetLocation(),950)+RandomVector(75))X=DotaTime()+RandomFloat(1,3)return end end end;local C=GetBestLastHitCreep(i)if b.IsValid(C)then if b.IsValidBuilding(_[1])and b.IsValid(i[1])and GetUnitToUnitDistance(i[1],_[1])<700 and GetUnitToUnitDistance(i[1],e)>m then local a4=e:FindAoELocation(false,false,_[1]:GetLocation(),0,650,0,0)if a4.count<=3 then goto a5 end end;local a6=a0()if a6==nil or b.IsCore(e)or not b.IsCore(e)and b.IsCore(a6)and(not a6:IsAlive()or GetUnitToUnitDistance(a6,C)>a6:GetAttackRange()+400)then local a7=GetUnitToUnitDistance(e,C)if a7>m then local a8=m-C:GetBoundingRadius()local a9=b.GetXUnitsTowardsLocation2(C:GetLocation(),e:GetLocation(),a8)e:Action_MoveDirectly(a9)return else e:SetTarget(C)e:Action_AttackUnit(C,false)return end end::a5::end;local aa=GetBestDenyCreep(h)if b.IsValid(aa)then e:SetTarget(aa)e:Action_AttackUnit(aa,true)return end;if g then g.Think()return end;if b.IsValidBuilding(_[1])and b.CanBeAttacked(_[1])and b.IsValid(_[1]:GetAttackTarget())and _[1]:GetAttackTarget():IsCreep()then if#h>=3 then e:Action_AttackUnit(_[1],true)return end end;local ab=e:GetNearbyLaneCreeps(600,true)if#ab<=1 and not b.IsCore(e)and b.GetHP(e)>0.5 then for D,L in pairs(k)do if b.IsValidHero(L)and b.CanBeAttacked(L)and not b.IsSuspiciousIllusion(L)and b.IsInRange(e,L,m+150)then e:Action_AttackUnit(L,true)return end end end;if b.IsCore(e)and b.GetHP(e)>0.6 then for D,L in pairs(k)do if b.IsValidHero(L)and b.CanBeAttacked(L)and not b.IsSuspiciousIllusion(L)and b.IsInRange(e,L,m+50)then local ac=0;for D,ad in pairs(i)do if b.IsValid(ad)and ad:GetAttackTarget()==e then ac=ac+1 end end;if ac<=2 then e:Action_AttackUnit(L,true)return end end end end;local ae=GetLaneFrontAmount(GetTeam(),l,false)local af=GetLaneFrontAmount(GetOpposingTeam(),l,false)local ag=math.max(m,250,j)local ah=GetLaneFrontLocation(GetTeam(),l,-ag)if af<ae then ah=GetLaneFrontLocation(GetOpposingTeam(),l,-ag)end;if DotaTime()>=X then e:Action_MoveToLocation(ah+RandomVector(100))X=DotaTime()+RandomFloat(0.3,0.9)end end end;function PickOneAnnouncer()if s then return end;local ai=e:GetPlayerID()local aj=e:GetTeam()local ak=ai;for al=0,63 do if al~=ai then local am,an=pcall(IsPlayerBot,al)local ao,ap=pcall(GetTeamForPlayer,al)if am and ao and an and ap==aj and al<ak then ak=al end end end;e.isAnnouncer=ai==ak;s=true end;function AnnounceMessages()if DotaTime()>60 then return end;local aq=d.Get('welcome_msgs')local ar=b.IsModeTurbo()if(ar and DotaTime()>-50+GetTeam()*2 or not ar and DotaTime()>-75+GetTeam()*2)and u<#aq+1 and e.isAnnouncer and DotaTime()<0 then if GameTime()-t>=v then local as=aq[u]local at=u==1;if as then e:ActionImmediate_Chat(at and as..c.number or as,p==0 or at)end;u=u+1;t=GameTime()end end;if GetGameMode()~=GAMEMODE_1V1MID and not w then if DotaTime()>=0 and q>0 and r>0 then e:ActionImmediate_Chat(d.Get('pos_select_closed')..' ('..tostring(b.GetPosition(e))..')',true)w=true end end end;if SafeCall then local au=GetDesire;local av=Think;if au then GetDesire=SafeCall(au,0,'LANING_GetDesire')end;if av then Think=SafeCall(av,nil,'LANING_Think')end end
-- Local tweak (2026-11-30): bots fill the lanes the humans leave open, see FuncLib/local_tweaks.lua AutoLane
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local orig=GetDesire;if orig then function GetDesire()pcall(LT.AutoLane,GetBot());pcall(LT.LaneKeep,GetBot());pcall(LT.CounterItems,GetBot());pcall(LT.WardDuty,GetBot());pcall(LT.WatchDither,GetBot());pcall(LT.Snapshot,GetBot());pcall(LT.StandInAct,GetBot());return orig()end end end

do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local origLH=GetBestLastHitCreep;if origLH then function GetBestLastHitCreep(Q)local ok,d=pcall(LT.DeferLastHit,GetBot());if ok and d then return nil end;return origLH(Q)end end end

-- Commitment bonus (2026-12-06): see local_tweaks T.Sticky.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local d=o();local ok,v=pcall(LT.Sticky,GetBot(),BOT_MODE_LANING,d);if ok and v~=nil then return v end;return d end end end

-- Lane fix v3 (2026-12-07): the role-following Think above costs farm (step-2 test: stand-in "humans" got about
-- half their last hits). So it is used ONLY while a bot must lane somewhere other than its game lane; when the
-- planned lane equals GetAssignedLane() the bot is handed back to the game's built-in laning (Think = nil).
-- If the engine turns out to cache Think (still calls it after nil), hand-back is abandoned and logged.
do
	local LT = require(GetScriptDirectory() .. '/FuncLib/local_tweaks')
	local roleThink = Think
	if roleThink ~= nil and LT.LaneHandBack ~= nil then
		local me = GetBot()
		local handed, cached = false, false
		local function say(what) print('[COACH] {"lane_handback":"' .. what .. '","hero":"' .. string.gsub(me:GetUnitName(), 'npc_dota_hero_', '') .. '","t":' .. math.floor(DotaTime()) .. '}') end
		local wrap
		wrap = function()
			if not cached then
				local ok, back = pcall(LT.LaneHandBack, me)
				if ok and back then
					if handed then cached = true; me.__ltLaneHanded = nil; say('cached') return roleThink() end
					handed = true; me.__ltLaneHanded = true; Think = nil; say('builtin')
				end
			end
			return roleThink()
		end
		Think = wrap
		local od = GetDesire
		if od ~= nil then
			function GetDesire()
				-- test only: a stand-in "human" leaves the base for its lane at -0:55, like the family did in g1207b
				if DotaTime() > -55 and DotaTime() < 0 and LT.IsStandIn(me) then od(); if Think == nil then Think = wrap end; return 0.5 end -- od() first: it sets the lane the Think walks to
				if Think == nil and not cached then
					local ok, back = pcall(LT.LaneHandBack, me)
					if ok and not back then Think = wrap; handed = false; me.__ltLaneHanded = nil; say('role') end
				end
				return od()
			end
		end
	end
end

-- ===================== STAY AT THE WAVE (E23, 2026-12-25, UNPLAYED): process/e23-changes.md =====================
-- Before 10:00 the game's own attack mode (wish 0.5 to 0.95) pulls bots off the wave at heroes over 70% health; 3% of those runs end in a kill.
-- So laning asks for 0.96 while every enemy hero in sight within 1,200 is healthy. It gives way (today's number) when: a wish of our own pack is above
-- laning's (rune, defend, a call or ping, step out of a tower), he should retreat, a tower hit him, he stands in a spell area, or a teammate within
-- 1,200 is under 70% and was hit by a hero in the last 2 s (and for 3 s after): then he may go and help. Same rule for every bot and every team.
-- Setting: lane_stay 0 = OFF, the default until a staged lane test: a review and a recount found it would also stop 14 to 22 of 74 early kills. 1 = on. Must stay the last wrapper of GetDesire in this file. Log: [COACH] {"lane_stay":hero,"action":"hold"/"mate"}
do
	local LT = require(GetScriptDirectory() .. '/FuncLib/local_tweaks')
	local J = require(GetScriptDirectory() .. '/FuncLib/func_utils')
	local o = GetDesire
	local STAY, HEALTHY, FREED = 0.96, 0.7, 3
	local freeUntil, said, told = -100, -100, false
	local function share(u) return u:GetHealth() / math.max(1, u:GetMaxHealth()) end
	local function real(u) return J.IsValidHero(u) and not J.IsSuspiciousIllusion(u) end
	local function say(bot, what, now)
		if now - said < 15 then return end
		said = now
		print('[COACH] {"lane_stay":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","action":"' .. what .. '","t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
	end
	local function stay(bot, d)
		local now = DotaTime()
		if now < 0 or now >= 600 or d <= 0 or d >= STAY then return d end
		local TEST = LT.TestMode
		if LT.Num('lane_stay', 0) <= 0 or (TEST ~= nil and TEST.ab_team ~= nil and TEST.ab_team ~= GetTeam()) then return d end
		if not bot:IsAlive() or bot:GetActiveMode() ~= BOT_MODE_LANING or share(bot) <= 0.5 or bot:WasRecentlyDamagedByTower(3) then return d end
		local foes = 0
		for _, e in pairs(bot:GetNearbyHeroes(1200, true, BOT_MODE_NONE) or {}) do
			if real(e) then
				if share(e) <= HEALTHY then return d end
				foes = foes + 1
			end
		end
		if foes == 0 then return d end
		if #(bot:GetNearbyLaneCreeps(math.min(1600, bot:GetAttackRange() + 300), true) or {}) == 0 then return d end
		for mode, w in pairs(bot.__ltDes or {}) do -- what our own mode files last asked for (the ward file sometimes answers false)
			if type(w) ~= 'number' then w = 0 end
			if mode == BOT_MODE_RETREAT then if w >= 0.4 then return d end
			elseif mode ~= BOT_MODE_LANING and w > d then return d end
		end
		if type(bot.__ltOutpost) == 'number' and bot.__ltOutpost > d then return d end
		for _, z in pairs(GetAvoidanceZones() or {}) do
			if z.location ~= nil and GetUnitToLocationDistance(bot, z.location) <= (z.radius or 0) + 100 then return d end
		end
		for _, m in pairs(bot:GetNearbyHeroes(1200, false, BOT_MODE_NONE) or {}) do
			if m ~= bot and real(m) and share(m) < HEALTHY and m:WasRecentlyDamagedByAnyHero(2) then freeUntil = now + FREED end
		end
		if now < freeUntil then say(bot, 'mate', now) return d end
		say(bot, 'hold', now)
		return STAY
	end
	if o then
		function GetDesire()
			local d = o()
			if type(d) ~= 'number' then return d end
			local ok, v = pcall(stay, GetBot(), d)
			if ok and v ~= nil then return v end
			if not ok and not told then told = true print('[COACH] {"lt_error":"lane_stay","msg":"' .. string.gsub(tostring(v), '"', "'") .. '"}') end
			return d
		end
	end
end
-- E29 (2026-12-26): the recorder notes this file's answer (FuncLib/recorder.lua). Must stay the last wrapper of GetDesire. Changes nothing.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local k,a=pcall(LT.RecOpen);local d=o();if k and a then pcall(LT.RecClose,GetBot(),BOT_MODE_LANING,d)end;return d end end end
