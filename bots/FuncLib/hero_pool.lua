-- PROPOSAL ONLY (2026-12-06). To use: copy to bots\FuncLib\hero_pool.lua.
-- Format = the hook in hero_selection.lua: { [short_or_full_hero_name] = multiplier }.
-- Multiplies that hero's position weights (capped at 100); 0 removes the hero from bot picks.
-- Unlisted heroes = 1.0. Source of each line: PRIOR (Dota knowledge about bot execution),
-- DATA (side- and rule-adjusted, shrunk win rate from bench/draft_stats.py, 52 games), or both.
-- Read bench/draft_analysis.md first: until the counter-pick sign bug is fixed, a boost can
-- push a hero DOWN in later picks (score is negative * weight), so apply after that fix.
return {
  -- EXCLUDE: strong prior the bot cannot play them (micro, combos, precise timing)
  meepo = 0,            -- PRIOR: multi-unit micro
  invoker = 0,          -- PRIOR: spell combos; DATA 1/3
  tinker = 0,           -- PRIOR: rearm/blink farming
  arc_warden = 0,       -- PRIOR: clone micro; DATA 0/1
  chen = 0,             -- PRIOR: creep micro
  lone_druid = 0,       -- PRIOR: bear micro
  visage = 0,           -- PRIOR: familiar micro
  morphling = 0,        -- PRIOR: stat shifting / morph
  wisp = 0,             -- PRIOR: tether + relocate need a partner read
  techies = 0,          -- PRIOR: mine placement
  broodmother = 0,      -- PRIOR: spiderling micro, web pathing
  earth_spirit = 0,     -- PRIOR: remnant combos

  -- REDUCE: prior-weak or data-weak (not excluded: simple heroes with small samples)
  kez = 0.4,            -- PRIOR complex stance swaps; DATA 0/4
  storm_spirit = 0.5,   -- PRIOR: ball lightning mana management
  rubick = 0.5,         -- PRIOR: spell steal use
  shadow_shaman = 0.6,  -- DATA 6/22 vs 9.6 expected (largest-n negative); weight 100 at pos4+5 over-picks it
  centaur = 0.7,        -- DATA 0/7 (prior is GOOD: simple durable; likely execution/item issue, re-check)
  night_stalker = 0.7,  -- DATA 0/5; prior: needs night timing
  chaos_knight = 0.7,   -- DATA 0/4; prior: illusion control
  phantom_lancer = 0.75,-- DATA 1/6
  skywrath_mage = 0.8,  -- DATA 1/5; fragile
  nyx_assassin = 0.8,   -- DATA 1/5; prior: vendetta ganks
  ringmaster = 0.8,     -- DATA 1/5; new hero, bot logic unproven
  furion = 0.8,         -- DATA 2/6; prior: teleport/split-push decisions

  -- BOOST: prior-good (simple, durable, teamfight, strong lane) AND data-good
  kunkka = 1.3,         -- DATA 6/7
  crystal_maiden = 1.25,-- DATA 6/6
  razor = 1.3,          -- DATA 6/7
  slardar = 1.25,       -- DATA 5/6
  warlock = 1.2,        -- DATA 12/19
  jakiro = 1.2,         -- DATA 11/16
  venomancer = 1.2,     -- DATA 7/10
  sand_king = 1.2,      -- DATA 4/5
  enigma = 1.15,        -- DATA 4/6 (black hole is a single button, bots land it)
  viper = 1.15,         -- DATA 6/9
  dark_seer = 1.1,      -- DATA 6/9
  skeleton_king = 1.15, -- PRIOR: simplest durable carry (no data)
  dragon_knight = 1.0,  -- DATA 4/8: neutral
}
