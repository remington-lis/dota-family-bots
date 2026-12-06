local a={}local b=require(GetScriptDirectory()..'/FuncLib/func_utils')local c=require(GetScriptDirectory()..'/FuncLib/systems/custom_loader')c.ThinkLess=c.Enable and c.ThinkLess or 1;local d=GetBot()local e=0;local f=0;local g=false;local h={RUNE_BOUNTY_1,RUNE_BOUNTY_2,RUNE_POWERUP_1,RUNE_POWERUP_2}local i,j,k,l,m,n;local o,p;local q={}local function r(s)local t=GetRuneSpawnLocation(s)if q[s]and GameTime()-q[s]<5 then return true end;for u=1,#GetTeamPlayers(GetTeam())do local v=GetTeamMember(u)if v~=nil and v:IsAlive()and not v:IsBot()then if GetUnitToLocationDistance(v,t)<2000 then q[s]=GameTime()return true end;local w=v:GetMostRecentPing()if w~=nil and w.normal_ping and b.GetDistance(w.location,t)<800 and GameTime()-w.time<5 then q[s]=GameTime()return true end end end;return false end;function GetDesire()if ShouldSkipBotThink(GetBot())then return 0 end;return GetDesireRaw()end;function GetDesireRaw()a.InitRune()if DotaTime()>2*60 and DotaTime()<6*60 and GetUnitToLocationDistance(d,GetRuneSpawnLocation(RUNE_POWERUP_2))<80 then return BOT_MODE_DESIRE_NONE end;g=d:FindItemSlot('item_bottle')>=0;i=b.GetHP(d)j=b.GetMP(d)k=b.GetPosition(d)l=d:GetActiveMode()m=d:GetActiveModeDesire()n=d:GetAssignedLane()o=d:GetNearbyHeroes(1600,false,BOT_MODE_NONE)or{}p=d:GetNearbyHeroes(1600,true,BOT_MODE_NONE)or{}if d:IsInvulnerable()and i>0.9 and d:DistanceFromFountain()<500 then return BOT_MODE_DESIRE_ABSOLUTE end;if DotaTime()>0 and#p>0 then if#p>#o then return BOT_MODE_DESIRE_NONE end;if d:WasRecentlyDamagedByAnyHero(2.0)and i<0.4 then return BOT_MODE_DESIRE_NONE end end;if b.Utils.IsTeamPushingSecondTierOrHighGround(d)then return BOT_MODE_DESIRE_NONE end;local x=b.Utils.CountEnemyHeroesNear(GetAncient(GetTeam()):GetLocation(),3200)if x>=1 then return BOT_MODE_DESIRE_NONE end;if b.Utils.CountEnemyHeroesOnHighGround(GetTeam())>=2 then return BOT_MODE_DESIRE_NONE end;if not b.IsInLaningPhase()then if b.IsPushing(d)or b.IsDefending(d)then return BOT_MODE_DESIRE_NONE end;local y=d:GetActiveMode()if y==BOT_MODE_PUSH_TOWER_TOP or y==BOT_MODE_PUSH_TOWER_MID or y==BOT_MODE_PUSH_TOWER_BOT then return BOT_MODE_DESIRE_NONE end end;if DotaTime()>=60 and DotaTime()<7*60 then local z=2500;if l==BOT_MODE_RUNE and d.rune and d.rune.normal and d.rune.normal.location~=nil and d.rune.normal.location~=-1 and GetUnitToLocationDistance(d,GetRuneSpawnLocation(d.rune.normal.location))<z then local A=GetRuneStatus(d.rune.normal.location)if A==RUNE_STATUS_AVAILABLE or A==RUNE_STATUS_UNKNOWN then return BOT_MODE_DESIRE_VERYHIGH end end;local B=a.GetLaningRuneDesire(z)if B>0 then return B end end;if d.rune and d.rune.normal then local C=b.IsInLaningPhase()and 1600 or 1200;local D=d.rune.normal;D.location,D.distance=a.GetBestRune()if D.distance>4000 and DotaTime()>=60*2 then return BOT_MODE_DESIRE_NONE end;if DotaTime()<0 and not d:WasRecentlyDamagedByAnyHero(10.0)then return BOT_MODE_DESIRE_MODERATE end;if not b.IsInLaningPhase()and D.distance>2000 then return BOT_MODE_DESIRE_NONE end;if D.location~=-1 then D.type=GetRuneType(D.location)D.status=GetRuneStatus(D.location)local E=GetRuneSpawnLocation(D.location)if D.distance<1200 then for F,G in pairs(o)do if G~=nil and not G:IsBot()and GetUnitToLocationDistance(G,E)<2000 then return BOT_MODE_DESIRE_NONE end end end;if D.location==RUNE_BOUNTY_1 or D.location==RUNE_BOUNTY_2 then if D.status==RUNE_STATUS_AVAILABLE and(a.IsTeamMustSaveRune(D.location)or not b.IsInLaningPhase()or GetUnitToLocationDistance(d,E)<=500)then if a.IsEnemyPickRune(D.location)then return BOT_MODE_DESIRE_NONE end;if g or k>=4 and not a.IsThereAllyWithBottle(E,1600)then return a.GetScaledDesire(BOT_MODE_DESIRE_VERYHIGH,D.distance,3500)else return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,D.distance,3500)end elseif D.status==RUNE_STATUS_UNKNOWN and D.distance<=C*1.5 and DotaTime()>3*60+50 and(e%4==0 or e%4==3 and f>45)then return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,D.distance,C)elseif D.status==RUNE_STATUS_MISSING and D.distance<=C*1.5 and DotaTime()>3*60+50 and(e%4==3 or f>52)then return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,D.distance,C*2.5)end else if D.status==RUNE_STATUS_AVAILABLE then if a.IsEnemyPickRune(D.location)then return BOT_MODE_DESIRE_NONE end;local H=D.type;if H==RUNE_WATER and(g or i<0.6 or j<0.5)then return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,D.distance,3200)elseif H==RUNE_WATER and not g then return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,D.distance,C)end;local I=n==LANE_MID and b.IsInLaningPhase()if g or not b.IsEarlyGame()and k<=3 then local J=I and BOT_MODE_DESIRE_VERYHIGH or BOT_MODE_DESIRE_HIGH;return a.GetScaledDesire(J,D.distance,C*2.5)else return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,D.distance,C*2.5)end elseif D.status==RUNE_STATUS_UNKNOWN and DotaTime()>113 then if g or not b.IsEarlyGame()and k<=3 then return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,D.distance,C*2.5)else return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,D.distance,C)end elseif D.status==RUNE_STATUS_MISSING and DotaTime()>60 and(e%2==1 and f>53)then return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,D.distance,C)elseif D.status==RUNE_STATUS_UNKNOWN and a.IsTeamMustSaveRune(D.location)and DotaTime()>113 and D.distance<=C*2 then return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,D.distance,C*2)end end end end;return BOT_MODE_DESIRE_NONE end;local K=nil;function OnStart()local L=d:FindItemSlot('item_bottle')if d:GetItemSlotType(L)==ITEM_SLOT_TYPE_MAIN then K=d:GetItemInSlot(L)end end;function OnEnd()K=nil end;local M=-math.huge;function Think()if d:IsInvulnerable()and d:DistanceFromFountain()<500 then d:Action_MoveToLocation(d:GetLocation()+RandomVector(500))return end;if b.CanNotUseAction(d)or d:GetCurrentActionType()==BOT_ACTION_TYPE_PICK_UP_RUNE then return end;if DotaTime()<0 then if b.IsModeTurbo()and DotaTime()<-50 then return end;local N=d:GetNearbyHeroes(1200,true,BOT_MODE_NONE)local O=d:GetNearbyHeroes(1200,false,BOT_MODE_NONE)if#N>#O and#N>=2 then local P=GetLaneFrontLocation(GetTeam(),n or d:GetAssignedLane(),-1500)d:Action_MoveToLocation(P)return end;if DotaTime()<-10 then local Q=a.GetGoOutLocation()if GetUnitToLocationDistance(d,Q)>300 then d:Action_MoveToLocation(Q)return else if DotaTime()>=M then d:Action_MoveToLocation(Q+RandomVector(150))M=DotaTime()+RandomFloat(1,3)return end end;return end;if GetTeam()==TEAM_RADIANT then if n==LANE_BOT then d:Action_MoveToLocation(GetRuneSpawnLocation(RUNE_BOUNTY_2)+RandomVector(50))return else d:Action_MoveToLocation(GetRuneSpawnLocation(RUNE_POWERUP_1)+RandomVector(50))return end else if n==LANE_TOP then d:Action_MoveToLocation(GetRuneSpawnLocation(RUNE_BOUNTY_1)+RandomVector(50))return else d:Action_MoveToLocation(GetRuneSpawnLocation(RUNE_POWERUP_2)+RandomVector(50))return end end end;if d.rune and d.rune.normal then local R=math.min(d:GetAttackRange()+150,1200)local S=b.GetEnemiesNearLoc(d:GetLocation(),R)local T=d:GetNearbyCreeps(R,true)local D=d.rune.normal;local E=GetRuneSpawnLocation(D.location)local U=D.location==RUNE_POWERUP_1 or D.location==RUNE_POWERUP_2;if U and DotaTime()>=60 and DotaTime()<7*60 and D.status~=RUNE_STATUS_AVAILABLE and not IsLocationVisible(E)then if GetUnitToLocationDistance(d,E)>50 then d:Action_MoveToLocation(E)return end end;if D.status==RUNE_STATUS_AVAILABLE then if K and b.CanCastAbility(K)and D.distance<1200 then local V=K:GetCurrentCharges()if V>0 and(i~=1 or j~=1)then d:Action_UseAbility(K)return end end;if D.distance>50 then for F,W in pairs(S)do if b.IsValidHero(W)and 1.5*d:GetEstimatedDamageToTarget(false,d,5.0,DAMAGE_TYPE_ALL)>W:GetEstimatedDamageToTarget(true,d,5.0,DAMAGE_TYPE_ALL)and i>0.3 then d:Action_AttackUnit(W,true)return end end;if b.IsValid(T[1])and b.CanBeAttacked(T[1])and b.CanKillTarget(T[1],d:GetAttackDamage(),DAMAGE_TYPE_PHYSICAL)then d:Action_AttackUnit(T[1],true)return end;d.rune.location=E;d:Action_MoveToLocation(E)return else d:Action_PickUpRune(D.location)return end else for F,W in pairs(S)do if b.IsValidHero(W)and 1.6*d:GetEstimatedDamageToTarget(false,d,5.0,DAMAGE_TYPE_ALL)>W:GetEstimatedDamageToTarget(true,d,5.0,DAMAGE_TYPE_ALL)and i>0.3 then d:Action_AttackUnit(W,true)return end end;if b.IsValid(T[1])and b.CanBeAttacked(T[1])and b.CanKillTarget(T[1],d:GetAttackDamage(),DAMAGE_TYPE_PHYSICAL)then d:Action_AttackUnit(T[1],true)return end;d.rune.location=E;d:Action_MoveToLocation(E)return end end end;function a.InitRune()if d.rune==nil then d.rune={normal={time=0,type=nil,location=nil,distance=0,status=RUNE_STATUS_MISSING},location=nil}end end;function a.IsSuitableToPickRune()if a.IsNearRune(d,550)then return true end;local E=GetRuneSpawnLocation(d.rune.normal.location)if b.IsRetreating(d)and m>BOT_MODE_DESIRE_HIGH or#p>=1 and#b.GetHeroesTargetingUnit(p,d)>0 or d:WasRecentlyDamagedByAnyHero(5.0)and b.IsRetreating(d)or GetUnitToUnitDistance(d,GetAncient(GetTeam()))<2500 and DotaTime()>0 or GetUnitToUnitDistance(d,GetAncient(GetOpposingTeam()))<4000 or d:HasModifier('modifier_item_shadow_amulet_fade')then return false end;return true end;function a.IsNearRune(X,Y)Y=Y or 600;for F,D in pairs(h)do local E=GetRuneSpawnLocation(D)if GetUnitToLocationDistance(X,E)<=Y then return true end end;return false end;function a.GetBestRune()e=math.floor(DotaTime()/60)f=DotaTime()%60;local Z=-1;local _=math.huge;for F,D in pairs(h)do local E=GetRuneSpawnLocation(D)if a.IsTheClosestAlly(d,E)and not a.IsPingedByHumanPlayer(E,math.huge)and not r(D)and not a.IsMissing(D)then if D==RUNE_BOUNTY_1 or D==RUNE_BOUNTY_2 or(b.IsCore(d)or not b.IsThereCoreNearby(1200))then local a0=GetUnitToLocationDistance(d,E)if a0<_ then Z=D;_=a0 end end end end;return Z,_ end;function a.IsTheClosestAlly(X,Q)local a1=X;local a2=GetUnitToLocationDistance(X,Q)for u=1,5 do local v=GetTeamMember(u)if b.IsValidHero(v)then local a3=GetUnitToLocationDistance(v,Q)if a3<a2 then a1=v;a2=a3 end end end;return a1==X end;function a.IsThereAllyWithBottle(Q,Y)for u=1,5 do local v=GetTeamMember(u)if b.IsValidHero(v)and v~=d and GetUnitToLocationDistance(v,Q)<=Y and v:FindItemSlot('item_bottle')>=0 then return true end end;return false end;function a.IsTherePosition(a4,a5,Y)local E=GetRuneSpawnLocation(a5)for u=1,5 do local v=GetTeamMember(u)if b.IsValidHero(v)and b.GetPosition(v)==a4 and d~=v then local a6=GetUnitToLocationDistance(d,E)local a7=GetUnitToLocationDistance(v,E)if a6<=Y and a7<=Y then return true end end end;return false end;local a8=30;function a.IsPingedByHumanPlayer(Q,Y)for u=1,5 do local v=GetTeamMember(u)if b.IsValidHero(v)and not v:IsBot()and GetUnitToLocationDistance(v,Q)<=Y then local w=v:GetMostRecentPing()if w then if not w.normal_ping and b.GetDistance(w.location,Q)<=800 and GameTime()-w.time<a8 then return true end end end end;return false end;function a.IsPowerRune(a5)local H=GetRuneType(a5)if H==RUNE_DOUBLEDAMAGE or H==RUNE_HASTE or H==RUNE_ILLUSION or H==RUNE_INVISIBILITY or H==RUNE_REGENERATION or H==RUNE_ARCANE or H==RUNE_SHIELD then return true end;return false end;function a.IsMissing(s)if f<52 and GetRuneStatus(s)==RUNE_STATUS_MISSING then return true end;return false end;function a.IsEnemyPickRune(s)local E=GetRuneSpawnLocation(s)if GetUnitToLocationDistance(d,E)<600 then return false end;for F,a9 in pairs(p)do if b.IsValidHero(a9)and not b.IsSuspiciousIllusion(a9)and(a9:IsFacingLocation(E,30)or GetUnitToLocationDistance(a9,E)<600)and GetUnitToLocationDistance(a9,E)<GetUnitToLocationDistance(d,E)+300 then return true end end;return false end;function a.IsUnitAroundLocation(aa,Y)for F,ab in pairs(GetTeamPlayers(GetOpposingTeam()))do if IsHeroAlive(ab)then local ac=GetHeroLastSeenInfo(ab)if ac~=nil then local ad=ac[1]if ad~=nil and b.GetDistance(aa,ad.location)<=Y and ad.time_since_seen<1.0 then return true end end end end;return false end;function a.GetScaledDesire(ae,af,ag)local ah=0.92;if af>2000 and(b.IsLateGame()or b.GetDistanceFromEnemyFountain(d)<5500)then ah=0.55 elseif af>1200 then ah=0.85 end;local ai=b.GetHP(d)local aj=Clamp(ae*RemapValClamped(af,0,ag,1,0.5),0,ah)if ai<0.6 then aj=RemapValClamped(ai,0,0.8,0,aj)end;return aj end;local ak=nil;function a.GetGoOutLocation()if ak then return ak end;if GetTeam()==TEAM_RADIANT then if k==1 or k==5 then local al={Vector(526.370239,-3893.405762,256.000000),Vector(1999.415894,-4838.790039,256.000000)}ak=al[RandomInt(1,#al)]elseif k==2 or k==3 or k==4 then local al={Vector(-3456.702637,649.725403,256.000000),Vector(-1945.830322,60.404663,128.000000)}ak=al[RandomInt(1,#al)]end elseif GetTeam()==TEAM_DIRE then if k==1 or k==5 then local al={Vector(-1051.021973,3384.059082,256.000000),Vector(-2415.422119,4641.448242,256.000000)}ak=al[RandomInt(1,#al)]elseif k==2 or k==3 or k==4 then local al={Vector(2734.819580,-1155.105225,256.000000),Vector(1142.979614,-337.891663,128.000000)}ak=al[RandomInt(1,#al)]end end;return ak end;function a.CouldBlink(Q)local am=d:FindItemSlot("item_blink")if d:GetItemSlotType(am)==ITEM_SLOT_TYPE_MAIN or(d:GetUnitName()=="npc_dota_hero_antimage"or d:GetUnitName()=="npc_dota_hero_queenofpain")then local an=d:GetItemInSlot(am)if d:GetUnitName()=="npc_dota_hero_antimage"then an=d:GetAbilityByName("antimage_blink")end;if d:GetUnitName()=="npc_dota_hero_queenofpain"then an=d:GetAbilityByName("queenofpain_blink")end;if b.CanCastAbility(an)then local ao=GetUnitToLocationDistance(d,Q)local ap=b.Site.GetXUnitsTowardsLocation(d,Q,1199)if ao<=500 then return false elseif ao<1200 then d:Action_UseAbilityOnLocation(an,Q)return true elseif IsLocationPassable(ap)then d:Action_UseAbilityOnLocation(an,ap)return true end end end;return false end;function a.IsTeamMustSaveRune(s)if GetTeam()==TEAM_DIRE then return s==RUNE_BOUNTY_1 or s==RUNE_POWERUP_2 or DotaTime()>1*60+45 and s==RUNE_POWERUP_1 or DotaTime()>10*60+45 and s==RUNE_BOUNTY_2 else return s==RUNE_BOUNTY_2 or s==RUNE_POWERUP_1 or DotaTime()>1*60+45 and s==RUNE_POWERUP_2 or DotaTime()>10*60+45 and s==RUNE_BOUNTY_1 end end;function a.IsHumanDangerPingedRune(s)local t=GetRuneSpawnLocation(s)for u=1,#GetTeamPlayers(GetTeam())do local v=GetTeamMember(u)if v~=nil and v:IsAlive()and not v:IsBot()then local w=v:GetMostRecentPing()if w~=nil and not w.normal_ping and b.GetDistance(w.location,t)<=400 and GameTime()-w.time<30 then return true end end end;return false end;function a.IsAllyWithBottleCloser(s)local t=GetRuneSpawnLocation(s)local aq=GetUnitToLocationDistance(d,t)for u=1,#GetTeamPlayers(GetTeam())do local v=GetTeamMember(u)if v~=nil and v~=d and b.IsValidHero(v)and v:FindItemSlot('item_bottle')>=0 and GetUnitToLocationDistance(v,t)<aq then return true end end;return false end;function a.ShouldCheckRuneStatus(s)local ar=GetRuneStatus(s)return ar==RUNE_STATUS_AVAILABLE or ar==RUNE_STATUS_UNKNOWN end;function a.GetLaningRuneDesire(z)local as=math.floor(DotaTime()/60)local at=DotaTime()%60;local au=DotaTime()<6*60 and(as%2==1 and at>=55 or as%2==0 and at<=5)if au then local av={RUNE_POWERUP_1,RUNE_POWERUP_2}local aw=nil;local ax=z;for F,D in pairs(av)do local ay=GetRuneStatus(D)if(ay==RUNE_STATUS_AVAILABLE or ay==RUNE_STATUS_UNKNOWN)and not a.IsHumanDangerPingedRune(D)and not a.IsAllyWithBottleCloser(D)then local a0=GetUnitToLocationDistance(d,GetRuneSpawnLocation(D))if a0<ax then aw=D;ax=a0 end end end;if aw~=nil then if d.rune and d.rune.normal then d.rune.normal.location=aw;d.rune.normal.distance=ax;d.rune.normal.status=GetRuneStatus(aw)d.rune.normal.type=GetRuneType(aw)end;return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,ax,3200)end end;if k>=4 then local az=GetTeam()local aA=nil;if az==TEAM_RADIANT and k==4 or az==TEAM_DIRE and k==5 then aA=RUNE_BOUNTY_1 elseif az==TEAM_RADIANT and k==5 or az==TEAM_DIRE and k==4 then aA=RUNE_BOUNTY_2 end;if aA~=nil and a.ShouldCheckRuneStatus(aA)and not a.IsHumanDangerPingedRune(aA)then local a0=GetUnitToLocationDistance(d,GetRuneSpawnLocation(aA))if a0<z then if d.rune and d.rune.normal then d.rune.normal.location=aA;d.rune.normal.distance=a0;d.rune.normal.status=GetRuneStatus(aA)d.rune.normal.type=GetRuneType(aA)end;return a.GetScaledDesire(BOT_MODE_DESIRE_VERYHIGH,a0,3500)end end end;local aB=nil;local aC=z;local aD={RUNE_BOUNTY_1,RUNE_BOUNTY_2,RUNE_POWERUP_1,RUNE_POWERUP_2}for F,D in pairs(aD)do if a.ShouldCheckRuneStatus(D)and not a.IsHumanDangerPingedRune(D)and not a.IsAllyWithBottleCloser(D)then local a0=GetUnitToLocationDistance(d,GetRuneSpawnLocation(D))if a0<aC then aB=D;aC=a0 end end end;if aB~=nil then if d.rune and d.rune.normal then d.rune.normal.location=aB;d.rune.normal.distance=aC;d.rune.normal.status=GetRuneStatus(aB)d.rune.normal.type=GetRuneType(aB)end;return a.GetScaledDesire(BOT_MODE_DESIRE_HIGH,aC,z)end;return 0 end;if SafeCall then local aE=GetDesire;local aF=Think;if aE then GetDesire=SafeCall(aE,0,'RUNE_GetDesire')end;if aF then Think=SafeCall(aF,nil,'RUNE_Think')end end
-- ===========================================================================
-- Local fix (2026-11-26): wisdom runes.
-- This build had no wisdom-rune logic, and Dota does not let scripts replace its
-- built-in wisdom behavior, so bots ignored the wisdom spots. This wraps the rune
-- mode: every 7 minutes, the closest healthy bot on each team walks onto its own
-- team's wisdom spot (a hero standing on it collects it). Otherwise the original
-- rune logic runs unchanged.
-- ===========================================================================
do
	local WR_SPOT = { [TEAM_RADIANT] = Vector(-8088.0, 768.0, 39.0), [TEAM_DIRE] = Vector(8167.4, -1142.1, 37.8) }
	local WR_EVERY, WR_WINDOW, WR_PICKUP = 7 * 60, 100, 250
	local wrBot = GetBot()
	local wrOrigDesire, wrOrigThink = GetDesire, Think
	local wrActive, wrTakenCycle = false, -1

	local function wrCycle()
		local t = DotaTime()
		if t < WR_EVERY then return nil end
		local n = math.floor(t / WR_EVERY)
		if t - n * WR_EVERY > WR_WINDOW then return nil end
		return n
	end

	local function wrSomeoneOnSpot(spot)
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if m ~= nil and m:IsAlive() and GetUnitToLocationDistance(m, spot) < WR_PICKUP then return true end
		end
		for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
			if e ~= nil and e:IsAlive() and GetUnitToLocationDistance(e, spot) < WR_PICKUP then return true end
		end
		return false
	end

	local function wrClosestBot(spot)
		local best, bestD = nil, math.huge
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if m ~= nil and m:IsAlive() and m:IsBot() and m:GetHealth() > 0.4 * m:GetMaxHealth() then
				local d = GetUnitToLocationDistance(m, spot)
				if d < bestD then best, bestD = m, d end
			end
		end
		return best, bestD
	end

	local function wrDesire()
		do return 0 end -- 2026-11-28: walking onto the spot did not collect it; Dota's own wisdom behaviour handles it now
		if wrBot == nil or not wrBot:IsAlive() then return 0 end
		local n = wrCycle()
		if n == nil or n == wrTakenCycle then return 0 end
		local spot = WR_SPOT[GetTeam()]
		if spot == nil then return 0 end
		if wrSomeoneOnSpot(spot) then wrTakenCycle = n; return 0 end
		local who, dist = wrClosestBot(spot)
		if who ~= wrBot or dist > 9500 then return 0 end
		if wrBot:WasRecentlyDamagedByAnyHero(3.0) then return 0 end
		if #wrBot:GetNearbyHeroes(1200, true, BOT_MODE_NONE) > 0 then return 0 end
		return RemapValClamped(dist, 9500, 2000, 0.55, 0.9)
	end

	-- Healing lotus pools (2026-11-28): lotuses grow every 3 minutes from 3:00 and are
	-- picked up by standing in the pool. The closest healthy bot visits its own side's
	-- pool for a few seconds each cycle when no enemy hero is near. Team/hero dial
	-- "lotus" (default 1) scales the urge; 0 turns it off.
	local LP_SPOT = { [TEAM_DIRE] = Vector(-7548.3, 4209.1, 98.0), [TEAM_RADIANT] = Vector(7504.0, -4404.7, 101.0) }
	local LP_EVERY, LP_WINDOW, LP_STAY = 180, 120, 4
	local lpActive, lpDoneCycle, lpArrived = false, -1, nil
	local LT = nil
	do local ok, m = pcall(require, GetScriptDirectory() .. '/FuncLib/local_tweaks'); if ok then LT = m end end

	local function lpDesire()
		if wrBot == nil or not wrBot:IsAlive() then return 0 end
		local scale = (LT and LT.Num) and LT.Num('lotus', 1) or 1
		if scale <= 0 then return 0 end
		local t = DotaTime()
		if t < LP_EVERY then return 0 end
		local n = math.floor(t / LP_EVERY)
		if n == lpDoneCycle or t - n * LP_EVERY > LP_WINDOW then return 0 end
		local spot = LP_SPOT[GetTeam()]
		if spot == nil then return 0 end
		local who, dist = wrClosestBot(spot)
		if who ~= wrBot or dist > 6000 then return 0 end
		if wrBot:WasRecentlyDamagedByAnyHero(3.0) then return 0 end
		if #wrBot:GetNearbyHeroes(1200, true, BOT_MODE_NONE) > 0 then return 0 end
		for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
			if e ~= nil and e:IsAlive() and GetUnitToLocationDistance(e, spot) < 1600 then return 0 end
		end
		if GetUnitToLocationDistance(wrBot, spot) < 250 then
			lpArrived = lpArrived or t
			if t - lpArrived >= LP_STAY then lpDoneCycle, lpArrived = n, nil; return 0 end
		else
			lpArrived = nil
		end
		return math.min(0.9, RemapValClamped(dist, 6000, 1500, 0.45, 0.8) * math.min(scale, 1.5))
	end

	function GetDesire()
		local ok, w = pcall(wrDesire)
		if ok and w > 0 then wrActive, lpActive = true, false; return w end
		wrActive = false
		local okl, l = pcall(lpDesire)
		if okl and l > 0 then lpActive = true; return l end
		lpActive = false
		return wrOrigDesire()
	end

	function Think()
		if wrActive then
			local spot = WR_SPOT[GetTeam()]
			if spot ~= nil then wrBot:Action_MoveDirectly(spot); return end
		end
		if lpActive then
			local spot = LP_SPOT[GetTeam()]
			if spot ~= nil then wrBot:Action_MoveToLocation(spot); return end
		end
		return wrOrigThink()
	end
end

-- Local tweak (2026-11-30): no rune trips while our base is attacked or teammates fight nearby
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local orig=GetDesire;if orig then function GetDesire()local d=orig();local ok,v=pcall(LT.RuneGate,GetBot(),d);if ok and v~=nil then return v end;return d end end end

-- Commitment bonus (2026-12-06): see local_tweaks T.Sticky.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local d=o();local ok,v=pcall(LT.Sticky,GetBot(),BOT_MODE_RUNE,d);if ok and v~=nil then return v end;return d end end end
