if (not SERVER) then return end

local CORPSE_INVENTORY = "myrp_corpse"
local BOT_INVENTORY = "myrp_testbot"
local CORPSE_LIFETIME = 300
local USE_DISTANCE = 105 -- approximately 2 metres in Source units

-- Helix does not enforce storage distance itself, so guard the shared server entry point.
local originalStorageOpen = ix.storage.Open

ix.storage.Open = function(client, inventory, info)
    local storageInfo = inventory and inventory.storageInfo
    local entity = (info and info.entity) or (storageInfo and storageInfo.entity)

    if (IsValid(client) and IsValid(entity)
        and entity:GetNW2Bool("myrp_corpse", false)
        and client:GetPos():DistToSqr(entity:GetPos()) > USE_DISTANCE * USE_DISTANCE) then
        client:Notify("Подойдите ближе к телу, чтобы обыскать его.")
        return
    end

    return originalStorageOpen(client, inventory, info)
end

local function IsCorpseRagdoll(entity)
    if (not IsValid(entity)) then return false end
    local class = entity:GetClass()
    return class == "prop_ragdoll" or class == "hl2mp_ragdoll"
end
local corpseInventoryIDs = {}

local function CorpseLog(level, message)
    MsgC(Color(115, 185, 225), "[MYRP:CORPSES][SERVER][" .. tostring(level) .. "] ",
        color_white, tostring(message) .. "\n")
end

ix.item.RegisterInv(CORPSE_INVENTORY, 10, 10)
ix.item.RegisterInv(BOT_INVENTORY, 10, 10)

local function IsTestBot(client)
    return IsValid(client) and client:IsPlayer() and client:IsBot()
        and client.ixMYRPTestBot == true
end

local function DeleteTemporaryInventory(inventory)
    if (not inventory or not inventory.GetID) then return end

    local id = inventory:GetID()
    corpseInventoryIDs[id] = nil

    if (inventory.storageInfo) then
        ix.storage.Close(inventory)
    end

    for _, item in pairs(inventory:GetItems(true)) do
        if (item and item.Remove) then
            item:Remove()
        end
    end

    local query = mysql:Delete("ix_inventories")
    query:Where("inventory_id", id)
    query:Execute()

    ix.item.inventories[id] = nil
end

local function CreateBotInventory(bot)
    if (not IsTestBot(bot) or not bot:Alive() or bot.ixMYRPTestInventoryCreating) then
        return
    end

    if (bot.ixMYRPTestInventory) then
        DeleteTemporaryInventory(bot.ixMYRPTestInventory)
        bot.ixMYRPTestInventory = nil
    end

    bot.ixMYRPTestInventoryCreating = true

    ix.item.NewInv(0, BOT_INVENTORY, function(inventory)
        if (not IsValid(bot) or not IsTestBot(bot) or not bot:Alive()) then
            if (IsValid(bot)) then
                bot.ixMYRPTestInventoryCreating = nil
            end

            DeleteTemporaryInventory(inventory)
            return
        end

        bot.ixMYRPTestInventory = inventory
        bot.ixMYRPTestInventoryCreating = nil

        local added = inventory:Add("smg1", 1, {})

        if (not added) then
            print("[MYRP:CORPSES] Не удалось выдать тестовый предмет SMG боту " .. bot:Nick())
        else
            print("[MYRP:CORPSES] Выдан тестовый предмет SMG боту " .. bot:Nick())
        end
    end)
end

local function GetSourceInventory(client)
    if (IsTestBot(client)) then
        return client.ixMYRPTestInventory
    end

    local character = client:GetCharacter()

    return character and character:GetInventory() or nil
end

