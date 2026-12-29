-- For testing: what the panel of F3 (dev_hate.lua) shows about the boss's stagger. It only reads.
-- The game adds up each blow in two counts for every part of the body, "stagger" (Lean) and
-- "knockdown" (Blown), and the enemy reacts when one passes its limit. The log gets each blow,
-- every change in the counts, and each thing the boss does with how long it did it: the count
-- just before a fall is about the limit. When the panel meets a boss, the log also gets the
-- limits the game has for each part, one for each level (learnt from the mod Enemy Status).

local hooks = require("coop/core/hook_registry")

local M = {}

local HIT = "app.HitController"
local MOST_PARTS = 64       -- of a body
local MOST_SHOWN = 4        -- parts in the panel
local SMALL = 0.05          -- a change under this is not told
local FADE_SECONDS = 1      -- between two lines about counts that only go down slowly

local boss_address      -- the boss's while the panel is on, or nil
local blows = {}        -- since the last frame: { force, by }
local counts = {}       -- by part: { stagger, knockdown }
local told = {}         -- by part, what the log has: { stagger, knockdown }
local next_fade = 0
local doing, since      -- what the boss does, and since when
local last_blow         -- in words, for the panel
local broken            -- why it can't be read, or nil
local limits = {}       -- by part: { status, stagger = { by level }, knockdown = { by level } }

hooks.add(HIT, "calcDamageReaction(app.HitController.DamageInfo)", {
    name = "bossstrat_stagger_reader",
    order = 20,     -- after DD2gether's own, which change it
    pre = function(args, ctx)
        ctx.hit, ctx.info = boss_address and args[2] or nil, args[3]
    end,
    post = function(result, ctx)
        local hit = boss_address and ctx.hit and sdk.to_managed_object(ctx.hit)
        local info = hit and sdk.to_managed_object(ctx.info)
        local victim = info and hit:get_field("<CachedCharacter>k__BackingField")
        if victim and victim:get_address() == boss_address then
            local owner = info:get_field("<AttackOwnerHitController>k__BackingField")
            local by = owner and owner:get_field("<CachedCharacter>k__BackingField")
            blows[#blows + 1] = { force = tonumber(info:get_field("DamageReaction")) or 0,
                by = by and by:call("get_GameObject"):call("get_Name") or "something" }
        end
        return result
    end,
})

-- ── reading ─────────────────────────────────────────────────────────────────

local function values_of(list)
    local found = {}
    for index = 0, list and list:get_Count() - 1 or -1 do
        found[index] = list[index].m_value
    end
    return found
end

