-- ===========================================================================
-- local_tweaks.lua  (local changes, 2026-11-26)
-- Small "nudges" layered on top of the bots' own decisions. Nothing here gives
-- a bot an order; each function only raises or lowers how much a bot WANTS to
-- do something, so its own judgment (retreat, fight, farm) still wins when the
-- situation calls for it.
--
--   1. Follow the humans: when 2+ human teammates are grouped up on a lane,
--      healthy bots lean toward joining that lane's push/defense and lean away
--      from wandering off to farm.
--   2. Outnumbered defense: lean away from defending a building when the bot is
--      clearly outnumbered right there (no hovering at a lost tower).
--   3. Glyph: only worth pressing for a tower when 2+ enemy heroes are on it,
--      or one enemy hero is about to finish it.
-- ===========================================================================
local T = {}
-- Local Host lobbies count as LAN; in LAN the laning code ignores roles and uses the lane the
-- game fixed at the horn. Roles (and AutoLane) must decide, so LAN mode is turned off (2026-12-05).
if IsLanMode ~= nil then IsLanMode = function() return false end end

-- Live dials (see coach_link.lua). Every number below that used to be fixed now
-- reads a dial; the default is the old fixed value, so with no listener running
-- the bots behave exactly as before.
local CL = nil
do local ok, m = pcall(require, GetScriptDirectory() .. '/FuncLib/coach_link'); if ok then CL = m end end
-- Skill presets by lobby difficulty. These only change DECISIONS (teamwork,
-- pressing advantages, fight commitment) - never gold, experience or stats.
-- Hard = the tuned defaults below. A live dial always overrides a preset, and the
-- team dial "skill" ("easy"/"medium"/"hard"/"unfair") overrides the lobby setting.
local SKILL_PRESETS = {
	easy   = { follow_humans = 0.5, press_advantage = 0.3, defend_outnumbered = 0.8, farm_when_humans_fight = 0.9, aggression = -0.3 },
	medium = { follow_humans = 0.8, press_advantage = 0.7, defend_outnumbered = 0.6, farm_when_humans_fight = 0.8, aggression = 0 },
	hard   = {},
	unfair = { follow_humans = 1.3, press_advantage = 1.4, defend_outnumbered = 0.4, farm_when_humans_fight = 0.5, aggression = 0.15 },
}
local DIFF_NAME = {}
if DIFFICULTY_PASSIVE then DIFF_NAME[DIFFICULTY_PASSIVE] = 'easy' end
if DIFFICULTY_EASY then DIFF_NAME[DIFFICULTY_EASY] = 'easy' end
if DIFFICULTY_MEDIUM then DIFF_NAME[DIFFICULTY_MEDIUM] = 'medium' end
if DIFFICULTY_HARD then DIFF_NAME[DIFFICULTY_HARD] = 'hard' end
if DIFFICULTY_UNFAIR then DIFF_NAME[DIFFICULTY_UNFAIR] = 'unfair' end

local function liveDial(name)
	if CL == nil then return nil end
	local ok, v = pcall(CL.Dial, name, nil)
	if ok then return v end
	return nil
end

function T.SkillLevel()
	local forced = liveDial('skill')
	if type(forced) == 'string' and SKILL_PRESETS[forced] then return forced end
	local bot = GetBot()
	if bot ~= nil and bot.GetDifficulty then
		local ok, d = pcall(bot.GetDifficulty, bot)
		if ok and DIFF_NAME[d] then return DIFF_NAME[d] end
	end
	return 'hard'
end

local TEST_DIALS = nil -- set below once test_mode is read: practice-game tuning per team
local function dial(name, default)
	if TEST_DIALS ~= nil and TEST_DIALS[name] ~= nil then return TEST_DIALS[name] end
	local v = liveDial(name)
	if v ~= nil then return v end
	local preset = SKILL_PRESETS[T.SkillLevel()]
	if preset ~= nil and preset[name] ~= nil then return preset[name] end
	return default
end
local function num(name, default)
	local v = dial(name, default); if type(v) ~= 'number' then v = default end
	if TEST_DIALS ~= nil and type(v) == 'number' then
		if TEST_DIALS[name .. '_mult'] ~= nil then v = v * TEST_DIALS[name .. '_mult'] end
		if TEST_DIALS[name .. '_add'] ~= nil then v = v + TEST_DIALS[name .. '_add'] end
	end
	return v
end
T.Dial, T.Num = dial, num
local LANE_BY_NAME = { top = LANE_TOP, mid = LANE_MID, bot = LANE_BOT }

-- Human stand-ins: a team dial "stand_in" listing hero names (e.g. ["sven"])
-- makes teammates treat those bots as if they were human players, so the
-- follow-the-humans behavior can be tested in bot-only games.
-- Practice games on Claude's laptop: FuncLib/test_mode.lua (never published; the updater removes it)
-- can name a team slot whose bot plays "human". Shape: return { stand_in_slot = 5 }
local TEST = nil
do local ok, m = pcall(require, GetScriptDirectory() .. '/FuncLib/test_mode'); if ok and type(m) == 'table' then TEST = m end end
-- 12-07: tests and family games share one bots folder, and a family game loaded practice settings (console.9127384803.log:
-- stand-in lines for Terrorblade and Silencer). A game with any real human player never uses test_mode, even if present.
do
	local human = false
	for _, tm in ipairs({ TEAM_RADIANT, TEAM_DIRE }) do
		for _, pid in ipairs(GetTeamPlayers(tm) or {}) do if not IsPlayerBot(pid) then human = true end end
	end
	if human and TEST ~= nil then TEST = nil; print('[COACH] {"test_mode_ignored":"real human in the game"}') end
end
if TEST ~= nil and type(TEST.dials) == 'table' and type(TEST.dials[GetTeam()]) == 'table' then
	TEST_DIALS = TEST.dials[GetTeam()]
	local parts = {}
	for k, v in pairs(TEST_DIALS) do table.insert(parts, k .. '=' .. tostring(v)) end
	print('[COACH] {"test_dials":' .. GetTeam() .. ',"set":"' .. table.concat(parts, ' ') .. '"}')
end
T.TestMode = TEST
local function teamHasRealHuman()
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and not m:IsBot() then return true end end
	return false
end
function T.IsStandIn(u)
	if u == nil or u:IsNull() then return false end
	-- test only: TEST.stand_ins = { {slot=1, lane='safe'|'mid'|'off'|'random', say=nil}, ... } on team
	-- TEST.stand_in_team: several SILENT "humans" that walk to a lane (see StandInAct). Replaces stand_in_slot.
	if TEST ~= nil and type(TEST.stand_ins) == 'table' then
		if u:GetTeam() ~= GetTeam() or not (teamHasRealHuman() or TEST.stand_in_team == u:GetTeam()) then return false end
		for _, e in ipairs(TEST.stand_ins) do if GetTeamMember(e.slot) == u then return true end end
		return false
	end
	if TEST ~= nil and TEST.stand_in_slot ~= nil and u:GetTeam() == GetTeam() and (teamHasRealHuman() or TEST.stand_in_team == u:GetTeam()) then
		if GetTeamMember(TEST.stand_in_slot) == u then return true end
	end
	local list = dial('stand_in', nil)
	if type(list) ~= 'table' then return false end
	local name = string.gsub(u:GetUnitName(), 'npc_dota_hero_', '')
	for _, v in pairs(list) do
		if v == name or v == u:GetUnitName() then return true end
	end
	return false
end
local function actsHuman(u) return u ~= nil and (not u:IsBot() or T.IsStandIn(u)) end
local function humanTeam()
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and actsHuman(m) then return true end end
	return false
end
T.ActsHuman = actsHuman
local function pidActsHuman(pid)
	if pid == nil then return false end
	if not IsPlayerBot(pid) then return true end
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and m:GetPlayerID() == pid then return T.IsStandIn(m) end end
	return false
end
T.PidActsHuman = pidActsHuman

local GROUP_RADIUS = 2200      -- humans within this of their center count as "together"
local LANE_MATCH = 3000        -- group center within this of a lane front = "on that lane"
local JOIN_REACH = 9000        -- bots farther than this don't feel the pull
local cacheTime, cacheTeam, cacheVal = -1, -1, nil

