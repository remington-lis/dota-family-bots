-- TELEPORT JUDGMENT (E20, second version 2026-12-26). Asked before every teleport: the scroll and travel boots, Nature's Prophet, Tinker, and the scroll of the assemble mode.
-- Four ways out of a moment: teleport now; get clear first, then teleport; walk and keep the scroll; stay. This file says no to the first when another one is better.
-- Each part has its own switch (1; 0 = off):
--   tp_safe    enemies can stop him: get clear first. Not when he is caught anyway (under 20% health, an enemy within 400): then the gamble is as good as the walk.
--   tp_clear   OFF (0), the count did not support it: a refused trip home is remembered for 15 s and asked for again once he is clear, still hurt and far from home.
--   tp_home    at his own fountain while the base is attacked: no teleport out of the base.
--   tp_purpose from 10:00: never alone onto a building with two or more enemies.
--   tp_team    healthy, two or more friends beside him with enemies near them: no teleport away to a quiet place.
--   tp_walk    leaving a quiet base from 10:00: a scroll that saves less than tp_walk_dist (5000) of walking is kept, he walks. Not when a friend or a building needs him where he would land (E26, process/e26-walk-or-teleport.md).
-- Only fair knowledge: places the team saw in the last 5 s, levels on the scoreboard, items and casts of enemies while they are in view.
-- Numbers and evidence: process/e20-changes.md, process/e20-options.md. Log, at most every 10 s per bot and reason: {"tp_no":hero,"why":...}; {"tp_clear":hero,...} when the wish comes back.
local J = {}
local LT = require(GetScriptDirectory() .. '/FuncLib/local_tweaks')
local num = LT.Num

