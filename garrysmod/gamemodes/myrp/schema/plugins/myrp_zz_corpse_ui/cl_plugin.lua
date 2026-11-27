if (not CLIENT) then return end

local function GetTheme()
    if (MYRP and MYRP.UI and MYRP.UI.GetTheme) then
        return MYRP.UI.GetTheme(LocalPlayer())
    end

    return {
        accent = Color(110, 175, 225),
        panel = Color(8, 15, 22, 245),
        panelInner = Color(15, 25, 36, 245)
    }
end

surface.CreateFont("MYRP_CorpseStorage_Header", {
    font = "Roboto",
    size = 14,
    weight = 800,
    antialias = true,
    extended = true
})

surface.CreateFont("MYRP_CorpseStorage_Hint", {
    font = "Roboto",
    size = 13,
    weight = 500,
    antialias = true,
    extended = true
})

local function DrawInventoryFrame(panel, width, height)
    local theme = GetTheme()
    local accent = theme.accent
    local background = theme.panel
    local inner = theme.panelInner

    draw.RoundedBox(9, 0, 0, width, height, Color(3, 8, 13, 245))
    draw.RoundedBox(8, 1, 1, width - 2, height - 2,
        Color(background.r, background.g, background.b, 248))
    draw.RoundedBox(7, 3, 3, width - 6, height - 6,
        Color(inner.r, inner.g, inner.b, 245))
    draw.RoundedBoxEx(7, 3, 3, width - 6, 29,
        Color(0, 0, 0, 100), true, true, false, false)
    draw.RoundedBox(2, 12, 3, width - 24, 2,
        Color(accent.r, accent.g, accent.b, 220))

    surface.SetDrawColor(accent.r, accent.g, accent.b, 115)
    surface.DrawOutlinedRect(0, 0, width, height, 1)
    surface.SetDrawColor(accent.r, accent.g, accent.b, 65)
    surface.DrawLine(12, 32, width - 12, 32)

    local header = panel.myrpStorageSide == "corpse"
        and "01  /  ОБЫСК ТЕЛА"
        or "02  /  ЛИЧНЫЕ ВЕЩИ"

    draw.SimpleText(header, "MYRP_CorpseStorage_Header",
        13, 17, Color(accent.r, accent.g, accent.b, 245),
        TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
end

local inventoryClass = vgui.GetControlTable("ixInventory")

if (inventoryClass and not inventoryClass.myrpCorpseStyleInstalled) then
    inventoryClass.myrpCorpseStyleInstalled = true
    local originalPaint = inventoryClass.Paint

    inventoryClass.Paint = function(self, width, height)
        if (not self.myrpCorpseStorage) then
            if (originalPaint) then
                return originalPaint(self, width, height)
            end

            derma.SkinFunc("PaintBaseFrame", self, width, height)
            return
        end

        DrawInventoryFrame(self, width, height)
    end
end

local storageClass = vgui.GetControlTable("ixStorageView")

if (storageClass and not storageClass.myrpCorpseStyleInstalled) then
    storageClass.myrpCorpseStyleInstalled = true
    local originalInit = storageClass.Init

    storageClass.Init = function(self, ...)
        originalInit(self, ...)

        self.myrpCorpseStorage = true

        if (IsValid(self.storageInventory)) then
            self.storageInventory.myrpCorpseStorage = true
            self.storageInventory.myrpStorageSide = "corpse"
            self.storageInventory:SetTitle("")

            if (IsValid(self.storageInventory.lblTitle)) then
                self.storageInventory.lblTitle:SetVisible(false)
            end
        end

        if (IsValid(ix.gui.inv1)) then
            ix.gui.inv1.myrpCorpseStorage = true
            ix.gui.inv1.myrpStorageSide = "player"
            ix.gui.inv1:SetTitle("")

            if (IsValid(ix.gui.inv1.lblTitle)) then
                ix.gui.inv1.lblTitle:SetVisible(false)
            end
        end

        if (MYRP and MYRP.UI and MYRP.UI.PlaySound) then
            MYRP.UI.PlaySound("open")
        end
    end

    storageClass.Paint = function(self, width, height)
        ix.util.DrawBlurAt(0, 0, width, height)
        surface.SetDrawColor(2, 6, 10, 205)
        surface.DrawRect(0, 0, width, height)

        local theme = GetTheme()
        local accent = theme.accent

        draw.SimpleText("MYRP  /  ПЕРЕМЕЩЕНИЕ СНАРЯЖЕНИЯ",
            "MYRP_CorpseStorage_Header", width * 0.5, height * 0.5 - 360,
            Color(accent.r, accent.g, accent.b, 235),
            TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        draw.SimpleText("ПЕРЕТАЩИ ПРЕДМЕТ ИЗ ОДНОГО ОКНА В ДРУГОЕ",
            "MYRP_CorpseStorage_Hint", width * 0.5, height * 0.5 + 360,
            Color(205, 218, 230, 190),
            TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

        for _, child in ipairs(self:GetChildren()) do
            if (IsValid(child) and child.PaintManual) then
                child:PaintManual()
            end
        end
    end
end

print("[MYRP:CORPSE_UI][CLIENT] MYRP corpse inventory styling loaded.")