local function dist2(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

local function aliveHero(u)
	return u ~= nil and not u:IsNull() and u:IsAlive()
end

-- Center of the human players on this team, if at least 2 are together.
function T.HumanGroup()
	local now, team = DotaTime(), GetTeam()
	if now == cacheTime and team == cacheTeam then return cacheVal end
	local humans = {}
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) and actsHuman(m) then table.insert(humans, m) end
	end
	local result = nil
	-- default: 2 humans together, or 1 when a team has only one human player
	local minHumans = math.max(1, math.floor(num('follow_min_humans', math.min(2, math.max(1, #humans)))))
	if #humans >= minHumans then
		local best = nil
		for _, a in ipairs(humans) do
			local members, sx, sy = 0, 0, 0
			for _, b in ipairs(humans) do
				if GetUnitToUnitDistance(a, b) <= GROUP_RADIUS then
					local l = b:GetLocation(); members = members + 1; sx = sx + l.x; sy = sy + l.y
				end
			end
			if members >= minHumans and (best == nil or members > best.count) then
				best = { count = members, center = Vector(sx / members, sy / members, 0) }
			end
		end
		if best ~= nil then
			local lane, laneDist = nil, LANE_MATCH
			for _, ln in ipairs({ LANE_TOP, LANE_MID, LANE_BOT }) do
				for _, side in ipairs({ team, GetOpposingTeam() }) do
					local d = dist2(GetLaneFrontLocation(side, ln, 0), best.center)
					if d < laneDist then lane, laneDist = ln, d end
				end
			end
			if lane == nil then
				-- grouped away from any lane (rotating through the jungle): use the nearest lane anyway
				local bestD = math.huge
				for _, ln in ipairs({ LANE_TOP, LANE_MID, LANE_BOT }) do
					for _, side in ipairs({ team, GetOpposingTeam() }) do
						local d = dist2(GetLaneFrontLocation(side, ln, 0), best.center)
						if d < bestD then lane, bestD = ln, d end
					end
				end
			end
			best.lane = lane
			result = best
		end
	end
	cacheTime, cacheTeam, cacheVal = now, team, result
	return result
end

local function healthy(bot)
	return bot:GetHealth() > 0.5 * bot:GetMaxHealth()
end

-- Lane push/defend: lean toward the lane the humans are on.
-- isPush: pushing may start from zero (follow the humans in); defending only
-- gets a boost if the bot already sees something there worth defending.
function T.LaneBias(bot, lane, desire, isPush)
	if desire == nil or bot == nil or not bot:IsAlive() then return desire end
	do
		local ok, b = pcall(T.CallLaneBonus, bot, lane, isPush)
		if ok and b ~= nil and b > 0 then return math.min(math.max(desire, 0.3) + b, 0.85) end
	end
	if DotaTime() < 10 * 60 then return desire end
	if T.IsStandIn(bot) then return desire end
	local g = T.HumanGroup()
	if g == nil or g.lane == nil or not healthy(bot) then return desire end
	local follow = num('follow_humans', 1.0)
	if follow <= 0 then return desire end
	local dist = GetUnitToLocationDistance(bot, g.center)
	if dist > num('follow_reach', JOIN_REACH) then return desire end
	if g.lane == lane then
		-- 2026-11-28: only strengthen a push/defense the bot already wants; never invent one
		-- (forced pushes left bots standing at empty spots and dying in "push" mode)
		local okO, odds, need, enemies = pcall(T.OddsWithMe, bot, g.center)
		if okO and enemies ~= nil and enemies > 0 and odds < need * 0.85 then return desire end -- their push looks lost: don't pile in
		if desire > 0.05 then return math.min(desire + 0.15 * math.min(follow, 1.5), 0.8) end
		return desire
	end
	return desire * (1 - 0.15 * math.min(follow, 2))
end

-- Follow by MOVING (2026-11-28): when 2+ humans (or a stand-in) are together and the bot
-- is far from them, walk toward them. Used by the assemble behavior; once the bot is near
-- the group, its normal fight/push/retreat judgment takes over again.
local function rolePos(bot)
	local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
	if okR and Role and Role.GetPosition then local ok, v = pcall(Role.GetPosition, bot); if ok and type(v) == 'number' then return v end end
	return 3
end

function T.FollowDesire(bot)
	if bot == nil or not bot:IsAlive() or DotaTime() < 8 * 60 or T.IsStandIn(bot) then return 0 end
	if not healthy(bot) then return 0 end
	local follow = num('follow_humans', 1.0)
	if follow <= 0 then return 0 end
	local g = T.HumanGroup()
	if g == nil then return 0 end
	local dist = GetUnitToLocationDistance(bot, g.center)
	local core = rolePos(bot) <= 3
	if dist < 2200 or dist > (core and math.min(6000, num('follow_reach', JOIN_REACH)) or num('follow_reach', JOIN_REACH)) then return 0 end
	-- only when the humans are doing something worth joining: enemies near them, or hitting a building
	local busy = false
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
		if aliveHero(e) and GetUnitToLocationDistance(e, g.center) < 2500 then busy = true; break end
	end
	if not busy then
		for _, t in pairs(GetUnitList(UNIT_LIST_ENEMY_BUILDINGS)) do
			if t ~= nil and not t:IsNull() and t:IsAlive() and GetUnitToLocationDistance(t, g.center) < 1500 then busy = true; break end
		end
	end
	if not busy then return 0 end -- humans farming or walking: cores keep farming, supports keep their own job
	do -- join only if the fight there is winnable with this bot added; otherwise say so
		local ok, odds, need, enemies = pcall(T.OddsWithMe, bot, g.center)
		if ok and enemies ~= nil and enemies > 0 and odds < need * 0.85 then
			if odds < need * 0.6 then T.WarnHumans(bot, 'too many of them there - back off, I am not coming') end
			return 0
		end
	end
	if #bot:GetNearbyHeroes(1200, true, BOT_MODE_NONE) > 0 then return 0 end -- don't walk away from a fight in progress
	return math.min(0.45 * follow, 0.75), g.center
end

-- ===========================================================================
-- TEAM CALLS (2026-11-29): one shared plan the whole team follows.
--   * A human's map ping (normal ping) = "come here": healthy bots walk to it.
--   * A coach call (team dial "call") = e.g. {id="c12", kind="push", lane="mid",
--     expires=<game seconds>, say="push mid now"}: bots group there, and a bot
--     announces it in team chat so the humans can join.
-- Once the bot is at the call spot with teammates around, its push/defend for
-- that lane gets stronger; it never pushes a call alone.
-- ===========================================================================
local function laneNearest(loc)
	local lane, best = LANE_MID, math.huge
	for _, ln in ipairs({ LANE_TOP, LANE_MID, LANE_BOT }) do
		for _, side in ipairs({ GetTeam(), GetOpposingTeam() }) do
			local d = dist2(GetLaneFrontLocation(side, ln, 0), loc)
			if d < best then lane, best = ln, d end
		end
	end
	return lane
end

-- ===================== TEAM CHAT COMMANDS (2026-11-30) =====================
-- A human teammate types in chat; the bots act on it at once (no coach round trip):
--   push top|mid|bot   defend top|mid|bot   come / group   back   care / miss / ss
-- Every chat line is also printed for the coach log ([COACH] {"chat":...}).
local chatCall, cautionUntil, roshUntil = nil, -1000, -1000
local function heroOfPlayer(pid)
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and m:GetPlayerID() == pid then return m end end
	return nil
end
local HERO_ALIAS = { pa = 'phantom_assassin', od = 'obsidian_destroyer', wr = 'windrunner', qop = 'queenofpain',
	am = 'antimage', sf = 'nevermore', wk = 'skeleton_king', zeus = 'zuus', venge = 'vengefulspirit', vs = 'vengefulspirit',
	void = 'faceless_void', jugg = 'juggernaut', mk = 'monkey_king', kotl = 'keeper_of_the_light', clock = 'rattletrap',
	io = 'wisp', bat = 'batrider', magnus = 'magnataur', furion = 'furion', np = 'furion', ns = 'night_stalker',
	brew = 'brewmaster', storm = 'storm_spirit', ember = 'ember_spirit', void_spirit = 'void_spirit', es = 'earthshaker' }
-- Which of our heroes a chat message names ("wd", "witch", "ss", "shaman", "zeus", "mars"), or nil.
-- botsOnly = only bots (the old T.BotNamedIn); otherwise humans too ("mars top" from PA = Mars's lane).
local CHAT_STOP = { top = true, mid = true, bot = true, go = true, we = true, us = true, i = true, im = true, ill = true,
	me = true, my = true, you = true, safe = true, off = true, lane = true, the = true, will = true, get = true, out = true,
	away = true, ['else'] = true, somewhere = true, leave = true, move = true, ['with'] = true, pls = true, please = true,
	to = true, ['in'] = true, at = true, going = true, ok = true, im_ = true, hard = true, offlane = true, safelane = true,
	middle = true, bottom = true, ['and'] = true, ['then'] = true, can = true, take = true, play = true, ['not'] = true }
function T.HeroNamedIn(text, botsOnly, exclude)
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() and m ~= exclude and (m:IsBot() or not botsOnly) then
			local name = string.gsub(m:GetUnitName(), 'npc_dota_hero_', '')
			local initials = ''
			for part in string.gmatch(name, '[^_]+') do initials = initials .. part:sub(1, 1) end
			for word in string.gmatch(text, '%a+') do
				if not CHAT_STOP[word] then
					if HERO_ALIAS[word] == name or (#word >= 2 and #name > #word and initials == word and string.find(name, '_')) then return m end
					if #word >= 3 then
						for part in string.gmatch(name, '[^_]+') do if part:sub(1, #word) == word then return m end end
					end
				end
			end
		end
	end
	return nil
end
function T.BotNamedIn(text) return T.HeroNamedIn(text, true) end
-- One clause of a lane message: its lane (top/mid/bot; "safe"/"off" = our side's lanes) or nil.
local function clauseLane(c)
	local function w(x) return c:match('%f[%a]' .. x .. '%f[%A]') ~= nil end
	if w('top') then return 'top' end
	if w('mid') or w('middle') then return 'mid' end
	if w('bot') or w('bottom') then return 'bot' end
	local radiant = GetTeam() == TEAM_RADIANT
	if w('safe') or w('safelane') then return radiant and 'bot' or 'top' end
	if w('off') or w('offlane') or w('hard') then return radiant and 'top' or 'bot' end
	return nil
end
local LEAVE_WORDS = { 'somewhere else', 'go away', 'get out', 'leave', 'move', 'elsewhere', 'other lane', 'not here' } -- not "go back": that is a retreat call
-- Lane chat before 10:00, clause by clause (lane fix 2026-12-07, g1207c): PA typed "ill bot, mars top" and the
-- whole line counted as PA = top; then "viper go somewhere else" did nothing. Now each clause (split on , ; . and
-- "and"/"then") has its own subject: I/me/ill/im = the speaker, a named teammate = that hero, "we"/"us" = everyone,
-- nothing named = the speaker. Human subject + lane = a lane claim for that human (a pre-horn hint: sight replaces it,
-- AUTO LANES); bot subject + lane = an order; bot subject + "leave/move/go somewhere else" = the bot leaves its lane.
-- Returns true when the message was lane talk that should not also become a team call.
function T.LaneChat(pid, text)
	local speaker = heroOfPlayer(pid)
	local now = DotaTime()
	local handled = false
	local t = ' ' .. text .. ' '
	t = t:gsub(' and ', ','):gsub(' then ', ','):gsub(';', ','):gsub('%.', ',')
	local lastSubject = nil
	for clause in string.gmatch(t, '[^,]+') do
		local c = clause
		local lane = clauseLane(c)
		local asking = c:find('?', 1, true) ~= nil or c:match('%f[%a]who%f[%A]') ~= nil or c:match('%f[%a]whos%f[%A]') ~= nil
		local function w(x) return c:match('%f[%a]' .. x .. '%f[%A]') ~= nil end
		local subject = T.HeroNamedIn(c, false, speaker) -- the speaker naming their own hero = the speaker
		local mine = w('i') or w('im') or w('ill') or w('me') or w('my') or c:find("i'm", 1, true) or c:find("i'll", 1, true)
		local all = w('we') or w('us')
		if subject == nil and not mine and not all then subject = lastSubject end -- "viper go top, then bot" keeps Viper
		local leave = false
		for _, p in ipairs(LEAVE_WORDS) do if c:find(p, 1, true) then leave = true end end
		if subject ~= nil and subject:IsBot() and not actsHuman(subject) then
			if lane ~= nil and now < 600 then
				__LT_BOT_ORDER = __LT_BOT_ORDER or {}
				__LT_BOT_ORDER[subject:GetUnitName()] = lane
				__LT_BOT_LEAVE = __LT_BOT_LEAVE or {}; __LT_BOT_LEAVE[subject:GetUnitName()] = nil
				pcall(function() subject:ActionImmediate_Chat('ok - going ' .. lane, false) end)
				__LT_LANE_FORCE = true
				print('[COACH] {"lane_order":"' .. string.gsub(subject:GetUnitName(), 'npc_dota_hero_', '') .. '","lane":"' .. lane .. '","by":' .. tostring(pid) .. ',"t":' .. math.floor(now) .. ',"listener":' .. GetTeam() .. '}')
				handled = true
			elseif leave and now < 600 then
				__LT_BOT_LEAVE = __LT_BOT_LEAVE or {}
				__LT_BOT_LEAVE[subject:GetUnitName()] = now
				if __LT_BOT_ORDER then __LT_BOT_ORDER[subject:GetUnitName()] = nil end
				__LT_LANE_FORCE = true
				print('[COACH] {"lane_leave_order":"' .. string.gsub(subject:GetUnitName(), 'npc_dota_hero_', '') .. '","by":' .. tostring(pid) .. ',"t":' .. math.floor(now) .. ',"listener":' .. GetTeam() .. '}')
				handled = true
			end
			lastSubject = subject
		elseif lane ~= nil and not asking and now < 150 then
			__LT_LANE_CLAIM = __LT_LANE_CLAIM or {}
			local who = (subject ~= nil and actsHuman(subject)) and subject:GetPlayerID() or pid
			if all and subject == nil then __LT_LANE_CLAIM.all = lane else __LT_LANE_CLAIM[who] = lane end
			print('[COACH] {"lane_claim":"' .. ((all and subject == nil) and 'all' or tostring(who)) .. '","lane":"' .. lane .. '","by":' .. tostring(pid) .. ',"t":' .. math.floor(now) .. ',"listener":' .. GetTeam() .. '}')
			handled = true
			lastSubject = subject
		end
	end
	return handled
end
local function onChat(ev)
	if ev == nil or ev.string == nil then return end
	local pid = ev.player_id
	local text = string.lower(ev.string)
	pcall(function() print('[COACH] {"chat":' .. string.format('%q', ev.string):gsub('\\n', ' ') .. ',"pid":' .. tostring(pid) .. ',"team_only":' .. tostring(ev.team_only == true) .. ',"listener":' .. GetTeam() .. ',"t":' .. math.floor(DotaTime()) .. '}') end)
	if pid == nil or GetTeamForPlayer(pid) ~= GetTeam() or not pidActsHuman(pid) then return end
	local now, gt = DotaTime(), GameTime()
	local function lw(x) return text:match('%f[%a]' .. x .. '%f[%A]') ~= nil end
	local lane = (lw('top') and 'top') or ((lw('mid') or lw('middle')) and 'mid') or ((lw('bot') or lw('bottom')) and 'bot') or nil
	local who = heroOfPlayer(pid)
	local laneTalk = false
	if DotaTime() < 600 then local ok, v = pcall(T.LaneChat, pid, text); laneTalk = ok and v == true end
	-- "with me" / "support me" before 2:30: a bot support joins that human's lane (AUTO LANES).
	-- g1207: PA typed "who is top" then "with me" and stayed alone 1v2 for 10 minutes.
	if DotaTime() < 150 then
		for _, p in ipairs({ 'with me', 'support me', 'sup me', 'need a sup', 'need sup', 'babysit', 'lane with' }) do
			if text:find(p, 1, true) then
				__LT_WITH_ME = __LT_WITH_ME or {}
				__LT_WITH_ME[pid] = true
				print('[COACH] {"with_me":' .. tostring(pid) .. ',"t":' .. math.floor(DotaTime()) .. ',"listener":' .. GetTeam() .. '}')
				return -- not a "come to me" group call this early
			end
		end
	end
	if laneTalk then return end -- lane talk / an order to a bot ("viper go top / go somewhere else") is not a team call
	local function at(kind, say, secs)
		if T.BackLately() and (who == nil or not who:IsAlive() or string.find(text, '%f[%a]base%f[%A]') or string.find(text, '%f[%a]home%f[%A]')) then return end -- E19: after a "b" these call nobody to the typist
		local loc = who ~= nil and who:GetLocation() or nil
		if loc == nil then return end
		chatCall = { kind = kind, x = loc.x, y = loc.y, expires = now + secs, time = gt, id = 'h' .. math.floor(gt * 10), say = say }
	end
	-- Words anywhere in the message count, so normal talk works ("gank mid", "lets go bot",
	-- "we're pushing top", "group up", "smoke", "careful"). %f frontiers = whole words only.
	local function w(word) return text:match('%f[%a]' .. word .. '%f[%A]') ~= nil end
	local function any(list) for _, x in ipairs(list) do if w(x) then return true end end return false end
	local wordCount = select(2, text:gsub('%S+', ''))
	local first = text:match('%a+') or ''
	if T.BackActive() and (first == 'there' or first == 'they' or first == 'their' or first == 'theyre' or any({ 'dont', 'don', 'not', 'no' })) and T.BackWords(text) ~= 'order' then return end -- during a back order "there gank" / "don't push" is a warning, not a call
	-- Back order (2026-12-25): with obey_back 1 only a short order counts ('order'); a longer message with such a word does nothing by itself ('talk').
	local backOn = T.BackSetting()
	local back = backOn and T.BackWords(text) or nil
	if any({ 'push', 'pushing', 'siege', 'hit', 'take' }) and lane ~= nil then
		chatCall = { kind = 'push', lane = lane, expires = now + 60, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - pushing ' .. lane }
	elseif any({ 'def', 'defend', 'defending', 'protect', 'save' }) and lane ~= nil then
		chatCall = { kind = 'defend', lane = lane, expires = now + 45, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - defending ' .. lane }
	elseif back == 'order' then
		cautionUntil = now + 30
		T.BackOrder(pid, wordCount, any({ 'base', 'home', 'fountain', 'def', 'defend' }))
		chatCall = { kind = 'note', expires = now + 1, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - backing off', noMove = true }
	elseif not backOn and (any({ 'back', 'retreat', 'run', 'fall', 'disengage', 'abort' }) or (wordCount == 1 and w('b'))) then
		cautionUntil = now + 30
		at('group', 'ok - backing off', 20)
	elseif any({ 'care', 'careful', 'miss', 'missing', 'ss', 'mia' }) then
		cautionUntil = now + 30
		chatCall = { kind = 'note', expires = now + 1, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - careful', noMove = true }
	elseif back == 'talk' then -- nothing: not an order, and not a call to come either
	elseif text:match('rosh') then
		roshUntil = now + 60
		chatCall = { kind = 'note', expires = now + 1, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - Roshan', noMove = true }
	elseif lane ~= nil and DotaTime() > 150 and (wordCount <= 2 or any({ 'gank', 'go', 'going', 'lets', 'let', 'come', 'group', 'meet', 'rotate', 'tp', 'head', 'heading', 'move', 'all', 'everyone', 'fight' })) then
		-- "gank bot", "going top", or just "mid": the team is heading to that lane
		chatCall = { kind = 'group', lane = lane, expires = now + 40, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - heading ' .. lane }
	elseif any({ 'come', 'group', 'gather', 'help', 'here', 'smoke', 'gank', 'fight', 'regroup', 'follow' }) then
		at('group', 'ok - coming to you', 30)
	end
	if (chatCall ~= nil and chatCall.time == gt and not chatCall.noMove) or roshUntil == now + 60 then T.BackCancel() end -- a newer call ends a back order
	if chatCall ~= nil and chatCall.time == gt then chatCall.pid = pid end -- E5: who called (tower_zone checks where he is)
end
-- The game keeps only ONE chat callback: whoever installs last wins. The bot script installs
-- its own when the game starts, which silently replaced ours at the horn (no chat was ever
-- seen after 0:00). So: wrap the installer, keep every callback, and always install one
-- dispatcher that calls ours plus all the others.
if not __LT_CHAT_INSTALLED and InstallChatCallback ~= nil then
	__LT_CHAT_INSTALLED = true
	local rawInstall = InstallChatCallback
	local others = {}
	local function dispatch(ev)
		pcall(onChat, ev)
		for _, fn in ipairs(others) do pcall(fn, ev) end
	end
	InstallChatCallback = function(fn)
		if type(fn) == 'function' then table.insert(others, fn) end
		return rawInstall(dispatch)
	end
	pcall(rawInstall, dispatch)
	-- The hero-pick script installs its own chat callback just before the horn, which can cut
	-- ours off until the game starts (load order varies game to game). Re-take it periodically.
	local lastReinstall = -1000
	function T.ReinstallChat()
		local now = GameTime()
		if now - lastReinstall < 4 then return end
		lastReinstall = now
		pcall(rawInstall, dispatch)
	end
end
function T.ReinstallChat_safe() if T.ReinstallChat ~= nil then pcall(T.ReinstallChat) end end
-- Pre-horn: if a human has not said their lane yet, one bot asks once.
local laneAsked = false
function T.AskLanes(bot)
	if laneAsked or DotaTime() > -15 or not T.IsReporter(bot) then return end
	local claims = __LT_LANE_CLAIM or {}
	if claims.all ~= nil then laneAsked = true; return end
	for _, pid in ipairs(GetTeamPlayers(GetTeam())) do
		if pidActsHuman(pid) and claims[pid] == nil then
			laneAsked = true
			pcall(function() bot:ActionImmediate_Chat('Which lanes are you taking? Type top / mid / bot (or "we bot"; add "with me" for a support) and we will fill the rest.', false) end)
			return
		end
	end
end
-- Dither watch: a bot switching between modes over and over (walking back and forth) gets
-- logged with the modes it is flipping between, so the cause shows up in the game log.
function T.WatchDither(bot)
	if bot == nil or bot:IsNull() or not bot:IsAlive() then return end
	local m = bot:GetActiveMode()
	local now = DotaTime()
	local h = bot.__ltModeHist
	if h == nil then h = {}; bot.__ltModeHist = h end
	if bot.__ltLastMode ~= m then
		pcall(T.LogModeChange, bot, bot.__ltLastMode, m, now)
		bot.__ltLastMode = m
		table.insert(h, { t = now, m = m })
		while #h > 0 and now - h[1].t > 20 do table.remove(h, 1) end
		if #h >= 8 and now - (bot.__ltDitherLogged or -1000) > 30 then
			bot.__ltDitherLogged = now
			local seq = {}
			for _, e in ipairs(h) do table.insert(seq, tostring(e.m)) end
			local hp = bot:GetHealth() / math.max(1, bot:GetMaxHealth())
			print('[COACH] {"dither":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","modes":"' .. table.concat(seq, ',') .. '","t":' .. math.floor(now) .. ',"hp":' .. string.format('%.2f', hp) .. ',"x":' .. math.floor(bot:GetLocation().x) .. ',"y":' .. math.floor(bot:GetLocation().y) .. ',"des":"' .. (function() local t = {}; for k, v in pairs(bot.__ltDes or {}) do table.insert(t, tostring(k) .. '=' .. string.format('%.2f', v)) end; return table.concat(t, ' ') end)() .. '"}')
		end
	end
end
-- Last hits during laning: a bot leaves creeps to a human it is laning with, unless the bot is
-- a core laning with a human support. (OHA's own rule only covers bot carry + human pos 5.)
function T.DeferLastHit(bot)
	if bot == nil or DotaTime() > 25 * 60 then return false end
	local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
	local myPos = bot.assignedRole
	if myPos == nil and okR and Role.GetPosition then local ok, p = pcall(Role.GetPosition, bot); if ok then myPos = p end end
	-- Farm goes to the cores (pro data: top-3 farmers take 91% of last hits, bots 77%; bot cores had
	-- 78 LH at 20 min vs 194 for pros). A support leaves creeps to a core within 900 (denies still fine).
	if (myPos or 3) >= 4 then
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if m ~= nil and not m:IsNull() and m ~= bot and m:IsAlive() and rolePos(m) <= 3 and GetUnitToUnitDistance(m, bot) < 900 then return true end
		end
	end
	if DotaTime() > 10 * 60 then return false end
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() and m:IsAlive() and actsHuman(m) and m ~= bot and GetUnitToUnitDistance(m, bot) < 1300 then
			if (myPos or 3) >= 4 then return true end
			local humanIsSupport = false
			if okR and Role.IsSupport then local ok, v = pcall(Role.IsSupport, m:GetUnitName()); humanIsSupport = ok and v == true end
			if not humanIsSupport then return true end
		end
	end
	return false
end
-- Live log for the coach (Claude) to read during a game: every 5 s the team's first bot writes
-- each teammate's spot, health and current mode, and the enemies it can see. Logging only.
local lastSnap = -1000
function T.Snapshot(bot)
	if not T.IsReporter(bot) or DotaTime() - lastSnap < 5 then return end
	lastSnap = DotaTime()
	local parts = {}
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() then
			local nm = string.gsub(m:GetUnitName(), 'npc_dota_hero_', '')
			if m:IsAlive() then
				local l = m:GetLocation()
				table.insert(parts, string.format('%s:%d:%d:%d:%s:%s', nm, math.floor(l.x), math.floor(l.y), math.floor(100 * m:GetHealth() / math.max(1, m:GetMaxHealth())), m:IsBot() and tostring(m:GetActiveMode()) or 'H', tostring(m.assignedRole or '')))
			else table.insert(parts, nm .. ':dead') end
		end
	end
	local seen = {}
	for _, e in ipairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
		if e ~= nil and not e:IsNull() and e:IsAlive() and not e:IsIllusion() then
			local l = e:GetLocation()
			table.insert(seen, string.format('%s:%d:%d', (string.gsub(e:GetUnitName(), 'npc_dota_hero_', '')), math.floor(l.x), math.floor(l.y)))
		end
	end
	-- 12-17 coach request: score and towers standing, counts only (both are public information, fog-safe)
	local function kills(team) local k = 0; for _, pid in ipairs(GetTeamPlayers(team) or {}) do local ok, v = pcall(GetHeroKills, pid); if ok and type(v) == 'number' then k = k + v end end; return k end
	local function towers(team) local n = 0; for _, c in ipairs({ TOWER_TOP_1, TOWER_TOP_2, TOWER_TOP_3, TOWER_MID_1, TOWER_MID_2, TOWER_MID_3, TOWER_BOT_1, TOWER_BOT_2, TOWER_BOT_3, TOWER_BASE_1, TOWER_BASE_2 }) do local ok, t = pcall(GetTower, team, c); if ok and t ~= nil and not t:IsNull() and t:IsAlive() then n = n + 1 end end; return n end
	local score = ''
	pcall(function() score = ',"kills":[' .. kills(GetTeam()) .. ',' .. kills(GetOpposingTeam()) .. '],"towers":[' .. towers(GetTeam()) .. ',' .. towers(GetOpposingTeam()) .. ']' end)
	print('[COACH] {"snap":' .. math.floor(DotaTime()) .. ',"team":' .. GetTeam() .. ',"us":"' .. table.concat(parts, ' ') .. '","seen":"' .. table.concat(seen, ' ') .. '","v":"' .. tostring(CL and CL.version or 'none') .. '","read":' .. ((CL and CL.readOk) and 'true' or 'false') .. score .. '}')
end
-- The stand-in "human" (practice games only) acts like one: says its lane before the horn,
-- and pings where it is fighting, so teammates' human-team logic gets exercised.
function T.StandInAct(bot)
	if not T.IsStandIn(bot) then return end
	local now = DotaTime()
	if TEST ~= nil and type(TEST.stand_ins) == 'table' then
		-- silent stand-in (test only): holds a lane role so it walks there like a human who never types
		local e = nil
		for _, x in ipairs(TEST.stand_ins) do if GetTeamMember(x.slot) == bot then e = x end end
		if e == nil then return end
		if bot.__ltSiPos == nil then
			local lane = e.lane or 'random'
			if lane == 'random' then lane = ({ 'safe', 'mid', 'off' })[RandomInt(1, 3)] end
			bot.__ltSiLane = lane
			bot.__ltSiPos = (lane == 'safe') and 1 or ((lane == 'mid') and 2 or 3)
			print('[COACH] {"standin_lane":"' .. lane .. '","hero":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","silent":true}')
		end
		if e.move_at ~= nil and not bot.__ltSiMoved and now > e.move_at then -- test: the "human" changes lane mid-game
			bot.__ltSiMoved = true
			local lane = e.move_to or 'mid'
			bot.__ltSiLane = lane
			bot.__ltSiPos = (lane == 'safe') and 1 or ((lane == 'mid') and 2 or 3)
			print('[COACH] {"standin_move":"' .. lane .. '","hero":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","t":' .. math.floor(now) .. '}')
		end
		if bot.assignedRole ~= bot.__ltSiPos or GetGameState() == GAME_STATE_PRE_GAME then
			if T.SetRoleSticky ~= nil then T.SetRoleSticky(bot, bot.__ltSiPos) else bot.assignedRole = bot.__ltSiPos end
		end
		-- test chat: says = {{t=-59, text="ill bot, {h3} top"}, ...} ({h1}..{h5} = that team slot's hero, short name).
		-- Bot-typed chat never reaches the chat listener (12-07), so the line is ALSO fed straight into it, exactly as a
		-- human's line would arrive. say/say_at (single line) still work.
		local says = e.says or ((e.say ~= nil) and { { t = e.say_at or -30, text = e.say } } or {})
		bot.__ltSiSaid = bot.__ltSiSaid or {}
		for k, ln in ipairs(says) do
			if not bot.__ltSiSaid[k] and now > (ln.t or -30) then
				bot.__ltSiSaid[k] = true
				local txt = ln.text
				for slot = 1, 5 do
					local m = GetTeamMember(slot)
					if m ~= nil and not m:IsNull() then
						local short = string.match(string.gsub(m:GetUnitName(), 'npc_dota_hero_', ''), '^[^_]+')
						txt = string.gsub(txt, '{h' .. slot .. '}', short)
					end
				end
				pcall(function() bot:ActionImmediate_Chat(txt, false) end)
				pcall(onChat, { player_id = bot:GetPlayerID(), string = txt, team_only = true })
			end
		end
		return
	end
	if bot.__ltSaidLane == nil and now > -75 and now < -20 then
		local p = 3
		do local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role'); if okR and Role.GetPosition then local ok, v = pcall(Role.GetPosition, bot); if ok and v then p = v end end end
		local safe = (GetTeam() == TEAM_RADIANT) and 'bot' or 'top'
		local off = (safe == 'bot') and 'top' or 'bot'
		local lane = (p == 2) and 'mid' or ((p == 1 or p == 5) and safe or off)
		bot.__ltSaidLane = lane
		pcall(function() bot:ActionImmediate_Chat("i'm " .. lane, false) end)
		print('[COACH] {"standin_lane":"' .. lane .. '","hero":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '"}')
	end
	if now > 8 * 60 and now - (bot.__ltPingAt or -1000) > 75 and #bot:GetNearbyHeroes(1200, true, BOT_MODE_NONE) > 0 then
		bot.__ltPingAt = now
		local l = bot:GetLocation()
		pcall(function() bot:ActionImmediate_Ping(l.x, l.y, true) end)
		print('[COACH] {"standin_ping":' .. math.floor(now) .. '}')
	end
end
-- Commitment across ALL modes: the mode a bot is already in gets a small bonus, so it only
-- switches when another job is clearly better (game 12: 802 gank<->farm switches without this).
function T.Sticky(bot, mode, d)
	if bot ~= nil and d ~= nil then bot.__ltDes = bot.__ltDes or {}; bot.__ltDes[mode] = d end
	if bot == nil or d == nil or d <= 0 or not bot:IsAlive() then return d end
	local now, active = DotaTime(), bot:GetActiveMode()
	-- remember when the bot last switched OUT of each mode
	if bot.__ltPrevMode ~= active then
		bot.__ltLeft = bot.__ltLeft or {}
		if bot.__ltPrevMode ~= nil then bot.__ltLeft[bot.__ltPrevMode] = now end
		bot.__ltPrevMode = active
	end
	if active ~= mode then
		-- re-entry cool-down: a plan just abandoned needs a strong reason to come back
		local left = bot.__ltLeft and bot.__ltLeft[mode]
		if mode ~= BOT_MODE_RETREAT and left ~= nil and now - left < 8 and d < 0.85 then return d * 0.6 end
		return d
	end
	local bonus = (mode == BOT_MODE_RETREAT) and 0.05 or 0.15
	return math.min(1, d + bonus)
end
function T.Caution() return DotaTime() < cautionUntil end

-- Roshan: on a team with human players, bots only go when the team is actually
-- grouped (3+ of us together, not too many enemies missing) or a human typed "rosh".
function T.RoshanGate(bot, desire)
	if desire == nil or desire <= 0 or bot == nil then return desire end
	local hasHuman = false
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and actsHuman(m) then hasHuman = true end end
	if not hasHuman then
		-- All-bot team: take Roshan when ahead (pros: 2.1 Roshans/game, first at 25 min, team with more
		-- Roshans wins 84%; ours: 1.3, first at 33 min). From 18 min, 2+ heroes up or 2+ enemies dead.
		if DotaTime() >= 18 * 60 then
			local ours, theirsDead = 0, 0
			for i = 1, 5 do local m = GetTeamMember(i); if aliveHero(m) then ours = ours + 1 end end
			for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam())) do if not IsHeroAlive(pid) then theirsDead = theirsDead + 1 end end
			if theirsDead >= 2 and ours >= 4 then return math.max(desire, 0.75) end
		end
		return desire
	end
	if DotaTime() < roshUntil then return math.min(1, desire * 1.3 + 0.2) end
	local near = 0
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) and GetUnitToUnitDistance(m, bot) < 2000 and m:GetHealth() > 0.6 * m:GetMaxHealth() then near = near + 1 end
	end
	local missing = 0
	for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam())) do
		if IsHeroAlive(pid) then
			local info = GetHeroLastSeenInfo(pid)
			if info == nil or info[1] == nil or (info[1].time_since_seen or 99) > 8 then missing = missing + 1 end
		end
	end
	if near >= num('rosh_min_group', 3) and missing <= 3 then return desire end
	return desire * 0.1
end

function T.ActiveCall()
	if num('team_calls', 1) <= 0 then return nil end
	local best = nil
	local pingSecs = num('ping_call_secs', 40)
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() and actsHuman(m) then
			local ok, p = pcall(m.GetMostRecentPing, m)
			if ok and p ~= nil and p.time ~= nil and p.time ~= 0 and p.normal_ping and p.location ~= nil
				and GameTime() - p.time < pingSecs and (best == nil or p.time > best.time)
				and (T.BackSince == nil or p.time > T.BackSince) then -- a back order drops the pings made before it
				best = { time = p.time, where = p.location, src = 'ping', id = 'p' .. math.floor(p.time * 10) }
			end
		end
	end
	if chatCall ~= nil and DotaTime() < chatCall.expires and (best == nil or chatCall.time > best.time) then
		local h = chatCall
		local lane = LANE_BY_NAME[h.lane or '']
		local where
		if h.noMove then where = Vector(0, 0, 0)
		elseif h.x ~= nil then where = Vector(h.x, h.y, 0)
		elseif lane ~= nil then where = (h.kind == 'defend') and GetLaneFrontLocation(GetTeam(), lane, -600) or GetLaneFrontLocation(GetTeam(), lane, 0)
		else return nil end
		return { where = where, src = 'chat', id = h.id, kind = h.kind, say = h.say, lane = lane or laneNearest(where), noMove = h.noMove }
	end
	if best ~= nil then best.lane = laneNearest(best.where); return best end
	local c = dial('call', nil)
	if type(c) == 'table' and (c.expires == nil or DotaTime() < c.expires) then
		local lane = LANE_BY_NAME[c.lane or '']
		local where = nil
		if c.kind == 'note' then -- coach advice for the humans: a bot says it, nobody moves
			return { where = Vector(0, 0, 0), src = 'coach', id = tostring(c.id or 'c'), kind = 'note', say = c.say, noMove = true }
		end
		if c.x ~= nil and c.y ~= nil then where = Vector(c.x, c.y, 0)
		elseif lane ~= nil then
			where = (c.kind == 'defend') and GetLaneFrontLocation(GetTeam(), lane, -600) or GetLaneFrontLocation(GetTeam(), lane, 0)
		end
		if where ~= nil then
			return { where = where, src = 'coach', id = tostring(c.id or 'c'), kind = c.kind, say = c.say, lane = lane or laneNearest(where), all = c.all, play = c.play }
		end
	end
	return nil
end

-- Walk to the active call. Returns desire, call.
function T.CallDesire(bot)
	if bot == nil or not bot:IsAlive() or T.IsStandIn(bot) then return 0 end
	local c = T.ActiveCall()
	if c == nil then return 0 end
	if c.noMove then return 0, c end
	if bot:GetHealth() < 0.4 * bot:GetMaxHealth() then return 0 end
	local d = GetUnitToLocationDistance(bot, c.where)
	if d < 900 then return 0, c end
	if DotaTime() >= 10 * 60 and c.src ~= 'chat' and not c.all and d > 6000 and rolePos(bot) <= 3 then return 0 end -- cores keep farming
	if DotaTime() < 10 * 60 and c.src ~= 'chat' and c.src ~= 'ping' then return 0 end -- no coach calls during laning
	if DotaTime() < 10 * 60 then -- laning: only nearby bots leave their lane; the roaming support may go further
		local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
		local pos = (okR and Role and Role.GetPosition) and Role.GetPosition(bot) or 3
		if d > ((pos == 4) and 6500 or 3500) then return 0 end
	end
	if #bot:GetNearbyHeroes(900, true, BOT_MODE_NONE) > 0 then return 0 end -- finish the fight in front of it first
	do -- a ping is a suggestion: don't run alone into a fight that is already lost
		local ok, odds, need, enemies = pcall(T.OddsWithMe, bot, c.where)
		if ok and enemies ~= nil and enemies > 0 and odds < need * 0.8 and c.src ~= 'chat' then
			if c.src == 'ping' and odds < need * 0.6 then T.WarnHumans(bot, 'that fight looks lost - not coming') end
			return 0
		end
	end
	return num('call_strength', 0.7), c
end

-- At the call spot with teammates: lean into that lane's push/defend.
local function callLaneBonus(bot, lane, isPush)
	local c = T.ActiveCall()
	if c == nil or c.lane ~= lane or (c.kind ~= 'push' and c.kind ~= 'defend') then return 0 end
	if c.kind == 'defend' and isPush then return 0 end
	if c.kind == 'push' and not isPush then return 0 end
	if GetUnitToLocationDistance(bot, c.where) > 2500 then return 0 end
	if #bot:GetNearbyHeroes(1600, false, BOT_MODE_NONE) < 3 then return 0 end -- itself + 2 teammates
	return 0.25
end
T.CallLaneBonus = callLaneBonus

-- General per-hero/team push dials: overall push appetite and a focus lane.
function T.PushDials(bot, lane, desire)
	if desire == nil then return desire end
	desire = desire * num('push', 1.0)
	if bot ~= nil and bot.__ltSiegeOff ~= nil and DotaTime() < bot.__ltSiegeOff then desire = desire * 0.25 end
	-- Split jobs (all-bot teams): the carry keeps farming while the rest of the team pushes, unless
	-- a play calls everyone in or it is the last quarter. Supports/offlaner apply the pressure.
	if bot ~= nil and not humanTeam() and DotaTime() >= 10 * 60 then
		local pos = rolePos(bot)
		local c = nil
		do local ok, v = pcall(T.ActiveCall); if ok then c = v end end
		local everyone = (c ~= nil and c.all) or DotaTime() >= 35 * 60
		if not everyone then
			if pos == 1 then desire = desire * num('carry_push', 0.55)
			elseif pos == 2 then desire = desire * 0.85
			else desire = desire * num('support_push', 1.15) end
		end
	end
	do local ok, f = pcall(T.ExposedFactor, bot); if ok and f ~= nil and f < 1 then desire = desire * math.max(f, 0.3) end end
	if T.Caution and T.Caution() then desire = desire * 0.5 end
	local focus = LANE_BY_NAME[dial('focus_lane', nil) or ''] or LANE_BY_NAME[dial('lane', nil) or '']
	if focus ~= nil and focus == lane and bot:IsAlive() then
		desire = desire + num('focus_strength', 0.15)
	end
	return math.max(0, math.min(desire, 0.9))
end

-- Retreat: aggression dial from -1 (cautious) to +1 (brave). 0 = unchanged.
-- Sieging their base: leave BEFORE the dead enemies come back. Enemy respawns are tracked from
-- what any player sees (hero alive/dead + level on the scoreboard), not hidden data.
-- Respawn seconds by level (approximate, patch-specific; check against the game).
local RESPAWN = { 6, 8, 10, 14, 16, 26, 28, 30, 32, 34, 36, 44, 46, 48, 50, 52, 54, 65, 70, 75, 80, 85, 90, 95, 100, 100, 100, 100, 100, 100 }
local enemyDeath = {}
local function enemiesBackWithin(secs)
	local now, back = DotaTime(), 0
	local anc = GetAncient(GetOpposingTeam())
	for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam())) do
		if IsHeroAlive(pid) then
			enemyDeath[pid] = nil
			-- an enemy counts as a defender if last seen near its base, or unseen for long enough to have walked/teleported back
			local info = GetHeroLastSeenInfo(pid)
			local near = true
			if info ~= nil and info[1] ~= nil and info[1].location ~= nil and anc ~= nil then
				local d = (info[1].location - anc:GetLocation()):Length2D()
				near = d < 5000 or (info[1].time_since_seen or 0) > 15
			end
			if near then back = back + 1 end
		else
			if enemyDeath[pid] == nil then
				local lv = 1; pcall(function() lv = GetHeroLevel(pid) or 1 end)
				enemyDeath[pid] = now + (RESPAWN[math.max(1, math.min(30, lv))] or 60)
			end
			if enemyDeath[pid] - now <= secs then back = back + 1 end
		end
	end
	return back
end
function T.SiegeRetreat(bot, desire)
	if bot == nil or not bot:IsAlive() or DotaTime() < 15 * 60 then return desire end
	if bot.__ltSiegeHold ~= nil and DotaTime() < bot.__ltSiegeHold then return math.max(desire or 0, 0.75) end -- step out from under the tower
	if num('siege_commit', 0) > 0 then return desire end -- coach call "end it": no even-numbers back-off near their base
	local anc = GetAncient(GetOpposingTeam())
	if anc == nil or GetUnitToUnitDistance(bot, anc) > 4500 then return desire end
	if anc:GetHealth() < 0.15 * anc:GetMaxHealth() then return desire end -- finishing it: stay
	local ours, hpSum = 0, 0
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and m:IsAlive() and GetUnitToUnitDistance(m, bot) < 2500 then ours = ours + 1; hpSum = hpSum + m:GetHealth() / math.max(1, m:GetMaxHealth()) end end
	local theirs = enemiesBackWithin(12)
	local avgHp = ours > 0 and hpSum / ours or 0
	-- Pro numbers (256 patch-7.42 games, knowledge/90-pro-patterns.md): sieges at +2 alive or better
	-- succeed 83-91%; at +1 about 47% unless far ahead; failed sieges last ~22 s, successful ~54 s.
	-- So: stay at +2 or better, or +1 while their ancient is under half; and give up after ~65 s
	-- in their base without a building falling.
	local now = DotaTime()
	local bcount = 0
	for _, b in pairs(GetUnitList(UNIT_LIST_ENEMY_BUILDINGS) or {}) do
		if b ~= nil and not b:IsNull() and b:IsAlive() and GetUnitToUnitDistance(b, anc) < 4500 and (b:IsTower() or (b.IsBarracks and b:IsBarracks()) or (not b:IsTower() and b:IsBuilding() and not b:IsFort())) then bcount = bcount + 1 end
	end
	local st = bot.__ltSiege
	if st == nil or now - st.seen > 20 then st = { since = now, lastFall = now, count = bcount } end
	if bcount < st.count then st.lastFall = now end
	st.count, st.seen = bcount, now
	bot.__ltSiege = st
	local lead = ours - theirs
	local finishing = anc:GetHealth() < 0.5 * anc:GetMaxHealth()
	local stalled = now - st.lastFall > 65
	-- v3 (2026-12-17, family games: 204 + 154 back-offs, the team that was ahead never ended): stay at +1 or better, or
	-- at even numbers while the heroes here average 60%+ health; back off when outnumbered, when even and hurt, or stalled.
	local stay = lead >= 1 or (lead == 0 and avgHp >= num('siege_even_hp', 2))
	-- v4 (2026-12-18, family game 2: 28 leaves while 2-3 heroes up came from the stall timer): at +2 or better
	-- the stall timer no longer pulls bots out (pro sieges at +2 succeed 83-91%). Dial siege_stall_lead (99 = old).
	if stalled and lead >= num('siege_stall_lead', 2) then stalled = false end
	if not stay or (stalled and not finishing) then
		-- v2: don't run home (retreat mode walks to the fountain and wastes farm time). Step out only if a
		-- building is shooting distance away, then stop pushing high ground for 40 s so the bot farms
		-- instead of walking back in and out again (was ~200 in-and-out trips a game).
		bot.__ltSiegeOff = DotaTime() + 40
		local near = false
		for _, b in pairs(GetUnitList(UNIT_LIST_ENEMY_BUILDINGS) or {}) do
			if b ~= nil and not b:IsNull() and b:IsAlive() and GetUnitToUnitDistance(b, bot) < 1000 then near = true; break end
		end
		if not near then
			if now - (bot.__ltSiegeLog or -1000) < 15 then return desire end
			bot.__ltSiegeLog = now
			print('[COACH] {"siege_leave":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","ours":' .. ours .. ',"theirs":' .. theirs .. ',"hp":' .. math.floor(100 * avgHp) .. ',"team":' .. GetTeam() .. ',"stalled":' .. tostring(stalled) .. ',"step":false,"t":' .. math.floor(DotaTime()) .. '}')
			return desire
		end
		bot.__ltSiegeHold = DotaTime() + 4
		print('[COACH] {"siege_leave":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","ours":' .. ours .. ',"theirs":' .. theirs .. ',"hp":' .. math.floor(100 * avgHp) .. ',"team":' .. GetTeam() .. ',"stalled":' .. tostring(stalled) .. ',"t":' .. math.floor(DotaTime()) .. '}')
		return math.max(desire or 0, 0.75)
	end
	return desire
end
function T.RetreatDial(bot, desire)
	if desire == nil then return desire end
	do local ok, v = pcall(T.SiegeRetreat, bot, desire)
		if ok and v ~= nil then desire = v
		elseif not ok and not T.__siegeErr then T.__siegeErr = true; print('[COACH] {"lt_error":"siege","msg":"' .. string.gsub(tostring(v), '"', "'") .. '"}') end end
	local a = math.max(-1, math.min(1, num('aggression', 0)))
	if a ~= 0 and desire > 0 then desire = desire * (1 - 0.35 * a) end
	local ok, v = pcall(T.FightRetreat, bot, desire)
	if ok and v ~= nil then return v end
	return desire
end

-- Ganking / team roaming appetite.
function T.GankDial(bot, desire)
	if desire == nil then return desire end
	return desire * num('gank', 1.0)
end

-- Farming: lean away from farming far from the humans while they are grouped
-- on a lane with enemies around them.
local farmBiasCore
function T.FarmBias(bot, desire)
	local d = farmBiasCore(bot, desire)
	local ok, v = pcall(T.FarmDuringFight, bot, d)
	if ok and v ~= nil then return v end
	return d
end
farmBiasCore = function(bot, desire)
	if desire == nil then return desire end
	desire = desire * ((rolePos(bot) <= 3) and math.max(1.0, num('farm', 1.0)) or num('farm', 1.0))
	do local ok, f = pcall(T.ExposedFactor, bot); if ok and f ~= nil then desire = desire * f end end
	if bot == nil or not bot:IsAlive() or DotaTime() < 12 * 60 or T.IsStandIn(bot) then return desire end
	local g = T.HumanGroup()
	if g == nil or g.lane == nil or not healthy(bot) then return desire end
	local dist = GetUnitToLocationDistance(bot, g.center)
	if dist < 1500 or dist > num('follow_reach', JOIN_REACH) then return desire end
	local enemiesNear = 0
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
		if aliveHero(e) and dist2(e:GetLocation(), g.center) < 2500 then enemiesNear = enemiesNear + 1 end
	end
	if enemiesNear == 0 then return desire end
	return desire * num('farm_when_humans_fight', 0.7)
end

-- ===================== FIGHT ODDS (2026-11-30) =====================
-- "Can we win a fight right here?" Weighs both sides instead of counting heads:
-- each hero = level x health, our side gets a bonus under our own tower and more
-- on our high ground, and the bar is higher when we are behind or the bot is alone.
-- Uses only what a player can see (visible enemy heroes, the scoreboard levels).
local seenLevel = {}
local function power(h)
	local hp = h:GetHealth() / math.max(1, h:GetMaxHealth())
	return (h:GetLevel() + 3) * (0.3 + 0.7 * hp)
end
local function ourAncient() return GetAncient(GetTeam()) end
local function levelGap()
	local ours, n = 0, 0
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() then ours = ours + m:GetLevel(); n = n + 1 end end
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
		if e ~= nil and not e:IsNull() and not e:IsIllusion() then
			local k = e:GetUnitName(); seenLevel[k] = math.max(seenLevel[k] or 0, e:GetLevel())
		end
	end
	local theirs, m = 0, 0
	for _, v in pairs(seenLevel) do theirs = theirs + v; m = m + 1 end
	if n == 0 or m == 0 then return 0 end
	return theirs / m - ours / n   -- > 0 means we are behind
end

-- E29: what the last question counted, for the recorder (FuncLib/recorder.lua). Written here, never read by a rule.
local FO = { on = false, ne = 0, no = 0, eu = {}, ep = {}, ou = {}, op = {}, x = 1, bar = '' }
-- Returns odds (ours / theirs), the bar to clear, and visible enemies counted.
function T.FightOdds(bot, loc)
	if FO.on then FO.bot, FO.here, FO.at, FO.ne, FO.no, FO.un, FO.x, FO.bar = nil, loc == nil, DotaTime(), 0, 0, 0, 1, 'base' end
	loc = loc or bot:GetLocation()
	local theirs, enemies = 0, 0
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
		if aliveHero(e) and not e:IsIllusion() and GetUnitToLocationDistance(e, loc) < 1600 then
			local p = power(e)
			theirs = theirs + p; enemies = enemies + 1
			if FO.on then FO.ne = enemies; FO.eu[enemies], FO.ep[enemies] = e, p end
		end
	end
	local visible = enemies
	if num('expect_unseen', 0) > 0 then -- E5: add the enemies we lost sight of but should expect here
		local ok, _, _, n, p = pcall(T.EnemiesExpected, bot, loc, 1600)
		if ok and n ~= nil then enemies = enemies + n; theirs = theirs + p; if FO.on then FO.un, FO.up = n, p end end
	end
	if enemies == 0 then return 99, 1, 0 end
	local ours, friends = 0, 0
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) and GetUnitToLocationDistance(m, loc) < 1300 then
			local p = power(m)
			ours = ours + p; if m ~= bot then friends = friends + 1 end
			if FO.on then FO.no = FO.no + 1; FO.ou[FO.no], FO.op[FO.no] = m, p end
		end
	end
	-- defender's advantage: our tower, and more on our high ground
	local anc = ourAncient()
	if anc ~= nil and GetUnitToLocationDistance(anc, loc) < 3600 then
		ours = ours * 1.5
		if FO.on then FO.x = 1.5 end
	else
		for _, t in pairs(GetUnitList(UNIT_LIST_ALLIED_BUILDINGS)) do
			if t ~= nil and not t:IsNull() and t:IsAlive() and t:IsTower() and GetUnitToLocationDistance(t, loc) < 900 then
				ours = ours * 1.25; if FO.on then FO.x = 1.25 end
				break
			end
		end
	end
	local need = num('fight_need', 1.0)
	if levelGap() >= 1.5 then need = need + 0.25 ; if FO.on then FO.bar = FO.bar .. ' behind' end end          -- behind: be pickier
	if friends == 0 and enemies >= 2 then need = need + 0.4 ; if FO.on then FO.bar = FO.bar .. ' alone' end end -- alone vs a group: much pickier
	if T.Caution and T.Caution() then need = need + 0.2 ; if FO.on then FO.bar = FO.bar .. ' care' end end      -- a teammate said care / miss / back
	-- Mid-game restraint (pro data: bots die 101x/game vs 60, kills/min 10-20 min 2.84 vs 1.55, with no
	-- extra towers): from 10-25 min, before the team has 2 big core items, only take even fights at our
	-- own tower; otherwise want a clear edge. Plays (pick-off/timing) raise aggression and override this.
	do
		local t = DotaTime()
		if t >= 600 and t < 1500 and not humanTeam() and num('aggression', 0) < 0.55 then
			local big = 0
			for i = 1, 5 do
				local m = GetTeamMember(i)
				if aliveHero(m) then
					for s = 0, 5 do local it = m:GetItemInSlot(s); if it ~= nil and GetItemCost(it:GetName()) >= 3500 then big = big + 1 end end
				end
			end
			if big < 2 then need = need + num('midgame_restraint', 0.15); if FO.on then FO.bar = FO.bar .. ' few_items' end end
		end
	end
	if visible == 0 and ours >= need * math.max(0.1, theirs) then return 99, 1, 0 end -- E5: only expected enemies and we would win: same as nobody here (no 'engage' call)
	if FO.on then FO.bot, FO.odds, FO.need = bot, ours / math.max(0.1, theirs), need end
	return ours / math.max(0.1, theirs), need, enemies, ours, theirs, visible
end

-- Odds at a spot if this bot walked there and joined (it is not counted yet while far away).
function T.OddsWithMe(bot, loc)
	local odds, need, enemies, ours, theirs = T.FightOdds(bot, loc)
	if enemies == 0 then return 99, need, 0 end
	if GetUnitToLocationDistance(bot, loc) > 1300 then
		ours = ours + power(bot)
		odds = ours / math.max(0.1, theirs)
	end
	return odds, need, enemies
end

-- A bot tells the humans when the fight they are in looks lost (at most every 30 s).
local warnedAt = -1000
function T.WarnHumans(bot, text)
	if DotaTime() - warnedAt < 30 then return end
	warnedAt = DotaTime()
	pcall(function() bot:ActionImmediate_Chat(text, false) end)
end

local function fightCare() return num('fight_care', 1) > 0 end

-- Retreat: leave fights we are unlikely to win; hold ground in good defensive fights.
-- Team fight commitment (module state is shared by the whole team): when a clear call is made at a
-- spot - fight or back off - every bot near that spot sticks with it for a few seconds instead of
-- each one re-deciding every frame (bots were stepping in and out of fights: attack<->retreat flips).
T.__fight = nil
function T.FightCommit(bot, odds, need, enemies)
	local now = DotaTime()
	local f = T.__fight
	if f ~= nil and now < f.untilT and GetUnitToLocationDistance(bot, f.loc) < 2200 then return f.kind end
	if enemies == nil or enemies == 0 then return nil end
	local kind = nil
	if odds >= need * 1.2 then kind = 'engage' elseif odds < need * 0.8 then kind = 'disengage' end
	if kind ~= nil then
		T.__fight = { kind = kind, loc = bot:GetLocation(), untilT = now + ((kind == 'engage') and 6 or 5) }
		print('[COACH] {"fight_call":"' .. kind .. '","odds":' .. string.format('%.2f', odds) .. ',"need":' .. string.format('%.2f', need) .. ',"t":' .. math.floor(now) ..
			',"hero":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","team":' .. GetTeam() .. '}')
	end
	return kind
end
function T.FightRetreat(bot, desire)
	if desire == nil or bot == nil or not bot:IsAlive() or not fightCare() then return desire end
	local odds, need, enemies, _, _, visible = T.FightOdds(bot)
	if visible == 0 then odds, need, enemies = 99, 1, 0 end -- E5: expected-only enemies never start a retreat by themselves (lone farmers would never stop running)
	local now = DotaTime()
	if now >= 10 * 60 then
		local ok, kind = pcall(T.FightCommit, bot, odds, need, enemies)
		local hp = bot:GetHealth() / math.max(1, bot:GetMaxHealth())
		if ok and kind == 'engage' and hp > 0.35 then return math.min(desire, 0.45) end
		if ok and kind == 'disengage' and enemies > 0 then return math.max(desire, 0.7) end
	end
	-- Laning and healthy: the bot script's own lane logic already handles harass. Our bump here
	-- made bots flip lane <-> retreat over and over at full health (205 flips in one game).
	if now < 10 * 60 and bot:GetHealth() > 0.6 * bot:GetMaxHealth() then return desire end
	local held = bot.__ltRetreatHold
	if enemies == 0 then
		if held ~= nil and now < held.untilT then return math.max(desire, held.v) end
		return desire
	end
	if odds < need or (held ~= nil and now < held.untilT and odds < need * 1.15) then
		local bump = (odds < need) and (0.6 + 0.35 * math.min(1, (need - odds) / need)) or held.v
		if now < 10 * 60 then bump = math.min(bump, 0.5) end
		-- commit: once backing off, keep backing off for 3 s and until the odds are clearly fine
		if held == nil or now >= held.untilT or bump > held.v then bot.__ltRetreatHold = { v = bump, untilT = now + 3 } end
		return math.max(desire, bump)
	end
	local hp = bot:GetHealth() / math.max(1, bot:GetMaxHealth())
	if odds >= 1.4 * need and hp > 0.35 then return desire * 0.8 end
	return desire
end

-- Attack / defend: scale the urge down when the fight here looks bad.
local function oddsScale(bot)
	if bot == nil or not bot:IsAlive() or not fightCare() then return 1 end
	local odds, need, enemies = T.FightOdds(bot)
	if enemies == 0 or odds >= need then return 1 end
	return math.max(0.25, odds / need)
end
function T.FightAttack(bot, desire)
	if desire == nil or desire <= 0 then return desire end
	local f = T.__fight
	if f ~= nil and DotaTime() < f.untilT and GetUnitToLocationDistance(bot, f.loc) < 2200 then
		if f.kind == 'engage' then return desire * math.max(1, oddsScale(bot)) end
		if f.kind == 'disengage' then return desire * 0.3 end
	end
	return desire * oddsScale(bot)
end

-- Defending: weigh the fight at the bot's spot (towers and high ground count for us).
function T.DefendOutnumbered(bot, desire)
	if desire == nil or desire <= 0 or bot == nil or not bot:IsAlive() then return desire end
	if fightCare() then return desire * oddsScale(bot) end
	local enemies = #bot:GetNearbyHeroes(1600, true, BOT_MODE_NONE)
	local allies = #bot:GetNearbyHeroes(1600, false, BOT_MODE_NONE) -- includes the bot itself
	if enemies >= allies + 2 then return desire * num('defend_outnumbered', 0.5) end
	return desire
end

-- ===================== CHASE THROUGH FOG (2026-11-30) =====================
-- A fleeing hero that slips behind trees or into fog is not gone: a player keeps
-- running after it for a moment. Remember who the bot was hitting; if that hero
-- drops out of sight while hurt, follow its path for up to ~3 s.
local chase = {}
function T.ChaseTrack(bot)
	local t = bot:GetAttackTarget()
	if t == nil or t:IsNull() or not t:IsHero() or t:IsIllusion() or t:GetTeam() == bot:GetTeam() or not t:IsAlive() then return end
	local v = t:GetVelocity()
	chase[bot:GetPlayerID()] = { pid = t:GetPlayerID(), loc = t:GetLocation(), dir = Vector(v.x, v.y, 0),
		hp = t:GetHealth() / math.max(1, t:GetMaxHealth()), at = DotaTime(), spd = math.max(250, t:GetCurrentMovementSpeed()) }
end

-- Returns desire, point to run to (or 0).
function T.ChaseDesire(bot)
	if bot == nil or not bot:IsAlive() or num('fog_chase', 1) <= 0 then return 0 end
	pcall(T.ChaseTrack, bot)
	local c = chase[bot:GetPlayerID()]
	if c == nil then return 0 end
	local gone = DotaTime() - c.at
	if gone < 0.3 or gone > num('fog_chase_secs', 3) or c.hp > 0.5 then return 0 end
	if not IsHeroAlive(c.pid) then chase[bot:GetPlayerID()] = nil; return 0 end
	local info = GetHeroLastSeenInfo(c.pid)
	if info ~= nil and info[1] ~= nil and (info[1].time_since_seen or 99) < 0.2 then return 0 end -- visible again: normal attack takes over
	if bot:GetHealth() < 0.35 * bot:GetMaxHealth() then return 0 end
	local len = math.sqrt(c.dir.x * c.dir.x + c.dir.y * c.dir.y)
	local step = math.min(gone * c.spd, 900)
	local point = (len > 1) and (c.loc + Vector(c.dir.x / len * step, c.dir.y / len * step, 0)) or c.loc
	for _, t in pairs(GetUnitList(UNIT_LIST_ENEMY_BUILDINGS)) do
		if t ~= nil and not t:IsNull() and t:IsAlive() and t:IsTower() and GetUnitToLocationDistance(t, point) < 850 then return 0 end
	end
	local odds, need = T.FightOdds(bot, point)
	if odds < need then return 0 end
	return 0.8, point
end

-- Runes / wisdom / lotus trips: not while enemies are at our base, and not while a
-- teammate within 5000 is fighting 2+ enemies (late game: only nearby runes).
function T.RuneGate(bot, desire)
	if desire == nil or desire <= 0 or bot == nil or not bot:IsAlive() then return desire end
	-- E16: the "alone" cut does not apply to the walk to our own shrine: going alone is the point (review of 12-24, change 2). The two tests below do.
	if not bot.__ltWisdom then local ok, f = pcall(T.ExposedFactor, bot); if ok and f ~= nil and f < 1 then return desire * f end end
	local anc = GetAncient(GetTeam())
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
		if aliveHero(e) and anc ~= nil and GetUnitToUnitDistance(e, anc) < 4500 then return 0 end
	end
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) and m ~= bot and GetUnitToUnitDistance(m, bot) < 5000 and #m:GetNearbyHeroes(1500, true, BOT_MODE_NONE) >= 2 then
			return desire * 0.2
		end
	end
	return desire
end

-- ===================== AUTO LANES (2026-11-30, lane fix + dynamic lanes 2026-12-07) =====================
-- Bots fill the lanes the humans leave open, and keep doing it for the first 10 minutes. Only runs on a
-- team with a human (all-bot teams keep the bot script's own lane plan).
-- Where each human is taken to be, strongest first:
--   1. a chat claim ("top", "i'm mid", "we bot"); questions ("who is top?") are not claims.
--   2. where the human is GOING or standing: before 1:00 every 5 s, the lane area they stand in or the
--      lane they are walking toward (position + direction, from ~-0:50 when they leave the base);
--      after 1:00 every 30 s, the lane area they stand in. A reading counts only when two checks in a row
--      agree (a gank or a walk past is not a lane change). g1207b: DW was assumed mid, walked top; the
--      0:30-only read left Beastmaster + WD top with her for 30 s and mid empty.
--   3. nothing seen yet: spread over core lanes nobody has taken (safe, mid, off; carries safe, durable
--      initiators off). The old default put EVERY unclaimed human in the safe lane (g1207: WD + Warlock
--      went offlane onto Mars, PA alone).
-- Bots: every empty lane gets a bot core (mid, off, safe), then supports go to a human who typed
-- "with me", to a bot core that is losing its lane, to a lone safe-lane hero, then a lone offlaner.
-- A bot core never shares a lane with a human. Chat orders ("wd go mid") and the coach "positions" dial
-- still override everything.
-- Before 0:20 a change sets the bot's ROLE (its item list follows; nothing bought yet). After 0:20 a bot
-- keeps its role (the base code rebuilds the shopping list and announces "position N" on every role change,
-- wasting core items) and only its LANE moves (__LT_LANE_OVR, read by mode_laning_generic and LaneBuddy).
-- A bot switches after 0:20 only for a reason (empty lane / yield to a human / "with me" / support a losing
-- core), only on the 30 s check, not in a fight, and at most once per 75 s. Every switch is logged.
-- An older version (12-06) re-read positions with no confirmation or cooldown and re-shuffled bots every game.
-- Dec 5 "wd go mid" (0:23) was not obeyed because that night's build (v1205) had no bot-name parsing: the
-- line counted as PA (the sender) claiming mid. Today's code parses it as an order to WD.
local LANE_NAMES = { top = LANE_TOP, mid = LANE_MID, bot = LANE_BOT }
local LANE_WORD = { [LANE_TOP] = 'top', [LANE_MID] = 'mid', [LANE_BOT] = 'bot' }
local function sideLanes()
	if GetTeam() == TEAM_RADIANT then return LANE_BOT, LANE_TOP end -- safe, off
	return LANE_TOP, LANE_BOT
end
local function roleLane(pos)
	local safe, off = sideLanes()
	if pos == 2 then return LANE_MID elseif pos == 1 or pos == 5 then return safe end
	return off
end
local seenLane = {}           -- player id -> confirmed lane of a human (two checks in a row agreed)
local seenCand = {}           -- player id -> { lane, n } last unconfirmed reading
__LT_LANE_OVR = __LT_LANE_OVR or {} -- player id -> lane a bot lanes in, overriding its role's lane (after 0:20)
local laneState = { tick = -1000, lastMove = {}, pressure = {}, deaths = {}, pending = {}, switches = 0 }
local function claimOf(pid)
	local claim = __LT_LANE_CLAIM
	if claim == nil then return nil end
	local c = claim[pid] or claim.all
	if c ~= nil and LANE_NAMES[c] ~= nil then return LANE_NAMES[c] end
	return nil
end
-- A human's lane: chat is a pre-horn HINT; once the human has been seen in one lane on 2 reads in a row after the horn,
-- sight wins (g1207c: "ill bot, mars top" was misread as PA=top and the claim beat sight until 2:30 and beyond).
local seenPost = {}
local function humanLaneOf(pid)
	if seenPost[pid] and seenLane[pid] ~= nil then return seenLane[pid] end
	return claimOf(pid) or seenLane[pid]
end
-- The lane area a hero stands in now; nil = dead, in a base, in the river or the jungle.
local function standingLane(m)
	if m == nil or m:IsNull() or not m:IsAlive() then return nil end
	local loc = m:GetLocation()
	for _, t in ipairs({ TEAM_RADIANT, TEAM_DIRE }) do
		local a = GetAncient(t)
		if a ~= nil and GetUnitToLocationDistance(a, loc) < 3500 then return nil end
	end
	local best, bestD = nil, num('lane_seen_band', 1500)
	for _, ln in ipairs({ LANE_TOP, LANE_MID, LANE_BOT }) do
		local ok, info = pcall(GetAmountAlongLane, ln, loc)
		if ok and info ~= nil and info.distance ~= nil and info.distance < bestD then best, bestD = ln, info.distance end
	end
	return best
end
-- A human's lane reading (supervisor 12-07, g1207b): the NEAREST lane, no band (a band flipped PA between
-- "bot" and "unknown" while she stood in the river by the bot rune), and only once out of either base (DW was
-- still in base at -0:39). Before 1:00 the point read is 8 s ahead along the human's walk (where they are
-- GOING); after 1:00 the hero must be within 2500 of the lane (a jungle/roam is no reading).
local function humanReading(m)
	if m == nil or m:IsNull() or not m:IsAlive() then return nil end
	local loc = m:GetLocation()
	for _, t in ipairs({ TEAM_RADIANT, TEAM_DIRE }) do
		local a = GetAncient(t)
		if a ~= nil and GetUnitToLocationDistance(a, loc) < 3500 then return nil end
	end
	local p = loc
	local early = DotaTime() < 60
	if early then
		local okv, v = pcall(m.GetVelocity, m)
		local moving = false
		if okv and v ~= nil then
			local sp = math.sqrt(v.x * v.x + v.y * v.y)
			if sp > 120 then moving = true; p = loc + Vector(v.x / sp * math.min(sp * 8, 2500), v.y / sp * math.min(sp * 8, 2500), 0) end
		end
		if not moving then -- standing still in the river/jungle before the lanes start says nothing (g1207c: waiting by mid read "mid")
			local near = math.huge
			for _, ln in ipairs({ LANE_TOP, LANE_MID, LANE_BOT }) do
				local ok, info = pcall(GetAmountAlongLane, ln, loc)
				if ok and info ~= nil and info.distance ~= nil then near = math.min(near, info.distance) end
			end
			if near > 800 then return nil end -- the bots' pre-horn waiting spot is ~1,400 from the mid line
		end
	end
	local best, bestD = nil, early and math.huge or 2500
	for _, ln in ipairs({ LANE_TOP, LANE_MID, LANE_BOT }) do
		local ok, info = pcall(GetAmountAlongLane, ln, p)
		if ok and info ~= nil and info.distance ~= nil and info.distance < bestD then best, bestD = ln, info.distance end
	end
	return best
end
local ROLES_MAP = nil
local function heroFit(name, lane, safe, off)
	if ROLES_MAP == nil then
		local ok, m = pcall(require, GetScriptDirectory() .. '/FuncLib/data/hero_roles_map')
		ROLES_MAP = (ok and type(m) == 'table' and type(m.HeroRolesMap) == 'table') and m.HeroRolesMap or {}
	end
	local r = ROLES_MAP[name] or {}
	local function v(k) return tonumber(r[k]) or 0 end
	if lane == safe then return 2 * v('carry') end
	if lane == off then return v('initiator') + v('durable') end
	return v('carry') + v('nuker')
end
-- Each human's lane: chat claim > confirmed reading > spread over open core lanes.
-- count = heroes per lane so far (ordered bots already in it); filled in here.
local function humanLanes(humans, count)
	local safe, off = sideLanes()
	local out, free = {}, {}
	for _, m in ipairs(humans) do
		local pid = m:GetPlayerID()
		local ln = humanLaneOf(pid)
		if ln ~= nil then out[pid] = ln; count[ln] = count[ln] + 1 else table.insert(free, m) end
	end
	local order = { safe, LANE_MID, off }
	local function best(m)
		local b = 0
		for _, ln in ipairs(order) do b = math.max(b, heroFit(m:GetUnitName(), ln, safe, off)) end
		return b
	end
	table.sort(free, function(a, b)
		local fa, fb = best(a), best(b)
		if fa ~= fb then return fa > fb end
		return a:GetPlayerID() < b:GetPlayerID()
	end)
	for _, m in ipairs(free) do
		local pick, pickFit = nil, -1
		for _, ln in ipairs(order) do
			if count[ln] == 0 then
				local f = heroFit(m:GetUnitName(), ln, safe, off)
				if f > pickFit then pick, pickFit = ln, f end
			end
		end
		pick = pick or safe -- every core lane already has someone: a human most likely joins the carry
		out[m:GetPlayerID()] = pick; count[pick] = count[pick] + 1
	end
	return out
end
local origPos = {}
-- The team's lane plan. Returns plan[name] = role (1-5) and planLane[name] = lane.
-- keepClass (after 0:20): bots keep core/support; each bot prefers the lane it is already in.
local autoPlan, autoPlanLane, autoPlanAt, autoPlanKey = nil, nil, -1000, nil
local function planLanes(keepClass, curLane, curRole)
	local key = tostring(keepClass)
	if autoPlan ~= nil and DotaTime() - autoPlanAt < 2 and autoPlanKey == key then return autoPlan, autoPlanLane end
	local safe, off = sideLanes()
	local count = { [LANE_TOP] = 0, [LANE_MID] = 0, [LANE_BOT] = 0 }
	local bots, humans = {}, {}
	local orders = __LT_BOT_ORDER or {}
	local ordered = {}
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() then
			local o = (m:IsBot() and not actsHuman(m)) and LANE_NAMES[orders[m:GetUnitName()] or ''] or nil
			if o ~= nil then table.insert(ordered, { m, o }); count[o] = count[o] + 1
			elseif not actsHuman(m) then table.insert(bots, m) else table.insert(humans, m) end
		end
	end
	local hl = humanLanes(humans, count)
	local plan, planLane = {}, {}
	for _, e in ipairs(ordered) do
		local ln = e[2]
		local others = count[ln] - 1
		local r
		if ln == LANE_MID then r = 2 elseif ln == safe then r = (others >= 1) and 5 or 1 else r = (others >= 1) and 4 or 3 end
		if keepClass and curRole[e[1]:GetUnitName()] ~= nil then
			local cr = curRole[e[1]:GetUnitName()]
			if (cr <= 3) ~= (r <= 3) then r = cr end
		end
		plan[e[1]:GetUnitName()] = r; planLane[e[1]:GetUnitName()] = ln
	end
	local needSup = {} -- lanes that want a support: "with me" humans, losing bot cores
	for _, m in ipairs(humans) do
		if (__LT_WITH_ME or {})[m:GetPlayerID()] and hl[m:GetPlayerID()] ~= LANE_MID then needSup[hl[m:GetPlayerID()]] = 'with_me' end
	end
	for _, b in ipairs(bots) do
		local pid = b:GetPlayerID()
		if (laneState.pressure[pid] or 0) >= 2 and curLane[b:GetUnitName()] ~= nil and curLane[b:GetUnitName()] ~= LANE_MID and (curRole[b:GetUnitName()] or 5) <= 3 then
			needSup[curLane[b:GetUnitName()]] = needSup[curLane[b:GetUnitName()]] or 'losing'
		end
	end
	if not keepClass then
		-- before 0:20: role slots (a role fixes the lane)
		local slots, proj = {}, { [LANE_TOP] = count[LANE_TOP], [LANE_MID] = count[LANE_MID], [LANE_BOT] = count[LANE_BOT] }
		local function has(r) for _, v in ipairs(slots) do if v == r then return true end end return false end
		for _, x in ipairs({ { LANE_MID, 2 }, { off, 3 }, { safe, 1 } }) do
			if count[x[1]] == 0 then table.insert(slots, x[2]); proj[x[1]] = 1 end
		end
		local supOf = { [safe] = 5, [off] = 4 }
		for ln, _ in pairs(needSup) do
			if supOf[ln] ~= nil and not has(supOf[ln]) and proj[ln] < 3 then table.insert(slots, supOf[ln]); proj[ln] = proj[ln] + 1 end
		end
		if proj[safe] == 1 and not has(5) then table.insert(slots, 5); proj[safe] = 2 end
		if proj[off] == 1 and not has(4) then table.insert(slots, 4); proj[off] = 2 end
		while #slots < #bots do
			if not has(4) and proj[off] < 2 then table.insert(slots, 4); proj[off] = proj[off] + 1
			elseif not has(5) and proj[safe] < 2 then table.insert(slots, 5); proj[safe] = proj[safe] + 1
			else table.insert(slots, has(4) and 5 or 4) end
		end
		table.sort(bots, function(a, b)
			local pa, pb = origPos[a:GetUnitName()] or 3, origPos[b:GetUnitName()] or 3
			if pa ~= pb then return pa < pb end
			return a:GetPlayerID() < b:GetPlayerID()
		end)
		local cores, sups = {}, {}
		for k = 1, #bots do local r = slots[k]; if r <= 3 then table.insert(cores, r) else table.insert(sups, r) end end
		table.sort(cores); table.sort(sups)
		local ci, si = 1, 1
		for _, b in ipairs(bots) do
			local r
			if ci <= #cores then r = cores[ci]; ci = ci + 1 else r = sups[si]; si = si + 1 end
			plan[b:GetUnitName()] = r; planLane[b:GetUnitName()] = roleLane(r)
		end
	else
		-- after 0:20: roles fixed; move LANES. Bot cores to lanes no human is in (staying put when they can),
		-- bot supports to the lanes that want one (staying put when they can).
		local coreB, supB = {}, {}
		for _, b in ipairs(bots) do
			if (curRole[b:GetUnitName()] or 5) <= 3 then table.insert(coreB, b) else table.insert(supB, b) end
			plan[b:GetUnitName()] = curRole[b:GetUnitName()]
		end
		local taken = { [LANE_TOP] = count[LANE_TOP], [LANE_MID] = count[LANE_MID], [LANE_BOT] = count[LANE_BOT] }
		local function emptyOf() local t = {}; for _, ln in ipairs({ LANE_MID, off, safe }) do if taken[ln] == 0 then table.insert(t, ln) end end return t end
		local rest = {}
		for _, b in ipairs(coreB) do -- keep a core where it is if no one else (human or ordered bot) is there
			local cl = curLane[b:GetUnitName()]
			if cl ~= nil and count[cl] == 0 and taken[cl] == 0 then planLane[b:GetUnitName()] = cl; taken[cl] = 1 else table.insert(rest, b) end
		end
		for _, b in ipairs(rest) do
			local e = emptyOf()
			local ln = e[1]
			if ln == nil then -- no empty lane: least crowded, never mid with a human
				ln = curLane[b:GetUnitName()] or roleLane(curRole[b:GetUnitName()] or 3)
				for _, x in ipairs({ off, safe, LANE_MID }) do if taken[x] < taken[ln] then ln = x end end
			end
			planLane[b:GetUnitName()] = ln; taken[ln] = taken[ln] + 1
		end
		-- supports: wanted lanes in order (needSup, empty side lane, lone safe hero, lone offlaner), then stay
		local want = {}
		for ln, _ in pairs(needSup) do table.insert(want, ln) end
		for _, ln in ipairs({ off, safe }) do if taken[ln] == 0 then table.insert(want, ln) end end
		if taken[safe] == 1 then table.insert(want, safe) end
		if taken[off] == 1 then table.insert(want, off) end
		local wanted = {}
		for _, ln in ipairs(want) do if not wanted[ln] then wanted[ln] = true end end
		local free = {}
		for _, b in ipairs(supB) do -- a support already in a wanted lane stays
			local cl = curLane[b:GetUnitName()]
			if cl ~= nil and wanted[cl] then planLane[b:GetUnitName()] = cl; wanted[cl] = nil; taken[cl] = taken[cl] + 1 else table.insert(free, b) end
		end
		for _, b in ipairs(free) do
			local pick = nil
			for _, ln in ipairs(want) do if wanted[ln] then pick = ln; break end end
			if pick ~= nil then wanted[pick] = nil else pick = curLane[b:GetUnitName()] or roleLane(curRole[b:GetUnitName()] or 5) end
			planLane[b:GetUnitName()] = pick; taken[pick] = taken[pick] + 1
		end
	end
	-- log the plan once per change (what the bots believed about the humans, and why)
	local parts = {}
	for _, m in ipairs(humans) do
		local pid = m:GetPlayerID()
		local src = (seenPost[pid] and seenLane[pid]) and 'seen' or (claimOf(pid) and 'chat' or (seenLane[pid] and 'seen' or 'spread'))
		table.insert(parts, string.gsub(m:GetUnitName(), 'npc_dota_hero_', '') .. '=' .. (LANE_WORD[hl[pid]] or '?') .. '/' .. src .. ((__LT_WITH_ME or {})[pid] and '+withme' or ''))
	end
	for _, b in ipairs(bots) do table.insert(parts, string.gsub(b:GetUnitName(), 'npc_dota_hero_', '') .. '=' .. tostring(plan[b:GetUnitName()]) .. '@' .. (LANE_WORD[planLane[b:GetUnitName()]] or '?')) end
	for _, e in ipairs(ordered) do table.insert(parts, string.gsub(e[1]:GetUnitName(), 'npc_dota_hero_', '') .. '=' .. tostring(plan[e[1]:GetUnitName()]) .. '/order') end
	for ln, why in pairs(needSup) do table.insert(parts, 'needsup:' .. LANE_WORD[ln] .. '/' .. why) end
	local sig = table.concat(parts, ' ')
	if sig ~= __LT_LANE_PLAN_SIG then
		__LT_LANE_PLAN_SIG = sig
		print('[COACH] {"lane_plan":"' .. sig .. '","t":' .. math.floor(DotaTime()) .. ',"listener":' .. GetTeam() .. '}')
	end
	autoPlan, autoPlanLane, autoPlanAt, autoPlanKey = plan, planLane, DotaTime(), key
	return plan, planLane
end
-- Team-wide reading of the humans (and of bots under pressure): every 5 s before 1:00, every 30 s after.
local function laneChecks()
	local now = DotaTime()
	local step = (now < 60) and 5 or num('lane_check_every', 30)
	if now < -50 or (now - laneState.tick < step and not __LT_LANE_FORCE) then return false end
	__LT_LANE_FORCE = nil -- a chat order re-plans at once instead of at the next 30 s check
	laneState.tick = now
	local parts, changed = {}, false
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() and actsHuman(m) then
			local pid = m:GetPlayerID()
			local ln = humanReading(m)
			if ln ~= nil then
				local c = seenCand[pid]
				if c ~= nil and c.lane == ln then c.n = c.n + 1 else c = { lane = ln, n = 1, post = 0 }; seenCand[pid] = c end
				if now > 0 then c.post = (c.post or 0) + 1 end
				if c.n >= 2 and seenLane[pid] ~= ln then seenLane[pid] = ln; changed = true end
				if c.post >= ((now < 60) and 3 or 2) and not seenPost[pid] then -- first minute: 3 reads (15 s), a hero still walking is not a lane
					seenPost[pid] = true; changed = true
					local cl = claimOf(pid)
					if cl ~= nil and cl ~= ln then print('[COACH] {"lane_sight_over_chat":' .. pid .. ',"chat":"' .. LANE_WORD[cl] .. '","seen":"' .. LANE_WORD[ln] .. '","t":' .. math.floor(now) .. ',"listener":' .. GetTeam() .. '}') end
				end
			end
			table.insert(parts, string.gsub(m:GetUnitName(), 'npc_dota_hero_', '') .. '=' .. (LANE_WORD[ln] or 'none') .. '>' .. (LANE_WORD[seenLane[pid]] or '-'))
		end
	end
	if now >= 20 then -- bot cores under pressure in their lane: outnumbered or dying there
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if m ~= nil and not m:IsNull() and m:IsBot() and not actsHuman(m) then
				local pid = m:GetPlayerID()
				local okd, d = pcall(GetHeroDeaths, pid)
				d = okd and d or 0
				local died = d > (laneState.deaths[pid] or 0)
				laneState.deaths[pid] = d
				local bad = died
				if m:IsAlive() and standingLane(m) ~= nil then
					local en = #m:GetNearbyHeroes(1600, true, BOT_MODE_NONE)
					local al = #m:GetNearbyHeroes(1600, false, BOT_MODE_NONE)
					if en >= al + 1 and en >= 2 then bad = true end
				end
				laneState.pressure[pid] = bad and ((laneState.pressure[pid] or 0) + 1) or math.max(0, (laneState.pressure[pid] or 0) - 1)
			end
		end
	end
	if changed then autoPlan = nil end
	print('[COACH] {"lane_check":' .. math.floor(now) .. ',"seen":"' .. table.concat(parts, ' ') .. '","listener":' .. GetTeam() .. '}')
	return true
end
-- Set a bot's role so it STICKS. The base role lookup (Role.GetPosition) re-reads its own cache
-- (Role.HeroPositions) on every call before the horn and overwrote assignedRole with the bot's
-- default (g1207: ~280 "lane_role" lines per bot before the horn; Dec 5 SS planned 3, played 5).
-- Writing the cache (and the team role table) too makes the plan the value it reads back.
local function setRole(bot, want)
	pcall(function()
		local Role = require(GetScriptDirectory() .. '/FuncLib/systems/role')
		local pid = bot:GetPlayerID()
		if Role.HeroPositions ~= nil and pid ~= nil then Role.HeroPositions[pid] = want end
		local key = (GetTeam() == TEAM_RADIANT) and 'TEAM_RADIANT' or 'TEAM_DIRE'
		for slot, p in ipairs(GetTeamPlayers(GetTeam())) do
			if p == pid and Role.RoleAssignment and Role.RoleAssignment[key] then Role.RoleAssignment[key][slot] = want end
		end
	end)
	if bot.assignedRole ~= want then
		bot.assignedRole = want
		return true
	end
	return false
end
T.SetRoleSticky = setRole
-- v3: true = this bot's planned lane is its game lane, so the game's built-in laning (better at farming than
-- the role-following routine; step-2 test) can take it there. Stand-ins (test "humans") keep the routine.
function T.LaneHandBack(bot)
	if bot == nil or bot:IsNull() or T.IsStandIn(bot) or DotaTime() < 0 or num('lane_handback', 1) <= 0 then return false end
	if num('lanes_fix', 1) > 0 then -- E11 (E9's fix): ask the ENGINE which lane it has; coach/inject.lua replaces bot.GetAssignedLane with the planned lane, so the test below compares the plan with itself
		local el = T.EngineLane(bot)
		if el ~= nil then return el == T.BotLane(bot) end
	end
	local ok, al = pcall(bot.GetAssignedLane, bot)
	return ok and al ~= nil and al == T.BotLane(bot)
end
-- The lane a teammate is laning in, for code that used the game's pick-time lane (GetAssignedLane), which is
-- wrong once the plan moves a bot (g1207b: Beastmaster played mid, its game lane still said top). Used by the
-- role-following laning routine to find the core it shares a lane with (supports leave that core the creeps).
__LT_LANE_OF = function(u)
	if u == nil or u:IsNull() or u:GetTeam() ~= GetTeam() then return nil end
	if actsHuman(u) then local pid = u:GetPlayerID(); return humanLaneOf(pid) or standingLane(u) end
	local ov = __LT_LANE_OVR[u:GetPlayerID()]
	if ov ~= nil then return ov end
	return roleLane(rolePos(u))
end
-- The lane to scroll to before 10:00 when the plan moved this bot off its role's lane, else nil (ability_item_usage_generic.lua). Off with lanes_fix 0.
__LT_SCROLL_LANE = function(bot) return num('lanes_fix', 1) > 0 and DotaTime() < 600 and __LT_LANE_OVR[bot:GetPlayerID()] or nil end
-- The lane a bot is laning in: its override if set, else its role's lane.
function T.BotLane(bot)
	local ov = __LT_LANE_OVR[bot:GetPlayerID()]
	if ov ~= nil then return ov end
	return roleLane(rolePos(bot))
end
-- E11 lanes_fix (2026-12-23, cut from cand_e9). The engine's laning walks to its OWN lane = the table UpdateLaneAssignments
-- (hero_selection.lua) returns, by team slot, and nobody told it the plan. LaneKeep (every laning-mode tick, only on a team with a human)
-- writes the plan into the shared role module; hero_selection.lua returns it to the engine. Off: dial lanes_fix 0.
function T.EngineLane(bot) -- the class method, not the per-bot copy that inject.lua replaces
	local ok, el = pcall(function() return CDOTA_Bot_Script.GetAssignedLane(bot) end)
	if ok and (el == LANE_TOP or el == LANE_MID or el == LANE_BOT) then return el end
	return nil
end
local function laneRow(bot, key, val, now, extra)
	local lane, el, st = T.BotLane(bot), T.EngineLane(bot), standingLane(bot)
	print('[COACH] {"' .. key .. '":' .. val .. ',"hero":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","pos":' .. rolePos(bot) .. ',"plan":"' .. (LANE_WORD[lane] or '?') .. '","engine":"' .. (el and LANE_WORD[el] or '?') ..
		'","now":"' .. (st and LANE_WORD[st] or 'none') .. '","mode":' .. tostring(bot:GetActiveMode()) .. ',"laning":"' .. (bot.__ltLaneHanded and 'engine' or 'ours') .. '"' .. (extra or '') .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
end
function T.LaneKeep(bot)
	if bot == nil or bot:IsNull() or not bot:IsBot() or T.IsStandIn(bot) then return end
	local now = DotaTime()
	if now > num('auto_lanes_until', 600) then return end
	local human = false
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and actsHuman(m) then human = true end end
	if not human then return end -- all-bot teams already lane where their roles say
	local pid, lane = bot:GetPlayerID(), T.BotLane(bot)
	local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
	if okR and type(Role) == 'table' and pid ~= nil then
		Role.__ltLanes = Role.__ltLanes or {}
		Role.__ltLanes[GetTeam()] = Role.__ltLanes[GetTeam()] or {}
		Role.__ltLanes[GetTeam()][pid] = num('lanes_fix', 1) > 0 and num('auto_lanes', 1) > 0 and lane or nil
	end
	if now < 0 then return end
	-- log only from here: plan, engine and place at 0:00 and 1:00, and a bot laning 10 s in another lane than planned (at most every 30 s, until 8:00)
	bot.__ltLaneRow = bot.__ltLaneRow or 0
	if bot.__ltLaneRow == 0 then bot.__ltLaneRow = 1; if now < 20 then laneRow(bot, 'lane_row', 0, now) end end
	if bot.__ltLaneRow == 1 and now >= 60 then bot.__ltLaneRow = 2; if now < 80 then laneRow(bot, 'lane_row', 60, now) end end
	if now > 480 then return end
	local st = standingLane(bot)
	if st == nil or st == lane or bot:GetActiveMode() ~= BOT_MODE_LANING then bot.__ltWrongAt = nil; return end -- in lane, in no lane (dead, base, jungle, river), or another mode is moving it
	local d = GetUnitToLocationDistance(bot, GetLaneFrontLocation(GetTeam(), lane, -500))
	if bot.__ltWrongAt == nil or bot.__ltWrongLane ~= lane then bot.__ltWrongAt, bot.__ltWrongLane, bot.__ltWrongLog, bot.__ltWrongD = now, lane, nil, d end
	local secs = now - bot.__ltWrongAt
	if secs < 10 or now - (bot.__ltWrongLog or -1000) < 30 then return end
	bot.__ltWrongLog = now
	laneRow(bot, 'lane_wrong', math.floor(secs), now, ',"nearer":' .. math.floor(bot.__ltWrongD - d))
end
-- Called once per bot when mode_laning_generic loads: true = this bot lanes with the role-following
-- laning routine (walks to its planned lane, so the plan actually moves it). Only on a team with a human
-- (or the practice stand-in team); all-bot teams keep the game's built-in laning.
-- Why: the game's built-in laning walks to GetAssignedLane(), fixed at hero pick by the pick script,
-- which runs in its own Lua state and never sees this plan (probe 12-07: stand-in with role "mid"
-- walked to its game lane top; supports, which have their own role-driven modes, did follow roles).
function T.RoleLaning(bot)
	if T.IsStandIn(bot) then return true end -- test stand-ins play "human": they always walk their chosen lane
	if num('role_laning', 1) <= 0 then return false end
	local on = false
	for _, pid in ipairs(GetTeamPlayers(GetTeam()) or {}) do if not IsPlayerBot(pid) then on = true end end
	if TEST ~= nil and TEST.stand_in_team == GetTeam() and (type(TEST.stand_ins) == 'table' or TEST.stand_in_slot ~= nil) then on = true end
	if on and bot ~= nil then print('[COACH] {"role_laning":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","listener":' .. GetTeam() .. '}') end
	return on
end

local function inFight(bot)
	if bot:GetActiveMode() == BOT_MODE_RETREAT then return true end
	if bot:GetHealth() < 0.4 * bot:GetMaxHealth() then return true end
	return #bot:GetNearbyHeroes(1200, true, BOT_MODE_NONE) > 0
end
function T.AutoLane(bot)
	if bot == nil or bot:IsNull() or not bot:IsBot() or T.IsStandIn(bot) or num('auto_lanes', 1) <= 0 then return end
	local now = DotaTime()
	if now > num('auto_lanes_until', 600) then if now < 150 then T.ReinstallChat_safe() end return end
	do -- all-bot team: keep the bot script's own lane plan
		local human = false
		for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and actsHuman(m) then human = true end end
		if not human then
			-- 12-17: the coach "positions" dial was ignored on all-bot teams (this early return). Apply the coach's role so
			-- role-driven behaviour (support duties, items, farm priority) follows it. Lanes on an all-bot team still come from
			-- the game's built-in laning (fixed at pick), so this does not move a bot to another lane.
			local fa = __LT_COACH_POS
			local cd = type(fa) == 'table' and fa[GetTeam()] or nil
			local cw = type(cd) == 'table' and cd[string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '')] or nil
			if type(cw) == 'number' and setRole(bot, cw) then
				print('[COACH] {"lane_role":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","pos":' .. cw .. ',"coach":true,"t":' .. math.floor(now) .. ',"listener":' .. GetTeam() .. '}')
			end
			return
		end
	end
	if now < 150 then T.ReinstallChat_safe() end
	pcall(T.AskLanes, bot)
	local name = bot:GetUnitName()
	local pid = bot:GetPlayerID()
	if origPos[name] == nil then
		local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
		local p = nil
		if okR and Role ~= nil and Role.GetPosition ~= nil then local ok2, v = pcall(Role.GetPosition, bot); if ok2 then p = v end end
		origPos[name] = p or 3
	end
	local ticked = false
	do local ok, v = pcall(laneChecks); ticked = ok and v end
	-- "<hero> go somewhere else / leave / move" (g1207c: "viper go somewhere else" at 0:24 did nothing): pick the best
	-- other lane once - an empty lane first, else one with no human (not taking a human core's farm), else the least
	-- crowded - and treat it as a chat order to that lane.
	if __LT_BOT_LEAVE ~= nil and __LT_BOT_LEAVE[name] ~= nil then
		__LT_BOT_LEAVE[name] = nil
		local pre = now < num('lane_role_until', 20)
		local cur = pre and roleLane(rolePos(bot)) or T.BotLane(bot)
		local hum, bts = { [LANE_TOP] = 0, [LANE_MID] = 0, [LANE_BOT] = 0 }, { [LANE_TOP] = 0, [LANE_MID] = 0, [LANE_BOT] = 0 }
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if m ~= nil and not m:IsNull() and m ~= bot then
				if actsHuman(m) then local hl = humanLaneOf(m:GetPlayerID()) or standingLane(m); if hl ~= nil then hum[hl] = hum[hl] + 1 end
				else local bl = pre and roleLane(rolePos(m)) or T.BotLane(m); bts[bl] = bts[bl] + 1 end
			end
		end
		local pick, best = nil, math.huge
		for _, ln in ipairs({ LANE_MID, LANE_TOP, LANE_BOT }) do
			if ln ~= cur then
				local sc = hum[ln] * 10 + bts[ln]
				if sc < best then pick, best = ln, sc end
			end
		end
		if pick ~= nil then
			__LT_BOT_ORDER = __LT_BOT_ORDER or {}
			__LT_BOT_ORDER[name] = LANE_WORD[pick]
			autoPlan = nil; __LT_LANE_FORCE = true
			print('[COACH] {"lane_leave":"' .. string.gsub(name, 'npc_dota_hero_', '') .. '","from":"' .. LANE_WORD[cur] .. '","to":"' .. LANE_WORD[pick] .. '","t":' .. math.floor(now) .. ',"listener":' .. GetTeam() .. '}')
			pcall(function() bot:ActionImmediate_Chat('ok - going ' .. LANE_WORD[pick], false) end)
		end
	end
	local fixedAll = __LT_COACH_POS -- set by the coach file on each read: { [team] = {hero = pos} }
	local data = type(fixedAll) == 'table' and fixedAll[GetTeam()] or nil
	local coachWant = type(data) == 'table' and data[string.gsub(name, 'npc_dota_hero_', '')] or nil
	local early = now < num('lane_role_until', 20)
	if early or type(coachWant) == 'number' then
		local want = coachWant
		if type(want) ~= 'number' then local plan = planLanes(false, {}, {}); want = plan[name] end
		if type(want) ~= 'number' then return end
		if setRole(bot, want) then
			print('[COACH] {"lane_role":"' .. string.gsub(name, 'npc_dota_hero_', '') .. '","pos":' .. want .. ',"t":' .. math.floor(now) .. ',"listener":' .. GetTeam() .. '}')
		end
		pcall(T.AnnounceLane, bot, want)
		return
	end
	-- after 0:20: lanes move, roles stay. Plan on the team check; each bot applies its own move when free.
	if ticked then
		local curLane, curRole = {}, {}
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if m ~= nil and not m:IsNull() and m:IsBot() and not actsHuman(m) then
				curRole[m:GetUnitName()] = rolePos(m); curLane[m:GetUnitName()] = T.BotLane(m)
			end
		end
		if ticked then
			local _, planLane = planLanes(true, curLane, curRole)
			for i = 1, 5 do
				local m = GetTeamMember(i)
				if m ~= nil and not m:IsNull() and m:IsBot() and not actsHuman(m) then
					local n2, p2 = m:GetUnitName(), m:GetPlayerID()
					local to, from = planLane[n2], curLane[n2]
					if to ~= nil and from ~= nil and to ~= from then
						-- the reason, judged from the plan's inputs
						local why = nil
						if (__LT_BOT_ORDER or {})[n2] ~= nil and LANE_NAMES[__LT_BOT_ORDER[n2]] == to then why = 'chat_order' end
						local humansIn = { [LANE_TOP] = 0, [LANE_MID] = 0, [LANE_BOT] = 0 }
						for k = 1, 5 do
							local h = GetTeamMember(k)
							if h ~= nil and not h:IsNull() and actsHuman(h) then
								local hl = humanLaneOf(h:GetPlayerID())
								if hl ~= nil then humansIn[hl] = humansIn[hl] + 1 end
								if (__LT_WITH_ME or {})[h:GetPlayerID()] and hl == to and (curRole[n2] or 5) >= 4 then why = 'with_me' end
							end
						end
						local ourIn = humansIn[to]
						for k, ln in pairs(curLane) do if k ~= n2 and ln == to then ourIn = ourIn + 1 end end
						if why == nil and (curRole[n2] or 5) <= 3 and humansIn[from] > 0 then why = 'yield_to_human' end
						if why == nil and ourIn == 0 then
							local en = 0
							for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do if e ~= nil and not e:IsNull() and e:IsAlive() and standingLane(e) == to then en = en + 1 end end
							why = 'empty_lane' .. (en > 0 and ('_enemy' .. en) or '')
						end
						if why == nil and (curRole[n2] or 5) >= 4 then
							for k2 = 1, 5 do
								local c = GetTeamMember(k2)
								if c ~= nil and not c:IsNull() and c:IsBot() and (laneState.pressure[c:GetPlayerID()] or 0) >= 2 and curLane[c:GetUnitName()] == to then why = 'support_losing_core' end
							end
						end
						if why ~= nil and why ~= 'with_me' and why ~= 'chat_order' and (curRole[n2] or 5) >= 4 and humansIn[from] > 0 then
							local otherBot = false
							for k, ln in pairs(curLane) do if k ~= n2 and ln == from then otherBot = true end end
							if not otherBot then why = nil end -- never leave a human without the lane partner they have
						end
						if why ~= nil then laneState.pending[p2] = { lane = to, why = why, at = now, from = from } end
					end
				end
			end
		end
	end
	local pm = laneState.pending[pid]
	if pm ~= nil then
		if now - pm.at > 30 or T.BotLane(bot) == pm.lane then laneState.pending[pid] = nil
		elseif bot:IsAlive() and not inFight(bot) and (pm.why == 'chat_order' or now - (laneState.lastMove[pid] or -1000) >= num('lane_move_cooldown', 75)) then
			laneState.pending[pid] = nil
			laneState.lastMove[pid] = now
			laneState.switches = laneState.switches + 1
			__LT_LANE_OVR[pid] = pm.lane
			print('[COACH] {"lane_switch":"' .. string.gsub(name, 'npc_dota_hero_', '') .. '","from":"' .. LANE_WORD[pm.from] .. '","to":"' .. LANE_WORD[pm.lane] .. '","why":"' .. pm.why .. '","role":' .. tostring(rolePos(bot)) .. ',"t":' .. math.floor(now) .. ',"n":' .. laneState.switches .. ',"listener":' .. GetTeam() .. '}')
			pcall(function() bot:ActionImmediate_Chat('going ' .. LANE_WORD[pm.lane] .. ((pm.why == 'with_me') and ' with you' or ''), false) end)
		end
	end
end

-- ===================== LANE BUDDY (2026-11-30) =====================
-- Laning with a human: a support bot stays with the human it is laning with (a few
-- steps behind, toward our side) instead of drifting off on its own. Laning phase only.
local laneOfRoleRad = { [1] = LANE_BOT, [5] = LANE_BOT, [2] = LANE_MID, [3] = LANE_TOP, [4] = LANE_TOP }
local laneOfRoleDire = { [1] = LANE_TOP, [5] = LANE_TOP, [2] = LANE_MID, [3] = LANE_BOT, [4] = LANE_BOT }
function T.LaneBuddyDesire(bot)
	if bot == nil or not bot:IsAlive() or num('lane_buddy', 1) <= 0 then return 0 end
	local now = DotaTime()
	if now < 20 or now > num('lane_buddy_until', 600) then return 0 end
	local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
	local pos = (okR and Role and Role.GetPosition) and Role.GetPosition(bot) or 3
	if pos ~= 4 and pos ~= 5 then return 0 end
	if bot:GetHealth() < 0.5 * bot:GetMaxHealth() then return 0 end
	if #bot:GetNearbyHeroes(900, true, BOT_MODE_NONE) > 0 then return 0 end
	local lane = T.BotLane and T.BotLane(bot) or ((GetTeam() == TEAM_RADIANT) and laneOfRoleRad or laneOfRoleDire)[pos] -- dynamic lanes: override-aware
	local front = GetLaneFrontLocation(GetTeam(), lane, 0)
	local buddy, bd = nil, math.huge
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) and actsHuman(m) and GetUnitToLocationDistance(m, front) < 2500 then
			local d = GetUnitToUnitDistance(m, bot)
			if d < bd then buddy, bd = m, d end
		end
	end
	if buddy == nil or bd < 1500 then return 0 end
	if GetUnitToLocationDistance(bot, front) < 2200 then return 0 end -- in its lane: free to spread out, pull, harass
	if now % 120 > 105 or now % 120 < 10 then return 0 end -- rune minutes: rotating for the rune is fine
	local home = GetAncient(GetTeam()):GetLocation()
	local b = buddy:GetLocation()
	local dx, dy = home.x - b.x, home.y - b.y
	local len = math.max(1, math.sqrt(dx * dx + dy * dy))
	return 0.55, b + Vector(dx / len * 350, dy / len * 350, 0)
end

-- Tell the humans where each bot is laning, once the plan settles (and on later changes).
local laneSaid = {}
function T.AnnounceLane(bot, pos)
	if bot == nil or DotaTime() < -20 or DotaTime() > 200 then return end
	local hasHuman = false
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and actsHuman(m) then hasHuman = true end end
	if not hasHuman then return end
	local name = bot:GetUnitName()
	local last = laneSaid[name]
	if last ~= nil and (last.pos == pos or DotaTime() - last.at < 20) then return end
	laneSaid[name] = { pos = pos, at = DotaTime() }
	local lane = ((GetTeam() == TEAM_RADIANT) and laneOfRoleRad or laneOfRoleDire)[pos]
	local ln = (lane == LANE_TOP) and 'top' or ((lane == LANE_MID) and 'mid' or 'bot')
	local job = (pos == 2) and 'mid' or ((pos <= 3) and ('core ' .. ln) or ('support ' .. ln))
	pcall(function() bot:ActionImmediate_Chat('I will play ' .. job, false) end)
end

-- ===================== COUNTER ITEMS (2026-12-02) =====================
-- The bot script buys a fixed list per hero; its own counter-item code is never called.
-- This watches the enemy heroes and the items it has SEEN them carry (what a player can
-- see by clicking them) and puts one counter item at the front of a bot's shopping list.
-- Cores get damage answers (MKB, BKB, Mjollnir), supports get team answers (dust,
-- Spirit Vessel, Pipe, Force Staff). One item per bot at a time, no duplicates per team.
local seenEnemyItems, counterClaim = {}, {}
local EVASION = { npc_dota_hero_phantom_assassin = true, npc_dota_hero_windrunner = true, npc_dota_hero_brewmaster = true }
local INVIS = { npc_dota_hero_riki = true, npc_dota_hero_clinkz = true, npc_dota_hero_bounty_hunter = true,
	npc_dota_hero_nyx_assassin = true, npc_dota_hero_weaver = true, npc_dota_hero_mirana = true }
local ILLUSION = { npc_dota_hero_phantom_lancer = true, npc_dota_hero_chaos_knight = true, npc_dota_hero_terrorblade = true,
	npc_dota_hero_naga_siren = true }
local HEALING = { npc_dota_hero_alchemist = true, npc_dota_hero_huskar = true, npc_dota_hero_necrolyte = true,
	npc_dota_hero_life_stealer = true, npc_dota_hero_skeleton_king = true, npc_dota_hero_abaddon = true,
	npc_dota_hero_oracle = true, npc_dota_hero_witch_doctor = true, npc_dota_hero_dazzle = true }
local MAGIC = { npc_dota_hero_lina = true, npc_dota_hero_lion = true, npc_dota_hero_zuus = true, npc_dota_hero_leshrac = true,
	npc_dota_hero_skywrath_mage = true, npc_dota_hero_tinker = true, npc_dota_hero_pugna = true, npc_dota_hero_queenofpain = true,
	npc_dota_hero_invoker = true, npc_dota_hero_jakiro = true, npc_dota_hero_crystal_maiden = true, npc_dota_hero_shadow_shaman = true,
	npc_dota_hero_witch_doctor = true, npc_dota_hero_snapfire = true, npc_dota_hero_obsidian_destroyer = true, npc_dota_hero_puck = true,
	npc_dota_hero_storm_spirit = true, npc_dota_hero_grimstroke = true, npc_dota_hero_earthshaker = true, npc_dota_hero_venomancer = true }

local function enemySnapshot()
	local heroes = {}
	for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam())) do
		local n = GetSelectedHeroName(pid); if n ~= nil and n ~= '' then heroes[n] = true end
	end
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
		if e ~= nil and not e:IsNull() and e:IsAlive() and not e:IsIllusion() then
			for slot = 0, 5 do
				local it = e:GetItemInSlot(slot)
				if it ~= nil and not it:IsNull() then seenEnemyItems[it:GetName()] = true end
			end
		end
	end
	return heroes
end
local function count(set, heroes) local n = 0; for h in pairs(heroes) do if set[h] then n = n + 1 end end; return n end
-- E12 (from E7): finished items that contain the item on the left (pack item names; Gleipnir = item_gungir): owning one counts as owning the base item
local UPGRADES = { item_orchid = { 'item_bloodthorn' }, item_diffusal_blade = { 'item_disperser' }, item_force_staff = { 'item_hurricane_pike' },
	item_rod_of_atos = { 'item_gungir', 'item_gleipnir' }, item_maelstrom = { 'item_mjollnir', 'item_gungir' }, item_cyclone = { 'item_wind_waker' },
	item_mekansm = { 'item_guardian_greaves' }, item_vladmir = { 'item_wraith_pact' }, item_invis_sword = { 'item_silver_edge' }, item_basher = { 'item_abyssal_blade' },
	item_ancient_janggo = { 'item_boots_of_bearing' }, item_echo_sabre = { 'item_harpoon' }, item_travel_boots = { 'item_travel_boots_2' }, item_urn_of_shadows = { 'item_spirit_vessel' },
	item_blink = { 'item_overwhelming_blink', 'item_swift_blink', 'item_arcane_blink' } }
local function holds(bot, item)
	if bot:FindItemSlot(item) >= 0 then return true end
	for _, up in ipairs(UPGRADES[item] or {}) do if bot:FindItemSlot(up) >= 0 then return true end end
	return false
end
-- E12b: a counter item the shop ticked off while it was still in the stash is his, also while the courier carries it (FindItemSlot does not see the courier)
local function got(bot, item) return (bot.__ltCounterGot or {})[item] == true end
local function owns(bot, item)
	if holds(bot, item) or got(bot, item) then return true end
	local list = bot.purchaseListInReverseOrder
	if type(list) == 'table' then for _, v in ipairs(list) do if v == item then return true end end end
	return false
end

-- Hero-specific answers: { core = items for position 1-3, sup = items for position 4-5 }.
-- Only item names the bot script already knows how to buy.
local HERO_COUNTERS = {
	npc_dota_hero_huskar           = { core = { 'item_heavens_halberd' }, sup = { 'item_spirit_vessel' } },
	npc_dota_hero_phantom_assassin = { core = { 'item_monkey_king_bar', 'item_abyssal_blade' }, sup = { 'item_force_staff' } },
	npc_dota_hero_antimage         = { core = { 'item_abyssal_blade', 'item_orchid' } },
	npc_dota_hero_slark            = { core = { 'item_abyssal_blade', 'item_orchid' } },
	npc_dota_hero_storm_spirit     = { core = { 'item_orchid' }, sup = { 'item_orchid' } },
	npc_dota_hero_puck             = { core = { 'item_orchid' }, sup = { 'item_orchid' } },
	npc_dota_hero_ember_spirit     = { core = { 'item_orchid' } },
	npc_dota_hero_queenofpain      = { core = { 'item_orchid' } },
	npc_dota_hero_tinker           = { core = { 'item_orchid' } },
	npc_dota_hero_faceless_void    = { core = { 'item_sphere' }, sup = { 'item_force_staff' } },
	npc_dota_hero_legion_commander = { core = { 'item_sphere' }, sup = { 'item_force_staff' } },
	npc_dota_hero_doom_bringer     = { core = { 'item_sphere' } },
	npc_dota_hero_bane             = { core = { 'item_sphere' } },
	npc_dota_hero_ursa             = { core = { 'item_heavens_halberd' }, sup = { 'item_force_staff' } },
	npc_dota_hero_troll_warlord    = { core = { 'item_heavens_halberd' }, sup = { 'item_force_staff' } },
	npc_dota_hero_life_stealer     = { core = { 'item_heavens_halberd' }, sup = { 'item_spirit_vessel' } },
	npc_dota_hero_bristleback      = { core = { 'item_silver_edge' }, sup = { 'item_spirit_vessel' } },
	npc_dota_hero_abaddon          = { core = { 'item_silver_edge' }, sup = { 'item_spirit_vessel' } },
	npc_dota_hero_alchemist        = { sup = { 'item_spirit_vessel' } },
	npc_dota_hero_necrolyte        = { sup = { 'item_spirit_vessel' } },
	npc_dota_hero_skeleton_king    = { sup = { 'item_spirit_vessel' } },
	npc_dota_hero_chaos_knight     = { core = { 'item_mjollnir' } },
	npc_dota_hero_phantom_lancer   = { core = { 'item_mjollnir' } },
	npc_dota_hero_naga_siren       = { core = { 'item_mjollnir' } },
	npc_dota_hero_terrorblade      = { core = { 'item_mjollnir' } },
	npc_dota_hero_windrunner       = { core = { 'item_monkey_king_bar' } },
}
-- the enemy heroes doing best (highest level seen), most dangerous first
local function threats(heroes)
	local list = {}
	for h in pairs(heroes) do table.insert(list, { name = h, lv = seenLevel[h] or 0 }) end
	table.sort(list, function(a, b) return a.lv > b.lv end)
	return list
end

-- What kind of hero this bot is, which decides which answers make sense for it.
local function heroKind(bot)
	local name = bot:GetUnitName()
	local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
	local function is(fn) if okR and Role and Role[fn] then local ok, v = pcall(Role[fn], name); return ok and v end return false end
	local pos = rolePos(bot)
	-- the role it is PLAYING decides first; the hero's nature only splits cores
	if pos >= 4 then return 'support' end
	if pos == 3 and is('IsDurable') then return 'tank' end
	if is('IsCarry') then return 'attack' end
	return 'caster'
end
-- answers by enemy hero, per kind of hero buying (cheaper / more urgent first)
local ANSWERS = {
	evasion  = { attack = { 'item_monkey_king_bar' } },
	escape   = { attack = { 'item_orchid', 'item_abyssal_blade' }, caster = { 'item_orchid' }, tank = { 'item_orchid' }, support = { 'item_rod_of_atos' } },
	illusion = { attack = { 'item_mjollnir' }, tank = { 'item_crimson_guard' }, caster = { 'item_shivas_guard' } },
	bigspell = { attack = { 'item_sphere' }, caster = { 'item_sphere' }, tank = { 'item_sphere' }, support = { 'item_force_staff' } },
	rightclick = { attack = { 'item_heavens_halberd' }, tank = { 'item_blade_mail', 'item_crimson_guard' }, caster = { 'item_force_staff' }, support = { 'item_force_staff', 'item_glimmer_cape' } },
	healing  = { support = { 'item_spirit_vessel' }, tank = { 'item_spirit_vessel' } },
	passive  = { attack = { 'item_silver_edge' }, tank = { 'item_spirit_vessel' }, support = { 'item_spirit_vessel' } },
	magic    = { attack = { 'item_black_king_bar' }, tank = { 'item_pipe' }, caster = { 'item_black_king_bar' }, support = { 'item_glimmer_cape' } },
	blink    = { support = { 'item_force_staff' }, caster = { 'item_force_staff' } },
}
local THREAT_TYPE = {
	npc_dota_hero_phantom_assassin = { 'evasion', 'rightclick' }, npc_dota_hero_windrunner = { 'evasion' },
	npc_dota_hero_antimage = { 'escape' }, npc_dota_hero_slark = { 'escape' }, npc_dota_hero_storm_spirit = { 'escape' },
	npc_dota_hero_puck = { 'escape' }, npc_dota_hero_ember_spirit = { 'escape' }, npc_dota_hero_queenofpain = { 'escape' },
	npc_dota_hero_weaver = { 'escape' }, npc_dota_hero_riki = { 'escape' }, npc_dota_hero_tinker = { 'escape' },
	npc_dota_hero_phantom_lancer = { 'illusion' }, npc_dota_hero_chaos_knight = { 'illusion' }, npc_dota_hero_terrorblade = { 'illusion' },
	npc_dota_hero_naga_siren = { 'illusion' },
	npc_dota_hero_faceless_void = { 'bigspell' }, npc_dota_hero_legion_commander = { 'bigspell' }, npc_dota_hero_doom_bringer = { 'bigspell' },
	npc_dota_hero_bane = { 'bigspell' }, npc_dota_hero_lion = { 'bigspell', 'magic' }, npc_dota_hero_shadow_demon = { 'bigspell' },
	npc_dota_hero_ursa = { 'rightclick' }, npc_dota_hero_troll_warlord = { 'rightclick' }, npc_dota_hero_sven = { 'rightclick' },
	npc_dota_hero_drow_ranger = { 'rightclick' }, npc_dota_hero_sniper = { 'rightclick' }, npc_dota_hero_life_stealer = { 'rightclick', 'healing' },
	npc_dota_hero_huskar = { 'rightclick', 'healing' }, npc_dota_hero_alchemist = { 'healing' }, npc_dota_hero_necrolyte = { 'healing', 'magic' },
	npc_dota_hero_skeleton_king = { 'healing', 'rightclick' }, npc_dota_hero_dazzle = { 'healing' }, npc_dota_hero_oracle = { 'healing' },
	npc_dota_hero_bristleback = { 'passive' }, npc_dota_hero_abaddon = { 'passive', 'healing' }, npc_dota_hero_spectre = { 'passive' },
	npc_dota_hero_lina = { 'magic' }, npc_dota_hero_zuus = { 'magic' }, npc_dota_hero_leshrac = { 'magic' }, npc_dota_hero_skywrath_mage = { 'magic' },
	npc_dota_hero_invoker = { 'magic' }, npc_dota_hero_obsidian_destroyer = { 'magic' }, npc_dota_hero_jakiro = { 'magic' },
}
local ITEM_TYPE = { item_butterfly = 'evasion', item_manta = 'illusion', item_satanic = 'healing', item_heart = 'healing',
	item_blink = 'blink', item_overwhelming_blink = 'blink', item_swift_blink = 'blink', item_arcane_blink = 'blink',
	item_daedalus = 'rightclick', item_desolator = 'rightclick', item_bfury = 'rightclick',
	item_invis_sword = 'invis', item_silver_edge = 'invis', item_glimmer_cape = 'invis' }

-- E12, the brake. Core = the bot is PLAYING position 1 to 3 now (rolePos, as heroKind above). First big item = the first item the shop itself
-- finished from the bot's own list that costs 2,250 (a Blink Dagger) or more and is no pair of boots. All three numbers (2,250, 'first', 2 a game) are CHOICES, not derived.
local BOOTS = { item_travel_boots = true, item_travel_boots_2 = true, item_guardian_greaves = true, item_boots_of_bearing = true, item_power_treads = true, item_phase_boots = true, item_arcane_boots = true, item_tranquil_boots = true, item_boots = true }
local function firstBig(bot)
	for it in pairs(bot.__ltFinished or {}) do if not BOOTS[it] and GetItemCost(it) >= 2250 then return it end end
	return nil
end
function T.CounterItems(bot)
	if bot == nil or bot:IsNull() or not bot:IsBot() or num('counter_items', 1) <= 0 then return end
	local now = DotaTime()
	if now < 10 * 60 or (bot.__ltCounterAt or -1000) > now - 10 then return end
	bot.__ltCounterAt = now
	local list = bot.purchaseListInReverseOrder
	if type(list) ~= 'table' then return end
	bot.__ltCounterTries = bot.__ltCounterTries or {}
	local tries = bot.__ltCounterTries
	local short = string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '')
	-- follow up on what we asked for: bought, still queued, or lost (and why)
	if bot.__ltCounterWant ~= nil then
		local w = bot.__ltCounterWant
		local queued = false
		for _, v in ipairs(list) do if v == w then queued = true end end
		local has = holds(bot, w) or got(bot, w) -- also as part of its upgrade, or on its way
		if has then
			bot.__ltCounterGot = bot.__ltCounterGot or {}; bot.__ltCounterGot[w] = true
			print('[COACH] {"counter_bought":"' .. w .. '","hero":"' .. short .. '","t":' .. math.floor(now) .. '}')
			bot.__ltCounterWant = nil
		elseif not queued then
			print('[COACH] {"counter_lost":"' .. w .. '","hero":"' .. short .. '","t":' .. math.floor(now) .. ',"curr":"' .. tostring(bot.currBuyingItemInPurchaseList) .. '","gold":' .. bot:GetGold() .. '}')
			bot.__ltCounterWant = nil
		else
			return -- still waiting for it
		end
	end
	if (bot.__ltCounterLast or -1000) > now - 180 then return end
	-- what the enemy is: heroes in their lineup, ranked by the level we have seen, plus items we have seen on them
	local heroes = enemySnapshot()
	local threats = {}
	for h in pairs(heroes) do for _, k in ipairs(THREAT_TYPE[h] or {}) do threats[k] = (threats[k] or 0) + 1 + (seenLevel[h] or 0) / 10 end end
	for it, k in pairs(ITEM_TYPE) do if seenEnemyItems[it] then threats[k] = (threats[k] or 0) + 1.5 end end
	local magicHeroes = count(MAGIC, heroes)
	if magicHeroes >= 3 then threats.magic = (threats.magic or 0) + magicHeroes end
	local kind = heroKind(bot)
	-- invisible enemies: supports keep a dust (cheap, bought directly)
	if kind == 'support' and ((threats.invis or 0) > 0 or count(INVIS, heroes) > 0) and bot:FindItemSlot('item_dust') < 0 and bot:GetGold() > 250 then
		pcall(function() bot:ActionImmediate_PurchaseItem('item_dust') end)
	end
	local ranked = {}
	for k, v in pairs(threats) do table.insert(ranked, { k = k, v = v }) end
	table.sort(ranked, function(a, b) return a.v > b.v end)
	local team = GetTeam()
	counterClaim[team] = counterClaim[team] or {}
	local teamOnce = { item_spirit_vessel = true, item_pipe = true, item_crimson_guard = true,
		item_force_staff = true, item_glimmer_cape = true, item_rod_of_atos = true } -- one per team is enough
	local want = nil
	for _, r in ipairs(ranked) do
		local opts = ANSWERS[r.k] and ANSWERS[r.k][kind]
		for _, it in ipairs(opts or {}) do
			if want == nil and (tries[it] or 0) < 2 and not owns(bot, it)
				and not (teamOnce[it] and counterClaim[team][it] ~= nil and counterClaim[team][it] ~= short) then
				want = it; break
			end
		end
		if want ~= nil then break end
	end
	if want == nil then return end
	-- counter_core (0): cores ask for nothing at all until their rows of ANSWERS are judged (report/shop-version-review-1224.md); 1 = as below
	-- the brake: a core asks for nothing before its first big item (counter_after_big, 1), and no bot asks more than counter_max (2) times a game
	local n = bot.__ltCounterN or 0
	local held = (kind ~= 'support' and num('counter_core', 0) <= 0 and 'core_off') or (n >= num('counter_max', 2) and 'max') or (kind ~= 'support' and num('counter_after_big', 1) > 0 and firstBig(bot) == nil and 'first_big') or nil
	if held ~= nil then
		if bot.__ltCounterHeld ~= held .. want then
			bot.__ltCounterHeld = held .. want
			print('[COACH] {"counter_held":"' .. want .. '","hero":"' .. short .. '","why":"' .. held .. '","t":' .. math.floor(now) .. ',"curr":"' .. tostring(bot.currBuyingItemInPurchaseList) .. '"}')
		end
		return
	end
	bot.__ltCounterN = n + 1
	if teamOnce[want] then counterClaim[team][want] = short end
	tries[want] = (tries[want] or 0) + 1
	-- put it next in line, but never ahead of an item already half built
	table.insert(list, want)
	bot.__ltCounterWant = want
	bot.__ltCounterLast = now
	print('[COACH] {"counter_item":"' .. want .. '","hero":"' .. short .. '","kind":"' .. kind .. '","t":' .. math.floor(now) .. ',"curr":"' .. tostring(bot.currBuyingItemInPurchaseList) .. '","queue":' .. #list .. '}')
end

-- ===================== STAY WITH THE TEAM (2026-12-04) =====================
-- After laning, a bot should not be alone in the enemy half while enemies are unaccounted
-- for, and when the enemy shows up grouped it should be with its own team.
local function enemiesMissing()
	local n = 0
	for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam())) do
		if IsHeroAlive(pid) then
			local info = GetHeroLastSeenInfo(pid)
			if info == nil or info[1] == nil or (info[1].time_since_seen or 99) > 6 then n = n + 1 end
		end
	end
	return n
end
T.EnemiesMissing = enemiesMissing
local function nearestAllyDist(bot)
	local best = math.huge
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) and m ~= bot then best = math.min(best, GetUnitToUnitDistance(m, bot)) end
	end
	return best
end
local function inTheirHalf(bot)
	local mine, theirs = GetAncient(GetTeam()), GetAncient(GetOpposingTeam())
	if mine == nil or theirs == nil then return false end
	return GetUnitToUnitDistance(bot, theirs) < GetUnitToUnitDistance(bot, mine)
end
-- 1.0 = fine where it is; lower = it is exposed (alone, their half, enemies missing)
local function exposedRaw(bot)
	local miss = enemiesMissing()
	local alone = nearestAllyDist(bot) > 2500
	if alone and inTheirHalf(bot) and miss >= 2 then return 0.2 end
	if alone and miss >= 4 then return 0.5 end
	return 1
end
function T.ExposedFactor(bot)
	if bot == nil or not bot:IsAlive() or DotaTime() < 12 * 60 or num('stay_with_team', 1) <= 0 then return 1 end
	-- hold a "you are exposed" reading for 8 s so farm does not switch on/off at the 2500 line
	local now, h = DotaTime(), bot.__ltExposedHold
	local v = exposedRaw(bot)
	if v < 1 then
		if h == nil or now >= h.untilT or v < h.v then bot.__ltExposedHold = { v = v, untilT = now + 8 } end
		return v
	end
	if h ~= nil and now < h.untilT then return h.v end
	return 1
end
-- Walk back to the team when exposed, or when the enemy is grouped/missing and we are spread out.
-- Supports placing wards late: no solo trips into danger (game 10: enemy Grimstroke died alone warding).
function T.WardGate(bot, desire)
	if desire == nil or desire <= 0 or bot == nil or DotaTime() < 20 * 60 then return desire end
	local f = T.ExposedFactor(bot)
	if nearestAllyDist(bot) > 3000 and enemiesMissing() >= 3 then f = math.min(f, 0.3) end
	return desire * f
end
function T.RegroupDesire(bot)
	if bot == nil or not bot:IsAlive() or DotaTime() < 12 * 60 or num('stay_with_team', 1) <= 0 then return 0 end
	if bot:GetHealth() < 0.4 * bot:GetMaxHealth() then return 0 end
	if #bot:GetNearbyHeroes(1000, true, BOT_MODE_NONE) > 0 then return 0 end
	local sx, sy, n = 0, 0, 0
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) and m ~= bot then local l = m:GetLocation(); sx = sx + l.x; sy = sy + l.y; n = n + 1 end
	end
	if n < 2 then return 0 end
	local center = Vector(sx / n, sy / n, 0)
	local d = GetUnitToLocationDistance(bot, center)
	if d < 2500 then return 0 end
	local miss = enemiesMissing()
	local grouped = 0
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
		if aliveHero(e) and GetUnitToLocationDistance(e, center) < 3500 then grouped = grouped + 1 end
	end
	if T.ExposedFactor(bot) < 1 or grouped >= 3 then -- (not just 'enemies missing': that kept all-bot teams walking instead of farming/pushing)
		return (grouped >= 3) and 0.6 or 0.5, center
	end
	return 0
end

-- ===================== VISION DUTY (2026-12-05) =====================
-- When the team has too few observer wards on the map, a support bot buys more without
-- being told: the position 5 bot first; if it isn't keeping vision up (or there is no
-- position 5 bot), the position 4 bot picks it up. Only supports place wards in this
-- bot script, so the duty goes to support bots.
local wardState = {}
local function ourObserversOnMap()
	local n = 0
	for _, w in pairs(GetUnitList(UNIT_LIST_ALLIED_WARDS)) do
		if w ~= nil and not w:IsNull() and w:IsAlive() and string.find(w:GetUnitName(), 'observer') then n = n + 1 end
	end
	return n
end
local function carriesObserver(m)
	return m ~= nil and not m:IsNull() and (m:FindItemSlot('item_ward_observer') >= 0 or m:FindItemSlot('item_ward_dispenser') >= 0)
end
function T.WardDuty(bot)
	if bot == nil or bot:IsNull() or not bot:IsAlive() or num('ward_duty', 1) <= 0 then return end
	local now = DotaTime()
	if now < 60 or (bot.__ltWardAt or -1000) > now - 5 then return end
	bot.__ltWardAt = now
	local team = GetTeam()
	wardState[team] = wardState[team] or { lacking = nil }
	local st = wardState[team]
	local onMap = ourObserversOnMap()
	local want = (now < 20 * 60) and 2 or 3
	if onMap >= want then st.lacking = nil; return end
	st.lacking = st.lacking or now
	-- the support bots on this team, by position
	local p5, p4 = nil, nil
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) and m:IsBot() then
			local pos = rolePos(m)
			if pos == 5 and p5 == nil then p5 = m elseif pos == 4 and p4 == nil then p4 = m end
		end
	end
	-- somebody already carrying one: give them time to place it
	for i = 1, 5 do local m = GetTeamMember(i); if aliveHero(m) and m:IsBot() and carriesObserver(m) then return end end
	local duty = p5 or p4
	if p5 ~= nil and p4 ~= nil and now - st.lacking > 90 then duty = p4 end -- position 5 hasn't fixed it in 90 s: 4 helps
	if duty ~= bot then return end
	local item = 'item_ward_observer'
	if now - (st.boughtAt or -1000) < 45 then return end -- give the last one time to be placed
	if GetItemStockCount(item) < 1 or bot:GetGold() < GetItemCost(item) then return end
	st.boughtAt = now
	local ok, res = pcall(function() return bot:ActionImmediate_PurchaseItem(item) end)
	print('[COACH] {"ward_buy":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","pos":' .. rolePos(bot) .. ',"on_map":' .. onMap .. ',"t":' .. math.floor(now) .. ',"result":"' .. tostring(res) .. '"}')
end

-- Farming while a teammate nearby is fighting 2+ enemies: farm less (after laning).
function T.FarmDuringFight(bot, desire)
	if desire == nil or desire <= 0 or bot == nil or not bot:IsAlive() or DotaTime() < 8 * 60 then return desire end
	if not healthy(bot) or not fightCare() then return desire end
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) and m ~= bot then
			local d = GetUnitToUnitDistance(m, bot)
			if d > 1500 and d < 5000 and #m:GetNearbyHeroes(1500, true, BOT_MODE_NONE) >= 2 then
				return desire * num('farm_when_humans_fight', 0.7)
			end
		end
	end
	return desire
