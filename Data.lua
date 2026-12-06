local addonName, ns = ...
local L = ns.L

local Data = {}
ns.Data = Data

-- Líneas de habilidad de profesión de la era clásica (las mismas que usa What's Training? en Forever).
-- El hechizo se usa para obtener nombre e icono localizados aunque el personaje no tenga la profesión.
Data.PROFESSIONS = {
    {id = 164, spell = 2018},  -- Herrería
    {id = 165, spell = 2108},  -- Peletería
    {id = 171, spell = 2259},  -- Alquimia
    {id = 197, spell = 3908},  -- Sastrería
    {id = 202, spell = 4036},  -- Ingeniería
    {id = 333, spell = 7411},  -- Encantamiento
    {id = 755, spell = 25229}, -- Joyería (solo si existe en el cliente)
    {id = 186, spell = 2575},  -- Minería
    {id = 182, spell = 9134},  -- Herboristería
    {id = 393, spell = 8613},  -- Desuello
    {id = 185, spell = 2550},  -- Cocina
    {id = 129, spell = 3273},  -- Primeros auxilios
    {id = 356, spell = 7620},  -- Pesca
}
Data.PROFESSION_BY_ID = {}
for index, prof in ipairs(Data.PROFESSIONS) do
    prof.order = index
    Data.PROFESSION_BY_ID[prof.id] = prof
end

local function secret(value) return issecretvalue and issecretvalue(value) end

function Data.Realm() return GetRealmName() end
-- En Forever, UnitName devuelve nombre y apellido por separado.
function Data.PlayerName()
    local first, last = UnitName("player")
    if not first or secret(first) then return end
    if last and not secret(last) and last ~= "" then return first .. " " .. last end
    return first
end

-- Clave única del personaje actual: GUID (o el nombre si el GUID no estuviera disponible).
function Data.PlayerKey()
    local guid = UnitGUID("player")
    if guid and not secret(guid) then return guid end
    local name = UnitName("player")
    if name and not secret(name) then return name end
end

-- Nombre para mostrar: nombre completo del personaje.
function Data.Label(key, c)
    c = c or Data.RealmChars()[key]
    return c and c.name or tostring(key)
end

function Data.Init()
    AltCraftCenterDB = AltCraftCenterDB or {}
    local db = AltCraftCenterDB
    db.realms = db.realms or {}
    -- v2: los personajes se identifican por GUID (dos personajes pueden llamarse igual).
    -- Las entradas antiguas, guardadas solo por nombre, se descartan: hay que abrir de nuevo sus profesiones.
    if (db.version or 0) < 2 then
        for _, chars in pairs(db.realms) do
            for key in pairs(chars) do
                if not tostring(key):find("^Player%-") then chars[key] = nil end
            end
        end
    end
    db.version = 2
    db.probe = nil -- datos temporales usados para copiar el estilo de las cabeceras
    db.recipes = db.recipes or {}     -- recipeID -> datos estáticos (compartido entre personajes)
    -- si cambia el idioma del juego, los nombres de sección guardados ya no valen
    local locale = GetLocale()
    if db.locale ~= locale then db.categories, db.locale = {}, locale end
    db.categories = db.categories or {} -- categoryID -> nombre
    db.catOrder = db.catOrder or {}     -- "profID:categoría" -> posición según el juego
    db.nativeOrder = db.nativeOrder or {} -- profID -> orden visto en la ventana estándar
    db.options = db.options or {}
    db.options.favorites = db.options.favorites or {}
    db.options.collapsed = db.options.collapsed or {}
    db.options.minimap = db.options.minimap or {}
    Data.db = db
end

function Data.RealmChars(realm)
    realm = realm or Data.Realm()
    Data.db.realms[realm] = Data.db.realms[realm] or {}
    return Data.db.realms[realm]
end

function Data.Me()
    local chars = Data.RealmChars()
    local key = Data.PlayerKey()
    if not key then return end
    local c = chars[key]
    if not c then
        c = {professions = {}}
        chars[key] = c
    end
    c.name = Data.PlayerName() or c.name
    c.professions = c.professions or {}
    c.class = select(2, UnitClass("player"))
    c.faction = UnitFactionGroup("player")
    c.level = UnitLevel("player")
    c.lastSeen = time()
    return c, key
end

function Data.ProfessionName(id)
    local prof = Data.PROFESSION_BY_ID[id]
    local info = C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID and C_SkillInfo.GetSkillLineInfoByID(id)
    if info and info.name and not secret(info.name) then return info.name end
    if prof then
        local name = C_Spell.GetSpellName and C_Spell.GetSpellName(prof.spell)
        if name then return name end
    end
    for _, c in pairs(Data.RealmChars()) do
        local p = c.professions and c.professions[id]
        if p and p.name then return p.name end
    end
    return tostring(id)
end

function Data.ProfessionIcon(id)
    local prof = Data.PROFESSION_BY_ID[id]
    if prof and C_Spell.GetSpellTexture then
        local icon = C_Spell.GetSpellTexture(prof.spell)
        if icon then return icon end
    end
    for _, c in pairs(Data.RealmChars()) do
        local p = c.professions and c.professions[id]
        if p and p.icon then return p.icon end
    end
    return 134400
end

-- Niveles de profesión del personaje actual (no hace falta abrir la profesión).
-- C_SkillInfo.GetSkillLineInfoByID existe en Forever: What's Training? lo usa así ({name, rank, maxRank}).
function Data.UpdateSkillLevels()
    local c = Data.Me()
    if not c or not (C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID) then return end
    local seen = {}
    for _, prof in ipairs(Data.PROFESSIONS) do
        local ok, info = pcall(C_SkillInfo.GetSkillLineInfoByID, prof.id)
        if ok and info and info.rank and not secret(info.rank) then
            local p = c.professions[prof.id] or {}
            p.name = info.name
            p.rank = info.rank
            p.maxRank = info.maxRank
            p.icon = Data.ProfessionIcon(prof.id)
            p.known = p.known or {}
            c.professions[prof.id] = p
            seen[prof.id] = true
        end
    end
    -- Profesiones abandonadas: solo se borran si la API ya devolvió datos (evita borrar
    -- recetas guardadas si al entrar al juego la información aún no estaba cargada).
    if next(seen) then
        for id in pairs(c.professions) do
            if Data.PROFESSION_BY_ID[id] and not seen[id] then c.professions[id] = nil end
        end
    end
end

local function categoryName(categoryID)
    if not categoryID then return nil end
    local cached = Data.db.categories[categoryID]
    if cached then return cached end
    local info = C_TradeSkillUI.GetCategoryInfo and C_TradeSkillUI.GetCategoryInfo(categoryID)
    if info and info.name and not secret(info.name) then
        Data.db.categories[categoryID] = info.name
        return info.name
    end
end

-- Posición de una categoría según uiOrder (incluidas las categorías padre).
local function categorySortKey(categoryID)
    local parts, depth = {}, 0
    while categoryID and categoryID ~= 0 and depth < 10 do
        local info = C_TradeSkillUI.GetCategoryInfo and C_TradeSkillUI.GetCategoryInfo(categoryID)
        if not info or not info.uiOrder then break end
        table.insert(parts, 1, string.format("%08d", info.uiOrder))
        categoryID = info.parentCategoryID
        depth = depth + 1
    end
    if #parts > 0 then return table.concat(parts, ".") end
end

-- Orden de las secciones: primero el visto en la ventana estándar; si no, el uiOrder; si no, el nombre.
function Data.CategoryLess(profID, a, b)
    local native = Data.db.nativeOrder[profID]
    local na, nb = native and native.cats[a], native and native.cats[b]
    if na ~= nb then
        if na == nil then return false end
        if nb == nil then return true end
        return na < nb
    end
    local ka = Data.db.catOrder[profID .. ":" .. a] or "~"
    local kb = Data.db.catOrder[profID .. ":" .. b] or "~"
    if ka ~= kb then return ka < kb end
    return a < b
end

function Data.RecipePosition(profID, recipeID)
    local native = Data.db.nativeOrder[profID]
    local rec = Data.db.recipes[recipeID]
    return native and native.recipes[recipeID] or (100000 + (rec and rec.pos or 100000))
end

-- Saca de la API el profesión (línea de habilidad base) a la que pertenece una receta.
local function recipeProfession(recipeID, fallback)
    if C_TradeSkillUI.GetTradeSkillLineForRecipe then
        local ok, tradeSkillID, _, parentID = pcall(C_TradeSkillUI.GetTradeSkillLineForRecipe, recipeID)
        if ok then
            if parentID and Data.PROFESSION_BY_ID[parentID] then return parentID end
            if tradeSkillID and Data.PROFESSION_BY_ID[tradeSkillID] then return tradeSkillID end
        end
    end
    return fallback
end

-- Herramienta o lugar que exige la receta (Rueca, Fragua, Yunque...), igual que "Requiere:" de la ventana estándar.
function Data.ReadTools(recipeID, rec)
    if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeRequirements) then return rec end
    local ok, requirements = pcall(C_TradeSkillUI.GetRecipeRequirements, recipeID)
    if not ok or type(requirements) ~= "table" then return rec end
    local tools = {}
    for _, requirement in ipairs(requirements) do
        local name = type(requirement) == "table" and requirement.name
        if type(name) == "string" and name ~= "" and not secret(name) then tools[#tools + 1] = name end
    end
    rec.tools = #tools > 0 and tools or nil
    return rec
end

function Data.ReadSchematic(recipeID, rec)
    local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if not ok or not schematic then return rec end
    rec.out = schematic.outputItemID or rec.out
    rec.qmin = schematic.quantityMin or rec.qmin or 1
    rec.qmax = schematic.quantityMax or rec.qmax or rec.qmin
    local reagents = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        local basic = Enum.CraftingReagentType and slot.reagentType == Enum.CraftingReagentType.Basic
        if (basic or slot.required) and slot.reagents and slot.reagents[1] and slot.reagents[1].itemID then
            reagents[#reagents + 1] = {slot.reagents[1].itemID, slot.quantityRequired or 1}
        end
    end
    if #reagents > 0 or not rec.reagents then rec.reagents = reagents end
    return rec
end

local function isOwnTradeSkill()
    if C_TradeSkillUI.IsTradeSkillLinked and C_TradeSkillUI.IsTradeSkillLinked() then return false end
    if C_TradeSkillUI.IsTradeSkillGuild and C_TradeSkillUI.IsTradeSkillGuild() then return false end
    if C_TradeSkillUI.IsNPCCrafting and C_TradeSkillUI.IsNPCCrafting() then return false end
    if C_TradeSkillUI.IsRuneforging and C_TradeSkillUI.IsRuneforging() then return false end
    return true
end

-- Pone en el idioma actual los nombres guardados en otro (el ID de receta es el del hechizo).
local requestedSpells = {}
function Data.LocalizeNames()
    if not (C_Spell and C_Spell.GetSpellName) then return end
    local locale = GetLocale()
    for recipeID, rec in pairs(Data.db.recipes) do
        if rec.loc ~= locale then
            local name = C_Spell.GetSpellName(recipeID)
            if name and name ~= "" and not secret(name) then
                rec.name, rec.loc = name, locale
            elseif C_Spell.RequestLoadSpellData and not requestedSpells[recipeID] then
                requestedSpells[recipeID] = true
                C_Spell.RequestLoadSpellData(recipeID)
            end
        end
    end
end

-- Se llama con la ventana de profesión abierta: guarda recetas, reactivos y nivel.
function Data.ScanOpenProfession()
    if not C_TradeSkillUI or not C_TradeSkillUI.GetAllRecipeIDs then return end
    if C_TradeSkillUI.IsTradeSkillReady and not C_TradeSkillUI.IsTradeSkillReady() then return end
    if not isOwnTradeSkill() then return end
    local c = Data.Me()
    if not c then return end
    local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
    local profID = base and base.professionID
    if not profID or secret(profID) then return end
    if not Data.PROFESSION_BY_ID[profID] and base.parentProfessionID then profID = base.parentProfessionID end

    local p = c.professions[profID] or {}
    p.name = base.professionName or p.name
    if base.skillLevel and base.skillLevel > 0 then p.rank = base.skillLevel end
    if base.maxSkillLevel and base.maxSkillLevel > 0 then p.maxRank = base.maxSkillLevel end
    p.icon = Data.ProfessionIcon(profID)
    local known = {}
    local count = 0
    for index, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
        local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
        if info and not info.isDummyRecipe and not info.isRecraft and not secret(info.name) then
            local rec = Data.db.recipes[recipeID] or {}
            rec.name, rec.loc = info.name, GetLocale()
            rec.icon = info.icon
            rec.prof = recipeProfession(recipeID, profID)
            rec.cat = categoryName(info.categoryID) or rec.cat
            rec.pos = index
            local sortKey = categorySortKey(info.categoryID)
            if sortKey and rec.cat then Data.db.catOrder[rec.prof .. ":" .. rec.cat] = sortKey end
            rec.enchant = info.isEnchantingRecipe or nil
            -- favoritos de la ventana estándar: se leen y se muestran también aquí
            if info.favorite then Data.db.options.favorites[recipeID] = true end
            Data.ReadSchematic(recipeID, rec)
            Data.ReadTools(recipeID, rec)
            Data.db.recipes[recipeID] = rec
            if info.learned then
                known[recipeID] = true
                count = count + 1
            end
        end
    end
    p.known = known
    p.scanned = time()
    c.professions[profID] = p
    return profID, count
end

-- ¿Conoce el personaje actual la receta? (comprobación en vivo, no necesita la profesión abierta)
function Data.PlayerKnows(recipeID)
    if C_SpellBook and C_SpellBook.IsSpellKnown and Enum.SpellBookSpellBank then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, recipeID, Enum.SpellBookSpellBank.Player)
        if ok and known and not secret(known) then return true end
    end
    local c = Data.Me()
    local rec = Data.db.recipes[recipeID]
    local p = c and rec and c.professions[rec.prof]
    return p and p.known and p.known[recipeID] or false
end

function Data.PlayerHasProfession(profID)
    local c = Data.Me()
    return c and c.professions[profID] ~= nil
end

-- Lista de personajes del reino que conocen la receta: {{name=, class=, current=bool}, ...}
function Data.Knowers(recipeID)
    local rec = Data.db.recipes[recipeID]
    local me = Data.PlayerKey()
    local list = {}
    if not rec then return list end
    for key, c in pairs(Data.RealmChars()) do
        local p = c.professions and c.professions[rec.prof]
        local knows = p and p.known and p.known[recipeID]
        if key == me then knows = Data.PlayerKnows(recipeID) end
        if knows then list[#list + 1] = {name = Data.Label(key, c), class = c.class, current = key == me} end
    end
    table.sort(list, function(a, b)
        if a.current ~= b.current then return a.current end
        return a.name < b.name
    end)
    return list
end

-- Resumen por profesión en el reino: {id, name, icon, best={name,rank,max}, chars={{name,class,rank,max,current}}}
function Data.ProfessionSummary()
    local byID = {}
    local me = Data.PlayerKey()
    for key, c in pairs(Data.RealmChars()) do
        for id, p in pairs(c.professions or {}) do
            local entry = byID[id]
            if not entry then
                entry = {id = id, chars = {}}
                byID[id] = entry
            end
            entry.chars[#entry.chars + 1] = {name = Data.Label(key, c), class = c.class, rank = p.rank or 0,
                max = p.maxRank or 0, current = key == me}
        end
    end
    local list = {}
    for id, entry in pairs(byID) do
        table.sort(entry.chars, function(a, b)
            if a.rank ~= b.rank then return a.rank > b.rank end
            return a.name < b.name
        end)
        entry.best = entry.chars[1]
        entry.name = Data.ProfessionName(id)
        entry.icon = Data.ProfessionIcon(id)
        local prof = Data.PROFESSION_BY_ID[id]
        entry.order = prof and prof.order or 100
        list[#list + 1] = entry
    end
    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.name < b.name
    end)
    return list
end

-- Recetas de una profesión según el filtro: "all" (conocidas por algún personaje), "mine", "unlearned".
function Data.RecipesFor(profID, filter, query)
    local result = {}
    query = query and query ~= "" and query:lower() or nil
    for recipeID, rec in pairs(Data.db.recipes) do
        if rec.prof == profID and rec.name then
            local knowers = Data.Knowers(recipeID)
            local mine = knowers[1] and knowers[1].current or false
            local include
            if filter == "mine" then include = mine
            elseif filter == "unlearned" then include = true
            else include = #knowers > 0 end
            if include and query and not rec.name:lower():find(query, 1, true) then include = false end
            if include then
                result[#result + 1] = {id = recipeID, rec = rec, knowers = knowers, mine = mine}
            end
        end
    end
    table.sort(result, function(a, b)
        local ca, cb = a.rec.cat or "~", b.rec.cat or "~"
        if ca ~= cb then return ca < cb end
        return a.rec.name < b.rec.name
    end)
    return result
end

function Data.DeleteChar(name)
    local chars = Data.RealmChars()
    for key, c in pairs(chars) do
        if (c.name or key):lower() == name:lower() or Data.Label(key, c):lower() == name:lower() then
            chars[key] = nil
            return Data.Label(key, c)
        end
    end
end

function Data.IsFavorite(recipeID)
    return Data.db.options.favorites[recipeID] == true
end

function Data.SetFavorite(recipeID, value)
    Data.db.options.favorites[recipeID] = value and true or nil
    -- si la profesión está abierta en la ventana estándar, se sincroniza allí también
    local rec = Data.db.recipes[recipeID]
    if rec and ProfessionsFrame and ProfessionsFrame:IsShown() and C_TradeSkillUI.SetRecipeFavorite then
        local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
        if base and base.professionID == rec.prof and Data.PlayerKnows(recipeID) then
            pcall(C_TradeSkillUI.SetRecipeFavorite, recipeID, value and true or false)
        end
    end
end
