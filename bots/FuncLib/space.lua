-- FuncLib/space.lua: ELBOW ROOM (cand_e28, 2026-12-26, UNPLAYED). process/e28-elbow-room.md
-- "When heroes bunch up, it makes them more vulnerable to area-of-effect spells." Two small rules, from 10:00, only with two or more enemies the team saw in the last 5 s nearby:
--   1 WALK SIDE BY SIDE: on a group walk of 700 or more, heroes within 900 of each other head for places 600 apart (pros' nearest mate: 620) across the way, in the order they already stand.
--   2 STEP APART: two or more mates within 450 = one step of up to 450 to where one big spell (radius 425) catches the fewest of us, at most 1.5 s, at most every 4 s; in a fight only ranged heroes who keep their target in reach.
-- Dial elbow_room: 1 = on, 0 = cand_e27; elbow_fight 0 = no steps in a fight. Back orders, tower exits, retreat, farm, lane, runes, wards, shops and Roshan are not touched.
-- Log: {"elbow":hero,"what":"walk" / "step",...}
return function(T, h)
	local num, dist2, aliveHero = h.num, h.dist2, h.aliveHero
	local GROUP = { [BOT_MODE_ASSEMBLE] = true, [BOT_MODE_ROAM] = true, [BOT_MODE_TEAM_ROAM] = true, [BOT_MODE_ATTACK] = true,
		[BOT_MODE_PUSH_TOWER_TOP] = true, [BOT_MODE_PUSH_TOWER_MID] = true, [BOT_MODE_PUSH_TOWER_BOT] = true,
		[BOT_MODE_DEFEND_TOWER_TOP] = true, [BOT_MODE_DEFEND_TOWER_MID] = true, [BOT_MODE_DEFEND_TOWER_BOT] = true }
	local function name(bot) return (string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '')) end
	local function on(bot)
		return num('elbow_room', 1) > 0 and DotaTime() >= 600 and bot:IsHero() and bot:IsAlive() and not bot:IsIllusion() and not T.IsStandIn(bot) and GROUP[bot:GetActiveMode()] == true
	end
	-- places of the living enemies the team saw in the last 5 s within r of a place
	local function seen(at, r)
		local L = {}
		for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam())) do
			if IsHeroAlive(pid) then
				local i = GetHeroLastSeenInfo(pid)
				if i ~= nil and i[1] ~= nil and (i[1].time_since_seen or 99) <= 5 and i[1].location ~= nil and dist2(i[1].location, at) < r then L[#L + 1] = i[1].location end
			end
		end
		return L
	end
	local function mates(bot, r)
		local L = {}
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if m ~= nil and m ~= bot and aliveHero(m) and GetUnitToUnitDistance(m, bot) <= r then L[#L + 1] = m end
		end
		return L
	end
	-- can one walk straight from a to b (every 100 units), staying on the same level?
	local function open(a, b)
		local n = math.max(1, math.ceil(dist2(a, b) / 100))
		for i = 1, n do
			local p = Vector(a.x + (b.x - a.x) * i / n, a.y + (b.y - a.y) * i / n, 0)
			local ok, pass = pcall(IsLocationPassable, p)
			if ok and pass == false then return false end
		end
		local ok, same = pcall(function() return GetHeightLevel(a) == GetHeightLevel(b) end)
		return not ok or same
	end
	local function towerNear(from, to) -- would he come into an enemy tower's range by this?
		for i = 0, 10 do
			local w = GetTower(GetOpposingTeam(), i)
			if w ~= nil and not w:IsNull() and w:IsAlive() then
				local o = w:GetLocation()
				if dist2(to, o) <= 900 and dist2(to, o) < dist2(from, o) then return true end
			end
		end
		return false
	end

	-- 1. the place this hero walks to instead of p
	local function sideBySide(bot, p)
		if bot.__ltRaw or p == nil or not on(bot) or bot:GetActiveMode() == BOT_MODE_ATTACK then return p end -- a chase goes straight
		if bot:IsCastingAbility() or bot:IsUsingAbility() or bot:IsChanneling() then return p end -- so does a steered spell
		local here = bot:GetLocation()
		if dist2(here, p) < 700 then return p end
		local M = mates(bot, 900)
		if #M < 2 or (#seen(here, 2500) < 2 and #seen(p, 2500) < 2) then return p end
		M[#M + 1] = bot
		local cx, cy = 0, 0
		for _, m in ipairs(M) do local l = m:GetLocation(); cx, cy = cx + l.x / #M, cy + l.y / #M end
		local dx, dy = p.x - cx, p.y - cy
		local len = math.sqrt(dx * dx + dy * dy)
		if len < 300 then return p end
		local vx, vy = -dy / len, dx / len
		local function side(m) local l = m:GetLocation(); return (l.x - cx) * vx + (l.y - cy) * vy end
		local mine, rank = side(bot), 1
		for _, m in ipairs(M) do
			if m ~= bot then local s = side(m); if s < mine - 1 or (math.abs(s - mine) <= 1 and m:GetPlayerID() < bot:GetPlayerID()) then rank = rank + 1 end end
		end
		local off = (rank - (#M + 1) / 2) * num('elbow_width', 600)
		for _, k in ipairs({ 1, 0.5 }) do
			local q = Vector(p.x + vx * off * k, p.y + vy * off * k, p.z or 0)
			if open(p, q) and not towerNear(p, q) then
				local now = DotaTime()
				if math.abs(off) > 1 and now - (bot.__ltElbowSaid or -1000) >= 15 then
					bot.__ltElbowSaid = now
					print('[COACH] {"elbow":"' .. name(bot) .. '","what":"walk","of":' .. #M .. ',"side":' .. math.floor(off * k) .. ',"mode":' .. tostring(bot:GetActiveMode()) .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
				end
				return q
			end
		end
		return p
	end
	-- The pack's own walks all go through these two orders. Put on again if somebody replaced them.
	local wrapped = {}
	local function install()
		for _, f in ipairs({ 'Action_MoveToLocation', 'Action_AttackMove' }) do
			local old = CDOTA_Bot_Script[f]
			if old ~= nil and old ~= wrapped[f] then
				wrapped[f] = function(bot, p, ...)
					local ok, q = pcall(sideBySide, bot, p)
					if not ok and not T.__elbowErr then T.__elbowErr = true; print('[COACH] {"lt_error":"elbow_walk","msg":"' .. string.gsub(tostring(q), '"', "'") .. '"}') end
					return old(bot, ok and q or p, ...)
				end
				CDOTA_Bot_Script[f] = wrapped[f]
			end
		end
	end

	-- 2. the step this hero takes now (nil = none)
	local onSomeone -- the pack's own IsGoingOnSomeone, set below
	local going = {} -- [player id] = { point, t }: the last step of each of ours
	local function step(bot, retreat)
		local now, s = DotaTime(), bot.__ltElbow
		local busy = bot.__ltZoneX ~= nil or (retreat or 0) >= 0.85 or not on(bot) or bot:IsStunned() or bot:IsRooted() or bot:IsChanneling() or bot:IsCastingAbility() or bot:IsUsingAbility()
		if s ~= nil then
			if not busy and now >= s.t and now < s.t + 1.5 and GetUnitToLocationDistance(bot, s.point) > 40 then return s end
			return nil
		end
		if busy or (now - (bot.__ltElbowAt or -1000) < 4 and now >= (bot.__ltElbowAt or 0)) then return nil end
		local M = mates(bot, num('elbow_near', 450))
		if #M < 2 then return nil end
		local here = bot:GetLocation()
		local E = seen(here, 1800)
		if #E < 2 then return nil end
		local range, tgt = bot:GetAttackRange(), bot:GetAttackTarget()
		if tgt == nil or tgt:IsNull() or not tgt:IsAlive() then tgt = bot:GetTarget() end
		if tgt ~= nil and (tgt:IsNull() or not tgt:IsAlive()) then tgt = nil end
		local fight = bot:WasRecentlyDamagedByAnyHero(3) or (tgt ~= nil and tgt:IsHero() and GetUnitToUnitDistance(bot, tgt) < range + 600)
		if fight and (range < 350 or num('elbow_fight', 1) <= 0) then return nil end
		local foe = E[1]
		for _, e in ipairs(E) do if dist2(e, here) < dist2(foe, here) then foe = e end end
		-- where the mates are, or are stepping to right now
		local P = {}
		for _, m in ipairs(mates(bot, 900)) do
			local o = going[m:GetPlayerID()]
			P[#P + 1] = (o ~= nil and now >= o.t and now < o.t + 2) and o.point or m:GetLocation()
		end
		local wide = num('elbow_width', 600) + 50
		local function crowd(p) local r = 0; for _, l in ipairs(P) do r = r + (math.max(0, wide - dist2(p, l)) / wide) ^ 2 end; return r end -- very close counts most
		-- the most of us one spell of this radius can catch together with him, if he stood at p (centers tried: him with each mate, and with each two mates)
		local blast = num('elbow_blast', 425)
		local function catch(p)
			local most = 1
			for i = 1, #P do
				for j = i, #P do
					local c = i == j and Vector((p.x + P[i].x) / 2, (p.y + P[i].y) / 2, 0) or Vector((p.x + P[i].x + P[j].x) / 3, (p.y + P[i].y + P[j].y) / 3, 0)
					if dist2(c, p) <= blast then
						local n = 1
						for _, l in ipairs(P) do if dist2(c, l) <= blast then n = n + 1 end end
						if n > most then most = n end
					end
				end
			end
			return most
		end
		local function cost(p) return catch(p) + 0.5 * math.min(1.9, crowd(p)) end -- fewer caught first, more room second
		-- of eight directions and four lengths: the best place that keeps the target and is not closer to the enemy (a ranged hero in a fight may slide along his own range)
		local best, bd, least = nil, 0, cost(here) - 0.15
		local ang, near = math.atan2(foe.y - here.y, foe.x - here.x), dist2(here, foe) - 20
		if fight then near = math.min(near, math.max(range - 100, near - 100)) end -- a ranged hero may slide along his range, at most about 100 closer
		for _, d in ipairs({ 150, 250, 350, 450 }) do
			for i = 0, 7 do
				local p = Vector(here.x + math.cos(ang + i * math.pi / 4) * d, here.y + math.sin(ang + i * math.pi / 4) * d, 0)
				local r = cost(p)
				if r < least - 0.01 and dist2(p, foe) >= near
					and (not fight or tgt == nil or GetUnitToLocationDistance(tgt, p) <= range + 50 or GetUnitToLocationDistance(tgt, p) <= GetUnitToUnitDistance(tgt, bot))
					and open(here, p) and not towerNear(here, p) then best, bd, least = p, d, r end
			end
		end
		if best == nil then return nil end
		bot.__ltElbowAt = now
		bot.__ltElbowLast = { t = now, mode = bot:GetActiveMode() }
		going[bot:GetPlayerID()] = { point = best, t = now, fight = fight, mode = bot:GetActiveMode(), attack = fight and onSomeone ~= nil and onSomeone(bot) or false }
		print('[COACH] {"elbow":"' .. name(bot) .. '","what":"step","mates":' .. #M .. ',"step":' .. bd .. ',"fight":' .. (fight and 1 or 0) .. ',"mode":' .. tostring(bot:GetActiveMode()) .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
		return going[bot:GetPlayerID()]
	end
	local retreatDial = T.RetreatDial
	function T.RetreatDial(bot, desire) -- asked for every hero on every look
		local v = retreatDial(bot, desire)
		install()
		local ok, s = pcall(step, bot, v)
		if ok then bot.__ltElbow = s
		else
			bot.__ltElbow = nil
			if not T.__elbowErr then T.__elbowErr = true; print('[COACH] {"lt_error":"elbow_step","msg":"' .. string.gsub(tostring(s), '"', "'") .. '"}') end
		end
		return v
	end
	-- mode_assemble_generic asks BackDesire, then ZoneDesire, then ZoneThink: the step rides on those, behind back orders and tower exits.
	local zoneDesire, zoneThink, backThink = T.ZoneDesire, T.ZoneThink, T.BackThink
	function T.ZoneDesire(bot)
		local d = zoneDesire(bot)
		if (d or 0) <= 0 and bot.__ltElbow ~= nil and bot:IsAlive() then T.MarkBy(bot, BOT_MODE_ASSEMBLE, 'Elbow'); return num('elbow_wish', 3) end
		return d
	end
	local function raw(bot, f) -- these walks go exactly where they say
		bot.__ltRaw = true
		local ok, r = pcall(f, bot)
		bot.__ltRaw = nil
		if not ok then error(r, 0) end
		return r
	end
	function T.ZoneThink(bot)
		return raw(bot, function()
			if zoneThink(bot) then return true end
			local s = bot.__ltElbow
			if s == nil then return false end
			if bot:IsCastingAbility() or bot:IsUsingAbility() or bot:IsChanneling() then return true end -- let a spell or a TP finish
			bot:Action_MoveToLocation(s.point)
			return true
		end)
	end
	function T.BackThink(bot) return raw(bot, backThink) end
	-- a step is not giving up the plan: the job he stepped out of keeps its wish (T.Sticky cuts a job just left to 60%)
	local sticky = T.Sticky
	function T.Sticky(bot, mode, d)
		local v = sticky(bot, mode, d)
		local s = bot ~= nil and v ~= nil and d ~= nil and d > 0 and mode ~= BOT_MODE_ASSEMBLE and bot.__ltElbowLast or nil
		if s == nil or s.mode ~= mode or v <= 0 then return v end -- 0 = a back order or the alone rule holds him: that stays
		local ago = DotaTime() - s.t
		if ago < 0 or ago >= 10 then return v end
		if bot.__ltElbow ~= nil then return math.max(v, math.min(1, d + 0.15)) end
		return math.max(v, d)
	end
	-- and an attacker goes on attacking (a defender or pusher does not become one): the hero files ask this before they use an attack spell
	local okJ, J = pcall(require, GetScriptDirectory() .. '/FuncLib/func_utils')
	if okJ and type(J) == 'table' and type(J.IsGoingOnSomeone) == 'function' then
		local orig = J.IsGoingOnSomeone
		onSomeone = orig
		J.IsGoingOnSomeone = function(c)
			local r = orig(c)
			if not r and c ~= nil and c.__ltElbow ~= nil and c.__ltElbow.attack then return true end
			return r
		end
	else print('[COACH] {"lt_error":"space","msg":"IsGoingOnSomeone not patched"}') end
end