end

-- Which bot is allowed to press the glyph: the first bot on the team. The original script
-- only let bots glyph on an all-bot team, so on a team with humans nobody ever did.
-- The bot that speaks for the team (coach advice, calls): the first bot on the team.
function T.IsReporter(b)
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() and m:IsBot() then return m == b end
	end
	return false
end

function T.IsGlyphBot(b)
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() and m:IsBot() then return m == b end
	end
	return false
end

-- Glyph for a tower: only with 2+ enemy heroes on it, or 1 and the tower nearly dead.
function T.GlyphWorthIt(building)
	if building == nil then return false end
	local n = 0
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
		if aliveHero(e) and GetUnitToUnitDistance(e, building) < 1000 then n = n + 1 end
	end
	if n >= num('glyph_min_heroes', 2) then return true end
	return n >= 1 and building:GetHealth() < 0.15 * building:GetMaxHealth()
end

-- Press the advantage: right after the enemy team loses 2+ heroes, healthy bots
-- lean toward pushing, mostly the lane closest to where their team is gathered.
-- Fades out once the enemies respawn.
local function enemyDeadCount()
	local n = 0
	for _, pid in pairs(GetTeamPlayers(GetOpposingTeam())) do
		if not IsHeroAlive(pid) then n = n + 1 end
	end
	return n
