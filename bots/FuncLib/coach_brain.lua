-- ===========================================================================
-- coach_brain.lua (2026-12-05) - the team coach, running INSIDE the bots.
-- Same rules as the old laptop program (coach_rules.py), but it reads the game
-- directly, so nothing has to be installed or running next to Dota.
-- Every ~5 s it builds a "plan": team dials (push, aggression, ...) plus an
-- optional call (group / push a lane / a line of advice for the humans).
-- It only uses what this team can see: its own heroes fully, the enemy through
-- the scoreboard and whatever is in vision. Never gold/xp/stats changes.
-- ===========================================================================
local function standIn(m)
	local ok, v = pcall(function()
		local LT = require(GetScriptDirectory() .. '/FuncLib/local_tweaks')
		return type(LT) == 'table' and LT.IsStandIn ~= nil and LT.IsStandIn(m) or false
	end)
	return ok and v == true
end

local Brain = {}

-- E21 (2026-12-25): dial item_calm 1 = a new item is a small input, never a reason by itself; 0 = as before.
local function itemCalm()
	local ok, v = pcall(function() return require(GetScriptDirectory() .. '/FuncLib/local_tweaks').Num('item_calm', 1) end)
	return not ok or v ~= 0
end

local function safe(f, ...) local ok, v = pcall(f, ...); if ok then return v end return nil end
local function short(n) return (string.gsub(n or '', 'npc_dota_hero_', '')) end
local function nice(n) return (string.gsub(short(n), '_', ' ')) end

local BIG_ITEMS = { item_black_king_bar = 'BKB', item_blink = 'Blink', item_overwhelming_blink = 'Blink', item_swift_blink = 'Blink',
	item_arcane_blink = 'Blink', item_desolator = 'Desolator', item_bfury = 'Battle Fury', item_manta = 'Manta', item_butterfly = 'Butterfly',
	item_assault = 'Assault Cuirass', item_ultimate_scepter = "Aghanim's", item_sheepstick = 'Hex', item_refresher = 'Refresher',
	item_satanic = 'Satanic', item_skadi = 'Skadi', item_radiance = 'Radiance', item_abyssal_blade = 'Abyssal Blade',
	item_daedalus = 'Daedalus', item_monkey_king_bar = 'MKB', item_heart = 'Heart', item_shivas_guard = "Shiva's",
	item_silver_edge = 'Silver Edge', item_bloodthorn = 'Bloodthorn', item_mjollnir = 'Mjollnir' }

-- state kept between plans (per bot script instance)
local S = { prev_ago = nil, smoke_last = -1000, backout_last = -1000, last_note = -1000, pending = {},
	items = {}, enemy_items = {}, spike_until = -1000, fight_until = -1000, bb_warned = {}, rosh_note = -1000,
	call = nil }

local function itemsOf(u)
	local out = {}
	for slot = 0, 5 do
		local it = safe(u.GetItemInSlot, u, slot)
		if it ~= nil and not it:IsNull() then out[it:GetName()] = true end
	end
	return out
end
local function ultReady(u)
	for i = 0, 23 do
		local ab = safe(u.GetAbilityInSlot, u, i)
		if ab ~= nil and not ab:IsNull() and safe(ab.IsUltimate, ab) then
			if (safe(ab.GetLevel, ab) or 0) <= 0 then return false end
			return (safe(ab.GetCooldownTimeRemaining, ab) or 1) <= 0 and (safe(ab.GetManaCost, ab) or 0) <= (safe(u.GetMana, u) or 0)
		end
	end
	return false
end
local function laneOf(x, y)
	if math.abs(x - y) < 2500 then return 'mid' end
	if y > x then return 'top' end
	return 'bot'
