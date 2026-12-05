-- ===========================================================================
-- coach_link.lua  (local, 2026-11-28) - file-based live dials, no networking.
-- Dota blocks bot scripts from network connections, so everything goes through
-- files on this computer:
--   IN : the coach program writes bots/coach_dials.lua; each bot re-reads it
--        every few seconds with dofile and picks out its team's and hero's dials.
--   OUT: one bot per team prints a status line starting with [COACH] every few
--        seconds; Dota writes it to console.log (needs the -condebug launch
--        option) and the coach program reads it from there.
-- With no coach_dials.lua present, bots keep the default dials (old behavior).
-- ===========================================================================
local CoachLink = {}
local JSON = require(GetScriptDirectory() .. '/ts_libs/utils/json')

local DIALS_FILE = GetScriptDirectory() .. '/coach_dials'
local READ_EVERY, REPORT_EVERY = 3.0, 5.0
local lastRead, lastReport = -1000, -1000
CoachLink.teamDials, CoachLink.heroDials, CoachLink.version = nil, nil, nil
CoachLink.readOk = nil

local function shortName(n) return (string.gsub(n or '', 'npc_dota_hero_', '')) end

local function merge(into, from)
	if type(from) ~= 'table' then return end
	for k, v in pairs(from) do into[k] = v end
end

local function readDials(bot)
	local ok, data = pcall(dofile, DIALS_FILE)
	if not ok or type(data) ~= 'table' then
		CoachLink.readOk = false
		CoachLink.teamDials, CoachLink.heroDials = nil, nil
		return
	end
	CoachLink.readOk = true
	local teamName = (GetTeam() == TEAM_RADIANT) and 'radiant' or 'dire'
	local name = bot:GetUnitName()
	local team, hero = {}, {}
	for _, scope in ipairs({ 'both', teamName }) do
		local block = data[scope]
		if type(block) == 'table' then
			merge(team, block.team)
			if type(block.heroes) == 'table' then
				merge(hero, block.heroes[shortName(name)])
				merge(hero, block.heroes[name])
			end
		end
	end
	CoachLink.teamDials, CoachLink.heroDials, CoachLink.version = team, hero, data.v
end

local function safe(f, ...) local ok, v = pcall(f, ...); if ok then return v end return nil end
local function itemsOf(u)
	local out = {}
	for slot = 0, 5 do
		local it = safe(u.GetItemInSlot, u, slot)
		if it ~= nil and not it:IsNull() then table.insert(out, string.gsub(it:GetName(), 'item_', '')) end
	end
	local nt = safe(u.GetItemInSlot, u, 16) -- neutral item
	if nt ~= nil and not nt:IsNull() then table.insert(out, 'n:' .. string.gsub(nt:GetName(), 'item_', '')) end
	return out
end
-- ultimate: -1 not learned, 0 ready, >0 seconds of cooldown left
local function ultState(u)
	for i = 0, 23 do
		local ab = safe(u.GetAbilityInSlot, u, i)
		if ab ~= nil and not ab:IsNull() and safe(ab.IsUltimate, ab) then
			if (safe(ab.GetLevel, ab) or 0) <= 0 then return -1 end
			local cd = safe(ab.GetCooldownTimeRemaining, ab) or 0
			local manaOk = (safe(ab.GetManaCost, ab) or 0) <= (safe(u.GetMana, u) or 0)
			if cd <= 0 and not manaOk then return 0.5 end -- off cooldown, short on mana
			return math.floor(cd)
		end
	end
	return nil
end
local enemyItemsSeen = {}
-- Our own heroes: everything the team knows about itself.
local function unitInfo(u)
	if u == nil or u:IsNull() then return nil end
	local l = u:GetLocation()
	local pid = safe(u.GetPlayerID, u)
	local t = { n = shortName(u:GetUnitName()), b = u:IsBot(), a = u:IsAlive(), lv = u:GetLevel(),
		hp = math.floor(100 * u:GetHealth() / math.max(1, u:GetMaxHealth())),
		mp = math.floor(100 * (safe(u.GetMana, u) or 0) / math.max(1, safe(u.GetMaxMana, u) or 1)),
		x = math.floor(l.x), y = math.floor(l.y), m = u.GetActiveMode and u:GetActiveMode() or nil }
	t.g = safe(u.GetGold, u)
	t.nw = safe(u.GetNetWorth, u)
	t.it = itemsOf(u)
	t.ult = ultState(u)
	t.bb = safe(u.HasBuyback, u)
	t.spd = safe(u.GetCurrentMovementSpeed, u)
	t.dmg = safe(u.GetAttackDamage, u)
	t.arm = safe(function() return math.floor(u:GetArmor()) end)
	if pid ~= nil then
		t.k = safe(GetHeroKills, pid); t.d = safe(GetHeroDeaths, pid); t.as = safe(GetHeroAssists, pid)
	end
	if not t.a then t.rs = safe(function() return math.floor(u:GetRespawnTime()) end) end
	return t