end

local function teamCenterLane()
	local sx, sy, n = 0, 0, 0
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) then local l = m:GetLocation(); sx = sx + l.x; sy = sy + l.y; n = n + 1 end
	end
	if n < 3 then return nil end
	local c = Vector(sx / n, sy / n, 0)
	local lane, best = nil, math.huge
	for _, ln in ipairs({ LANE_TOP, LANE_MID, LANE_BOT }) do
		local d = dist2(GetLaneFrontLocation(GetTeam(), ln, 0), c)
		if d < best then lane, best = ln, d end
	end
	return lane
end

function T.AdvantageBias(bot, lane, desire)
	if desire == nil or bot == nil or not bot:IsAlive() or DotaTime() < 8 * 60 then return desire end
	if not healthy(bot) then return desire end
	local dead = enemyDeadCount()
	if dead < 2 then return desire end
	local target = teamCenterLane()
	if target == nil then return desire end
	local bonus = ((dead >= 3) and 0.3 or 0.2) * num('press_advantage', 1.0)
	if bonus <= 0 then return desire end
	if lane == target then
		return math.min(math.max(desire + bonus, 0.35), 0.9)
	end
	return math.min(desire + bonus * 0.3, 0.9)
end

-- Weak-opponent proxy (practice games only): TEST.weak_team skips weak_pct % of that team's spell and
-- item decisions, like a slow human. Used to measure how hard our bots punish weaker players.
function T.WeakSkip()
	if TEST == nil or TEST.weak_team == nil or TEST.weak_team ~= GetTeam() then return false end
	return RandomInt(1, 100) <= (TEST.weak_pct or 50)