end
local function dist(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

-- what this team can see right now
local function snapshot()
	local t = math.floor(DotaTime())
	local allies, alive, human = {}, {}, false
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() then
			local l = m:GetLocation()
			local a = { u = m, n = m:GetUnitName(), b = m:IsBot() and not standIn(m), a = m:IsAlive(), lv = m:GetLevel(), x = l.x, y = l.y,
				items = itemsOf(m), ult = ultReady(m), bb = safe(m.HasBuyback, m), nw = safe(m.GetNetWorth, m) or 0 }
			table.insert(allies, a)
			if a.a then table.insert(alive, a) end
			if not a.b then human = true end
		end
	end
	local enemies = {}
	local visible = {}
	for _, u in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
		if u ~= nil and not u:IsNull() and not u:IsIllusion() then visible[safe(u.GetPlayerID, u) or -1] = u end
	end
	for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam())) do
		local e = { pid = pid, a = IsHeroAlive(pid), n = safe(GetSelectedHeroName, pid) or '?', lv = safe(GetHeroLevel, pid) }
		local info = GetHeroLastSeenInfo(pid)
		if info ~= nil and info[1] ~= nil then
			e.ago = info[1].time_since_seen or 99
			if info[1].location then e.x, e.y = info[1].location.x, info[1].location.y end
		end
		if visible[pid] ~= nil then S.enemy_items[pid] = itemsOf(visible[pid]) end
		e.items = S.enemy_items[pid] or {}
		table.insert(enemies, e)
	end
	return t, allies, alive, enemies, human
end

local function base()
	-- push 1.0 baseline: test games showed our bots pushing 31% of mid-game time vs 11% for the
	-- plain bots, and farming 17% vs 36% -> more towers but behind on gold/XP. Pushes come from plays.
	return { skill = 'unfair', aggression = 0.3, gank = 1.4, press_advantage = 1.6, push = 1.0,
		defend_outnumbered = 0.4, follow_humans = 1.3 }
end

-- Smoke / grouped gank: 3+ enemies that were in view, close together, vanish at once.
local function smokeCall(t, enemies, alive)
	local prev = S.prev_ago
	local cur = {}
	for _, e in ipairs(enemies) do cur[e.pid] = e.ago or 99 end
	S.prev_ago = cur
	if prev == nil or t < 300 or t - S.smoke_last < 180 then return nil end
	local gone = {}
	for _, e in ipairs(enemies) do
		if e.a and e.ago ~= nil and e.ago >= 2 and e.ago <= 12 and (prev[e.pid] or 99) <= 2 and e.x then table.insert(gone, e) end
	end
	if #gone < 3 then return nil end
	local cx, cy = 0, 0
	for _, e in ipairs(gone) do cx, cy = cx + e.x, cy + e.y end
	cx, cy = cx / #gone, cy / #gone
	local close = 0
	for _, e in ipairs(gone) do if dist(e.x, e.y, cx, cy) < 1800 then close = close + 1 end end
	if close < 3 then return nil end
	-- Walking out of vision happens at the EDGE of what we can see. Smoke makes heroes vanish
	-- INSIDE it: require 2+ of them to have been last seen close to one of our heroes.
	local inside = 0
	for _, e in ipairs(gone) do
		for _, a in ipairs(alive) do if dist(e.x, e.y, a.x, a.y) < 700 then inside = inside + 1; break end end
	end
	if inside < 2 then return nil end
	local anchor = {}
	for _, a in ipairs(alive) do if not a.b then table.insert(anchor, a) end end
	if #anchor == 0 then anchor = alive end
	if #anchor == 0 then return nil end
	local ax, ay = 0, 0
	for _, a in ipairs(anchor) do ax, ay = ax + a.x, ay + a.y end
	S.smoke_last = t
	return { id = 's' .. t, kind = 'group', x = ax / #anchor, y = ay / #anchor, expires = t + 25, src = 'smoke',
		say = close .. ' enemies just vanished together - could be smoke, stick together' }
end

