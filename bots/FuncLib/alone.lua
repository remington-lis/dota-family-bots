-- FuncLib/alone.lua: DO NOT WALK IN ALONE (cand_e22, 2026-12-25, UNPLAYED). process/e22-changes.md
-- "Better for you to do nothing and just let the towers and buildings fall until you have more teammates up."
-- When: from 10:00 on, two or more mates dead and not back within 5 s, no living mate within 3,000 of the bot, three or more enemy heroes known to
--   stand together (in sight or seen within 10 s, at most 1,500 from one of them), the nearest 1,300 to 3,000 from him. Counted on recordings: whoever walks in
--   then dies three times in five, bots and pros alike; pros do it a fifth as often. With one mate beside him it is an even trade, so then he is free.
-- What: he goes to a safe place near what is attacked and waits. Closer than 2,600 to them: our own walk (assemble mode, wish 3.0, the one thing shown to
--   beat the engine's attack mode), until he is 3,000 away or at his place. From there on farm, runes, spells and a lone enemy are free; only the wishes
--   that lead into them (push, defend, walks to calls or the team, ganks) are 0.
-- Let go at once when: fewer than two mates are down, a mate is beside him, the enemies split up or are out of reach, a human mate is within 3,000 of them (or a
--   bot within 2,000), a human calls him there by chat or ping, our ancient is under 60% with one of them at it, they caught him (under 900), there is
--   nowhere safe to wait, or a human typed "b" and it leads this bot (cand_e19 exempts bots who stand safe: for them the hold still counts).
-- Where: never within 1,100 of a living enemy tower, and the way there does not lead into one. If he stands within 1,000 of one he walks on, he does not wait.
-- E24: a human's chat or ping that reaches him beats the hold: he walks there ("to":"call"), or the hold ends if the way there leads to them.
-- Setting: alone_hold 0 = OFF, the default since E24: in 191 replayed raids on our base it kept 2 of 82 lone walk-ins out (process/e24-changes.md). 1 = on. Teleports are cand_e20's business, not ours. Only what the team saw is used. Runs on cand_e18 and on cand_e19.
-- Logs: [COACH] {"alone":hero,"action":"hold" / "wait" / "free" / "beaten",...}
return function(T, H)
	local num, dist2, aliveHero, ourAncient, TEST = H.num, H.dist2, H.aliveHero, H.ourAncient, H.TEST
	local WISH, FLOOR, GENUINE = 3, 0.25, 0.5
	local BESIDE = 2500 -- once he waits, a mate counts as beside him from here (no flicker at 3,000)
	local START, LOCKED, NEAR, KEEP, CAUGHT, CLEAR = 3000, 1300, 3000, 2600, 900, 2200
	local TOGETHER, FRESH, BACK = 1500, 10, 5
	local TOWER, SHOT = 1100, 1000 -- he never waits nearer than 1,100 to a living enemy tower, and walks on if he is within 1,000 of one (its range is 700 and a bit)
	local FREE = { [BOT_MODE_FARM] = true, [BOT_MODE_RUNE] = true, [BOT_MODE_LANING] = true }
	local mem, down, polled = {}, {}, -1000 -- shared by the team's bots: what we last saw of each enemy; when each mate died and for how long

	local function on(name)
		return num(name, 0) > 0 and not (TEST ~= nil and TEST.ab_team ~= nil and TEST.ab_team ~= GetTeam())
	end
	local function share(u) return u:GetHealth() / math.max(1, u:GetMaxHealth()) end
	local function poll(now)
		if now - polled < 0.25 and now >= polled then return end
		polled = now
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if m ~= nil and not m:IsNull() then
				if m:IsAlive() then down[i] = nil
				elseif down[i] == nil then
					local ok, r = pcall(m.GetRespawnTime, m)
					down[i] = { at = now, secs = (ok and type(r) == 'number' and r > 0) and r or 99 }
				end
			end
		end
		for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
			if aliveHero(e) and not e:IsIllusion() then mem[e:GetPlayerID()] = { loc = e:GetLocation(), t = now } end
		end
		for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam()) or {}) do if not IsHeroAlive(pid) then mem[pid] = nil end end -- dead: when he is back we know nothing of him until he is seen
	end
	local function longDead(now)
		local n = 0
		for _, d in pairs(down) do if d.secs - (now - d.at) > BACK then n = n + 1 end end
		return n
	end
	local function nearest(G, loc)
		local best = math.huge
		for _, r in ipairs(G) do best = math.min(best, dist2(r.loc, loc)) end
		return best
	end
	-- the nearest group of three or more enemies who stand together, and how far its nearest is from loc
	local function group(loc, now)
		local K, G, gd = {}, nil, math.huge
		for _, r in pairs(mem) do if now - r.t <= FRESH then table.insert(K, r) end end
		if #K < 3 then return nil end
		for _, a in ipairs(K) do
			local g = {}
			for _, b in ipairs(K) do if dist2(a.loc, b.loc) <= TOGETHER then table.insert(g, b) end end
			if #g >= 3 then
				local d = nearest(g, loc)
				if d < gd or (d == gd and #g > #G) then G, gd = g, d end
			end
		end
		return G, gd
	end
	-- why this group is no reason to keep a bot at loc away from it, or nil
	local function excused(bot, G, loc, held)
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if aliveHero(m) and m ~= bot then
				local l = m:GetLocation()
				if dist2(l, loc) <= (held and BESIDE or NEAR) then return 'mate beside' end
				if nearest(G, l) <= (T.ActsHuman(m) and 3000 or 2000) then return 'mate there' end
			end
		end
		local anc = ourAncient()
		if anc ~= nil and share(anc) < 0.6 and nearest(G, anc:GetLocation()) <= 1500 then return 'ancient' end
		local ok, c = pcall(T.ActiveCall)
		if ok and c ~= nil and not c.noMove and (c.src == 'chat' or c.src == 'ping') and c.where ~= nil and nearest(G, c.where) <= 3000 then return 'human call' end
		return nil
	end
	-- E24: where a human's chat or ping sends THIS bot (the pack's own rule says whom a call reaches), or nil. A human's call beats the hold.
	local function called(bot)
		local ok, d, c = pcall(T.CallDesire, bot)
		if ok and d ~= nil and d > 0 and c ~= nil and not c.noMove and (c.src == 'chat' or c.src == 'ping') then return c.where end
		return nil
	end
	local function enemyTowers()
		local L = {}
		for _, t in pairs(GetUnitList(UNIT_LIST_ENEMY_BUILDINGS) or {}) do
			if t ~= nil and not t:IsNull() and t:IsAlive() and t:IsTower() then table.insert(L, t:GetLocation()) end
		end
		return L
	end
	local function towerDist(L, p)
		local best = math.huge
		for _, l in ipairs(L) do best = math.min(best, dist2(l, p)) end
		return best
	end
	-- the straight way from a to b does not lead into a tower's range (out of one he already stands in is fine)
	local function pathClear(L, a, b)
		local d = dist2(a, b)
		for i = 1, math.ceil(d / 250) do
			local k = math.min(1, 250 * i / d)
			local q = Vector(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k, 0)
			for _, l in ipairs(L) do local t = dist2(l, q); if t < SHOT and t < dist2(l, a) then return false end end
		end
		return true
	end
	local function home() return GetShopLocation(GetTeam(), SHOP_HOME) end
	-- Where he waits: at home behind the ancient or at the fountain; outside at the nearest tower of ours toward home; else straight away from them.
	local function place(bot, G, call)
		local loc, anc = bot:GetLocation(), ourAncient()
		local al, hm, L = anc:GetLocation(), home(), enemyTowers()
		local function safe(p) -- far enough from them, and the first steps do not lead closer
			if nearest(G, p) < CLEAR or towerDist(L, p) < TOWER or not pathClear(L, loc, p) then return false end
			local d = math.max(1, dist2(p, loc))
			local k = math.min(600, d) / d
			return nearest(G, Vector(loc.x + (p.x - loc.x) * k, loc.y + (p.y - loc.y) * k, 0)) >= nearest(G, loc) - 100
		end
		if call ~= nil then if safe(call) then return call, 'call' end return nil, 'human call' end -- a safe way: he goes there; else the hold ends
		if math.min(nearest(G, al), dist2(loc, al)) <= 4500 then
			local b = Vector(al.x + (hm.x - al.x) * 0.5, al.y + (hm.y - al.y) * 0.5, 0)
			if safe(b) then return b, 'base' end
			if safe(hm) or dist2(loc, hm) <= 1500 then return hm, 'fountain' end
		end
		local best, bestD = nil, math.huge
		for _, t in pairs(GetUnitList(UNIT_LIST_ALLIED_BUILDINGS) or {}) do
			if t ~= nil and not t:IsNull() and t:IsAlive() and t:IsTower() then
				local tl = t:GetLocation()
				local d, k = dist2(tl, loc), 300 / math.max(300, dist2(tl, hm))
				local p = Vector(tl.x + (hm.x - tl.x) * k, tl.y + (hm.y - tl.y) * k, 0)
				if d < bestD and d <= 5000 and dist2(tl, hm) < dist2(loc, hm) and safe(p) then best, bestD = p, d end
			end
		end
		if best ~= nil then return best, 'tower' end
		if safe(hm) then return hm, 'home' end
		local cx, cy = 0, 0
		for _, r in ipairs(G) do cx, cy = cx + r.loc.x / #G, cy + r.loc.y / #G end
		local a0 = math.atan2(loc.y - cy, loc.x - cx)
		local side = math.sin(math.atan2(hm.y - loc.y, hm.x - loc.x) - a0) >= 0 and 1 or -1 -- bend toward home first
		local now0 = nearest(G, loc)
		for _, far in ipairs({ 1500, 900 }) do
			for _, deg in ipairs({ 0, 30, -30, 60, -60, 90, -90 }) do
				local w = a0 + side * math.rad(deg)
				local p = Vector(math.max(-7800, math.min(7800, loc.x + math.cos(w) * far)), math.max(-7800, math.min(7800, loc.y + math.sin(w) * far)), 0)
				if nearest(G, p) >= now0 and towerDist(L, p) >= TOWER and pathClear(L, loc, p) then return p, 'away' end
			end
		end
		return nil -- nowhere to wait: then no hold
	end
	local function say(bot, action, extra)
		local l = bot:GetLocation()
		print('[COACH] {"alone":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","action":"' .. action .. '"' .. extra ..
			',"hp":' .. math.floor(100 * share(bot)) .. ',"x":' .. math.floor(l.x) .. ',"y":' .. math.floor(l.y) .. ',"mode":' .. tostring(bot:GetActiveMode()) ..
			',"t":' .. math.floor(DotaTime()) .. ',"team":' .. GetTeam() .. '}')
	end
	-- Does a typed "b" lead this bot? In cand_e19 a bot who stands plainly safe is exempt from it: then the hold still counts for him.
	local function typed(bot)
		if T.BackHolds ~= nil then return T.BackHolds(bot) end
		return T.BackActive()
	end
	-- This bot's state while he is kept away, else nil. s.go = he is walking to his place now.
	local function kept(bot)
		if bot == nil or bot:IsNull() then return nil end
		local s, now = bot.__ltAlone, DotaTime()
		if s == nil and (bot.__ltAloneAt or -1000) > now - 0.25 and (bot.__ltAloneAt or -1000) <= now then return nil end
		if s ~= nil and s.look > now - 0.25 and s.look <= now then return s end
		bot.__ltAloneAt = now
		if now < 600 or not on('alone_hold') then bot.__ltAlone = nil; return nil end
		poll(now)
		local why, G, d = nil, nil, nil
		if not bot:IsAlive() then why = 'dead'
		elseif T.IsStandIn(bot) or bot:IsIllusion() then why = 'not ours'
		elseif typed(bot) then why = 'typed order'
		elseif longDead(now) < 2 then why = 'mates up'
		else
			local loc = bot:GetLocation()
			G, d = group(loc, now)
			if G == nil then why = 'they split or are gone'
			elseif d > START + (s ~= nil and 1000 or 0) then why = 'out of reach'
			elseif d <= (s ~= nil and CAUGHT or LOCKED) then why = 'they are on him'; bot.__ltAloneNot = now + 4
			elseif s == nil and now < (bot.__ltAloneNot or -1000) then why = 'just let go'
			else why = excused(bot, G, loc, s ~= nil) end
		end
		if why ~= nil then
			if s ~= nil then say(bot, 'free', ',"why":"' .. why .. '","secs":' .. string.format('%.1f', now - s.at) .. ',"enemy":' .. (d ~= nil and d < 99999 and math.floor(d) or -1)) end
			bot.__ltAlone = nil
			return nil
		end
		local loc = bot:GetLocation()
		if s == nil then s = { at = now, go = true, placed = -1000 }; bot.__ltAlone = s end
		s.look, s.G, s.d = now, G, d
		local call = called(bot)
		if s.to == nil or now - s.placed >= 2 or nearest(G, s.to) < CLEAR - 300 or (call ~= nil) ~= (s.kind == 'call') then s.to, s.kind = place(bot, G, call); s.placed = now end
		if s.to == nil then
			if s.said then say(bot, 'free', ',"why":"' .. (s.kind or 'no safe place') .. '","secs":' .. string.format('%.1f', now - s.at) .. ',"enemy":' .. math.floor(d)) end
			bot.__ltAlone = nil; bot.__ltAloneNot = now + 4
			return nil
		end
		local there = dist2(loc, s.to) <= 250
		local shot = towerDist(enemyTowers(), loc) < SHOT -- in reach of an enemy tower he never stands still
		if s.go and not shot and (there or d >= START and s.kind ~= 'call') then s.go = false; say(bot, 'wait', ',"at":"' .. (there and s.kind or 'far enough') .. '","enemy":' .. math.floor(d) .. ',"foes":' .. #G)
		elseif not s.go and not there and (shot or d < KEEP or s.kind == 'call') then s.go = true end
		if not s.said then
			s.said = true
			say(bot, 'hold', ',"foes":' .. #G .. ',"enemy":' .. math.floor(d) .. ',"down":' .. longDead(now) .. ',"to":"' .. s.kind .. '","tx":' .. math.floor(s.to.x) .. ',"ty":' .. math.floor(s.to.y))
		end
		local m = bot:GetActiveMode()
		if not s.go or m == BOT_MODE_ASSEMBLE or m == BOT_MODE_RETREAT then s.beat = nil
		elseif now - s.at > 1 and s.beat ~= m then
			s.beat = m
			local ok, des = pcall(bot.GetActiveModeDesire, bot)
			say(bot, 'beaten', ',"by":' .. tostring(m) .. ',"des":' .. string.format('%.2f', (ok and type(des) == 'number') and des or -1))
		end
		return s
	end
	T.AloneKept = kept -- for tests
	-- E24, for the shrine walk (local_tweaks.lua): he is being walked away from them now, or they are within 3,000 of where he wants to go. Without it the two took turns.
	T.AloneBars = function(bot, spot)
		local s = kept(bot)
		return s ~= nil and (s.go or nearest(s.G, spot) <= START)
	end

	-- Hooks. The mode files already ask these functions; each asks the old one first, and with no hold on gives back its answer unchanged.
	local backDesire = T.BackDesire
	T.BackDesire = function(bot)
		local v = backDesire(bot)
		if v ~= nil and v > 0 then return v end
		local s = kept(bot)
		if s == nil then return v end
		T.MarkBy(bot, BOT_MODE_ASSEMBLE, 'Alone')
		return s.go and WISH or FLOOR
	end
	local backThink = T.BackThink
	T.BackThink = function(bot)
		if backThink(bot) then return true end
		local s = kept(bot)
		if s == nil then return false end
		if bot:IsCastingAbility() or bot:IsUsingAbility() or bot:IsChanneling() then return true end
		bot:Action_MoveToLocation(s.to)
		return true
	end
	local backCut = T.BackCut
	T.BackCut = function(bot, d, ...) -- cand_e19 passes a third word (the secret shop)
		local v = backCut(bot, d, ...)
		if v ~= nil and v > 0 and kept(bot) ~= nil then return 0 end
		return v
	end
	local sticky = T.Sticky
	T.Sticky = function(bot, mode, d)
		local v = sticky(bot, mode, d)
		local s = kept(bot)
		if s == nil then return v end
		if mode == BOT_MODE_ASSEMBLE then return s.go and WISH or FLOOR end
		if mode == BOT_MODE_RETREAT then return (v ~= nil and v >= GENUINE) and v + WISH or v end
		return (not s.go and FREE[mode]) and v or 0
	end
	local fightRetreat = T.FightRetreat
	T.FightRetreat = function(bot, desire) -- "we are winning" never lowers a wish to leave while he is kept away
		local v = fightRetreat(bot, desire)
		if v ~= nil and desire ~= nil and v < desire and kept(bot) ~= nil then return desire end
		return v
	end
	local fightAttack = T.FightAttack
	T.FightAttack = function(bot, desire) -- the nine heroes with a scripted attack mode
		local v, s = fightAttack(bot, desire), kept(bot)
		if s ~= nil and s.go then return 0 end
		return v
	end
end