local function MoveInventoryToCorpse(client, ragdoll)
    if (not IsValid(client) or not IsValid(ragdoll)) then
        CorpseLog("WARN", "Move aborted: invalid client/ragdoll.")
        return
    end

    if (ragdoll.ixMYRPCorpseInventoryCreating or ragdoll.ixMYRPCorpseInventory) then
        CorpseLog("DEBUG", "Duplicate corpse setup ignored: ent=" .. ragdoll:EntIndex()
            .. ", owner=" .. client:Nick())
        return
    end

    local source = GetSourceInventory(client)

    if (not source) then
        CorpseLog("ERROR", "No source inventory: owner=" .. client:Nick()
            .. ", bot=" .. tostring(IsTestBot(client))
            .. ", character=" .. tostring(client:GetCharacter() ~= nil))
        return
    end

    CorpseLog("INFO", "Preparing corpse: owner=" .. client:Nick()
        .. ", ragdoll=" .. ragdoll:GetClass() .. "#" .. ragdoll:EntIndex()
        .. ", sourceInventory=" .. tostring(source:GetID()))

    ragdoll.ixMYRPCorpseInventoryCreating = true
    ragdoll.ixMYRPCorpseOwner = client

    ix.item.NewInv(0, CORPSE_INVENTORY, function(corpseInventory)
        if (not IsValid(ragdoll)) then
            DeleteTemporaryInventory(corpseInventory)
            return
        end

        ragdoll.ixMYRPCorpseInventory = corpseInventory
        ragdoll.ixMYRPCorpseInventoryCreating = nil
        corpseInventoryIDs[corpseInventory:GetID()] = true
        ragdoll:SetNW2Bool("myrp_corpse", true)
        ragdoll:SetNW2String("myrp_corpse_name", client:Nick())
        ragdoll:SetUseType(SIMPLE_USE)

        local items = source:GetItems(true)
        local moved = 0
        local failed = 0

        for _, item in pairs(items) do
            if (item and item.Transfer and item.invID == source:GetID()) then
                local success = item:Transfer(corpseInventory:GetID(), nil, nil, client)

                if (success) then
                    moved = moved + 1
                else
                    failed = failed + 1
                    print("[MYRP:CORPSES] Не удалось перенести предмет " .. tostring(item.uniqueID)
                        .. " с игрока " .. client:Nick() .. " в инвентарь трупа.")
                end
            end
        end

        if (IsTestBot(client)) then
            client.ixMYRPTestInventory = nil
        end

        CorpseLog("INFO", "Corpse ready: owner=" .. client:Nick()
            .. ", entity=" .. ragdoll:EntIndex()
            .. ", inventory=" .. tostring(corpseInventory:GetID())
            .. ", moved=" .. moved .. ", failed=" .. failed)

        ragdoll:CallOnRemove("MYRP_CorpseInventoryCleanup", function(entity)
            local inventory = entity.ixMYRPCorpseInventory

            if (inventory) then
                DeleteTemporaryInventory(inventory)
            end
        end)

        timer.Simple(CORPSE_LIFETIME, function()
            if (IsValid(ragdoll)) then
                ragdoll:Remove()
            end
        end)
    end)
end

hook.Add("CreateEntityRagdoll", "MYRP_CorpseLooting_CreateRagdoll", function(client, ragdoll)
    if (not IsValid(client) or not client:IsPlayer() or not IsValid(ragdoll)) then
        CorpseLog("WARN", "CreateEntityRagdoll received invalid arguments.")
        return
    end

    CorpseLog("INFO", "CreateEntityRagdoll: owner=" .. client:Nick()
        .. ", ragdoll=" .. ragdoll:GetClass() .. "#" .. ragdoll:EntIndex())

    timer.Simple(0, function()
        if (IsValid(client) and IsValid(ragdoll)) then
            MoveInventoryToCorpse(client, ragdoll)
        end
    end)
end)

local function CreateFallbackRagdoll(client)
    local existing = client:GetRagdollEntity()
    local model = client:GetModel()

    -- Some test bots expose an hl2mp_ragdoll entity without an assigned model.
    -- Such an entity is not a usable lootable corpse, so replace it with a real prop_ragdoll.
    if (IsValid(existing)) then
        local existingModel = existing:GetModel()

        if (isstring(existingModel) and existingModel ~= ""
            and util.IsValidModel(existingModel)) then
            return existing
        end

        CorpseLog("WARN", "Replacing invalid engine ragdoll: ent=" .. existing:EntIndex()
            .. ", class=" .. existing:GetClass()
            .. ", model=" .. tostring(existingModel))
        existing:Remove()
    end

    if (not isstring(model) or model == "" or not util.IsValidModel(model)) then
        CorpseLog("ERROR", "Cannot create corpse: invalid player model=" .. tostring(model)
            .. ", owner=" .. client:Nick())
        return
    end

    local ragdoll = ents.Create("prop_ragdoll")

    if (not IsValid(ragdoll)) then
        CorpseLog("ERROR", "ents.Create(prop_ragdoll) failed for " .. client:Nick())
        return
    end

    ragdoll:SetModel(model)
    ragdoll:SetPos(client:GetPos())
    ragdoll:SetAngles(client:GetAngles())
    ragdoll:SetSkin(client:GetSkin() or 0)

    for group = 0, client:GetNumBodyGroups() - 1 do
        ragdoll:SetBodygroup(group, client:GetBodygroup(group))
    end

    ragdoll:Spawn()
    ragdoll:Activate()
    ragdoll:SetUseType(SIMPLE_USE)
    ragdoll:SetCollisionGroup(COLLISION_GROUP_WEAPON)

    local velocity = client:GetVelocity()

    for bone = 0, ragdoll:GetPhysicsObjectCount() - 1 do
        local physics = ragdoll:GetPhysicsObjectNum(bone)

        if (IsValid(physics)) then
            physics:SetVelocity(velocity)
        end
    end

    CorpseLog("INFO", "Created replacement corpse ragdoll: ent=" .. ragdoll:EntIndex()
        .. ", class=" .. ragdoll:GetClass()
        .. ", model=" .. tostring(ragdoll:GetModel()))

    return ragdoll
end

