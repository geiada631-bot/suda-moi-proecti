-- MYRP Match Flow reconnect persistence.
-- Restores the active character, profession, world position and death countdown
-- after retry / a network reconnect. Combat disconnects are treated as deaths.

if not SERVER then return end

local SESSION_DATA_KEY = "myrp_matchflow_reconnect_sessions"
local SESSION_TTL = 1800
local COMBAT_TAG_DURATION = 15
local RESPAWN_DELAY = 30
local RECONNECT_DELAY = 30
local INITIAL_SPAWN_GRACE = 1.2
local LOAD_TIMEOUT = 60

local sessions = ix.data.Get(SESSION_DATA_KEY, {}, false, true)
if not istable(sessions) then
    sessions = {}
end

util.AddNetworkString("myrpMatchflowResumePending")
util.AddNetworkString("myrpMatchflowResumeComplete")
util.AddNetworkString("myrpMatchflowResumeFailed")
util.AddNetworkString("myrpMatchflowReconnectLock")
util.AddNetworkString("myrpMatchflowReconnectUnlock")

local function Log(level, message)
    MsgN("[MYRP:SESSION][" .. tostring(level or "INFO") .. "] " .. tostring(message))
end

local function SaveSessions()
    ix.data.Set(SESSION_DATA_KEY, sessions, false, true)
end

local function FindClassByUniqueID(uniqueID)
    if not isstring(uniqueID) or uniqueID == "" then return nil end

    for _, class in pairs(ix.class.list or {}) do
        if class.uniqueID == uniqueID then
            return class
        end
    end
end

local function GetAllowedFactionModel(client, character, requestedModel)
    if not isstring(requestedModel) or requestedModel == "" then return nil end

    local factionIndex = character:GetFaction()
    local faction = ix.faction.indices[tonumber(factionIndex) or factionIndex]
    if not faction then return nil end

    local models = faction.GetModels and faction:GetModels(client) or faction.models or {}

    for _, entry in pairs(models) do
        local modelPath = isstring(entry) and entry or (istable(entry) and entry[1])

        if isstring(modelPath)
            and string.lower(modelPath) == string.lower(requestedModel)
            and util.IsValidModel(modelPath)
            and modelPath ~= "models/error.mdl" then

            return modelPath
        end
    end
end

local function GetCharacterFactionID(character)
    if not character or not character.GetFaction then return nil end

    local factionIndex = character:GetFaction()
    local faction = ix.faction.indices[tonumber(factionIndex) or factionIndex]

    return faction and string.lower(tostring(faction.uniqueID)) or nil
end

local function RemoveSession(steamID64)
    if sessions[steamID64] == nil then return end

    sessions[steamID64] = nil
    SaveSessions()
end

-- Remove expired records and records from a different map. A position from an
-- old round/map must never be used as a spawn point in the new round.
do
    local changed = false
    local now = os.time()
    local currentMap = game.GetMap()

    for steamID64, state in pairs(sessions) do
        if not istable(state)
            or (tonumber(state.expiresAt) or 0) <= now
            or state.map ~= currentMap then

            sessions[steamID64] = nil
            changed = true
        end
    end

    if changed then
        SaveSessions()
    end
end

local function TagCombat(playerEntity)
    if IsValid(playerEntity) and playerEntity:IsPlayer() and not playerEntity:IsBot() then
        playerEntity.ixMatchflowLastCombatAt = CurTime()
    end
end

-- A short PvP combat tag makes disconnecting during an active fight count as
-- a death on reconnect. It covers both the attacker and the victim.
hook.Add("EntityTakeDamage", "MYRP.MatchFlow.TrackReconnectCombat", function(target, damageInfo)
    if not IsValid(target) or not damageInfo or damageInfo:GetDamage() <= 0 then
        return
    end

    local attacker = damageInfo:GetAttacker()
    local owner = IsValid(attacker) and attacker.GetOwner and attacker:GetOwner() or nil
    local sourcePlayer = IsValid(attacker) and attacker:IsPlayer() and attacker or owner

    -- Prevent attacking while the reconnect penalty is active.
    if IsValid(sourcePlayer)
        and sourcePlayer:IsPlayer()
        and (tonumber(sourcePlayer.ixMatchflowReconnectLockUntil) or 0) > CurTime() then
        return true
    end

    if target:IsPlayer() then
        if IsValid(attacker) and attacker:IsPlayer() then
            TagCombat(target)
            TagCombat(attacker)
        elseif IsValid(owner) and owner:IsPlayer() then
            TagCombat(target)
            TagCombat(owner)
        end
    end
end)

