local addonName, ns = ...
local L, Data, Pricing = ns.L, ns.Data, ns.Pricing

local UI = {}
ns.UI = UI

local WIDTH, HEIGHT = 950, 580
local PROF_ROW, RECIPE_ROW = 30, 21
-- Medidas de la ventana original: cabecera de 25, 12 de separación sobre ella y 3 por debajo.
local HEADER_H, HEADER_GAP, HEADER_PAD = 25, 12, 3
local LEFT_W, MID_W = 210, 340
-- Redimensionado: márgenes y huecos entre columnas, y anchos mínimos para que nada se solape.
local GAPS_W, MID_MIN, RIGHT_MIN, MIN_HEIGHT = 28, 260, 360, 500
local MIN_WIDTH = LEFT_W + GAPS_W + MID_MIN + RIGHT_MIN + 2

local state = {profID = nil, recipeID = nil, filter = "all", query = "", qty = 1,
    view = "professions", selected = {}, moneyQuery = "", moneyFilter = "all", moneyMode = "sale"}
UI.state = state

local function classColored(name, class)
    local color = class and C_ClassColor and C_ClassColor.GetClassColor(class)
    if color then return color:WrapTextInColorCode(name) end
    return name
end
UI.ClassColored = classColored

local function itemCount(itemID)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(itemID) or 0 end
    return GetItemCount and GetItemCount(itemID) or 0
end
UI.ItemCount = itemCount

-- Cuántas veces puede fabricar el personaje actual con lo que lleva en las bolsas.
function UI.MaxCraftable(rec)
    if not rec or not rec.reagents or #rec.reagents == 0 then return 0 end
    local max = math.huge
    for _, reagent in ipairs(rec.reagents) do
        max = math.min(max, math.floor(itemCount(reagent[1]) / reagent[2]))
    end
    return max == math.huge and 0 or max
end

-- Tooltip del resultado: el objeto fabricado o, si no hay objeto (encantamientos), el propio hechizo.
-- Se usa solo rec.out: Pricing.OutputItem puede devolver un pergamino que no existe en este cliente.
local function setRecipeTooltip(recipeID, rec)
    if rec.out then GameTooltip:SetItemByID(rec.out) else GameTooltip:SetSpellByID(recipeID) end
end

-------------------------------------------------------------------------------
-- Shift + clic: enlazar en el chat si se está escribiendo; si no, buscar en la subasta.
-------------------------------------------------------------------------------
local function chatIsOpen()
    local get = (ChatFrameUtil and ChatFrameUtil.GetActiveWindow) or ChatEdit_GetActiveWindow
    return get and get() ~= nil
end

local function insertLink(link)
    if not link then return end
    if ChatFrameUtil and ChatFrameUtil.InsertLink then ChatFrameUtil.InsertLink(link)
    else ChatEdit_InsertLink(link) end
end

local function auctionHouseOpen()
    return (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or (AuctionFrame and AuctionFrame:IsShown())
end

-- Ejecuta callback cuando el juego ya tiene cargados los datos de todos los objetos.
local function whenLoaded(itemIDs, callback)
    local container = ContinuableContainer:Create()
    for _, itemID in ipairs(itemIDs) do
        container:AddContinuable(Item:CreateFromItemID(itemID))
    end
    container:ContinueOnLoad(callback)
end

-- entries: {{id = itemID, quantity = n}, ...}; extraName: texto suelto (encantamientos sin objeto).
local function searchAuctionHouse(entries, extraName)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.MultiSearchAdvanced) then
        print("|cffe6b34dAltCraftCenter:|r " .. L.NO_AUCTIONATOR)
        return
    end
    local ids = {}
    for _, entry in ipairs(entries) do ids[#ids + 1] = entry.id end
    whenLoaded(ids, function()
        if not auctionHouseOpen() then return end
        local terms = {}
        if extraName then terms[#terms + 1] = {searchString = extraName} end
        for _, entry in ipairs(entries) do
            local name = C_Item.GetItemInfo(entry.id)
            if name then
                terms[#terms + 1] = {searchString = name, isExact = true, quantity = entry.quantity}
            end
        end
        if #terms == 0 then return end
        local ok, err = pcall(api.MultiSearchAdvanced, "AltCraftCenter", terms)
        if not ok then print("|cffe6b34dAltCraftCenter:|r " .. tostring(err)) end
    end)
end

local function linkItem(itemID)
    if chatIsOpen() or not auctionHouseOpen() then
        whenLoaded({itemID}, function()
            local _, link = C_Item.GetItemInfo(itemID)
            insertLink(link)
        end)
    else
        searchAuctionHouse({{id = itemID}})
    end
end

-- Receta completa: en el chat, el objeto fabricado; en la subasta, el objeto y todos sus componentes.
local function linkRecipe(recipeID)
    local rec = recipeID and Data.db.recipes[recipeID]
    if not rec then return end
    local out = rec.out
    if chatIsOpen() or not auctionHouseOpen() then
        if out then
            linkItem(out)
        else
            insertLink(C_Spell.GetSpellLink and C_Spell.GetSpellLink(recipeID))
        end
        return
    end
    local entries = {}
    if out then entries[#entries + 1] = {id = out} end
    for _, reagent in ipairs(rec.reagents or {}) do
        entries[#entries + 1] = {id = reagent[1], quantity = reagent[2]}
    end
    searchAuctionHouse(entries, not out and rec.name or nil)
end

-------------------------------------------------------------------------------
-- Lista virtual sencilla con barra de desplazamiento propia (sin depender de plantillas).
-------------------------------------------------------------------------------
local function CreateList(parent, rowHeight, createRow, updateRow)
    local list = CreateFrame("Frame", nil, parent)
    list.items, list.offset, list.rows = {}, 0, {}
    list.rowHeight = rowHeight

    local bar = CreateFrame("Slider", nil, list)
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(10)
    bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", -2, -4)
    bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -2, 4)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(0, 0, 0, 0.35)
    bar:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    local thumb = bar:GetThumbTexture()
    thumb:SetSize(14, 22)
    bar:SetValueStep(1)
    bar:SetObeyStepOnDrag(true)
    bar:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        if value ~= list.offset then
            list.offset = value
            list:Render()
        end
    end)
    list.bar = bar

    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, delta)
        local _, max = bar:GetMinMaxValues()
        bar:SetValue(math.max(0, math.min(max, self.offset - delta * 3)))
    end)

    local function heightOf(item) return item.height or list.rowHeight end

    -- Cuántas filas caben a partir del elemento "first".
    function list:Visible(first)
        local free, count = self:GetHeight() - 4, 0
        for i = first, #self.items do
            free = free - heightOf(self.items[i])
            if free < 0 then break end
            count = count + 1
        end
        return math.max(1, count)
    end

    -- Último desplazamiento: aquel desde el que se ve hasta el final.
    function list:MaxOffset()
        local free = self:GetHeight() - 4
        for i = #self.items, 1, -1 do
            free = free - heightOf(self.items[i])
            if free < 0 then return math.min(i, #self.items - 1) end
        end
        return 0
    end

    function list:Render()
        local maxOffset = self:MaxOffset()
        if self.offset > maxOffset then self.offset = maxOffset end
        bar:SetMinMaxValues(0, maxOffset)
        bar:SetValue(self.offset)
        bar:SetShown(maxOffset > 0)
        local visible = self:Visible(self.offset + 1)
        local y = 2
        for i = 1, math.max(visible, #self.rows) do
            local item = i <= visible and self.items[self.offset + i]
            local row = self.rows[i]
            if item and not row then
                row = createRow(self, i)
                self.rows[i] = row
            end
            if item then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", self, "TOPLEFT", 4, -y)
                row:SetPoint("RIGHT", self, "RIGHT", -14, 0)
                row:SetHeight(heightOf(item))
                y = y + heightOf(item)
                updateRow(row, item)
                row:Show()
            elseif row then
                row:Hide()
            end
        end
    end

    function list:SetItems(items, keepOffset)
        self.items = items
        if not keepOffset then self.offset = 0 end
        self:Render()
    end

    list:SetScript("OnSizeChanged", function(self) self:Render() end)
    return list
end

local function Inset(parent)
    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    frame:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1})
    frame:SetBackdropBorderColor(0.32, 0.25, 0.12, 1)
    -- Fondo del libro de profesiones original (sin el emblema de cada profesión).
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    local atlas = "Professions-background-summarylist"
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        bg:SetAtlas(atlas)
    else
        -- si el cliente no tuviera ese atlas: piedra del juego en mosaico, teñida de marrón oscuro
        bg:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
        bg:SetHorizTile(true)
        bg:SetVertTile(true)
        bg:SetVertexColor(0.45, 0.34, 0.25)
    end
    return frame
end

local function Button(parent, text, width)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 110, 22)
    b:SetText(text)
    return b
