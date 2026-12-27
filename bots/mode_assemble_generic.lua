local a=GetBot()if a==nil or a:IsInvulnerable()or not a:IsHero()or not string.find(a:GetUnitName(),"hero")or a:IsIllusion()then return end;local b=require(GetScriptDirectory()..'/FuncLib/func_utils')local c=require(GetScriptDirectory()..'/FuncLib/systems/localization')local d=require(GetScriptDirectory()..'/FretBots/HeroNames')local function e(f)if f==nil then return''end;local g=f:GetUnitName()local h=c.GetLocale()local i=d[h]or d['en']return i[g]or d['en'][g]or g end;local function j(k,l,m)if a.lastModeChatTime==nil then a.lastModeChatTime={}end;local n=a.lastModeChatTime[k]or-999;if GameTime()-n<(m or 30)then return end;a.lastModeChatTime[k]=GameTime()local o=c.Get(k)if o~=nil and#o>0 then local p=o[RandomInt(1,#o)]if l then p=string.gsub(p,'{target}',e(l))end;a:ActionImmediate_Chat(p,false)end end;local q=8;local r=5;local s=6;local t=0.8;local u=0.4;local v=0.7;local w=0.4;local x=50;local y=2500;local z=500;local A=3000;local B=nil;local C=0;local D=nil;local E=nil;local F=nil;function GetDesire()if ShouldSkipBotThink(GetBot())then return 0 end;if not a:IsAlive()then return BOT_MODE_DESIRE_NONE end;local G,H=b.GetHumanPing()if G~=nil and H~=nil and H.normal_ping and H.time~=0 and GameTime()-H.time<q then local I=GetUnitToLocationDistance(a,H.location)if I>x and I<y then B=H.location;E=H.location;D=FindEnemyAtPing()if D~=nil then C=GameTime()+s;j('say_assemble_attack',D,r)else C=GameTime()+r;b.ModeAnnounce(a,'say_assemble',r)end;if a:GetLevel()<6 then local J=a:GetNearbyTowers(1000,true)if J and#J>=1 then return BOT_MODE_DESIRE_NONE end end;local K=D~=nil and v or t;return K*RemapValClamped(b.GetHP(a),0,0.6,0,1)end end;if B~=nil and GameTime()<C then if D~=nil then if not b.IsValidHero(D)or not b.CanBeAttacked(D)then D=nil;C=math.min(C,GameTime()+2)else local L=E and GetUnitToLocationDistance(D,E)or 0;if L<A then C=math.max(C,GameTime()+3)end end end;if a:WasRecentlyDamagedByAnyHero(2.0)and b.GetHP(a)<0.3 then B=nil;D=nil;return BOT_MODE_DESIRE_NONE end;if F~=nil then return 0.1 end;if a:GetLevel()<6 then local J=a:GetNearbyTowers(1000,true)if J and#J>=1 then return BOT_MODE_DESIRE_NONE end end;local M=D~=nil and w or u;return M*RemapValClamped(b.GetHP(a),0,0.6,0,1)end;B=nil;D=nil;E=nil;if not b.IsInLaningPhase()and DotaTime()>15*60 and a:GetActiveModeDesire()<0.15 and b.GetHP(a)>0.5 and a:DistanceFromFountain()>3000 then local N=nil;local O=99999;local P=0;for Q=1,#GetTeamPlayers(GetTeam())do local R=GetTeamMember(Q)if R~=nil and R:IsAlive()and R~=a and not R:IsIllusion()then local I=GetUnitToLocationDistance(a,R:GetLocation())local S=b.GetAlliesNearLoc(R:GetLocation(),1600)local T=0;for U,V in pairs(S)do if b.IsValidHero(V)and V~=a then T=T+1 end end;local W=R:GetActiveModeDesire()if T>=2 and I<O then N=R;O=I;P=T elseif P<2 and W>0.15 and I<O then N=R;O=I end end end;if N~=nil and O>600 and O<8000 then F=N;B=N:GetLocation()C=GameTime()+8;return 0.1 end end;F=nil;if b.GetHP(a)>0.5 and b.IsLaning(a)and not b.IsRetreating(a)and not a:WasRecentlyDamagedByAnyHero(2.0)and not b.IsGoingOnSomeone(a)and not(b.IsValidHero(b.GetProperTarget(a))and a:GetActiveMode()==BOT_MODE_ATTACK)and not b.IsInTeamFight(a,1200)then local S=a:GetNearbyHeroes(1600,false,BOT_MODE_NONE)or{}for U,X in pairs(S)do if X~=a and b.IsValidHero(X)and b.IsGoingOnSomeone(X)then local Y=b.GetProperTarget(X)if b.IsValidHero(Y)and b.CanBeAttacked(Y)and not b.IsSuspiciousIllusion(Y)and GetUnitToUnitDistance(a,Y)<1200 and b.WeAreStronger(a,1200)then D=Y;B=Y:GetLocation()C=GameTime()+3;a:SetTarget(Y)return RemapValClamped(b.GetHP(a),0.2,0.8,0,w)end end end end;return BOT_MODE_DESIRE_NONE end;function OnEnd()B=nil;C=0;D=nil;E=nil;F=nil end;function FindEnemyAtPing()if B==nil then return nil end;local Z=b.GetEnemiesNearLoc(B,z)for U,_ in pairs(Z)do if b.IsValidHero(_)and b.CanBeAttacked(_)then return _ end end;return nil end;function Think()if b.CanNotUseAction(a)then return end;if B==nil then return end;if D~=nil and b.IsValidHero(D)and b.CanBeAttacked(D)then B=D:GetLocation()local a0=GetUnitToUnitDistance(a,D)if a0<=a:GetAttackRange()+200 then a:Action_AttackUnit(D,true)else a:Action_MoveToLocation(D:GetLocation()+RandomVector(50))end;return end;D=nil;if F~=nil then if not b.IsValidHero(F)or not F:IsAlive()then F=nil;B=nil;return end;B=F:GetLocation()local I=GetUnitToUnitDistance(a,F)if I<=600 then F=nil;B=nil;return end;local a1=a:GetNearbyLaneCreeps(a:GetAttackRange()+200,true)if b.IsValid(a1[1])and b.CanBeAttacked(a1[1])and b.CanKillTarget(a1[1],a:GetAttackDamage(),DAMAGE_TYPE_PHYSICAL)then a:Action_AttackUnit(a1[1],true)return end;a:Action_MoveToLocation(B+RandomVector(50))return end;local I=GetUnitToLocationDistance(a,B)if I<=x then B=nil;return end;if I>4000 and not a:IsChanneling()then local a2=b.IsItemAvailable('item_tpscroll')if b.CanCastAbility(a2)then local a3=nil;local O=99999;for U,a4 in pairs({TOWER_TOP_1,TOWER_TOP_2,TOWER_TOP_3,TOWER_MID_1,TOWER_MID_2,TOWER_MID_3,TOWER_BOT_1,TOWER_BOT_2,TOWER_BOT_3})do local a5=GetTower(GetTeam(),a4)if a5~=nil and a5:IsAlive()then local a6=GetUnitToLocationDistance(a5,B)if a6<O then O=a6;a3=a5 end end end;if a3~=nil and O<3000 and(require(GetScriptDirectory()..'/FuncLib/tp_judge').Gate(a,1,a3:GetLocation(),'assemble'))>0 then log('[TP] %s t=%.0f ASSEMBLE tp to building at (%.0f,%.0f)',a:GetUnitName(),DotaTime(),a3:GetLocation().x,a3:GetLocation().y)a:Action_UseAbilityOnLocation(a2,a3:GetLocation())return end end end;a:Action_MoveToLocation(B+RandomVector(50))end;if SafeCall then local a7=GetDesire;local a8=Think;if a7 then GetDesire=SafeCall(a7,0,'ASSEMBLE_GetDesire')end;if a8 then Think=SafeCall(a8,nil,'ASSEMBLE_Think')end end
-- Local tweak (2026-11-28, team calls 2026-11-29): walk to a team call (human map ping or
-- coach call) first; otherwise follow the human players by walking toward them.
-- See FuncLib/local_tweaks.lua.
do
	local LT = nil
	do local ok, m = pcall(require, GetScriptDirectory() .. '/FuncLib/local_tweaks'); if ok then LT = m end end
	local origD, origT = GetDesire, Think
	local fTarget, offset, lastCall = nil, nil, nil
	local commitTo = nil
	local function hasHuman()
		for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsBot() then return true end end
		return false
	end
	local function announce(bot, c)
		if c == nil or c.id == lastCall then return end
		lastCall = c.id
		if c.src ~= 'ping' and c.src ~= 'chat' and LT ~= nil and LT.IsReporter ~= nil and not LT.IsReporter(bot) then return end -- one voice for coach advice
		if c.src == 'chat' then __LT_SAID = __LT_SAID or {}; if __LT_SAID[c.id] then return end; __LT_SAID[c.id] = true end
		if not hasHuman() then return end
		local text = (c.src == 'ping') and 'on my way' or (c.say or 'group up')
		pcall(function() bot:ActionImmediate_Chat(text, false) end)
	end
	function GetDesire()
		if LT ~= nil then -- back order (2026-12-25): a human typed "b"; it beats every other walk, see local_tweaks BACK ORDER
			local okk, dk = pcall(LT.BackDesire, GetBot())
			if okk and dk ~= nil and dk > 0 then
				commitTo, fTarget = nil, nil
				local oka, c = pcall(LT.ActiveCall)
				if oka and c ~= nil and c.noMove then announce(GetBot(), c) end
				return dk
			end
		end
		if LT ~= nil then -- tower_zone (2026-12-22): walking out of an enemy tower's range beats every other walk
			local okz, dz = pcall(LT.ZoneDesire, GetBot())
			if okz and dz ~= nil and dz > 0 then commitTo, fTarget = nil, nil; return dz end
		end
		local o = origD and origD() or 0
		local bot = GetBot()
		if LT ~= nil then
			local okc, dc, pc = pcall(LT.ChaseDesire, bot)
			if okc and dc ~= nil and dc > o and pc ~= nil then fTarget = pc; return dc end
			-- Commitment (2026-12-05): once a bot starts walking somewhere for the team, it keeps going
			-- for up to 8 s or until it arrives, instead of flipping back to farm/ward at a cutoff line.
			local function commit(d, tgt) commitTo = { d = d, target = tgt, untilT = DotaTime() + 8 }; fTarget = tgt; return d end
			local okb, db, pb = pcall(LT.LaneBuddyDesire, bot)
			if okb and db ~= nil and db > o and pb ~= nil then return commit(db, pb) end
			local ok, d, c = pcall(LT.CallDesire, bot)
			if ok and c ~= nil then announce(bot, c) end
			if ok and d ~= nil and d > o and c ~= nil then return commit(d, c.where) end
			local okr, dr, pr = pcall(LT.RegroupDesire, bot)
			if okr and dr ~= nil and dr > o and pr ~= nil then return commit(dr, pr) end
			local ok2, d2, tgt = pcall(LT.FollowDesire, bot)
			if ok2 and d2 ~= nil and d2 > o then return commit(d2, tgt) end
			if commitTo ~= nil and DotaTime() < commitTo.untilT and bot:IsAlive()
				and bot:GetHealth() > 0.4 * bot:GetMaxHealth() and GetUnitToLocationDistance(bot, commitTo.target) > 700 then
				fTarget = commitTo.target
				return math.max(o, commitTo.d * 0.9)
			end
			commitTo = nil
		end
		fTarget = nil
		return o
	end
	function Think()
		if LT ~= nil then
			local okk, back = pcall(LT.BackThink, GetBot()) -- back order (2026-12-25)
			if okk and back then return end
			local okz, did = pcall(LT.ZoneThink, GetBot())
			if okz and did then return end
		end
		if fTarget ~= nil then
			offset = offset or RandomVector(250)
			GetBot():Action_MoveToLocation(fTarget + offset)
			return
		end
		if origT then return origT() end
	end
end

-- Commitment bonus (2026-12-06): see local_tweaks T.Sticky.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local d=o();local ok,v=pcall(LT.Sticky,GetBot(),BOT_MODE_ASSEMBLE,d);if ok and v~=nil then return v end;return d end end end
-- E29 (2026-12-26): the recorder notes this file's answer (FuncLib/recorder.lua). Must stay the last wrapper of GetDesire. Changes nothing.
do local LT=require(GetScriptDirectory()..'/FuncLib/local_tweaks');local o=GetDesire;if o then function GetDesire()local k,a=pcall(LT.RecOpen);local d=o();if k and a then pcall(LT.RecClose,GetBot(),BOT_MODE_ASSEMBLE,d)end;return d end end end