end
if TEST ~= nil and TEST.weak_team ~= nil and TEST.weak_team == GetTeam() then print('[COACH] {"weak":' .. GetTeam() .. ',"pct":' .. (TEST.weak_pct or 50) .. '}') end
-- A/B test (practice games only): when test_mode sets ab_team, every behavior rule
-- above is switched off for the OTHER team, which then plays as the plain bot pack.
-- Win rate across many games (sides swapped) tells whether our rules make bots stronger.
do
	local ab = TEST and TEST.ab_team
	if ab ~= nil then
		local on = (GetTeam() == ab)
		print('[COACH] {"ab":' .. tostring(GetTeam()) .. ',"rules":"' .. (on and 'ours' or 'plain') .. '"}')
		-- ablation: ab_off = { 'fight', 'macro', 'lane' } switches groups off on OUR team too
		local off = {}
		for _, g in ipairs(TEST.ab_off or {}) do off[g] = true end
		local groups = {
			fight = { 'SiegeRetreat', 'RetreatDial', 'FightRetreat', 'FightAttack', 'DefendOutnumbered', 'FarmDuringFight' },
			macro = { 'GankDial', 'FarmBias', 'RuneGate', 'RoshanGate', 'WardGate', 'PushDials', 'AdvantageBias', 'Sticky', 'CallDesire', 'RegroupDesire', 'ChaseDesire' },
			lane = { 'LaneBias', 'AutoLane', 'LaneBuddyDesire', 'DeferLastHit' } }
		local neutral = {}
		local pass2 = function(bot, d) return d end
		for _, k in ipairs({ 'SiegeRetreat', 'RetreatDial', 'GankDial', 'FarmBias', 'FightRetreat', 'FightAttack',
			'DefendOutnumbered', 'RuneGate', 'RoshanGate', 'WardGate', 'FarmDuringFight' }) do neutral[k] = pass2 end
		neutral.Sticky = function(bot, mode, d) return d end
		for _, k in ipairs({ 'LaneBias', 'PushDials', 'AdvantageBias' }) do neutral[k] = function(bot, lane, d) return d end end
		for _, k in ipairs({ 'FollowDesire', 'CallDesire', 'ChaseDesire', 'LaneBuddyDesire', 'RegroupDesire' }) do neutral[k] = function() return 0, nil end end
		neutral.DeferLastHit = function() return false end
		for _, k in ipairs({ 'AutoLane', 'CounterItems', 'WardDuty', 'StandInAct', 'AskLanes' }) do neutral[k] = function() end end
		if on then
			for g, _ in pairs(off) do for _, k in ipairs(groups[g] or {}) do T[k] = neutral[k] end end
			if next(off) ~= nil then print('[COACH] {"ab_off":"' .. table.concat(TEST.ab_off, ',') .. '"}') end
		end
		if not on then
			for _, k in ipairs({ 'SiegeRetreat', 'RetreatDial', 'GankDial', 'FarmBias', 'FightRetreat', 'FightAttack',
				'DefendOutnumbered', 'RuneGate', 'RoshanGate', 'WardGate', 'FarmDuringFight' }) do T[k] = pass2 end
			T.Sticky = function(bot, mode, d) return d end
			for _, k in ipairs({ 'LaneBias', 'PushDials', 'AdvantageBias' }) do T[k] = function(bot, lane, d) return d end end
			for _, k in ipairs({ 'FollowDesire', 'CallDesire', 'ChaseDesire', 'LaneBuddyDesire', 'RegroupDesire' }) do
				T[k] = function() return 0, nil end end
			T.DeferLastHit = function() return false end
			for _, k in ipairs({ 'AutoLane', 'CounterItems', 'WardDuty', 'StandInAct', 'AskLanes' }) do T[k] = function() end end
		end
	end
end

-- LEAN test switch (12-07, process-review-1207): dial lean per team (test_mode dials; default 0 = champion exactly).
-- lean >= 1 (L1): the coach team-play layer is off - coach_brain makes no plan (no dial changes, no push/group/pick-off/
--   timing/smoke calls) and the rules that act on it pass through: CallDesire, RegroupDesire, ExposedFactor, AdvantageBias,
--   PushDials. lean >= 2 (L2): also the fight/siege rules (the A/B "fight" group: SiegeRetreat, RetreatDial, FightRetreat,
--   FightAttack, DefendOutnumbered, FarmDuringFight) and ChaseDesire. Lanes, chat, items, wards, draft, hero fixes stay.
do
	local lean = num('lean', 0)
	__LT_LEAN = lean
	if lean >= 1 then
		T.CallDesire = function() return 0, nil end
		T.RegroupDesire = function() return 0, nil end
		T.ExposedFactor = function() return 1 end
		T.AdvantageBias = function(bot, lane, d) return d end
		T.PushDials = function(bot, lane, d) return d end
	end
	if lean >= 2 then
		local pass2 = function(bot, d) return d end
		for _, k in ipairs({ 'SiegeRetreat', 'RetreatDial', 'FightRetreat', 'FightAttack', 'DefendOutnumbered', 'FarmDuringFight' }) do T[k] = pass2 end
		T.ChaseDesire = function() return 0 end
	end
	if lean > 0 then print('[COACH] {"lean":' .. lean .. ',"team":' .. GetTeam() .. '}') end