end

-------------------------------------------------------------------------------
-- Columna izquierda: profesiones (compacta).
-------------------------------------------------------------------------------
local function profTooltip(row)
    local entry = row.entry
    if not entry then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(entry.name, 1, 0.82, 0)
    GameTooltip:AddLine(L.LEVELS_TOOLTIP, 0.7, 0.7, 0.7)
    for _, c in ipairs(entry.chars) do
        local label = classColored(c.name, c.class) .. (c.current and (" |cff808080(" .. L.YOU .. ")|r") or "")
        GameTooltip:AddDoubleLine(label, string.format("%d/%d", c.rank, c.max), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:Show()
end

local function createProfRow(list)
    local row = CreateFrame("Button", nil, list)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.highlight:SetAllPoints()
    row.highlight:SetColorTexture(1, 1, 1, 0.08)
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selected:SetColorTexture(1, 0.82, 0, 0.15)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 1)
    row.name:SetPoint("RIGHT", row, "RIGHT", -60, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sub:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, -1)
    row.sub:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)
    row.level = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.level:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -3)
    row:SetScript("OnEnter", profTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self, button)
        if not self.entry then return end
        if button == "RightButton" then
            ns.Core.OpenProfession(self.entry.id)
            return
        end
        UI.SelectProfession(self.entry.id)
    end)
    return row
end

local function updateProfRow(row, entry)
    row.entry = entry
    row.icon:SetTexture(entry.icon)
    row.name:SetText(entry.name)
    local best = entry.best
    row.level:SetText(best and string.format("%d/%d", best.rank, best.max) or "")
    local extra = #entry.chars > 1 and string.format(" |cff808080+%d|r", #entry.chars - 1) or ""
    row.sub:SetText(best and (classColored(best.name, best.class) .. extra) or "")
    row.selected:SetShown(entry.id == state.profID)
end

-------------------------------------------------------------------------------
-- Columna central: recetas.
-------------------------------------------------------------------------------
local function recipeTooltip(row)
    local item = row.item
    if not item or item.header then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    setRecipeTooltip(item.id, item.rec)
    GameTooltip:Show()
end

local function createRecipeRow(list)
    local row = CreateFrame("Button", nil, list)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.highlight:SetAllPoints()
    row.highlight:SetColorTexture(1, 1, 1, 0.07)
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selected:SetColorTexture(1, 0.82, 0, 0.16)
    -- cabecera de sección: mismas texturas y fuente que la ventana original
    local function headerTexture(layer)
        local texture = row:CreateTexture(nil, layer)
        texture:SetAtlas("common-button-list-collapseExpand")
        return texture
    end
    row.headerBg = headerTexture("ARTWORK")
    row.headerBg:SetPoint("LEFT")
    row.headerBg:SetPoint("RIGHT")
    row.headerBg:SetHeight(HEADER_H)
    row.headerGlow = headerTexture("HIGHLIGHT")
    row.headerGlow:SetAllPoints(row.headerBg)
    row.headerGlow:SetBlendMode("ADD")
    row.headerGlow:SetAlpha(0.4)
    row.headerText = row:CreateFontString(nil, "OVERLAY", "Game15Font_Shadow")
    row.headerText:SetPoint("LEFT", row.headerBg, "LEFT", 8, 0)
    row.headerText:SetPoint("RIGHT", row.headerBg, "RIGHT", -28, 0)
    row.headerText:SetJustifyH("LEFT")
    row.headerText:SetWordWrap(false)
    row.headerText:SetTextColor(1, 0.8235, 0)
    row.headerIcon = row:CreateTexture(nil, "OVERLAY")
    row.headerIcon:SetPoint("CENTER", row.headerBg, "RIGHT", -14, 0)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.text:SetPoint("LEFT", 6, 0)
    row.text:SetPoint("RIGHT", row, "RIGHT", -86, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    -- quién la conoce: texto aparte, para que se recorte la receta y nunca el nombre del personaje
    row.knower = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.knower:SetPoint("RIGHT", row, "RIGHT", -76, 0)
    row.knower:SetJustifyH("RIGHT")
    row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.value:SetPoint("RIGHT", -2, 0)
    row.value:SetJustifyH("RIGHT")
    -- el signo va aparte para poder pintarlo más grande
    row.sign = row:CreateFontString(nil, "OVERLAY")
    row.sign:SetFont(STANDARD_TEXT_FONT, 17, "OUTLINE")
    row.sign:SetPoint("RIGHT", row.value, "LEFT", -1, 0)
    row:SetScript("OnEnter", recipeTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self, button)
        local item = self.item
        if not item then return end
        if item.header then
            UI.ToggleSection(item.key)
        elseif button == "LeftButton" and IsModifiedClick("CHATLINK") then
            linkRecipe(item.id)
        elseif button == "RightButton" then
            Data.SetFavorite(item.id, not Data.IsFavorite(item.id))
            UI.RenderRecipes(true)
            UI.RenderDetail()
        else
            UI.SelectRecipe(item.id)
        end
    end)
    return row