local function SaveReconnectSession(client)
    if not IsValid(client) or not client:IsPlayer() or client:IsBot() then
        return
    end

    local character = client:GetCharacter()
    if not character then
        -- This can happen if a client disconnects while the reconnect loader
        -- is still waiting for Helix's character list. Keep the old record.
        return
    end

    local steamID64 = client:SteamID64()
    if not isstring(steamID64) or steamID64 == "" then return end

    local position = client:GetPos()
    local eyeAngles = client:EyeAngles()
    local class = ix.class.list[character:GetClass()]
    local isAlive = client:Alive()
    local lastCombatAt = tonumber(client.ixMatchflowLastCombatAt) or 0
    local combatLogged = isAlive and lastCombatAt > 0
        and (CurTime() - lastCombatAt) <= COMBAT_TAG_DURATION

    local isDead = not isAlive or combatLogged
    local deathRemaining = 0

    if combatLogged then
        -- A combat disconnect cannot be used to re-enter the fight from behind.
        deathRemaining = RESPAWN_DELAY
    elseif isDead then
        local deadline = tonumber(client.ixMatchflowRespawnAt)
            or tonumber(client:GetNetVar("deathTime"))

        deathRemaining = deadline and math.max(0, math.ceil(deadline - CurTime()))
            or RESPAWN_DELAY
    end

    sessions[steamID64] = {
        characterID = character:GetID(),
        factionID = GetCharacterFactionID(character),
        classID = class and class.uniqueID or nil,
        model = character:GetModel(),
        map = game.GetMap(),
        position = {x = position.x, y = position.y, z = position.z},
        angles = {p = eyeAngles.p, y = eyeAngles.y, r = eyeAngles.r},
        health = isAlive and client:Health() or 0,
        armor = isAlive and client:Armor() or 0,
        dead = isDead,
        deathRemaining = deathRemaining,
        combatLogged = combatLogged,
        savedAt = os.time(),
        expiresAt = os.time() + SESSION_TTL
    }

    SaveSessions()

    Log("INFO", "Saved reconnect state: player=" .. client:SteamName()
        .. "; characterID=" .. tostring(character:GetID())
        .. "; faction=" .. tostring(sessions[steamID64].factionID)
        .. "; class=" .. tostring(sessions[steamID64].classID)
        .. "; state=" .. (combatLogged and "combat-log/dead" or (isDead and "dead" or "alive"))
        .. "; deathRemaining=" .. tostring(deathRemaining)
        .. "; position=" .. tostring(position))
end

hook.Add("PlayerDisconnected", "MYRP.MatchFlow.SaveReconnectSession", SaveReconnectSession)

local function SendResumeMessage(messageName, client)
    if not IsValid(client) then return end

    net.Start(messageName)
    net.Send(client)
end

local function FailResume(client, steamID64, reason)
    if not IsValid(client) then return end

    RemoveSession(steamID64)
    client.ixMatchflowReconnectState = nil
    SendResumeMessage("myrpMatchflowResumeFailed", client)

    Log("WARN", "Reconnect restore failed for " .. client:SteamName()
        .. ": " .. tostring(reason) .. "; returning to faction selection.")
end

local function RestoreSavedClass(client, character, state)
    local class = FindClassByUniqueID(state.classID)

    if not class or class.faction ~= character:GetFaction() then
        Log("WARN", "Saved profession is no longer valid for character "
            .. tostring(character:GetID()) .. "; keeping faction default.")
        return
    end

    local oldClass = character:GetClass()
    if oldClass == class.index then return end

    -- The Helix PlayerLoadedCharacter gamemode hook assigns the faction's
    -- default class. Restore the previously active class after that hook.
    character:SetClass(class.index)
    hook.Run("PlayerJoinedClass", client, class.index, oldClass)
