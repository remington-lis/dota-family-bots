-- Live code each bot runs every ~3 s (prepended to coach_dials.lua by coach.py).
local okb, b = pcall(GetBot)
if okb and b ~= nil and not b:IsNull() and b:IsBot() then

	-- 1. Coach positions (dials.json "positions") are applied by each bot's own code (local_tweaks AutoLane).

	-- 2. Team chat: bots on a team with human players say what they are doing
	--    when they switch to something worth knowing (at most every 25 s each).
	local hasHuman = false
	for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsBot() then hasHuman = true end end
	if hasHuman and b:IsAlive() and DotaTime() > 0 then
		local say = {}
		local function add(k, txt) if k ~= nil then say[k] = txt end end
		add(BOT_MODE_PUSH_TOWER_TOP, 'pushing top'); add(BOT_MODE_PUSH_TOWER_MID, 'pushing mid'); add(BOT_MODE_PUSH_TOWER_BOT, 'pushing bot')
		add(BOT_MODE_DEFEND_TOWER_TOP, 'defending top'); add(BOT_MODE_DEFEND_TOWER_MID, 'defending mid'); add(BOT_MODE_DEFEND_TOWER_BOT, 'defending bot')
		add(BOT_MODE_TEAM_ROAM, 'joining the fight'); add(BOT_MODE_ROAM, 'going for a gank'); add(BOT_MODE_ROSHAN, 'going Roshan')
		add(BOT_MODE_RETREAT, 'backing off'); add(BOT_MODE_ASSEMBLE, 'coming to you'); add(BOT_MODE_FARM, 'farming')
		local mode = b:GetActiveMode()
		local text = say[mode]
		local now = DotaTime()
		if text ~= nil and mode ~= b.__chatMode and now - (b.__chatAt or -100) > 25 then
			b.__chatMode, b.__chatAt = mode, now
			local where = ''
			if mode == BOT_MODE_FARM or mode == BOT_MODE_RETREAT then
				local hp = math.floor(100 * b:GetHealth() / math.max(1, b:GetMaxHealth()))
				if mode == BOT_MODE_RETREAT then where = ' (' .. hp .. '% hp)' end
			end
			pcall(function() b:ActionImmediate_Chat(text .. where, false) end)
		elseif mode ~= b.__chatMode and text == nil then
			b.__chatMode = mode
		end
	end
end

-- Publish the coach's fixed positions for the bots' own lane code (manual override of auto lanes).
__LT_COACH_POS = __LT_COACH_POS or {}
do
	local teamName = (GetTeam() == TEAM_RADIANT) and 'radiant' or 'dire'
	if type(__positions) == 'table' then __LT_COACH_POS[GetTeam()] = __positions[teamName] end
end

-- Fallback for games whose bot code predates AutoLane: the shared role lookup reads the coach positions.
do
	local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
	if okR and type(Role) == 'table' and Role.GetPosition ~= nil and not Role.__ltPatched4 then
		Role.__ltPatched4 = true
		local orig = Role.GetPosition
		Role.GetPosition = function(u)
			if u ~= nil and GetGameState() ~= GAME_STATE_PRE_GAME then
				local ok, want = pcall(function()
					if not u:IsBot() then return nil end
					local tt = __LT_COACH_POS and __LT_COACH_POS[u:GetTeam()]
					return type(tt) == 'table' and tt[string.gsub(u:GetUnitName(), 'npc_dota_hero_', '')] or nil
				end)
				if ok and type(want) == 'number' and want >= 1 and want <= 5 then return want end
			end
			return orig(u)
		end
	end
end

-- Glyph watch: log when this team's glyph gets used (read every ~3 s), and what was under attack.
do
	local key = '__LT_GLYPH' .. GetTeam()
	local cd = GetGlyphCooldown and GetGlyphCooldown() or 0
	local prev = _G[key]
	if prev ~= nil and cd > prev + 5 then
		local hit = {}
		for _, t in pairs(GetUnitList(UNIT_LIST_ALLIED_BUILDINGS)) do
			if t ~= nil and not t:IsNull() and t:IsAlive() and t:GetHealth() < t:GetMaxHealth() then
				local n = 0
				for _, e in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES)) do if e:IsAlive() and GetUnitToUnitDistance(e, t) < 1000 then n = n + 1 end end
				if n > 0 then table.insert(hit, string.gsub(t:GetUnitName(), 'npc_dota_', '') .. ' ' .. math.floor(100 * t:GetHealth() / t:GetMaxHealth()) .. '% ' .. n .. ' heroes') end
			end
		end
		print('[COACH] {"glyph_used":' .. GetTeam() .. ',"t":' .. math.floor(DotaTime()) .. ',"under_attack":"' .. table.concat(hit, '; ') .. '"}')
	end
	_G[key] = cd
end

