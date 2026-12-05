local addonName, ns = ...
local L, Data, Pricing, UI = ns.L, ns.Data, ns.Pricing, ns.UI

local Core = {}
ns.Core = Core

local function say(msg) print("|cffe6b34dAltCraftCenter:|r " .. msg) end
Core.Say = say

-------------------------------------------------------------------------------
-- Abrir la ventana estándar de profesión (opcionalmente en una receta concreta)
-------------------------------------------------------------------------------
local pendingRecipe

local function openProfessionRaw(profID)
    if not C_TradeSkillUI or not C_TradeSkillUI.OpenTradeSkill then return false end
    local ok, result = pcall(C_TradeSkillUI.OpenTradeSkill, profID)
    return ok and result ~= false
end

local function currentOpenProfession()
    if not (ProfessionsFrame and ProfessionsFrame:IsShown()) then return nil end
    if C_TradeSkillUI.IsTradeSkillReady and not C_TradeSkillUI.IsTradeSkillReady() then return nil end
    local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
    return base and base.professionID
end

local function selectInNative(recipeID)
    if not (ProfessionsFrame and ProfessionsFrame.CraftingPage) then return false end
    local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
    if not info then return false end
    local page = ProfessionsFrame.CraftingPage
    if page.SelectRecipe then
        return pcall(page.SelectRecipe, page, info)
    end
    return false
end

function Core.OpenProfession(profID)
    if InCombatLockdown() then say(L.COMBAT); return end
    if not Data.PlayerHasProfession(profID) then say(L.REASON_NO_PROF); return end
    if not openProfessionRaw(profID) then say(L.OPEN_FAILED) end
end

function Core.OpenRecipe(recipeID)
    local rec = recipeID and Data.db.recipes[recipeID]
    if not rec then return end
    if InCombatLockdown() then say(L.COMBAT); return end
    if currentOpenProfession() == rec.prof then
        selectInNative(recipeID)
        return
    end
    -- Cliente moderno: abre la profesión directamente en la receta.
    if C_TradeSkillUI.OpenRecipe and pcall(C_TradeSkillUI.OpenRecipe, recipeID) then return end
    pendingRecipe = recipeID
    if not openProfessionRaw(rec.prof) then
        pendingRecipe = nil
        say(L.OPEN_FAILED)
    end
end

function Core.OnTradeSkillReady()
    if not pendingRecipe then return end
    local recipeID = pendingRecipe
    pendingRecipe = nil
    C_Timer.After(0.1, function() selectInNative(recipeID) end)
end

-------------------------------------------------------------------------------
-- Fabricar: solo con profesión + receta + materiales.
-------------------------------------------------------------------------------
function Core.Craft(recipeID, count)
    local rec = recipeID and Data.db.recipes[recipeID]
    if not rec then return end
    if InCombatLockdown() then say(L.COMBAT); return end
    if not Data.PlayerHasProfession(rec.prof) then say(L.REASON_NO_PROF); return end
    if not Data.PlayerKnows(recipeID) then say(L.REASON_NO_RECIPE); return end
    local max = UI.MaxCraftable(rec)
    if max < 1 then say(L.REASON_NO_MATS); return end
    count = math.max(1, math.min(count or 1, max))
    -- El servidor solo acepta crear con la profesión abierta: si ya lo está, se crea desde aquí;
    -- si no, se abre la ventana estándar en la receta y se crea ahí (mismo comportamiento que la original).
    if currentOpenProfession() == rec.prof and C_TradeSkillUI.CraftRecipe then
        selectInNative(recipeID)
        C_TradeSkillUI.CraftRecipe(recipeID, count)
    else
        Core.OpenRecipe(recipeID)
        say(L.CRAFT_HINT)
    end
end

-------------------------------------------------------------------------------
-- What's Training? (pestaña "?" que añade a la ventana de profesiones)
-------------------------------------------------------------------------------
local function clickWhatsTraining()
    local tab = _G.WhatsTrainingCraftingTab
    if not tab then say(L.WT_MISSING); return end
    if WT_HideProfessionTab then WT_HideProfessionTab = false end
    local handler = tab:GetScript("OnMouseUp")
    if handler then pcall(handler, tab, "LeftButton", true) end
end

