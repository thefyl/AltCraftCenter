local addonName, ns = ...
local L, Data, Pricing = ns.L, ns.Data, ns.Pricing

-- Añade a la ventana de profesión estándar (ProfessionsFrame) la ganancia al desencantar
-- y qué otros personajes conocen la receta. "Fabricar" y "Ganancia" ya los pinta
-- Auctionator ahí mismo; si Auctionator no está, los pintamos nosotros.
local Hook = {}
ns.ProfessionsHook = Hook

local function auctionatorFrame()
    local frame = _G.AuctionatorCraftingInfoProfessionsFrame
    return frame and frame:IsShown() and frame or nil
end

local function ensureRecipe(recipeID)
    local rec = Data.db.recipes[recipeID]
    if rec and rec.reagents then return rec end
    local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
    if not info then return nil end
    rec = rec or {}
    rec.name, rec.icon = info.name, info.icon
    Data.ReadSchematic(recipeID, rec)
    rec.prof = rec.prof or (C_TradeSkillUI.GetBaseProfessionInfo() or {}).professionID
    Data.db.recipes[recipeID] = rec
    return rec
end

-- Anota el fondo que usa el juego para esta profesión, para pintar el mismo en AltCraftCenter.
local function rememberBackground(form)
    local background = form and form.Background
    local atlas = background and background.GetAtlas and background:GetAtlas()
    local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
    local profID = base and base.professionID
    if not atlas or not profID or not Data.PROFESSION_BY_ID[profID] then return end
    Data.db.options.backgrounds = Data.db.options.backgrounds or {}
    Data.db.options.backgrounds[profID] = atlas
end

-- Copia el orden de secciones y recetas tal como lo muestra la ventana estándar.
local function rememberOrder()
    local list = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.RecipeList
    local provider = list and list.ScrollBox and list.ScrollBox.GetDataProvider and list.ScrollBox:GetDataProvider()
    local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
    local profID = base and base.professionID
    if not provider or not provider.ForEach or not profID or not Data.PROFESSION_BY_ID[profID] then return end
    local order = {cats = {}, recipes = {}, count = 0}
    local position = 0
    provider:ForEach(function(node)
        local data = node.GetData and node:GetData() or node
        position = position + 1
        if data.categoryInfo and data.categoryInfo.name then
            order.cats[data.categoryInfo.name] = position
        elseif data.recipeInfo and data.recipeInfo.recipeID then
            -- si está también en Favoritos, vale la última aparición (la de su sección)
            if not order.recipes[data.recipeInfo.recipeID] then order.count = order.count + 1 end
            order.recipes[data.recipeInfo.recipeID] = position
        end
    end, TreeDataProviderConstants and TreeDataProviderConstants.IncludeCollapsed)
    -- con la búsqueda o un filtro puesto la lista sale incompleta: no pisar una mejor
    local old = Data.db.nativeOrder[profID]
    if order.count > 0 and (not old or order.count >= old.count) then Data.db.nativeOrder[profID] = order end
end

function Hook.Update()
    pcall(rememberOrder)
    rememberBackground(Hook.form)
    local form = Hook.form
    local box = Hook.box
    if not form or not box then return end
    local info = form.GetRecipeInfo and form:GetRecipeInfo()
    if not info or not info.recipeID then box:Hide(); return end
    local recipeID = info.recipeID
    local rec = ensureRecipe(recipeID)
    if not rec then box:Hide(); return end
    Data.ReadTools(recipeID, rec)

    local eval = Pricing.Evaluate(recipeID) or {}
    local lines = {}
    local auc = auctionatorFrame()
    if not auc then
        lines[#lines + 1] = L.TO_CRAFT .. " " .. Pricing.Money(eval.cost)
        if eval.out then lines[#lines + 1] = L.PROFIT .. " " .. Pricing.Money(eval.profit) end
    end
    if eval.out and eval.disenchantable then
        lines[#lines + 1] = L.PROFIT_DE .. " " .. Pricing.Money(eval.deProfit)
    end
    local others = {}
    for _, k in ipairs(Data.Knowers(recipeID)) do
        if not k.current then others[#others + 1] = ns.UI.ClassColored(k.name, k.class) end
    end
    if #others > 0 then
        lines[#lines + 1] = "|cffffd100" .. L.ALSO_KNOWN_BY .. "|r " .. table.concat(others, ", ")
    end
    if #lines == 0 then box:Hide(); return end
    box.text:SetText(table.concat(lines, "\n"))
    box:ClearAllPoints()
    if auc then
        box:SetPoint("TOPLEFT", auc, "BOTTOMLEFT", 0, -2)
    else
        local reagents = form.Reagents
        if reagents then
            box:SetPoint("TOPLEFT", reagents, "BOTTOMLEFT", 0, -15)
        else
            box:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 20, 60)
        end
    end
    box:SetHeight(math.max(16, box.text:GetStringHeight()))
    box:Show()
end

local queued = false
function Hook.Request()
    if queued then return end
    queued = true
    -- un frame después, para que Auctionator ya haya colocado sus líneas
    C_Timer.After(0, function()
        queued = false
        Hook.Update()
    end)
end

local function attach()
    if Hook.form or not ProfessionsFrame then return end
    local form = ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
    if not form then return end
    Hook.form = form

    local box = CreateFrame("Frame", "AltCraftCenterProfessionsInfo", form)
    box:SetSize(300, 16)
    box:SetFrameLevel(form:GetFrameLevel() + 30)
    box.text = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    box.text:SetPoint("TOPLEFT")
    box.text:SetJustifyH("LEFT")
    box.text:SetSpacing(1.5)
    box:Hide()
    Hook.box = box

    -- Mismo enganche que usa Auctionator en Forever (SchematicForm:Init).
    if form.Init then hooksecurefunc(form, "Init", Hook.Request) end
    if form.RegisterCallback and ProfessionsRecipeSchematicFormMixin and ProfessionsRecipeSchematicFormMixin.Event then
        pcall(form.RegisterCallback, form, ProfessionsRecipeSchematicFormMixin.Event.AllocationsModified, Hook.Request, box)
    end

    -- Botón para abrir AltCraftCenter desde la ventana estándar.
    local button = CreateFrame("Button", "AltCraftCenterProfessionsButton", ProfessionsFrame)
    button:SetSize(22, 22)
    button:SetPoint("TOPRIGHT", ProfessionsFrame, "TOPRIGHT", -26, -1)
    button:SetFrameLevel(ProfessionsFrame:GetFrameLevel() + 600)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetTexture("Interface\\Icons\\Trade_BlackSmithing")
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.OPEN_ALTCRAFTCENTER, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    button:SetScript("OnClick", function()
        local info = form.GetRecipeInfo and form:GetRecipeInfo()
        local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
        ns.UI.Show(base and base.professionID, info and info.recipeID)
    end)
end

function Hook.Init()
    if EventUtil and EventUtil.ContinueOnAddOnLoaded then
        EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions", attach)
    elseif ProfessionsFrame then
        attach()
    end
end