-- Longest range at which a hero can stop a channel (stun, hex, lift, pull, fear, root), by spell: { spell, range, 1 = ultimate (from level 6) }. Ranges above 1,200 are cut to 1,200.
local STOP = {
	npc_dota_hero_alchemist = { { 'alchemist_unstable_concoction', 775 } },
	npc_dota_hero_ancient_apparition = { { 'ancient_apparition_cold_feet', 1000 } },
	npc_dota_hero_axe = { { 'axe_berserkers_call', 315 }, { 'axe_culling_blade', 275, 1 } },
	npc_dota_hero_bane = { { 'bane_nightmare', 700 }, { 'bane_fiends_grip', 625, 1 } },
	npc_dota_hero_batrider = { { 'batrider_flaming_lasso', 200, 1 }, { 'batrider_flamebreak', 1200 } },
	npc_dota_hero_beastmaster = { { 'beastmaster_primal_roar', 600, 1 } },
	npc_dota_hero_centaur = { { 'centaur_hoof_stomp', 325 } },
	npc_dota_hero_chaos_knight = { { 'chaos_knight_chaos_bolt', 600 } },
	npc_dota_hero_dark_seer = { { 'dark_seer_vacuum', 600 } },
	npc_dota_hero_dark_willow = { { 'dark_willow_cursed_crown', 700 }, { 'dark_willow_terrorize', 1200, 1 } },
	npc_dota_hero_dawnbreaker = { { 'dawnbreaker_solar_guardian', 500, 1 } },
	npc_dota_hero_disruptor = { { 'disruptor_glimpse', 1200 } },
	npc_dota_hero_dragon_knight = { { 'dragon_knight_dragon_tail', 250 } },
	npc_dota_hero_drow_ranger = { { 'drow_ranger_wave_of_silence', 900 } },
	npc_dota_hero_earth_spirit = { { 'earth_spirit_boulder_smash', 330 }, { 'earth_spirit_rolling_boulder', 1200 }, { 'earth_spirit_geomagnetic_grip', 1200 } },
	npc_dota_hero_earthshaker = { { 'earthshaker_fissure', 1200 }, { 'earthshaker_echo_slam', 600, 1 } },
	npc_dota_hero_elder_titan = { { 'elder_titan_echo_stomp', 500 } },
	npc_dota_hero_enigma = { { 'enigma_malefice', 600 }, { 'enigma_black_hole', 650, 1 } },
	npc_dota_hero_faceless_void = { { 'faceless_void_chronosphere', 1000, 1 } },
	npc_dota_hero_grimstroke = { { 'grimstroke_spirit_walk', 800 } },
	npc_dota_hero_hoodwink = { { 'hoodwink_bushwhack', 1000 } },
	npc_dota_hero_invoker = { { 'invoker_tornado', 1200 }, { 'invoker_cold_snap', 1000 }, { 'invoker_deafening_blast', 1000 } },
	npc_dota_hero_jakiro = { { 'jakiro_ice_path', 1100 } },
	npc_dota_hero_kunkka = { { 'kunkka_torrent', 1200 }, { 'kunkka_ghostship', 1000, 1 }, { 'kunkka_x_marks_the_spot', 1000 } },
	npc_dota_hero_largo = { { 'largo_catchy_lick', 700 } },
	npc_dota_hero_legion_commander = { { 'legion_commander_duel', 200, 1 } },
	npc_dota_hero_leshrac = { { 'leshrac_split_earth', 650 } },
	npc_dota_hero_lich = { { 'lich_sinister_gaze', 600 } },
	npc_dota_hero_lina = { { 'lina_light_strike_array', 700 } },
	npc_dota_hero_lion = { { 'lion_impale', 650 }, { 'lion_voodoo', 650 } },
	npc_dota_hero_luna = { { 'luna_lucent_beam', 800 } },
	npc_dota_hero_magnataur = { { 'magnataur_skewer', 900 }, { 'magnataur_reverse_polarity', 430, 1 } },
	npc_dota_hero_marci = { { 'marci_grapple', 275 }, { 'marci_companion_run', 750 } },
	npc_dota_hero_mars = { { 'mars_spear', 900 }, { 'mars_arena_of_blood', 700, 1 } },
	npc_dota_hero_mirana = { { 'mirana_arrow', 1200 } },
	npc_dota_hero_monkey_king = { { 'monkey_king_boundless_strike', 1100 } },
	npc_dota_hero_muerta = { { 'muerta_dead_shot', 1000 } },
	npc_dota_hero_naga_siren = { { 'naga_siren_song_of_the_siren', 1200, 1 } },
	npc_dota_hero_necrolyte = { { 'necrolyte_reapers_scythe', 600, 1 } },
	npc_dota_hero_nevermore = { { 'nevermore_requiem', 700, 1 } },
	npc_dota_hero_night_stalker = { { 'night_stalker_void', 525 } },
	npc_dota_hero_nyx_assassin = { { 'nyx_assassin_impale', 750 } },
	npc_dota_hero_obsidian_destroyer = { { 'obsidian_destroyer_astral_imprisonment', 650 } },
	npc_dota_hero_ogre_magi = { { 'ogre_magi_fireblast', 525 }, { 'ogre_magi_unrefined_fireblast', 525 } },
	npc_dota_hero_pangolier = { { 'pangolier_gyroshell', 600, 1 } },
	npc_dota_hero_phoenix = { { 'phoenix_supernova', 450, 1 } },
	npc_dota_hero_primal_beast = { { 'primal_beast_onslaught', 1200 }, { 'primal_beast_pulverize', 200, 1 } },
	npc_dota_hero_puck = { { 'puck_dream_coil', 750, 1 } },
	npc_dota_hero_pudge = { { 'pudge_meat_hook', 1200 }, { 'pudge_dismember', 200, 1 } },
	npc_dota_hero_rattletrap = { { 'rattletrap_battery_assault', 275 }, { 'rattletrap_hookshot', 1200, 1 }, { 'rattletrap_power_cogs', 215 } },
	npc_dota_hero_ringmaster = { { 'ringmaster_wheel', 1200, 1 } },
	npc_dota_hero_rubick = { { 'rubick_telekinesis', 625 } },
	npc_dota_hero_sand_king = { { 'sandking_burrowstrike', 775 } },
	npc_dota_hero_shadow_demon = { { 'shadow_demon_disruption', 675 } },
	npc_dota_hero_shadow_shaman = { { 'shadow_shaman_voodoo', 550 }, { 'shadow_shaman_shackles', 450 } },
	npc_dota_hero_skeleton_king = { { 'skeleton_king_hellfire_blast', 525 } },
	npc_dota_hero_slardar = { { 'slardar_slithereen_crush', 350 } },
	npc_dota_hero_slark = { { 'slark_pounce', 700 } },
	npc_dota_hero_snapfire = { { 'snapfire_firesnap_cookie', 650 } },
	npc_dota_hero_spirit_breaker = { { 'spirit_breaker_charge_of_darkness', 1200 }, { 'spirit_breaker_nether_strike', 700, 1 } },
	npc_dota_hero_storm_spirit = { { 'storm_spirit_electric_vortex', 300 } },
	npc_dota_hero_sven = { { 'sven_storm_bolt', 600 } },
	npc_dota_hero_techies = { { 'techies_suicide', 1000 }, { 'techies_sticky_bomb', 1000 } },
	npc_dota_hero_tidehunter = { { 'tidehunter_ravage', 1200, 1 }, { 'tidehunter_dead_in_the_water', 350 } },
	npc_dota_hero_tiny = { { 'tiny_avalanche', 600 }, { 'tiny_toss', 1100 } },
	npc_dota_hero_tusk = { { 'tusk_walrus_punch', 250, 1 }, { 'tusk_ice_shards', 1200 } },
	npc_dota_hero_vengefulspirit = { { 'vengefulspirit_magic_missile', 650 }, { 'vengefulspirit_nether_swap', 1100, 1 } },
	npc_dota_hero_void_spirit = { { 'void_spirit_aether_remnant', 850 } },
	npc_dota_hero_warlock = { { 'warlock_rain_of_chaos', 900, 1 } },
	npc_dota_hero_windrunner = { { 'windrunner_shackleshot', 800 }, { 'windrunner_gale_force', 1200 } },
	npc_dota_hero_winter_wyvern = { { 'winter_wyvern_winters_curse', 800, 1 } },
	npc_dota_hero_witch_doctor = { { 'witch_doctor_paralyzing_cask', 600 } },
}
local ITEMS = { item_sheepstick = 800, item_abyssal_blade = 300, item_cyclone = 550, item_wind_waker = 550, item_rod_of_atos = 1100, item_gungir = 1100 }