function Core.OpenWhatsTraining(profID)
    if not C_AddOns.IsAddOnLoaded("WhatsTraining") then say(L.WT_MISSING); return end
    if InCombatLockdown() then say(L.COMBAT); return end
    if ProfessionsFrame and ProfessionsFrame:IsShown() then
        clickWhatsTraining()
        return
    end
    local me = Data.Me()
    local target = profID and me and me.professions[profID] and profID
    if not target and me then
        for _, prof in ipairs(Data.PROFESSIONS) do
            if me.professions[prof.id] then target = prof.id; break end
        end
    end
    if not target then say(L.WT_NEED_PROF); return end
    if openProfessionRaw(target) then
        C_Timer.After(0.3, clickWhatsTraining)
    else
        say(L.OPEN_FAILED)
    end
end

-------------------------------------------------------------------------------
-- Eventos
-------------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local scanQueued, refreshQueued = false, false
local announced = {}

local function refresh(keepOffset)
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.2, function()
        refreshQueued = false
        UI.Refresh(true)
        if ns.ProfessionsHook.box and ns.ProfessionsHook.box:IsVisible() then ns.ProfessionsHook.Request() end
    end)
end
Core.RequestRefresh = refresh

local function scan()
    if scanQueued then return end
    scanQueued = true
    C_Timer.After(0.3, function()
        scanQueued = false
        local profID, count = Data.ScanOpenProfession()
        if profID then
            if not announced[profID] then
                announced[profID] = true
                say(string.format(L.SCANNED, Data.ProfessionName(profID), count or 0))
            end
            refresh()
        end
    end)
end

local events = {}
function events.ADDON_LOADED(name)
    if name == addonName then
        Data.Init()
        ns.ProfessionsHook.Init()
        ns.Tooltip.Init()
    end
end
local function setupMinimapButton()
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    local icon = LibStub and LibStub("LibDBIcon-1.0", true)
    if not (LDB and icon) then return end
    local launcher = LDB:NewDataObject("AltCraftCenter", {
        type = "launcher",
        text = "AltCraftCenter",
        icon = "Interface\\Icons\\Trade_BlackSmithing",
        OnClick = function() UI.Toggle() end,
        OnTooltipShow = function(tooltip)
            tooltip:AddLine("|cffe6b34dAltCraftCenter|r")
            tooltip:AddLine(L.MINIMAP_TIP, 1, 1, 1)
        end,
    })
    icon:Register("AltCraftCenter", launcher, Data.db.options.minimap)
end

function events.PLAYER_LOGIN()
    setupMinimapButton()
    Data.Me()
    Data.UpdateSkillLevels()
    C_Timer.After(5, ns.Tooltip.Preload)
    -- Auctionator avisa cada vez que actualiza su base de datos de precios.
    Pricing.WatchAuctionator(function() refresh() end)
end
function events.SKILL_LINES_CHANGED() Data.UpdateSkillLevels(); refresh() end
function events.TRADE_SKILL_SHOW() scan() end
function events.TRADE_SKILL_LIST_UPDATE() scan(); Core.OnTradeSkillReady() end
function events.TRADE_SKILL_DATA_SOURCE_CHANGED() scan() end
function events.NEW_RECIPE_LEARNED() scan(); refresh() end
function events.BAG_UPDATE_DELAYED() refresh() end
function events.GET_ITEM_INFO_RECEIVED() refresh() end
function events.AUCTION_HOUSE_CLOSED() refresh() end
function events.MERCHANT_CLOSED() refresh() end
function events.PLAYER_LOGOUT() Data.Me() end

for event in pairs(events) do frame:RegisterEvent(event) end
frame:SetScript("OnEvent", function(_, event, ...) events[event](...) end)

-------------------------------------------------------------------------------
-- Comandos
-------------------------------------------------------------------------------
SLASH_ALTCRAFTCENTER1 = "/altcraftcenter"
SLASH_ALTCRAFTCENTER2 = "/acc"
SlashCmdList.ALTCRAFTCENTER = function(msg)
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "" then
        UI.Toggle()
    elseif cmd == "borrar" or cmd == "delete" then
        local deleted = rest ~= "" and Data.DeleteChar(rest)
        say(deleted and string.format(L.CHAR_DELETED, deleted) or string.format(L.CHAR_NOT_FOUND, rest))
        refresh()
    elseif cmd == "lista" or cmd == "list" then
        for name, c in pairs(Data.RealmChars()) do
            local profs = {}
            for id, p in pairs(c.professions or {}) do
                profs[#profs + 1] = Data.ProfessionName(id) .. " " .. (p.rank or 0)
            end
            say(UI.ClassColored(name, c.class) .. ": " .. table.concat(profs, ", "))
        end
    else
        say(L.HELP)
    end
end

function AltCraftCenter_OnAddonCompartmentClick() UI.Toggle() end