-- Lane claims the humans told Claude (dials.json positions.claims.<team> = {player_id = 'top'|'mid'|'bot'}).
do
	local teamName = (GetTeam() == TEAM_RADIANT) and 'radiant' or 'dire'
	local c = type(__positions) == 'table' and type(__positions.claims) == 'table' and __positions.claims[teamName] or nil
	if type(c) == 'table' then
		__LT_LANE_CLAIM = __LT_LANE_CLAIM or {}
		for k, v in pairs(c) do local pid = tonumber(k); if pid ~= nil then __LT_LANE_CLAIM[pid] = v end end
	end
end

-- Local Host lobbies count as LAN, and in LAN the laning code sends a bot to the lane the
-- game assigned at the horn instead of the lane its role calls for. Roles decide (2026-12-05).
if IsLanMode ~= nil and not __LT_NOLAN then __LT_NOLAN = true; IsLanMode = function() return false end end

-- Make each bot's "which lane am I in" answer follow its role during laning (the game's own
-- lane assignment is fixed at the horn and can disagree with the role).
do
	local okb, b = pcall(GetBot)
	if okb and b ~= nil and b:IsBot() and DotaTime() < 660 then
		local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
		local p = okR and Role.GetPosition and Role.GetPosition(b) or nil
		local lane = nil
		if p == 2 then lane = LANE_MID
		elseif p == 1 or p == 5 then lane = (GetTeam() == TEAM_RADIANT) and LANE_BOT or LANE_TOP
		elseif p == 3 or p == 4 then lane = (GetTeam() == TEAM_RADIANT) and LANE_TOP or LANE_BOT end
		if lane ~= nil and b.__ltLane ~= lane then
			b.__ltLane = lane
			b.GetAssignedLane = function() return lane end
			print('[COACH] {"lane_fix":"' .. string.gsub(b:GetUnitName(), 'npc_dota_hero_', '') .. '","lane":' .. lane .. ',"t":' .. math.floor(DotaTime()) .. '}')
		end
	end
end

do -- lane debug (temporary)
	local okb, b = pcall(GetBot)
	if okb and b ~= nil and b:IsBot() and GetTeam() == TEAM_DIRE and DotaTime() < 600 then
		local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
		local p = okR and Role.GetPosition(b) or -1
		local key = (GetTeam() == TEAM_RADIANT) and 'TEAM_RADIANT' or 'TEAM_DIRE'
		local slotRole = '-'
		for slot, pid in ipairs(GetTeamPlayers(GetTeam())) do if pid == b:GetPlayerID() and okR and Role.RoleAssignment and Role.RoleAssignment[key] then slotRole = tostring(Role.RoleAssignment[key][slot]) end end
		print('LANEDBG ' .. b:GetUnitName() .. ' getpos=' .. tostring(p) .. ' assigned=' .. tostring(b.assignedRole) .. ' slotRole=' .. slotRole .. ' engineLane=' .. tostring(b:GetAssignedLane()) .. ' mode=' .. tostring(b:GetActiveMode()) .. ' lan=' .. tostring(IsLanMode and IsLanMode()) .. ' rawlan=' .. tostring(rawget(_G,'IsLanMode') ~= nil) .. ' t=' .. math.floor(DotaTime()))
	end
end

if not __LT_CONST then __LT_CONST = true; print('LTCONST success=' .. tostring(PURCHASE_ITEM_SUCCESS) .. ' nostock=' .. tostring(PURCHASE_ITEM_OUT_OF_STOCK) .. ' gold=' .. tostring(PURCHASE_ITEM_INSUFFICIENT_GOLD) .. ' notshop=' .. tostring(PURCHASE_ITEM_NOT_AT_HOME_SHOP)) end

-- A bot whose role changed after its shopping list was made (e.g. support -> mid) gets the
-- list rebuilt for its new role by the bot script itself (items already owned are skipped).
do
	local okb, b = pcall(GetBot)
	if okb and b ~= nil and b:IsBot() and GetGameState() == GAME_STATE_GAME_IN_PROGRESS then
		local okR, Role = pcall(require, GetScriptDirectory() .. '/FuncLib/systems/role')
		local p = okR and Role.GetPosition and Role.GetPosition(b) or nil
		if p ~= nil and b.__ltRebuiltFor ~= p then
			local human = false
			for i = 1, 5 do local m = GetTeamMember(i); if m ~= nil and not m:IsNull() and not m:IsBot() then human = true end end
			if b.__ltRebuiltFor ~= nil or human then
				b.needPurchaseRebuild = true
				print('[COACH] {"item_rebuild":"' .. string.gsub(b:GetUnitName(), 'npc_dota_hero_', '') .. '","pos":' .. p .. ',"t":' .. math.floor(DotaTime()) .. '}')
			end
			b.__ltRebuiltFor = p
		end
	end
end
