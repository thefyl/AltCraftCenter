local addonName, ns = ...
local L = ns.L

local Pricing = {}
ns.Pricing = Pricing
local CALLER = "AltCraftCenter"

local function secret(value) return issecretvalue and issecretvalue(value) end
local function positive(value)
    if secret(value) then return nil end
    if type(value) == "number" and value > 0 and value < math.huge then return value end
end

local function api()
    return Auctionator and Auctionator.API and Auctionator.API.v1
end

function Pricing.HasAuctionator() return api() ~= nil end

-- Precio de subasta (último escaneo de Auctionator, en cobre).
function Pricing.AuctionPrice(itemID)
    local v1 = api()
    if not v1 or not v1.GetAuctionPriceByItemID then return nil end
    local ok, value = pcall(v1.GetAuctionPriceByItemID, CALLER, itemID)
    return ok and positive(value) or nil
end

-- Precio de compra al vendedor que Auctionator cachea al visitar mercaderes.
function Pricing.VendorBuyPrice(itemID)
    local v1 = api()
    if not v1 or not v1.GetVendorPriceByItemID then return nil end
    local ok, value = pcall(v1.GetVendorPriceByItemID, CALLER, itemID)
    return ok and positive(value) or nil
end

-- Precio de venta al vendedor (dato del juego).
function Pricing.VendorSellPrice(itemID)
    local sell = select(11, C_Item.GetItemInfo(itemID))
    return positive(sell)
end

function Pricing.AfterAHCut()
    local cut = Auctionator and Auctionator.Constants and Auctionator.Constants.AfterAHCut
    if type(cut) == "number" and cut > 0 and cut <= 1 then return cut end
    return 0.95
end

-- Coste de un reactivo: lo más barato entre comprarlo al vendedor y la subasta.
function Pricing.ReagentPrice(itemID)
    local vendor, ah = Pricing.VendorBuyPrice(itemID), Pricing.AuctionPrice(itemID)
    if vendor and ah then return math.min(vendor, ah) end
    return vendor or ah
end

-- El resultado de un encantamiento no es un objeto: Auctionator tiene una tabla hechizo -> pergamino.
function Pricing.OutputItem(recipeID, rec)
    if rec and rec.out then return rec.out end
    local map = Auctionator and Auctionator.CraftingInfo and Auctionator.CraftingInfo.EnchantSpellsToItems
    local entry = map and map[recipeID]
    local itemID = entry and entry[1]
    -- el mapa de Auctionator incluye pergaminos que no existen en este cliente
    if itemID and C_Item.GetItemInfoInstant(itemID) then return itemID end
end

-------------------------------------------------------------------------------
-- Valor de desencantamiento estimado.
-- Disenchantry no expone una API pública, así que se replica su cálculo
-- (DisenchantResults.lua / ForecastPolicy.lua de Disenchantry 1.3.4, licencia MIT,
-- (c) x_Raven_x y Rakuga): resultados por calidad/nivel de objeto, precio de los
-- materiales en Auctionator y cantidad media de cada rango.
-------------------------------------------------------------------------------
local uncommon = {
    {5,15,10940,10938,nil,80,20,20,80,1,2,1,2},
    {16,20,10940,10939,10978,75,20,20,75,2,3,1,2},
    {21,25,10940,10998,10978,75,15,15,75,4,6,1,2},
    {26,30,11083,11082,11084,75,20,20,75,1,2,1,2},
    {31,35,11083,11134,11138,75,20,20,75,2,5,1,2},
    {36,40,11137,11135,11139,75,20,20,75,1,2,1,2},
    {41,45,11137,11174,11177,75,20,20,75,2,5,1,2},
    {46,50,11176,11175,11178,75,20,20,75,1,2,1,2},
    {51,55,11176,16202,14343,75,20,22,75,2,5,1,2},
    {56,60,16204,16203,14344,75,20,22,75,1,2,1,2},
    {61,65,16204,16203,14344,75,20,22,75,2,5,2,3},
}
local rare = {
    {1,25,10978}, {26,30,11084}, {31,35,11138}, {36,40,11139},
    {41,45,11177}, {46,50,11178}, {51,55,14343}, {56,80,14344,20725},
}
local epic = {{40,45,11177,2,4},{46,50,11178,2,4},{51,55,14343,2,4},{56,60,20725,1,1},{61,88,20725,1,2}}
local noDisenchant = {
    [11287]=true, [11288]=true, [11289]=true, [11290]=true,
    [247789]=true, [249144]=true, [249234]=true, [249232]=true, [249237]=true, [249385]=true,
}
local lowCraft = {
    {10940,80,2,3}, {10938,20,2,3}}
local midCraft = {
    {10940,75,3,4}, {10939,20,2,3}, {10978,5,2,2}}
local overrides = {}
for _, id in ipairs({250620,250482,250621,252424,252425,252426,252427,253885,253887}) do overrides[id] = lowCraft end
for _, id in ipairs({250513,250514,250515,250516,250517,250508,250509,250510,250511,250512,250489,
    252428,252429,252430,252431,252432,252433,252494,252495,252496,252497,252498,252499,
    253889,253891,253893,253895,253897,253899,253901,253903,253905,253907,253909,253911,
    253913,253915,253917,253919,253921,253923}) do overrides[id] = midCraft end

local function find(rows, level)
    for _, row in ipairs(rows) do
        if level >= row[1] and level <= row[2] then return row end
    end
end