local function d2(a, b) local x, y = a.x - b.x, a.y - b.y return math.sqrt(x * x + y * y) end
local function hpPart(bot) local m = bot:GetMaxHealth() return m > 0 and bot:GetHealth() / m or 0 end
local function human(n) return n ~= nil and (n.src == 'ping' or n.src == 'chat') end

-- Enemy heroes alive and seen in the last `mem` seconds: { id, p = place, age, u = the hero when in view }
local function foes(mem)
	local out, byId = {}, {}
	for _, u in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
		if u ~= nil and not u:IsNull() and u:IsAlive() and u:CanBeSeen() then byId[u:GetPlayerID()] = byId[u:GetPlayerID()] or u end
	end
	for _, id in pairs(GetTeamPlayers(GetOpposingTeam()) or {}) do
		if IsHeroAlive(id) then
			local info = GetHeroLastSeenInfo(id)
			local i = info ~= nil and info[1] or nil
			if i ~= nil and i.location ~= nil and (i.time_since_seen or 99) <= mem then out[#out + 1] = { id = id, p = i.location, age = i.time_since_seen or 0, u = byId[id] } end
		end
	end
	return out
end

-- Casts his team saw: a cooldown that started less than a second ago while the enemy is in view. Nothing else is read from cooldowns.
local spent = {}
function J.Watch()
	local now = DotaTime()
	if J.watched ~= nil and now >= J.watched and now - J.watched < 0.2 then return end
	J.watched = now
	for _, u in pairs(GetUnitList(UNIT_LIST_ENEMY_HEROES) or {}) do
		if u ~= nil and not u:IsNull() and u:IsAlive() and u:CanBeSeen() then
			for _, s in ipairs(STOP[u:GetUnitName()] or {}) do
				local a = u:GetAbilityByName(s[1])
				if a ~= nil and not a:IsNull() then
					local left = a:GetCooldownTimeRemaining()
					if left > 0 and a:GetCooldown() - left < 1 then spent[u:GetPlayerID() .. s[1]] = now + left end
				end
			end
		end
	end
end

local function reach(f) -- how far this enemy can stop a channel; a spell seen cast is out until it is back
	local best, now, name = 0, DotaTime(), GetSelectedHeroName(f.id)
	for _, s in ipairs(STOP[name] or {}) do
		if s[2] > best and (s[3] ~= 1 or GetHeroLevel(f.id) >= 6) and (spent[f.id .. s[1]] or -1) <= now + 1 then best = s[2] end
	end
	if f.u ~= nil then
		for slot = 0, 5 do
			local it = f.u:GetItemInSlot(slot)
			local r = it ~= nil and ITEMS[it:GetName()] or nil
			if r ~= nil and r > best then best = r end
		end
	end
	return best
end

-- Chance (0 to 1) that he does not get away; and whether an enemy in view has a stopping spell ready and in range. Fitted on 943 recorded teleports with an enemy within 2,500. An enemy out of sight counts half (assumed, not measured).
function J.Risk(bot, F)
	local me, hp, good, held = bot:GetLocation(), hpPart(bot), 1, false
	for _, f in ipairs(F) do
		local d = d2(me, f.p)
		if d < 2500 then
			local far = reach(f)
			local r = 1 / (1 + math.exp((d - 0.8 * far + 600 * hp + 200) / 600))
			if f.age <= 0.5 and d <= far then held = true end
			if f.age > 0.5 then r = r * num('tp_unseen', 0.5) end
			good = good * (1 - r)
		end
	end
	return 1 - good, held
end

-- Where he comes out: the place asked for, or the edge of the own building nearest to it.
local TOWERS = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }
function J.Landing(bot, loc, src)
	if src ~= 'scroll' and src ~= 'assemble' then return loc end
	for slot = 0, 8 do local it = bot:GetItemInSlot(slot) if it ~= nil and string.find(it:GetName(), 'travel_boots', 1, true) then return loc end end
	local best, bd = nil, 1e9
	local function try(p) if p ~= nil then local d = d2(p, loc) if d < bd then best, bd = p, d end end end
	for _, i in ipairs(TOWERS) do local t = GetTower(GetTeam(), i) if t ~= nil and not t:IsNull() and t:IsAlive() then try(t:GetLocation()) end end
	local anc = GetAncient(GetTeam()) if anc ~= nil and not anc:IsNull() then try(anc:GetLocation()) end
	try(J.Fountain())
	for _, u in pairs(GetUnitList(UNIT_LIST_ALLIED_BUILDINGS) or {}) do if u ~= nil and not u:IsNull() and u:IsAlive() then try(u:GetLocation()) end end
	for _, u in pairs(GetUnitList(UNIT_LIST_ALL) or {}) do -- outposts are in no other list
		if u ~= nil and not u:IsNull() and string.find(u:GetUnitName(), 'DOTA_OutpostName', 1, true) and u:GetTeam() == GetTeam() then try(u:GetLocation()) end
	end
	if best == nil or bd <= 575 then return loc end
	return Vector(best.x + (loc.x - best.x) * 575 / bd, best.y + (loc.y - best.y) * 575 / bd, 0)