end
-- READ THE ROOM (2026-12-17, family games 1+2): one shared check for errand / solo modes (ward, farm, push, secret shop,
-- rune, team roam). Deaths it targets: Oracle farmed toward visible Viper/WK/Phoenix (g2 26:39-27:06); Oracle and
-- Grimstroke warded / roamed 2,500-3,500 ahead of the humans at 4v5 (g2 30:00-30:16); Oracle kept pushing mid alone after
-- the humans walked away (g2 32:00-32:17); Disruptor secret-shop trip into all five (g1 40:03-40:24).
-- Blocked (desire cut to <= 0.05, so team / retreat modes win) when, after 8:00:
--   A. 2+ visible enemy heroes within 1,800 of the bot or of its destination (skipped for kind 'fight': joining a fight
--      near enemies is the point of team roam; for kind 'defend' only when no ally hero is within 1,500), or
--   B. the bot is 2,500+ from its nearest living ally hero and closer to the enemy ancient than that ally by 1,500+,
--      while our team has fewer heroes alive than theirs, or 2+ enemy heroes are visible within 3,000 of the bot, or the
--      bot is on the enemy half with 3+ living enemy heroes unseen for 5+ s.
-- Dial room_check (default 1; 0 = off). Logs [COACH] {"room_block":...} at most every 15 s per bot.
function T.RoomCheck(bot, d, kind, dest)
	if d == nil or d <= 0.05 or bot == nil or bot:IsNull() or not bot:IsAlive() then return d end
	if num('room_check', 1) <= 0 or DotaTime() < 8 * 60 then return d end
	-- dest: a location, a lane number (its lane front), or 'secret_shop' (the nearer secret shop)
	if dest == 'secret_shop' then
		local s1, s2 = GetShopLocation(GetTeam(), SHOP_SECRET), GetShopLocation(GetTeam(), SHOP_SECRET2)
		dest = (GetUnitToLocationDistance(bot, s1) <= GetUnitToLocationDistance(bot, s2)) and s1 or s2
	elseif type(dest) == 'number' then
		dest = GetLaneFrontLocation(GetTeam(), dest, 0)
	end
	local enemies = {}
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
		if aliveHero(e) and not e:IsIllusion() then table.insert(enemies, e) end
	end
	local why = nil
	if kind ~= 'fight' then
		local nb, nd = 0, 0
		for _, e in ipairs(enemies) do
			if GetUnitToUnitDistance(bot, e) < 1800 then nb = nb + 1 end
			if dest ~= nil and GetUnitToLocationDistance(e, dest) < 1800 then nd = nd + 1 end
		end
		if num('expect_unseen', 0) > 0 and nb < 2 and nd < 2 then -- E5: same test with the enemies we should expect there
			-- only for a spot on the enemy half or near a living enemy tower; our own half stays visible-only
			local ok, n = pcall(T.ExpectedInTheirs, bot, bot:GetLocation(), 1800)
			if ok and n ~= nil and n >= 2 then why = 'expected_near' end
			if why == nil and dest ~= nil then
				ok, n = pcall(T.ExpectedInTheirs, bot, dest, 1800)
				if ok and n ~= nil and n >= 2 then why = 'expected_at_dest' end
			end
		end
		if nb >= 2 then why = 'enemies_near' elseif nd >= 2 then why = 'enemies_at_dest' end
		if why ~= nil and kind == 'defend' then
			-- defending is fine with company: only block a LONE defend (no ally hero within 1,500)
			-- 12-22: never block the defence of our own base (the all-bot team left its ancient undefended at 40:47 in game 1)
			do local okA, anc = pcall(ourAncient)
				if okA and anc ~= nil and not anc:IsNull() and (GetUnitToUnitDistance(bot, anc) < 4500 or (dest ~= nil and GetUnitToLocationDistance(anc, dest) < 4500)) then why = nil end
			end
			for i = 1, 5 do
				local m = GetTeamMember(i)
				if aliveHero(m) and m ~= bot and GetUnitToUnitDistance(bot, m) < 1500 then why = nil; break end
			end
			if why ~= nil then why = 'lone_defend' end
		end
	end
	if why == nil then
		local anc = GetAncient(GetOpposingTeam())
		local near, nearD = nil, math.huge
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if aliveHero(m) and m ~= bot then
				local dd = GetUnitToUnitDistance(bot, m)
				if dd < nearD then near, nearD = m, dd end
			end
		end
		if near ~= nil and anc ~= nil and nearD > 2500
			and GetUnitToUnitDistance(near, anc) - GetUnitToUnitDistance(bot, anc) > 1500 then
			local oursAlive, theirsAlive = 0, 0
			for i = 1, 5 do if aliveHero(GetTeamMember(i)) then oursAlive = oursAlive + 1 end end
			for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam())) do if IsHeroAlive(pid) then theirsAlive = theirsAlive + 1 end end
			local close = 0
			for _, e in ipairs(enemies) do if GetUnitToUnitDistance(bot, e) < 3000 then close = close + 1 end end
			-- enemies we cannot see while on their half: living enemy heroes unseen for 5+ s
			local missing = 0
			if GetUnitToUnitDistance(bot, anc) < GetUnitToUnitDistance(bot, GetAncient(GetTeam())) then
				for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam())) do
					if IsHeroAlive(pid) then
						local info = GetHeroLastSeenInfo(pid)
						if info == nil or info[1] == nil or (info[1].time_since_seen or 99) > 5 then missing = missing + 1 end
					end
				end
			end
			if oursAlive < theirsAlive or close >= 2 or missing >= 3 then why = 'ahead_alone' end
		end
	end
	if why == nil then return d end
	if T.RecWhy ~= nil then T.RecWhy(why) end
	local now = DotaTime()
	if now - (bot.__ltRoomLog or -1000) >= 15 then
		bot.__ltRoomLog = now
		print('[COACH] {"room_block":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","kind":"' .. tostring(kind) .. '","why":"' .. why .. '","t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
	end
	return math.min(d, 0.05)
end

-- FINISH THE TOWER (2026-12-18, hit_not_taken_testpc.md): after a won fight the group reaches the next tower fast, but
-- drifts off it within 30 s (about 2.5 heroes at the first hit, under 1 at +30 s); 71% of misses end with a lone killer
-- dying. Rule, for the front tower (T1-T3) of this push lane, only when the bot is within 1,800 of it, after 10:00:
--   STAY: 3+ of our living heroes within 1,600 of the tower (2+ if the tower is under 50%) and at most 1 visible enemy
--         hero there, bot healthy, and we have at least as many heroes alive as they do -> push desire floor 0.55
--         (0.65 when the tower is under 50%).
--   DON'T LINGER: 1 or fewer of our heroes there, tower at 30%+ HP, T2/T3, and 3+ enemies alive -> push desire capped at
--         0.1, so the lone hero leaves instead of dying under the tower.
-- Defenders (2+ visible enemy heroes near the tower) get no bonus; RoomCheck / retreat rules decide. Uses only what a
-- player sees (tower HP, visible heroes, scoreboard deaths). Dial finish_tower (default 1; 0 = off).
-- Logs [COACH] {"finish":...} at most every 15 s per bot.
local FIN_TOWERS = { [LANE_TOP] = { TOWER_TOP_1, TOWER_TOP_2, TOWER_TOP_3 }, [LANE_MID] = { TOWER_MID_1, TOWER_MID_2, TOWER_MID_3 },
	[LANE_BOT] = { TOWER_BOT_1, TOWER_BOT_2, TOWER_BOT_3 } }
local finLog = {}
function T.FinishTower(bot, lane, desire)
	if desire == nil or bot == nil or not bot:IsAlive() or DotaTime() < 10 * 60 then return desire end
	if num('finish_tower', 1) <= 0 or (__LT_LEAN or 0) >= 1 then return desire end
	if TEST ~= nil and TEST.ab_team ~= nil and TEST.ab_team ~= GetTeam() then return desire end
	local ids = FIN_TOWERS[lane]
	if ids == nil then return desire end
	local tower, tier = nil, 0
	for i, id in ipairs(ids) do
		local t = GetTower(GetOpposingTeam(), id)
		if t ~= nil and not t:IsNull() and t:IsAlive() then tower = t; tier = i; break end
	end
	if tower == nil then return desire end
	local tl = tower:GetLocation()
	if dist2(bot:GetLocation(), tl) > 1800 then return desire end
	local hp = tower:GetHealth() / math.max(tower:GetMaxHealth(), 1)
	local ours = 0
	for _, a in pairs(GetUnitList(UNIT_LIST_ALLIED_HEROES) or {}) do
		if aliveHero(a) and not a:IsIllusion() and dist2(a:GetLocation(), tl) <= 1600 then ours = ours + 1 end
	end
	local defenders = 0
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
		if aliveHero(e) and dist2(e:GetLocation(), tl) <= 1600 then defenders = defenders + 1 end
	end
	if num('expect_unseen', 0) > 0 then -- E5: whole expected defenders (three 'could be anywhere' enemies = one)
		local ok, n = pcall(T.EnemiesExpected, bot, tl, 1600)
		if ok and n ~= nil then defenders = math.max(defenders, math.floor(n)) end
	end
	local theirAlive = #GetTeamPlayers(GetOpposingTeam()) - enemyDeadCount()
	local ourAlive = 0
	for _, pid in pairs(GetTeamPlayers(GetTeam())) do if IsHeroAlive(pid) then ourAlive = ourAlive + 1 end end
	local out, why = desire, nil
	local need = (hp < 0.5) and 2 or 3
	if ours >= need and healthy(bot) and ourAlive >= theirAlive and ((defenders == 0 and hp < num('finish_hp', 0.9)) or (defenders <= 1 and hp < 0.5)) then
		local floor = (hp < 0.5) and 0.65 or 0.55
		out = math.min(math.max(desire + 0.1, floor), 0.85); why = 'stay'
	elseif num('finish_leave', 0) > 0 and ours <= 1 and hp >= 0.3 and tier >= 2 and theirAlive >= 3 then
		out = math.min(desire, 0.1); why = 'leave'
	end
	if why ~= nil and out ~= desire then
		local now = DotaTime()
		local k = bot:GetPlayerID()
		if (finLog[k] or -99) + 15 <= now then
			finLog[k] = now
			print('[COACH] {"finish":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","why":"' .. why .. '","tier":' .. tier ..
				',"hp":' .. math.floor(hp * 100) .. ',"ours":' .. ours .. ',"def":' .. defenders .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
		end
	end
	return out
end

-- ===================== EXIT RULES E3 + E4 (2026-12-18, process/exitrules-design.md, knowledge/96 section e) =====================
-- E3 "lost fight = everyone backs off": pros move 1,500+ further away within 20 s after a lost fight 58% of the time,
--    bots 24%. E4 "don't walk into a lost fight": allies more than 2,500 away walk 1,500+ toward it 17% (pros) vs 36-44%.
-- Lost fight (same shape as the 96 measurement, chained deaths <= 15 s apart within 4,000 of the centre, after 5:00):
--   2+ of our heroes died and at most 1 of theirs, OR one of ours died and the visible enemy heroes within 2,500 of the
--   spot outnumber our living heroes there (or equal numbers and less total HP), with 2+ enemies visible there.
-- Only player-visible facts: our own heroes, visible enemy heroes, the scoreboard (who is dead), last-seen spots.
-- Actions, each behind a dial that defaults OFF (0):
--   exit_backoff (E3): our heroes within 2,500 of the lost fight retreat (retreat desire >= exit_backoff_desire, 0.85;
--     attack x0.3; team roam / push / defend / farm / calls capped) until they are 1,600 further away (and >= 2,600),
--     for up to exit_lost_secs (20) after the last of our deaths; then they don't walk back in until exit_far_secs (25).
--   exit_far_hold (E4): allies more than exit_far_dist (2,500) from the lost fight don't team-roam, push, defend, follow a
--     ping/regroup point or chase into it (target within exit_hold_radius, 2,500) for exit_far_secs (25), and farm on.
--   Human chat calls are always obeyed. Fights within exit_base_radius (3,600) of our ancient: logged, no action.
-- Logging runs with the dials off too (so A and B are measured the same way), from the retreat-mode tick:
--   [COACH] {"exit_lost":...}   once per lost fight: alive counts and HP near the spot, deaths each side, odds.
--   [COACH] {"exit_result":...} 60 s later: in-fight survivors who backed off 1,500+ by +20 s, far allies who walked
--                                1,500+ toward it by +20 s, who arrived (<= 1,200), who died within 60 s.
--   [COACH] {"exit_backoff":...} once per bot per lost fight when E3 acts; {"exit_hold":...} at most every 10 s per bot.
do
	local EXIT = { tick = -1000, pos = {}, alive = {}, ealive = {}, edeaths = {}, fight = nil, n = 0, holdLog = {} }
	local function exitHero(u) return (string.gsub(u:GetUnitName(), 'npc_dota_hero_', '')) end
	local function exitOff() -- lean L2 / A/B plain team: our fight rules are off, so these act nowhere (logging stays)
		if (__LT_LEAN or 0) >= 2 then return true end
		return TEST ~= nil and TEST.ab_team ~= nil and TEST.ab_team ~= GetTeam()
	end
	local function exitBase(loc)
		local anc = GetAncient(GetTeam())
		return anc ~= nil and GetUnitToLocationDistance(anc, loc) < num('exit_base_radius', 3600)
	end
	local function exitSnapshot(center)
		local ours, oursHp, theirs, theirsHp = 0, 0, 0, 0
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if aliveHero(m) and GetUnitToLocationDistance(m, center) <= 2500 then ours = ours + 1; oursHp = oursHp + m:GetHealth() end
		end
		for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
			if aliveHero(e) and not e:IsIllusion() and GetUnitToLocationDistance(e, center) <= 2500 then theirs = theirs + 1; theirsHp = theirsHp + e:GetHealth() end
		end
		return ours, oursHp, theirs, theirsHp
	end
	local function exitFinish(f, cut)
		if f == nil or f.done then return end
		f.done = true
		if not f.lost then return end
		local nIn, nBack, nInDied, nFar, nWalk, nArr, nWalkDied, nFarDied = 0, 0, 0, 0, 0, 0, 0, 0
		for _, r in pairs(f.roster) do
			if r.inFight then
				nIn = nIn + 1
				if r.backed then nBack = nBack + 1 end
				if r.died then nInDied = nInDied + 1 end
			else
				nFar = nFar + 1
				if r.walked then nWalk = nWalk + 1 end
				if r.arrived then nArr = nArr + 1 end
				if r.walked and r.died then nWalkDied = nWalkDied + 1 end
				if r.died then nFarDied = nFarDied + 1 end
			end
		end
		print('[COACH] {"exit_result":' .. f.id .. ',"team":' .. GetTeam() .. ',"t":' .. math.floor(f.lostAt) .. ',"base":' .. tostring(f.base) ..
			',"cancel":' .. tostring(f.cancel == true) .. ',"cut":' .. tostring(cut == true) .. ',"in":' .. nIn .. ',"backed20":' .. nBack ..
			',"in_died60":' .. nInDied .. ',"far":' .. nFar .. ',"walked_in20":' .. nWalk .. ',"arrived20":' .. nArr ..
			',"walkin_died60":' .. nWalkDied .. ',"far_died60":' .. nFarDied .. ',"e3":' .. num('exit_backoff', 1) .. ',"e4":' .. num('exit_far_hold', 0) .. '}')
	end
	local function exitEvaluate(f, now)
		if f == nil or f.lost or f.done or now < num('exit_after', 300) then return end
		local ours, oursHp, theirs, theirsHp = exitSnapshot(f.center)
		local byDeaths = f.ours >= 2 and f.theirs <= 1
		local byOdds = theirs >= 2 and f.theirs < f.ours and (theirs > ours or (theirs == ours and oursHp < theirsHp))
		if not byDeaths and not byOdds then return end
		f.lost, f.lostAt, f.base = true, now, exitBase(f.center)
		f.untilT = now + num('exit_lost_secs', 20)
		f.farUntil = now + num('exit_far_secs', 25)
		local nIn, nFar = 0, 0
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if aliveHero(m) then
				local d = GetUnitToLocationDistance(m, f.center)
				f.roster[m:GetPlayerID()] = { d0 = d, inFight = d <= 2500 }
				if d <= 2500 then nIn = nIn + 1 else nFar = nFar + 1 end
			end
		end
		local odds = -1
		do local okO, o = pcall(T.FightOdds, GetBot(), f.center); if okO and type(o) == 'number' then odds = o end end
		print('[COACH] {"exit_lost":' .. f.id .. ',"team":' .. GetTeam() .. ',"t":' .. math.floor(now) .. ',"why":"' .. (byDeaths and 'deaths' or 'odds') ..
			'","our_deaths":' .. f.ours .. ',"their_deaths":' .. f.theirs .. ',"ours_near":' .. ours .. ',"theirs_near":' .. theirs ..
			',"our_hp":' .. math.floor(oursHp) .. ',"their_hp":' .. math.floor(theirsHp) .. ',"odds":' .. string.format('%.2f', odds) ..
			',"in":' .. nIn .. ',"far":' .. nFar .. ',"base":' .. tostring(f.base) .. ',"x":' .. math.floor(f.center.x) .. ',"y":' .. math.floor(f.center.y) ..
			',"e3":' .. num('exit_backoff', 1) .. ',"e4":' .. num('exit_far_hold', 0) .. '}')
	end
	local function exitOurDeath(loc, now)
		local f = EXIT.fight
		if f ~= nil and not f.done and now - f.lastDeath <= 15 and dist2(loc, f.center) <= 4000 then
			f.ours = f.ours + 1
			f.sx, f.sy, f.n = f.sx + loc.x, f.sy + loc.y, f.n + 1
			f.center = Vector(f.sx / f.n, f.sy / f.n, 0)
			f.lastDeath = now
			if f.lost and not f.cancel then -- another of ours fell: keep everyone backing off / holding
				f.untilT = math.max(f.untilT, now + num('exit_lost_secs', 20))
				f.farUntil = math.max(f.farUntil, now + num('exit_far_secs', 25))
			end
		else
			if f ~= nil and not f.done and f.lost then exitFinish(f, true) end
			EXIT.n = EXIT.n + 1
			f = { id = EXIT.n, ours = 1, theirs = 0, sx = loc.x, sy = loc.y, n = 1, center = Vector(loc.x, loc.y, 0), lastDeath = now,
				roster = {}, act = {}, lost = false }
			for _, ed in ipairs(EXIT.edeaths) do -- their deaths in the 15 s before ours, near here, belong to this fight
				if now - ed.t <= 15 and (ed.loc == nil or dist2(ed.loc, loc) <= 4000) then f.theirs = f.theirs + 1 end
			end
			EXIT.fight = f
		end
		exitEvaluate(f, now)
	end
	local function exitEnemyDeath(pid, now)
		local loc = nil
		pcall(function()
			local info = GetHeroLastSeenInfo(pid)
			if info ~= nil and info[1] ~= nil and info[1].location ~= nil then loc = info[1].location end
		end)
		local keep = {}
		for _, ed in ipairs(EXIT.edeaths) do if now - ed.t <= 20 then table.insert(keep, ed) end end
		table.insert(keep, { t = now, loc = loc })
		EXIT.edeaths = keep
		local f = EXIT.fight
		if f ~= nil and not f.done and now - f.lastDeath <= 15 and (loc == nil or dist2(loc, f.center) <= 4000) then
			f.theirs = f.theirs + 1
			if f.lost and not f.cancel and f.theirs >= f.ours then -- traded back even: not a lost fight any more
				f.cancel = true
				f.untilT, f.farUntil = math.min(f.untilT, now), math.min(f.farUntil, now)
				print('[COACH] {"exit_cancel":' .. f.id .. ',"team":' .. GetTeam() .. ',"t":' .. math.floor(now) .. ',"our_deaths":' .. f.ours .. ',"their_deaths":' .. f.theirs .. '}')
			end
		end
	end
	-- Team tick (module state is shared by the team's bots; runs at most every 0.5 s from any living bot's retreat mode).
	function T.ExitTick(bot)
		local now = DotaTime()
		if now - EXIT.tick < 0.5 then return end
		EXIT.tick = now
		if now < 0 then return end
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if m ~= nil and not m:IsNull() then
				local pid = m:GetPlayerID()
				local alive = m:IsAlive()
				if alive then EXIT.pos[pid] = m:GetLocation()
				elseif EXIT.alive[pid] == true and EXIT.pos[pid] ~= nil then exitOurDeath(EXIT.pos[pid], now) end
				EXIT.alive[pid] = alive
			end
		end
		for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam()) or {}) do
			local alive = IsHeroAlive(pid)
			if EXIT.ealive[pid] == true and not alive then exitEnemyDeath(pid, now) end
			EXIT.ealive[pid] = alive
		end
		local f = EXIT.fight
		if f ~= nil and f.lost and not f.done then
			local el = now - f.lostAt
			for i = 1, 5 do
				local m = GetTeamMember(i)
				if m ~= nil and not m:IsNull() then
					local r = f.roster[m:GetPlayerID()]
					if r ~= nil and not r.died then
						if m:IsAlive() then
							if el <= 20 then
								local d = GetUnitToLocationDistance(m, f.center)
								if r.inFight then
									if d >= r.d0 + 1500 then r.backed = true end
								else
									if r.d0 - d >= 1500 then r.walked = true end
									if d <= 1200 then r.arrived = true end
								end
							end
						elseif el <= 60 then r.died = true end
					end
				end
			end
			if el > 60 then exitFinish(f, false) end
		end
	end
	local function exitActive(f, now, key)
		return f ~= nil and f.lost and not f.cancel and not f.done and not f.base and f[key] ~= nil and now < f[key]
	end
	-- E3: is this bot one of those in the lost fight that should be backing off right now?
	function T.ExitBackoffOn(bot)
		if num('exit_backoff', 1) <= 0 or exitOff() then return false end
		if bot == nil or bot:IsNull() or not bot:IsAlive() or T.IsStandIn(bot) then return false end
		local f, now = EXIT.fight, DotaTime()
		if not exitActive(f, now, 'untilT') then return false end
		local pid = bot:GetPlayerID()
		local d = GetUnitToLocationDistance(bot, f.center)
		local a = f.act[pid]
		if a == nil then
			if d > 2500 then return false end
			a = { d0 = d }
			f.act[pid] = a
		end
		if a.out then return false end
		if d >= math.max(a.d0 + 1600, 2600) then a.out = true; return false end
		if not a.logged then
			a.logged = true
			print('[COACH] {"exit_backoff":"' .. exitHero(bot) .. '","fight":' .. f.id .. ',"team":' .. GetTeam() .. ',"t":' .. math.floor(now) ..
				',"dist":' .. math.floor(d) .. ',"hp":' .. math.floor(100 * bot:GetHealth() / math.max(1, bot:GetMaxHealth())) .. '}')
		end
		return true
	end
	-- E4 (and E3's "don't walk back in"): should this bot stay out of a trip whose target is loc?
	local function exitHold(bot, loc, kind)
		if bot == nil or bot:IsNull() or not bot:IsAlive() or loc == nil or exitOff() or T.IsStandIn(bot) then return false end
		local f, now = EXIT.fight, DotaTime()
		if not exitActive(f, now, 'farUntil') then return false end
		if dist2(loc, f.center) > num('exit_hold_radius', 2500) then return false end
		local pid = bot:GetPlayerID()
		local d = GetUnitToLocationDistance(bot, f.center)
		local a = f.act[pid]
		local why = nil
		if a ~= nil then
			if a.out and num('exit_backoff', 1) > 0 then why = 'backed_off' end
		elseif num('exit_far_hold', 0) > 0 and d > num('exit_far_dist', 2500) then
			why = 'far'
		end
		if why == nil then return false end
		if now - (EXIT.holdLog[pid] or -1000) >= 10 then
			EXIT.holdLog[pid] = now
			local odds = -1
			do local okO, o = pcall(T.FightOdds, bot, f.center); if okO and type(o) == 'number' then odds = o end end
			local ours, _, theirs = exitSnapshot(f.center)
			print('[COACH] {"exit_hold":"' .. exitHero(bot) .. '","fight":' .. f.id .. ',"team":' .. GetTeam() .. ',"t":' .. math.floor(now) ..
				',"kind":"' .. tostring(kind) .. '","why":"' .. why .. '","dist":' .. math.floor(d) .. ',"odds":' .. string.format('%.2f', odds) ..
				',"ours_near":' .. ours .. ',"theirs_near":' .. theirs .. '}')
		end
		return true
	end
	T.ExitHold = exitHold
	local function backingOff(bot) local ok, on = pcall(T.ExitBackoffOn, bot); return ok and on == true end
	local function holding(bot, loc, kind) local ok, h = pcall(exitHold, bot, loc, kind); return ok and h == true end
	-- Wrappers. The mode files look these up on the module at every call, so wrapping here reaches them. Placed after
	-- the A/B and lean switches, so they wrap whatever those left in place.
	local baseRetreat = T.RetreatDial
	T.RetreatDial = function(bot, desire)
		do local ok, err = pcall(T.ExitTick, bot)
			if not ok and not EXIT.err then EXIT.err = true; print('[COACH] {"lt_error":"exit","msg":"' .. string.gsub(tostring(err), '"', "'") .. '"}') end end
		local v = baseRetreat(bot, desire)
		if v == nil then return v end
		if backingOff(bot) then T.MarkBy(bot, BOT_MODE_RETREAT, 'ExitBackoff'); return math.max(v, num('exit_backoff_desire', 0.85)) end
		return v
	end
	local baseAttack = T.FightAttack
	T.FightAttack = function(bot, desire)
		local v = baseAttack(bot, desire)
		if v ~= nil and v > 0 and backingOff(bot) then return v * 0.3 end
		return v
	end
	local baseRoom = T.RoomCheck
	T.RoomCheck = function(bot, d, kind, dest)
		local v = baseRoom(bot, d, kind, dest)
		if v == nil or v <= 0.05 then return v end
		if backingOff(bot) then if T.RecWhy ~= nil then T.RecWhy('lost_fight') end return 0.05 end
		if kind == 'fight' or kind == 'push' or kind == 'defend' then
			local loc = nil
			if kind == 'fight' then -- team roam: its target if it has one, else assume it heads for the fight
				pcall(function()
					local tgt = bot:GetTarget()
					if tgt ~= nil and not tgt:IsNull() then loc = tgt:GetLocation() end
				end)
				if loc == nil and EXIT.fight ~= nil then loc = EXIT.fight.center end
			elseif type(dest) == 'number' then
				pcall(function() loc = GetLaneFrontLocation(GetTeam(), dest, 0) end)
			elseif dest ~= nil and type(dest) ~= 'string' then
				loc = dest
			end
			if loc ~= nil and holding(bot, loc, kind) then if T.RecWhy ~= nil then T.RecWhy('lost_fight_there') end return math.min(v, 0.05) end
		end
		return v
	end
	local baseCall = T.CallDesire
	T.CallDesire = function(bot)
		local d, c = baseCall(bot)
		if d ~= nil and d > 0 and c ~= nil and c.src ~= 'chat' and not c.noMove and c.where ~= nil then
			if backingOff(bot) or holding(bot, c.where, 'call') then return 0, c end
		end
		return d, c
	end
	local baseRegroup = T.RegroupDesire
	T.RegroupDesire = function(bot)
		local d, p = baseRegroup(bot)
		if d ~= nil and d > 0 and p ~= nil and (backingOff(bot) or holding(bot, p, 'regroup')) then return 0 end
		return d, p
	end
	local baseFollow = T.FollowDesire
	T.FollowDesire = function(bot)
		local d, p = baseFollow(bot)
		if d ~= nil and d > 0 and p ~= nil and (backingOff(bot) or holding(bot, p, 'follow')) then return 0 end
		return d, p
	end
	local baseChase = T.ChaseDesire
	T.ChaseDesire = function(bot)
		local d, p = baseChase(bot)
		if d ~= nil and d > 0 and p ~= nil and (backingOff(bot) or holding(bot, p, 'chase')) then return 0 end
		return d, p
	end
	-- FarmDuringFight cuts farming while a teammate 1,500-5,000 away fights 2+ enemies, which pulls far bots toward
	-- fights. While E4 holds a far bot back from a lost fight, it farms on instead.
	local baseFDF = T.FarmDuringFight
	T.FarmDuringFight = function(bot, desire)
		if desire ~= nil and desire > 0 and num('exit_far_hold', 0) > 0 and not exitOff() and bot ~= nil and not bot:IsNull() and bot:IsAlive() then
			local f, now = EXIT.fight, DotaTime()
			if exitActive(f, now, 'farUntil') and f.act[bot:GetPlayerID()] == nil and GetUnitToLocationDistance(bot, f.center) > num('exit_far_dist', 2500) then
				return desire
			end
		end
		return baseFDF(bot, desire)
	end
end

-- ===================== E5: EXPECT UNSEEN ENEMIES + TOWER ZONE (2026-12-22, UNTESTED) =====================
-- "If you saw them and then lost sight of them, expect them to still be in that area." Both rules default OFF.
-- expect_unseen: FightOdds (their side), RoomCheck and FinishTower also count T.EnemiesExpected (edits up there).
-- tower_zone: within 900 of a living enemy tower with 1+ expected enemy hero within 1,600 of it, the bot stays only if
--   our living heroes within 1,300 (itself included) minus the expected enemies is 1+ (tower_zone_edge), the tower is not
--   shooting it, and a friendly lane creep is within 900 of the tower. Exception: tower under 30% (tower_zone_finish_hp) and
--   an edge of 0+ (tower_zone_finish_edge). From 10:00 on (tower_zone_after). A human's chat call wins only if that human is
--   within 1,500 of the tower.
-- Leaving = OUR walk, not the engine's: the assemble mode (its Think is our script) goes straight to a point 1,250 from the
--   tower, bent toward home, until the bot is 1,100 away. The retreat mode has no script Think, so there the engine walks the
--   bot home its own slow way; giving it one would replace that for every ordinary retreat. While leaving, retreat is
--   held just below assemble and the pack's IsRetreating() says true, so escape spells and items still work.
-- Keep-out: for tower_zone_off_secs (6) after an exit, being within 1,000 of the same tower without a clear reason to stay
--   (edge of tower_zone_edge + 1 and creeps) starts the exit again at once, why = "keep_out".
-- The engine's own attack desire cannot be read or scaled for most heroes (mode_attack_generic has a script GetDesire for
--   nine heroes only), so an exit works only if tower_zone_desire (0.96, 1.0 with Sticky once active) beats it: see "led".
-- Logs: [COACH] {"tower_zone":...} one per exit when on ("on":1); one per visit (until 1,100 away) when off ("on":0).
--   [COACH] {"tower_zone_end":...} when an exit ends: secs, dist at release, ok = 1,100+ reached, led = % of ticks our exit
--   mode was really the active mode, why = out / dead / released (tower fell, 12 s limit, dial off) / human_call.
do
	local deadAt, pollAt = {}, -1000
	local rowsAt, rows = nil, {}
	local function pollDeaths(now)
		if now - pollAt < 0.5 then return end
		pollAt = now
		for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam()) or {}) do if not IsHeroAlive(pid) then deadAt[pid] = now end end
	end
	-- one row per LIVING enemy hero: where we see it now, or where it was last seen and how long ago
	local function enemyRows()
		local now = DotaTime()
		if rowsAt == now then return rows end
		pollDeaths(now)
		local seen = {}
		for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
			if aliveHero(e) and not e:IsIllusion() then
				local pid = e:GetPlayerID()
				seen[pid] = seen[pid] or {}
				table.insert(seen[pid], e:GetLocation())
			end
		end
		local out, anc = {}, GetAncient(GetOpposingTeam())
		for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam()) or {}) do
			if IsHeroAlive(pid) then
				local r = { pid = pid, seen = seen[pid] }
				if r.seen == nil then
					local info = GetHeroLastSeenInfo(pid)
					if info ~= nil and info[1] ~= nil and info[1].location ~= nil then
						r.loc, r.ago = info[1].location, info[1].time_since_seen or 99
					end
					local d = deadAt[pid]
					if d ~= nil and anc ~= nil and (r.ago == nil or r.ago > now - d) then -- not seen since it died: it came back at its base
						r.loc, r.ago = anc:GetLocation(), now - d
					end
				end
				table.insert(out, r)
			end
		end
		rowsAt, rows = now, out
		return out
	end
	-- Returns expected enemy heroes within radius of loc, then: how many of those are visible, the unseen part, and the
	-- unseen part's fight power (level + 3, full health assumed). Only sightings, the scoreboard and walking speed.
	function T.EnemiesExpected(bot, loc, radius)
		local reach, far = num('expect_reach_secs', 8), num('expect_far_weight', 0.34)
		local stale = num('expect_stale_secs', 20) -- a sighting older than this counts only the far weight; 0 = never expires
		local vis, unseen, pow = 0, 0, 0
		for _, r in ipairs(enemyRows()) do
			if r.seen ~= nil then
				for _, l in ipairs(r.seen) do if dist2(l, loc) <= radius then vis = vis + 1; break end end
			else
				local w = far -- never seen
				if r.loc ~= nil then
					local d = dist2(r.loc, loc)
					if d <= radius + 350 * math.min(r.ago, reach) then w = (stale > 0 and r.ago > stale) and far or 1
					elseif d > radius + 350 * r.ago then w = 0 end -- could not have walked here yet
				end
				if w > 0 then
					local ok, lv = pcall(GetHeroLevel, r.pid)
					if not ok or type(lv) ~= 'number' then lv = bot:GetLevel() end
					unseen, pow = unseen + w, pow + w * (lv + 3)
				end
			end
		end
		return vis + unseen, vis, unseen, pow
	end
	-- The same count for the errand gate: 0 unless loc is on the enemy half or within 1,600 of a living enemy tower.
	function T.ExpectedInTheirs(bot, loc, radius)
		local mine, theirs = GetAncient(GetTeam()), GetAncient(GetOpposingTeam())
		local deep = mine ~= nil and theirs ~= nil and GetUnitToLocationDistance(theirs, loc) < GetUnitToLocationDistance(mine, loc)
		if not deep then
			for _, t in pairs(GetUnitList(UNIT_LIST_ENEMY_BUILDINGS) or {}) do
				if t ~= nil and not t:IsNull() and t:IsAlive() and t:IsTower() and GetUnitToLocationDistance(t, loc) <= 1600 then deep = true; break end
			end
		end
		if not deep then return 0 end
		return (T.EnemiesExpected(bot, loc, radius))
	end

	local function zoneOff() -- lean L2 / A/B plain team: acts nowhere (logging stays), like the exit rules
		if (__LT_LEAN or 0) >= 2 then return true end
		return TEST ~= nil and TEST.ab_team ~= nil and TEST.ab_team ~= GetTeam()
	end
	-- our living heroes within 1,300 of the bot, expected and visible enemies at the tower, tower HP share
	local function zoneCount(bot, tower)
		local exp, vis = T.EnemiesExpected(bot, tower:GetLocation(), 1600)
		local ours = 0
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if aliveHero(m) and GetUnitToUnitDistance(m, bot) <= 1300 then ours = ours + 1 end
		end
		return ours, exp, vis, tower:GetHealth() / math.max(1, tower:GetMaxHealth())
	end
	local function creepsUp(bot, tower)
		for _, c in pairs(bot:GetNearbyLaneCreeps(1600, false) or {}) do
			if c ~= nil and not c:IsNull() and c:IsAlive() and GetUnitToUnitDistance(c, tower) <= 900 then return true end
		end
		return false
	end
	-- Why the bot should not be under this tower (nil = fine to stay), then the zoneCount numbers.
	-- Edge and finish defaults tuned 12-22 on 60 pro + 5 family games (bench/review/tower_tune.py).
	local function zoneWhy(bot, tower)
		local ours, exp, vis, thp = zoneCount(bot, tower)
		if exp < 1 then return nil end
		if thp < num('tower_zone_finish_hp', 0.30) and ours - exp >= num('tower_zone_finish_edge', 0) then return nil end
		if ours - exp < num('tower_zone_edge', 1) then return 'edge', ours, exp, vis, thp end
		local ok, tgt = pcall(tower.GetAttackTarget, tower)
		if ok and tgt == bot then return 'aggro', ours, exp, vis, thp end
		if creepsUp(bot, tower) then return nil end
		return 'no_creep', ours, exp, vis, thp
	end
	-- Just left this tower: coming back needs a clearly better picture than staying did.
	local function keepOut(bot, tower)
		local ours, exp, vis, thp = zoneCount(bot, tower)
		if exp < 1 then return nil end -- nobody expected there any more
		if ours - exp >= num('tower_zone_edge', 1) + 1 and creepsUp(bot, tower) then return nil end
		return 'keep_out', ours, exp, vis, thp
	end
	-- Where to walk: 1,250 from the tower, cheapest of 17 directions by walk + half the way on to home (nearest living tower
	-- of ours, else our ancient) + how much closer to the tower the walk would pass. Never closer to their ancient than
	-- the bot is now, never within 900 of another living enemy tower, and passable ground.
	local function zoneExitPoint(bot, tower)
		local tl, bl = tower:GetLocation(), bot:GetLocation()
		local their, home = GetAncient(GetOpposingTeam()):GetLocation(), ourAncient():GetLocation()
		local homeD, others = dist2(bl, home), {}
		for _, t in pairs(GetUnitList(UNIT_LIST_ALLIED_BUILDINGS) or {}) do
			if t ~= nil and not t:IsNull() and t:IsAlive() and t:IsTower() then
				local l = t:GetLocation(); local d = dist2(bl, l)
				if d < homeD then home, homeD = l, d end
			end
		end
		for _, t in pairs(GetUnitList(UNIT_LIST_ENEMY_BUILDINGS) or {}) do
			if t ~= nil and not t:IsNull() and t:IsAlive() and t:IsTower() and dist2(t:GetLocation(), tl) > 50 then table.insert(others, t:GetLocation()) end
		end
		local deep, near = dist2(bl, their), dist2(bl, tl)
		local best, bestCost = nil, math.huge
		local function try(ux, uy)
			local p = Vector(tl.x + ux * 1250, tl.y + uy * 1250, 0)
			if dist2(p, their) < deep then return end
			for _, o in ipairs(others) do if dist2(p, o) <= 900 then return end end
			local ok, pass = pcall(IsLocationPassable, p)
			if ok and pass == false then return end
			local walk = dist2(p, bl)
			local k = math.max(0, math.min(1, ((tl.x - bl.x) * (p.x - bl.x) + (tl.y - bl.y) * (p.y - bl.y)) / math.max(1, walk * walk)))
			local pass2 = dist2(tl, { x = bl.x + k * (p.x - bl.x), y = bl.y + k * (p.y - bl.y) })
			local cost = walk + 0.5 * dist2(p, home) + (near - pass2)
			if cost < bestCost then best, bestCost = p, cost end
		end
		if near > 50 then try((bl.x - tl.x) / near, (bl.y - tl.y) / near) end -- straight away from the tower
		for i = 0, 15 do try(math.cos(i * math.pi / 8), math.sin(i * math.pi / 8)) end
		if best == nil then -- nothing fits: straight away from their ancient
			local d = math.max(1, dist2(tl, their))
			best = Vector(tl.x + (tl.x - their.x) / d * 1250, tl.y + (tl.y - their.y) / d * 1250, 0)
		end
		return best
	end
	-- While a bot is leaving, the pack's own IsRetreating() must say yes (blinks, force staff, heals), though the mode is assemble.
	local patched = false
	local function patchRetreating()
		if patched then return end
		patched = true
		local ok, J = pcall(require, GetScriptDirectory() .. '/FuncLib/func_utils')
		if not ok or type(J) ~= 'table' or type(J.IsRetreating) ~= 'function' then print('[COACH] {"lt_error":"tower_zone","msg":"IsRetreating not patched"}'); return end
		local orig = J.IsRetreating
		J.IsRetreating = function(c)
			local r = orig(c)
			if not r and c ~= nil and c.__ltZoneX ~= nil then return true end
			return r
		end
	end
	local function heroShort(bot) return (string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '')) end
	local function unitUp(u) return u ~= nil and not u:IsNull() and u:IsAlive() end
	-- A human typed a call and stands at this tower himself: his call wins ("back" / "care" never keeps a bot there).
	local function humanCallsHere(tower)
		local c = chatCall
		if c == nil or c.noMove or c.pid == nil or DotaTime() >= c.expires or T.Caution() then return false end
		local h = heroOfPlayer(c.pid)
		return aliveHero(h) and GetUnitToUnitDistance(h, tower) <= 1500
	end
	local function zoneEnd(bot, why, now)
		local z = bot.__ltZoneX
		bot.__ltZone, bot.__ltZoneX = nil, nil
		bot.__ltZoneOff = now + num('tower_zone_off_secs', 6) -- RoomCheck: don't push straight back in
		if why ~= 'dead' then bot.__ltZoneKeep = { tower = z.tower, untilT = bot.__ltZoneOff } end
		local t1 = (why == 'dead') and z.last or now
		print('[COACH] {"tower_zone_end":"' .. heroShort(bot) .. '","why":"' .. why .. '","secs":' .. string.format('%.1f', t1 - z.t0) .. ',"dist":' .. math.floor(z.dist) ..
			',"ok":' .. ((z.dist >= 1100) and 1 or 0) .. ',"start_why":"' .. z.why .. '","start_dist":' .. math.floor(z.dist0) ..
			',"exit_mode":' .. tostring(z.mode) .. ',"led":' .. math.floor(100 * z.led / math.max(1, z.ticks)) .. ',"t":' .. math.floor(t1) .. ',"team":' .. GetTeam() .. '}')
	end
	-- Is this bot leaving a tower right now? Decided on the retreat-mode tick. bot.__ltZone = the tower, bot.__ltZoneX = the exit.
	function T.TowerZone(bot)
		if bot == nil or bot:IsNull() then return false end
		local now = DotaTime()
		pollDeaths(now)
		local on = num('tower_zone', 0) > 0 and not zoneOff()
		local z = bot.__ltZoneX
		if z ~= nil then
			-- the death count also catches a bot that died and is only asked again after it respawned
			local okD, deaths = pcall(GetHeroDeaths, bot:GetPlayerID())
			if not bot:IsAlive() or (okD and deaths ~= z.deaths) then zoneEnd(bot, 'dead', now); return false end
			local up = unitUp(z.tower)
			if up then z.dist = GetUnitToUnitDistance(bot, z.tower) end
			z.last, z.ticks = now, z.ticks + 1
			if bot:GetActiveMode() == z.mode then z.led = z.led + 1 end
			if up and z.dist >= 1100 then zoneEnd(bot, 'out', now)
			elseif not up or not on or now - z.t0 > num('tower_zone_max_secs', 12) then zoneEnd(bot, 'released', now)
			elseif humanCallsHere(z.tower) then zoneEnd(bot, 'human_call', now)
			else return true end
			return false
		end
		if not bot:IsAlive() or T.IsStandIn(bot) then bot.__ltZoneVisit = nil; return false end
		local seen = bot.__ltZoneVisit -- dial off: one line per visit
		if seen ~= nil then
			if unitUp(seen) and GetUnitToUnitDistance(bot, seen) < 1100 then return false end
			bot.__ltZoneVisit = nil
		end
		if now < num('tower_zone_after', 600) then return false end
		local anc = ourAncient()
		if anc ~= nil and GetUnitToUnitDistance(bot, anc) < num('exit_base_radius', 3600) then return false end -- our own base
		local tower, why, ours, exp, vis, thp
		local keep = bot.__ltZoneKeep
		if keep ~= nil then
			if now >= keep.untilT or not unitUp(keep.tower) then bot.__ltZoneKeep = nil
			elseif on and GetUnitToUnitDistance(bot, keep.tower) < 1000 then
				tower = keep.tower
				why, ours, exp, vis, thp = keepOut(bot, tower)
			end
		end
		if why == nil then
			tower = (bot:GetNearbyTowers(900, true) or {})[1]
			if not unitUp(tower) then return false end
			why, ours, exp, vis, thp = zoneWhy(bot, tower)
		end
		if why == nil or (on and humanCallsHere(tower)) then return false end
		local p, d = zoneExitPoint(bot, tower), GetUnitToUnitDistance(bot, tower)
		-- assemble, if its script is running for this bot; else the old way (engine walk home in retreat mode)
		local mode = (now - (bot.__ltZonePoll or -1000) < 1) and BOT_MODE_ASSEMBLE or BOT_MODE_RETREAT
		print('[COACH] {"tower_zone":"' .. heroShort(bot) .. '","why":"' .. why .. '","ours":' .. ours ..
			',"exp":' .. string.format('%.2f', exp) .. ',"vis":' .. vis .. ',"tower_hp":' .. math.floor(100 * thp) .. ',"mode":' .. tostring(bot:GetActiveMode()) ..
			',"dist":' .. math.floor(d) .. ',"exit_x":' .. math.floor(p.x) .. ',"exit_y":' .. math.floor(p.y) .. ',"exit_mode":' .. tostring(mode) ..
			',"hp":' .. math.floor(100 * bot:GetHealth() / math.max(1, bot:GetMaxHealth())) ..
			',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. ',"on":' .. (on and 1 or 0) .. '}')
		if not on then bot.__ltZoneVisit = tower; return false end
		patchRetreating()
		local okD, deaths = pcall(GetHeroDeaths, bot:GetPlayerID())
		bot.__ltZone = tower
		bot.__ltZoneX = { tower = tower, point = p, mode = mode, why = why, t0 = now, last = now, dist0 = d, dist = d, ticks = 0, led = 0, deaths = okD and deaths or nil }
		return true
	end
	-- For mode_assemble_generic: the desire to run the exit (0 = no exit), and the walk itself (true = handled this tick).
	function T.ZoneDesire(bot)
		bot.__ltZonePoll = DotaTime()
		local z = bot.__ltZoneX
		if z == nil or z.mode ~= BOT_MODE_ASSEMBLE or not bot:IsAlive() then return 0 end
		T.MarkBy(bot, BOT_MODE_ASSEMBLE, 'TowerZone')
		return num('tower_zone_desire', 0.96)
	end
	function T.ZoneThink(bot)
		local z = bot.__ltZoneX
		if z == nil or z.mode ~= BOT_MODE_ASSEMBLE then return false end
		if bot:IsCastingAbility() or bot:IsUsingAbility() or bot:IsChanneling() then return true end -- let a spell or a TP finish
		bot:Action_MoveToLocation(z.point)
		return true
	end
	local baseRetreat5 = T.RetreatDial
	T.RetreatDial = function(bot, desire)
		local v = baseRetreat5(bot, desire)
		local ok, leave = pcall(T.TowerZone, bot)
		if not ok then
			bot.__ltZone, bot.__ltZoneX = nil, nil -- never leave a bot stuck in a half-made exit
			if not T.__zoneErr then T.__zoneErr = true; print('[COACH] {"lt_error":"tower_zone","msg":"' .. string.gsub(tostring(leave), '"', "'") .. '"}') end
			return v
		end
		if leave and v ~= nil then
			local want = num('tower_zone_desire', 0.96)
			if bot.__ltZoneX.mode == BOT_MODE_ASSEMBLE then return math.min(v, want - 0.06) end -- 0.95 with Sticky: below our walk
			T.MarkBy(bot, BOT_MODE_RETREAT, 'TowerZone')
			return math.max(v, want)
		end
		return v
	end
	local baseAttack5 = T.FightAttack
	T.FightAttack = function(bot, desire)
		local v = baseAttack5(bot, desire)
		if v ~= nil and v > 0 and bot ~= nil and bot.__ltZoneX ~= nil then return v * 0.3 end -- runs for the nine script-attack heroes only
		return v
	end
	local baseRoom5 = T.RoomCheck
	T.RoomCheck = function(bot, d, kind, dest)
		local v = baseRoom5(bot, d, kind, dest)
		if v == nil or v <= 0.05 or bot == nil then return v end
		if bot.__ltZoneX ~= nil or (kind == 'push' and bot.__ltZoneOff ~= nil and DotaTime() < bot.__ltZoneOff) then if T.RecWhy ~= nil then T.RecWhy('tower_zone') end return 0.05 end
		return v
	end
end