end

local function updateRecipeRow(row, item)
    row.item = item
    row.knower:SetText("")
    row.text:SetPoint("RIGHT", row, "RIGHT", -86, 0)
    local isHeader = item.header ~= nil
    row.headerBg:SetShown(isHeader)
    row.headerGlow:SetShown(isHeader)
    row.headerText:SetShown(isHeader)
    row.headerIcon:SetShown(isHeader)
    row.highlight:SetShown(not isHeader)
    if isHeader then
        -- la separación queda por encima: la caja se coloca pegada abajo, con su margen
        local y = (HEADER_PAD - (item.height - HEADER_H - HEADER_PAD)) / 2
        row.headerBg:ClearAllPoints()
        row.headerBg:SetPoint("LEFT", row, "LEFT", 0, y)
        row.headerBg:SetPoint("RIGHT", row, "RIGHT", 0, y)
        row.headerBg:SetHeight(HEADER_H)
        row.headerText:SetText(item.header)
        row.headerIcon:SetAtlas(item.collapsed and "common-button-list-plus" or "common-button-list-minus", true)
        row.selected:Hide()
        row.text:SetText("")
        row.value:SetText("")
        row.sign:SetText("")
        return
    end
    row.text:SetFontObject("GameFontHighlight")
    local name = item.rec.name
    if item.mine then
        row.text:SetText("   " .. name)
    elseif #item.knowers > 0 then
        row.text:SetText("   |cffa0a0a0" .. name .. "|r")
        row.knower:SetText("|cff6fa8dc(" .. item.knowers[1].name .. ")|r")
        row.text:SetPoint("RIGHT", row.knower, "LEFT", -4, 0)
    else
        row.text:SetText("   |cff707070" .. name .. "|r")
    end
    local eval = Pricing.Evaluate(item.id)
    local best = eval and eval.profit
    if eval and eval.deProfit and (not best or eval.deProfit > best) then best = eval.deProfit end
    if best then
        local negative = best < 0
        row.sign:SetText(negative and "-" or "+")
        row.sign:SetTextColor(negative and 1 or 0.25, negative and 0.1 or 1, negative and 0.1 or 0.25)
        row.value:SetText(Pricing.ShortAbs(best))
    else
        row.sign:SetText("")
        row.value:SetText("")
    end
    row.selected:SetShown(item.id == state.recipeID)
end

