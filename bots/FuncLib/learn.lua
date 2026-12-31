-- Learning spells and talents (12-30, dial learn2: 0 = the old way, 1 = this).
-- Read in real Dota (arena/jobbench/runs/level_live): ActionImmediate_LevelAbility refuses a talent when no skill point is left and
-- charges a point when there is one, although a human's talent is free. Points come at 1 to 14, 18, 23, 24, 25, 26.
-- So the order is what we can choose: the ultimate comes first from level 18 on (the old list gave that point to a talent and the
-- third ultimate waited until 24); everything else keeps the order of the list; an entry that cannot be learned now is passed over
-- and does not stop the rest. What is learned is read from the hero, not remembered.
local L = {}
local LEVELS = { 10, 15, 20, 25, 27, 28, 29, 30 }
local function talent(n) return string.sub(n, 1, 13) == 'special_bonus' end

-- the real ability behind a name: a hidden one may have changed places with its partner
local function find(bot, n, swap)
	local a = bot:GetAbilityByName(n)
	if a ~= nil and a:IsHidden() and swap ~= nil and swap[n] ~= nil then
		local b = bot:GetAbilityByName(swap[n])
		if b ~= nil and not b:IsHidden() then return b, swap[n] end
	end
	return a, n
end

-- a name asked 5 times without effect rests for 30 s
local function rests(tried, n, now)
	local q = tried[n]
	return q ~= nil and q.n >= 5 and now - q.t < 30
end

-- what the next point goes to
function L.Next(bot, list, swap, tried, now)
	local want, k, level, first = {}, 0, bot:GetLevel(), nil
	for i = 1, #list do
		local n = list[i]
		if n ~= nil and n ~= 'generic_hidden' then
			if talent(n) then
				k = k + 1
				local a = bot:GetAbilityByName(n)
				if first == nil and LEVELS[k] ~= nil and level >= LEVELS[k] and a ~= nil and a:GetLevel() < 1 and not rests(tried, n, now) then first = { n, 0 } end
			else
				want[n] = (want[n] or 0) + 1
				local a, real = find(bot, n, swap)
				if a ~= nil and not a:IsHidden() and a:GetLevel() < want[n] and a:GetLevel() < a:GetMaxLevel()
					and level >= a:GetHeroLevelRequiredToUpgrade() and a:CanAbilityBeUpgraded() and not rests(tried, real, now) then
					if level >= 18 and a:IsUltimate() then return real, a:GetLevel() end
					if first == nil then first = { real, a:GetLevel() } end
				end
			end
		end
	end
	if first ~= nil then return first[1], first[2] end
	return nil
end

-- true = this call has dealt with learning
function L.Think(bot, full, swap)
	bot.lt_learn = bot.lt_learn or { tried = {} }
	local S, now, points = bot.lt_learn, DotaTime(), bot:GetAbilityPoints()
	if S.last ~= nil then
		local a = bot:GetAbilityByName(S.last.n)
		local lv = a and a:GetLevel() or -1
		if lv > S.last.l then S.tried[S.last.n] = nil end
		print(string.format('[COACH] {"learn2":"%s","ab":"%s","from":%d,"now":%d,"points":%d,"left":%d,"lvl":%d,"t":%.0f,"team":%d}',
			(string.gsub(bot:GetUnitName(), 'npc_dota_hero_', '')), S.last.n, S.last.l, lv, S.last.p, points, bot:GetLevel(), now, GetTeam()))
		S.last = nil
	end
	if points <= 0 then return true end
	local n, l = L.Next(bot, full, swap, S.tried, now)
	if n == nil then return true end
	local q = S.tried[n]
	if q ~= nil and q.n >= 5 then q = nil end
	S.tried[n] = { n = (q and q.n or 0) + 1, t = now }
	S.last = { n = n, l = l, p = points }
	bot:ActionImmediate_LevelAbility(n)
	return true
end

return L