hook.Add("PlayerDeath", "MYRP_CorpseLooting_DeathFallback", function(client)
    CorpseLog("INFO", "PlayerDeath: name=" .. client:Nick()
        .. ", bot=" .. tostring(IsTestBot(client))
        .. ", character=" .. tostring(client:GetCharacter() ~= nil)
        .. ", sourceInventory=" .. tostring(GetSourceInventory(client) ~= nil))

    if (IsTestBot(client)) then
        client:SetNW2Bool("myrp_testbot_dead", true)
    end

    timer.Simple(0.1, function()
        if (not IsValid(client)) then return end

        local ragdoll = CreateFallbackRagdoll(client)

        if (IsValid(ragdoll)) then
            CorpseLog("DEBUG", "Death fallback ragdoll=" .. ragdoll:GetClass()
                .. "#" .. ragdoll:EntIndex()
                .. ", alreadyMarked=" .. tostring(ragdoll.ixMYRPCorpseInventory ~= nil))
            MoveInventoryToCorpse(client, ragdoll)
        else
            CorpseLog("ERROR", "Failed to create ragdoll for " .. client:Nick())
        end
    end)
end)

hook.Add("PlayerSpawn", "MYRP_CorpseLooting_TestBotInventory", function(client)
    if (not IsTestBot(client)) then return end

    client:SetNW2Bool("myrp_testbot_dead", false)
    CorpseLog("INFO", "Test bot spawned: " .. client:Nick())

    timer.Simple(0.1, function()
        if (IsValid(client) and IsTestBot(client) and client:Alive()) then
            CreateBotInventory(client)
        end
    end)
end)

hook.Add("InventoryItemAdded", "MYRP_Corpses_LogTransfers", function(oldInventory, newInventory, item)
    local oldID = oldInventory and oldInventory.GetID and oldInventory:GetID() or -1
    local newID = newInventory and newInventory.GetID and newInventory:GetID() or -1

    if (corpseInventoryIDs[oldID] or corpseInventoryIDs[newID]) then
        CorpseLog("INFO", "Item transfer: item=" .. tostring(item and item.uniqueID or "<unknown>")
            .. ", fromInventory=" .. tostring(oldID)
            .. ", toInventory=" .. tostring(newID)
            .. ", fromCorpse=" .. tostring(corpseInventoryIDs[oldID] == true)
            .. ", toCorpse=" .. tostring(corpseInventoryIDs[newID] == true))
    end
end)

hook.Add("PlayerDisconnected", "MYRP_CorpseLooting_TestBotCleanup", function(client)
    if (IsTestBot(client) and client.ixMYRPTestInventory) then
        DeleteTemporaryInventory(client.ixMYRPTestInventory)
        client.ixMYRPTestInventory = nil
    end
end)

-- Remove temporary inventories left behind by an unclean server shutdown.
hook.Add("LoadData", "MYRP_CorpseLooting_CleanupOldInventories", function()
    local query = mysql:Select("ix_inventories")
    query:Select("inventory_id")
    query:Select("inventory_type")

    query:Callback(function(rows)
        if (not istable(rows)) then return end

        for _, row in ipairs(rows) do
            if (row.inventory_type == CORPSE_INVENTORY or row.inventory_type == BOT_INVENTORY) then
                local id = tonumber(row.inventory_id)

                if (id) then
                    local deleteItems = mysql:Delete("ix_items")
                    deleteItems:Where("inventory_id", id)
                    deleteItems:Execute()

                    local deleteInventory = mysql:Delete("ix_inventories")
                    deleteInventory:Where("inventory_id", id)
                    deleteInventory:Execute()

                    ix.item.inventories[id] = nil
                end
            end
        end
    end)

    query:Execute()
end)

concommand.Add("myrp_corpse_list", function(client)
    if (IsValid(client) and not client:IsAdmin()) then return end

    local count = 0
    for _, entity in ipairs(ents.GetAll()) do
        if (IsCorpseRagdoll(entity) and entity:GetNW2Bool("myrp_corpse", false)) then
            count = count + 1

            local model = entity:GetModel() or "<none>"
            local corpseName = entity:GetNW2String("myrp_corpse_name", "<none>") or "<none>"
            local inventoryID = "nil"
            local inventory = entity.ixMYRPCorpseInventory

            if (inventory and inventory.GetID) then
                inventoryID = tostring(inventory:GetID() or "nil")
            end

            local pos = entity:GetPos()
            local posText = "<unavailable>"

            if (isvector(pos)) then
                posText = string.format("%.1f %.1f %.1f", pos.x, pos.y, pos.z)
            end

            MsgN("[MYRP:CORPSES][LIST] ent=" .. entity:EntIndex()
                .. ", class=" .. entity:GetClass()
                .. ", model=" .. model
                .. ", name=" .. corpseName
                .. ", inventory=" .. inventoryID
                .. ", creating=" .. tostring(entity.ixMYRPCorpseInventoryCreating == true)
                .. ", pos=" .. posText)
        end
    end

    MsgN("[MYRP:CORPSES][LIST] marked corpses=" .. count)
end)

print("[MYRP:CORPSES][SERVER] Corpse looting loaded.")