end
function J.Fountain() if GetTeam() == TEAM_RADIANT then return Vector(-7174, -6671, 0) end return Vector(7023, 6450, 0) end

local PUSH = { [BOT_MODE_PUSH_TOWER_TOP] = true, [BOT_MODE_PUSH_TOWER_MID] = true, [BOT_MODE_PUSH_TOWER_BOT] = true }

local function boots(bot) for slot = 0, 8 do local it = bot:GetItemInSlot(slot) if it ~= nil and string.find(it:GetName(), 'travel_boots', 1, true) then return true end end return false end

-- Does somebody need him where he lands? A friend hit by a hero there in the last 3 s, or an enemy seen near an own building there.
local function needed(bot, at, F)
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() and m ~= bot and m:IsAlive() and d2(m:GetLocation(), at) < 2500 and m:WasRecentlyDamagedByAnyHero(3) then return true end
	end
	local B = {}
	for _, i in ipairs(TOWERS) do local t = GetTower(GetTeam(), i) if t ~= nil and not t:IsNull() and t:IsAlive() and d2(t:GetLocation(), at) < 2500 then B[#B + 1] = t:GetLocation() end end
	for _, u in pairs(GetUnitList(UNIT_LIST_ALLIED_BUILDINGS) or {}) do if u ~= nil and not u:IsNull() and u:IsAlive() and d2(u:GetLocation(), at) < 2500 then B[#B + 1] = u:GetLocation() end end
	for _, f in ipairs(F) do for _, b in ipairs(B) do if d2(f.p, b) < 1500 then return true end end end
	return false
end

-- How much walking the scroll saves, if that is too little to spend it on; else nil.
function J.Short(bot, loc, src, at, F)
	if num('tp_walk', 1) <= 0 or src ~= 'scroll' and src ~= 'assemble' or DotaTime() < 600 then return nil end
	local me = bot:GetLocation()
	if d2(me, J.Fountain()) >= 4000 or d2(at, J.Fountain()) <= d2(me, J.Fountain()) then return nil end -- near home and on the way out only: a trip home, or out of a corner to the ancient, is never refused here
	local saved = d2(me, loc) - d2(at, loc)
	if saved >= num('tp_walk_dist', 5000) or boots(bot) then return nil end
	local anc = GetAncient(GetTeam())
	if anc ~= nil and not anc:IsNull() then for _, f in ipairs(F) do if d2(f.p, anc:GetLocation()) < 4500 then return nil end end end
	if needed(bot, at, F) then return nil end
	return saved
end

-- nil = go; else the reason, and a number for the log
function J.Refuse(bot, loc, src)
	if loc == nil or loc.x == nil then return nil end
	local me, hp, F, at = bot:GetLocation(), hpPart(bot), foes(5), J.Landing(bot, loc, src)
	local fountain = J.Fountain()
	local fromHome, goesHome = d2(me, fountain), d2(at, fountain) < 2500
	local there, nearest = 0, 1e9
	for _, f in ipairs(F) do
		nearest = math.min(nearest, d2(f.p, me))
		if d2(f.p, at) < 1800 then there = there + 1 end
	end
	if num('tp_safe', 1) > 0 and fromHome >= 1600 and not (hp < 0.2 and nearest < 400) then
		local r, held = J.Risk(bot, F)
		-- under 30% health only a ready stop spell says no: without one he dies as often walking
		if held or hp >= 0.3 and r >= (hp >= 0.75 and num('tp_risk_healthy', 0.3) or num('tp_risk', 0.4)) then return 'enemies_close', r end
	end
	local mates, beside, dead = 0, {}, 0
	for i = 1, 5 do
		local m = GetTeamMember(i)
		if m ~= nil and not m:IsNull() and m ~= bot then
			if not m:IsAlive() then dead = dead + 1
			else
				local p = m:GetLocation()
				if d2(p, at) < 1800 then mates = mates + 1 end
				if d2(p, me) < 1800 then beside[#beside + 1] = p end
			end
		end
	end
	local ok, call = pcall(LT.ActiveCall)
	if ok and human(call) and call.where ~= nil and not call.noMove and d2(call.where, at) < 3500 then return nil end -- a human asked for it (E24: also before "alone there"; only an enemy who can stop the scroll still says no, then he answers on foot)
	local late = DotaTime() >= 600
	if num('tp_purpose', 1) > 0 and late and not goesHome and (mates == 0 and there >= 2 or mates == 1 and there >= 4) then return 'alone_there', there end
	if num('tp_home', 1) > 0 and fromHome < 2600 then
		local anc = GetAncient(GetTeam())
		if anc ~= nil and not anc:IsNull() then
			local al, inBase, deep = anc:GetLocation(), 0, 0
			for _, f in ipairs(F) do
				local d = d2(f.p, al)
				if d < 4500 then inBase = inBase + 1 end
				if d < num('tp_home_deep', 3000) then deep = deep + 1 end
			end
			if d2(at, al) > 4500 then
				if dead >= 2 and inBase >= 3 then return 'base_attacked', inBase end -- pros never leave here: 0 of 23
				if hp >= 0.75 and inBase >= 2 and deep >= 1 and there < 2 and not PUSH[bot:GetActiveMode()] then return 'base_attacked', inBase end
			end
		end
	end
	if num('tp_team', 1) > 0 and hp >= 0.7 and #beside >= 2 and there == 0 and fromHome >= 2600 then
		local n = 0
		for _, f in ipairs(F) do
			for _, p in ipairs(beside) do if d2(f.p, p) < 2000 then n = n + 1 break end end
		end
		if n >= 1 and n <= #beside + 1 then return 'leaves_team', n end
	end
	local short = J.Short(bot, loc, src, at, F)
	if short ~= nil then return 'short_hop', short end
	return nil
end

-- Get clear first, then teleport: he was refused a trip home a moment ago and is now out of reach. Gives the wish back, or nil.
local FIGHT = { [BOT_MODE_ATTACK] = true, [BOT_MODE_TEAM_ROAM] = true }
function J.Later(bot)
	local w = bot.__tpLater
	if w == nil or num('tp_clear', 0) <= 0 then return nil end
	local now, hp, me = DotaTime(), hpPart(bot), bot:GetLocation()
	if now < w.t or now - w.t > num('tp_clear_secs', 15) or hp >= num('tp_clear_hp', 0.5) or FIGHT[bot:GetActiveMode()] or d2(me, J.Fountain()) < 5500 then bot.__tpLater = nil return nil end
	local ok, call = pcall(LT.ActiveCall)
	if ok and human(call) then bot.__tpLater = nil return nil end
	if bot:IsRooted() or bot:HasModifier('modifier_teleporting') or #(bot:GetNearbyTowers(888, true) or {}) > 0 then return nil end
	local r, held = J.Risk(bot, foes(5))
	if held or r >= num('tp_clear_risk', 0.2) then return nil end
	bot.__tpLater = nil
	print(string.format('[COACH] {"tp_clear":"%s","after":%.1f,"risk":%.2f,"hp":%d,"from":[%d,%d],"t":%d,"team":%d}', string.gsub(bot:GetUnitName(), 'npc_dota_hero_', ''), now - w.t, r, math.floor(100 * hp), me.x, me.y, math.floor(now), GetTeam()))
	return J.Fountain()
end

-- The one entry. Gives back the wish (or 0) and the place. Never lets an error stop a teleport.
function J.Gate(bot, d, loc, src)
	if src == 'scroll' then pcall(J.Watch) end
	if bot == nil then return d, loc end
	local function ask(where, s)
		if where ~= nil and where.x == nil and where.GetLocation ~= nil then where = where:GetLocation() end -- Tinker may name a unit
		local ok, why, n = pcall(J.Refuse, bot, where, s)
		if not ok or why == nil then return false end
		local now, key = DotaTime(), '__tpNo_' .. why
		if why == 'enemies_close' and s == 'scroll' and d2(where, J.Fountain()) < 2500 then bot.__tpLater = { t = now } end
		if now - (bot[key] or -1000) >= 10 then
			bot[key] = now
			local me = bot:GetLocation()
			print(string.format('[COACH] {"tp_no":"%s","why":"%s","n":%.2f,"src":"%s","hp":%d,"from":[%d,%d],"to":[%d,%d],"t":%d,"team":%d}', string.gsub(bot:GetUnitName(), 'npc_dota_hero_', ''), why, n or 0, s, math.floor(100 * hpPart(bot)), me.x, me.y, where.x, where.y, math.floor(now), GetTeam()))
		end
		return true
	end
	if src == 'scroll' and bot.useProphetTP and bot.ProphetTPLocation ~= nil and ask(bot.ProphetTPLocation, 'prophet') then bot.useProphetTP = false end
	if d == nil or d <= 0 or loc == nil then
		if src == 'scroll' and bot.__tpLater ~= nil and not bot.useProphetTP then
			local ok, home = pcall(J.Later, bot)
			if ok and home ~= nil then return BOT_ACTION_DESIRE_HIGH, home, true end
		end
		return d, loc
	end
	if ask(loc, src) then return 0, loc end
	if src == 'scroll' then bot.__tpLater = nil end
	return d, loc
end

return J