-------------------------------------------------------------------------------
-- Fondo del detalle: el mismo de la ventana original para cada profesión (con su emblema).
-------------------------------------------------------------------------------
local BACKGROUND_NAMES = {
    [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [197] = "Tailoring",
    [202] = "Engineering", [333] = "Enchanting", [755] = "Jewelcrafting", [186] = "Mining",
    [182] = "Herbalism", [393] = "Skinning", [185] = "Cooking", [129] = "FirstAid", [356] = "Fishing",
}

local function backgroundInfo(profID)
    if not profID or not (C_Texture and C_Texture.GetAtlasInfo) then return end
    -- primero el que se vio en la ventana estándar; si no, el nombre habitual del juego
    local seen = Data.db.options.backgrounds and Data.db.options.backgrounds[profID]
    local usual = BACKGROUND_NAMES[profID] and ("Profession-background-card-" .. BACKGROUND_NAMES[profID])
    for _, atlas in ipairs({seen or usual, usual}) do
        local info = atlas and C_Texture.GetAtlasInfo(atlas)
        if info then return info, atlas end
    end
end

local function updateArt()
    local f = UI.frame
    local art = f and f.art
    if not art then return end
    local rec = state.recipeID and Data.db.recipes[state.recipeID]
    local fallback = state.view == "professions" and state.profID or nil
    local info, atlas = backgroundInfo(rec and rec.prof or fallback)
    local width, height = art:GetSize()
    if not info or width <= 0 or height <= 0 then art:Hide(); return end
    art:Show()
    local file = info.file or info.filename
    if not file then art:SetAtlas(atlas); return end
    -- sin deformar: se llena el panel y se recorta lo que sobre por arriba y por la izquierda
    local scale = math.max(width / info.width, height / info.height)
    local visibleW = width / scale / info.width
    local visibleH = height / scale / info.height
    local right, bottom = info.rightTexCoord, info.bottomTexCoord
    art:SetTexture(file)
    art:SetTexCoord(right - (right - info.leftTexCoord) * visibleW, right,
        bottom - (bottom - info.topTexCoord) * visibleH, bottom)
end

-------------------------------------------------------------------------------
-- Columna derecha: detalle de la receta.
-------------------------------------------------------------------------------
local function createReagentRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(330, 30)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT")
    row.border = row:CreateTexture(nil, "OVERLAY")
    row.border:SetTexture("Interface\\Common\\WhiteIconFrame")
    row.border:SetAllPoints(row.icon)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetPoint("RIGHT", row, "RIGHT", -90, 0)
    row.text:SetJustifyH("LEFT")
    row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.price:SetPoint("RIGHT")
    row:SetScript("OnEnter", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        if self.itemID and IsModifiedClick("CHATLINK") then linkItem(self.itemID) end
    end)
    return row
end

local function buildDetail(parent)
    local d = CreateFrame("Frame", nil, parent)
    d:SetAllPoints()

    d.empty = d:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    d.empty:SetPoint("CENTER")
    d.empty:SetWidth(300)
    d.empty:SetText(L.SELECT_RECIPE)

    d.content = CreateFrame("Frame", nil, d)
    d.content:SetAllPoints()

    local c = d.content
    c.iconButton = CreateFrame("Button", nil, c)
    c.iconButton:SetSize(44, 44)
    c.iconButton:SetPoint("TOPLEFT", 14, -14)
    c.icon = c.iconButton:CreateTexture(nil, "ARTWORK")
    c.icon:SetAllPoints()
    c.iconBorder = c.iconButton:CreateTexture(nil, "OVERLAY")
    c.iconBorder:SetTexture("Interface\\Common\\WhiteIconFrame")
    c.iconBorder:SetAllPoints()
    c.count = c.iconButton:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    c.count:SetPoint("BOTTOMRIGHT", -2, 2)
    c.iconButton:SetScript("OnEnter", function(self)
        local rec = state.recipeID and Data.db.recipes[state.recipeID]
        if not rec then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        setRecipeTooltip(state.recipeID, rec)
        GameTooltip:Show()
    end)
    c.iconButton:SetScript("OnLeave", GameTooltip_Hide)
    c.iconButton:SetScript("OnClick", function(self)
        if not IsModifiedClick("CHATLINK") then return end
        if self.itemID then linkItem(self.itemID) else linkRecipe(state.recipeID) end
    end)

    c.name = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    c.name:SetPoint("TOPLEFT", c.iconButton, "TOPRIGHT", 10, -2)
    c.name:SetPoint("RIGHT", c, "RIGHT", -40, 0)
    c.name:SetJustifyH("LEFT")
    -- el nombre responde igual que el icono
    local nameButton = CreateFrame("Button", nil, c)
    nameButton:SetAllPoints(c.name)
    nameButton:SetScript("OnClick", function() c.iconButton:Click() end)
    nameButton:SetScript("OnEnter", function() c.iconButton:GetScript("OnEnter")(c.iconButton) end)
    nameButton:SetScript("OnLeave", GameTooltip_Hide)
    c.status = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    c.status:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -4)
    c.status:SetPoint("RIGHT", c, "RIGHT", -14, 0)
    c.status:SetJustifyH("LEFT")

    c.requires = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    c.requires:SetPoint("TOPLEFT", c.status, "BOTTOMLEFT", 0, -3)
    c.requires:SetPoint("RIGHT", c, "RIGHT", -14, 0)
    c.requires:SetJustifyH("LEFT")

    c.reagentsLabel = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    c.reagentsLabel:SetPoint("TOPLEFT", c.iconButton, "BOTTOMLEFT", 0, -16)
    c.reagentsLabel:SetText(L.REAGENTS)
    c.reagentsLabel:SetFontObject("GameFontNormalSmall")

    c.star = CreateFrame("Button", nil, c)
    c.star:SetSize(22, 22)
    c.star:SetPoint("TOPRIGHT", -12, -12)
    c.star.tex = c.star:CreateTexture(nil, "ARTWORK")
    c.star.tex:SetAllPoints()
    c.star:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    c.star:SetScript("OnClick", function()
        if not state.recipeID then return end
        Data.SetFavorite(state.recipeID, not Data.IsFavorite(state.recipeID))
        UI.RenderRecipes(true)
        UI.RenderDetail()
    end)
    c.star:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(Data.IsFavorite(state.recipeID) and L.FAVORITE_REMOVE or L.FAVORITE_ADD, 1, 1, 1)
        GameTooltip:Show()
    end)
    c.star:SetScript("OnLeave", GameTooltip_Hide)
    c.reagents = {}

    c.money = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    c.money:SetJustifyH("LEFT")
    c.money:SetSpacing(3)
    c.knownBy = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    c.knownBy:SetJustifyH("LEFT")
    c.knownBy:SetPoint("RIGHT", c, "RIGHT", -14, 0)

    -- Barra inferior igual que la ventana estándar: Crear todo [N]  < cantidad >  Crear
    c.craftAll = Button(c, string.format(L.CREATE_ALL, 0), 120)
    c.craftAll:SetPoint("BOTTOMLEFT", 10, 10)
    c.craft = Button(c, L.CREATE, 100)
    c.craft:SetPoint("BOTTOMRIGHT", -16, 10)

    local function setQty(value)
        local max = c.craftAll.max or 0
        value = math.max(max > 0 and 1 or 0, math.min(max, value))
        state.qty = value
        c.qty:SetText(tostring(value))
        c.minus:SetEnabled(value > 1)
        c.plus:SetEnabled(value < max)
        c.craft:SetEnabled(c.canCraft and value >= 1 or false)
    end
    c.setQty = setQty
    c.qty = CreateFrame("EditBox", nil, c, "InputBoxTemplate")
    c.qty:SetSize(34, 20)
    c.qty:SetPoint("BOTTOM", c, "BOTTOM", 0, 12)
    c.qty:SetNumeric(true)
    c.qty:SetAutoFocus(false)
    c.qty:SetJustifyH("CENTER")
    c.qty:SetMaxLetters(3)
    c.qty:SetScript("OnEnterPressed", EditBox_ClearFocus)
    c.qty:SetScript("OnEditFocusLost", function(self) setQty(self:GetNumber()) end)
    c.qty:HookScript("OnTextChanged", function(self, userInput)
        if userInput then
            local value = self:GetNumber()
            state.qty = value
            c.craft:SetEnabled(c.canCraft and value >= 1 and value <= (c.craftAll.max or 0) or false)
        end
    end)
    c.minus = CreateFrame("Button", nil, c)
    c.minus:SetSize(24, 24)
    c.minus:SetPoint("RIGHT", c.qty, "LEFT", -6, 0)
    c.minus:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
    c.minus:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down")
    c.minus:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Disabled")
    c.minus:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    c.minus:SetScript("OnClick", function() setQty(state.qty - 1) end)
    c.plus = CreateFrame("Button", nil, c)
    c.plus:SetSize(24, 24)
    c.plus:SetPoint("LEFT", c.qty, "RIGHT", 6, 0)
    c.plus:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    c.plus:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
    c.plus:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Disabled")
    c.plus:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    c.plus:SetScript("OnClick", function() setQty(state.qty + 1) end)

    c.reason = c:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
    c.reason:SetPoint("BOTTOMLEFT", c.craftAll, "TOPLEFT", 2, 6)
    c.reason:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    c.reason:SetJustifyH("LEFT")

    c.craft:SetScript("OnClick", function()
        ns.Core.Craft(state.recipeID, math.max(1, state.qty))
    end)
    c.craftAll:SetScript("OnClick", function(self)
        ns.Core.Craft(state.recipeID, self.max or 1)
    end)
    return d
end

local function moneyLine(label, value, suffix)
    return label .. " " .. value .. (suffix or "")
end