end

local function RestoreSavedPosition(client, state)
    local position = state.position
    if istable(position)
        and isnumber(tonumber(position.x))
        and isnumber(tonumber(position.y))
        and isnumber(tonumber(position.z)) then

        client:SetPos(Vector(
            tonumber(position.x),
            tonumber(position.y),
            tonumber(position.z)
        ))
    end

    local angles = state.angles
    if istable(angles)
        and isnumber(tonumber(angles.p))
        and isnumber(tonumber(angles.y))
        and isnumber(tonumber(angles.r)) then

        client:SetEyeAngles(Angle(
            tonumber(angles.p),
            tonumber(angles.y),
            tonumber(angles.r)
        ))
    end

    client:SetLocalVelocity(vector_origin)
end

local function EndReconnectLock(client, reason)
    if not IsValid(client) then return end

    local steamID64 = client:SteamID64()
    timer.Remove("MYRP.MatchFlow.ReconnectLock." .. steamID64)

    if client.ixMatchflowReconnectLockUntil then
        client.ixMatchflowReconnectLockUntil = nil
        client:Freeze(false)

        net.Start("myrpMatchflowReconnectUnlock")
        net.Send(client)

        Log("INFO", "Reconnect lock ended: player=" .. client:SteamName()
            .. "; reason=" .. tostring(reason or "expired"))
    end
end

local function StartReconnectLock(client)
    if not IsValid(client) or not client:Alive() then return end

    local steamID64 = client:SteamID64()
    local timerName = "MYRP.MatchFlow.ReconnectLock." .. steamID64

    timer.Remove(timerName)
    client.ixMatchflowReconnectLockUntil = CurTime() + RECONNECT_DELAY
    client:Freeze(true)

    net.Start("myrpMatchflowReconnectLock")
        net.WriteUInt(RECONNECT_DELAY, 8)
    net.Send(client)

    timer.Create(timerName, RECONNECT_DELAY, 1, function()
        if IsValid(client) then
            EndReconnectLock(client, "timer expired")
        end
    end)

    Log("INFO", "Reconnect penalty started: player=" .. client:SteamName()
        .. "; duration=" .. RECONNECT_DELAY .. "s; player remains visible and vulnerable.")
end

hook.Add("StartCommand", "MYRP.MatchFlow.BlockReconnectInput", function(client, command)
    if not IsValid(client)
        or (tonumber(client.ixMatchflowReconnectLockUntil) or 0) <= CurTime() then
        return
    end

    command:SetButtons(0)
    command:SetForwardMove(0)
    command:SetSideMove(0)
    command:SetUpMove(0)
    command:SetImpulse(0)
end)

hook.Add("PlayerUse", "MYRP.MatchFlow.BlockReconnectUse", function(client)
    if IsValid(client)
        and (tonumber(client.ixMatchflowReconnectLockUntil) or 0) > CurTime() then
        return false
    end
end)

hook.Add("PlayerDeath", "MYRP.MatchFlow.CancelReconnectLockOnDeath", function(client)
    if IsValid(client) and client.ixMatchflowReconnectLockUntil then
        EndReconnectLock(client, "player died during reconnect penalty")
    end
end)