-- The coach's reading of the game, turned into notes for the humans (most important first).
local function advice(t, allies, alive, enemies, edge, human, plan)
	local notes = {}
	for _, a in ipairs(allies) do
		local before = S.items[a.n]
		if before ~= nil and t >= 600 then
			for it in pairs(a.items) do
				if BIG_ITEMS[it] and not before[it] then
					local why = ' - good time to fight'
					if itemCalm() and not (edge >= 1 and #alive >= 3 and a.a) then why = '' end -- E21: advise the fight only when we are ahead in living heroes
					table.insert(notes, { 3, nice(a.n) .. ' just got ' .. BIG_ITEMS[it] .. why })
					S.spike_until = t + 60
				end
			end
		end
		S.items[a.n] = a.items
	end
	if t < S.spike_until and not human then
		if itemCalm() then -- E21: a little on top of what the plan already says, and nothing when we are behind
			if edge >= 0 then plan.push, plan.aggression = (plan.push or 1) + 0.1, (plan.aggression or 0) + 0.05 end
		else plan.push = math.max(plan.push or 1, 1.6); plan.aggression = math.max(plan.aggression or 0, 0.35) end
	end
	local ultsUp, enemiesAlive = 0, 0
	for _, a in ipairs(alive) do if a.ult then ultsUp = ultsUp + 1 end end
	for _, e in ipairs(enemies) do if e.a then enemiesAlive = enemiesAlive + 1 end end
	if t >= 600 and ultsUp >= 3 and enemiesAlive <= #alive then
		if t >= S.fight_until then
			table.insert(notes, { 5, ultsUp .. ' of our ultimates are ready - look for a fight' })
			S.fight_until = t + 120
		end
		if not human then
			plan.aggression = math.max(plan.aggression or 0, 0.4); plan.gank = math.max(plan.gank or 1, 1.4)
		end
	end
	local rk = safe(GetRoshanKillTime) or 0
	local roshUp = rk <= 0 or (DotaTime() - rk) >= 660
	local dead = #enemies - enemiesAlive
	if t >= 900 and roshUp and #alive >= 4 and (dead >= 2 or edge >= 2) and t - S.rosh_note >= 180 then
		S.rosh_note = t
		table.insert(notes, { 2, 'Roshan is up and ' .. dead .. ' of theirs are dead - take Roshan' })
	end
	if t >= 1800 then
		for _, a in ipairs(alive) do
			if a.bb == false and a.nw >= 10000 and t - (S.bb_warned[a.n] or -1000) >= 180 then
				S.bb_warned[a.n] = t
				table.insert(notes, { 4, nice(a.n) .. ' has no buyback - play it safe' })
			end
		end
	end
	for _, e in ipairs(enemies) do
		local before = S['seen_' .. e.pid] or {}
		for it in pairs(e.items) do
			if not before[it] then
				if it == 'item_aegis' then
					table.insert(notes, { 1, 'their ' .. nice(e.n) .. " has Aegis - don't fight until it's used or expires" })
				elseif t >= 600 and (it == 'item_black_king_bar' or string.find(it, 'blink')) then
					table.insert(notes, { 3, 'their ' .. nice(e.n) .. ' now has ' .. (BIG_ITEMS[it] or it) })
				end
			end
		end
		S['seen_' .. e.pid] = e.items
	end
	-- queue (90 s) so nothing important is lost to the spacing; one note every 45 s
	local keep = {}
	for _, n in ipairs(S.pending) do if n[3] > t then table.insert(keep, n) end end
	for _, n in ipairs(notes) do
		local dup = false
		for _, k in ipairs(keep) do if k[2] == n[2] then dup = true end end
		if not dup then table.insert(keep, { n[1], n[2], t + 90 }) end
	end
	S.pending = keep
	if human and #keep > 0 and t - S.last_note >= 45 and plan.call == nil then
		table.sort(keep, function(a, b) return a[1] < b[1] end)
		local n = table.remove(keep, 1)
		S.last_note = t
		plan.call = { id = 'n' .. t, kind = 'note', src = 'coach', expires = t + 5, say = n[2] }
	end
end

-- Build the team plan. Called every few seconds by each bot.
function Brain.Plan() if (__LT_LEAN or 0) >= 1 then return nil end -- LEAN test: no coach plan
	local t, allies, alive, enemies, human = snapshot()
	local plan = base()
	local enemiesAlive = 0
	for _, e in ipairs(enemies) do if e.a then enemiesAlive = enemiesAlive + 1 end end
	local edge = #alive - enemiesAlive
	if t < 60 then edge = 0 end -- before the horn enemy heroes are not spawned yet and read as dead
	if human then
		plan.follow_humans, plan.follow_reach, plan.farm_when_humans_fight, plan.press_advantage = 1.2, 8000, 0.5, 0.4
		plan.call_strength, plan.ping_call_secs = 0.45, 15
	end
	if t < 600 then plan.gank, plan.push, plan.aggression = 1.6, 1.0, 0.35
	elseif t < 1500 then plan.gank, plan.push = 1.3, 1.0
	else plan.gank, plan.push, plan.farm = 1.0, 1.1, 0.9 end
	if human then
		plan.aggression = math.min(plan.aggression, -0.5)
		plan.push = math.min(plan.push, 1.0)
	end
	-- up 2+ heroes: everyone groups on one lane and pushes it
	if edge >= 2 and #alive >= 3 then
		local sx, sy = 0, 0
		for _, a in ipairs(alive) do sx, sy = sx + a.x, sy + a.y end
		local lane = laneOf(sx / #alive, sy / #alive)
		plan.call = { id = 'c' .. lane .. math.floor(t / 60), kind = 'push', lane = lane, expires = t + 60, src = 'coach',
			say = 'we are up ' .. edge .. ' heroes - group ' .. lane .. ' and push together' }
		if not human then plan.push, plan.aggression, plan.focus_lane, plan.focus_strength = 1.7, 0.5, lane, 0.35 end
	elseif edge <= -2 then
		plan.push, plan.aggression, plan.gank, plan.focus_lane = 0.7, math.min(plan.aggression or 0, -0.2), 0.8, nil -- 12-22: was a flat -0.2, which made human-team bots (-0.5) LESS careful when down two
	end
	-- 3+ enemies unseen and we are not ahead: no deep pushes
	local missing = 0
	for _, e in ipairs(enemies) do if e.a and (e.ago or 0) >= 6 then missing = missing + 1 end end
	if t >= 600 and missing >= 3 and (edge < 0 or (edge == 0 and human)) then
		plan.push = math.min(plan.push, 0.5); plan.gank = math.min(plan.gank, 0.8); plan.focus_lane = nil
	end
	-- in their base and they respawned: back out
	local theirAnc = GetAncient(GetOpposingTeam())
	if #alive > 0 and t >= 900 and theirAnc ~= nil then
		local cx, cy = 0, 0
		for _, a in ipairs(alive) do cx, cy = cx + a.x, cy + a.y end
		cx, cy = cx / #alive, cy / #alive
		local al = theirAnc:GetLocation()
		if dist(cx, cy, al.x, al.y) < 4500 and enemiesAlive >= 4 and edge <= 0 then
			plan.push = math.min(plan.push, 0.3); plan.focus_lane = nil
			if t - S.backout_last >= 45 then
				S.backout_last = t
				local hx, hy, hn = 0, 0, 0
				for _, a in ipairs(alive) do if not a.b then hx, hy, hn = hx + a.x, hy + a.y, hn + 1 end end
				if hn == 0 then hx, hy, hn = cx, cy, 1 end
				plan.call = { id = 'b' .. t, kind = 'group', x = hx / hn * 0.6, y = hy / hn * 0.6, expires = t + 20, src = 'smoke',
					say = enemiesAlive .. ' of them are back up - back out of their base' }
			end
		end
	end
	-- all-bot team ahead on levels: press it
	if not human and t >= 900 then
		local mine, theirs, n = 0, 0, 0
		for _, a in ipairs(allies) do mine = mine + a.lv end
		for _, e in ipairs(enemies) do if e.lv then theirs = theirs + e.lv; n = n + 1 end end
		if n > 0 and #allies > 0 and mine / #allies - theirs / n >= 1.0 and edge >= 0 then
			plan.push = math.max(plan.push, 1.25); plan.aggression = math.max(plan.aggression, 0.4)
		end
	end
	-- ===== PLAYBOOK (all-bot teams; a team with humans keeps following the humans) =====
	-- Quarters: Q1 laning 0-10 min, Q2 10-20, Q3 20-35, Q4 35+. Each play makes a call that
	-- the team commits to until it expires or a more urgent play replaces it.
	if not human and t >= 600 and #alive >= 2 then
		local q = (t < 1200) and 2 or ((t < 2100) and 3 or 4)
		local stats = { q = q }
		-- PICK-OFF: a visible enemy far from its friends, with 2+ of us closer to it than its help.
		if plan.call == nil and t - (S.hunt_last or -1000) >= 15 then
			local best, bestScore = nil, 0
			for _, e in ipairs(enemies) do
				if e.a and e.x and (e.ago or 99) <= 1 then
					local help = 99999
					for _, o in ipairs(enemies) do
						if o ~= e and o.a and o.x and (o.ago or 99) <= 6 then help = math.min(help, dist(e.x, e.y, o.x, o.y)) end
					end
					local near = 0
					for _, a in ipairs(alive) do if dist(a.x, a.y, e.x, e.y) < math.min(3500, help) then near = near + 1 end end
					local score = near + (help > 3000 and 1 or 0)
					if near >= 2 and help > 1800 and score > bestScore then best, bestScore = e, score end
				end
			end
			if best ~= nil then
				S.hunt_last = t
				plan.call = { id = 'h' .. t, kind = 'group', x = best.x, y = best.y, expires = t + 12, src = 'coach', play = 'pickoff',
					say = nil }
				plan.aggression = math.max(plan.aggression, 0.6)
			end
		end
		-- TIMING PUSH: two or more of our cores just finished big items -> everyone hits a lane now.
		if plan.call == nil and q >= 2 and t < (S.spike_until or -1000) and edge >= (itemCalm() and 1 or 0) and t - (S.timing_last or -1000) >= 150 then -- E21: the item alone no longer sends the team; one hero up and a new item does
			-- hit the lane whose enemy tower sits closest to our base (the most pushed-out one)
			local lane, bestD = 'mid', 1e9
			local ourAnc = GetAncient(GetTeam())
			if ourAnc ~= nil then
				local ol = ourAnc:GetLocation()
				for _, b in pairs(GetUnitList(UNIT_LIST_ENEMY_BUILDINGS) or {}) do
					if b ~= nil and not b:IsNull() and b:IsAlive() and safe(b.IsTower, b) then
						local l = b:GetLocation(); local d = dist(l.x, l.y, ol.x, ol.y)
						if d < bestD then bestD, lane = d, laneOf(l.x, l.y) end
					end
				end
			end
			S.timing_last = t
			plan.call = { id = 'tp' .. t, kind = 'push', lane = lane, expires = t + 75, src = 'coach', play = 'timing', all = true }
			plan.push, plan.aggression = math.max(plan.push, 1.7), math.max(plan.aggression, 0.5)
		end
		-- Q4: no more solo farming far away - the team moves together and plays for the win.
		if q == 4 then
			plan.stay_with_team = math.max(plan.stay_with_team or 0, 1.2)
			plan.farm = math.min(plan.farm or 1, 0.6)
			if edge >= 1 then plan.push = math.max(plan.push, 1.6) end
		end
		plan.quarter = q
		if plan.call ~= nil and plan.call.play ~= nil and (S.call == nil or S.call.id ~= plan.call.id) then
			print('[COACH] {"play":"' .. plan.call.play .. '","q":' .. q .. ',"edge":' .. edge .. ',"t":' .. t .. ',"team":' .. GetTeam() .. '}')
		end
	end
	advice(t, allies, alive, enemies, edge, human, plan)
	local sc = smokeCall(t, enemies, alive)
	if sc ~= nil then plan.call = sc end
	-- keep a call that is still running unless something more urgent replaces it
	if plan.call == nil and S.call ~= nil and S.call.expires > t then plan.call = S.call end
	if plan.call ~= nil and S.call ~= nil and S.call.expires > t and plan.call.src == 'coach' and plan.call.kind == 'push'
		and S.call.kind == 'push' and S.call.lane == plan.call.lane then plan.call = S.call end
	S.call = plan.call
	-- log every new call that moves bots (2026-12-22): push calls carry only a lane, so print that lane's front as x, y
	local c = plan.call
	if c ~= nil and c.kind ~= 'note' and c.id ~= S.call_logged then
		S.call_logged = c.id
		pcall(function()
			local x, y = c.x, c.y
			if x == nil and c.lane ~= nil then
				local l = GetLaneFrontLocation(GetTeam(), ({ top = LANE_TOP, mid = LANE_MID, bot = LANE_BOT })[c.lane], 0)
				x, y = l.x, l.y
			end
			print('[COACH] {"coach_call":"' .. tostring(c.id) .. '","kind":"' .. tostring(c.kind) .. '","play":"' .. tostring(c.play or c.src) .. '","lane":"' .. tostring(c.lane or '') ..
				'","x":' .. math.floor(x or 0) .. ',"y":' .. math.floor(y or 0) .. ',"edge":' .. edge .. ',"expires":' .. math.floor(c.expires or 0) .. ',"t":' .. t .. ',"team":' .. GetTeam() .. '}')
		end)
	end
	return plan
end

return Brain
