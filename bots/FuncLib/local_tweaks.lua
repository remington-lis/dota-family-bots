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
-- Which of our bots a chat message names ("wd", "witch", "ss", "shaman", "zeus"), or nil.
function T.BotNamedIn(text)
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() and m:IsBot() then
			local name = string.gsub(m:GetUnitName(), 'npc_dota_hero_', '')
			local initials = ''
			for part in string.gmatch(name, '[^_]+') do initials = initials .. part:sub(1, 1) end
			for word in string.gmatch(text, '%a+') do
				if word ~= 'top' and word ~= 'mid' and word ~= 'bot' and word ~= 'go' and word ~= 'we' then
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
	if DotaTime() < 150 and lane ~= nil and GetTeamForPlayer(pid) == GetTeam() and pidActsHuman(pid) then
		local target = T.BotNamedIn(text)
		if target ~= nil then
			__LT_BOT_ORDER = __LT_BOT_ORDER or {}
			__LT_BOT_ORDER[target:GetUnitName()] = lane
			pcall(function() target:ActionImmediate_Chat('ok - going ' .. lane, false) end)
			return
		end
	end
	if DotaTime() < 150 and lane ~= nil then
		__LT_LANE_CLAIM = __LT_LANE_CLAIM or {}
		if text:match('we') or text:match('us') then __LT_LANE_CLAIM.all = lane else __LT_LANE_CLAIM[pid] = lane end
	end
	local function at(kind, say, secs)
		local loc = who ~= nil and who:GetLocation() or nil
		if loc == nil then return end
		chatCall = { kind = kind, x = loc.x, y = loc.y, expires = now + secs, time = gt, id = 'h' .. math.floor(gt * 10), say = say }
	end
	-- Words anywhere in the message count, so normal talk works ("gank mid", "lets go bot",
	-- "we're pushing top", "group up", "smoke", "careful"). %f frontiers = whole words only.
	local function w(word) return text:match('%f[%a]' .. word .. '%f[%A]') ~= nil end
	local function any(list) for _, x in ipairs(list) do if w(x) then return true end end return false end
	local wordCount = select(2, text:gsub('%S+', ''))
	if any({ 'push', 'pushing', 'siege', 'hit', 'take' }) and lane ~= nil then
		chatCall = { kind = 'push', lane = lane, expires = now + 60, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - pushing ' .. lane }
	elseif any({ 'def', 'defend', 'defending', 'protect', 'save' }) and lane ~= nil then
		chatCall = { kind = 'defend', lane = lane, expires = now + 45, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - defending ' .. lane }
	elseif any({ 'back', 'retreat', 'run', 'fall', 'disengage', 'abort' }) or (wordCount == 1 and w('b')) then
		cautionUntil = now + 30
		at('group', 'ok - backing off', 20)
	elseif any({ 'care', 'careful', 'miss', 'missing', 'ss', 'mia' }) then
		cautionUntil = now + 30
		chatCall = { kind = 'note', expires = now + 1, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - careful', noMove = true }
	elseif text:match('rosh') then
		roshUntil = now + 60
		chatCall = { kind = 'note', expires = now + 1, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - Roshan', noMove = true }
	elseif lane ~= nil and DotaTime() > 150 and (wordCount <= 2 or any({ 'gank', 'go', 'going', 'lets', 'let', 'come', 'group', 'meet', 'rotate', 'tp', 'head', 'heading', 'move', 'all', 'everyone', 'fight' })) then
		-- "gank bot", "going top", or just "mid": the team is heading to that lane
		chatCall = { kind = 'group', lane = lane, expires = now + 40, time = gt, id = 'h' .. math.floor(gt * 10), say = 'ok - heading ' .. lane }
	elseif any({ 'come', 'group', 'gather', 'help', 'here', 'smoke', 'gank', 'fight', 'regroup', 'follow' }) then
		at('group', 'ok - coming to you', 30)
	end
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
			pcall(function() bot:ActionImmediate_Chat('Which lanes are you taking? Type top / mid / bot (or "we bot") and we will fill the rest.', false) end)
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
	print('[COACH] {"snap":' .. math.floor(DotaTime()) .. ',"team":' .. GetTeam() .. ',"us":"' .. table.concat(parts, ' ') .. '","seen":"' .. table.concat(seen, ' ') .. '"}')
end
-- The stand-in "human" (practice games only) acts like one: says its lane before the horn,
-- and pings where it is fighting, so teammates' human-team logic gets exercised.
function T.StandInAct(bot)
	if not T.IsStandIn(bot) then return end
	local now = DotaTime()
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
				and GameTime() - p.time < pingSecs and (best == nil or p.time > best.time) then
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
	local anc = GetAncient(GetOpposingTeam())
	if anc == nil or GetUnitToUnitDistance(bot, anc) > 4500 then return desire end
	if anc:GetHealth() < 0.15 * anc:GetMaxHealth() then return desire end -- finishing it: stay
	local ours = 0
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and m:IsAlive() and GetUnitToUnitDistance(m, bot) < 2500 then ours = ours + 1 end end
	local theirs = enemiesBackWithin(12)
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
	if lead <= 0 or (lead == 1 and not finishing) or (stalled and not finishing) then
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
			print('[COACH] {"siege_leave":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","ours":' .. ours .. ',"theirs":' .. theirs .. ',"stalled":' .. tostring(stalled) .. ',"step":false,"t":' .. math.floor(DotaTime()) .. '}')
			return desire
		end
		bot.__ltSiegeHold = DotaTime() + 4
		print('[COACH] {"siege_leave":"' .. string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '') .. '","ours":' .. ours .. ',"theirs":' .. theirs .. ',"stalled":' .. tostring(stalled) .. ',"t":' .. math.floor(DotaTime()) .. '}')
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

-- Returns odds (ours / theirs), the bar to clear, and visible enemies counted.
function T.FightOdds(bot, loc)
	loc = loc or bot:GetLocation()
	local theirs, enemies = 0, 0
	for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
		if aliveHero(e) and not e:IsIllusion() and GetUnitToLocationDistance(e, loc) < 1600 then
			theirs = theirs + power(e); enemies = enemies + 1
		end
	end
	if enemies == 0 then return 99, 1, 0 end
	local ours, friends = 0, 0
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if aliveHero(m) and GetUnitToLocationDistance(m, loc) < 1300 then
			ours = ours + power(m); if m ~= bot then friends = friends + 1 end
		end
	end
	-- defender's advantage: our tower, and more on our high ground
	local anc = ourAncient()
	if anc ~= nil and GetUnitToLocationDistance(anc, loc) < 3600 then
		ours = ours * 1.5
	else
		for _, t in pairs(GetUnitList(UNIT_LIST_ALLIED_BUILDINGS)) do
			if t ~= nil and not t:IsNull() and t:IsAlive() and t:IsTower() and GetUnitToLocationDistance(t, loc) < 900 then
				ours = ours * 1.25; break
			end
		end
	end
	local need = num('fight_need', 1.0)
	if levelGap() >= 1.5 then need = need + 0.25 end          -- behind: be pickier
	if friends == 0 and enemies >= 2 then need = need + 0.4 end -- alone vs a group: much pickier
	if T.Caution and T.Caution() then need = need + 0.2 end      -- a teammate said care / miss / back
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
			if big < 2 then need = need + num('midgame_restraint', 0.15) end
		end
	end
	return ours / math.max(0.1, theirs), need, enemies, ours, theirs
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
		print('[COACH] {"fight_call":"' .. kind .. '","odds":' .. string.format('%.2f', odds) .. ',"need":' .. string.format('%.2f', need) .. ',"t":' .. math.floor(now) .. '}')
	end
	return kind
end
function T.FightRetreat(bot, desire)
	if desire == nil or bot == nil or not bot:IsAlive() or not fightCare() then return desire end
	local odds, need, enemies = T.FightOdds(bot)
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
	do local ok, f = pcall(T.ExposedFactor, bot); if ok and f ~= nil and f < 1 then return desire * f end end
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

-- ===================== AUTO LANES (2026-11-30) =====================
-- Bots fill the lanes the humans leave open, by themselves, every game:
--   humans' lanes come from chat ("we are top"), then from where they actually stand;
--   with nothing to go on, humans are assumed to take the safe lane.
--   Mid gets a bot core if no human is mid, the offlane gets a bot core if empty,
--   supports go to a lane with a lone hero. Coach "positions" dial still overrides.
-- Runs in each bot's own turn (laning GetDesire), so every bot applies its own role.
local LANE_NAMES = { top = LANE_TOP, mid = LANE_MID, bot = LANE_BOT }
local function sideLanes()
	if GetTeam() == TEAM_RADIANT then return LANE_BOT, LANE_TOP end -- safe, off
	return LANE_TOP, LANE_BOT
end
local function humanLane(m)
	local claim = __LT_LANE_CLAIM
	if claim ~= nil then
		local c = claim[m:GetPlayerID()] or claim.all
		if c ~= nil and LANE_NAMES[c] ~= nil then return LANE_NAMES[c] end
	end
	-- No guessing from where a human walks (it re-shuffled bots every game): no chat = safe lane.
	return (sideLanes())
end
local origPos = {}
local autoPlan, autoPlanAt = nil, -1000
local function planLanes()
	if autoPlan ~= nil and DotaTime() - autoPlanAt < 2 then return autoPlan end
	local safe, off = sideLanes()
	local count = { [LANE_TOP] = 0, [LANE_MID] = 0, [LANE_BOT] = 0 }
	local bots = {}
	local orders = __LT_BOT_ORDER or {}
	local ordered = {}
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() then
			local o = (m:IsBot() and not actsHuman(m)) and LANE_NAMES[orders[m:GetUnitName()] or ''] or nil
			if o ~= nil then table.insert(ordered, { m, o }); count[o] = count[o] + 1
			elseif not actsHuman(m) then table.insert(bots, m) else local ln = humanLane(m); count[ln] = count[ln] + 1 end
		end
	end
	local plan = {}
	for _, e in ipairs(ordered) do
		local ln = e[2]
		local others = count[ln] - 1 -- heroes already in that lane besides this bot
		if ln == LANE_MID then plan[e[1]:GetUnitName()] = 2
		elseif ln == safe then plan[e[1]:GetUnitName()] = (others >= 1) and 5 or 1
		else plan[e[1]:GetUnitName()] = (others >= 1) and 4 or 3 end
	end
	local slots = {}
	if count[LANE_MID] == 0 then table.insert(slots, 2) end
	if count[off] == 0 then table.insert(slots, 3) end
	if count[safe] == 0 then table.insert(slots, 1) end
	if count[safe] == 1 then table.insert(slots, 5) end
	if count[off] == 1 or (count[off] == 0 and #bots >= 3) then table.insert(slots, 4) end
	local function has(r) for _, v in ipairs(slots) do if v == r then return true end end return false end
	while #slots < #bots do
		local offN = count[off] + (has(3) and 1 or 0) + (has(4) and 1 or 0)
		local safeN = count[safe] + (has(1) and 1 or 0) + (has(5) and 1 or 0)
		if not has(4) and offN < 2 then table.insert(slots, 4)
		elseif not has(5) and safeN < 2 then table.insert(slots, 5)
		else table.insert(slots, has(4) and 5 or 4) end -- every lane already has two: roam as a support
	end
	-- cores (1-3) to the bots built most like cores, supports to the most support-like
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
		if ci <= #cores then plan[b:GetUnitName()] = cores[ci]; ci = ci + 1 else plan[b:GetUnitName()] = sups[si]; si = si + 1 end
	end
	autoPlan, autoPlanAt = plan, DotaTime()
	return plan
end

function T.AutoLane(bot)
	if bot == nil or bot:IsNull() or not bot:IsBot() or T.IsStandIn(bot) or num('auto_lanes', 1) <= 0 then return end
	if DotaTime() > num('auto_lanes_until', 150) then if DotaTime() < 150 then T.ReinstallChat_safe() end return end
	do -- all-bot team: keep the bot script's own lane plan
		local human = false
		for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and actsHuman(m) then human = true end end
		if not human then return end
	end
	T.ReinstallChat_safe()
	pcall(T.AskLanes, bot)
	local name = bot:GetUnitName()
	if origPos[name] == nil then
		local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
		local p = nil
		if okR and Role ~= nil and Role.GetPosition ~= nil then local ok2, v = pcall(Role.GetPosition, bot); if ok2 then p = v end end
		origPos[name] = p or 3
	end
	local want = nil
	local fixedAll = __LT_COACH_POS -- set by the coach file on each read: { [team] = {hero = pos} }
	local data = type(fixedAll) == 'table' and fixedAll[GetTeam()] or nil
	if type(data) == 'table' then want = data[string.gsub(name, 'npc_dota_hero_', '')] end
	if type(want) ~= 'number' then
		local planned = planLanes()[name]
		if bot.assignedRole ~= nil and planned ~= nil and planned ~= bot.assignedRole and DotaTime() > 0 then
			if bot.__ltPendingRole ~= planned then bot.__ltPendingRole, bot.__ltPendingAt = planned, DotaTime() end
			if DotaTime() - (bot.__ltPendingAt or 0) < 0 then planned = bot.assignedRole end -- wait: humans may still be walking
		else
			bot.__ltPendingRole = nil
		end
		want = planned
	end
	if type(want) ~= 'number' then return end
	if bot.assignedRole ~= want then
		bot.assignedRole = want
		print('[COACH] {"lane_role":"' .. string.gsub(name, 'npc_dota_hero_', '') .. '","pos":' .. want .. ',"t":' .. math.floor(DotaTime()) .. ',"listener":' .. GetTeam() .. '}')
	end
	pcall(T.AnnounceLane, bot, want)
	if GetGameState() == GAME_STATE_GAME_IN_PROGRESS and DotaTime() > 20 and bot.__ltListRole ~= want then
		bot.__ltListRole = want
		bot.needPurchaseRebuild = true -- the bot script rebuilds its item list for the new position
	end
	-- before the horn the game walks bots by the team role table: keep it in step
	if GetGameState() == GAME_STATE_PRE_GAME then
		pcall(function()
			local Role = require(GetScriptDirectory() .. '/FuncLib/systems/role')
			local key = (GetTeam() == TEAM_RADIANT) and 'TEAM_RADIANT' or 'TEAM_DIRE'
			for slot, pid in ipairs(GetTeamPlayers(GetTeam())) do
				if pid == bot:GetPlayerID() and Role.RoleAssignment and Role.RoleAssignment[key] then Role.RoleAssignment[key][slot] = want end
			end
		end)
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
	local lane = ((GetTeam() == TEAM_RADIANT) and laneOfRoleRad or laneOfRoleDire)[pos]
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
local function owns(bot, item)
	if bot:FindItemSlot(item) >= 0 then return true end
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
		local has = bot:FindItemSlot(w) >= 0
		if has then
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

return T
