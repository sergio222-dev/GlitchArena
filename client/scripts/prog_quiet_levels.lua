-- The gear sets the level, so it changes with every change of gear: this keeps the
-- game's level-up sign away while this mode runs. Other modes keep it.
--
-- It wraps the function DD2gether gives levels with, so an update could break it: the
-- sign would come back. To take it out, delete this file and its line in init.lua.

local loader = require("coop/modes/loader")
local native_xp = require("coop/modes/native_xp")

local PACKAGE = "sergiodev/bossstrat"

-- F9 runs this again: the game's own function is kept, not wrapped twice.
native_xp.bossstrat_grant = native_xp.bossstrat_grant or native_xp.grant
local grant = native_xp.bossstrat_grant

function native_xp.grant(cid, status, job_context, exp, jp, show_ui, hermit)
    if loader.status().mode == PACKAGE then
        show_ui = false
    end
    return grant(cid, status, job_context, exp, jp, show_ui, hermit)
end