local function in_words(values)
    local words = {}
    for level = 0, #values do
        words[#words + 1] = values[level] and string.format("%.0f", values[level]) or "none"
    end
    return table.concat(words, "/")
end

-- The limits of every part, by its number. They do not change in a fight; the levels do.
local function read_limits(api, hit)
    local list = hit:get_field("RegionData")
    for index = 0, list:get_Count() - 1 do
        local status = list[index]
        local limit = status:get_field("DamageReactionThreshold"):get_field("PerChar")
        local part = status:get_field("<RegionNo>k__BackingField")
        limits[part] = { status = status, stagger = values_of(limit:get_field("Lean")),
            knockdown = values_of(limit:get_field("Blown")) }
        api.log.info(string.format("stagger: part %d has limits stagger %s, knockdown %s, %s", part,
            in_words(limits[part].stagger), in_words(limits[part].knockdown),
            status:get_field("IsRegionReaction") and "reacts by itself" or "goes with the body"))
    end
end

-- The limit a part has now, in words for the panel.
local function limit_of(part, kind)
    local known = limits[part]
    if not known then
        return "?"
    end
    local field = kind == "stagger" and "<ReactionLeanLevel>k__BackingField" or "<ReactionBlownLevel>k__BackingField"
    local value = known[kind][known.status:get_field(field)]
    return value and string.format("%.0f", value) or "?"
end

local function read_counts(hit)
    local parts = {}
    for part = 0, math.min(hit:call("get_RegionNum"), MOST_PARTS) - 1 do
        parts[part] = { stagger = hit:call("getDmgReactionLeanPoint", part),
            knockdown = hit:call("getDmgReactionBlownPoint", part) }
    end
    return parts
end

local function action_of(boss)
    local action = boss:call("get_ActionManager").CurrentActionList[0]
    return action and tostring(action.Name) or "nothing"
end

-- ── telling ─────────────────────────────────────────────────────────────────

-- A blow or a reaction is told at once; what only fades, now and then.
local function changes(struck)
    local words, sudden = {}, struck
    for part, now in pairs(counts) do
        local before = told[part] or { stagger = 0, knockdown = 0 }
        for _, kind in ipairs({ "stagger", "knockdown" }) do
            local change = now[kind] - before[kind]
            if math.abs(change) > SMALL then
                words[#words + 1] = string.format("part %d %s %.1f to %.1f", part, kind, before[kind], now[kind])
                sudden = sudden or change > 0 or now[kind] <= SMALL
            end
        end
    end
    table.sort(words)
    return words, sudden
end

local function tell_counts(api)
    local hits = {}
    for index, blow in ipairs(blows) do
        hits[index] = string.format("blow of %.1f by %s", blow.force, blow.by)
    end
    blows = {}
    last_blow = hits[#hits] or last_blow
    local words, sudden = changes(#hits > 0)
    if #hits == 0 and (#words == 0 or not sudden and os.clock() < next_fade) then
        return
    end
    next_fade = os.clock() + FADE_SECONDS
    told = counts
    api.log.info(string.format("stagger: %s | %s | %s", #hits > 0 and table.concat(hits, ", ") or "no blow",
        #words > 0 and table.concat(words, ", ") or "no change", doing or "?"))
end

local function tell_action(api, action)
    if action == doing then
        return
    end
    if doing then
        api.log.info(string.format("stagger: the boss did %s for %.2f s, now %s", doing, os.clock() - since, action))
    end
    doing, since = action, os.clock()
end

local function look(api, boss)
    local hit = boss:call("get_Hit")
    if not hit then
        error("the boss has no HitController", 0)
    end
    counts = read_counts(hit)
    tell_counts(api)
    tell_action(api, action_of(boss))
end

-- ── for the panel ───────────────────────────────────────────────────────────

function M.reset()
    boss_address, doing, since, last_blow, broken = nil, nil, nil, nil, nil
    blows, counts, told, limits, next_fade = {}, {}, {}, {}, 0
end

-- Every frame while the panel is on. A failure stops only this half, until the panel is
-- turned on again.
function M.watch(api, boss)
    if not boss then
        M.reset()
        return
    end
    if broken then
        return
    end
    if boss_address ~= boss:get_address() then
        M.reset()
        boss_address = boss:get_address()
        local known, why = pcall(read_limits, api, boss:call("get_Hit"))
        if not known then
            limits = {}
            api.log.info("stagger: could not read the limits: " .. tostring(why))
        end
    end
    local ok, why = pcall(look, api, boss)
    if not ok then
        boss_address, broken, blows = nil, tostring(why), {}
        api.log.info("stagger: could not read it: " .. broken)
    end
end

function M.lines()
    if broken then
        return { "Stagger: could not read it" }
    end
    local parts = {}
    for part, now in pairs(counts) do
        if now.stagger > SMALL or now.knockdown > SMALL then
            parts[#parts + 1] = { part = part, stagger = now.stagger, knockdown = now.knockdown }
        end
    end
    table.sort(parts, function(a, b)
        return math.max(a.stagger, a.knockdown) > math.max(b.stagger, b.knockdown)
    end)
    local lines = { "Doing: " .. (doing or "?"), "Last blow: " .. (last_blow or "none") }
    for index = 1, math.min(#parts, MOST_SHOWN) do
        local row = parts[index]
        lines[#lines + 1] = string.format("Part %d: stagger %.0f of %s, knockdown %.0f of %s", row.part,
            row.stagger, limit_of(row.part, "stagger"), row.knockdown, limit_of(row.part, "knockdown"))
    end
    return lines
end

return M
