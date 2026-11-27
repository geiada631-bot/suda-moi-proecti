if (not CLIENT) then return end

local function Log(message)
    MsgC(Color(115, 185, 225), "[MYRP:CORPSES][CLIENT] ",
        color_white, tostring(message) .. "\n")
end

local CORPSE_INFO_DISTANCE = 105 -- approximately 2 metres in Source units

hook.Add("ShouldPopulateEntityInfo", "MYRP_Corpses_HideDeadBotInfo", function(entity)
    if (not IsValid(entity)) then return end

    local class = entity:GetClass()
    local isRagdoll = class == "prop_ragdoll" or class == "hl2mp_ragdoll"

    -- Helix calls this hook for the entity currently under the crosshair.
    -- Do not rely on the NW2 corpse flag here: it can arrive later than the entity
    -- and the target-info panel must still obey the proximity limit.
    if (isRagdoll) then
        local client = LocalPlayer()

        if (IsValid(client)) then
            local targetPosition = entity:NearestPoint(client:GetShootPos())

            if (client:GetShootPos():DistToSqr(targetPosition)
                > CORPSE_INFO_DISTANCE * CORPSE_INFO_DISTANCE) then
                return false
            end
        end
    end

    if (entity:IsPlayer() and entity:IsBot()
        and entity:GetNW2Bool("myrp_testbot_dead", false)) then
        Log("Suppressed target info for dead test bot " .. entity:Nick())
        return false
    end
end)

hook.Add("OnEntityCreated", "MYRP_Corpses_TraceRagdollCreated", function(entity)
    if (!IsValid(entity) or (entity:GetClass() != "prop_ragdoll" and entity:GetClass() != "hl2mp_ragdoll")) then return end
    timer.Simple(0, function()
        if (IsValid(entity) and entity:GetNW2Bool("myrp_corpse", false)) then
            Log("Corpse received: ent=" .. entity:EntIndex()
                .. ", name=" .. entity:GetNW2String("myrp_corpse_name", "<none>"))
        end
    end)
end)

Log("Client diagnostics loaded.")
