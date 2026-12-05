-- Local fix (2026-11-26).
-- Dota's built-in Watcher behavior walks bots to Watchers, but in the current patch heroes no longer
-- start with the ability that activates one, so bots stood next to Watchers for minutes doing nothing.
-- Overriding this mode with a desire of zero means bots never enter it.
function GetDesire()
	return BOT_MODE_DESIRE_NONE
end
