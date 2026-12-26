-- FuncLib/solo.lua: THE CARRY FARMS ALONE UNTIL HE IS STRONG (cand_e27, 2026-12-26, UNPLAYED). process/e27-solo-carry.md
-- Who: position 1 of an all-bot team. When: from 10:00 until solo_items (2) items of solo_cost (3500) gold or more, or solo_until (1800 s). Dial solo_carry: 1 = on, 0 = cand_e26.
-- What: no walks to team calls farther than solo_near (2500), no regrouping (from the enemy half he goes to the nearest own tower), his own half counts as fit to farm,
--   no pushing a lane where two mates already stand, and a fight 1,500 to 5,000 away does not cut his farming.
-- Off while two or more enemies were seen near our ancient. Fights in front of him, retreat, defending and back orders are not touched.
-- Only fair knowledge: our own heroes, and enemies the team saw in the last 5 s. Log, at most every 15 s per reason: {"solo":hero,"why":...}; once: {"solo_end":hero,"why":...}.
return function(T, h)
	local num, rolePos, humanTeam, aliveHero, ourAncient, dist2 = h.num, h.rolePos, h.humanTeam, h.aliveHero, h.ourAncient, h.dist2
	local function name(bot) return (string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '')) end
	local function say(bot, why)
		local now, L = DotaTime(), bot.__ltSoloLog or {}
		bot.__ltSoloLog = L
		if now - (L[why] or -1000) < 15 then return end
		L[why] = now
		print('[COACH] {"solo":"' .. name(bot) .. '","why":"' .. why .. '","t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
	end
	local function strong(bot)
		local n = 0
		for slot = 0, 8 do
			local it = bot:GetItemInSlot(slot)
			if it ~= nil and not it:IsNull() and (GetItemCost(it:GetName()) or 0) >= num('solo_cost', 3500) then n = n + 1 end
		end
		return n >= num('solo_items', 2)
	end
	-- living enemies the team saw in the last 5 s within r of a place
	local function seenNear(at, r)
		local n = 0
		for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam())) do
			if IsHeroAlive(pid) then
				local i = GetHeroLastSeenInfo(pid)
				if i ~= nil and i[1] ~= nil and (i[1].time_since_seen or 99) <= 5 and i[1].location ~= nil and dist2(i[1].location, at) < r then n = n + 1 end
			end
		end
		return n
	end
	local function baseAttacked()
		local anc = ourAncient()
		return anc ~= nil and not anc:IsNull() and seenNear(anc:GetLocation(), 4500) >= 2
	end
	-- true while this bot is the carry who farms alone; the answer is kept for one second
	function T.Soloing(bot)
		if bot == nil or bot:IsNull() or num('solo_carry', 1) <= 0 or not bot:IsAlive() or bot.__ltSoloDone then return false end
		local now = DotaTime()
		if now < 600 or rolePos(bot) ~= 1 or humanTeam() then return false end
		if bot.__ltSoloAt ~= nil and now - bot.__ltSoloAt >= 0 and now - bot.__ltSoloAt < 1 then return bot.__ltSolo end
		local late = now >= num('solo_until', 1800)
		if late or strong(bot) then
			bot.__ltSoloDone = true
			print('[COACH] {"solo_end":"' .. name(bot) .. '","why":"' .. (late and 'time' or 'items') .. '","t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
			return false
		end
		bot.__ltSoloAt, bot.__ltSolo = now, not baseAttacked()
		return bot.__ltSolo
	end
	local function theirHalf(bot)
		local a, b = ourAncient(), GetAncient(GetOpposingTeam())
		return a ~= nil and b ~= nil and GetUnitToUnitDistance(bot, b) < GetUnitToUnitDistance(bot, a)
	end
	local TOWERS = { TOWER_TOP_1, TOWER_TOP_2, TOWER_TOP_3, TOWER_MID_1, TOWER_MID_2, TOWER_MID_3, TOWER_BOT_1, TOWER_BOT_2, TOWER_BOT_3 }
	local function nearestTower(bot)
		local best, bd = nil, math.huge
		for _, i in ipairs(TOWERS) do
			local t = GetTower(GetTeam(), i)
			if t ~= nil and not t:IsNull() and t:IsAlive() then
				local d = GetUnitToUnitDistance(bot, t)
				if d < bd and seenNear(t:GetLocation(), 1800) < 2 then best, bd = t:GetLocation(), d end
			end
		end
		return best
	end
	local call = T.CallDesire
	function T.CallDesire(bot)
		local d, c = call(bot)
		if d ~= nil and d > 0 and c ~= nil and c.src ~= 'chat' and c.src ~= 'ping' and c.where ~= nil and T.Soloing(bot)
			and GetUnitToLocationDistance(bot, c.where) > num('solo_near', 2500) then say(bot, 'call') return 0, c end
		return d, c
	end
	local regroup, exposed = T.RegroupDesire, T.ExposedFactor
	function T.RegroupDesire(bot)
		local d, p = regroup(bot)
		if not T.Soloing(bot) then return d, p end
		if theirHalf(bot) and exposed(bot) < 1 and bot:GetHealth() >= 0.4 * bot:GetMaxHealth() and #bot:GetNearbyHeroes(1000, true, BOT_MODE_NONE) == 0 then
			local home = nearestTower(bot) -- one without two enemies at it; the old rule looked at the way to the team, not to here
			if home ~= nil and GetUnitToLocationDistance(bot, home) > 900 then say(bot, 'home') return 0.5, home end
		end
		if d ~= nil and d > 0 then say(bot, 'regroup') end
		return 0
	end
	-- his own half counts as fit to FARM; runes, wards and pushes keep the old answer
	local farming, farm = false, T.FarmBias
	function T.ExposedFactor(bot)
		local f = exposed(bot)
		if farming and f ~= nil and f < 1 and T.Soloing(bot) and not theirHalf(bot) then return 1 end
		return f
	end
	function T.FarmBias(bot, desire)
		farming = true
		local ok, d = pcall(farm, bot, desire)
		farming = false
		if not ok then error(d, 0) end
		return d
	end
	local push = T.PushDials
	function T.PushDials(bot, lane, desire)
		local d = push(bot, lane, desire)
		if d ~= nil and d > 0.1 and T.Soloing(bot) then
			local ok, c = pcall(T.ActiveCall)
			if ok and c ~= nil and c.all then d = d * num('carry_push', 0.55) end -- the old rule drops the carry's cut when everybody is called; he is not
			local front, n = GetLaneFrontLocation(GetTeam(), lane, 0), 0
			for i = 1, 5 do
				local m = GetTeamMember(i)
				if m ~= bot and aliveHero(m) and GetUnitToLocationDistance(m, front) < 1600 then n = n + 1 end
			end
			if n >= 2 then say(bot, 'push') return 0.1 end
		end
		return d
	end
	local fdf = T.FarmDuringFight
	function T.FarmDuringFight(bot, desire)
		local d = fdf(bot, desire)
		if d ~= nil and desire ~= nil and d < desire and T.Soloing(bot) then say(bot, 'far_fight') return desire end
		return d
	end
end