local function foreverRareEstimate(level, weapon)
    if level < 5 or level > 99 then return nil end
    if level <= 15 then return {{10940, weapon and 20 or 80, 2, 3}, {10938, weapon and 80 or 20, 2, 3}} end
    if level <= 20 then return {{10940, weapon and 20 or 75, 3, 4}, {10939, weapon and 75 or 20, 2, 3}, {10978, 5, 2, 2}} end
    local steps = {{25,10978},{30,11084},{35,11138},{40,11139},{45,11177},{50,11178},{55,14343}}
    for _, s in ipairs(steps) do if level <= s[1] then return {{s[2], 100, 1, 1}} end end
    return {{14344, 99.5, 1, 1}, {20725, 0.5, 1, 1}}
end

-- Devuelve {{itemID, chance%, min, max}, ...} o nil si no se puede desencantar.
function Pricing.DisenchantResults(itemID)
    if not itemID or noDisenchant[itemID] then return nil end
    if overrides[itemID] then return overrides[itemID] end
    local _, _, quality, level, _, _, _, _, _, _, _, classID = C_Item.GetItemInfo(itemID)
    if not quality or secret(quality) or secret(level) then return nil end
    if classID ~= 2 and classID ~= 4 then return nil end
    local weapon = classID == 2
    if quality == 3 and itemID >= 200000 then
        return foreverRareEstimate(level, weapon)
    end
    if quality == 2 then
        local row = find(uncommon, level)
        if not row then return nil end
        local dust, essence = row[weapon and 8 or 6], row[weapon and 9 or 7]
        local essenceID = row[4]
        if weapon and level >= 21 and level <= 30 then essenceID = 10939 end
        local results = {{row[3], dust, row[10], row[11]}, {essenceID, essence, row[12], row[13]}}
        if row[5] then results[#results + 1] = {row[5], 100 - dust - essence, 1, 1} end
        return results
    elseif quality == 3 then
        local row = find(rare, level)
        if not row then return nil end
        if row[4] then return {{row[3], 99.5, 1, 1}, {row[4], 0.5, 1, 1}} end
        return {{row[3], 100, 1, 1}}
    elseif quality == 4 then
        local row = find(epic, level)
        if row then return {{row[3], 100, row[4], row[5]}} end
    end
end

-- Valor esperado (cobre) de desencantar un objeto; nil si no se puede o faltan precios.
function Pricing.DisenchantValue(itemID)
    local results = Pricing.DisenchantResults(itemID)
    if not results then return nil, false end
    local total = 0
    for _, r in ipairs(results) do
        if r[2] > 0 then
            local price = Pricing.AuctionPrice(r[1])
            if not price then return nil, true end
            total = total + r[2] / 100 * (r[3] + r[4]) / 2 * price
        end
    end
    return total, true
end

-------------------------------------------------------------------------------
-- Resumen económico de una receta.
-------------------------------------------------------------------------------
function Pricing.Evaluate(recipeID)
    local rec = ns.Data.db.recipes[recipeID]
    if not rec then return nil end
    local result = {cost = 0, missing = false}
    for _, reagent in ipairs(rec.reagents or {}) do
        local price = Pricing.ReagentPrice(reagent[1])
        if price then
            result.cost = result.cost + price * reagent[2]
        else
            result.missing = true
        end
    end
    local out = Pricing.OutputItem(recipeID, rec)
    result.out = out
    if out then
        local count = rec.out and (rec.qmin or 1) or 1
        local ah = Pricing.AuctionPrice(out)
        local vendor = Pricing.VendorSellPrice(out)
        local ahNet = ah and ah * Pricing.AfterAHCut() * count
        local vendorNet = vendor and vendor * count
        if ahNet and (not vendorNet or ahNet >= vendorNet) then
            result.sale, result.saleSource = ahNet, "ah"
        elseif vendorNet then
            result.sale, result.saleSource = vendorNet, "vendor"
        end
        if result.sale then result.profit = result.sale - result.cost end
        local deValue, disenchantable = Pricing.DisenchantValue(out)
        result.disenchantable = disenchantable
        if deValue then
            result.deValue = deValue * count
            result.deProfit = result.deValue - result.cost
        end
    end
    return result
end

function Pricing.Money(copper, signed)
    if not copper then return "|cff808080" .. L.NO_PRICE .. "|r" end
    copper = math.floor(copper + 0.5)
    local negative = copper < 0
    local text = GetMoneyString(math.abs(copper), true)
    if negative then return "|cffff2020-" .. text .. "|r" end
    if signed then return "|cffffffff" .. text .. "|r" end
    return "|cffffffff" .. text .. "|r"
end

-- Texto compacto para la lista (solo oro/plata).
function Pricing.Short(copper)
    if not copper then return "" end
    local negative = copper < 0
    copper = math.abs(math.floor(copper + 0.5))
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local text
    if g > 0 then text = g .. "|cffffd700g|r" .. (s > 0 and (" " .. s .. "|cffc7c7cfs|r") or "")
    elseif s > 0 then text = s .. "|cffc7c7cfs|r"
    else text = c .. "|cffeda55fc|r" end
    return (negative and "|cffff4040-|r" or "") .. text
end

-- Avisa cuando Auctionator actualiza su base de datos de precios.
function Pricing.WatchAuctionator(callback)
    local v1 = api()
    if v1 and v1.RegisterForDBUpdate then
        pcall(v1.RegisterForDBUpdate, CALLER, callback)
        return true
    end
    return false
end

-- Cantidad sin signo (para mostrar el signo con una letra más grande aparte).
function Pricing.ShortAbs(copper)
    if not copper then return "" end
    copper = math.abs(math.floor(copper + 0.5))
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return g .. "|cffffd700g|r" .. (s > 0 and (" " .. s .. "|cffc7c7cfs|r") or "") end
    if s > 0 then return s .. "|cffc7c7cfs|r" end
    return c .. "|cffeda55fc|r"
end