-- ===================== BACK ORDER (2026-12-25, UNPLAYED) =====================
-- A human types "b" / "back" / "retreat" ... = stop starting fights and go to the nearest safe tower of ours, or home. Never to him.
-- Setting obey_back: 1 = this (default), 0 = the old group call at the typing hero.
-- Where: a standing tower of ours toward our base from the bot, no enemy hero in sight within 1,200 of it; none = our base. Within 2,600
--   of our ancient, or on the base side of the nearest such tower with no enemy in sight within 2,000: the bot stays where it is.
-- When he is there he HOLDS the place and defends it (pass 2, "fall back and defend"): an enemy hero in sight near it, or enemy units hitting a
--   building of ours there, frees his normal fight and defend modes inside a leash: home 3,000 from our ancient (the outer towers of the base stand at
--   1,800 to 2,100, and enemies hit them from up to 900 in front), tower 900 from the tower (its own range is 700). Past the leash the order takes him
--   back, until he is 400 (tower 300) inside it. Creeps or illusions that hit him or a building of ours there he hits himself (T.BackThink). A tower is given up, once and for good, when it falls or when two enemies more than we are stand there.
-- How long, for each bot by itself: until he is there and 5 s more, but at least 10 s (at home 15 s) from the last word, and longer while an enemy
--   hero is in sight near his place (4,500 from our ancient, 1,600 from the tower). Never more than 25 s from the last word. A newer typed call
--   (help, push mid, gank, fight, come, a lane ...) ends it for all at once; care, miss and "there gank" / "don't push" do not.
-- After a genuine retreat that took him past his place he chooses again from where he is; he does not walk back out.
-- How it wins: the assemble mode (its Think is our script) wishes 3.0. The highest wishes in our match logs: the engine's own attack 1.48,
--   roam 1.35, items 1.0, defend ally 1.0 (these have no script, so we cannot lower them), gank 2.40 (cut to 0 here like every scripted
--   mode). A retreat wish of 0.5 or more is genuine: it gets 3.0 on top and wins (0.75 while he defends: attack usually wishes 0.65 to 0.95).
-- Also: no teleport except to our base, and the pack's "where is the team fight" says nothing to a bot under the order.
-- Not looked at, on purpose: his health, enemies close to him, fight odds.
-- Logs: [COACH] {"obey_back":"order",...} per word heard; {"obey_back":hero,"action":...} per change: go / stay / arrived / defend (freed inside the
--   leash) / leash (pulled back) / hold (danger over, standing again) / beaten / ended.
do
	local WISH, GENUINE, CLEAR, SEEN, BASE, ARRIVED = 3, 0.5, 1200, 2000, 2600, 400
	local STAY, MOST = 5, 25 -- seconds after he arrived; from the last word at most
	local LEAST, WATCH, SLACK = { base = 15, tower = 10 }, { base = 4500, tower = 1600 }, { base = 400, tower = 300 } -- from the last word at least; an enemy seen this near keeps him there; leash slack
	local FLOOR, HOPELESS, QUIET, CROWD, HOLDS = 0.25, 0.75, 2, 1600, 800 -- while he defends: the wish to hold, the retreat that wins; seconds without danger; who counts at a tower; so near a tower he holds it
	local LEASH = { base = 3000, tower = 900 }
	-- E19, dial back_exempt (1; 0 = cand_e18). He asked for a nudge, not a walk home for everybody: a bot that is plainly safe at the word is EXEMPT.
	-- It keeps farming, defending, warding, shopping and walking to the shrine; no gank, gathering, chase, Roshan, outpost, scripted attack or push past the
	-- middle until the order runs out (25 s after the last word). Plainly safe: over 50% health, not hit by a hero in the last 5 s, not in the engine's attack, roam or defend-ally mode; no enemy hero seen in the last 20 s within 4,500 of him or of our ancient (that covers a mate's fight
	-- beside him); not on the enemy half while two or more living enemies have not been seen for 10 s.
	-- Nobody is exempt when the words name base, home, fountain or defend, nor from a second back order within 30 s on: then he means it.
	-- Never the fight odds: they count only enemies in sight. Asked again every half second: once unsafe he goes like the others, and stays under the order.
	-- Also: four of us or more at a tower hold it against one enemy in sight; and for 30 s after the word "fight in base" or a dead player's "help" call nobody to the typist.
	-- Logs: {"obey_back":hero,"action":"exempt"} and "unsafe" with the reason when that ends.
	local SAFE_HP, SAFE_R, SAFE_SECS, DARK, MANY = 0.5, 2500, 10, 2, 4 -- SAFE_R: who counts at a tower; SAFE_SECS: an enemy not seen for longer is unaccounted for
	local EXEMPT_R, EXEMPT_SECS, AGAIN = 4500, 20, 30 -- for the exemption alone: an enemy seen this near to him or to our ancient, this lately; a second word within so many seconds
	local PUSHES = { [BOT_MODE_PUSH_TOWER_TOP] = LANE_TOP, [BOT_MODE_PUSH_TOWER_MID] = LANE_MID, [BOT_MODE_PUSH_TOWER_BOT] = LANE_BOT }
	local CUT = { [BOT_MODE_ASSEMBLE] = true, [BOT_MODE_TEAM_ROAM] = true, [BOT_MODE_ROAM] = true, [BOT_MODE_ROSHAN] = true, [BOT_MODE_ATTACK] = true }
	local function exemptOn() return num('back_exempt', 1) > 0 end
	local FRONT = { [BOT_MODE_DEFEND_TOWER_TOP] = LANE_TOP, [BOT_MODE_DEFEND_TOWER_MID] = LANE_MID, [BOT_MODE_DEFEND_TOWER_BOT] = LANE_BOT }
	local order = nil -- one per team (module state is shared by the team's bots)
	function T.BackSetting()
		return num('obey_back', 1) > 0 and not (TEST ~= nil and TEST.ab_team ~= nil and TEST.ab_team ~= GetTeam())
	end
	-- 'order' = the whole message is a short back order; 'talk' = one of the old words inside something else; nil = neither.
	local OLD, ONE, TWO, FILL, LANE, PLACE, AFTER = {}, {}, {}, {}, {}, {}, {}
	local function set(t, words) for x in string.gmatch(words, '%w+') do t[x] = true end end
	set(OLD, 'back retreat run fall disengage abort')
	set(ONE, 'back backoff fallback retreat run fall disengage abort bail')
	set(TWO, 'go get fall come pull stay move step') -- + back
	set(FILL, 'now guys all everyone everybody team bots pls plz please lets let us just ok to the our base home tower towers care careful def defend and heal')
	set(PLACE, 'base home tower towers fountain t1 t2 t3 t4 hg highground')
	set(AFTER, 'need have got') -- "we need to back off"
	set(LANE, 'top mid middle bot bottom')
	function T.BackWords(text)
		local t = ' ' .. string.gsub(text, "'", '') .. ' '
		for _, x in ipairs({ 'buy', 'buys', 'buying', 'bought' }) do t = string.gsub(t, '%f[%a]' .. x .. '[%s%-]+back%f[%A]', ' ') end -- buy back is not a back order
		t = string.gsub(t, 'high ground', 'highground')
		local ws, old = {}, false
		for x in string.gmatch(t, '%w+') do table.insert(ws, x); if OLD[x] then old = true end end
		local i, hit, ok, laneOk = 1, false, string.find(t, '?', 1, true) == nil, false
		while ok and i <= #ws do
			local a, b, c, before = ws[i], ws[i + 1], ws[i + 2], ws[i - 1]
			if string.match(a, '^b+$') then hit, laneOk = true, true
			elseif TWO[a] and b == 'back' then hit, laneOk = true, a == 'get' or a == 'fall'; i = i + 1; if ws[i + 1] == 'off' then i = i + 1 end
			elseif a == 'pull' and b == 'out' then hit, laneOk = true, false; i = i + 1
			elseif a == 'get' and b == 'out' then hit, laneOk = true, false; i = i + 1; if ws[i + 1] == 'of' and ws[i + 2] == 'there' then i = i + 2 end
			elseif ONE[a] then
				hit, laneOk = true, a ~= 'run' and a ~= 'fall' and a ~= 'bail'
				if (a == 'back' and b == 'off') or (a == 'run' and b == 'away') then i = i + 1
				elseif (a == 'back' and b == 'up') or ((a == 'back' or a == 'bail') and b == 'out') then i, laneOk = i + 1, false end
			elseif LANE[a] and laneOk then laneOk = false -- "b mid", "back top"
			elseif a == 'to' then -- "back to base", "need to back off"; not "back to back"
				laneOk = false
				ok = AFTER[before] or before == 'gotta' or PLACE[b] or ((b == 'the' or b == 'our') and PLACE[c]) or false
			elseif a == 'we' or a == 'you' then -- "we need to back off", "you guys back"; not "we back", "you back"
				laneOk = false
				ok = (a == 'we' and (AFTER[b] or b == 'gotta' or b == 'should' or b == 'must')) or (a == 'you' and (b == 'guys' or b == 'all')) or false
			elseif AFTER[a] then ok = b == 'to' -- "need back up" is a cry for help
			elseif a == 'should' or a == 'must' or a == 'gotta' then ok = before == 'we' or before == nil
			elseif a == 'a' and (b == 'bit' or b == 'little') then i, laneOk = i + 1, false
			elseif a == 'go' and b ~= nil and string.match(b, '^b+$') then laneOk = false -- "go b"
			elseif FILL[a] or PLACE[a] or T.HeroNamedIn(a, true) ~= nil then laneOk = false -- "viper back": still the whole team, as before
			else ok = false end
			i = i + 1
		end
		if ok and hit then return 'order' end
		return old and 'talk' or nil
	end
	local function short(bot) return (string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '')) end
	local function say(bot, s, action, extra)
		print('[COACH] {"obey_back":"' .. short(bot) .. '","action":"' .. action .. '"' .. (extra or '') .. ',"order":' .. s.id ..
			',"hp":' .. math.floor(100 * bot:GetHealth() / math.max(1, bot:GetMaxHealth())) .. ',"x":' .. math.floor(bot:GetLocation().x) .. ',"y":' .. math.floor(bot:GetLocation().y) ..
			',"mode":' .. tostring(bot:GetActiveMode()) .. ',"t":' .. math.floor(DotaTime()) .. ',"team":' .. GetTeam() .. '}')
	end
	local function nearestEnemy(loc) -- visible enemy heroes only
		local best = math.huge
		for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
			if aliveHero(e) and not e:IsIllusion() then best = math.min(best, GetUnitToLocationDistance(e, loc)) end
		end
		return best
	end
	local function deathsOf(bot) local ok, n = pcall(GetHeroDeaths, bot:GetPlayerID()); return ok and n or nil end
	-- Once, at the first order: the pack's team fight finder is what sends teleports and global spells into fights.
	local patched = false
	local function patchTeamFight()
		if patched then return end
		patched = true
		local ok, J = pcall(require, GetScriptDirectory() .. '/FuncLib/func_utils')
		if not ok or type(J) ~= 'table' or type(J.GetTeamFightLocation) ~= 'function' then print('[COACH] {"lt_error":"obey_back","msg":"GetTeamFightLocation not patched"}'); return end
		local orig = J.GetTeamFightLocation
		J.GetTeamFightLocation = function(c)
			local s = c ~= nil and c.__ltBack or nil
			local loc = nil
			if s == nil or s.free then loc = orig(c) end
			if s ~= nil and loc ~= nil and dist2(loc, s.center) > s.leash then return nil end -- defending: only a fight at his place
			return loc
		end
	end
	local function theirHalf(loc)
		local a, b = ourAncient(), GetAncient(GetOpposingTeam())
		return a ~= nil and b ~= nil and dist2(loc, b:GetLocation()) < dist2(loc, a:GetLocation())
	end
	-- nil = plainly safe, else why not
	local function unsafe(bot)
		if bot:GetHealth() <= SAFE_HP * bot:GetMaxHealth() then return 'health' end
		if bot:WasRecentlyDamagedByAnyHero(5.0) then return 'hit' end
		local m = bot:GetActiveMode()
		if m == BOT_MODE_ATTACK or m == BOT_MODE_ROAM or m == BOT_MODE_DEFEND_ALLY then return 'fighting' end -- modes of the engine: we cannot cut them
		local loc, anc, dark, far = bot:GetLocation(), ourAncient(), 0, nil
		for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam()) or {}) do
			if IsHeroAlive(pid) then
				local info = GetHeroLastSeenInfo(pid); info = info ~= nil and info[1] or nil
				if info ~= nil and info.location ~= nil and (info.time_since_seen or 99) <= EXEMPT_SECS then
					if dist2(info.location, loc) <= EXEMPT_R then far = 'enemy' elseif anc ~= nil and dist2(info.location, anc:GetLocation()) <= EXEMPT_R then far = far or 'base' end
				end
				if info == nil or info.location == nil or (info.time_since_seen or 99) > SAFE_SECS then dark = dark + 1 end
			end
		end
		if far ~= nil then return far end
		if dark >= DARK and theirHalf(loc) then return 'unseen' end
		return nil
	end
	-- four of us at this tower and one enemy in sight near it
	local function manyAt(tower)
		if not exemptOn() then return false end
		local tl, foes, ours = tower:GetLocation(), 0, 0
		for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do if aliveHero(e) and not e:IsIllusion() and GetUnitToLocationDistance(e, tl) <= SAFE_R then foes = foes + 1 end end
		for i = 1, 5 do local m = GetTeamMember(i); if aliveHero(m) and GetUnitToLocationDistance(m, tl) <= CROWD then ours = ours + 1 end end
		return ours >= MANY and foes == 1
	end
	function T.BackLately() return order ~= nil and exemptOn() and T.BackSetting() and DotaTime() - order.last < 30 end
	function T.BackActive() return order ~= nil and not order.off and DotaTime() < order.untilT and T.BackSetting() end
	function T.BackCancel()
		if not T.BackActive() then return end
		order.off = true
		print('[COACH] {"obey_back":"cancel","why":"newer word","order":' .. order.id .. ',"t":' .. math.floor(DotaTime()) .. ',"team":' .. GetTeam() .. '}')
	end
	function T.BackOrder(pid, words, full)
		local now = DotaTime()
		local n = (order ~= nil and now - order.last < 15) and order.n + 1 or 1
		full = full and 'words' or (order ~= nil and now - order.last < AGAIN) and 'again' or nil -- E19: he means everybody
		order = { id = T.BackActive() and order.id or math.floor(now * 10), full = full, last = now, n = n, untilT = now + MOST, seq = (order ~= nil and order.seq or 0) + 1 }
		T.BackSince = GameTime()
		patchTeamFight()
		print('[COACH] {"obey_back":"order","by":' .. tostring(pid) .. ',"words":' .. tostring(words) .. ',"n":' .. n .. ',"most":' .. MOST .. ',"order":' .. order.id .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
	end
	local function key(t) local l = t:GetLocation(); return math.floor(l.x) .. ',' .. math.floor(l.y) end
	-- the place he holds from now on
	local function hold(s, center, which) s.there, s.which, s.center, s.leash, s.free, s.pulled = true, which, center, LEASH[which], false, false end
	-- Where this bot goes. Sets s.kind ('tower' / 'base' / 'stay') and s.to.
	local function pick(bot, s)
		local anc, loc = ourAncient(), bot:GetLocation()
		s.tower, s.why, s.there, s.center, s.leash, s.free, s.pulled, s.since = nil, nil, nil, nil, nil, false, false, nil
		if anc == nil then s.kind, s.to, s.why = 'stay', loc, 'no ancient'; return end
		local al, home = anc:GetLocation(), GetUnitToUnitDistance(bot, anc)
		local near, nearD, best, bestD = nil, math.huge, nil, math.huge
		for _, t in pairs(GetUnitList(UNIT_LIST_ALLIED_BUILDINGS) or {}) do
			if t ~= nil and not t:IsNull() and t:IsAlive() and t:IsTower() and not s.gone[key(t)] and nearestEnemy(t:GetLocation()) > CLEAR then
				local d = GetUnitToUnitDistance(t, bot)
				if d < nearD then near, nearD = t, d end
				if d < bestD and home - GetUnitToUnitDistance(t, anc) > 0.25 * d then best, bestD = t, d end -- toward our base, not sideways across the map
			end
		end
		if home <= BASE then s.kind, s.to, s.why = 'stay', loc, 'home'; hold(s, al, 'base'); return end
		if exemptOn() and bot:GetHealth() > SAFE_HP * bot:GetMaxHealth() then
			for _, t in pairs(GetUnitList(UNIT_LIST_ALLIED_BUILDINGS) or {}) do
				if t ~= nil and not t:IsNull() and t:IsAlive() and t:IsTower() and not s.gone[key(t)] and GetUnitToUnitDistance(t, bot) <= CROWD and manyAt(t) then
					local d = math.max(1, GetUnitToUnitDistance(t, bot))
					local tl, k = t:GetLocation(), math.min(300, d) / d
					s.kind, s.tower, s.why, s.to = 'tower', t, 'many', d <= HOLDS and loc or Vector(tl.x + (loc.x - tl.x) * k, tl.y + (loc.y - tl.y) * k, 0)
					hold(s, tl, 'tower')
					return
				end
			end
		end
		if near ~= nil and home <= GetUnitToUnitDistance(near, anc) and nearestEnemy(loc) > SEEN then
			s.kind, s.to, s.why = 'stay', loc, 'safe'
			if nearD <= HOLDS then s.kind, s.tower = 'tower', near; hold(s, near:GetLocation(), 'tower') end -- he stands at that tower: he holds it. Elsewhere there is nothing to hold: he moves on when an enemy shows up
			return
		end
		if best == nil then s.kind, s.to = 'base', al; return end
		local tl = best:GetLocation()
		local d = math.max(1, dist2(tl, al))
		local k = math.min(300, d) / d -- just behind the tower
		s.kind, s.tower, s.to = 'tower', best, Vector(tl.x + (al.x - tl.x) * k, tl.y + (al.y - tl.y) * k, 0)
	end
	-- nil = the place still serves, else why not
	local function badNow(bot, s)
		if s.kind == nil then return 'new' end
		if s.kind == 'tower' then
			if s.tower:IsNull() or not s.tower:IsAlive() then return 'fell' end
			local tl = s.tower:GetLocation()
			if not s.there then return nearestEnemy(tl) <= CLEAR and 'enemy at it' or nil end
			local foes, ours = 0, 0
			for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do if aliveHero(e) and not e:IsIllusion() and GetUnitToLocationDistance(e, tl) <= CROWD then foes = foes + 1 end end
			for i = 1, 5 do local m = GetTeamMember(i); if aliveHero(m) and GetUnitToLocationDistance(m, tl) <= CROWD then ours = ours + 1 end end
			return foes >= ours + 2 and (foes .. ' against ' .. ours) or nil
		end
		if s.why == 'safe' then return nearestEnemy(bot:GetLocation()) <= SEEN and 'enemy near' or nil end
		return nil
	end
	-- What an enemy unit is hitting: 'building' = one of ours at the place he holds, 'him' = this bot.
	local function hits(u, bot, s)
		local ok, a = pcall(u.GetAttackTarget, u)
		if not ok or a == nil or a:IsNull() then return nil end
		if a == bot then return 'him' end
		return (a:IsBuilding() and a:GetTeam() == GetTeam() and GetUnitToLocationDistance(a, s.center) <= s.leash) and 'building' or nil
	end
	-- The nearest creep, summoned unit or illusion inside the leash that hits him or a building there. Real heroes are for his own attack mode.
	local function pest(bot, s)
		local best, bestD, what = nil, math.huge, nil
		for _, u in pairs(GetUnitList(UNIT_LIST_ENEMIES) or {}) do
			if u ~= nil and not u:IsNull() and u:IsAlive() and not u:IsBuilding() and (not u:IsHero() or u:IsIllusion()) and GetUnitToLocationDistance(u, s.center) <= s.leash then
				local d, h = GetUnitToUnitDistance(u, bot), hits(u, bot, s)
				if h ~= nil and d < bestD then best, bestD, what = u, d, h end
			end
		end
		return best, what
	end
	-- Is there something to fight at the place he holds? After a pull-back only what is well inside the leash counts, so that he does not run to and fro at its edge.
	local function danger(bot, s)
		local reach, own = s.free and s.leash + 400 or s.pulls > 0 and s.leash - 200 or s.leash, s.pulls > 0 and 600 or 900
		for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
			if aliveHero(e) and not e:IsIllusion() and (GetUnitToLocationDistance(e, s.center) <= reach or GetUnitToUnitDistance(e, bot) <= own) then return 'enemy' end
		end
		for _, u in pairs(GetUnitList(UNIT_LIST_ENEMIES) or {}) do
			if u ~= nil and not u:IsNull() and u:IsAlive() and not u:IsBuilding() and hits(u, bot, s) == 'building' then return 'building' end
		end
		return nil
	end
	-- Holding: may he fight right now? Sets s.free, writes defend / leash / hold.
	local function guard(bot, s, now, look)
		local d = GetUnitToLocationDistance(bot, s.center)
		local function line(action, why) say(bot, s, action, ',"why":"' .. why .. '","from_center":' .. math.floor(d) .. ',"leash":' .. s.leash) end
		if s.pulled then
			if d <= s.leash - SLACK[s.which] or GetUnitToLocationDistance(bot, s.to) <= 150 then s.pulled = false end
		elseif d > s.leash and (s.free or s.held) then
			s.free, s.pulled, s.pulls = false, true, s.pulls + 1
			line('leash', 'too far')
		elseif s.free and bot:GetActiveMode() == BOT_MODE_ROAM then -- the engine's own roam cannot be cut
			s.free, s.noFree, s.pulls = false, now + 3, s.pulls + 1
			line('leash', 'roam')
		end
		s.held = d <= s.leash
		if not look or s.pulled then return end
		local why = danger(bot, s)
		if why ~= nil then s.danger = now end
		if not s.free and why ~= nil and now >= (s.noFree or 0) then s.free = true; line('defend', why)
		elseif s.free and why == nil and now - s.danger >= QUIET then s.free = false; line('hold', 'quiet') end
	end
	-- This bot's state while it is under the order, else nil. Writes the per-bot lines. E19: a second answer, true = exempt.
	local function under(bot)
		if bot == nil or bot:IsNull() then return nil end
		local s, now = bot.__ltBack, DotaTime()
		local live = T.BackActive()
		if s == nil and (not live or bot.__ltBackDone == order.seq) then return nil end
		local function close(why)
			bot.__ltBack = nil
			say(bot, s, 'ended', ',"why":"' .. why .. '","secs":' .. string.format('%.1f', now - s.at) .. ',"to":"' .. tostring(s.exempt and 'exempt' or s.kind) .. '","dist":' .. (s.exempt and 0 or math.floor(GetUnitToLocationDistance(bot, s.to))))
		end
		if s ~= nil then
			local dead = not bot:IsAlive() or s.deaths ~= deathsOf(bot) -- the count catches a bot asked again only after it came back
			if not live or dead or s.id ~= order.id then
				close(dead and 'dead' or order.off and 'newer word' or 'time')
				s = nil
			end
		end
		if not live or not bot:IsAlive() or T.IsStandIn(bot) then return nil end
		if s == nil then s = { id = order.id, at = now, look = -1000, deaths = deathsOf(bot), gone = {}, pulls = 0, fresh = true } end
		if s.fresh or s.exempt then -- exempt can become "go", never the other way within one order
			if now - s.look >= 0.5 then
				local no = not exemptOn() and 'off' or bot.__ltBackWent == order.id and 'went' or order.full or unsafe(bot)
				if s.fresh and no == nil then s.exempt = true; say(bot, s, 'exempt') end
				if s.exempt and no ~= nil then s.exempt = nil; say(bot, s, 'unsafe', ',"why":"' .. no .. '"') end
				s.fresh = nil
				if s.exempt then s.look = now end
			end
			if s.exempt then bot.__ltBack = s; return nil, true end
			bot.__ltBackWent = order.id
		end
		local m = bot:GetActiveMode()
		if m == BOT_MODE_RETREAT then s.fled = true end
		local look = now - s.look >= 0.5 or (s.fled and m ~= BOT_MODE_RETREAT)
		if look then
			s.look = now
			local bad = badNow(bot, s)
			if s.fled and m ~= BOT_MODE_RETREAT then -- a genuine retreat is over: if it took him past his place he chooses again from here
				s.fled = nil
				local back = GetUnitToUnitDistance(bot, ourAncient()) < dist2(s.to, ourAncient():GetLocation()) - 100
				if s.there and GetUnitToLocationDistance(bot, s.center) <= (s.which == 'base' and BASE or HOLDS) then
					if back or s.which == 'base' then s.to = bot:GetLocation() end -- still at his place: he holds it from here
				elseif bad == nil and back then bad = 'retreated' end
			end
			if bad ~= nil then
				if s.kind == 'tower' and bad ~= 'retreated' and not s.tower:IsNull() then s.gone[key(s.tower)] = true end -- never back to it in this order
				pick(bot, s)
				local e = nearestEnemy(bot:GetLocation())
				local extra = ',"enemy":' .. (e < 99999 and math.floor(e) or -1)
				if s.why ~= nil then say(bot, s, 'stay', ',"why":"' .. s.why .. '"' .. extra)
				else say(bot, s, 'go', ',"why":"' .. bad .. '","to":"' .. s.kind .. '","tx":' .. math.floor(s.to.x) .. ',"ty":' .. math.floor(s.to.y) .. ',"dist":' .. math.floor(GetUnitToLocationDistance(bot, s.to)) .. extra) end
			elseif (s.kind == 'base' or (s.kind == 'tower' and not s.there and GetUnitToLocationDistance(bot, s.to) <= ARRIVED)) and GetUnitToUnitDistance(bot, ourAncient()) <= BASE then
				s.to = s.kind == 'tower' and s.to or bot:GetLocation() -- a tower inside our base is home: he holds the whole base, not that tower
				s.kind, s.why = 'stay', 'home'
				hold(s, ourAncient():GetLocation(), 'base')
				say(bot, s, 'arrived', ',"to":"base"')
			elseif s.kind == 'tower' and not s.there and GetUnitToLocationDistance(bot, s.to) <= ARRIVED then
				hold(s, s.tower:GetLocation(), 'tower')
				say(bot, s, 'arrived', ',"to":"tower"')
			end
			if s.why ~= nil or s.there then
				s.since = s.since or now
				if now >= math.max(s.since + STAY, order.last + LEAST[s.which or 'tower']) and not (s.there and nearestEnemy(s.center) <= WATCH[s.which]) then
					bot.__ltBackDone = order.seq
					close('over')
					return nil
				end
			end
		end
		bot.__ltBack = s
		if s.there then guard(bot, s, now, look) end
		if m == BOT_MODE_ASSEMBLE or (s.free and m ~= BOT_MODE_RETREAT) then s.beat = nil
		elseif now - s.at > 1 and s.beat ~= m then
			s.beat = m
			local ok, des = pcall(bot.GetActiveModeDesire, bot)
			say(bot, s, 'beaten', ',"by":' .. tostring(m) .. ',"des":' .. string.format('%.2f', (ok and type(des) == 'number') and des or -1))
		end
		return s
	end
	-- For mode_assemble_generic: the wish, and the walk itself (true = handled this tick).
	function T.BackDesire(bot)
		local s = under(bot)
		if s == nil then return 0 end
		T.MarkBy(bot, BOT_MODE_ASSEMBLE, 'BackOrder')
		return s.free and FLOOR or WISH -- the floor: with nothing to fight in reach he goes back to his spot
	end
	function T.BackThink(bot)
		local s = under(bot)
		if s == nil then return false end
		if bot:IsCastingAbility() or bot:IsUsingAbility() or bot:IsChanneling() then return true end -- let a spell or a TP finish
		if s.there and not s.pulled then
			local u, what = pest(bot, s)
			if (u ~= nil) ~= (s.hitting == true) then s.hitting = u ~= nil; if u ~= nil then say(bot, s, 'hit', ',"why":"' .. what .. '"') end end
			if u ~= nil then bot:Action_AttackUnit(u, false); return true end
		end
		bot:Action_MoveToLocation(s.to) -- also when there: a standing order keeps the hero from picking a target by itself
		return true
	end
	-- For the scripted modes that do not pass Sticky (outpost, secret shop, Tormentor): 0 for the whole order.
	function T.BackCut(bot, d, shop)
		local s, x = under(bot)
		if s ~= nil or (x and not shop) then return 0 end
		return d
	end
	-- For the shrine walk: does the order take him off it? An exempt bot walks on.
	function T.BackHolds(bot)
		if not T.BackActive() then return false end
		local _, x = under(bot)
		return not x
	end
	-- For ability_item_usage_generic: a teleport is allowed only to our base while the order lasts.
	function T.BackTeleport(bot, d, loc)
		local s, x = under(bot)
		if x then -- exempt: no teleport to the enemy half; the pack's team fight finder is silent anyway
			if bot.useProphetTP and bot.ProphetTPLocation ~= nil and theirHalf(bot.ProphetTPLocation) then bot.useProphetTP = false end
			if d ~= nil and d > 0 and loc ~= nil and theirHalf(loc) then return 0 end
			return d
		end
		if s == nil then return d end
		local anc = ourAncient()
		local function far(l) return l == nil or anc == nil or GetUnitToLocationDistance(anc, l) > BASE end
		if bot.useProphetTP and far(bot.ProphetTPLocation) then bot.useProphetTP = false end -- Nature's Prophet teleports through this flag
		if d ~= nil and d > 0 and far(loc) then return 0 end
		return d
	end
	-- Wrappers, placed last like those of E3 and E5. Every scripted mode but attack, outpost, secret shop and Tormentor (assemble_with_humans) passes Sticky.
	local baseSticky = T.Sticky
	T.Sticky = function(bot, mode, d)
		local v = baseSticky(bot, mode, d)
		local s, x = under(bot)
		if x and v ~= nil then
			if CUT[mode] then return 0 end
			if PUSHES[mode] ~= nil then local l = GetLaneFrontLocation(GetTeam(), PUSHES[mode], 0); if l == nil or theirHalf(l) then return 0 end end
		end
		if s == nil then return v end
		if mode == BOT_MODE_ASSEMBLE then return s.free and FLOOR or WISH end
		if mode == BOT_MODE_RETREAT then return (v ~= nil and v >= (s.free and HOPELESS or GENUINE)) and v + WISH or v end
		if s.free and FRONT[mode] ~= nil then -- defend: only the lane whose front is at the place he holds
			local l = GetLaneFrontLocation(GetTeam(), FRONT[mode], 0)
			if l ~= nil and dist2(l, s.center) <= s.leash then return v end
		end
		return 0
	end
	local baseFR = T.FightRetreat
	T.FightRetreat = function(bot, desire) -- "we are winning" never lowers a retreat wish during the order
		local v = baseFR(bot, desire)
		if v ~= nil and desire ~= nil and v < desire then local s, x = under(bot); if s ~= nil or x then return desire end end
		return v
	end
	local baseFA = T.FightAttack
	T.FightAttack = function(bot, desire) -- the nine heroes with a scripted attack mode
		local v = baseFA(bot, desire)
		local s, x = under(bot)
		if x or (s ~= nil and not s.free) then return 0 end
		return v
	end
end

-- ===================== THE WISDOM SHRINE WALK (E16, 2026-12-25) =====================
-- Every 7 minutes one support walks to his own team's shrine and stands there until it has paid (a hero alone within about 300 for
-- about 3 s; the pay is 200 experience x the cycle for him and the same for the teammate with the least). Because: report/wisdom-shrine-1224.md,
-- its review (section E), knowledge/20-roles.md l. 44, 122, 165. The walk of 11-26 counted the runner's own arrival as "taken" and sent him off.
-- One runner per team and cycle, written down here ONCE for all five bots; if he turns back or dies nobody replaces him (a choice).
-- TEAM FIRST (amendments 2 and 3 of 12-25, process/drills/shrine-check.md): he does not leave, and turns back while not yet inside, when he is with
-- the team or when enemies are about. A walk begun within 10 s of coming back to life at the fountain may pass mates all the way (enemies still end it).
-- Dials: wisdom (1; 0 = no walk, nothing asked, nothing logged), wisdom_from (2 = first trip at the second mark, 14:00).
-- Log, one per team and cycle: "wisdom" (he is on his way) and later "wisdom_end", or "wisdom_no" with the reason that held longest.
do
	local SPOT = { [TEAM_RADIANT] = Vector(-8088, 768, 0), [TEAM_DIRE] = Vector(8167, -1142, 0) }
	local EVERY, WALK, WALK_EARLY, LAST_START, HUMAN_WAIT, STAND, MAX_TRIP = 420, 25, 15, 60, 20, 4, 35 -- seconds
	local INSIDE, HUMAN_NEAR = 300, 2500
	local TEAM_R, FOE_R, MATE_FOE_R, FOE_SECS, BACK_SECS = 2300, 2000, 1500, 10, 10
	local dead, back = {}, {} -- [player] = seen dead; when he lived again
	local WIS = {} -- [team] = this cycle: c, mark, pid (the runner), on (he walks), over (why it ended)
	local function off() return num('wisdom', 1) <= 0 or (TEST ~= nil and TEST.ab_team ~= nil and TEST.ab_team ~= GetTeam()) end
	local function heroName(u) return (string.gsub(u:GetUnitName(), 'npc_dota_hero_', '')) end
	local function hpOf(u) return u:GetHealth() / math.max(1, u:GetMaxHealth()) end
	local function xpOf(u) local ok, v = pcall(u.GetCurrentXP, u); return (ok and type(v) == 'number') and v or nil end
	local function eta(u, d) return 1.15 * d / math.max(250, u:GetCurrentMovementSpeed()) end -- 15% for the bends of the way
	local function seenFoes()
		local r = {}
		for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do if aliveHero(e) and not e:IsIllusion() then table.insert(r, e) end end
		return r
	end
	local function foeWithin(u, r, list) for _, e in ipairs(list) do if GetUnitToUnitDistance(u, e) <= r then return true end end return false end
	local function member(pid) for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and m:GetPlayerID() == pid then return m end end end
	local function humanNear(spot)
		for i = 1, 5 do local m = GetTeamMember(i); if aliveHero(m) and actsHuman(m) and GetUnitToLocationDistance(m, spot) <= HUMAN_NEAR then return true end end
		return false
	end
	-- three of us, he among them, at an enemy tower, barracks or ancient
	local function atSiege(m)
		for _, b in pairs(GetUnitList(UNIT_LIST_ENEMY_BUILDINGS) or {}) do
			if b ~= nil and not b:IsNull() and b:IsAlive() and GetUnitToUnitDistance(m, b) <= 2500 then
				local n, k = b:GetUnitName(), 0
				if string.find(n, 'tower') or string.find(n, 'rax') or string.find(n, 'barracks') or string.find(n, 'fort') then
					for i = 1, 5 do local a = GetTeamMember(i); if aliveHero(a) and GetUnitToUnitDistance(a, b) <= 2500 then k = k + 1 end end
					if k >= 3 then return true end
				end
			end
		end
		return false
	end
	-- just back from death at the fountain: the mates there do not hold him (T1)
	local function fresh(m, now) local b = back[m:GetPlayerID()]; return b ~= nil and now - b <= BACK_SECS end
	-- T1 and T2 of the amendments. Enemies: where they were seen in the last 10 s, a dead one no more.
	local function teamFirst(m, passMates)
		local mates = {}
		for i = 1, 5 do local a = GetTeamMember(i); if aliveHero(a) and a ~= m and GetUnitToUnitDistance(a, m) <= TEAM_R then table.insert(mates, a) end end
		if #mates >= 2 and not passMates then return 'with_team' end
		for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam()) or {}) do
			if IsHeroAlive(pid) then
				local info = GetHeroLastSeenInfo(pid); info = info ~= nil and info[1] or nil
				if info ~= nil and info.location ~= nil and (info.time_since_seen or 99) <= FOE_SECS then
					if GetUnitToLocationDistance(m, info.location) <= FOE_R then return 'enemy_near' end
					for _, a in ipairs(mates) do if GetUnitToLocationDistance(a, info.location) <= MATE_FOE_R then return 'enemy_near' end end
				end
			end
		end
		return nil
	end
	-- why nobody of the team may go now (nil = one may)
	local function teamWhy(s, spot, list)
		if s.taken then return 'taken' end
		if not s.lingers and humanNear(spot) then return 'human near' end
		if T.Caution() or T.BackActive() then return 'typed order' end
		local call = T.ActiveCall()
		if call ~= nil and not call.noMove and (call.src == 'chat' or call.src == 'ping') then return call.src == 'chat' and 'typed order' or 'ping' end
		local n = 0
		for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam()) or {}) do
			if IsHeroAlive(pid) then
				local info = GetHeroLastSeenInfo(pid); info = info ~= nil and info[1] or nil
				if info ~= nil and info.location ~= nil and (info.time_since_seen or 99) <= 10 and dist2(info.location, spot) <= 2000 then n = n + 1 end
			end
		end
		if n >= 2 then return 'enemies at the shrine' end
		return nil
	end
	local function baseWhy(list) return foeWithin(ourAncient(), 4500, list) and 'enemies at our base' or nil end -- RuneGate would stop him
	-- why this one may not go now
	local function hisWhy(m, spot, list, early, now)
		if eta(m, GetUnitToLocationDistance(m, spot)) > (early and WALK_EARLY or WALK) then return 'too far' end
		if hpOf(m) < 0.5 or m:WasRecentlyDamagedByAnyHero(3.0) then return 'hurt' end
		if foeWithin(m, 1200, list) then return 'enemy_near' end
		for i = 1, 5 do
			local a = GetTeamMember(i)
			if aliveHero(a) and a ~= m then
				local d = GetUnitToUnitDistance(a, m)
				if d <= 1500 and (foeWithin(a, 1600, list) or (early and hpOf(a) < 0.5)) then return 'mate in a fight' end
				if d < 5000 and #a:GetNearbyHeroes(1500, true, BOT_MODE_NONE) >= 2 then return 'mate in a fight' end -- the same test as RuneGate
			end
		end
		if atSiege(m) then return 'siege with the team' end
		return teamFirst(m, fresh(m, now))
	end
	local function note(s, why, who, now, dt)
		local w = s.why[why]
		if w == nil then w = { secs = 0, from = now }; s.why[why] = w end
		w.secs, w.to, w.who = w.secs + dt, now, who
	end
	local function sayNo(s, now)
		local best, name = nil, 'nothing noted'
		for k, w in pairs(s.why) do if best == nil or w.secs > best.secs or (w.secs == best.secs and k < name) then best, name = w, k end end
		print('[COACH] {"wisdom_no":' .. s.c .. ',"why":"' .. name .. '","hero":"' .. (best and best.who or '') .. '","secs":' .. string.format('%.1f', best and best.secs or 0) .. ',"from":' .. math.floor(best and best.from or now) ..
			',"to":' .. math.floor(best and best.to or now) .. ',"picked":' .. tostring(s.pid ~= nil) .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
	end
	local function finish(s, why, now)
		s.over = why
		local r = member(s.pid)
		local xp = r ~= nil and xpOf(r) or nil
		print('[COACH] {"wisdom_end":"' .. (r ~= nil and heroName(r) or '?') .. '","cycle":' .. s.c .. ',"why":"' .. why .. '","stood":' .. string.format('%.1f', s.stood or 0) .. ',"xp":' .. ((xp ~= nil and s.xp ~= nil) and math.floor(xp - s.xp) or -1) ..
			',"secs":' .. string.format('%.1f', now - s.t0) .. ',"cut":' .. tostring(s.cutAt ~= nil) .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
	end
	-- once per moment for the whole team, whichever of its bots asks first
	local function look(now)
		local team, s = GetTeam(), WIS[GetTeam()]
		if s ~= nil and now >= s.at and now - s.at < 0.2 then return s end
		for i = 1, 5 do -- who came back from death, and when
			local m = GetTeamMember(i)
			if m ~= nil and not m:IsNull() then
				local pid = m:GetPlayerID()
				if not m:IsAlive() then dead[pid], back[pid] = true, nil elseif dead[pid] then dead[pid] = nil; back[pid] = m:DistanceFromFountain() <= 1500 and now or nil end
			end
		end
		local c, spot = math.floor((now + WALK) / EVERY), SPOT[team]
		if s ~= nil and s.c ~= c then WIS[team] = nil; s = nil end
		if s == nil then
			if c < math.max(1, num('wisdom_from', 2)) or now > EVERY * c + LAST_START then return nil end
			s = { c = c, mark = EVERY * c, at = now, why = {}, inside = {} }
			WIS[team] = s
		end
		local dt, list, early = math.min(1, now - s.at), seenFoes(), s.mark < 600
		s.at = now
		-- has somebody else stood there since the mark? (never the runner himself: that was the fault of 11-28)
		if s.taken == nil and now >= s.mark then
			local here, ours, theirs = {}, false, false
			for i = 1, 5 do local m = GetTeamMember(i); if aliveHero(m) and GetUnitToLocationDistance(m, spot) <= INSIDE then ours = true; if m:GetPlayerID() ~= s.pid then here[m:GetPlayerID()] = heroName(m) end end end
			for _, e in ipairs(list) do if GetUnitToLocationDistance(e, spot) <= INSIDE then theirs = true; here[e:GetPlayerID()] = heroName(e) end end
			local since = {}
			for pid, name in pairs(here) do
				since[pid] = not (ours and theirs) and (s.inside[pid] or now) or now -- both teams inside: it does not pay
				if now - since[pid] >= 2.5 then s.taken = name end
			end
			s.inside = since
		end
		if s.over ~= nil then return s end
		if s.on then
			local r = member(s.pid)
			if not aliveHero(r) then finish(s, 'dead', now) return s end
			if T.BackHolds(r) then finish(s, 'typed order', now) return s end -- E18: a human typed "b": the walk is over, also when he stands inside
			local d, mate = GetUnitToLocationDistance(r, spot), false
			if d <= INSIDE then s.inAt = s.inAt or now else s.inAt = nil end
			local stood = s.inAt ~= nil and now - math.max(s.inAt, s.mark) or 0
			s.stood = math.max(s.stood or 0, stood)
			for i = 1, 5 do local m = GetTeamMember(i); if aliveHero(m) and m ~= r and GetUnitToUnitDistance(m, r) <= 900 then mate = true end end
			if stood >= STAND then finish(s, 'stood', now)
			elseif hpOf(r) < 0.4 then finish(s, 'hurt', now)
			elseif not mate and foeWithin(r, 900, list) then finish(s, 'enemy', now)
			elseif s.taken ~= nil then finish(s, 'taken', now)
			elseif d > INSIDE and humanNear(spot) then finish(s, 'human near', now)
			elseif now - s.t0 >= MAX_TRIP then finish(s, 'time', now)
			elseif d > INSIDE then
				local why = teamFirst(r, s.fresh)
				if why ~= nil then finish(s, why, now) end
			end
			return s
		end
		if now > s.mark + LAST_START then
			if not s.said then s.said = true; sayNo(s, now) end
			return s
		end
		local human = humanTeam()
		if human and now < s.mark + HUMAN_WAIT then return s end -- a human may want it himself
		local all, base = teamWhy(s, spot, list), baseWhy(list)
		if s.pid ~= nil then -- written down, but not on his way yet
			local r = member(s.pid)
			if not aliveHero(r) then s.block = 'dead' else s.block = all or hisWhy(r, spot, list, early, now) or base end
			note(s, s.block or ((s.cutAt ~= nil and now - s.cutAt < 1) and 'own safety check' or 'busy with something else'), r ~= nil and heroName(r) or '', now, dt)
			return s
		end
		local best, bestD, near, nearD = nil, math.huge, nil, math.huge
		for i = 1, 5 do
			local m = GetTeamMember(i)
			if aliveHero(m) and m:IsBot() and not T.IsStandIn(m) and rolePos(m) >= 4 then
				local d = GetUnitToLocationDistance(m, spot)
				if d < nearD then near, nearD = m, d end
				if all == nil and base == nil and d < bestD and hisWhy(m, spot, list, early, now) == nil then best, bestD = m, d end
			end
		end
		if best ~= nil then
			if human or now >= s.mark - eta(best, bestD) then s.pid, s.block = best:GetPlayerID(), nil end
		elseif near == nil then note(s, 'no support', '', now, dt)
		else note(s, all or hisWhy(near, spot, list, early, now) or base or 'nothing noted', heroName(near), now, dt) end
		return s
	end
	-- The wish of the walk for this bot, 0 = not his. 0.9 to start; 0.75 on the way, where Sticky adds 0.15: he walks at 0.90 and a fight at 0.95 wins.
	function T.WisdomDesire(bot)
		if bot == nil then return 0 end
		bot.__ltWisdom = nil
		if off() then return 0 end
		local s = look(DotaTime())
		if s == nil or s.over ~= nil or s.pid ~= bot:GetPlayerID() or not bot:IsAlive() then return 0 end
		if not s.on and (s.block ~= nil or s.at > s.mark + LAST_START) then return 0 end
		bot.__ltWisdom = true -- read by RuneGate in this same question
		return (s.on or bot:GetActiveMode() == BOT_MODE_RUNE) and 0.75 or 0.9
	end
	-- What was left of that wish after RuneGate, Sticky and RoomCheck: for the log only.
	function T.WisdomFinal(bot, d)
		local s = WIS[GetTeam()]
		if s ~= nil and bot ~= nil and bot.__ltWisdom and d ~= nil and d < 0.5 then s.cutAt = DotaTime() end
	end
	-- Called only while the rune mode has the bot: the first call is the start of the trip.
	function T.WisdomThink(bot)
		local s, now = WIS[GetTeam()], DotaTime()
		if s == nil or s.over ~= nil or s.pid ~= bot:GetPlayerID() then return false end
		if bot:IsChanneling() or bot:IsUsingAbility() or bot:IsCastingAbility() then return true end -- let it finish
		if not s.on then
			s.on, s.t0, s.xp, s.cutAt, s.fresh = true, now, xpOf(bot), nil, fresh(bot, now)
			local d, mate = GetUnitToLocationDistance(bot, SPOT[GetTeam()]), nearestAllyDist(bot)
			print('[COACH] {"wisdom":"' .. heroName(bot) .. '","cycle":' .. s.c .. ',"pos":' .. rolePos(bot) .. ',"dist":' .. math.floor(d) .. ',"eta":' .. math.floor(eta(bot, d)) .. ',"hp":' .. math.floor(100 * hpOf(bot)) ..
				',"mate":' .. (mate < 99999 and math.floor(mate) or -1) .. ',"unseen":' .. enemiesMissing() .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
		end
		bot:Action_MoveToLocation(SPOT[GetTeam()]) -- the shrine is solid: he ends up beside it, inside the area
		return true
	end
	-- ---- E19 (2026-12-25), dial wisdom_plus (1; 0 = the walk above exactly as in cand_e18). His words: first waste as few shrines as possible, then
	-- let the one who needs it most have it, a support when the carry is far away. What is different from the walk above:
	--   * a start is possible during the whole seven minutes, not only in the first 60 s; what stops him does not close the shrine: after 20 s one more try
	--     (he or another);
	--   * the walk he accepts grows with the shrine (it pays 200 x cycle, twice); one longer than wisdom_walk only when the shrine has lain there for
	--     wisdom_far_after seconds (process/e19-shrine-worth.md: up to about 22 s one way the trip pays the walker himself, up to about 45 s the team);
	--   * nobody has taken the last one as far as we know: he comes 5 s before the mark and is paid for both. A walk under way at the mark goes on;
	--   * he sets out only when nothing has spoken against it for 5 s;
	--   * supports first; a core only when no support can go, he is near and has nothing to do; equally far: the one with less experience;
	--   * a human near the shrine keeps it for 25 s, not for ever. On a team with humans a bot leaves it to them for the first wisdom_human seconds;
	--   * 7:00 only from close by, with a quiet lane, on a team without humans (dial wisdom_seven);
	--   * their shrine (dial wisdom_their): only when every living enemy is known to be far from it, or all but one.
	-- We cannot see whether a shrine is still full. 4 s inside close it, paid or not.
	do
		local CALM, AHEAD, PAUSE, LINGER, SAME, STAY_ON, WAITS = 5, 5, 20, 25, 3, 14, 8
		local GROUP, GROUP_R = 3, 4500 -- three enemies seen this near, and a mate beside him: he does not leave now
		local FAR, GUARD, HEALTHY = 4000, 2500, 0.7 -- their shrine: an enemy this far from it is far; their tower this near guards it; his health
		local OWN, THEIR = {}, {}
		local IDLE = { [BOT_MODE_FARM] = true, [BOT_MODE_NONE] = true, [BOT_MODE_ITEM] = true, [BOT_MODE_RUNE] = true, [BOT_MODE_WARD] = true }
		local BUSY = { [BOT_MODE_ROSHAN] = true, [BOT_MODE_ROAM] = true, [BOT_MODE_TEAM_ROAM] = true, [BOT_MODE_RETREAT] = true }
		local function plus() return num('wisdom_plus', 1) > 0 end
		local function longest(c) return math.min(num('wisdom_walk_most', 45), num('wisdom_walk', 25) + num('wisdom_walk_more', 5) * math.max(0, c - 2)) end
		-- the enemies as we know them: { place, seconds since seen }, the living ones only
		local function known()
			local r = {}
			for _, pid in ipairs(GetTeamPlayers(GetOpposingTeam()) or {}) do
				if IsHeroAlive(pid) then
					local info = GetHeroLastSeenInfo(pid); info = info ~= nil and info[1] or nil
					local at = info ~= nil and info.location or nil
					table.insert(r, { at = at, ago = at ~= nil and (info.time_since_seen or 99) or 99 })
				end
			end
			return r
		end
		-- The team comes first, as in teamFirst above, but asked more strictly before he leaves (every distance a third longer), and on the way two mates he passes
		-- stop him only when an enemy was seen within 3,500 of him: then it may be the start of a fight.
		local function company(m, pass, moving)
			local k, mates, close, group = moving and 1 or num('wisdom_calm', 1.3), 0, false, 0
			local foes = known()
			for _, e in ipairs(foes) do
				if e.ago <= FOE_SECS then
					local d = GetUnitToLocationDistance(m, e.at)
					if d <= FOE_R * k then return 'enemy_near' end
					close = close or d <= 3500
					if d <= GROUP_R then group = group + 1 end
				end
			end
			for i = 1, 5 do
				local a = GetTeamMember(i)
				if aliveHero(a) and a ~= m and GetUnitToUnitDistance(a, m) <= TEAM_R * k then
					mates = mates + 1
					for _, e in ipairs(foes) do if e.ago <= FOE_SECS and GetUnitToLocationDistance(a, e.at) <= MATE_FOE_R * k then return 'enemy_near' end end
				end
			end
			if not moving and mates >= 1 and group >= GROUP then return 'a fight may come' end
			return mates >= 2 and not pass and (not moving or close or num('wisdom_pass', 1) <= 0) and 'with_team' or nil
		end
		-- why their shrine is not to be had now
		local function theirWhy(spot)
			if num('wisdom_their', 1) <= 0 then return 'off' end
			for _, b in pairs(GetUnitList(UNIT_LIST_ENEMY_BUILDINGS) or {}) do
				if b ~= nil and not b:IsNull() and b:IsAlive() and b:IsTower() and GetUnitToLocationDistance(b, spot) <= GUARD then return 'tower' end
			end
			local dark = 0
			for _, e in ipairs(known()) do
				if e.ago > FOE_SECS then dark = dark + 1 elseif dist2(e.at, spot) <= FAR then return 'enemy near it' end
			end
			return dark > num('wisdom_their_dark', 1) and 'enemies unseen' or nil
		end
		-- a human near it keeps it, for a while; a bot on his way gives it up only to a human who is nearer than he is
		local function hold(s, now, d)
			if (s.human or 0) >= LINGER then return false end
			if d == nil then return humanNear(s.spot) end
			for i = 1, 5 do local m = GetTeamMember(i); if aliveHero(m) and actsHuman(m) and GetUnitToLocationDistance(m, s.spot) <= math.min(d, HUMAN_NEAR) then return true end end
			return false
		end
		local function why(m, s, list, core, now)
			local d = GetUnitToLocationDistance(m, s.spot)
			local e, seven = eta(m, d), s.c == 1
			if e > (core and num('wisdom_core', 10) or s.their and num('wisdom_their_walk', 30) or seven and 12 or longest(s.c)) then return 'too far' end
			local wait = num('wisdom_far_after', 60)
			if wait > 0 and not core and not s.their and e > num('wisdom_walk', 25) and now < s.mark + wait and not (s.old and now < s.mark) then return 'far, not yet' end -- so long a walk costs him more than it pays him: only when nobody nearer came, or before the mark for two shrines at once
			if hpOf(m) < (s.their and HEALTHY or 0.5) or m:WasRecentlyDamagedByAnyHero(3.0) then return 'hurt' end
			if foeWithin(m, 1200, list) then return 'enemy_near' end
			if T.AloneBars ~= nil and T.AloneBars(m, s.spot) then return 'alone' end -- E24
			local mode = m:GetActiveMode()
			if mode == BOT_MODE_ROSHAN then return 'Roshan' end
			if BUSY[mode] or (core and not IDLE[mode]) then return 'busy' end
			if core and #(m:GetNearbyLaneCreeps(1200, true) or {}) > 0 then return 'busy' end -- a wave to farm
			for i = 1, 5 do
				local a = GetTeamMember(i)
				if aliveHero(a) and a ~= m then
					local q = GetUnitToUnitDistance(a, m)
					if q <= 1500 and (foeWithin(a, 1600, list) or (seven and hpOf(a) < 0.5)) then return 'mate in a fight' end
					if q < 5000 and #a:GetNearbyHeroes(1500, true, BOT_MODE_NONE) >= 2 then return 'mate in a fight' end -- the same test as RuneGate
				end
			end
			if atSiege(m) then return 'siege with the team' end
			return company(m, fresh(m, now), false)
		end
		local function log(s, r, what, now)
			local xp = r ~= nil and xpOf(r) or nil
			print('[COACH] {"wisdom_end":"' .. (r ~= nil and heroName(r) or '?') .. '","cycle":' .. s.c .. ',"side":"' .. (s.their and 'enemy' or 'own') .. '","why":"' .. what .. '","stood":' .. string.format('%.1f', s.stood or 0) .. ',"both":' .. tostring(s.both == true) ..
				',"xp":' .. ((xp ~= nil and s.xp ~= nil) and math.floor(xp - s.xp) or -1) .. ',"secs":' .. string.format('%.1f', now - s.t0) .. ',"try":' .. s.tries .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
		end
		-- the end of a trip: 'stood' and 'taken' close the shrine, anything else leaves one more try after a pause
		local function stop(s, what, now)
			s.tries = s.tries + 1
			log(s, member(s.pid), what, now)
			if what == 'stood' or what == 'taken' or s.their or s.tries >= num('wisdom_tries', 2) then s.over = what end
			s.pid, s.on, s.inAt, s.stood, s.calm, s.pause, s.both = nil, false, nil, nil, {}, now + PAUSE, nil
		end
		-- somebody else who stood there long enough; never the runner
		local function watch(s, now, list)
			local here, ours, theirs, since = {}, false, false, {}
			for i = 1, 5 do local m = GetTeamMember(i); if aliveHero(m) and GetUnitToLocationDistance(m, s.spot) <= INSIDE then ours = true; if not s.on or m:GetPlayerID() ~= s.pid then here[m:GetPlayerID()] = heroName(m) end end end
			for _, e in ipairs(list) do if GetUnitToLocationDistance(e, s.spot) <= INSIDE then theirs = true; here[e:GetPlayerID()] = heroName(e) end end
			for pid, name in pairs(here) do
				since[pid] = not (ours and theirs) and (s.inside[pid] or now) or now
				if now - since[pid] >= 2.5 then
					if now < s.mark then s.old = false elseif now - math.max(since[pid], s.mark) >= 2.5 then s.taken = name end
				end
			end
			s.inside = since
		end
		local function trip(s, now, list)
			local r = member(s.pid)
			if not aliveHero(r) then stop(s, 'dead', now) return end
			if T.BackHolds(r) then stop(s, 'typed order', now) return end
			if T.AloneBars ~= nil and T.AloneBars(r, s.spot) then stop(s, 'alone', now) return end -- E24: "do not walk in alone" keeps him away from a group that is there
			local d, mate, next = GetUnitToLocationDistance(r, s.spot), false, s.mark + EVERY
			if d <= INSIDE then s.inAt = s.inAt or now else s.inAt = nil end
			if now >= next and not s.their then -- the mark passed while he walked or stood: the same trip serves the new shrine
				s.both = s.inAt ~= nil and next - s.inAt >= 3
				s.c, s.mark, s.taken, s.human, s.old, s.why = s.c + 1, next, nil, 0, false, {}
				next = s.mark + EVERY
			end
			if s.old and s.inAt ~= nil and now >= s.mark - 0.5 and s.mark - s.inAt >= 3 then s.both = true end
			local stood = s.inAt ~= nil and now - math.max(s.inAt, s.mark) or 0
			s.stood = math.max(s.stood or 0, stood)
			for i = 1, 5 do local m = GetTeamMember(i); if aliveHero(m) and m ~= r and GetUnitToUnitDistance(m, r) <= 900 then mate = true end end
			if stood >= STAND and (s.their or next - now > STAY_ON) then stop(s, 'stood', now)
			elseif hpOf(r) < 0.4 then stop(s, 'hurt', now)
			elseif not mate and foeWithin(r, 900, list) then stop(s, 'enemy', now)
			elseif s.taken ~= nil then stop(s, 'taken', now)
			elseif d > INSIDE and hold(s, now, d) then stop(s, 'human near', now)
			elseif now >= s.until_ then stop(s, 'time', now)
			elseif s.their and theirWhy(s.spot) == 'enemy near it' then stop(s, 'enemy', now)
			elseif d > INSIDE then
				local w = company(r, s.fresh, true)
				if w ~= nil then stop(s, w, now) end
			end
		end
		local function choose(s, now, list, all)
			local best, bestE, bestXp, near, nearD = nil, math.huge, math.huge, nil, math.huge
			for _, core in ipairs({ false, true }) do
				for i = 1, 5 do
					local m = GetTeamMember(i)
					if aliveHero(m) and m:IsBot() and not T.IsStandIn(m) and (rolePos(m) <= 3) == core and (best == nil or not core) then
						local pid, d = m:GetPlayerID(), GetUnitToLocationDistance(m, s.spot)
						if not core and d < nearD then near, nearD = m, d end
						local w = all or why(m, s, list, core, now)
						if w == nil then s.calm[pid] = s.calm[pid] or now else s.calm[pid] = nil end
						if w == nil and not core then s.support = now end
						if w == nil and now - s.calm[pid] >= CALM and not (core and now - (s.support or -99) < 2) then
							local e, xp = eta(m, d), xpOf(m) or 0
							if best == nil or e < bestE - SAME or (e < bestE + SAME and xp < bestXp) then best, bestE, bestXp = m, e, xp end
						end
					end
				end
			end
			return best, bestE, near
		end
		local function idle(s, now, list, dt)
			if s.over ~= nil or now < (s.pause or -1) then return end
			local human, all = humanTeam(), nil
			if s.taken then all = 'taken'
			elseif hold(s, now) then all = 'human near'
			elseif T.Caution() or T.BackActive() then all = 'typed order'
			elseif s.c == 1 and (human or num('wisdom_seven', 1) <= 0) then all = 'seven'
			elseif s.their then all = theirWhy(s.spot) end
			if all == nil then all = teamWhy({ lingers = true }, s.spot, list) end -- a call or a ping, enemies at the shrine; its "human near" is answered above
			all = all or baseWhy(list)
			if s.pid ~= nil then -- chosen, but another mode still has him
				local r = member(s.pid)
				local w = not aliveHero(r) and 'dead' or all or why(r, s, list, rolePos(r) <= 3, now)
				if w == nil and now - s.asked < WAITS then return end
				note(s, w or 'busy with something else', r ~= nil and heroName(r) or '', now, dt)
				if w == nil then s.pause = now + PAUSE / 2 end
				s.pid, s.calm = nil, {}
				return
			end
			local best, e, near = choose(s, now, list, all)
			if best == nil then
				if not s.their then note(s, near == nil and 'no support' or all or why(near, s, list, false, now) or 'waits', near ~= nil and heroName(near) or '', now, dt) end
				return
			end
			-- before the mark: so that he arrives on it, or 5 s before it if the old one may still be there. Beside humans: only for the old one
			local go = s.their or now >= s.mark + (human and num('wisdom_human', 120) or 0) or (now < s.mark and (s.old or not human) and now >= s.mark - e - (s.old and AHEAD or 0))
			if not go and human and now >= s.mark and s.mark + EVERY - now <= longest(s.c + 1) then go = true end
			if go then s.pid, s.asked, s.mode = best:GetPlayerID(), now, best:GetActiveMode() end
		end
		local function step(s, now, list)
			if now - s.at < 0.2 and now >= s.at then return end
			local dt = math.min(1, now - s.at)
			s.at = now
			watch(s, now, list)
			if now >= s.mark and humanNear(s.spot) then s.human = (s.human or 0) + dt end
			if s.on then trip(s, now, list) else idle(s, now, list, dt) end
		end
		local function fill(c, team, their) return { c = c, mark = EVERY * c, at = DotaTime(), why = {}, inside = {}, calm = {}, tries = 0, spot = SPOT[team], their = their } end
		local lastLook = {}
		local function lookPlus(now)
			local team = GetTeam()
			local l = lastLook[team]
			if l ~= nil and now >= l and now - l < 0.2 then return end
			lastLook[team] = now
			for i = 1, 5 do -- who came back from death, and when (as in look above)
				local m = GetTeamMember(i)
				if m ~= nil and not m:IsNull() then
					local pid = m:GetPlayerID()
					if not m:IsAlive() then dead[pid], back[pid] = true, nil elseif dead[pid] then dead[pid] = nil; back[pid] = m:DistanceFromFountain() <= 1500 and now or nil end
				end
			end
			local s, list, e = OWN[team], seenFoes(), THEIR[team]
			local c = math.floor((now + longest(math.floor(now / EVERY) + 1) + AHEAD + CALM) / EVERY) -- the shrine to think about: the next one from a walk before its mark
			if c >= 1 and (s == nil or (s.c < c and not s.on)) then
				local old = s == nil and c > 1 or s ~= nil and s.taken == nil and s.over ~= 'stood'
				if s ~= nil and old then sayNo(s, now) end -- one line for every shrine we left, and why
				s = fill(c, team, false); s.old = old and c > 1
				OWN[team] = s
			end
			if s ~= nil then step(s, now, list) end
			c = math.floor(now / EVERY)
			if c >= 2 and num('wisdom_their', 1) > 0 then
				if e == nil or (e.c < c and not e.on) then e = fill(c, team == TEAM_RADIANT and TEAM_DIRE or TEAM_RADIANT, true); THEIR[team] = e end
				if s ~= nil and s.pid ~= nil and not e.on then e.pid = nil else step(e, now, list) end -- ours first
			end
		end
		local function mine(bot)
			for _, s in ipairs({ OWN[GetTeam()] or false, THEIR[GetTeam()] or false }) do if s and s.over == nil and s.pid == bot:GetPlayerID() then return s end end
		end
		local desire0, final0, think0 = T.WisdomDesire, T.WisdomFinal, T.WisdomThink
		function T.WisdomDesire(bot)
			if not plus() then return desire0(bot) end
			if bot == nil then return 0 end
			bot.__ltWisdom, bot.__ltWisSpot = nil, nil
			if off() then return 0 end
			lookPlus(DotaTime())
			local s = bot:IsAlive() and mine(bot) or nil
			if s == nil then return 0 end
			bot.__ltWisdom, bot.__ltWisSpot = true, s.spot -- the first is read by RuneGate in this same question
			return (s.on or bot:GetActiveMode() == BOT_MODE_RUNE) and 0.75 or 0.9
		end
		function T.WisdomFinal(bot, d) if not plus() then final0(bot, d) end end
		function T.WisdomThink(bot)
			if not plus() then return think0(bot) end
			local s, now = mine(bot), DotaTime()
			if s == nil then return false end
			if bot:IsChanneling() or bot:IsUsingAbility() or bot:IsCastingAbility() then return true end -- let it finish
			if not s.on then
				local d, mate = GetUnitToLocationDistance(bot, s.spot), nearestAllyDist(bot)
				local e = eta(bot, d)
				s.on, s.t0, s.xp, s.fresh, s.until_ = true, now, xpOf(bot), fresh(bot, now), now + 1.3 * e + 12 + math.max(0, s.mark - now - e)
				print('[COACH] {"wisdom":"' .. heroName(bot) .. '","cycle":' .. s.c .. ',"side":"' .. (s.their and 'enemy' or 'own') .. '","try":' .. (s.tries + 1) .. ',"old":' .. tostring(s.old == true) .. ',"pos":' .. rolePos(bot) .. ',"dist":' .. math.floor(d) .. ',"eta":' .. math.floor(e) ..
					',"hp":' .. math.floor(100 * hpOf(bot)) .. ',"mate":' .. (mate < 99999 and math.floor(mate) or -1) .. ',"mode":' .. tostring(s.mode) .. ',"unseen":' .. enemiesMissing() .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
			end
			bot:Action_MoveToLocation(s.spot)
			return true
		end
	end
end

-- ===================== DO NOT WALK IN ALONE (E22, 2026-12-25): all of it in FuncLib/alone.lua =====================
do local ok, e = pcall(function() require(GetScriptDirectory() .. '/FuncLib/alone')(T, { num = num, dist2 = dist2, aliveHero = aliveHero, ourAncient = ourAncient, TEST = TEST }) end)
	if not ok then print('[COACH] {"lt_error":"alone","msg":"' .. string.gsub(tostring(e), '"', "'") .. '"}') end end

-- ===================== THE CARRY FARMS ALONE UNTIL HE IS STRONG (E27, 2026-12-26): all of it in FuncLib/solo.lua =====================
do local ok, e = pcall(function() require(GetScriptDirectory() .. '/FuncLib/solo')(T, { num = num, dist2 = dist2, aliveHero = aliveHero, ourAncient = ourAncient, rolePos = rolePos, humanTeam = humanTeam }) end)
	if not ok then print('[COACH] {"lt_error":"solo","msg":"' .. string.gsub(tostring(e), '"', "'") .. '"}') end end

-- ===================== ELBOW ROOM (E28, 2026-12-26): all of it in FuncLib/space.lua =====================
do local ok, e = pcall(function() require(GetScriptDirectory() .. '/FuncLib/space')(T, { num = num, dist2 = dist2, aliveHero = aliveHero }) end)
	if not ok then print('[COACH] {"lt_error":"space","msg":"' .. string.gsub(tostring(e), '"', "'") .. '"}') end end

-- ===================== WHO STEERS (2026-12-22): one log line per mode change, logging only =====================
-- [COACH] {"mode_change":hero,"from","to","des","by","by_age","skipped","t","team"}: des = the winning desire; by = our rule that
-- last changed the desire of the winning mode and by_age = seconds since it did (over ~1 s: it was not acting any more).
-- Sticky's +0.15 and the defend scaling (it does not know its lane) are not tracked. At most one line per 2 s per bot;
-- skipped = changes not printed since the last line.
do
	local PUSH = { [LANE_TOP] = BOT_MODE_PUSH_TOWER_TOP, [LANE_MID] = BOT_MODE_PUSH_TOWER_MID, [LANE_BOT] = BOT_MODE_PUSH_TOWER_BOT }
	local DEFEND = { [LANE_TOP] = BOT_MODE_DEFEND_TOWER_TOP, [LANE_MID] = BOT_MODE_DEFEND_TOWER_MID, [LANE_BOT] = BOT_MODE_DEFEND_TOWER_BOT }
	local ERRAND = { farm = BOT_MODE_FARM, ward = BOT_MODE_WARD, rune = BOT_MODE_RUNE, shop = BOT_MODE_SECRET_SHOP, fight = BOT_MODE_TEAM_ROAM }
	function T.MarkBy(bot, mode, name)
		if bot == nil or mode == nil then return end
		bot.__ltBy, bot.__ltByAt = bot.__ltBy or {}, bot.__ltByAt or {}
		bot.__ltBy[mode], bot.__ltByAt[mode] = name, DotaTime()
	end
	function T.LogModeChange(bot, from, to, now)
		if now - (bot.__ltModeLog or -1000) < 2 then bot.__ltModeSkip = (bot.__ltModeSkip or 0) + 1; return end
		bot.__ltModeLog = now
		local ok, des = pcall(bot.GetActiveModeDesire, bot)
		local by, at = (bot.__ltBy or {})[to], (bot.__ltByAt or {})[to]
		print('[COACH] {"mode_change":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","from":' .. (from ~= nil and tostring(from) or 'null') ..
			',"to":' .. tostring(to) .. ',"des":' .. string.format('%.2f', (ok and type(des) == 'number') and des or -1) ..
			',"by":"' .. (by or 'none') .. '","by_age":' .. string.format('%.1f', at ~= nil and now - at or -1) ..
			',"skipped":' .. (bot.__ltModeSkip or 0) .. ',"t":' .. math.floor(now) .. ',"team":' .. GetTeam() .. '}')
		bot.__ltModeSkip = 0
	end
	-- desire rules: first argument after bot is the desire (at = 1) or it follows the lane (at = 2)
	local function watch(name, at, modeOf)
		local f = T[name]
		if f == nil then return end
		T[name] = function(bot, a, b, c)
			local d = f(bot, a, b, c)
			local before = (at == 1) and a or b
			if d ~= nil and d ~= before then T.MarkBy(bot, modeOf(a, b, c), name) end
			return d
		end
	end
	local function retreat() return BOT_MODE_RETREAT end
	local function push(lane) return PUSH[lane] end
	watch('SiegeRetreat', 1, retreat)
	watch('FightRetreat', 1, retreat)
	watch('FightAttack', 1, function() return BOT_MODE_ATTACK end)
	watch('GankDial', 1, function() return BOT_MODE_TEAM_ROAM end)
	watch('FarmBias', 1, function() return BOT_MODE_FARM end)
	watch('RuneGate', 1, function() return BOT_MODE_RUNE end)
	watch('WardGate', 1, function() return BOT_MODE_WARD end)
	watch('RoshanGate', 1, function() return BOT_MODE_ROSHAN end)
	watch('LaneBias', 2, function(lane, _, isPush) if isPush then return PUSH[lane] end return DEFEND[lane] end)
	watch('AdvantageBias', 2, push)
	watch('PushDials', 2, push)
	watch('FinishTower', 2, push)
	watch('RoomCheck', 1, function(_, kind, dest)
		if kind == 'push' then return PUSH[dest] elseif kind == 'defend' then return DEFEND[dest] end
		return ERRAND[kind]
	end)
	-- walk rules (they return a desire and a target): any of them above 0 is what assemble may follow
	for _, name in ipairs({ 'ChaseDesire', 'LaneBuddyDesire', 'CallDesire', 'RegroupDesire', 'FollowDesire' }) do
		local f = T[name]
		if f ~= nil then
			T[name] = function(bot)
				local d, p = f(bot)
				if d ~= nil and d > 0 then T.MarkBy(bot, BOT_MODE_ASSEMBLE, name) end
				return d, p
			end
		end
	end
end

-- ===================== THE DECISION RECORDER (E29, 2026-12-26): log lines only, all of it in FuncLib/recorder.lua. Must stay last. =====================
do local ok, e = pcall(function() require(GetScriptDirectory() .. '/FuncLib/recorder')(T, { num = num, dist2 = dist2, aliveHero = aliveHero, FO = FO }) end)
	if not ok then print('[COACH] {"lt_error":"recorder","part":"load","msg":"' .. string.gsub(tostring(e), '"', "'") .. '"}') end end

return T
