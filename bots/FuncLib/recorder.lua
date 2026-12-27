-- FuncLib/recorder.lua: THE DECISION RECORDER (cand_e29, 2026-12-26). process/e29-changes.md; read a log with bench/review/recorder/read.py
-- It writes down WHY: whom the fight check counted, which wishes lost and which of our rules changed them, what a bot farmed. It never answers a question of the game:
-- every hook hands back exactly what the wrapped function gave. It keeps numbers the code has already worked out and makes text only when something is logged.
-- Dial recorder: 1 = on (default), 0 = silent. A fault inside switches off that part for the rest of the game, after one line {"lt_error":"recorder",...}.
-- Fair knowledge only: units in sight, the scoreboard, and the team's own last-seen note (GetHeroLastSeenInfo). Closed modes of the engine: their wish is known only while they win.
-- Lines (all numbers are the code's own):
--   {"fight_who":hero,"call":...} call = engage / disengage / unclear (between the bars; at most every 20 s) / lane (before 10:00, odds under the bar; at most every 20 s)
--       "ours"/"theirs": name strength@distance of everybody counted; "x" = home bonus on ours; "bar" = what made up need; "not" = living enemies seen in the last 15 s but NOT
--       counted, seconds since seen@distance of that place; "dark" = living enemies not seen for longer; "mates_out" = living mates not counted.
--   {"choice":hero,"c":"..."} one entry per change of mode, ";" between them: time from>to seconds_held wish |mode=wish(start rule:value rule:value) ...| why the farm wish is low
--       A change within 2 s of the last one is written shorter: winner, best loser and a cut wish, each with only the rule that moved it most.
--       wish = the engine's number for the winner. "?" = a closed mode of the engine. Listed: the winner, the best losers, and any wish that was high enough to win before a rule cut it ("!").
--   {"recorder":1} once per team, with the engine's numbers of two modes
--   {"farm":hero,"seg":"..."} written when he stops farming (or "more":1); a stay under 2 s without a last hit is left out: kind@x,y d=distance when chosen, seconds, h=seconds hitting, l=last hits, why (the farm script's own word)
return function(T, H)
	local num, dist2, aliveHero, FO = H.num, H.dist2, H.aliveHero, H.FO
	local floor, fmt, max, min = math.floor, string.format, math.max, math.min
	local on = num('recorder', 1) > 0
	local bad = {}
	FO.on = on
	local function short(n) return (string.gsub(n or '?', 'npc_dota_hero_', '')) end
	local function failed(part, e) -- part 'fight' / 'choice' / 'farm': a fault ends that part only, and never reaches the caller
		bad[part] = true
		if part == 'fight' then FO.on = false end
		pcall(print, '[COACH] {"lt_error":"recorder","part":"' .. part .. '","msg":"' .. string.gsub(tostring(e), '"', "'") .. '"}')
	end
	local function guard(part, f, a, b, c, d)
		if bad[part] then return end
		local ok, e = pcall(f, a, b, c, d)
		if not ok then failed(part, e) end
	end

	-- ---------- 1. fights ----------
	local function counted(units, pw, n, at)
		local s = ''
		for i = 1, n do s = s .. (i > 1 and ' ' or '') .. short(units[i]:GetUnitName()) .. fmt(' %.2f@%d', pw[i], floor(dist2(units[i]:GetLocation(), at))) end
		return s
	end
	local function fight(bot, call, now)
		local at, seen, out, dark = bot:GetLocation(), {}, '', 0
		for i = 1, FO.ne do seen[FO.eu[i]:GetPlayerID()] = true end
		for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam()) or {}) do
			if IsHeroAlive(pid) and not seen[pid] then
				local i = GetHeroLastSeenInfo(pid); i = i ~= nil and i[1] or nil
				local ago = i ~= nil and i.time_since_seen or nil
				if ago ~= nil and ago <= 15 and i.location ~= nil then
					out = out .. (out ~= '' and ' ' or '') .. short(GetSelectedHeroName(pid)) .. fmt(' %.1fs@%d', ago, floor(dist2(i.location, at)))
				else dark = dark + 1 end
			end
		end
		local mine, far = {}, ''
		for i = 1, FO.no do mine[FO.ou[i]] = true end
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if aliveHero(m) and not mine[m] then far = far .. (far ~= '' and ' ' or '') .. short(m:GetUnitName()) .. '@' .. floor(dist2(m:GetLocation(), at)) end
		end
		print('[COACH] {"fight_who":"' .. short(bot:GetUnitName()) .. '","call":"' .. call .. '","odds":' .. fmt('%.2f', FO.odds) .. ',"need":' .. fmt('%.2f', FO.need) ..
			',"ours":"' .. counted(FO.ou, FO.op, FO.no, at) .. (FO.x > 1 and '","x":' .. fmt('%.2f', FO.x) .. ',"theirs":"' or '","theirs":"') .. counted(FO.eu, FO.ep, FO.ne, at) .. '"' ..
			((FO.un or 0) > 0 and fmt(',"expected":"%.1f %.2f"', FO.un, FO.up) or '') .. ',"bar":"' .. FO.bar .. '","not":"' .. out .. '","dark":' .. dark .. (far ~= '' and ',"mates_out":"' .. far .. '"' or '') ..
			',"t":' .. fmt('%.1f', now) .. ',"team":' .. GetTeam() .. '}')
	end
	-- After T.FightRetreat has asked T.FightOdds(bot): the call it made, or why it made none. FO is what that very question counted.
	local function afterFight(bot, before)
		if FO.bot ~= bot or not FO.here or FO.ne + (FO.un or 0) == 0 then return end
		local now, f = DotaTime(), T.__fight
		if FO.at ~= now then return end
		if f ~= before and f ~= nil then fight(bot, f.kind, now); return end -- a new call by this bot (a call holds 5 to 6 s, so these are rare)
		if now < 600 then
			if FO.odds < FO.need and now - (bot.__ltRecLane or -1000) >= 20 then bot.__ltRecLane = now; fight(bot, 'lane', now) end
		elseif FO.odds >= FO.need * 0.8 and FO.odds < FO.need * 1.2 and now - (bot.__ltRecOpen or -1000) >= 20 and not (f ~= nil and now < f.untilT and GetUnitToLocationDistance(bot, f.loc) < 2200) then
			bot.__ltRecOpen = now; fight(bot, 'unclear', now)
		end
	end

	-- ---------- 2. wishes ----------
	-- cur = the mode file that is being asked right now: the wish it started with and each rule that changed it.
	local function new() return { n = 0, name = {}, why = {}, v = {} } end
	local cur, asking = new(), false
	local ALIAS = { FightRetreat = 'fight', FightAttack = 'fight', SiegeRetreat = 'siege', RetreatDial = 'retreat_dial', GankDial = 'gank_dial', FarmBias = 'farm_bias', FarmDuringFight = 'far_fight', RuneGate = 'rune_gate',
		WardGate = 'ward_gate', RoshanGate = 'rosh_gate', DefendOutnumbered = 'outnumbered', BackCut = 'back', LaneBias = 'lane_bias', AdvantageBias = 'advantage', PushDials = 'push_dials', FinishTower = 'finish',
		Sticky = 'sticky', RoomCheck = 'room', BackDesire = 'back', ZoneDesire = 'step_out', ChaseDesire = 'chase', LaneBuddyDesire = 'lane_mate', CallDesire = 'call', RegroupDesire = 'regroup', FollowDesire = 'follow',
		WisdomDesire = 'wisdom', ExitBackoff = 'lost_fight', TowerZone = 'tower_zone', Elbow = 'elbow', Alone = 'alone', BackOrder = 'back_order' }
	local function add(name, why, v)
		if cur.n < 12 then local n = cur.n + 1; cur.n, cur.name[n], cur.why[n], cur.v[n] = n, name, why or false, v end
		cur.last = v
		if v > cur.top then cur.top = v end
	end
	local function enter(d)
		cur.mark, cur.reason = nil, nil
		if cur.last == nil then cur.base, cur.last, cur.top = d, d, d
		elseif d ~= cur.last then add('pack', nil, d) end -- changed between two rules, by the mode file itself
	end
	local function leave(name, bot, d)
		if type(d) == 'number' and cur.last ~= nil and d ~= cur.last then
			local why = cur.reason
			if name == 'FightRetreat' then
				local f = T.__fight
				why = f ~= nil and DotaTime() < f.untilT and GetUnitToLocationDistance(bot, f.loc) < 2200 and f.kind or 'odds'
			end
			add(cur.mark or name, why, d)
		end
		cur.mark, cur.reason = nil, nil
	end
	local function source(name, d) -- the walk rules of mode_assemble and the shrine walk: they start a wish instead of changing one
		if cur.base == nil then
			if cur.last == nil then cur.top = 0 end
			add(cur.mark or name, nil, d)
		end
		cur.mark, cur.reason = nil, nil
	end
	local function begin(d)
		if d == cur.last then cur.mark, cur.reason = nil, nil return end -- nearly always: nothing changed, nothing to keep
		if type(d) ~= 'number' then return end
		local ok, e = pcall(enter, d)
		if not ok then asking = false; failed('choice', e) end
	end
	local function finish(name, bot, v)
		if not asking then return end
		if v == cur.last then cur.mark, cur.reason = nil, nil return end
		local ok, e = pcall(leave, name, bot, v)
		if not ok then asking = false; failed('choice', e) end
	end
	local function hook(name, at)
		local f = T[name]
		if f == nil then return end
		if at == 1 then T[name] = function(bot, d, a, b)
				if not asking then return f(bot, d, a, b) end
				begin(d)
				local v = f(bot, d, a, b)
				finish(name, bot, v)
				return v
			end
		else T[name] = function(bot, a, d, b)
				if not asking then return f(bot, a, d, b) end
				begin(d)
				local v = f(bot, a, d, b)
				finish(name, bot, v)
				return v
			end
		end
	end
	for _, n in ipairs({ 'SiegeRetreat', 'FightRetreat', 'RetreatDial', 'FightAttack', 'GankDial', 'FarmDuringFight', 'FarmBias', 'RuneGate', 'WardGate', 'RoshanGate', 'DefendOutnumbered', 'BackCut', 'RoomCheck' }) do hook(n, 1) end
	for _, n in ipairs({ 'LaneBias', 'AdvantageBias', 'PushDials', 'FinishTower', 'Sticky' }) do hook(n, 2) end
	for _, n in ipairs({ 'BackDesire', 'ZoneDesire', 'ChaseDesire', 'LaneBuddyDesire', 'CallDesire', 'RegroupDesire', 'FollowDesire', 'WisdomDesire' }) do
		local f = T[n]
		if f ~= nil then T[n] = function(bot)
			local d, p = f(bot)
			if asking and type(d) == 'number' and d > 0 then guard('choice', source, n, d) end
			return d, p
		end end
	end
	-- the fight question, on top of the hook above
	local fr = T.FightRetreat
	if fr ~= nil then T.FightRetreat = function(bot, d)
		local before = T.__fight
		local v = fr(bot, d)
		if on then guard('fight', afterFight, bot, before) end
		return v
	end end
	local markBy = T.MarkBy
	T.MarkBy = function(bot, mode, name) -- our own older label says it more exactly (ExitBackoff, TowerZone, Elbow, ...)
		if asking then cur.mark = name end
		return markBy(bot, mode, name)
	end
	T.RecWhy = function(w) if asking then cur.reason = w end end
	local exposed = T.ExposedFactor
	if exposed ~= nil then T.ExposedFactor = function(bot)
		local f = exposed(bot)
		if asking and f ~= nil and f < 1 then cur.reason = 'exposed' end
		return f
	end end

	local FARM, named = BOT_MODE_FARM, false
	local function brief(r, id, cut) -- for changes within 2 s: the wish and only the rule that moved it most
		local k, far, p = nil, 0.005, r.base or 0
		for i = 1, r.n do
			local m = r.v[i] > p and r.v[i] - p or p - r.v[i]
			if m > far then k, far = i, m end
			p = r.v[i]
		end
		return id .. '=' .. fmt('%.2f', r.fin) .. (cut or '') .. (k ~= nil and '(' .. (ALIAS[r.name[k]] or r.name[k]) .. (r.why[k] and '/' .. r.why[k] or '') .. ')' or '')
	end
	local function wishText(r, id, now, winner)
		local s = id .. '=' .. fmt('%.2f', r.fin)
		if now - r.t > 1 then s = s .. '~' .. floor(now - r.t) .. 's' end
		if winner ~= nil and r.top > r.fin and r.top >= winner then s = s .. '!' end
		if r.n > 0 then
			s = s .. '(' .. (r.base ~= nil and fmt('%.2f', r.base) or '')
			for i = 1, r.n do s = s .. ((i > 1 or r.base ~= nil) and ' ' or '') .. (ALIAS[r.name[i]] or r.name[i]) .. (r.why[i] and '/' .. r.why[i] or '') .. ':' .. fmt('%.2f', r.v[i]) end
			s = s .. ')'
		end
		return s
	end
	local function flush(bot, r)
		if r.buf == nil then return end
		local s = r.buf
		r.buf = nil
		print('[COACH] {"choice":"' .. short(bot:GetUnitName()) .. '","team":' .. GetTeam() .. ',"c":"' .. s .. '"}')
	end
	local farmEnd
	-- r.m still holds what every mode file answered on the look that led to this change: this runs before the first answer of the next look is kept
	local function changed(bot, r, to, now)
		local from, quick = r.mode, now - (r.since or -1000) < 2
		local ok, des = pcall(bot.GetActiveModeDesire, bot)
		des = (ok and type(des) == 'number') and des or -1
		local W, a, b, c = r.m[to], nil, nil, nil
		for _, id in ipairs(r.ids) do -- the two best losers, and the highest wish that a rule cut from winning
			local x = r.m[id]
			if id ~= to then
				if x.fin > 0.05 and (a == nil or x.fin > r.m[a].fin) then a, b = id, a elseif x.fin > 0.05 and (b == nil or x.fin > r.m[b].fin) then b = id end
				if x.top > x.fin and x.top >= des and (c == nil or x.top > r.m[c].top) then c = id end
			end
		end
		local s = fmt('%.1f ', now) .. (from ~= nil and from or '-') .. '>' .. to .. ' ' .. (r.since ~= nil and fmt('%.1f', now - r.since) or '-') .. ' ' .. fmt('%.2f', des) .. ' |' .. (W == nil and to .. '=?' or quick and brief(W, to) or wishText(W, to, now))
		if quick then
			if a ~= nil and a ~= c then s = s .. ' ' .. brief(r.m[a], a) end
			if c ~= nil then s = s .. ' ' .. brief(r.m[c], c, '!') end
			a, b, c = nil, nil, nil
		end
		if a ~= nil then s = s .. ' ' .. wishText(r.m[a], a, now, des) end
		if b ~= nil then s = s .. ' ' .. wishText(r.m[b], b, now, des) end
		if c ~= nil and c ~= a and c ~= b then s = s .. ' ' .. wishText(r.m[c], c, now, des) end
		if not quick and to ~= FARM and (bot.assignedRole or 5) <= 3 and r.m[FARM] ~= nil and r.m[FARM].fin < 0.3 and bot._farmExitReason ~= nil then s = s .. '|' .. tostring(bot._farmExitReason) end
		if from == FARM then guard('farm', farmEnd, bot, now, W ~= nil and W.n > 0 and (ALIAS[W.name[W.n]] == 'sticky' and W.n > 1 and W.name[W.n - 1] or W.name[W.n]) or nil, to) end
		r.mode, r.since = to, now
		if r.buf == nil then r.buf, r.due = s, now + 10 else r.buf = r.buf .. ';' .. s end
	end
	local function answered(bot, mode, d)
		local r, now = bot.__ltRec, DotaTime()
		if r == nil then
			r = { m = {}, ids = {} }; bot.__ltRec = r
			if not named then -- once per team: which number the engine gives the modes whose numbers are not in the old list
				named = true
				print('[COACH] {"recorder":1,"team":' .. GetTeam() .. ',"assemble_with_humans":"' .. tostring(BOT_MODE_ASSEMBLE_WITH_HUMANS) .. '","outpost":"' .. tostring(BOT_MODE_OUTPOST) .. '"}')
			end
		end
		if now ~= r.at then -- once per bot and moment, at the first mode file asked: is he alive, and did his mode change?
			r.at, r.dead = now, not bot:IsAlive()
			if r.dead then
				if r.mode == FARM then guard('farm', farmEnd, bot, now, 'dead', 0) end
				r.mode, r.since = nil, nil
				flush(bot, r)
			else
				local active = bot:GetActiveMode()
				if active ~= r.mode then changed(bot, r, active, now) end
				if r.buf ~= nil and (now >= r.due or now < r.due - 10) then flush(bot, r) end
			end
		end
		if r.dead or mode == nil then return end
		if type(d) ~= 'number' then d = 0 end
		if cur.last == nil then cur.base, cur.last, cur.top = d, d, d elseif d ~= cur.last then add('pack', nil, d) end
		local old = r.m[mode]
		if old == nil then old = new(); table.insert(r.ids, mode) end
		cur.fin, cur.t = d, now
		r.m[mode], cur = cur, old
	end
	-- the last wrapper of every mode file: RecOpen before the file is asked, RecClose with its answer (both are called through pcall there)
	local asks = 1000
	function T.RecOpen() -- true = the answer is wanted
		asking = false
		asks = asks + 1
		if asks >= 50 then -- the dial is looked at every 50 questions: a few times a second in a game
			asks, on = 0, num('recorder', 1) > 0
			FO.on = on and not bad.fight
		end
		if not on or bad.choice then return false end
		local c = cur
		c.n, c.base, c.last, c.top, c.mark, c.reason = 0, nil, nil, 0, nil, nil
		asking = true
		return true
	end
	function T.RecClose(bot, mode, d)
		if asking then asking = false; guard('choice', answered, bot, mode, d) end
	end

	-- ---------- 3. farming ----------
	local function lastHits(bot) local ok, n = pcall(bot.GetLastHits, bot); return ok and type(n) == 'number' and n or -1 end
	local function segEnd(F, now, lh)
		local g = F.g
		if g == nil then return end
		F.n = F.n + 1
		F.text = F.text .. (F.text ~= '' and '; ' or '') .. g.what .. fmt('@%d,%d d%d %.1fs h%.1f l%d %s', g.x, g.y, g.d, now - g.at, g.hit, lh - g.lh, g.why)
		F.g = nil
	end
	local function farmSay(bot, F, now, lh, extra)
		if F.text ~= '' and (now - F.at >= 2 or lh > F.lh) then
			print('[COACH] {"farm":"' .. short(bot:GetUnitName()) .. '","t":' .. fmt('%.1f', F.at) .. ',"secs":' .. fmt('%.1f', now - F.at) .. ',"lh":' .. (lh - F.lh) .. ',"camps":' .. F.camps ..
				',"seg":"' .. F.text .. '"' .. extra .. ',"team":' .. GetTeam() .. '}')
		end
		F.text, F.n, F.at, F.lh = '', 0, now, lh
	end
	farmEnd = function(bot, now, rule, to)
		local F = bot.__ltRecFarm
		if F == nil then return end
		bot.__ltRecFarm = nil
		local lh = lastHits(bot)
		segEnd(F, now, lh)
		farmSay(bot, F, now, lh, ',"for":' .. to .. (rule ~= nil and ',"by":"' .. (ALIAS[rule] or rule) .. '"' or ''))
	end
	local function farming(bot, camp, camps)
		local now, F = DotaTime(), bot.__ltRecFarm
		local kind = bot._farmCommitKind == 'lane' and 'creeps' or camp ~= nil and 'camp' or 'lane'
		local at = kind == 'camp' and camp.cattr.location or kind == 'lane' and bot.farmLocation or bot:GetLocation()
		local g = F ~= nil and F.g or nil
		if g == nil or g.kind ~= kind or (kind ~= 'creeps' and dist2(at, g.loc) > (kind == 'camp' and 300 or 1500)) then
			local lh = lastHits(bot)
			if F == nil then F = { at = now, lh = lh, text = '', n = 0, camps = 0 }; bot.__ltRecFarm = F end
			segEnd(F, now, lh)
			if F.n >= 6 then farmSay(bot, F, now, lh, ',"more":1') end
			F.g = { kind = kind, what = kind == 'camp' and 'camp/' .. tostring(camp.cattr.type) or kind, loc = at, x = floor(at.x), y = floor(at.y), d = floor(dist2(bot:GetLocation(), at)), at = now, last = now, lh = lh, hit = 0,
				why = tostring(bot._farmExitReason or 'lane_first') }
			F.camps, g = camps or 0, F.g
		end
		if bot:GetAttackTarget() ~= nil then g.hit = g.hit + max(0, min(0.5, now - g.last)) end
		g.last = now
	end
	-- the end of mode_farm_generic's Think: its own camp variable and how many camps the team still has on its list
	function T.RecFarm(bot, camp, camps) if on then guard('farm', farming, bot, camp, camps) end end
end
