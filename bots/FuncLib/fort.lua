-- fort.lua (cand_e21, 2026-12-25): one addition to the older Fortification (glyph) rule in ability_item_usage_generic.lua:
-- a tier 1 tower gets it only while both charges are ready. Everything else there is as it was.
-- Why (patch 7.42): two charges, one back every 6 minutes; only towers of tier 2 and up also shoot extra targets while it runs.
-- Dial fort: 1 = on, 0 = the older rule alone. Any doubt about the count, or a script error, also means the older rule alone.
-- The bot interface gives one number, GetGlyphCooldown(): up to 7 s after a press while a charge is left, the whole wait while
-- none is left, 0 otherwise. The charges are counted from it, so a person's press counts like one of ours and is never touched.
local F = {}
local S = { n = nil, nextAt = nil, used = -1000, got = -1000, said = -1000 } -- n = nil: not known
F.State = S

function F.Track(now, cd)
	if cd > 7.5 then S.n, S.nextAt = 0, now + cd return end -- none left, and the wait says when the next one comes
	if S.n == nil then return end
	while S.n < 2 and now >= S.nextAt do S.n, S.got, S.nextAt = S.n + 1, S.nextAt, S.nextAt + 360 end
	local at = now - (7 - cd) -- when it was pressed, if this short wait is a press
	if cd > 0 and S.n > 0 and at > S.used + 3.5 and at > S.got then
		if S.n == 2 then S.nextAt = at + 360 end
		S.n, S.used = S.n - 1, at
	elseif cd <= 0 and S.n == 0 and now - S.used > 10 then
		if S.nextAt - now < 5 then S.n, S.got, S.nextAt = 1, now, now + 360 else S.n = nil end -- free to press although we count none: count lost
	end
end

function F.Look()
	if not pcall(function() F.Track(DotaTime(), GetGlyphCooldown()) end) then S.n = nil end
end

-- Asked last, when the older rule is about to press for this tower.
function F.Allow(id)
	local fine, yes = pcall(function()
		if id ~= TOWER_TOP_1 and id ~= TOWER_MID_1 and id ~= TOWER_BOT_1 then return true end
		if S.n ~= 1 or require(GetScriptDirectory() .. '/FuncLib/local_tweaks').Num('fort', 1) == 0 then return true end
		local now = DotaTime()
		if now - S.said >= 20 then S.said = now print(string.format('[COACH] {"fort":"kept","why":"tier 1 tower, last charge","t":%d,"team":%d}', math.floor(now), GetTeam())) end
		return false
	end)
	return not fine or yes
end

return F
