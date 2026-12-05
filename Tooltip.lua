local _, ns = ...
local L, Data, UI = ns.L, ns.Data, ns.UI

-- Tooltip de un objeto receta (patrón, esquema, fórmula...): avisa si otro personaje ya la conoce.
local Tooltip = {}
ns.Tooltip = Tooltip

local RECIPE_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Recipe or 9

-- Subclase del objeto receta -> línea de habilidad de la profesión.
local PROFESSION_BY_SUBCLASS = {
    [1] = 165, [2] = 197, [3] = 202, [4] = 164, [5] = 185,
    [6] = 171, [7] = 129, [8] = 333, [9] = 356, [10] = 755,
}

-- string.lower no toca las mayúsculas acentuadas (UTF-8).
local ACCENTS = {["Á"] = "á", ["É"] = "é", ["Í"] = "í", ["Ó"] = "ó", ["Ú"] = "ú", ["Ñ"] = "ñ", ["Ü"] = "ü"}

local function secret(value) return issecretvalue and issecretvalue(value) end

local function normalize(text)
    if type(text) ~= "string" or secret(text) then return end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("^%s+", ""):gsub("%s+$", ""):lower()
    text = text:gsub("\195[\128-\191]", ACCENTS)
    if text ~= "" then return text end
end

local requested = {}
local function itemName(itemID)
    local name = C_Item.GetItemInfo(itemID)
    if name then return name end
    if C_Item.RequestLoadItemDataByID and not requested[itemID] then
        requested[itemID] = true
        C_Item.RequestLoadItemDataByID(itemID)
    end
end

-- Recetas que conoce algún otro personaje del reino: recipeID -> lista de personajes.
local function othersRecipes(profID)
    local me = Data.PlayerKey()
    local result = {}
    for key, c in pairs(Data.RealmChars()) do
        if key ~= me then
            for id, p in pairs(c.professions or {}) do
                if not profID or id == profID then
                    for recipeID in pairs(p.known or {}) do
                        local list = result[recipeID]
                        if not list then list = {}; result[recipeID] = list end
                        list[key] = c
                    end
                end
            end
        end
    end
    return result
end

-- Pide al cliente los nombres de los objetos fabricados para tenerlos al pasar el ratón.
function Tooltip.Preload()
    if not Data.db then return end
    for recipeID in pairs(othersRecipes()) do
        local rec = Data.db.recipes[recipeID]
        if rec and rec.out then itemName(rec.out) end
    end
end

-- Personajes (distintos del actual) que conocen la receta que enseña el objeto.
-- El juego no da el ID de la receta a partir del objeto, así que se compara por nombre:
-- "Patrón: botas de lana roja" -> nombre del objeto fabricado o de la receta.
function Tooltip.Knowers(itemID, lines)
    local name, _, _, _, _, _, _, _, _, _, _, classID, subclassID = C_Item.GetItemInfo(itemID)
    if not name then
        local _
        _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
    end
    if classID ~= RECIPE_CLASS then return end

    local recipes = othersRecipes(PROFESSION_BY_SUBCLASS[subclassID])
    if not next(recipes) then return end
    Data.LocalizeNames()

    -- 1) texto tras "Patrón: " del nombre del objeto
    local taught = normalize(name and (name:match("^.-:%s*(.+)$") or name:match("^.-：%s*(.+)$")))
    -- 2) líneas del propio tooltip (incluye el nombre del objeto fabricado)
    local onTooltip = {}
    for _, line in ipairs(lines or {}) do
        local text = normalize(line.leftText)
        if text then onTooltip[text] = true end
    end

    local exact, loose = {}, {}
    for recipeID, chars in pairs(recipes) do
        local rec = Data.db.recipes[recipeID]
        if rec then
            local output = rec.out and normalize(itemName(rec.out))
            if taught and (output == taught or normalize(rec.name) == taught) then
                for key, c in pairs(chars) do exact[key] = c end
            elseif output and onTooltip[output] then
                for key, c in pairs(chars) do loose[key] = c end
            end
        end
    end

    local found = next(exact) and exact or loose
    local list = {}
    for key, c in pairs(found) do list[#list + 1] = {name = Data.Label(key, c), class = c.class} end
    table.sort(list, function(a, b) return a.name < b.name end)
    if #list > 0 then return list end
end

-- Texto "Requiere %s (%d)" del cliente convertido en patrón.
local function formatPattern(format)
    if type(format) ~= "string" then return end
    local pattern = format:gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
    pattern = pattern:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    return "^" .. pattern:gsub("\1", ".+"):gsub("\2", "%%d+") .. "$"
end

-- Línea tras la que va el aviso: el requisito de profesión; si no, "Ya conocido".
local function anchorLine(tooltip)
    local name = tooltip.GetName and tooltip:GetName()
    if not name or not tooltip.NumLines then return end
    local requires = formatPattern(ITEM_MIN_SKILL)
    local known
    for i = 2, tooltip:NumLines() do
        local line = _G[name .. "TextLeft" .. i]
        local text = line and line:GetText()
        if type(text) == "string" and not secret(text) then
            local plain = text:match("^[^\n]*"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if requires and plain:find(requires) then return line, text end
            if plain == ITEM_SPELL_KNOWN then known = line end
        end
    end
    if known then return known, known:GetText() end
end

local function onItemTooltip(tooltip, data)
    if not Data.db or not data or not tooltip.AddLine then return end
    if tooltip.IsForbidden and tooltip:IsForbidden() then return end
    local itemID = data.id
    if not itemID or secret(itemID) then return end
    local list = Tooltip.Knowers(itemID, data.lines)
    if not list then return end
    local names = {}
    for i, c in ipairs(list) do names[i] = UI.ClassColored(c.name, c.class) end
    local label = "|cffe6b34d" .. L.TIP_KNOWN_BY .. "|r "
    local message = label .. table.concat(names, "|cffffffff, |r")
    -- Se añade dentro de la propia línea del requisito para que quede justo debajo.
    local line, text = anchorLine(tooltip)
    if line then
        if not text:find(label, 1, true) then
            line:SetText(text .. "\n" .. message)
            tooltip:Show()
        end
    else
        tooltip:AddLine(message, 1, 1, 1, true)
    end
end

function Tooltip.Init()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, onItemTooltip)
    end
end