function UI.RenderDetail()
    local f = UI.frame
    if not f then return end
    local d = f.detail
    local c = d.content
    local recipeID = state.recipeID
    local rec = recipeID and Data.db.recipes[recipeID]
    updateArt()
    if not rec then
        d.empty:Show()
        c:Hide()
        return
    end
    d.empty:Hide()
    c:Show()

    local out = rec.out
    c.iconButton.itemID = out
    local icon = out and C_Item.GetItemIconByID(out) or rec.icon
    c.icon:SetTexture(icon or 134400)
    local quality = out and select(3, C_Item.GetItemInfo(out))
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if color then c.iconBorder:SetVertexColor(color.r, color.g, color.b) else c.iconBorder:SetVertexColor(1, 1, 1) end
    c.count:SetText(rec.out and rec.qmin and rec.qmin > 1 and rec.qmin or "")
    c.name:SetText((color and color.hex or "|cffffffff") .. rec.name .. "|r")

    -- Estado: profesión, receta, materiales.
    local hasProf = Data.PlayerHasProfession(rec.prof)
    local knows = hasProf and Data.PlayerKnows(recipeID)
    local max = UI.MaxCraftable(rec)
    local knowers = Data.Knowers(recipeID)
    local reason
    if not hasProf then reason = L.REASON_NO_PROF
    elseif not knows then reason = L.REASON_NO_RECIPE
    elseif max < 1 then reason = L.REASON_NO_MATS end
    if reason and not knows and knowers[1] then
        reason = reason .. " " .. string.format(L.REASON_OTHER, classColored(knowers[1].name, knowers[1].class))
    end
    c.reason:SetText(reason or "")
    c.status:SetText(Data.ProfessionName(rec.prof) .. (rec.cat and (" · " .. rec.cat) or ""))
    if rec.tools and #rec.tools > 0 then
        c.requires:SetText("|cffff4040" .. L.REQUIRES .. "|r |cffffffff" .. table.concat(rec.tools, ", ") .. "|r")
    else
        c.requires:SetText("")
    end

    -- Reactivos
    local anchor = c.reagentsLabel
    for i, reagent in ipairs(rec.reagents or {}) do
        local row = c.reagents[i] or createReagentRow(c)
        c.reagents[i] = row
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", i == 1 and 0 or 0, i == 1 and -6 or -2)
        row:SetPoint("RIGHT", c, "RIGHT", -14, 0)
        local itemID, need = reagent[1], reagent[2]
        row.itemID = itemID
        row.icon:SetTexture(C_Item.GetItemIconByID(itemID))
        local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
        if not name then
            if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
            name = "#" .. itemID
        end
        local have = itemCount(itemID)
        -- como la original: gris mientras faltan materiales, blanco cuando los tienes
        local tint = have >= need and "|cffffffff" or "|cff9d9d9d"
        row.text:SetText(tint .. have .. "/" .. need .. " " .. (name or "") .. "|r")
        local price = Pricing.ReagentPrice(itemID)
        row.price:SetText(price and Pricing.Short(price * need) or ("|cff808080" .. L.NO_PRICE .. "|r"))
        row:Show()
        anchor = row
    end
    for i = #(rec.reagents or {}) + 1, #c.reagents do c.reagents[i]:Hide() end

    -- Dinero
    local eval = Pricing.Evaluate(recipeID) or {}
    local lines = {}
    lines[#lines + 1] = moneyLine(L.TO_CRAFT, Pricing.Money(eval.cost), eval.missing and (" |cffff8040" .. L.PARTIAL_PRICE .. "|r") or "")
    if eval.out then
        local source = eval.saleSource == "ah" and L.SELL_AH or eval.saleSource == "vendor" and L.SELL_VENDOR
        lines[#lines + 1] = moneyLine(L.PROFIT, Pricing.Money(eval.profit), source and (" |cff808080(" .. source .. ")|r") or "")
        if eval.disenchantable then
            lines[#lines + 1] = moneyLine(L.PROFIT_DE, Pricing.Money(eval.deProfit),
                eval.deValue and (" |cff808080(" .. Pricing.Short(eval.deValue) .. "|cff808080)|r") or "")
        else
            lines[#lines + 1] = moneyLine(L.PROFIT_DE, "|cff808080" .. L.NOT_DISENCHANTABLE .. "|r")
        end
    end
    c.money:SetText(table.concat(lines, "\n"))
    c.money:ClearAllPoints()
    c.money:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -12)

    -- Quién la conoce
    local names = {}
    for _, k in ipairs(knowers) do
        names[#names + 1] = classColored(k.name, k.class) .. (k.current and (" |cff808080(" .. L.YOU .. ")|r") or "")
    end
    c.knownBy:SetText(L.KNOWN_BY .. " " .. (#names > 0 and table.concat(names, ", ") or ("|cff808080" .. L.NOBODY .. "|r")))
    c.knownBy:ClearAllPoints()
    c.knownBy:SetPoint("TOPLEFT", c.money, "BOTTOMLEFT", 0, -12)
    c.knownBy:SetPoint("RIGHT", c, "RIGHT", -14, 0)

    -- Botones: solo se puede crear con profesión + receta + materiales.
    local canCraft = (hasProf and knows and max > 0) and true or false
    c.canCraft = canCraft
    c.craftAll.max = canCraft and max or 0
    c.craftAll:SetText(string.format(L.CREATE_ALL, canCraft and max or 0))
    c.craftAll:SetEnabled(canCraft)
    if state.qty > c.craftAll.max or (state.qty < 1 and c.craftAll.max > 0) then state.qty = c.craftAll.max > 0 and 1 or 0 end
    c.setQty(state.qty)

    -- Estrella de favorito
    local fav = Data.IsFavorite(recipeID)
    local atlas = fav and "auctionhouse-icon-favorite" or "auctionhouse-icon-favorite-off"
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        c.star.tex:SetAtlas(atlas)
        c.star.tex:SetVertexColor(1, 1, 1)
    else
        c.star.tex:SetTexture("Interface\\Common\\ReputationStar")
        c.star.tex:SetTexCoord(0, 0.5, 0, 0.5)
        c.star.tex:SetDesaturated(not fav)
        c.star.tex:SetVertexColor(1, fav and 0.82 or 1, fav and 0 or 1)
    end
end

-------------------------------------------------------------------------------
-- Ventana principal
-------------------------------------------------------------------------------
local function setPortrait(frame, texture)
    if frame.SetPortraitToAsset then
        local ok = pcall(frame.SetPortraitToAsset, frame, texture)
        if ok then return end
    end
    local portrait = frame.PortraitContainer and frame.PortraitContainer.portrait or frame.portrait
    if portrait then portrait:SetTexture(texture) end
end

local function setTitle(frame, text)
    if frame.SetTitle then frame:SetTitle(text)
    elseif frame.TitleText then frame.TitleText:SetText(text) end
end

local FILTERS = {"all", "mine", "unlearned"}
local FILTER_TEXT = {all = L.FILTER_ALL, mine = L.FILTER_MINE, unlearned = L.FILTER_UNLEARNED}
local SORTS = {"native", "profit", "level"}
local SORT_TEXT = {native = L.SORT_NATIVE, profit = L.SORT_PROFIT, level = L.SORT_LEVEL}

-------------------------------------------------------------------------------
-- Pestaña Rentabilidad: todas las recetas en una sola lista, ordenadas por beneficio.
-------------------------------------------------------------------------------
local MONEY_ROW = 22
local MONEY_REBUILD = 2 -- segundos mínimos entre recálculos por eventos del juego
local MONEY_TEXT = {sale = L.MONEY_SALE, de = L.MONEY_DE}
local moneyCache, moneyBuiltAt, moneyPending = nil, 0, false

local function buildMoneyCache()
    local entries = {}
    for _, prof in ipairs(Data.PROFESSIONS) do
        for _, r in ipairs(Data.RecipesFor(prof.id, state.moneyFilter, "")) do
            local eval = Pricing.Evaluate(r.id)
            r.sale = eval and eval.profit
            r.de = eval and eval.disenchantable and eval.deProfit or nil
            r.partial = eval and eval.missing or false
            r.profIcon = Data.ProfessionIcon(prof.id)
            entries[#entries + 1] = r
        end
    end
    moneyCache, moneyBuiltAt = entries, GetTime()
end

function UI.RenderMoney(keepOffset)
    local f = UI.frame
    if not f or not moneyCache then return end
    local mode = state.moneyMode
    local query = state.moneyQuery:lower()
    local items = {}
    for _, r in ipairs(moneyCache) do
        -- sin cifra en este modo (no se puede vender o desencantar, o no hay precio): no se lista
        if r[mode] and (query == "" or r.rec.name:lower():find(query, 1, true)) then items[#items + 1] = r end
    end
    -- Primero las cifras completas; después las que tienen componentes sin precio
    -- (su beneficio sale inflado).
    local function group(r) return r.partial and 2 or 1 end
    table.sort(items, function(a, b)
        local ga, gb = group(a), group(b)
        if ga ~= gb then return ga < gb end
        if a[mode] ~= b[mode] then return a[mode] > b[mode] end
        if a.rec.name ~= b.rec.name then return a.rec.name < b.rec.name end
        return a.id < b.id
    end)
    f.moneyEmpty:SetText(#items == 0 and (next(Data.db.recipes) and L.NO_MONEY or L.NO_DATA) or "")
    f.moneyList:SetItems(items, keepOffset)
end

-- Recalcula precios sin repetirlo en cada evento: al cargar objetos llegan a cientos.
function UI.RefreshMoney()
    local wait = moneyBuiltAt + MONEY_REBUILD - GetTime()
    if not moneyCache or wait <= 0 then
        buildMoneyCache()
    elseif not moneyPending then
        moneyPending = true
        C_Timer.After(wait, function()
            moneyPending = false
            if state.view == "money" and UI.frame:IsShown() then
                buildMoneyCache()
                UI.RenderMoney(true)
            end
        end)
    end
    UI.RenderMoney(true)
end

local function createMoneyRow(list)
    local row = CreateFrame("Button", nil, list)
    row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.highlight:SetAllPoints()
    row.highlight:SetColorTexture(1, 1, 1, 0.07)
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selected:SetColorTexture(1, 0.82, 0, 0.16)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 4, 0)
    row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.value:SetPoint("RIGHT", -4, 0)
    row.value:SetJustifyH("RIGHT")
    row.sign = row:CreateFontString(nil, "OVERLAY")
    row.sign:SetFont(STANDARD_TEXT_FONT, 17, "OUTLINE")
    row.sign:SetPoint("RIGHT", row.value, "LEFT", -1, 0)
    row.knower = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.knower:SetPoint("RIGHT", row, "RIGHT", -100, 0)
    row.knower:SetJustifyH("RIGHT")
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetPoint("RIGHT", row.knower, "LEFT", -6, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
        recipeTooltip(self)
        if self.item and self.item.partial then
            GameTooltip:AddLine(L.MONEY_PARTIAL, 1, 0.5, 0.25, true)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        local item = self.item
        if not item then return end
        if IsModifiedClick("CHATLINK") then linkRecipe(item.id) else UI.SelectRecipe(item.id) end
    end)
    return row
end

local function updateMoneyRow(row, item)
    row.item = item
    row.icon:SetTexture(item.profIcon)
    local name = item.rec.name
    if not item.mine then name = (#item.knowers > 0 and "|cffa0a0a0" or "|cff707070") .. name .. "|r" end
    row.text:SetText(name)
    local knower = item.knowers[1]
    row.knower:SetText(knower and ("|cff6fa8dc(" .. knower.name .. ")|r") or ("|cff707070" .. L.NOT_LEARNED_SHORT .. "|r"))
    local value = item[state.moneyMode]
    local negative = value < 0
    row.sign:SetText(negative and "-" or "+")
    row.sign:SetTextColor(negative and 1 or 0.25, negative and 0.1 or 1, negative and 0.1 or 0.25)
    row.value:SetText(Pricing.ShortAbs(value) .. (item.partial and " |cffff8040?|r" or ""))
    row.selected:SetShown(item.id == state.recipeID)
end

local function buildMoneyView(f, bottomRightOf)
    local view = {}
    local ok, search = pcall(CreateFrame, "EditBox", nil, f, "SearchBoxTemplate")
    if not ok then search = CreateFrame("EditBox", nil, f, "InputBoxTemplate") end
    search:SetSize(300, 20)
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 70, -32)
    search:SetAutoFocus(false)
    search:HookScript("OnTextChanged", function(self)
        state.moneyQuery = self:GetText() or ""
        UI.RenderMoney()
    end)

    local filter = Button(f, FILTER_TEXT[state.moneyFilter], 220)
    filter:SetPoint("LEFT", search, "RIGHT", 12, 0)
    filter:SetScript("OnClick", function(self)
        local idx = tIndexOf(FILTERS, state.moneyFilter) or 1
        state.moneyFilter = FILTERS[idx % #FILTERS + 1]
        Data.db.options.moneyFilter = state.moneyFilter
        self:SetText(FILTER_TEXT[state.moneyFilter])
        buildMoneyCache()
        UI.RenderMoney()
    end)

    local mode = Button(f, MONEY_TEXT[state.moneyMode], 190)
    mode:SetPoint("LEFT", filter, "RIGHT", 12, 0)
    mode:SetScript("OnClick", function(self)
        state.moneyMode = state.moneyMode == "sale" and "de" or "sale"
        Data.db.options.moneyMode = state.moneyMode
        self:SetText(MONEY_TEXT[state.moneyMode])
        UI.RenderMoney()
    end)

    local inset = Inset(f)
    inset:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -60)
    inset:SetPoint("BOTTOMRIGHT", bottomRightOf, "BOTTOMRIGHT")
    f.moneyList = CreateList(inset, MONEY_ROW, createMoneyRow, updateMoneyRow)
    f.moneyList:SetAllPoints()
    f.moneyEmpty = inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.moneyEmpty:SetPoint("CENTER")
    f.moneyEmpty:SetWidth(300)

    view.search = search
    view.widgets = {search, filter, mode, inset}
    for _, widget in ipairs(view.widgets) do widget:Hide() end
    return view
end

-- Pestañas bajo la ventana.
local function createTabs(f)
    local views = {{"professions", L.TAB_PROFESSIONS}, {"money", L.TAB_MONEY}}
    f.Tabs = {}
    for i, info in ipairs(views) do
        local ok, tab = pcall(CreateFrame, "Button", "AltCraftCenterFrameTab" .. i, f, "PanelTabButtonTemplate")
        if not ok then tab = Button(f, info[2], 120) end
        tab:SetID(i)
        tab:SetText(info[2])
        if i == 1 then tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 2)
        else tab:SetPoint("LEFT", f.Tabs[i - 1], "RIGHT", 3, 0) end
        tab:SetScript("OnClick", function() UI.SetView(info[1]) end)
        tab.view = info[1]
        f.Tabs[i] = tab
        if not ok then f.plainTabs = true
        elseif PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 0) end
    end
    if not f.plainTabs and PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(f, #views) end
end

local function applyView()
    local f = UI.frame
    local money = state.view == "money"
    for _, widget in ipairs(f.profWidgets) do widget:SetShown(not money) end
    for _, widget in ipairs(f.moneyView.widgets) do widget:SetShown(money) end
    if money then f.wt:Hide() end
    setTitle(f, L.TITLE .. " · " .. (money and L.MONEY_SUBTITLE or L.SUBTITLE))
    if f.plainTabs then
        for _, tab in ipairs(f.Tabs) do tab:SetEnabled(tab.view ~= state.view) end
    elseif PanelTemplates_SetTab then
        PanelTemplates_SetTab(f, money and 2 or 1)
    end
end

-- Cada pestaña conserva su propia receta seleccionada.
function UI.SetView(view)
    if state.view ~= view then
        state.selected[state.view] = state.recipeID
        state.view = view
        state.recipeID = state.selected[view]
        state.qty = 1
        Data.db.options.view = view
    end
    applyView()
    UI.Refresh(true)
end

function UI.Create()
    if UI.frame then return UI.frame end
    local f = CreateFrame("Frame", "AltCraftCenterFrame", UIParent, "ButtonFrameTemplate")
    UI.frame = f
    local size = Data.db.options.size
    f:SetSize(math.max(MIN_WIDTH, size and size[1] or WIDTH), math.max(MIN_HEIGHT, size and size[2] or HEIGHT))
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    local function saveGeometry()
        f:StopMovingOrSizing()
        local point, _, relPoint, x, y = f:GetPoint()
        Data.db.options.point = {point, relPoint, x, y}
        Data.db.options.size = {math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5)}
    end
    f:SetScript("OnDragStop", saveGeometry)
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT)
    elseif f.SetMinResize then f:SetMinResize(MIN_WIDTH, MIN_HEIGHT) end
    if ButtonFrameTemplate_HideButtonBar then ButtonFrameTemplate_HideButtonBar(f) end
    if f.Inset then f.Inset:Hide() end
    setTitle(f, L.TITLE .. " · " .. L.SUBTITLE)
    setPortrait(f, "Interface\\Icons\\Trade_BlackSmithing")
    tinsert(UISpecialFrames, "AltCraftCenterFrame")
    f:Hide()

    local saved = Data.db.options.point
    if saved then
        f:ClearAllPoints()
        f:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
    end

    -- Barra superior: buscar, filtro y estado de precios.
    local ok, search = pcall(CreateFrame, "EditBox", nil, f, "SearchBoxTemplate")
    if not ok then search = CreateFrame("EditBox", nil, f, "InputBoxTemplate") end
    search:SetSize(MID_W - 10, 20)
    search:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT_W + 22, -32)
    search:SetAutoFocus(false)
    search:HookScript("OnTextChanged", function(self)
        state.query = self:GetText() or ""
        UI.RenderRecipes()
    end)
    f.search = search

    local filter = Button(f, FILTER_TEXT[state.filter], 220)
    filter:SetPoint("LEFT", search, "RIGHT", 12, 0)
    filter:SetScript("OnClick", function(self)
        local idx = tIndexOf(FILTERS, state.filter) or 1
        state.filter = FILTERS[idx % #FILTERS + 1]
        Data.db.options.filter = state.filter
        self:SetText(FILTER_TEXT[state.filter])
        UI.RenderRecipes()
    end)
    f.filter = filter

    local sort = Button(f, "", 170)
    sort:SetPoint("LEFT", filter, "RIGHT", 12, 0)
    local function currentSort() return Data.db.options.sort or "native" end
    local function setSort(value)
        Data.db.options.sort = value
        sort:SetText(SORT_TEXT[value])
        UI.RenderRecipes()
    end
    sort:SetText(SORT_TEXT[currentSort()] or SORT_TEXT.native)
    sort:SetScript("OnClick", function(self)
        if MenuUtil and MenuUtil.CreateContextMenu then
            MenuUtil.CreateContextMenu(self, function(_, menu)
                menu:CreateTitle(L.SORT_BY)
                for _, value in ipairs(SORTS) do
                    menu:CreateRadio(SORT_TEXT[value], function() return currentSort() == value end,
                        function() setSort(value) end)
                end
            end)
        else
            local index = tIndexOf(SORTS, currentSort()) or 1
            setSort(SORTS[index % #SORTS + 1])
        end
    end)

    local profTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    profTitle:SetPoint("TOPLEFT", f, "TOPLEFT", 64, -36)
    profTitle:SetText(L.PROFESSIONS)

    -- Columnas
    local left = Inset(f)
    left:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -60)
    left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 8, 8)
    left:SetWidth(LEFT_W)
    local mid = Inset(f)
    mid:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
    mid:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT", 6, 0)
    mid:SetWidth(MID_W)
    local right = Inset(f)
    right:SetPoint("TOPLEFT", mid, "TOPRIGHT", 6, 0)
    right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 8)

    f.profList = CreateList(left, PROF_ROW, createProfRow, updateProfRow)
    f.profList:SetAllPoints()
    f.recipeList = CreateList(mid, RECIPE_ROW, createRecipeRow, updateRecipeRow)
    f.recipeList:SetAllPoints()
    f.recipeEmpty = mid:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.recipeEmpty:SetPoint("CENTER")
    f.recipeEmpty:SetWidth(MID_W - 30)
    f.art = right:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.art:SetPoint("TOPLEFT", 1, -1)
    f.art:SetPoint("BOTTOMRIGHT", -1, 1)
    right:SetScript("OnSizeChanged", updateArt)
    f.detail = buildDetail(right)

    -- Al cambiar el ancho, el espacio se reparte entre las columnas de recetas y detalle.
    -- Las listas se repintan solas (OnSizeChanged) y muestran más o menos filas según el alto.
    local function layout()
        local width = f:GetWidth()
        local avail = width - LEFT_W - GAPS_W
        local midW = math.floor(avail * MID_W / (WIDTH - LEFT_W - GAPS_W) + 0.5)
        midW = math.max(MID_MIN, math.min(midW, avail - RIGHT_MIN))
        mid:SetWidth(midW)
        f.recipeEmpty:SetWidth(midW - 30)
        -- el buscador cede sitio para que quepan los dos botones
        search:SetWidth(math.min(midW - 10, width - LEFT_W - 22 - 12 - 220 - 12 - 170 - 12))
        if f.moneyView then f.moneyView.search:SetWidth(width - 70 - 12 - 220 - 12 - 190 - 12) end
    end
    f:HookScript("OnSizeChanged", layout)
    layout()

    -- Tirador de la esquina inferior derecha.
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(18, 18)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameLevel(f:GetFrameLevel() + 600)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then f:StartSizing("BOTTOMRIGHT") end
    end)
    grip:SetScript("OnMouseUp", saveGeometry)
    grip:SetScript("OnHide", function() f:StopMovingOrSizing() end)

    -- Botón "?" de What's Training? abajo a la derecha, como en la ventana de profesiones.
    local wt = CreateFrame("Button", "AltCraftCenterWhatsTrainingButton", f)
    wt:SetSize(40, 40)
    wt:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -10, -2)
    wt.icon = wt:CreateTexture(nil, "ARTWORK")
    wt.icon:SetAllPoints()
    wt.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    wt:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    wt:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    wt:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.WT_BUTTON, 1, 1, 1)
        GameTooltip:AddLine(L.WT_TOOLTIP, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    wt:SetScript("OnLeave", GameTooltip_Hide)
    wt:SetScript("OnClick", function() ns.Core.OpenWhatsTraining(state.profID) end)
    f.wt = wt

    state.moneyFilter = Data.db.options.moneyFilter or "all"
    state.moneyMode = Data.db.options.moneyMode or "sale"
    state.view = Data.db.options.view or "professions"
    f.profWidgets = {search, filter, sort, profTitle, left, mid}
    f.moneyView = buildMoneyView(f, mid)
    createTabs(f)
    applyView()

    layout()
    f:HookScript("OnShow", function() UI.Refresh() end)
    state.filter = Data.db.options.filter or "all"
    filter:SetText(FILTER_TEXT[state.filter])
    return f
end

function UI.SelectProfession(profID)
    if state.profID ~= profID then
        state.profID = profID
        state.recipeID = nil
        Data.db.options.lastProf = profID
    end
    UI.Refresh()
end

function UI.SelectRecipe(recipeID)
    state.recipeID = recipeID
    state.qty = 1
    if state.view == "money" then UI.frame.moneyList:Render() else UI.frame.recipeList:Render() end
    UI.RenderDetail()
end

function UI.ToggleSection(key)
    local collapsed = Data.db.options.collapsed
    collapsed[key] = not collapsed[key] or nil
    UI.RenderRecipes(true)
end

-- Ordena las recetas de una sección según la opción elegida. Las secciones no se mueven.
local function sortSection(profID, list)
    local mode = Data.db.options.sort or "native"
    local values = {}
    for _, r in ipairs(list) do
        local value
        if mode == "profit" then
            -- la misma cifra que se ve en la lista: la mejor entre vender y desencantar
            local eval = Pricing.Evaluate(r.id)
            value = eval and eval.profit
            if eval and eval.deProfit and (not value or eval.deProfit > value) then value = eval.deProfit end
        elseif mode == "level" then
            value = ns.RecipeSkill and ns.RecipeSkill[r.id]
        end
        values[r.id] = value
    end
    table.sort(list, function(a, b)
        local va, vb = values[a.id], values[b.id]
        if va ~= vb then
            if va == nil then return false end
            if vb == nil then return true end
            return va > vb
        end
        local pa, pb = Data.RecipePosition(profID, a.id), Data.RecipePosition(profID, b.id)
        if pa ~= pb then return pa < pb end
        return a.rec.name < b.rec.name
    end)
end

function UI.RenderRecipes(keepOffset)
    local f = UI.frame
    if not f then return end
    local items = {}
    if state.profID then
        local recipes = Data.RecipesFor(state.profID, state.filter, state.query)
        local searching = state.query ~= ""
        local collapsed = Data.db.options.collapsed
        local favorites, groups, order = {}, {}, {}
        for _, r in ipairs(recipes) do
            if Data.IsFavorite(r.id) then
                favorites[#favorites + 1] = r
            else
                local cat = r.rec.cat or L.UNKNOWN_CATEGORY
                if not groups[cat] then groups[cat] = {}; order[#order + 1] = cat end
                table.insert(groups[cat], r)
            end
        end
        table.sort(order, function(a, b) return Data.CategoryLess(state.profID, a, b) end)
        local function addSection(name, list)
            sortSection(state.profID, list)
            local key = state.profID .. ":" .. name
            local isCollapsed = collapsed[key] and not searching
            items[#items + 1] = {header = name, key = key, collapsed = isCollapsed,
                height = HEADER_H + HEADER_PAD + (#items > 0 and HEADER_GAP or 0)}
            if not isCollapsed then
                for _, r in ipairs(list) do items[#items + 1] = r end
            end
        end
        if #favorites > 0 then addSection(L.FAVORITES, favorites) end
        for _, cat in ipairs(order) do addSection(cat, groups[cat]) end
    end
    f.recipeEmpty:SetText(#items == 0 and (next(Data.db.recipes) and L.NO_RECIPES or L.NO_DATA) or "")
    f.recipeList:SetItems(items, keepOffset)
end

function UI.Refresh(keepOffset)
    local f = UI.frame
    if not f or not f:IsShown() then return end
    Data.LocalizeNames()
    if state.view == "money" then
        UI.RefreshMoney()
        UI.RenderDetail()
        return
    end
    local summary = Data.ProfessionSummary()
    if not state.profID then
        local me = Data.Me()
        local last = Data.db.options.lastProf
        if last then state.profID = last end
        if not state.profID and me then
            for _, entry in ipairs(summary) do
                if me.professions[entry.id] then state.profID = entry.id; break end
            end
        end
        if not state.profID and summary[1] then state.profID = summary[1].id end
    end
    f.profList:SetItems(summary, true)
    UI.RenderRecipes(keepOffset)
    UI.RenderDetail()
    f.wt:SetShown(C_AddOns.IsAddOnLoaded("WhatsTraining") and true or false)
end

function UI.Toggle()
    local f = UI.Create()
    f:SetShown(not f:IsShown())
end

function UI.Show(profID, recipeID)
    local f = UI.Create()
    if profID or recipeID then UI.SetView("professions") end
    if profID then state.profID = profID end
    if recipeID then state.recipeID = recipeID end
    f:Show()
    UI.Refresh()
end