local function RestoreReconnectSession(client, steamID64, state)
    if not IsValid(client) then return end

    if client:GetCharacter() then
        FailResume(client, steamID64, "player already has an active character")
        return
    end

    local characterID = tonumber(state.characterID)
    local character = characterID and ix.char.loaded[characterID]

    if not character or tostring(character.steamID or "") ~= steamID64 then
        FailResume(client, steamID64, "saved character was not present in the restored character list")
        return
    end

    if state.map ~= game.GetMap() then
        FailResume(client, steamID64, "saved position belongs to another map")
        return
    end

    local canUse, reason = hook.Run("CanPlayerUseCharacter", client, character)
    if canUse == false then
        FailResume(client, steamID64, "character load denied: " .. tostring(reason or "unknown reason"))
        return
    end

    local savedModel = GetAllowedFactionModel(client, character, state.model)
    if savedModel then
        character:SetModel(savedModel)
    end

    hook.Run("PrePlayerLoadedCharacter", client, character, nil)
    character:Setup()
    client:Spawn()
    hook.Run("PlayerLoadedCharacter", client, character, nil)

    RestoreSavedClass(client, character, state)

    if state.dead == true then
        client:KillSilent()
    end

    RestoreSavedPosition(client, state)

    if state.dead == true then
        local remaining = math.Clamp(
            math.floor(tonumber(state.deathRemaining) or RESPAWN_DELAY),
            0,
            RESPAWN_DELAY
        )

        client.ixMatchflowRespawnAt = CurTime() + remaining
        client.ixMatchflowRespawnMenuSent = false
        client.ixMatchflowNextRespawnRequest = 0
        client:SetNetVar("deathStartTime", CurTime())
        client:SetNetVar("deathTime", client.ixMatchflowRespawnAt)

        if remaining > 0 then
            if client.SetAction then
                client:SetAction("@respawning", remaining)
            end

            net.Start("myrpMatchflowRespawnTimer")
                net.WriteUInt(remaining, 8)
            net.Send(client)
        elseif client.SetAction then
            client:SetAction()
        end
    else
        local maxHealth = math.max(1, client:GetMaxHealth())
        local savedHealth = math.Clamp(
            math.floor(tonumber(state.health) or maxHealth),
            1,
            maxHealth
        )
        local savedArmor = math.Clamp(
            math.floor(tonumber(state.armor) or 0),
            0,
            255
        )

        client:SetHealth(savedHealth)
        client:SetArmor(savedArmor)

        -- Alive players still receive a reconnect penalty, even when nobody
        -- damaged them. This prevents using retry to hide at an enemy base.
        StartReconnectLock(client)
    end

    RemoveSession(steamID64)
    client.ixMatchflowReconnectState = nil
    SendResumeMessage("myrpMatchflowResumeComplete", client)

    Log("INFO", "Restored reconnect session: player=" .. client:SteamName()
        .. "; characterID=" .. tostring(characterID)
        .. "; faction=" .. tostring(state.factionID)
        .. "; class=" .. tostring(state.classID)
        .. "; state=" .. (state.dead == true and "dead" or "alive")
        .. "; deathRemaining=" .. tostring(state.deathRemaining or 0)
        .. "; position=" .. tostring(client:GetPos()))
end

hook.Add("PlayerInitialSpawn", "MYRP.MatchFlow.BeginReconnectRestore", function(client)
    if not IsValid(client) or client:IsBot() then return end

    local steamID64 = client:SteamID64()
    local state = sessions[steamID64]

    if not istable(state) then return end

    if (tonumber(state.expiresAt) or 0) <= os.time() or state.map ~= game.GetMap() then
        RemoveSession(steamID64)
        return
    end

    client.ixMatchflowReconnectState = state
    SendResumeMessage("myrpMatchflowResumePending", client)

    Log("INFO", "Reconnect detected: player=" .. client:SteamName()
        .. "; characterID=" .. tostring(state.characterID)
        .. "; state=" .. (state.dead == true and "dead" or "alive")
        .. "; savedDeathRemaining=" .. tostring(state.deathRemaining or 0))

    local timerName = "MYRP.MatchFlow.Resume." .. steamID64
    local startedAt = CurTime()
    timer.Remove(timerName)

    timer.Create(timerName, 0.25, 0, function()
        if not IsValid(client) then
            timer.Remove(timerName)
            return
        end

        if CurTime() - startedAt > LOAD_TIMEOUT then
            timer.Remove(timerName)
            FailResume(client, steamID64, "Helix character list did not finish loading in time")
            return
        end

        -- Helix's initial-spawn cleanup runs one second after connection.
        -- Wait until it has completed before spawning the restored character.
        if CurTime() - startedAt < INITIAL_SPAWN_GRACE or not client.ixLoaded then
            return
        end

        timer.Remove(timerName)
        RestoreReconnectSession(client, steamID64, state)
    end)
end)

Log("INFO", "Reconnect persistence loaded; combatTag=" .. COMBAT_TAG_DURATION
    .. "s; reconnectTTL=" .. SESSION_TTL .. "s; profession and position restore enabled.")