end

local function isTeamReporter(bot)
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and m:IsBot() then return m == bot end
	end
	return false
end

local function report(bot)
	local s = { t = math.floor(DotaTime()), team = GetTeam(), v = CoachLink.version, read = CoachLink.readOk, allies = {}, enemies = {} }
	for i = 1, 5 do local u = unitInfo(GetTeamMember(i)); if u then table.insert(s.allies, u) end end
	for _, pid in pairs(GetTeamPlayers(GetOpposingTeam())) do
		local e = { a = IsHeroAlive(pid) }
		e.k = safe(GetHeroKills, pid); e.d = safe(GetHeroDeaths, pid); e.as = safe(GetHeroAssists, pid) -- scoreboard
		pcall(function() e.lv = GetHeroLevel(pid) end) -- scoreboard level, visible to every player
		pcall(function() e.n = string.gsub(GetSelectedHeroName(pid) or '', 'npc_dota_hero_', '') end)
		local info = GetHeroLastSeenInfo(pid)
		if info ~= nil and info[1] ~= nil then
			e.ago = math.floor(info[1].time_since_seen or -1)
			if info[1].location then e.x = math.floor(info[1].location.x); e.y = math.floor(info[1].location.y) end
		end
		for _, u in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do
			if u ~= nil and not u:IsNull() and not u:IsIllusion() and safe(u.GetPlayerID, u) == pid then
				e.hp = math.floor(100 * u:GetHealth() / math.max(1, u:GetMaxHealth()))
				e.mp = math.floor(100 * (safe(u.GetMana, u) or 0) / math.max(1, safe(u.GetMaxMana, u) or 1))
				enemyItemsSeen[pid] = itemsOf(u)
				e.spd = safe(u.GetCurrentMovementSpeed, u)
			end
		end
		e.it = enemyItemsSeen[pid] -- last items seen on them
		table.insert(s.enemies, e)
	end
	local function bstate(team)
		local out = {}
		for _, id in ipairs({ TOWER_TOP_1, TOWER_TOP_2, TOWER_TOP_3, TOWER_MID_1, TOWER_MID_2, TOWER_MID_3, TOWER_BOT_1, TOWER_BOT_2, TOWER_BOT_3, TOWER_BASE_1, TOWER_BASE_2 }) do
			local tw = safe(GetTower, team, id)
			out['t' .. id] = (tw ~= nil and not tw:IsNull() and tw:IsAlive()) and math.floor(100 * tw:GetHealth() / tw:GetMaxHealth()) or 0
		end
		for _, id in ipairs({ BARRACKS_TOP_MELEE, BARRACKS_TOP_RANGED, BARRACKS_MID_MELEE, BARRACKS_MID_RANGED, BARRACKS_BOT_MELEE, BARRACKS_BOT_RANGED }) do
			local br = safe(GetBarracks, team, id)
			out['b' .. id] = (br ~= nil and not br:IsNull() and br:IsAlive()) and math.floor(100 * br:GetHealth() / br:GetMaxHealth()) or 0
		end
		local an = safe(GetAncient, team)
		out.anc = (an ~= nil and not an:IsNull()) and math.floor(100 * an:GetHealth() / an:GetMaxHealth()) or 0
		return out
	end
	s.ours, s.theirs = safe(bstate, GetTeam()), safe(bstate, GetOpposingTeam())
	s.rosh_killed = safe(GetRoshanKillTime)
	s.glyph = safe(GetGlyphCooldown)
	s.day = safe(GetTimeOfDay)
	print('[COACH] ' .. JSON.encode(s))
end

function CoachLink.Tick(bot)
	if bot == nil or not bot:IsBot() then return end
	local now = DotaTime()
	if now - lastRead >= READ_EVERY then
		lastRead = now
		readDials(bot)
	end
	if now - lastReport >= REPORT_EVERY and isTeamReporter(bot) then
		lastReport = now
		pcall(report, bot)
	end
end

-- Read a dial: hero setting first, then team setting, then the default.
function CoachLink.Dial(name, default)
	local h, t = CoachLink.heroDials, CoachLink.teamDials
	if h ~= nil and h[name] ~= nil then return h[name] end
	if t ~= nil and t[name] ~= nil then return t[name] end
	return default
end

return CoachLink
