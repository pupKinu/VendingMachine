-- A tiny fake WoW client. Real protection rules are only modelled for AcceptTrade.
local W = { now = 100, sent = {}, bags = {}, tradeItems = {}, gold = 0, mana = 1000, targets = {}, level = 60 }
local widgets, scripts = {}, {}
local function widget(name)
    local w = { attr = {}, scripts = {}, shown = true, focus = false }
    local methods = {
        SetAttribute = function(s, k, v) assert(not W.combat, "attribute change in combat"); s.attr[k] = v end,
        SetScript = function(s, k, f) s.scripts[k] = f end,
        SetText = function(s, t) s.text = t end,
        CreateFontString = function() local f = widget(); W.strings = W.strings or {}; W.strings[#W.strings + 1] = f; return f end, CreateTexture = function() return widget() end,
        SetShown = function(s, v) s.shown = v end,
        Hide = function(s) s.shown = false end, Show = function(s) s.shown = true end,
        SetPoint = function(s, ...) s.point = { ... } end, SetHeight = function(s, h) s.height = h end, SetTextColor = function(s, ...) s.color = { ... } end, SetBackdropBorderColor = function(s, ...) s.edge = { ... } end, GetStringHeight = function() return 12 end,
        IsShown = function(s) return s.shown end,
        GetText = function(s) return s.text end,
        HasFocus = function(s) return s.focus end,
        ClearFocus = function(s) if s.focus then s.focus = false; s.scripts.OnEditFocusLost(s) end end,
        SetChecked = function(s, v) s.checked = v end, SetEnabled = function(s, v) s.enabled = v end,
    }
    setmetatable(w, { __index = function(_, k) return methods[k] or function() end end })
    if name then widgets[name] = w end
    return w
end
function CreateFrame(_, name) return widget(name) end
math.atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
Minimap = setmetatable({ GetWidth = function() return 140 end, GetHeight = function() return 140 end, GetCenter = function() return 500, 400 end,
    GetEffectiveScale = function() return 2 end }, { __index = getmetatable(widget()).__index })
function GetCursorPosition() return W.mouse[1], W.mouse[2] end
GameTooltip = widget()
UISpecialFrames = {}; UIParent = widget(); SlashCmdList = {}; ERR_TRADE_COMPLETE = "Trade complete."
W.tickers = {}; W.tick = function() for _, f in ipairs(W.tickers) do f() end end
C_Timer = { NewTicker = function(_, f) W.tickers[#W.tickers + 1] = f end }
function UnitIsDeadOrGhost() return W.dead or false end
function UnitOnTaxi() return W.taxi or false end
function UnitIsAFK() return W.afk or false end
function IsInInstance() return W.instance or false end
function SetPortraitTexture(_, unit) W.portrait = unit end
function UnitFactionGroup() return "Alliance" end
function JoinTemporaryChannel(n) W.joined = n end
function GetTime() return W.now end
function InCombatLockdown() return W.combat end
function IsPlayerMoving() return false end
function UnitClass() return "Class", W.class or "MAGE" end
function UnitLevel(u) if u == "npc" then return W.npcLevel or 60 end return W.level end
function IsAltKeyDown() return false end
function IsShiftKeyDown() return false end
function IsControlKeyDown() return true end
function SetOverrideBindingClick(_, _, k) W.key = k end
function ClearOverrideBindings() W.key = nil end
function UnitPower() return W.mana end
function UnitPowerMax() return 1000 end
-- Like Forever: the second return is a surname, not a realm.
W.surnames, W.levels, W.money = { Bob = "Smith" }, {}, 0
function UnitName(u) if u == "player" then return "Me", W.mySurname end local n = u == "npc" and W.npc or u == "target" and W.target; if n then return n, W.surnames[n] end end
function UnitGUID(u) local n = UnitName(u); return n and "G-" .. n end
W.units = {}   -- [name] = token of someone the game shows us
function UnitTokenFromGUID(g) return W.units[g:sub(3)] end
function GetPlayerInfoByGUID(g) return "c", W.classes and W.classes[g:sub(3)] or "c", "r", "r", 2, g:sub(3), "", W.levels[g:sub(3)] end
function IsGUIDInGroup(g) return W.group[g:sub(3)] or false end
function GetMoney() return W.money end
function Ambiguate(n) return (n:gsub("%-Home$", "")) end
W.guild = {}
function IsGuildMember(g) return W.guild[g:sub(3)] or false end
function IsPlayerSpell(id) return id == 28612 or id == 10140 or id == 5504 or id == 10059 or id == 11416 end
W.group, W.invites, W.runes = {}, {}, 5
function UnitInParty(n) return W.group[n] end
function UnitInRaid() end
C_PartyInfo = { InviteUnit = function(n) W.invites[#W.invites + 1] = n
    if not W.lostInvites then widgets.VendingMachineFrame.scripts.OnEvent(nil, "CHAT_MSG_SYSTEM", W.busy and W.busy[n] and n .. " is already in a group." or "You have invited " .. n .. " to join your group.") end end }
function IsInGroup() return next(W.group) ~= nil end
function IsInRaid() return false end
function UnitIsGroupLeader() return not W.follower end
function UnitIsGroupAssistant() return false end
function GetNumGroupMembers() local n = 1; for _ in pairs(W.group) do n = n + 1 end; return n end
function GetZoneText() return W.zone or "Stormwind City" end
function GetSubZoneText() return "Trade District" end
unpack = unpack or table.unpack
C_Spell = { IsSpellUsable = function(id)
    if W.unusable then return false, false end
    if (id == 10059 or id == 11416) and W.runes == 0 and not W.talent then return false, false end
    return W.mana >= 780, W.mana < 780 end }
W.filters, W.near, W.hooks = {}, {}, {}
function ChatFrame_AddMessageEventFilter(e, f) W.filters[e] = f end
function SetItemRef() end
function hooksecurefunc(n, f) W.hooks[n] = f end
function UnitIsPlayer(u) return UnitName(u) ~= nil end
function CheckInteractDistance(u) assert(not W.combat); return W.near[u] or W.near[UnitName(u)] or false end
C_Item = { GetItemCount = function() return W.runes end, GetItemInfo = function() end, GetItemMaxStackSizeByID = function() return 20 end }
W.addon = {}   -- hidden messages: { kind, target, text }
C_ChatInfo = { RegisterAddonMessagePrefix = function() end, SendAddonMessage = function(_, t, kind, target)
    assert(#t <= 255, "hidden message too long"); W.addon[#W.addon + 1] = { kind, target, t }; return 0 end,
    InChatMessagingLockdown = function() return W.locked or false end, SendChatMessage = function(t, kind, _, n)
    assert(not W.locked, "sent while locked")
    if kind == "CHANNEL" or kind == "YELL" then assert(W.hardware, "public message without its own click"); W.hardware = false end   -- one per click
    if kind == "YELL" then W.yells[#W.yells + 1] = t return end
    if kind == "CHANNEL" then W.ads = W.ads or {}; W.ads[#W.ads + 1] = { n, t } return end
    W.sent[#W.sent + 1] = { n, t } end }
W.channels = { "General - Stormwind City", "Trade - City", "Trade (Local) - Stormwind City" }
function GetChannelName(i) if type(i) == "string" then return W.joined == i and 9 or 0 end if W.channels[i] then return i, W.channels[i], 0 end return 0 end
function GetChannelList() local l = {}; for i, n in ipairs(W.channels) do l[#l + 1] = i; l[#l + 1] = n; l[#l + 1] = i == W.disabledChannel end; return (table.unpack or unpack)(l) end
local function fire(e, ...) widgets.VendingMachineFrame.scripts.OnEvent(nil, e, ...) end
C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and 16 or 0 end,
    GetContainerItemInfo = function(_, s) return W.bags[s] end,
    PickupContainerItem = function(_, s)
        if W.blockLoad then fire("ADDON_ACTION_BLOCKED", "VendingMachine", "Pickup") return end
        if W.cursor then   -- dropping onto another stack
            local from, to = W.bags[W.cursor], W.bags[s]
            if W.noMerge then from.isLocked = nil; W.cursor = nil return end
            assert(from.itemID == to.itemID and from ~= to, "bad merge")
            local k = math.min(from.stackCount, 20 - to.stackCount)
            to.stackCount = to.stackCount + k; from.stackCount = from.stackCount - k; from.isLocked = nil
            if from.stackCount == 0 then W.bags[W.cursor] = nil end
            W.cursor = nil
            return
        end
        W.cursor = s; W.bags[s].isLocked = true
    end,
}
function CursorHasItem() return W.cursor ~= nil end
function ClearCursor() if W.cursor then W.bags[W.cursor].isLocked = nil end W.cursor = nil end
function ClickTradeButton(i)
    if not W.cursor then return end
    W.tradeItems[i] = { bag = W.cursor, id = W.bags[W.cursor].itemID, n = W.bags[W.cursor].stackCount }
    W.cursor = nil
    fire("TRADE_PLAYER_ITEM_CHANGED", i)
end
function GetTradePlayerItemLink(i) local t = W.tradeItems[i] return t and "|Hitem:" .. t.id .. "::|h" end
function GetTradePlayerItemInfo(i) local t = W.tradeItems[i] if t then return "x", 1, t.n end end
function GetTargetTradeMoney() return W.gold end
function GetPlayerTradeMoney() return W.myGold or 0 end
function InitiateTrade() W.npc = W.target; fire("TRADE_SHOW") end
function AcceptTrade() assert(W.hardware, "AcceptTrade without a click"); W.accepts = (W.accepts or 0) + 1; fire("TRADE_ACCEPT_UPDATE", 1, 0) end

local ns = {}
assert(load(DATA_SRC, "Data.lua"))("VendingMachine", ns)
assert(load(CHAT_SRC, "Chat.lua"))("VendingMachine", ns)
assert(load(CORE_SRC, "Core.lua"))("VendingMachine", ns)
assert(load(OPT_SRC, "Options.lua"))("VendingMachine", ns)
assert(load(SHOP_SRC, "Shop.lua"))("VendingMachine", ns)
VendingMachineDB = { on = false }   -- what every older version saved
fire("ADDON_LOADED", "VendingMachine"); fire("PLAYER_LOGIN")
widgets.VendingMachineShopEvents.scripts.OnEvent(nil, "PLAYER_LOGIN")
local vend = widgets.VendingMachineButton
local vm = SlashCmdList.VENDINGMACHINE

local function addWater(id, n)
    -- As reported in game: a cast never tops up an existing stack.
    for s = 1, 16 do if n > 0 and not W.bags[s] then
        W.bags[s] = { itemID = id, stackCount = math.min(n, 20) }; n = n - W.bags[s].stackCount end end
end
local function click()
    local a = vend.attr
    if a.type == "spell" then
        assert(W.mana >= 780, "cast without mana"); W.mana = W.mana - 780
        for _, g in pairs(ns.GOODS) do for _, r in ipairs(g.ranks) do if r.spell == a.spell then addWater(r.item, 18) end end end
        for _, city in ipairs(ns.CITIES) do if city.spell == a.spell then
            W.runes = W.runes - 1; W.opened = city.name; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", a.spell) end end
    elseif a.type == "item" then
        local id = tonumber(a.item:match("%d+"))
        for s = 1, 16 do local b = W.bags[s] if b and b.itemID == id and not b.isLocked then
            b.stackCount = b.stackCount - 1; if b.stackCount == 0 then W.bags[s] = nil end break end end
        W.mana = 1000
    elseif a.type == "macro" then
        W.target = W.targets[a.macrotext:match("/targetexact (.+)")]
    end
    W.hardware = true; vend.scripts.PostClick(vend, "LeftButton"); W.hardware = false
end
local function tick(s) W.now = W.now + (s or 1); W.tick() end
local function finish()
    for _, t in pairs(W.tradeItems) do W.bags[t.bag] = nil end
    fire("TRADE_CLOSED"); W.tradeItems = {}; W.gold = 0; fire("UI_INFO_MESSAGE", 1, ERR_TRADE_COMPLETE)
end
local function abort()
    for _, t in pairs(W.tradeItems) do W.bags[t.bag].isLocked = nil end
    W.tradeItems = {}; W.gold = 0; fire("TRADE_CLOSED")
end
local function last() return W.sent[#W.sent] and W.sent[#W.sent][2] or "" end
local function whisper(n, t) W.now = W.now + 5; fire("CHAT_MSG_WHISPER", t, n, "", "", n, "", 0, 0, "", 0, 1, "G-" .. Ambiguate(n)) end
local function full(id) local c = 0 for s = 1, 16 do local b = W.bags[s] if b and b.itemID == id and b.stackCount == 20 then c = c + 1 end end return c end
local function has(s, part) assert(s:find(part, 1, true), ("expected %q in %q"):format(part, s)) end
local function eq(a, b) assert(a == b, ("expected %s, got %s"):format(tostring(b), tostring(a))) end
local results = {}
local function test(name, f) local ok, e = pcall(f); results[#results + 1] = (ok and "PASS " or "FAIL ") .. name .. (ok and "" or ": " .. tostring(e)) end
-- Press the button only while it is asking to conjure or drink.
local function produce()
    for _ = 1, 60 do
        if vend.text:find("Conjure") or vend.text:find("Drink %(") or vend.text:find("Combine ") then click() end
        tick()
        if not (vend.text:find("Conjure") or vend.text:find("Drink") or vend.text:find("Combin")) then return end
    end
    error("never finished conjuring: " .. vend.text)
end

test("starts on; a pause ignores whispers and survives a reload", function()
    eq(VendingMachineDB.on, true); W.tick(); assert(not vend.text:find("Paused"))
    local b = widgets.VendingMachinePauseButton; b.scripts.OnClick(b); has(vend.text, "Paused"); whisper("Al", "2 water pls"); eq(#W.sent, 0)
    fire("ADDON_LOADED", "VendingMachine"); eq(VendingMachineDB.on, false); b.scripts.OnEnter(b); eq(GameTooltip.text, "Start"); b.scripts.OnClick(b); eq(GameTooltip.text, "Pause"); eq(VendingMachineDB.on, true)
    fire("ADDON_LOADED", "VendingMachine"); eq(VendingMachineDB.on, true); vm("off"); eq(VendingMachineDB.on, false); vm("on"); eq(VendingMachineDB.on, true)
end)
test("18 + 18 becomes 20 + 16 without a click", function()
    vm("on"); W.bags = { { itemID = 8079, stackCount = 18 }, { itemID = 8079, stackCount = 18 } }
    vm("stock 1"); tick(2); eq(W.bags[1].stackCount, 20); eq(W.bags[2].stackCount, 16); has(vend.text, "Waiting for customers")
end)
test("gives up retrying when stacks will not combine", function()
    W.noMerge = true; W.bags = { { itemID = 8079, stackCount = 17 }, { itemID = 8079, stackCount = 17 } }
    for _ = 1, 6 do tick(2) end
    has(vend.text, "Combine stacks"); W.noMerge = false; click(); eq(W.bags[1].stackCount, 20)
    W.bags = {}; vm("stock 0")
end)
test("price whisper", function() vm("on"); vm("stock 0"); whisper("Al", "price?"); has(last(), "Per stack of 20: water 50s") end)
test("ignores chatter", function() local n = #W.sent; whisper("Al", "hey how are you"); eq(#W.sent, n) end)
test("empty bags: order conjures, drinks, then announces", function()
    whisper("Bob-Home", "can I get 3 water"); has(last(), "3 stacks"); has(last(), "1g 50s")
    has(vend.text, "Conjure water for Bob (0/3)"); eq(vend.attr.spell, 10140)
    produce(); eq(full(8079), 3); has(vend.text, "Trade Bob"); has(last(), "ready")
end)
test("too far away does not open trade", function() click(); assert(not W.npc) end)
test("trade loads, waits for full payment, accepts on click only", function()
    W.targets.Bob = "Bob"; click(); eq(W.npc, "Bob"); tick(); tick(); tick()
    has(vend.text, "Offered 0 of 1g 50s")
    W.gold = 14999; fire("TRADE_MONEY_CHANGED"); has(vend.text, "Offered"); click(); eq(W.accepts, nil)
    W.gold = 15000; fire("TRADE_MONEY_CHANGED"); has(vend.text, "Accept 1g 50s"); eq(W.accepts, nil)
end)
test("gold pulled at the last moment is caught", function() W.gold = 100; click(); eq(W.accepts, nil) end)
test("completed sale clears the order", function()
    W.gold = 15000; tick(); click(); eq(W.accepts, 1); has(vend.text, "to accept")
    finish(); has(last(), "Thanks"); has(vend.text, "Waiting for customers"); eq(full(8079), 0)
end)
test("walk-up paying 1g gets two stacks conjured mid-trade", function()
    W.mana = 1000; W.npc = "Cat"; fire("TRADE_SHOW"); has(vend.text, "Waiting for gold")
    W.gold = 10000; fire("TRADE_MONEY_CHANGED"); has(vend.text, "Conjure water for Cat (0/2)")
    produce(); tick(2); has(vend.text, "Load water (0/2)"); click(); tick(2); produce(); tick(2); has(vend.text, "Load water (1/2)"); click(); tick(2); has(vend.text, "Accept 1g from Cat"); click(); eq(W.accepts, 2); finish()
end)
test("low level buyer gets drinkable water", function()
    W.mana = 1000; whisper("Dee", "water x2 lvl 30"); has(last(), "2 stacks of Conjured Spring Water"); eq(vend.attr.spell, 6127)
    whisper("Dee", "cancel"); has(last(), "cancelled")
end)
test("level seen in trade overrides the order", function()
    W.mana = 1000; whisper("Eve", "2 h2o"); has(last(), "2 stacks"); W.npc, W.npcLevel = "Eve", 30; fire("TRADE_SHOW")
    eq(vend.attr.spell, 6127); W.npcLevel = nil; abort(); whisper("Eve", "cancel")
end)
test("quoted price survives a price change", function()
    whisper("Flo", "1 water"); vm("price 9g"); W.npc = "Flo"; fire("TRADE_SHOW"); produce(); tick()
    W.gold = 5000; tick(); has(vend.text, "Accept 50s"); abort(); vm("price 50s"); whisper("Flo", "cancel")
end)
test("own gold in the window blocks accepting", function()
    W.myGold = 1; W.npc = "Gus"; fire("TRADE_SHOW"); W.gold = 5000; tick(); has(vend.text, "Remove other"); W.myGold = 0; abort()
end)
-- These need auto-loading, which the "blocked" test below turns off for good.
local function threeStacks() W.bags = {}; for i = 1, 3 do W.bags[i] = { itemID = 8079, stackCount = 20 } end end
local function inTrade() local n = 0; for _ in pairs(W.tradeItems) do n = n + 1 end; return n end
local function ticks() for _ = 1, 6 do tick(2) end end
test("trade: gold without an order loads nothing by itself", function()
    threeStacks(); W.npc = "Pol"; fire("TRADE_SHOW"); W.gold = 10000; ticks(); eq(inTrade(), 0); has(vend.text, "Load water (0/2)")
    click(); ticks(); eq(inTrade(), 1); click(); ticks(); eq(inTrade(), 2); has(vend.text, "Accept 1g"); abort()
end)
test("trade: a stack taken out stays out, also for an order", function()
    threeStacks(); whisper("Pam", "2 water"); W.npc = "Pam"; fire("TRADE_SHOW"); W.gold = 10000; ticks(); eq(inTrade(), 2); has(vend.text, "Accept 1g")
    W.bags[W.tradeItems[2].bag].isLocked = nil; W.tradeItems[2] = nil; fire("TRADE_PLAYER_ITEM_CHANGED"); ticks(); eq(inTrade(), 1); has(vend.text, "Load water (1/2)")
    click(); ticks(); eq(inTrade(), 2); abort(); threeStacks(); W.npc = "Pam"; fire("TRADE_SHOW"); ticks(); eq(inTrade(), 2)   -- a new trade fills by itself again
    abort(); whisper("Pam", "cancel")
end)
test("blocked auto-loading falls back to the button", function()
    W.bags = { { itemID = 8079, stackCount = 20 } }; whisper("Hal", "1 water"); W.blockLoad = true; W.npc = "Hal"; fire("TRADE_SHOW"); W.gold = 5000; tick(2); has(vend.text, "Load water")
    W.blockLoad = false; tick(2); has(vend.text, "Load water"); click(); has(vend.text, "Accept"); abort(); whisper("Hal", "cancel")
end)
test("blocked auto-combining falls back to the button", function()
    W.bags = { { itemID = 8079, stackCount = 18 }, { itemID = 8079, stackCount = 18 } }; vm("stock 1"); tick(2)
    has(vend.text, "Combine stacks"); eq(W.bags[1].stackCount, 18); click()
    eq(W.bags[1].stackCount, 20); eq(W.bags[2].stackCount, 16); vm("stock 0")
end)
test("combat freezes the button", function() W.combat = true; tick(); has(vend.text, "In combat"); W.combat = false; tick() end)
test("secret whispers are ignored", function()
    issecretvalue = function(v) return v == "2 water" end; local n = #W.sent; whisper("Ian", "2 water"); eq(#W.sent, n); issecretvalue = nil
end)
test("reply limit stops bot loops", function() local n = #W.sent; for _ = 1, 30 do whisper("Bot", "water price") end; assert(#W.sent - n <= 12) end)
test("idle stock is conjured ahead", function() W.bags = {}; W.mana = 1000; vm("stock 2"); has(vend.text, "Conjure water for stock (0/2)"); produce(); eq(full(8079), 2) end)
local O = function(n) return widgets["VendingMachineOptions" .. n] end
local function enter(n, t) local b = O(n); b.focus = true; b:SetText(t); b.scripts.OnEnterPressed(b) end
test("/vm toggles the settings window", function()
    eq(O("").shown, false); vm(""); eq(O("").shown, true); eq(O("Key").scripts.OnKeyDown, nil); eq(O("Price").text, "50s"); eq(O("Stock").text, "2")
    vm(""); eq(O("").shown, false); vm("")
end)
test("settings: price saves, bad input is restored", function()
    enter("Price", "1g50s"); eq(VendingMachineDB.price, 15000); eq(O("Price").text, "1g 50s")
    enter("Price", "lots"); eq(VendingMachineDB.price, 15000); eq(O("Price").text, "1g 50s")
end)
test("settings: typing is not overwritten, Escape reverts", function()
    local b = O("Price"); b.focus = true; b:SetText("9"); tick(); eq(b.text, "9")
    b.scripts.OnEscapePressed(b); eq(b.text, "1g 50s"); eq(VendingMachineDB.price, 15000)
end)
test("settings: stock, keywords and on/off", function()
    enter("Stock", "4"); eq(VendingMachineDB.stock, 4); enter("Keywords", "water,agua"); eq(VendingMachineDB.keywords, "water,agua")
    local c = O("On"); c.scripts.OnClick(c); eq(VendingMachineDB.on, false); eq(c.checked, false)
    vm("on"); eq(c.checked, true)
end)
test("settings: key capture waits past modifiers, right-click clears", function()
    local k = O("Key"); k.scripts.OnClick(k, "LeftButton"); has(k.text, "Press"); k.scripts.OnKeyDown(k, "LCTRL"); has(k.text, "Press")
    k.scripts.OnKeyDown(k, "F8"); eq(W.key, "CTRL-F8"); eq(rawget(k.scripts, "OnKeyDown"), nil); eq(k.text, "CTRL-F8")
    k.scripts.OnClick(k, "RightButton"); eq(W.key, nil); eq(k.text, "Not set")
end)
test("manners: rude order is held until they say please", function()
    local c = O("Manners"); c.scripts.OnClick(c); eq(c.checked, true); enter("MannersText", "Magic word?")
    W.mana = 1000; W.bags = {}; vm("stock 0"); vm("price 50s")
    whisper("Rex", "please"); local n = #W.sent
    whisper("Rex", "3 water"); eq(last(), "[Vending Machine] Magic word?"); has(vend.text, "Waiting for customers")
    whisper("Rex", "3 water"); eq(last(), "[Vending Machine] Magic word?"); eq(#W.sent, n + 2)
    whisper("Rex", "ugh, PLZ"); has(last(), "3 stacks"); has(vend.text, "Conjure water for Rex (0/3)")
    whisper("Rex", "2 water"); has(last(), "2 stacks"); whisper("Rex", "cancel")
end)
test("manners: polite orders and price questions go straight through", function()
    whisper("Sue", "2 water pls"); has(last(), "2 stacks"); whisper("Sue", "cancel")
    whisper("Tim", "water price"); has(last(), "50s per stack"); whisper("Tim", "cancel")
end)
test("manners: cancel and timeout forget the held order", function()
    whisper("Uma", "water"); whisper("Uma", "cancel"); has(last(), "cancelled")
    local n = #W.sent; whisper("Uma", "please"); eq(#W.sent, n)
    whisper("Vic", "water"); n = #W.sent; W.now = W.now + 700; whisper("Vic", "please"); eq(#W.sent, n)
end)
test("manners: off means no telling off", function() vm("manners off"); whisper("Wes", "1 water"); has(last(), "1 stack"); whisper("Wes", "cancel") end)
local KEYS = { water = "water,h2o", food = "food,bread", portal = "port,tele" }
local function parse(m) return ns.ParseWhisper(m, KEYS) end
local function row(i) local r = widgets["VendingMachineRow" .. i]; return r.shown and r end
-- A card in the queue as text: "Ugg: 1 water + Ironforge".
local function card(i)
    local r, parts = row(i), {}
    for _, good in ipairs(ns.GOOD_LIST) do if r.icons[good].shown then parts[#parts + 1] = r.icons[good].count.text .. " " .. good end end
    if r.icons.portal.shown then parts[#parts + 1] = r.order.city.name end
    return r.name.text .. ": " .. table.concat(parts, " + ")
end
local function reset() W.locked, W.combat, W.target, W.units, W.near = nil, nil, nil, {}, {}; W.tradeItems = {}; W.cursor = nil; fire("TRADE_CLOSED"); VendingMachineDB.free, VendingMachineDB.expire, VendingMachineDB.sellFood, VendingMachineDB.manners = false, true, true, false; VendingMachineDB.noRunes = nil
    for _ = 1, 20 do local r = row(1); if not r or not r.order then break end r.remove.scripts.OnClick(r.remove, "RightButton") end
    W.mana = 1000; W.bags = {}; W.runes = 5; W.group = {}; W.invites = {}; W.gold = 0; W.npc = nil; vm("stock 0"); vm("price 50s"); vm("foodprice 50s"); vm("portalprice 1g"); vm("on") end
test("chat: your example, then a bare number", function()
    reset(); whisper("Ann", "can u make me water"); has(last(), "[Vending Machine] That will be 50s per stack of 20. How many stacks would you like? (1-24)")
    has(vend.text, "Waiting for customers"); whisper("Ann", "2 pls"); has(last(), "Got it: 2 stacks"); has(last(), "You're next!"); has(vend.text, "Conjure water for Ann (0/2)")
end)
test("chat: thanks, small talk and other machines are ignored", function()
    reset(); local n = #W.sent; whisper("Ben", "thanks for the water!"); whisper("Ben", "that's important support"); whisper("Ben", "[Vending Machine] water?"); eq(#W.sent, n)
end)
test("chat: repeats a question once, then stops", function()
    reset(); whisper("Cam", "water?"); local n = #W.sent; whisper("Cam", "hmm"); eq(#W.sent, n + 1); whisper("Cam", "let me think"); eq(#W.sent, n + 1)
    whisper("Cam", "three"); has(last(), "3 stacks"); whisper("Cam", "is my water ready"); has(last(), "in the queue")
end)
test("chat: price with an amount asks before queueing", function()
    reset(); whisper("Dan", "how much for 3 water"); has(last(), "1g 50s for 3 stacks"); eq(row(1), false); whisper("Dan", "yes"); has(last(), "Got it: 3 stacks")
    whisper("Dax", "how much for 3 water"); whisper("Dax", "no thanks"); has(last(), "No problem"); eq(row(2), false)
end)
test("in stock: one message saying it's ready, not 'you're next'", function()
    reset(); W.bags = { { itemID = 8079, stackCount = 20 }, { itemID = 8079, stackCount = 20 } }
    local n = #W.sent; whisper("Amy", "2 water"); tick(); tick(); eq(#W.sent, n + 1)
    has(last(), "Your water is ready: 2 stacks of 20. Come trade me 1g."); assert(not last():find("next")); has(vend.text, "Trade Amy")
end)
test("not in stock: says it's being made, then one ready message", function()
    reset(); local n = #W.sent; whisper("Amy", "1 water"); has(last(), "making it now"); produce(); tick(); eq(#W.sent, n + 2); has(last(), "ready")
end)
test("portal at the front: one message", function()
    reset(); local n = #W.sent; whisper("Amy", "port sw"); tick(); eq(#W.sent, n + 1); eq(#W.invites, 1); has(last(), "Accept my group invite and come trade me"); assert(not last():find("your turn"))
    whisper("Bob", "port sw"); has(last(), "1 order is ahead"); whisper("Amy", "cancel"); tick(); eq(W.sent[#W.sent][1], "Bob"); has(last(), "It's your turn! Accept my group invite")   -- Bob did wait
end)
local function loadAll() tick(2); for _ = 1, 6 do if vend.text:find("Load ") then click() end tick(2) end end
test("surname, tip: loads what was ordered and clears the order", function()
    reset(); W.surnames.Tia = "Jones"; W.bags = {}; for i = 1, 6 do W.bags[i] = { itemID = 8079, stackCount = 20 } end
    whisper("Tia", "2 water"); W.targets.Tia = "Tia"; click(); eq(W.npc, "Tia"); W.gold = 25000; loadAll()
    has(vend.text, "Accept 2g 50s from Tia"); local c = 0; for _ in pairs(W.tradeItems) do c = c + 1 end; eq(c, 2)
    click(); finish(); has(last(), "Thanks"); eq(row(1), false)
end)
local function stockedTrade(name)
    reset(); W.bags = { { itemID = 8079, stackCount = 20 } }; whisper(name, "1 water"); W.npc = name; fire("TRADE_SHOW"); W.gold = 6000; loadAll()
end
test("accepting with the game's own button also clears the order", function()
    stockedTrade("Ugo"); fire("TRADE_ACCEPT_UPDATE", 1, 0); fire("TRADE_ACCEPT_UPDATE", 1, 1)
    W.bags = {}; W.tradeItems = {}; W.gold = 0; fire("TRADE_MONEY_CHANGED"); finish(); eq(row(1), false)
end)
test("no completion message: the gold arriving clears the order", function()
    stockedTrade("Vee"); click(); W.tradeItems = {}; W.gold = 0; fire("TRADE_CLOSED"); fire("TRADE_CLOSED"); assert(row(1)); W.money = W.money + 6000; tick(); eq(row(1), false); has(last(), "Thanks")
end)
test("cancelled trade plus gold found later keeps the order", function()
    stockedTrade("Wim"); click(); abort(); tick(5); W.money = W.money + 99999; tick(); assert(row(1), "order lost")
end)
test("level comes from the game, without asking", function()
    reset(); W.levels.Xia = 30; whisper("Xia", "water"); assert(not last():find("level")); whisper("Xia", "2"); has(last(), "Conjured Spring Water"); eq(vend.attr.spell, 6127)
end)
test("level that arrives late still corrects the water", function()
    reset(); whisper("Yan", "1 water"); eq(vend.attr.spell, 10140); W.levels.Yan = 30; tick(); eq(vend.attr.spell, 6127)
end)
local function stock(n) W.bags = {}; for i = 1, n do W.bags[i] = { itemID = 8079, stackCount = 20 } end end
local function sell(name, gold) W.npc = name; fire("TRADE_SHOW"); W.gold = gold; loadAll() end
test("numbers are stacks, never bottles", function()
    eq(parse("10").stacks, 10); eq(parse("20 water").items.water, 20)
    reset(); whisper("Zed", "water"); whisper("Zed", "40"); has(last(), "1 to 24 stacks of 20"); eq(row(1), false)
    whisper("Zed", "0"); has(last(), "1 to 24 stacks of 20"); whisper("Zed", "10"); has(last(), "Got it: 10 stacks"); has(last(), "5g"); has(last(), "2 trades"); has(vend.text, "(0/6)")
end)
test("8 stacks, paid per trade", function()
    reset(); stock(8); whisper("Abe", "8 water"); has(last(), "the first 6 of 8 stacks of 20. Come trade me 3g.")
    sell("Abe", 30000); has(vend.text, "Accept 3g"); click(); finish(); local n = #W.sent; tick(2); tick(2)
    eq(#W.sent, n + 1); has(last(), "next 2 stacks are ready. Trade me again 1g."); has(card(1), "2 water")
    sell("Abe", 9999); has(vend.text, "Offered"); W.gold = 10000; tick(); has(vend.text, "Accept 1g"); click(); finish(); eq(row(1), false); has(last(), "Thanks")
end)
test("8 stacks, all paid up front", function()
    reset(); stock(6); whisper("Bea", "8 water"); sell("Bea", 40000); click(); finish(); tick(2)
    has(last(), "2 stacks to go"); has(row(1).price.text, "paid"); whisper("Bea", "cancel"); has(last(), "already paid")
    W.now = W.now + 900; tick(); assert(row(1), "paid order expired"); produce(); has(last(), "it's already paid")
    sell("Bea", 0); has(vend.text, "Accept"); click(); finish(); eq(row(1), false)
end)
test("x tells the buyer, right-click x stays quiet", function()
    reset(); stock(1); whisper("Cid", "1 water"); row(1).remove.scripts.OnClick(nil, "LeftButton"); eq(W.sent[#W.sent][1], "Cid"); has(last(), "cancel your order for 1 stack of water")
    whisper("Cid", "1 water"); local n = #W.sent; row(1).remove.scripts.OnClick(nil, "RightButton"); eq(#W.sent, n); eq(row(1), false)
end)
test("x on a paid order mentions their gold", function()
    reset(); whisper("Deb", "port sw"); W.npc = "Deb"; fire("TRADE_SHOW"); W.gold = 10000; tick(); click(); finish()
    row(1).remove.scripts.OnClick(nil, "LeftButton"); has(last(), "I still have your 1g")
end)
test("layers: inv invites people with an order, and only them", function()
    reset(); stock(1); whisper("Ewa", "1 water"); has(last(), "Whisper \"inv\""); whisper("Ewa", "inv pls"); eq(W.invites[1], "Ewa"); has(last(), "join my layer")
    local n = #W.sent; whisper("Fin", "inv"); eq(#W.invites, 1); eq(#W.sent, n)
    W.group.Ewa = true; whisper("Ewa", "different layer?"); eq(#W.invites, 1); has(last(), "already in my group")
    sell("Ewa", 5000); click(); finish(); has(last(), "enjoy your water!"); assert(not last():find("leave"))
end)
test("layers: Inv button", function() reset(); whisper("Gus", "1 water"); row(1).invite.scripts.OnClick(); eq(W.invites[1], "Gus") end)
test("amounts per item, however they write it", function()
    local function is(m, w, f) local i = parse(m).items; if i.water ~= w or i.food ~= f then error(m .. " -> " .. tostring(i.water) .. "/" .. tostring(i.food)) end end
    is("2 water and 3 food pls", 2, 3); is("water x2 food x3", 2, 3); is("food 3, water 2", 2, 3); is("3 bread 2 h2o", 2, 3)
    is("food and water", false, false); is("2 stacks of food and water", 2, 2); is("water and food, 2 each", 2, 2)
    is("2 water and food", 2, 2); is("a stack of food", nil, 1); is("4 water", 4, nil)
end)
test("food on its own", function()
    reset(); W.bags[16] = { itemID = 8079, stackCount = 5 }; whisper("Ada", "got any food?"); has(last(), "That will be 50s per stack of 20. How many"); whisper("Ada", "1"); has(last(), "Conjured Cinnamon Roll")
    has(vend.text, "Conjure food for Ada (0/1)"); eq(vend.attr.spell, 28612); produce(); has(last(), "Your food is ready: 1 stack of 20"); sell("Ada", 5000); has(vend.text, "Accept 50s"); click(); finish(); has(last(), "enjoy your food"); eq(row(1), false)
end)
test("water + food: one question, one trade", function()
    reset(); whisper("Bo", "food and water please"); has(last(), "Water is 50s and food is 50s per stack of 20. How many stacks of each would you like? (1-24 in total)")
    whisper("Bo", "2"); has(last(), "2 stacks of water and 2 stacks of food (20 each) for 2g"); has(card(1), "2 water + 2 food")
    produce(); has(last(), "Your water and food are ready"); sell("Bo", 20000); local n = 0; for _ in pairs(W.tradeItems) do n = n + 1 end; eq(n, 4)
    has(vend.text, "Accept 2g"); click(); finish(); has(last(), "enjoy your water and food"); eq(row(1), false)
end)
test("uneven mix: each at its own price", function() reset(); whisper("Cy", "3 water 1 food"); has(last(), "for 2g"); end)
test("the old water + food price is gone, also from saved settings and old ads", function()
    eq(VendingMachineDB.comboPrice, nil); VendingMachineDB.sellCombo, VendingMachineDB.comboPrice = true, 100; fire("ADDON_LOADED", "VendingMachine"); eq(VendingMachineDB.sellCombo, nil); eq(VendingMachineDB.comboPrice, nil)
    reset(); local n, ad = #W.sent, VendingMachineDB.adText; whisper("Di", "1 combo"); eq(#W.sent, n); VendingMachineDB.adText = "Both {combo}"; eq(ns.AdText(), "Both 1g"); VendingMachineDB.adText = ad; eq(widgets.VendingMachineOptionsCombo, nil)
end)
test("big mixed order adds up over its trades", function()
    reset(); W.bags = {}; for i = 1, 5 do W.bags[i] = { itemID = 8079, stackCount = 20 }; W.bags[i + 5] = { itemID = 22895, stackCount = 20 } end
    whisper("Ed", "5 water 5 food"); has(last(), "first 6 of 10"); has(last(), "trade me 3g"); sell("Ed", 30000); click(); finish(); tick(2); tick(2)
    has(last(), "next 4 stacks are ready. Trade me again 2g."); sell("Ed", 20000); click(); finish(); eq(row(1), false)
end)
test("adding food to a water order", function()
    reset(); whisper("Flo", "2 water"); whisper("Flo", "and food?"); has(last(), "How many stacks"); whisper("Flo", "1"); has(card(1), "2 water + 1 food"); eq(row(2), false)
end)
test("only one of the two for sale", function()
    reset(); vm("food"); whisper("Gia", "2 water 2 food"); has(last(), "not selling food"); has(last(), "2 stacks of Conjured Crystal Water"); vm("food")
end)
test("guild members: free when switched on, strangers still pay", function()
    reset(); W.guild.Hal = true; whisper("Hal", "1 water"); has(last(), "for 50s"); reset(); vm("guildfree"); stock(1)
    whisper("Hal", "water"); has(last(), "That's free for guild members. How many"); whisper("Hal", "1"); has(last(), "it's free"); sell("Hal", 0); has(vend.text, "Accept free"); click(); finish(); eq(row(1), false)
    whisper("Hal", "port sw"); eq(W.invites[1], "Hal"); has(vend.text, "Invite Hal"); whisper("Ike", "water"); has(last(), "50s per stack"); whisper("Ike", "cancel"); vm("guildfree")
end)
test("keywords are separate per category", function()
    reset(); enter("FoodKeywords", "food,muffin"); enter("PortalKeywords", "port,taxi"); local n = #W.sent
    whisper("Jan", "some bread?"); eq(#W.sent, n); whisper("Jan", "muffin?"); has(last(), "How many stacks"); whisper("Jan", "cancel")
    whisper("Kit", "taxi to sw"); has(last(), "Stormwind");
    eq(VendingMachineDB.keywords, "water,agua"); eq(O("FoodPrice").text, "50s");
end)
test("price list shows everything", function() reset(); whisper("Mo", "prices?"); has(last(), "water 50s, food 50s"); has(last(), "Ironforge: 1g") end)
local function say(n, t, channel) W.now = W.now + 6; fire("CHAT_MSG_CHANNEL", t, n, "", channel or "2. Trade - City", n, "", 2, 2, "Trade - City", 0, 1, "G-" .. n) end
test("trade chat: off by default, then answers buyers", function()
    reset(); local n = #W.sent; say("Nia", "WTB port to IF"); eq(#W.sent, n)
    local c = O("AnswerTrade"); c.scripts.OnClick(c); eq(c.checked, true)
    say("Nia", "WTB port to IF"); eq(#W.sent, n + 1); eq(W.sent[#W.sent][1], "Nia"); has(last(), "Saw you in trade chat! I'm in Stormwind City (Trade District). That will be 1g for a portal to Ironforge. Shall I"); eq(row(1), false)
    whisper("Nia", "yes"); has(card(1), "Nia: Ironforge")
    say("Oda", "any mage selling food and water?"); has(last(), "How many stacks of each"); whisper("Oda", "2"); has(card(2), "2 water + 2 food")
end)
test("trade chat: leaves everyone else alone", function()
    reset(); local n = #W.sent
    say("Pia", "WTS ports 1g, free water"); say("Pia", "LFM need tank, port ready"); say("Pia", "LF2M SM port"); say("Pia", "nice weather for water")
    say("Pia", "WTB |cffffffff|Hitem:5996::|h[Elixir of Water Breathing]|h|r"); say("Pia", "wtb port to org"); say("Pia", "wtb port if", "1. General - Stormwind City")
    say("Pia", "wtb port sw"); say("Pia", "wtb port from org to if"); say("Pia", "wtb water in IF"); say("Pia", "if > sw port wtb")
    vm("off"); say("Pia", "wtb port if"); vm("on"); eq(#W.sent, n)
end)
test("trade chat: once per person, no nagging", function()
    reset(); local n = #W.sent; say("Ros", "wtb water"); eq(#W.sent, n + 1); say("Ros", "wtb water"); whisper("Ros", "who are you"); eq(#W.sent, n + 1)
    whisper("Ros", "no thanks"); say("Ros", "wtb water"); eq(#W.sent, n + 2); W.now = W.now + 1800; say("Ros", "wtb water"); eq(#W.sent, n + 3)
end)
test("ad: fills in prices, one per click, once a minute", function()
    reset(); enter("AdText", "Water {water}, ports {portal}: {cities} {oops}"); local b = widgets.VendingMachineAdButton
    local press = function() W.hardware = true; b.scripts.OnClick(b); W.hardware = false end
    press(); eq(#W.ads, 1); eq(W.ads[1][1], 3); eq(W.ads[1][2], "Water 50s, ports 1g: Ironforge {oops}"); has(b.text, "Trade 60")
    press(); eq(#W.ads, 1); W.now = W.now + 61; tick(); eq(b.text, "Trade Ad"); press(); eq(#W.ads, 2)
    W.now = W.now + 61; W.channels[3] = nil; press(); eq(#W.ads, 2); W.channels[3] = "Trade (Local) - Stormwind City"
    vm("adtext " .. ("x"):rep(256)); press(); eq(#W.ads, 2); vm("adtext Water {water}")
end)
test("ad: Trade Ad and Yell Ad are separate", function()
    reset(); W.now = W.now + 61; tick(); W.ads, W.yells = {}, {}; local b, y = widgets.VendingMachineAdButton, widgets.VendingMachineYellButton
    local press = function(w) W.hardware = true; w.scripts.OnClick(w); W.hardware = false end
    eq(b.text, "Trade Ad"); eq(y.text, "Yell Ad"); press(y); eq(#W.yells, 1); eq(#W.ads, 0); eq(b.text, "Trade Ad"); eq(y.text, "Yell 60")
    press(b); eq(#W.ads, 1); eq(W.ads[1][1], 3); eq(W.ads[1][2], W.yells[1]); eq(b.text, "Trade 60"); press(y); eq(#W.yells, 1)
    W.now = W.now + 61; W.channels = { "General - Stormwind City", "Trade", "Trade (Services) - City" }; press(b); eq(#W.ads, 1); eq(b.text, "Trade Ad")   -- never another channel
    W.channels = { "LocalTrade - Stormwind City" }; press(b); eq(#W.ads, 2); eq(W.ads[2][1], 1); W.channels = { "General - Stormwind City", "Trade - City", "Trade (Local) - Stormwind City" }
    W.locked = true; press(y); W.locked = false; eq(#W.yells, 1); press(widgets.VendingMachineOptionsYellAd); eq(#W.yells, 2); W.now = W.now + 61
end)
test("ad: buttons are gray while they count down", function()
    reset(); W.now = W.now + 61; tick(); local b, y = widgets.VendingMachineAdButton, widgets.VendingMachineYellButton; local ob, oy = widgets.VendingMachineOptionsSendAd, widgets.VendingMachineOptionsYellAd
    widgets.VendingMachineOptions.shown = true; tick(); for _, w in ipairs({ b, y, ob, oy }) do eq(w.enabled, true) end
    W.hardware = true; y.scripts.OnClick(y); W.hardware = false; eq(y.enabled, false); eq(oy.enabled, false); eq(oy.text, "Yell 60"); eq(b.enabled, true); eq(ob.enabled, true); eq(ob.text, "Trade Ad")
    tick(59); eq(y.enabled, false); eq(y.text, "Yell 1"); tick(1); eq(y.enabled, true); eq(oy.enabled, true); eq(oy.text, "Yell Ad")
end)
test("ad: Trade Ad is gray where there is no Trade (Local)", function()
    reset(); W.now = W.now + 61; tick(); local b, y, ob = widgets.VendingMachineAdButton, widgets.VendingMachineYellButton, widgets.VendingMachineOptionsSendAd; local old = W.channels; eq(b.enabled, true)
    W.channels = { "General - Mulgore", "Trade - English 41", "LocalDefense - Mulgore" }; tick(); eq(b.enabled, false); eq(ob.enabled, false); eq(b.text, "Trade Ad"); eq(y.enabled, true)
    W.channels = { "General - Mulgore", "Trade (Local)" }; W.disabledChannel = 2; tick(); eq(b.enabled, false); W.disabledChannel = nil; tick(); eq(b.enabled, true); eq(ob.enabled, true); W.channels = old
end)
test("ad: finds Trade (Local) in the real channel list, wherever it is", function()
    reset(); W.ads = {}; W.now = W.now + 61; tick(); local b, old = widgets.VendingMachineAdButton, W.channels
    local press = function() W.hardware = true; b.scripts.OnClick(b); W.hardware = false end
    W.channels = { "General - Thunder Bluff", "Trade - English 41", "LocalDefense - Thunder Bluff", "Trade (Services) - English 41", "Trade (Local) - Thunder Bluff" }
    press(); eq(#W.ads, 1); eq(W.ads[1][1], 5); W.now = W.now + 61
    W.channels = { "Trade (Local) - Orgrimmar", "Trade - Deutsch 7" }; press(); eq(#W.ads, 2); eq(W.ads[2][1], 1); W.now = W.now + 61
    W.channels = old
end)
test("trade chat: buyers in Trade (Local) are answered too", function()
    reset(); local n = #W.sent; vm("answertrade"); local on = VendingMachineDB.answerTrade; if not on then vm("answertrade") end
    say("Zed", "wtb port if", "5. Trade (Local) - Thunder Bluff"); eq(#W.sent, n + 1); say("Zoe", "wtb port if", "4. LocalDefense - Stormwind City"); eq(#W.sent, n + 1); if on then vm("answertrade") end
end)
test("ad: pasted line breaks become spaces", function()
    reset(); enter("AdText", " Water {water}\nPorts {portal}\n\n"); eq(VendingMachineDB.adText, "Water {water} Ports {portal}"); eq(O("AdText").text, "Water {water} Ports {portal}")
end)
test("/vm hide and /vm show", function()
    reset(); local f, q, c = widgets.VendingMachineFrame, widgets.VendingMachineQueue, O("Show"); whisper("Sam", "1 water"); eq(q.shown, true)
    vm("hide"); vm("hide"); eq(f.shown, false); eq(q.shown, false); eq(c.checked, false)
    vm("show"); vm("show"); eq(f.shown, true); eq(q.shown, true); eq(c.checked, true)
    c.scripts.OnClick(c); eq(f.shown, false); c.scripts.OnClick(c); eq(f.shown, true)
    W.combat = true; vm("hide"); eq(f.shown, true); W.combat = false
end)
test("Hide button and minimap button", function()
    reset(); local f, q, b = widgets.VendingMachineFrame, widgets.VendingMachineQueue, widgets.VendingMachineMinimapButton; eq(b.shown, true); whisper("Sam", "1 water")
    widgets.VendingMachineHideButton.scripts.OnClick(); eq(f.shown, false); eq(q.shown, false); eq(VendingMachineDB.hidden, true)
    b.scripts.OnClick(b, "LeftButton"); eq(f.shown, true); eq(q.shown, true); b.scripts.OnClick(b, "LeftButton"); eq(f.shown, false)
    W.combat = true; b.scripts.OnClick(b, "LeftButton"); eq(f.shown, false); W.combat = false; b.scripts.OnClick(b, "LeftButton"); eq(f.shown, true)
    local p = widgets.VendingMachineOptions; local was = p.shown; b.scripts.OnClick(b, "RightButton"); eq(p.shown, not was); eq(f.shown, true); b.scripts.OnClick(b, "RightButton"); eq(p.shown, was)
    b.scripts.OnEnter(b)
end)
test("hidden window: comes back for an order, hides when it's done", function()
    reset(); stock(1); vm("hide"); local f, q, b = widgets.VendingMachineFrame, widgets.VendingMachineQueue, widgets.VendingMachineMinimapButton; tick(); eq(f.shown, false)
    whisper("Pop", "1 water"); eq(f.shown, true); eq(q.shown, true); eq(VendingMachineDB.hidden, true); eq(O("Show").checked, false)
    sell("Pop", 5000); eq(f.shown, true); click(); finish(); tick(); eq(f.shown, false); eq(q.shown, false)
    whisper("Pip", "1 water"); eq(f.shown, true); b.scripts.OnClick(b, "LeftButton"); eq(f.shown, false); tick(5); eq(f.shown, false)   -- hidden by hand stays hidden
    whisper("Pep", "1 water"); eq(f.shown, true); whisper("Pip", "cancel"); eq(f.shown, true); whisper("Pep", "cancel"); eq(f.shown, false)
    W.combat = true; whisper("Pup", "1 water"); eq(f.shown, false); eq(q.shown, false); W.combat = false; tick(); eq(f.shown, true); eq(q.shown, true)
    vm("show"); whisper("Pup", "cancel"); eq(f.shown, true); eq(VendingMachineDB.hidden, false)
end)
test("queue card: class color, waive button and tooltips", function()
    reset(); RAID_CLASS_COLORS = { PRIEST = { r = 0.9, g = 0.8, b = 0.7 } }; W.classes = W.classes or {}; W.classes.Cor = "PRIEST"
    whisper("Cor", "2 water and food"); whisper("Cur", "port sw"); eq(row(1).name.color[1], 0.9); eq(row(2).name.color[1], 1); eq(card(1), "Cor: 2 water + 2 food"); eq(card(2), "Cur: Stormwind")
    local r = row(1); r.scripts.OnEnter(r); eq(GameTooltip.text, "Cor"); r.remove.scripts.OnEnter(r.remove); eq(GameTooltip.text, "Cancel this order")
    r.waive.scripts.OnEnter(r.waive); eq(GameTooltip.text, "Waive the fee"); r.waive.scripts.OnClick(); eq(GameTooltip.text, "Charge them after all"); eq(r.waive.shown, true); r.waive.scripts.OnClick(); eq(r.price.text, "2g")
    vm("charge"); whisper("Cor", "cancel"); whisper("Cur", "cancel"); whisper("Cer", "1 water"); eq(row(1).waive.shown, false); eq(row(1).price.text, ""); vm("charge"); RAID_CLASS_COLORS = nil; W.classes.Cor = nil
end)
test("minimap button can be dragged round the edge", function()
    local b = widgets.VendingMachineMinimapButton; b.scripts.OnDragStart(b); W.mouse = { 1000, 1000 }; b.scripts.OnUpdate(b)
    assert(math.abs(VendingMachineDB.minimapAngle - 90) < 0.01); assert(math.abs(b.point[4]) < 0.01 and math.abs(b.point[5] - 75) < 0.01); b.scripts.OnDragStop(b); eq(b.scripts.OnUpdate, nil)
end)
test("queue: Skip sends that order to the back", function()
    reset(); whisper("Una", "1 water"); eq(row(1).skip.shown, false); whisper("Vic", "port sw"); whisper("Wes", "2 water")
    eq(row(1).skip.shown, true); eq(row(2).skip.shown, true); eq(row(3).skip.shown, false); row(2).skip.scripts.OnClick()
    has(card(1), "Una"); has(card(2), "Wes"); has(card(3), "Vic"); row(1).skip.scripts.OnClick(); has(card(1), "Wes"); has(card(3), "Una")
end)
test("queue: the arrows explain themselves", function()
    reset(); whisper("Una", "1 water"); whisper("Vic", "1 water"); row(2).first.scripts.OnEnter(row(2).first); has(GameTooltip.text, "front"); row(1).skip.scripts.OnEnter(row(1).skip); has(GameTooltip.text, "back")
end)
test("marketing off: no ads, but orders at your prices", function()
    reset(); stock(1); local f, a, y, fr = widgets.VendingMachineFrame, widgets.VendingMachineAdButton, widgets.VendingMachineYellButton, widgets.VendingMachineFreeButton
    eq(VendingMachineDB.marketing, true); eq(a.shown, true); eq(f.height, 122)
    W.combat = true; vm("marketing"); eq(a.shown, true); eq(f.height, 122); W.combat = false; tick(); eq(f.height, 102)
    eq(a.shown, false); eq(y.shown, false); eq(fr.shown, true); eq(ns.IsFree(), false)
    local ads = #(W.ads or {}); W.now = W.now + 61; W.hardware = true; vm("ad"); vm("yellad"); W.hardware = false; eq(#(W.ads or {}), ads); eq(a.enabled, false)
    whisper("Meg", "1 water"); has(last(), "Come trade me 50s"); has(row(1).price.text, "50s"); eq(ns.ShopOffer("Mek", nil, 60).water, 5000); vm("free"); eq(ns.ShopOffer("Mek", nil, 60).water, 0); vm("free")
    local answer = VendingMachineDB.answerTrade; VendingMachineDB.answerTrade = true; local n = #W.sent; say("Moe", "WTB water"); eq(#W.sent, n); vm("marketing"); say("Moe", "WTB water"); eq(#W.sent, n + 1); vm("marketing"); VendingMachineDB.answerTrade = answer; tick()
    vm("charge"); eq(f.height, 84); eq(fr.shown, false); vm("marketing"); eq(f.height, 102); eq(a.shown, true); eq(fr.shown, false); vm("charge"); eq(f.height, 122); eq(fr.shown, true)
end)
test("whisper orders off: only the shop, those in the queue and people we whispered first", function()
    reset(); local c = O("WhisperOrders"); eq(VendingMachineDB.whisperOrders, true); c.scripts.OnClick(c); eq(VendingMachineDB.whisperOrders, false); eq(VendingMachineDB.marketing, true)
    local w = #W.sent; whisper("Mia", "1 water"); whisper("Mia", "price"); eq(#W.sent, w); eq(row(1), false); eq(ns.ShopOffer("Mek", nil, 60).water, 5000)
    ns.ShopOrder({ name = "Mev", level = 60, items = { water = 1, food = 0 }, total = 5000, id = "900" }); has(card(1), "1 water"); has(row(1).price.text, "50s")
    whisper("Mev", "5 water"); has(card(1), "1 water"); whisper("Mev", "how long"); eq(W.sent[#W.sent][1], "Mev"); whisper("Mev", "cancel"); eq(row(1), false)
    local answer = VendingMachineDB.answerTrade; VendingMachineDB.answerTrade = true; w = #W.sent; say("Mox", "WTB water"); eq(#W.sent, w + 1); whisper("Mox", "2"); has(card(1), "2 water"); VendingMachineDB.answerTrade = answer
    c.scripts.OnClick(c); eq(VendingMachineDB.whisperOrders, true); whisper("Mia", "1 water"); has(card(2), "1 water")
end)
test("everything is free: tick box, and the old single setting is split", function()
    if not widgets.VendingMachineOptions.shown then vm("") end; local c = O("Charge"); ns.UpdateOptions(); eq(c.checked, false); c.scripts.OnClick(c); eq(c.checked, true); eq(VendingMachineDB.charge, false); eq(VendingMachineDB.marketing, true); c.scripts.OnClick(c); eq(VendingMachineDB.charge, true)
    VendingMachineDB.charge, VendingMachineDB.marketing = nil, false; fire("ADDON_LOADED", "VendingMachine"); eq(VendingMachineDB.charge, false); eq(VendingMachineDB.marketing, false); vm("charge"); vm("marketing")
end)
test("not for gold: everything is free and nobody hears a price", function()
    reset(); if not widgets.VendingMachineOptions.shown then vm("") end
    whisper("Mfa", "2 water"); has(last(), "for 1g"); vm("charge"); tick(); eq(row(1).price.text, "")
    whisper("Mfb", "water"); eq(last():find("free"), nil); eq(last():find("%d+[gs]%f[%W]"), nil); has(last(), "How many stacks would you like?"); eq(last():find("  "), nil)
    whisper("Mfb", "7"); has(last(), "Got it: 7 stacks"); eq(last():find(" for "), nil); eq(last():find("pay"), nil)
    whisper("Mfc", "price"); has(last(), "It's all free: water, food, portals to"); whisper("Mfd", "how much for 1 water?"); has(last(), "That's free. Shall I put")
    whisper("Mfe", "water and food"); has(last(), "How many stacks of each"); eq(last():find("free"), nil)
    whisper("Mfg", "port"); has(last(), "Where would you like to go"); eq(last():find("free"), nil); whisper("Mfg", "sw"); has(last(), "Got it: a portal to Stormwind. ")
    eq(O("Price").enabled, false); eq(O("Price").text, "50s"); eq(VendingMachineDB.price, 5000)
    vm("charge"); eq(O("Price").enabled, true); whisper("Mfh", "1 water"); has(last(), "for 50s"); vm("")
end)
test("not for gold: free trade and portal, a paid order keeps its place", function()
    reset(); stock(1); vm("charge"); whisper("Mga", "1 water"); has(last(), "Come trade me."); eq(last():find("free"), nil)
    sell("Mga", 0); has(vend.text, "Accept free"); click(); finish(); eq(row(1), false)
    W.group.Mgb = true; whisper("Mgb", "port if"); has(last(), "Come to me for the portal to Ironforge"); has(vend.text, "Ironforge portal for Mgb"); W.group.Mgb = nil; vm("charge")
    reset(); W.lostInvites = true; whisper("Mgc", "port if"); sell("Mgc", 10000); click(); finish(); vm("charge"); has(row(1).price.text, "paid"); W.lostInvites = nil; vm("charge")
end)
test("Help tab", function()
    local h = O("Help"); eq(h.shown, false); eq(O("Sales").shown, true); if not widgets.VendingMachineOptions.shown then vm("") end
    widgets.VendingMachineTabHelp.scripts.OnClick(); eq(h.shown, true); for _, n in ipairs({ "Sales", "Marketing", "Blocked" }) do eq(O(n).shown, false) end
    eq(O("HelpText").height, 11 * (12 + 12 + 18)); local all = ""; for _, s in ipairs(W.strings) do if type(s.text) == "string" then all = all .. "\n" .. s.text end end
    has(all, "Getting started"); has(all, "at most 24 stacks. A trade holds 6"); for c in all:gmatch("/vm (%l+)") do assert(ns.commands[c] or c == "opens" or c == "with", "no command " .. c) end
    widgets.VendingMachineTabSales.scripts.OnClick(); eq(h.shown, false); eq(O("Sales").shown, true)
end)
test("tabs switch pages", function()
    eq(O("Marketing").shown, false); widgets.VendingMachineTabMarketing.scripts.OnClick(); eq(O("Marketing").shown, true); eq(O("Sales").shown, false)
    widgets.VendingMachineTabSales.scripts.OnClick(); eq(O("Sales").shown, true); vm("answertrade")
end)
test("chat: level is kept between messages", function()
    reset(); whisper("Eli", "need water, lvl 30"); whisper("Eli", "2"); has(last(), "Conjured Spring Water")
end)
test("chat: which city", function()
    reset(); local c = function(m) return (parse(m).city or {}).name end
    eq(c("port to sw pls"), "Stormwind"); eq(c("port to if"), "Ironforge"); eq(c("portal IF pls"), "Ironforge"); eq(c("can you port me if you have time"), nil); eq(c("CAN YOU PORT ME IF FREE"), nil)
    whisper("Fay", "can I get a port?"); has(last(), "Where would you like to go: Ironforge?")
    whisper("Fay", "org"); has(last(), "can't open that one"); whisper("Fay", "sw"); has(last(), "trade me 1g for the portal to Stormwind")
end)
test("portal: invite, pay, cast, done", function()
    eq(W.invites[1], "Fay"); assert(not last():find("I'm in")); has(vend.text, "Trade Fay")
    W.targets.Fay = "Fay"; click(); has(vend.text, "Offered 0 of 1g"); W.gold = 9999; tick(); has(vend.text, "Offered")
    W.gold = 10000; tick(); has(vend.text, "Accept 1g from Fay"); click(); finish(); has(last(), "Thanks! Please join my group, or you can't use the portal to Stormwind."); has(vend.text, "Invite Fay")
    whisper("Fay", "cancel"); has(last(), "already paid"); W.now = W.now + 900; tick(); assert(row(1), "paid order expired")
    W.group.Fay = true; tick(); has(vend.text, "Stormwind portal for Fay"); local n = #W.sent; click(); eq(W.opened, "Stormwind"); eq(W.runes, 4); eq(#W.sent, n); eq(row(1), false)
end)
test("portal: someone in our group gets one whisper from order to portal", function()
    reset(); W.runes = 5; whisper("Fia", "port sw"); local n = #W.sent; W.group.Fia = true; tick(); sell("Fia", 10000); click(); finish(); tick(2); has(vend.text, "Stormwind portal for Fia"); click(); tick(2); eq(W.opened, "Stormwind"); eq(row(1), false); eq(#W.sent, n)
end)
W.party, W.maps, W.kicks = {}, {}, {}   -- party[i] = name, maps[name or "player"] = map id
local plainGUID = UnitGUID
function UnitGUID(u) local i = u:match("^party(%d)$"); if i then local n = W.party[tonumber(i)]; return n and "G-" .. n end; return plainGUID(u) end
function UnitIsVisible(u) return W.maps[W.party[tonumber(u:match("%d"))]] == W.maps.player end
C_Map = { GetBestMapForUnit = function(u) return W.maps[u == "player" and u or W.party[tonumber(u:match("%d"))]] end,
    GetMapInfo = function(id) return { name = ({ [1] = "Thunder Bluff", [2] = "Stormwind City", [3] = "Mulgore", [4] = "Eisenschmiede" })[id] } end }
C_PartyInfo.UninviteUnit = function(n) assert(W.hardware, "UninviteUnit without a click"); W.kicks[#W.kicks + 1] = n; if not W.keepThem then W.group[n] = nil end end
local function portalFor(n, city)
    W.mana = 1000; W.kicks, W.maps, W.party = {}, { player = 1, [n] = 1 }, { n }; whisper(n, "port " .. (city or "sw")); W.group[n] = true; tick(); has(vend.text, "portal for " .. n); click(); eq(row(1), false)
end
local function drinks(on) if VendingMachineDB.freeDrinks ~= on then local c = O("FreeDrinks"); c.scripts.OnClick(c) end; eq(VendingMachineDB.freeDrinks, on) end
local function pay(n, gold) W.npc = n; fire("TRADE_SHOW"); W.gold = gold; loadAll() end
local function traded() local n = 0; for _ in pairs(W.tradeItems) do n = n + 1 end; return n end
test("free drinks: one stack for mana users, on top of the portal price", function()
    reset(); drinks(true); W.classes = { Pri = "PRIEST", War = "WARRIOR" }; stock(3); whisper("Pri", "port sw"); pay("Pri", 10000); eq(traded(), 1); has(vend.text, "Accept 1g from Pri"); click(); finish(); has(row(1).price.text, "paid"); eq(full(8079), 2)
    reset(); stock(3); whisper("War", "port sw"); pay("War", 10000); eq(traded(), 0); has(vend.text, "Accept 1g"); abort()
    reset(); stock(3); whisper("Unk", "port sw"); pay("Unk", 10000); eq(traded(), 0); abort()   -- class not known
    drinks(false); reset(); stock(3); whisper("Pri", "port sw"); pay("Pri", 10000); eq(traded(), 0); has(vend.text, "Accept 1g"); abort()
end)
test("free drinks: made on the way, for their level, and never in the way of a sale", function()
    reset(); drinks(true); W.classes = { Pri = "PRIEST" }; W.levels.Pri = 30; whisper("Pri", "port sw"); local n = #W.sent; has(last(), "trade me 1g"); has(vend.text, "Conjure water for Pri (0/1)"); eq(vend.attr.spell, 6127); produce(); has(vend.text, "Trade Pri"); eq(#W.sent, n); eq(full(3772), 1)
    W.npcLevel = 30; pay("Pri", 10000); eq(traded(), 1); has(vend.text, "Accept 1g"); abort(); W.npcLevel = nil
    reset(); W.near.uPri = true; W.units.Pri = "uPri"; whisper("Pri", "port sw"); has(vend.text, "Trade Pri")   -- standing here: no waiting
    W.npcLevel = 30; W.mana = 10; pay("Pri", 10000); has(vend.text, "Accept 1g"); abort(); W.mana = 1000; pay("Pri", 10000); has(vend.text, "Conjure water for Pri"); abort(); W.npcLevel, W.levels.Pri = nil, nil
end)
test("free drinks: taken out stays out, a second stack is not a gift", function()
    reset(); W.classes = { Pri = "PRIEST" }; stock(3); whisper("Pri", "port sw"); pay("Pri", 10000); eq(traded(), 1); W.tradeItems = {}; tick(2); tick(2); eq(traded(), 0); has(vend.text, "Accept 1g"); abort()
    stock(3); W.npc = "Pri"; fire("TRADE_SHOW"); W.tradeItems = { { bag = 1, id = 8079, n = 20 }, { bag = 2, id = 8079, n = 20 } }; W.gold = 10000; tick(); has(vend.text, "Remove other items"); abort(); W.classes = nil; drinks(false)
end)
test("goodbye: removed with a whisper once they are in the other city", function()
    reset(); vm("free"); portalFor("Gia"); local n = #W.sent; tick(5); has(vend.text, "Waiting for customers"); W.maps.Gia = 3; tick(5); has(vend.text, "Waiting for customers"); eq(#W.kicks, 0)   -- wandered off, portal still open
    W.maps.Gia = 2; tick(); has(vend.text, "Remove Gia from group"); eq(#W.kicks, 0); eq(#W.sent, n); click(); eq(W.kicks[1], "Gia"); eq(#W.sent, n + 1); eq(W.sent[#W.sent][1], "Gia"); has(last(), "Safe travels!"); has(vend.text, "Waiting for customers"); tick(9); eq(#W.sent, n + 1)
end)
test("goodbye: rides along with the next portal, and other languages work once the portal is gone", function()
    reset(); vm("free"); portalFor("Gia"); W.mana = 1000; whisper("Hub", "port sw"); W.party[2] = "Hub"; W.group.Hub = true; W.maps.Hub = 1; W.maps.Gia = 2; tick(); has(vend.text, "Stormwind portal for Hub"); click(); eq(W.kicks[1], "Gia"); eq(#W.kicks, 1); has(last(), "Safe travels!")
    W.maps.Hub = 4; tick(5); has(vend.text, "Waiting"); tick(75); has(vend.text, "Remove Hub")
end)
test("goodbye: not for friends, buyers with another order, those who left, or without being leader", function()
    reset(); vm("free"); W.group.Ivo = true; portalFor("Ivo"); W.maps.Ivo = 2; tick(); has(vend.text, "Waiting")
    portalFor("Jill"); W.follower = true; W.maps.Jill = 2; tick(); has(vend.text, "Waiting"); W.follower = nil; whisper("Jill", "1 water"); tick(); assert(not vend.text:find("Remove")); whisper("Jill", "cancel"); tick(); has(vend.text, "Remove Jill"); W.group.Jill = nil; tick(); has(vend.text, "Waiting"); eq(#W.kicks, 0)
end)
test("goodbye: tells us when the game did not remove them", function()
    reset(); vm("free"); W.keepThem = true; portalFor("Kit"); W.maps.Kit = 2; tick(); click(); eq(#W.kicks, 1); local n = #W.sent; tick(5); tick(5); eq(#W.sent, n); eq(#W.kicks, 1); has(vend.text, "Waiting"); W.keepThem = nil; W.party, W.maps = {}, {}; vm("free")
end)
test("invite: the next buyer is invited while the last one is still in the group", function()
    reset(); vm("portalprice free"); W.group.Old = true; whisper("Ned", "port if"); eq(#W.invites, 1); eq(W.invites[1], "Ned"); has(last(), "Accept my group invite")
    whisper("Ned", "how long?"); eq(#W.invites, 2); has(last(), "Accept my group invite")   -- asking again invites again
end)
test("invite: not promised when we are not the leader, and sent once we are", function()
    reset(); W.group.Old = true; W.follower = true; whisper("Ned", "port if"); eq(#W.invites, 0); assert(not last():find("Accept my")); has(last(), "I'll send you a group invite shortly")
    tick(); tick(); eq(#W.invites, 0); whisper("Ned", "inv"); has(last(), "as soon as I can"); W.follower = nil; tick(); eq(#W.invites, 1); eq(W.invites[1], "Ned"); tick(5); tick(5); eq(#W.invites, 1)
end)
test("invite: waits for room in a full group", function()
    reset(); for _, n in ipairs({ "A", "B", "C", "D" }) do W.group[n] = true end; whisper("Ned", "port if"); eq(#W.invites, 0); W.group.A = nil; tick(); eq(#W.invites, 1)
end)
test("invite: a lost invite is tried once more", function()
    reset(); W.lostInvites = true; whisper("Ned", "port if"); eq(#W.invites, 1); tick(2); eq(#W.invites, 1); tick(2); eq(#W.invites, 2); tick(4); tick(4); tick(4); eq(#W.invites, 2); W.lostInvites = nil
end)
test("portal: free portals skip the trade", function()
    reset(); vm("portalprice free"); whisper("Gil", "portal to ironforge"); has(vend.text, "Invite Gil"); W.group.Gil = true; tick(); has(vend.text, "Ironforge portal"); click(); eq(row(1), false)
end)
test("portal: refuses when the last rune is promised", function()
    reset(); W.runes = 1; whisper("Hao", "port sw"); whisper("Ivy", "port sw"); has(last(), "out of portal runes"); eq(row(2), false)
end)
test("queue: mixed orders in order, with positions", function()
    reset(); whisper("Jo", "1 water"); whisper("Kai", "port to sw"); has(last(), "1 order is ahead"); whisper("Lia", "2 water"); has(last(), "2 orders are ahead")
    has(card(1), "Jo: 1 water"); has(card(2), "Kai: Stormwind"); has(card(3), "Lia: 2 water")
    whisper("Lia", "how long?"); has(last(), "2 orders are ahead")
end)
test("queue: First, Skip and x", function()
    local r = row(3); r.first.scripts.OnClick(); has(card(1), "Lia"); eq(W.sent[#W.sent][1], "Lia"); has(last(), "up next")
    row(1).remove.scripts.OnClick(nil, "LeftButton"); has(last(), "cancel your order for 2 stacks of water"); eq(W.sent[#W.sent - (last():find("cancel") and 0 or 1)][1], "Lia"); has(card(1), "Jo"); eq(row(3), false)
end)
test("queue: no-shows lose their spot after five minutes", function()
    reset(); whisper("Max", "port sw"); whisper("Ned", "port sw"); W.now = W.now + 301; W.tick(); has(card(1), "Ned"); eq(row(2), false)
end)
test("queue: someone further back can trade early", function()
    reset(); whisper("Oz", "1 water"); whisper("Pam", "port sw"); W.npc = "Pam"; fire("TRADE_SHOW"); W.gold = 10000; tick(); has(vend.text, "Accept 1g from Pam"); click(); finish()
    has(card(1), "Pam"); has(row(1).price.text, "paid")
end)
W.footer = function() for _, s in ipairs(W.strings) do if s.text and s.text:find("in queue, earned") then return s.text end end end
local function party(n, t) local f = W.filters.CHAT_MSG_PARTY; local a, m = f(nil, "CHAT_MSG_PARTY", t, n, "", "", n, "", 0, 0, "", 0, 1, "G-" .. n); eq(a, false); return m end
local function clickLink(m, i) local links = {}; for l in m:gmatch("|H(addon:.-)|h") do links[#links + 1] = l end; W.hooks.SetItemRef(links[i or 1], "", "LeftButton") end
test("water 4 and water 3 please", function()
    reset(); whisper("Ad", "water 4"); has(last(), "Got it: 4 stacks"); whisper("Be", "water 3 please"); has(last(), "Got it: 3 stacks"); whisper("Ce", "Water 2 food 1 pls"); has(last(), "2 stacks of water and 1 stack of food")
end)
test("group chat: every click adds one free stack, without a whisper", function()
    reset(); local m = party("Ugg", "some Water pls"); has(m, "some |cff69ccf0|Haddon:VendingMachine:G-Ugg:Ugg:partywater:|h[Water]|h|r pls"); eq(row(1), false)
    local n = #W.sent; clickLink(m); has(card(1), "Ugg: 1 water"); has(row(1).price.text, "free"); clickLink(m); tick(); clickLink(m); has(card(1), "Ugg: 3 water"); tick(2); tick(5); tick(400); eq(#W.sent, n)
    assert(row(1), "never runs out of time"); for _ = 1, 30 do clickLink(m) end; has(card(1), "Ugg: 24 water"); local r = row(1); r.remove.scripts.OnClick(r.remove, "LeftButton"); eq(row(1), false); eq(#W.sent, n)
end)
test("group chat: handed over for free, start to finish without a whisper", function()
    for _, e in ipairs({ true, false }) do
        reset(); VendingMachineDB.expire = e; stock(1); W.group.Uli = true; W.targets.Uli = "Uli"; local n = #W.sent; clickLink(party("Uli", "water")); tick(2); has(vend.text, "Trade Uli"); sell("Uli", 0); has(vend.text, "Accept"); click(); finish(); tick(5); eq(row(1), false); eq(#W.sent, n)
    end
    VendingMachineDB.expire = true
end)
test("group chat: a free portal, no whisper; no city means we ask ourselves", function()
    reset(); W.group.Uli = true; local n = #W.sent; clickLink(party("Uli", "port pls")); eq(row(1), false); clickLink(party("Uli", "port to if")); has(card(1), "Uli: Ironforge"); has(row(1).price.text, "free"); has(vend.text, "Ironforge portal for Uli"); click(); eq(W.opened, "Ironforge"); tick(3); eq(row(1), false); eq(#W.sent, n)
end)
test("group chat: whispering customers keep their price and whispers, and quiet ones who whisper get answers", function()
    reset(); stock(1); whisper("Ulm", "1 water"); clickLink(party("Ulm", "water")); has(row(1).price.text, "1g"); local n = #W.sent; tick(3); eq(#W.sent, n); produce(); assert(#W.sent > n)
    reset(); clickLink(party("Uno", "water")); n = #W.sent; whisper("Uno", "2 water"); eq(#W.sent, n + 1); has(last(), "Got it")
end)
test("group chat: each keyword does its own thing", function()
    reset(); local m = party("Vik", "food and water? also port to if"); clickLink(m, 1); has(card(1), "Vik: 1 food"); clickLink(m, 2); has(card(1), "1 water + 1 food")
    clickLink(m, 3); has(card(2), "Vik: Ironforge"); clickLink(m, 3); eq(row(3), false); clickLink(party("Vik", "water!")); has(card(1), "2 water + 1 food")
end)
test("group chat: links, chatter, own lines, secrets and off are left alone", function()
    reset(); eq(party("Wes", "hello there"), nil); eq(party("Wes", "|cffffffff|Hitem:5996::|h[Elixir of Water Breathing]|h|r"), nil)
    has(party("Wes", "|cffffffff|Hitem:1::|h[Water Thing]|h|r or water"), "|h[Water Thing]|h|r or |cff69ccf0|Haddon")
    issecretvalue = function(v) return v == "2 water" end; eq(party("Wes", "2 water"), nil); issecretvalue = nil
    vm("off"); eq(party("Wes", "2 water"), nil); vm("on"); vm("grouplinks"); eq(party("Wes", "2 water"), nil); vm("grouplinks"); assert(party("Wes", "2 water"))
end)
local function trades(n, t, ch) local f = W.filters.CHAT_MSG_CHANNEL; local a, m = f(nil, "CHAT_MSG_CHANNEL", t, n, "", ch or "5. Trade (Local) - Thunder Bluff", n, "", 2, 5, "Trade (Local)", 0, 1, "G-" .. n); eq(a, false); return m end
test("trade links: click whispers the price and invites", function()
    reset(); local n = #W.sent; local m = trades("Uma", "WTB port to IF pls"); has(m, "WTB |cff69ccf0|Haddon:VendingMachine:G-Uma:Uma:trade:Ironforge|h[port]|h|r to IF"); eq(#W.sent, n); eq(#W.invites, 0)
    clickLink(m); eq(#W.sent, n + 1); eq(W.sent[#W.sent][1], "Uma"); has(last(), "Saw you in trade chat! Accept my group invite and come trade me 1g for the portal to Ironforge"); eq(#W.invites, 1); eq(W.invites[1], "Uma"); has(card(1), "Uma: Ironforge")
    clickLink(m); eq(#W.sent, n + 1); eq(#W.invites, 2); eq(row(2), false)   -- again: only a new invite
end)
test("clicked, but in another group: no place in the queue, a useful whisper, and inv works later", function()
    reset(); W.busy = { Uma = true }; local n = #W.sent; clickLink(trades("Uma", "WTB port to IF pls")); eq(#W.invites, 1); eq(row(1), false); eq(#W.sent, n + 1)
    has(last(), "Saw you in trade chat! A portal to Ironforge is 1g. You're in a group already, so leave it and whisper me \"inv\", or invite me to yours."); tick(5); tick(5); eq(#W.sent, n + 1); eq(row(1), false)
    whisper("Uma", "ok inv"); has(card(1), "Uma: Ironforge"); has(W.sent[#W.sent - 1][2], "You're still in another group"); whisper("Uma", "inv"); has(W.sent[#W.sent - 1][2], "You're still in another group"); W.busy = nil; whisper("Uma", "inv"); has(last(), "Invite sent!"); eq(W.invites[#W.invites], "Uma")
    reset(); W.busy = { Uno = true }; clickLink(trades("Uno", "port anyone?")); has(last(), "A portal is 1g."); W.busy = nil; whisper("Uno", "inv"); has(last(), "Where would you like to go")
end)
test("clicked, but in another group: we join theirs", function()
    reset(); W.busy = { Ursa = true, Ulla = true }; clickLink(trades("Ursa", "WTB port to IF pls")); local n, i = #W.sent, #W.invites; tick(2); eq(row(1), false)
    W.group.Ursa = true; W.follower = true; tick(); tick(); has(card(1), "Ursa: Ironforge"); eq(#W.sent, n + 1); has(last(), "Come trade me 1g for the portal to Ironforge"); eq(#W.invites, i)
    reset(); W.busy = { Ulla = true }; clickLink(trades("Ulla", "port anyone?")); W.group.Ulla = true; W.follower = true; n = #W.sent; tick(); tick(); eq(#W.sent, n + 1); has(last(), "Where would you like to go"); whisper("Ulla", "if"); has(card(1), "Ulla: Ironforge")
    W.busy = nil; W.follower = nil; W.group.Ursa = nil; W.group.Ulla = nil
end)
test("clicked, never answered: removed without a whisper", function()
    reset(); W.busy = nil; local x = function() local r = row(1); r.remove.scripts.OnClick(r.remove, "LeftButton") end
    clickLink(trades("Uma", "WTB port to IF pls")); local n = #W.sent; x(); eq(#W.sent, n); eq(row(1), false)
    clickLink(trades("Uma", "WTB port to IF pls")); n = #W.sent; tick(200); tick(200); eq(row(1), false); eq(#W.sent, n)   -- ran out of time
    clickLink(trades("Uma", "WTB port to IF pls")); whisper("Uma", "omw"); n = #W.sent; x(); eq(#W.sent, n + 1); has(last(), "had to cancel")   -- answered
    clickLink(trades("Uma", "WTB port to IF pls")); W.group.Uma = true; tick(); n = #W.sent; x(); eq(#W.sent, n + 1); has(last(), "had to cancel"); W.group.Uma = nil   -- joined
    clickLink(trades("Uma", "WTB port to IF pls")); n = #W.sent; fire("CHAT_MSG_SYSTEM", "Uma declines your group invitation."); eq(row(1), false); eq(#W.sent, n)
    whisper("Ulf", "port if"); n = #W.sent; fire("CHAT_MSG_SYSTEM", "Ulf declines your group invitation."); assert(row(1), "asked for it themselves"); whisper("Ulf", "cancel")
end)
test("clicked, and the game says nothing: carries on after a moment", function()
    reset(); W.lostInvites = true; local n = #W.sent; clickLink(trades("Uma", "WTB port to IF pls")); clickLink(trades("Uma", "WTB port to IF pls")); eq(#W.sent, n); eq(#W.invites, 1); tick(1); eq(#W.sent, n); tick(1); eq(#W.sent, n + 1); has(last(), "Accept my group invite and come trade me 1g"); eq(#W.invites, 1); tick(2); eq(#W.invites, 2); W.lostInvites = nil
end)
test("trade links: no city named, or others are waiting", function()
    reset(); clickLink(trades("Ula", "any mage selling a port?")); has(last(), "I've sent you a group invite. That will be 1g for a portal. Where would you like to go"); eq(#W.invites, 1); eq(row(1), false)
    W.group.Ula = true; whisper("Ula", "if"); has(last(), "Come trade me 1g for the portal to Ironforge"); eq(#W.invites, 1)
    clickLink(trades("Una", "need port to sw")); has(last(), "I've sent you a group invite. Got it: a portal to Stormwind for 1g"); eq(#W.invites, 2); eq(W.invites[2], "Una"); has(card(2), "Una: Stormwind")
end)
test("trade links: can not invite, or out of runes", function()
    reset(); W.group.Old = true; W.follower = true; clickLink(trades("Ure", "port?")); eq(#W.invites, 0); assert(not last():find("invite")); has(last(), "Where would you like")
    clickLink(trades("Uri", "port if")); eq(#W.invites, 0); has(last(), "shortly"); W.follower = nil; tick(); eq(W.invites[1], "Uri")
    reset(); W.runes = 0; local n = #W.sent; clickLink(trades("Uwe", "port if")); eq(#W.sent, n); eq(#W.invites, 0)
end)
test("trade links: only portals, buyers, trade channels and cities we know", function()
    reset(); eq(trades("Udo", "WTB water"), nil); eq(trades("Udo", "WTS ports 1g"), nil); eq(trades("Udo", "wtb port to org"), nil); eq(trades("Udo", "wtb port if", "3. LocalDefense - Thunder Bluff"), nil)
    local m = trades("Udo", "wtb water and port"); has(m, "wtb water and |cff69ccf0"); vm("portals"); eq(trades("Udo", "wtb port if"), nil); vm("portals"); vm("off"); eq(trades("Udo", "wtb port if"), nil); vm("on"); vm("grouplinks"); eq(trades("Udo", "wtb port if"), nil); vm("grouplinks")
end)
local function yells(n, t) local f = W.filters.CHAT_MSG_YELL; local a, m = f(nil, "CHAT_MSG_YELL", t, n, "Common", "", n, "", 0, 0, "", 0, 1, "G-" .. n); eq(a, false); return m end
test("ad: the default starts with [Vending Machine], and fits in a message", function()
    eq(ns.DEFAULTS.adText:sub(1, 25), "[Vending Machine] Water {"); reset(); local ad = ns.DEFAULTS.adText
    local old = VendingMachineDB.adText; VendingMachineDB.adText = ad; assert(#ns.AdText() <= 255); VendingMachineDB.adText = old
end)
test("general chat: portals, water and food are clickable", function()
    local G = "1. General - Thunder Bluff"; reset(); stock(1); clickLink(trades("Gwen", "port to if pls", G)); eq(W.sent[#W.sent][1], "Gwen"); has(last(), "Saw you in General chat! Accept my group invite and come trade me 1g for the portal to Ironforge"); eq(W.invites[1], "Gwen")
    whisper("Gwen", "cancel"); clickLink(trades("Gus", "any mage with water?", G)); has(card(1), "Gus: 1 water"); eq(trades("Gus", "wtb water"), nil); eq(trades("Gus", "WTS portals", G), nil); eq(trades("Gus", "general question", G), nil)
end)
test("links: only the exact keywords, whoever says them", function()
    reset(); local old = VendingMachineDB.portalKeywords; VendingMachineDB.portalKeywords = "port, portal, tele"
    eq(yells("Sel", "Portals 50s! ports and teleports, waters"), nil); has(yells("Sel", "WTS Portal 50s"), "WTS |cff69ccf0"); has(yells("Sel", "WTS Portal 50s"), "[Portal]|h|r 50s")
    local m = yells("Sel", "portals, portal, (port) port!"); local _, n = m:gsub("|Haddon", ""); eq(n, 3); has(m, "portals, |cff"); eq(party("Pat", "waters"), nil); assert(party("Pat", "water, pls"))
    VendingMachineDB.portalKeywords = "port, portals"; has(yells("Sel", "cheap portals"), "[portals]"); VendingMachineDB.portalKeywords = old
end)
test("location: only for trade channels that other cities share", function()
    reset(); stock(1); local n = #W.sent; clickLink(trades("Ann", "wtb port if")); clickLink(yells("Bo", "need water")); tick(2); whisper("Cy", "1 water"); whisper("Cy", "how long?"); whisper("Bo", "inv"); assert(#W.sent >= n + 4)
    for i = n + 1, #W.sent do assert(not W.sent[i][2]:find("I'm in "), W.sent[i][2]) end
    whisper("Ann", "cancel"); whisper("Bo", "cancel"); whisper("Cy", "cancel"); clickLink(trades("Di", "wtb port if", "2. Trade - English 41")); has(last(), "Saw you in trade chat! I'm in Stormwind City (Trade District). Accept my group invite and come trade me 1g")
    vm("answertrade"); local on = VendingMachineDB.answerTrade; if not on then vm("answertrade") end; W.now = W.now + 60; say("Ed", "wtb port if", "5. Trade (Local) - Stormwind City"); eq(W.sent[#W.sent][1], "Ed"); assert(not last():find("I'm in ")); if on then vm("answertrade") end
end)
test("yell links: portals whisper and invite, water and food add a stack", function()
    reset(); stock(1); VendingMachineDB.sellFood = false; local n = #W.sent; clickLink(yells("Yan", "PORT TO IF ANYONE?")); eq(#W.sent, n + 1); eq(W.sent[#W.sent][1], "Yan"); has(last(), "Heard you yell! Accept my group invite and come trade me 1g for the portal to Ironforge"); eq(W.invites[1], "Yan")
    whisper("Yan", "cancel"); local m = yells("Yaz", "any mage? need water, food or port"); has(m, "trade" and "Haddon:VendingMachine:G-Yaz:Yaz:water:"); has(m, ", food or |cff"); has(m, ":yell:"); clickLink(m, 1); has(card(1), "Yaz: 1 water"); tick(2); has(last(), "Your water is ready")
    VendingMachineDB.sellFood = true; has(yells("Yaz", "need food"), ":food:")
end)
test("yell links: chatter, blocked and switched off are left alone", function()
    reset(); eq(yells("Yul", "for the horde"), nil); eq(yells("Yul", "port to org"), nil); vm("block Yul"); eq(yells("Yul", "need water"), nil); vm("unblock Yul"); assert(yells("Yul", "need water"))
    vm("portals"); eq(yells("Yul", "port pls"), nil); vm("portals"); vm("off"); eq(yells("Yul", "need water"), nil); vm("on"); vm("grouplinks"); eq(yells("Yul", "need water"), nil); vm("grouplinks")
end)
test("people already in the raid are thanked too", function()
    reset(); stock(1); W.group.Xen = true; whisper("Xen", "1 water"); tick(2); sell("Xen", 5000); click(); finish(); has(last(), "enjoy your water"); assert(not last():find("leave"))
end)
test("block: command, whispers, links, queue and unblock", function()
    reset(); whisper("Yap", "1 water"); vm("block yap"); eq(row(1), false); local n = #W.sent; whisper("Yap", "2 water"); eq(#W.sent, n); eq(party("Yap", "2 water"), nil)
    W.npc = "Yap"; fire("TRADE_SHOW"); tick(); has(vend.text, "block list"); abort(); eq(O("BlockedNames").text, "yap"); vm("unblock Yap"); whisper("Yap", "2 water"); eq(#W.sent, n + 1)
end)
test("block: shift-click x knows them under another name too, settings box edits the list", function()
    reset(); whisper("Zia", "1 water"); local n, old = #W.sent, IsShiftKeyDown; IsShiftKeyDown = function() return true end; row(1).remove.scripts.OnClick(nil, "LeftButton"); IsShiftKeyDown = old
    eq(#W.sent, n); eq(row(1), false); eq(VendingMachineDB.blocked[1].guid, "G-Zia"); enter("BlockedNames", "Zia, Bob Smith ,"); eq(O("BlockedNames").text, "Zia, Bob Smith"); eq(VendingMachineDB.blocked[1].guid, "G-Zia")
    enter("BlockedNames", ""); eq(#VendingMachineDB.blocked, 0); whisper("Zia", "1 water"); eq(#W.sent, n + 1)
end)
test("whisper: hey uc portal pls, from someone with a surname", function()
    reset(); local d, known = VendingMachineDB, IsPlayerSpell; local old, price = d.portalKeywords, d.portalPrice; d.portalKeywords, d.portalPrice = "port, portal, tele", 5000
    IsPlayerSpell = function(id) return id == 11418 or known(id) end; local n = #W.sent
    whisper("Rmbo Cirkusz", "hey uc portal pls"); eq(#W.sent, n + 1); eq(W.sent[#W.sent][1], "Rmbo Cirkusz"); has(last(), "trade me 50s for the portal to Undercity"); eq(W.invites[1], "Rmbo Cirkusz")
    whisper("Rmbo Cirkusz", "cancel"); fire("ADDON_LOADED", "VendingMachine"); eq(d.on, true); n = #W.sent; whisper("Rmbo Cirkusz", "hey uc portal pls"); eq(#W.sent, n + 1)   -- still on after a reload
    vm("on"); d.portalKeywords, d.portalPrice = old, price; IsPlayerSpell = known
end)
test("2 stacks: the only thing we sell, or ask which", function()
    reset(); local old = VendingMachineDB.sellFood; VendingMachineDB.sellFood = false; whisper("Kay", " 2 stacks"); has(card(1), "Kay: 2 water"); has(last(), "Got it: 2 stacks")
    whisper("Lee", "stacks of 20?"); eq(row(2), false); whisper("Lee", "lol i saw 2 stacks of gold on the ah today"); eq(row(2), false)
    VendingMachineDB.sellFood = true; whisper("Kay", "3 stacks pls"); has(card(1), "Kay: 3 water"); whisper("Max", "two stacks please"); has(last(), "2 stacks of what: water or food?"); eq(row(2), false)
    whisper("Max", "food"); has(card(2), "Max: 2 food"); whisper("Ned", "2 stacks"); whisper("Ned", "hm"); has(last(), "of what"); local n = #W.sent; whisper("Ned", "brb"); eq(#W.sent, n)
    VendingMachineDB.sellFood = old
end)
test("cities: the one we are in is not offered", function()
    reset(); W.zone = "Ironforge"; whisper("Ada", "port?"); has(last(), "go: Stormwind?"); whisper("Ada", "org"); has(last(), "I can do Stormwind. Which"); whisper("Moe", "prices?"); has(last(), "A portal to Stormwind: 1g")
    W.zone = "Elwynn Forest"; whisper("Bea", "port?"); has(last(), "go: Stormwind or Ironforge?")
    W.zone = nil; local known = IsPlayerSpell; IsPlayerSpell = function(id) return id == 10059 end
    whisper("Cal", "port?"); IsPlayerSpell = known; has(last(), "go: Stormwind?")   -- the only one we know
end)
test("cities: from, in and arrows", function()
    local function is(m, from, to) local p = parse(m); eq((p.from or {}).name, from); eq((p.city or {}).name, to) end
    is("port from sw to if", "Stormwind", "Ironforge"); is("in IF, wtb port to sw", "Ironforge", "Stormwind"); is("uc > org port", "Undercity", "Orgrimmar"); is("sw to if port", "Stormwind", "Ironforge")
    is("port to sw", nil, "Stormwind"); is("port sw to me", nil, "Stormwind"); is("port @ tb to uc", "Thunder Bluff", "Undercity")
    reset(); whisper("Abi", "port?"); whisper("Abi", "in sw"); has(last(), "portal to Stormwind")
end)
test("runes: warns when low, not with Reagent Economy", function()
    local foot = function() return tostring(W.footer()) end
    reset(); W.runes = 2; tick(); has(foot(), "2 runes left"); W.runes = 9; tick(); assert(not foot():find("rune")); W.runes = 0; tick(); assert(not foot():find("rune")); tick(6); has(foot(), "no runes left")
    whisper("Bax", "port sw"); has(last(), "out of portal runes"); W.talent = true; tick(); assert(not foot():find("rune")); whisper("Bax", "port sw"); has(last(), "for the portal to Stormwind")
    W.unusable = true; for _ = 1, 5 do tick(5) end; assert(not foot():find("rune")); whisper("Bea", "port sw"); assert(not last():find("out of")); W.unusable = nil   -- mounted, for example
    W.talent = nil; W.runes = 1; tick(); W.runes = 0; for _ = 1, 5 do tick(5) end; has(foot(), "no runes left"); eq(VendingMachineDB.noRunes, nil)   -- a rune was used up after all
end)
test("expiry off: everyone is prepared ahead and told when ready", function()
    reset(); vm("expire"); eq(O("Expire").checked, false); whisper("Cy", "1 water"); whisper("Di", "2 water"); has(vend.text, "Conjure water for orders (0/3)"); local n = #W.sent
    W.bags[16] = { itemID = 8079, stackCount = 5 }; produce(); eq(#W.sent, n + 2); eq(W.sent[n + 1][1], "Cy"); eq(W.sent[n + 2][1], "Di"); has(last(), "Your water is ready")
    W.now = W.now + 4000; tick(); assert(row(2), "expired"); has(vend.text, "Trade Cy"); W.target = "Di"; W.near.Di = true; tick(); has(vend.text, "Trade Di")
    sell("Di", 10000); click(); finish(); tick(2); has(card(1), "Cy"); eq(row(2), false); has(vend.text, "Trade Cy"); W.target = nil; W.near = {}
    vm("expire"); tick(); assert(row(1)); tick(301); eq(row(1), false)
end)
test("Free Mode: button, waiting orders, trades, and off again", function()
    reset(); stock(2); whisper("Eve", "1 water"); has(last(), "trade me 50s"); local f = widgets.VendingMachineFreeButton; eq(f.text, "Start Free Mode"); f.scripts.OnClick(); eq(f.text, "Stop Free Mode")
    sell("Eve", 0); has(vend.text, "Accept free"); click(); finish(); whisper("Flo", "water"); has(last(), "That's free. How many"); whisper("Flo", "1"); has(last(), "it's free"); has(ns.AdText(), "free")
    W.npc = "Gil"; fire("TRADE_SHOW"); tick(); has(vend.text, "drag stacks in"); abort(); f.scripts.OnClick(); whisper("Hob", "1 water"); has(last(), "for 50s")
end)
test("queue shows what they owe, also once called", function()
    reset(); stock(1); whisper("Ana", "1 water"); whisper("Bud", "2 water and food"); tick(); eq(row(1).edge[1], 1); eq(row(1).price.text, "50s"); eq(row(2).price.text, "2g")
    W.runes = 5; whisper("Cal", "port sw"); eq(row(3).price.text, "1g")
end)
test("waive the fee: buyer is told once, trade is free", function()
    reset(); stock(1); whisper("Ana", "1 water"); local n = #W.sent; row(1).waive.scripts.OnClick(); has(row(1).price.text, "free"); eq(#W.sent, n); tick(2); eq(#W.sent, n + 1); has(last(), "1 stack of water is on me")
    tick(5); eq(#W.sent, n + 1); sell("Ana", 0); has(vend.text, "Accept free"); click(); finish(); eq(row(1), false)
    whisper("Ana", "1 water"); eq(row(1).price.text, "50s")
end)
test("waive the fee: undo, changing the order, and portals", function()
    reset(); whisper("Ben", "1 water"); local n = #W.sent; local r = row(1); r.waive.scripts.OnClick(); r.waive.scripts.OnClick(); eq(r.price.text, "50s"); tick(3); eq(#W.sent, n)
    r.waive.scripts.OnClick(); tick(2); whisper("Ben", "3 water"); has(r.price.text, "free"); r.waive.scripts.OnClick(); eq(r.price.text, "1g 50s"); tick(2); has(last(), "Correction: 3 stacks of water is 1g 50s")
    reset(); W.group.Cyd = true; whisper("Cyd", "port if"); has(vend.text, "Trade Cyd"); row(1).waive.scripts.OnClick(); has(vend.text, "Ironforge portal for Cyd"); click(); eq(row(1), false)
end)
test("waive the rest of a big order, and paid ones stay paid", function()
    reset(); stock(8); whisper("Dot", "8 water"); eq(row(1).price.text, "4g"); sell("Dot", 30000); click(); finish(); tick(2); eq(row(1).price.text, "1g"); row(1).waive.scripts.OnClick(); tick(2); sell("Dot", 0); has(vend.text, "Accept free"); click(); finish(); eq(row(1), false)
    whisper("Eli", "port sw"); W.npc = "Eli"; fire("TRADE_SHOW"); W.gold = 10000; tick(); click(); finish(); has(row(1).price.text, "paid"); row(1).waive.scripts.OnClick(); has(row(1).price.text, "paid")
end)
test("fix: /vm blocked only shows the list", function()
    reset(); vm("block Ann"); vm("blocked"); vm("blocked "); vm("unblock"); eq(#VendingMachineDB.blocked, 1); vm("unblock Ann"); eq(#VendingMachineDB.blocked, 0)
end)
test("fix: hand trades while switched off stay silent", function()
    reset(); stock(1); vm("off"); local n = #W.sent; W.npc = "Pal"; fire("TRADE_SHOW"); W.tradeItems[1] = { bag = 1, id = 8079, n = 20 }; fire("TRADE_ACCEPT_UPDATE", 1, 0); finish(); tick(); eq(#W.sent, n); vm("on")
end)
test("fix: a free portal does not block the same buyer's water", function()
    reset(); stock(2); vm("free"); whisper("Bob", "port sw"); whisper("Bob", "2 water"); sell("Bob", 0); local c = 0; for _ in pairs(W.tradeItems) do c = c + 1 end; eq(c, 2); click(); finish()
    has(last(), "enjoy your water"); has(card(1), "Bob: Stormwind"); eq(row(2), false); vm("free")
end)
test("fix: chat lockdown: nobody is marked as called, told afterwards", function()
    reset(); whisper("Cas", "1 water"); local n = #W.sent; W.locked = true; W.bags[16] = { itemID = 8079, stackCount = 5 }; produce(); tick(400); tick(400); assert(row(1), "dropped"); eq(row(1).edge[1], 0.35); eq(#W.sent, n)
    whisper("Dov", "1 water"); clickLink(yells("Dov", "water")); tick(3); eq(#W.sent, n); W.locked = false; tick(); eq(row(1).edge[1], 1); eq(W.sent[n + 2] and W.sent[n + 1][1] ~= W.sent[n + 2][1], true); tick(); eq(#W.sent, n + 2)
end)
test("fix: expiry waits while off, in combat or locked", function()
    reset(); stock(1); whisper("Ida", "1 water"); tick(200); vm("off"); for _ = 1, 10 do tick(60) end; vm("on"); assert(row(1), "dropped while off")
    W.combat = true; for _ = 1, 10 do tick(60) end; W.combat = false; tick(); assert(row(1), "dropped in combat"); tick(50); assert(row(1)); tick(60); eq(row(1), false)
end)
test("fix: whispers never pass 255 characters", function()
    reset(); local old = VendingMachineDB.mannersText; vm("mannerstext " .. ("x"):rep(238)); eq(VendingMachineDB.mannersText, old); vm("mannerstext " .. ("x"):rep(237)); eq(#VendingMachineDB.mannersText, 237)
    VendingMachineDB.mannersText = ("x"):rep(236) .. "\195\169\195\169"; vm("manners on"); whisper("Jan", "1 water"); eq(#last(), 254); vm("manners off"); whisper("Jan", "cancel"); VendingMachineDB.mannersText = old
    vm("food"); vm("price 12g34s56c"); whisper("Kim", "port sw"); for i = 1, 10 do whisper("Kim" .. i, "port sw") end; W.runes = 50; for i = 1, 10 do whisper("Kim" .. i, "port sw") end
    whisper("Lee", "24 water 1 food"); has(last(), "not selling food"); has(last(), "24 stacks of"); has(last(), "to leave the queue."); assert(#last() <= 255); vm("food"); vm("price 50s")
end)
test("fix: one portal serves everyone here going to the same city", function()
    reset(); vm("free"); for _, n in ipairs({ "Ann", "Ben", "Cat", "Dan" }) do W.group[n] = true; W.units[n] = "u" .. n end; W.near.uBen = true; W.near.uDan = true
    whisper("Ann", "port sw"); whisper("Ben", "port sw"); whisper("Cat", "port sw"); whisper("Dan", "port if"); has(vend.text, "Stormwind portal for Ann"); click()
    eq(W.runes, 4); has(card(1), "Cat"); has(card(2), "Dan"); eq(row(3), false); W.units, W.near = {}, {}; vm("free")
end)
test("fix: 24 stacks is the limit over several whispers", function()
    reset(); whisper("Eve", "20 water"); whisper("Eve", "20 food"); has(last(), "I can add 1 to 4 stacks"); whisper("Eve", "4"); has(card(1), "20 water + 4 food"); whisper("Eve", "10 water"); has(card(1), "10 water + 4 food")
    reset(); whisper("Fay", "24 water"); whisper("Fay", "food?"); has(last(), "already have the most"); has(card(1), "24 water")
end)
test("fix: walk-up with a surname gets no whisper by first name", function()
    reset(); stock(1); W.surnames.Gus = "Hill"; local n = #W.sent; sell("Gus", 5000); click(); finish(); eq(#W.sent, n); eq(full(8079), 0); stock(1); sell("Ivo", 5000); click(); finish(); eq(W.sent[#W.sent][1], "Ivo")
end)
test("fix: Skip does not repeat the ready whisper when preparing ahead", function()
    reset(); stock(2); vm("expire"); whisper("Joy", "1 water"); whisper("Kai", "1 water"); tick(); local n = #W.sent; local s = row(1).skip; s.scripts.OnClick(); has(card(1), "Kai"); tick(); s.scripts.OnClick(); tick(); eq(#W.sent, n); vm("expire")
end)
test("selling can be switched off per service", function()
    reset(); vm("portals"); whisper("Quin", "port sw"); has(last(), "not selling portals"); vm("portals"); vm("water"); whisper("Quin", "water"); has(last(), "not selling water"); vm("water")
end)
---------------------------------------------------------------- the provider setting and the shop
local function hear(from, t) widgets.VendingMachineShopEvents.scripts.OnEvent(nil, "CHAT_MSG_ADDON", "VendingMachine1", t, "WHISPER", from) end
local function hidden(from) local list = {}; for i = (from or 0) + 1, #W.addon do list[#list + 1] = W.addon[i] end; return list end
local function sentTo(n, start) for i = #W.addon, 1, -1 do local m = W.addon[i]; if m[2] == n and m[3]:sub(1, #start) == start then return m[3] end end end
local function ask(n, zone, level) W.now = W.now + 5; hear(n, ("Q~77~0~%s~%d~G-%s"):format(zone or "Stormwind City", level or 60, n)) end
local function order(n, id, water, food, city, total, zone) W.now = W.now + 5; hear(n, ("B~%s~0~%s~60~G-%s~%d~%d~%d~%d"):format(id, zone or "Stormwind City", n, water, food, city, total)) end
local S = function(n) return widgets["VendingMachineShop" .. n] end
local function press(n) local b = S(n); if n == "Buy" then W.now = W.now + 1 end assert(b.enabled ~= false, n .. " is disabled"); b.scripts.OnClick(b) end
local function statusText() for _, f in ipairs(W.strings) do if f.point and f.point[2] == 16 and f.point[3] == -292 then return f.text or "" end end end

test("provider: older users stay open everywhere", function() eq(VendingMachineDB.provider, "always"); assert(not VendingMachineDB.hidden) end)
test("provider: only in cities means closed everywhere else, for whispers too", function()
    reset(); vm("provider city"); eq(ns.IsOpen(), true); W.zone = "Elwynn Forest"; tick(); eq(ns.IsOpen(), false); has(vend.text, "Closed: not in a city")
    local n = #W.sent; whisper("Pia", "2 water"); eq(#W.sent, n); eq(row(1), false); n = #W.addon; ask("Pia", "Elwynn Forest"); eq(#W.addon, n)
    eq(widgets.VendingMachineAdButton.enabled, false); eq(widgets.VendingMachineYellButton.enabled, false)
    W.zone = nil; tick(); whisper("Pia", "2 water"); has(last(), "2 stacks"); vm("provider always")
end)
test("provider: closing keeps the queue, and lets them cancel or ask", function()
    reset(); vm("provider city"); whisper("Pim", "2 water"); W.zone = "Elwynn Forest"; tick(); has(vend.text, "Conjure water for Pim")
    whisper("Pim", "5 water"); has(card(1), "2 water"); has(last(), "in the queue"); whisper("Pim", "inv"); has(last(), "Invite sent"); whisper("Pim", "cancel"); eq(row(1), false)
    W.zone = nil; vm("provider always")
end)
test("provider: closed does not touch hand trades or spare stacks", function()
    reset(); vm("provider off"); vm("stock 2"); tick(); has(vend.text, "Closed: not a provider"); stock(1); W.npc = "Pal"; fire("TRADE_SHOW"); W.gold = 5000; tick(); has(vend.text, "Closed"); abort()
    vm("stock 0"); vm("provider always"); eq(VendingMachineDB.hidden, false)
end)
test("provider: settings window", function()
    local c = O("Providercity"); c.scripts.OnClick(c); eq(VendingMachineDB.provider, "city"); eq(c.checked, true); eq(O("Provideralways").checked, false); vm("provider always")
end)
test("offer: prices, cities and queue, only to the same zone", function()
    reset(); ask("Qin"); eq(sentTo("Qin", "O"), "O~77~5000~5000~10000~2~0~7~7~-~-"); ask("Qol", "Ironforge"); eq(sentTo("Qol", "O"), nil)
end)
test("flight path: not listed, no orders, one sorry per flight", function()
    reset(); W.taxi = true; tick(); eq(ns.IsOpen(), false); has(vend.text, "On a flight path"); eq(widgets.VendingMachineAdButton.enabled, false)
    local n = #W.addon; ask("Fly1"); eq(#W.addon, n); order("Fly2", "901", 1, 0, 0, 5000); has(sentTo("Fly2", "N"), "only flying through your zone"); eq(row(1), false)
    n = #W.sent; whisper("Fly3", "hello there"); eq(#W.sent, n); whisper("Fly3", "2 water pls"); eq(last(), "[Vending Machine] I'm sorry, I'm only flying through your zone."); whisper("Fly3", "port to if?"); eq(#W.sent, n + 1); eq(row(1), false)
    vm("whisperorders"); whisper("Fly4", "2 water"); eq(#W.sent, n + 1); vm("whisperorders"); vm("provider off"); whisper("Fly4", "2 water"); eq(#W.sent, n + 1); vm("provider always")
    W.taxi = nil; tick(); eq(ns.IsOpen(), true); ask("Fly1"); assert(sentTo("Fly1", "O")); whisper("Fly3", "2 water"); has(last(), "Got it: 2 stacks")
    W.taxi = true; tick(); whisper("Fly5", "price?"); has(last(), "only flying through"); W.taxi = nil; tick(); W.taxi = true; tick(); whisper("Fly5", "price?"); has(last(), "only flying through"); eq(W.sent[#W.sent][1], "Fly5"); W.taxi = nil
end)
test("flight path: the queue waits until we land", function()
    reset(); stock(1); whisper("Fla", "1 water"); has(last(), "ready"); whisper("Flb", "port if"); W.taxi = true; tick(); local n = #W.sent
    for _ = 1, 20 do tick(60) end; eq(#W.sent, n); has(card(1), "Fla"); whisper("Fla", "how long?"); has(last(), "kept your order for 1 stack of water"); whisper("Fla", "cancel"); has(last(), "cancelled")
    n = #W.sent; tick(); tick(); eq(#W.sent, n); W.taxi = nil; tick(); eq(W.sent[#W.sent][1], "Flb"); has(last(), "It's your turn")
end)
test("away: closed, one sorry, and open again once back", function()
    reset(); tick(5); W.afk = true; tick(); eq(ns.IsOpen(), false); has(vend.text, "Away"); local n = #W.addon; ask("Aw1"); eq(#W.addon, n); order("Aw2", "911", 1, 0, 0, 5000); has(sentTo("Aw2", "N"), "away right now"); eq(row(1), false)
    n = #W.sent; whisper("Aw3", "hello there"); eq(#W.sent, n); whisper("Aw3", "2 water"); eq(last(), "[Vending Machine] I'm sorry, I'm away for a moment."); whisper("Aw3", "port if"); eq(#W.sent, n + 1); eq(row(1), false)
    tick(5); W.afk = nil; tick(); eq(ns.IsOpen(), true); whisper("Aw3", "2 water"); has(last(), "Got it")
end)
test("away: unpaid orders are let go and told once, paid ones and our own party stay", function()
    reset(); tick(5); whisper("Ap1", "port sw"); W.npc = "Ap1"; fire("TRADE_SHOW"); W.gold = 10000; tick(); click(); finish(); whisper("Ap2", "2 water"); order("Ap3", "912", 1, 2, 2, 25000)
    local old, lines = print, {}; print = function(t) lines[#lines + 1] = t end; local n = #W.sent; W.afk = true; tick(); tick(); print = old
    eq(#W.sent, n + 1); eq(W.sent[#W.sent][1], "Ap2"); has(last(), "let your order go. Whisper me again later"); has(sentTo("Ap3", "S"), "let your order go."); eq(sentTo("Ap3", "D"), "D~912~away~1~2~2")
    has(card(1), "Ap1"); eq(row(2), false); has(table.concat(lines, "\n"), "let these orders go: Ap2 (2 stacks of water), Ap3 (1 stack of water"); whisper("Ap1", "how long?"); has(last(), "kept your order for a portal")
    for _ = 1, 20 do tick(60) end; has(card(1), "Ap1"); W.afk = nil; tick(); has(vend.text, "Ap1"); reset()
end)
test("away: the free water is not counted as ordered, and a delivered part is left out", function()
    reset(); tick(5); drinks(true); W.classes = { Ag = "PRIEST" }; order("Ag", "913", 0, 1, 2, 15000); W.afk = true; tick(); eq(sentTo("Ag", "D"), "D~913~away~0~1~2"); tick(5); W.afk = nil; tick(); drinks(false); W.classes = nil
    stock(6); order("Ah", "914", 8, 0, 0, 40000); W.group.Ah = true; tick(); sell("Ah", 30000); click(); finish(); tick(5); W.afk = true; tick(); eq(sentTo("Ah", "D"), "D~914~away~2~0~0"); W.afk = nil; tick(5); tick(); reset()
end)
test("away: our own whisper ending AFK doesn't open us, moving or a click does", function()
    reset(); tick(5); local moving = IsPlayerMoving; whisper("Ao1", "1 water"); W.afk = true; tick(); has(last(), "let your order go"); W.afk = nil; tick(); tick(60); eq(ns.IsOpen(), false)
    IsPlayerMoving = function() return true end; tick(); eq(ns.IsOpen(), true); IsPlayerMoving = moving
    W.afk = true; tick(); eq(ns.IsOpen(), false); click(); eq(ns.IsOpen(), true); tick(); eq(ns.IsOpen(), true); W.afk = nil; tick(); W.afk = true; tick(); eq(ns.IsOpen(), false); tick(5); W.afk = nil; tick(); eq(ns.IsOpen(), true)
end)
test("offer: nothing while we can't serve", function()
    reset(); local n = #W.addon; for _, k in ipairs({ "dead", "afk", "instance", "combat", "locked", "follower" }) do W[k] = true; if k == "follower" then W.group.Zed = true end; ask("Qua" .. k); W[k] = nil end
    W.group = {}; vm("block Qub"); ask("Qub"); vm("unblock Qub"); vm("off"); ask("Quc"); vm("on"); eq(#W.addon, n)
end)
test("offer: things we don't sell are left out", function()
    reset(); vm("food"); vm("portals"); ask("Quin2"); eq(sentTo("Quin2", "O"), "O~77~5000~-~-~~0~7~-~-~-"); vm("food"); vm("portals")
end)
test("order: queued, one whisper, invited, the rest is hidden", function()
    reset(); local n = #W.sent; order("Rae", "501", 2, 1, 2, 25000); eq(#W.sent, n + 1); eq(last(), "[Vending Machine] Order received: 2 stacks of water and 1 stack of food and a portal to Ironforge, 2g 50s.")
    eq(W.invites[#W.invites], "Rae"); eq(#W.invites, 1); eq(sentTo("Rae", "A"), "A~501~25000~1~G-Me"); has(card(1), "2 water + 1 food + Ironforge"); eq(row(2), false); has(row(1).price.text, "2g 50s")
    W.group.Rae = true; produce(); has(sentTo("Rae", "S"), "ready"); eq(#W.sent, n + 1)
    has(sentTo("Rae", "S"), "trade me 2g 50s. Then I'll open your portal to Ironforge."); sell("Rae", 15000); has(vend.text, "Offered 1g 50s of 2g 50s"); W.gold = 25000; tick(); has(vend.text, "Accept 2g 50s"); click(); finish(); W.mana = 1000; tick(2); eq(sentTo("Rae", "D"), nil); eq(sentTo("Rae", "T"), "T~501~0"); has(sentTo("Rae", "S"), "Thanks! I'll open your portal to Ironforge next"); has(card(1), "Rae: Ironforge"); eq(row(2), false); has(vend.text, "Ironforge portal for Rae"); click(); tick(); eq(sentTo("Rae", "D"), "D~501"); eq(#W.sent, n + 1)
end)
test("order: refused when dearer, elsewhere or gone, and nothing is queued", function()
    reset(); order("Sam1", "502", 2, 0, 0, 9999); has(sentTo("Sam1", "N"), "price just went up"); order("Sam2", "503", 1, 0, 0, 5000, "Ironforge"); has(sentTo("Sam2", "N"), "another zone")
    order("Sam3", "504", 0, 0, 3, 10000); has(sentTo("Sam3", "N"), "can't open that portal"); order("Sam4", "505", 25, 0, 0, 999999); has(sentTo("Sam4", "N"), "can't take that order")
    order("Sam5", "506", 0, 0, 0, 0); has(sentTo("Sam5", "N"), "can't take"); vm("off"); order("Sam6", "507", 1, 0, 0, 5000); has(sentTo("Sam6", "N"), "closed"); vm("on"); eq(row(1), false)
    hear("Sam7", "B~~~"); hear("Sam7", "nonsense"); hear("Sam7", "O"); hear("Sam7", ""); eq(row(1), false)
end)
test("order: a false identity gets no guild price", function()
    reset(); vm("guildfree"); W.guild.Tia = true; W.now = W.now + 5; hear("Mal", "Q~77~0~Stormwind City~60~G-Tia"); has(sentTo("Mal", "O"), "O~77~5000"); ask("Tia"); has(sentTo("Tia", "O"), "O~77~0~0~0"); vm("guildfree")
end)
test("order: cancel, replace and removed by the mage", function()
    reset(); order("Uli", "508", 2, 0, 0, 10000); order("Uli", "509", 1, 0, 0, 5000); has(card(1), "1 water"); eq(row(2), false); hear("Uli", "C~508"); assert(row(1)); hear("Uli", "C~509"); eq(row(1), false); eq(sentTo("Uli", "D"), "D~509")
    order("Uma2", "510", 1, 0, 0, 5000); local n = #W.sent; row(1).remove.scripts.OnClick(row(1).remove, "LeftButton"); eq(#W.sent, n); has(sentTo("Uma2", "S"), "cancel your order"); eq(sentTo("Uma2", "D"), "D~510")
end)
test("order: water, food and a portal over several trades add up, with the free water", function()
    reset(); drinks(true); W.classes = { Mix = "PRIEST" }; order("Mix", "530", 0, 7, 2, 45000); has(last(), "Order received: 7 stacks of food and a portal to Ironforge, 4g 50s."); has(card(1), "1 water + 7 food + Ironforge"); has(row(1).price.text, "4g 50s")
    local b = row(1).waive; b.scripts.OnEnter(b); W.group.Mix = true
    local function hand(n) for i = 1, 16 do W.bags[i] = nil end; local w = n == 6 and 1 or 0; for i = 1, n do W.bags[i] = { itemID = i <= w and 8079 or ns.GOODS.food.ranks[#ns.GOODS.food.ranks].item, stackCount = 20 } end end
    local sums = 0; for _, n in ipairs({ 6, 2 }) do W.npc = "Mix"; fire("TRADE_SHOW"); hand(n); for i = 1, n do W.tradeItems[i] = { bag = i, id = W.bags[i].itemID, n = 20 } end; W.gold = 0; tick(); local due = vend.text:match("Offered 0 of (.+)"); assert(due, vend.text); W.gold = n == 6 and 25000 or 20000; eq(due, ns.Money(W.gold)); tick(); has(vend.text, "Accept"); sums = sums + W.gold; click(); finish(); tick(2) end
    eq(sums, 45000); has(card(1), "Mix: Ironforge"); eq(row(2), false); eq(sentTo("Mix", "T"), "T~530~0"); drinks(false); W.classes = nil; reset()
end)
test("order: no runes, waived fee and a whispered portal with a shop order", function()
    reset(); order("Wav", "531", 1, 0, 2, 15000); W.group.Wav = true; local b = row(1).waive; b.scripts.OnClick(b); eq(sentTo("Wav", "T"), "T~531~0"); b.scripts.OnClick(b); eq(sentTo("Wav", "T"), "T~531~15000")
    whisper("Wav", "port sw"); has(card(1), "1 water + Stormwind"); eq(row(2), false); whisper("Wav", "2 water"); has(card(1), "2 water + Stormwind"); has(row(1).price.text, "2g"); eq(row(2), false)
    stock(2); W.runes = 0; W.unusable = true; sell("Wav", 20000); has(vend.text, "No Rune of Portals"); abort(); W.runes, W.unusable = 5, nil; sell("Wav", 20000); has(vend.text, "Accept 2g"); abort(); reset()
end)
test("order: the mage reads it when a buyer cancels", function()
    reset(); order("Can", "532", 1, 0, 2, 15000); local old, lines = print, {}; print = function(t) lines[#lines + 1] = t end; hear("Can", "C~532"); print = old; eq(row(1), false)
    has(table.concat(lines, "\n"), "Can cancelled their order: 1 stack of water and a portal to Ironforge.")
end)
test("order: a paid one is kept when they cancel", function()
    reset(); order("Pay", "520", 0, 0, 2, 10000); W.npc = "Pay"; fire("TRADE_SHOW"); W.gold = 10000; tick(); click(); finish(); hear("Pay", "C~520"); assert(row(1)); has(sentTo("Pay", "S"), "already paid"); eq(sentTo("Pay", "K"), "K~520"); eq(sentTo("Pay", "D"), nil)
end)
test("order: whispers again once they whisper, or forgot the order", function()
    reset(); order("Val", "511", 1, 0, 0, 5000); whisper("Val", "how long"); has(last(), "queue"); eq(W.sent[#W.sent][1], "Val")
    reset(); stock(1); order("Vera", "512", 1, 0, 0, 5000); tick(); local n = #W.sent; hear("Vera", "U~512"); eq(#W.sent, n + 1); has(last(), "ready"); hear("Vera", "U~512"); eq(#W.sent, n + 1)
end)
test("order: a goods buyer we invited leaves the group again, quietly", function()
    reset(); local gone; C_PartyInfo.UninviteUnit = function(n) gone = n; W.group[n] = nil end; stock(1); order("Wim", "513", 1, 0, 0, 5000); W.group.Wim = true; tick(); sell("Wim", 5000); click(); finish(); tick()
    has(vend.text, "Remove Wim"); local n = #W.sent; click(); eq(gone, "Wim"); eq(#W.sent, n)
end)

test("shop: asks the moment it opens, and often until someone answers", function()
    reset(); W.now = W.now + 100; tick(); eq(W.joined, "VendingMachineShop"); local n = #W.addon; vm("shop"); eq(S("").shown, true); eq(#W.addon, n + 1); eq(W.addon[n + 1][1], "CHANNEL"); has(W.addon[n + 1][3], "Q~")
    for _ = 1, 25 do tick() end; eq(#W.addon, n + 6); for _ = 1, 40 do tick() end; assert(#W.addon <= n + 9, "asks too often"); for _, m in ipairs(hidden(n)) do eq(m[1], "CHANNEL") end
    has(statusText(), "No open mages"); eq(S("Stormwind").shown, false); eq(S("Ironforge").shown, true); eq(S("Orgrimmar").shown, false)
end)
local function question() for i = #W.addon, 1, -1 do local t = W.addon[i][3]:match("^Q~(%d+)"); if t then return t end end end
local function offer(n, rest) hear(n, "O~" .. question() .. "~" .. rest) end
test("shop: picks the cheapest mage who can do everything, then the shortest queue", function()
    offer("Ax", "5000~5000~10000~23~4"); offer("Bo", "1000~-~-~~0"); offer("Cy", "5000~5000~10000~2~1"); hear("Liar", "O~1~0~0~0~23~0"); offer("Free", "0~-~-~~9")
    eq(S("Ironforge").text, "Ironforge"); press("water"); press("Buy"); eq(W.addon[#W.addon][2], "Free"); local id = W.addon[#W.addon][3]:match("^B~(%d+)"); hear("Free", "N~" .. id .. "~Out.")
    has(statusText(), "Bo can do it for 10s"); press("Ironforge"); press("Buy"); local m = W.addon[#W.addon]; eq(m[2], "Cy"); has(m[3], "~1~0~2~15000")
end)
test("shop: no answer moves on at the same price, and withdraws the first", function()
    local id = W.addon[#W.addon][3]:match("^B~(%d+)"); offer("Ax", "5000~5000~10000~23~4"); tick(6); eq(sentTo("Cy", "C"), "C~" .. id); has(sentTo("Ax", "B"), "15000")
end)
test("shop: follows the order until it's done", function()
    local id = sentTo("Ax", "B"):match("^B~(%d+)"); eq(S("water").enabled, false); hear("Ax", "A~" .. id .. "~15000~2"); has(statusText(), "1 order is ahead"); hear("Ax", "S~" .. id .. "~Come ~ here"); has(statusText(), "Ax: Come ~ here")
    hear("Ax", "D~" .. id); eq(S("Buy").text, "Buy"); eq(S("Linewater").shown, false); local n = #W.addon; hear("Ax", "S~" .. id .. "~Safe travels!"); eq(#W.addon, n); hear("Old", "S~123~hi"); eq(sentTo("Old", "U"), "U~123")
end)
test("shop: item buttons show no prices, and are gray when nobody has it", function()
    offer("Dov", "700~-~-~~0"); eq(S("water").text, "Crystal Water x20"); for _, n in ipairs({ "water", "food", "Ironforge" }) do assert(not S(n).text:find("%d+[gsc]"), S(n).text) end
    tick(60); offer("Dov", "-~5000~-~~0"); has(S("water").text, "|cff808080"); eq(S("water").enabled, false); eq(S("Ironforge").enabled, false); offer("Dov", "700~-~-~~0"); eq(S("water").text, "Crystal Water x20"); press("water"); local shown = false; for _, f in ipairs(W.strings) do shown = shown or f.text == "Total: 7s" end; eq(shown, true)
end)
test("shop: one portal per order, the others wait until it is taken out", function()
    offer("Gate", "9000~9000~10000~23~0"); press("Ironforge"); eq(S("Darnassus").enabled, false); eq(S("Ironforge").enabled, false); has(S("Darnassus").text, "|cff808080"); eq(S("water").enabled, true); eq(S("food").enabled, true)
    local less = S("Linecity").less; less.scripts.OnClick(less); eq(S("Darnassus").enabled, true); eq(S("Ironforge").enabled, true); eq(S("Linecity").shown, false)
end)
test("shop: the order list is in the order things were added", function()
    local function at(n) local l = S("Line" .. n); return l.shown and l.point[3] end
    offer("Gate", "9000~9000~10000~23~0"); press("Ironforge"); press("food"); press("water"); eq(at("water"), -34); eq(at("city"), -58); eq(at("food"), -82)
    local w, c, f = S("Linewater").less, S("Linecity").less, S("Linefood").less; w.scripts.OnClick(w); eq(at("water"), -34)
    w.scripts.OnClick(w); eq(at("water"), false); eq(at("city"), -34); eq(at("food"), -58); press("water"); eq(at("water"), -82)
    c.scripts.OnClick(c); f.scripts.OnClick(f); eq(at("water"), -34)
end)
test("shop: popup with portrait once the mage confirms", function()
    local t = S("Toast"); eq(t.point[1], "BOTTOMRIGHT"); eq(t.point[2], S("")); eq(t.point[3], "TOPRIGHT"); W.portrait = nil; t.shown = false; press("Buy"); eq(t.shown, false); local id = sentTo("Dov", "B"):match("^B~(%d+)"); hear("Dov", "A~" .. id .. "~700~1~G-Dov"); eq(t.shown, true); eq(W.portrait, nil)
    local found = false; for _, f in ipairs(W.strings) do found = found or f.text == "You ordered from Dov" end; eq(found, true); W.units.Dov = "party1"; tick(); eq(W.portrait, "party1"); tick(8); eq(t.shown, false); W.units = {}; hear("Dov", "D~" .. id)
end)
test("shop: in a group you can't buy", function() offer("Cx", "500~5000~10000~2~1"); press("water"); W.group.Zed = true; tick(); eq(S("Buy").enabled, false); has(statusText(), "Leave it first"); W.group = {}; tick(); eq(S("Buy").enabled, true); end)
test("shop: cancelling a paid order keeps it, and a refusal doesn't lock the mage out", function()
    press("Buy"); local id = sentTo("Cx", "B"):match("^B~(%d+)"); hear("Cx", "N~" .. id .. "~No|cffff0000."); has(statusText(), "Nocffff0000. Dov can"); offer("Cx", "500~5000~10000~2~1"); eq(S("Buy").enabled, true)
    press("Buy"); id = sentTo("Cx", "B"):match("^B~(%d+)"); hear("Cx", "A~" .. id .. "~5000~1"); press("Buy"); eq(S("Buy").enabled, false); hear("Cx", "S~" .. id .. "~kept"); hear("Cx", "K~" .. id); tick(9); eq(S("Buy").text, "Cancel order"); hear("Cx", "D~" .. id); press("water")
end)
test("shop: another zone forgets the mages", function() W.zone = "Ironforge"; widgets.VendingMachineShopEvents.scripts.OnEvent(nil, "ZONE_CHANGED_NEW_AREA"); tick(5); has(S("Buy").text, "Ask in"); eq(S("Stormwind").shown, true); eq(S("Ironforge").shown, false); W.zone = nil end)
test("shop: a second button for a shorter queue, if it costs a little more", function()
    local function lless() for _ = 1, 9 do local l = S("Linewater"); if l.shown then l.less.scripts.OnClick(l.less) end end end
    lless(); offer("Cheap", "5000~5000~-~~5"); offer("Quick", "5400~5000~-~~1"); offer("Dear", "5600~5000~-~~0"); press("water")
    eq(S("Faster").shown, true); has(S("Faster").text, ns.Money(5400)); has(S("Buy").text, ns.Money(5000)); press("Faster"); eq(W.addon[#W.addon][2], "Quick"); has(W.addon[#W.addon][3], "~5400"); eq(S("Faster").shown, false)
    local id = sentTo("Quick", "B"):match("^B~(%d+)"); local n = #W.addon; hear("Quick", "N~" .. id .. "~Out."); eq(#W.addon, n); has(statusText(), "Cheap can do it"); eq(S("Faster").shown, false)
    offer("Quick", "5400~5000~-~~1"); offer("Third", "5300~5000~-~~1"); offer("Fourth", "5350~5000~-~~1"); press("Faster"); eq(W.addon[#W.addon][2], "Third")
end)
test("shop: the shorter queue passes on to another short queue, at no higher price", function()
    local id = sentTo("Third", "B"):match("^B~(%d+)"); offer("Fourth", "5300~5000~-~~0"); hear("Third", "N~" .. id .. "~Out."); eq(W.addon[#W.addon][2], "Fourth")
    id = sentTo("Fourth", "B"):match("^B~(%d+)"); hear("Fourth", "A~" .. id .. "~5300~1"); hear("Fourth", "D~" .. id); eq(S("Faster").shown, false)
    press("water"); offer("Quick", "5000~5000~-~~0"); eq(S("Faster").shown, false); press("Buy"); eq(W.addon[#W.addon][2], "Quick"); id = sentTo("Quick", "B"):match("^B~(%d+)"); hear("Quick", "D~" .. id)
end)
test("shop: shows the water and food for our level, and what the picked mage gives", function()
    tick(60); W.level = 28; tick(); has(S("water").text, "Spring Water x20"); has(S("food").text, "Pumpernickel x20"); W.level = 60; tick(); has(S("water").text, "Crystal Water x20")
    offer("Low", "5000~5000~-~~5~5~6"); offer("Lower", "5200~5000~-~~0~4~6"); press("water"); eq(S("Linewater").text and S("Linewater").text.text, "1 stack Mineral Water"); eq(S("Faster").shown, false)
    offer("Same", "5200~5000~-~~0~5~6"); eq(S("Faster").shown, true); press("Buy"); local id = sentTo("Low", "B"):match("^B~(%d+)"); offer("Lower", "5000~5000~-~~0~4~6"); local n = #W.addon; hear("Low", "N~" .. id .. "~Out."); eq(#W.addon, n); has(statusText(), "Lower can do it")
    local l = S("Linewater").less; l.scripts.OnClick(l); eq(S("Linewater").shown, false)
end)
test("level prices: whispers, late levels, trades, shop and settings", function()
    reset(); eq(VendingMachineDB.levelPrices, true); W.levels.Lva = 30; whisper("Lva", "1 water"); has(row(1).price.text, ns.Money(2500)); whisper("Lva", "1 food"); has(row(1).price.text, ns.Money(5000))
    reset(); W.levels.Lvb = 10; whisper("Lvb", "price"); has(last(), "water " .. ns.Money(500)); assert(not last():find("lower levels")); whisper("Lvc", "price"); has(last(), "less for lower levels"); has(last(), "water " .. ns.Money(5000))
    whisper("Lvd", "1 water"); has(row(1).price.text, ns.Money(5000)); W.levels.Lvd = 30; tick(); has(row(1).price.text, ns.Money(2500))
    reset(); whisper("Lve", "1 water"); W.npc, W.npcLevel = "Lve", 20; fire("TRADE_SHOW"); tick(); has(row(1).price.text, ns.Money(500)); abort(); W.npcLevel = nil
    reset(); ask("Lvf", nil, 30); eq(sentTo("Lvf", "O"), "O~77~2500~2500~10000~2~0~4~4~-~-"); W.now = W.now + 5; hear("Lvf", "B~901~0~Stormwind City~30~G-Lvf~1~1~2~15000"); has(sentTo("Lvf", "A"), "~15000~")
    reset(); if not widgets.VendingMachineOptions.shown then vm("") end; local c, found = O("LevelPrices"), false; ns.UpdateOptions(); for _, f in ipairs(W.strings) do found = found or f.text == "Level 1-24: 10% of price,  25-44: 50%,  45+: full price" end; eq(found, true)
    c.scripts.OnClick(c); eq(VendingMachineDB.levelPrices, false); W.levels.Lvg = 10; whisper("Lvg", "1 water"); has(row(1).price.text, ns.Money(5000)); c.scripts.OnClick(c); eq(VendingMachineDB.levelPrices, true); reset()
end)
test("shop: cheap because it is lower water is not a better deal", function()
    tick(60); offer("Half", "2500~2500~-~~0~5~5"); offer("Full", "5000~5000~-~~2~7~7"); press("water"); eq(S("Linewater").text.text, "1 stack Crystal Water")
    offer("Full", "9000~5000~-~~2~7~7"); eq(S("Linewater").text.text, "1 stack Mineral Water"); local l = S("Linewater").less; l.scripts.OnClick(l)
end)
test("free drinks: a shop buyer is told, and gets it when paying for the portal", function()
    reset(); drinks(true); W.classes = { Sho = "PRIEST" }; ask("Sho"); eq(sentTo("Sho", "O"), "O~77~5000~5000~10000~2~0~7~7~7~-"); vm("free"); ask("Sho"); has(sentTo("Sho", "O"), "~7~7~-"); vm("free")
    stock(1); order("Sho", "950", 0, 0, 2, 10000); W.group.Sho = true; pay("Sho", 10000); eq(traded(), 1); has(vend.text, "Accept 1g"); abort(); drinks(false); W.classes = nil; reset()
end)
test("shop: free water with a portal is listed and breaks a tie, for classes with mana", function()
    local function gift() for _, f in ipairs(W.strings) do if type(f.text) == "string" and f.text:find("^%+ 1 free stack of") then return f.text end end end
    tick(60); offer("Dry", "5000~5000~10000~2~0~7~7~-"); offer("Wet", "5000~5000~10000~2~3~7~7~7"); press("water"); eq(gift(), nil); press("Ironforge"); eq(gift(), "+ 1 free stack of Crystal Water")
    eq(S("Linewater").point[3], -34); eq(S("Linecity").point[3], -58); press("food"); eq(S("Linefood").point[3], -98); eq(S("Faster").shown, true)
    W.class = "ROGUE"; tick(); eq(gift(), nil); eq(S("Linefood").point[3], -82); eq(S("Faster").shown, false); W.class = nil; tick(); offer("Dry", "4900~5000~9900~2~0~7~7~-"); eq(gift(), nil)
    for _, n in ipairs({ "water", "city", "food" }) do local l = S("Line" .. n).less; l.scripts.OnClick(l) end
end)
test("shop: the order list shows what each line costs, adding up to the total", function()
    local function shows(s) for _, f in ipairs(W.strings) do if f.text == s then return true end end return false end
    local function cost(n) return S("Line" .. n).cost.text end
    tick(60); offer("Sum", "5000~5000~10000~2~0~7~7~-"); has(statusText(), "1 mage is open here"); has(statusText(), "\nVending Machine will find the cheapest option for your order."); press("water"); tick(60); eq(cost("water"), ""); offer("Sum", "5000~5000~10000~2~0~7~7~-"); press("water"); press("Ironforge"); eq(cost("water"), ns.Money(10000)); eq(cost("city"), ns.Money(10000))
    press("food"); eq(cost("food"), ns.Money(5000)); eq(shows("Total: " .. ns.Money(25000)), true)
    press("Buy"); eq(cost("water"), ns.Money(10000)); local id = sentTo("Sum", "B"):match("^B~(%d+)"); hear("Sum", "A~" .. id .. "~25000~1"); eq(cost("food"), ns.Money(5000)); hear("Sum", "A~" .. id .. "~20000~1"); eq(cost("food"), ""); hear("Sum", "D~" .. id)
    offer("Sum", "0~5000~10000~2~0~7~7~-"); press("water"); eq(cost("water"), "free"); local l = S("Linewater").less; l.scripts.OnClick(l)
end)
test("shop: a reminder of the order and what to pay while the window is closed", function()
    local t = S("Tracker"); tick(60); offer("Rem", "5000~5000~10000~2~0~7~7~7"); press("water"); press("Ironforge"); press("Buy"); local id = sentTo("Rem", "B"):match("^B~(%d+)"); hear("Rem", "A~" .. id .. "~15000~1"); eq(t.shown, false)
    vm("shop"); tick(); eq(t.shown, true); eq(t.title.text, "Your order from Rem"); eq(t.list.text, "1 stack Crystal Water\nPortal to Ironforge\n+ 1 free stack of Crystal Water"); eq(t.pay.text, "To pay: 1g 50s")
    hear("Rem", "S~" .. id .. "~It's ready"); eq(t.news.text, "Rem: It's ready"); hear("Rem", "T~" .. id .. "~0"); eq(t.pay.text, "Nothing left to pay"); hear("Rem", "T~1~7"); eq(t.pay.text, "Nothing left to pay")
    local x = S("TrackerClose"); x.scripts.OnClick(x); tick(); eq(t.shown, false); vm("shop"); tick(); eq(t.shown, false); eq(S("").shown, true); hear("Rem", "D~" .. id); tick(); eq(t.shown, false)
    press("water"); press("Buy"); id = sentTo("Rem", "B"):match("^B~(%d+)"); hear("Rem", "A~" .. id .. "~5000~1"); vm("shop"); tick(); eq(t.shown, true); t.scripts.OnClick(t); eq(t.shown, false); eq(S("").shown, true); hear("Rem", "D~" .. id)
end)
test("shop: a mage who goes away leaves our order filled in for another one", function()
    tick(60); offer("Gone", "4000~4000~9000~2~0~7~7~-"); offer("Here", "5000~5000~10000~2~0~7~7~-"); press("water"); press("water"); press("Ironforge"); press("Buy"); local id = sentTo("Gone", "B"):match("^B~(%d+)"); hear("Gone", "A~" .. id .. "~17000~1")
    hear("Gone", "S~" .. id .. "~I'm sorry"); hear("Gone", "D~" .. id .. "~away~1~0~2"); has(statusText(), "Gone is away, so they let your order go.\nYou can order it from Here instead."); eq(S("Linewater").text.text, "1 stack Crystal Water"); eq(S("Linecity").shown, true); eq(S("Buy").enabled, true)
    W.group.Gone = true; tick(); has(statusText(), "Gone is away"); has(statusText(), "Leave the group first"); eq(S("Buy").enabled, false); W.group = {}; tick(); press("Buy"); has(sentTo("Here", "B"), "~1~0~2~15000"); id = sentTo("Here", "B"):match("^B~(%d+)"); hear("Here", "A~" .. id .. "~15000~1"); hear("Here", "D~" .. id); eq(S("Linewater").shown, false); press("water"); offer("Here", "5000~5000~10000~2~0~7~7~-"); press("Buy"); id = sentTo("Here", "B"):match("^B~(%d+)"); hear("Here", "N~" .. id .. "~Out."); tick(1); has(statusText(), "Out.\nNo open mages"); has(statusText(), "LF mage: 1 stack of water, please!"); S("Linewater").less.scripts.OnClick()
end)
test("shop: without mages, the order can be asked in chat with a click", function()
    W.ads = {}; tick(60); tick(60); eq(S("Buy").text, "Ask in Trade (Local)"); eq(S("Buy").enabled, false); has(statusText(), "Pick what you need, and you can ask for it in Trade (Local)"); eq(S("water").enabled, true)
    press("water"); press("water"); press("food"); press("Ironforge"); eq(S("Buy").text, "Ask in Trade (Local)"); eq(S("Buy").enabled, true); eq(S("Darnassus").enabled, false); eq(#W.ads, 0)
    local text = "LF mage: 2 stacks of water, 1 stack of food and a portal to Ironforge, please!"; has(statusText(), text); W.hardware = true; press("Buy"); W.hardware = false; eq(#W.ads, 1); eq(W.ads[1][1], 3); eq(W.ads[1][2], text)
    has(statusText(), "You asked in Trade (Local)"); eq(S("Buy").enabled, false); tick(); eq(S("Buy").text, "Ask again in 59"); S("Buy").scripts.OnClick(); eq(#W.ads, 1)
    local p = ns.ParseWhisper(text, { water = VendingMachineDB.keywords, food = VendingMachineDB.foodKeywords, portal = VendingMachineDB.portalKeywords }); eq(p.items.water, 2); eq(p.items.food, 1); eq(p.portal, true); eq(p.city.name, "Ironforge"); eq(ns.WantsToBuy(text), true)
    local was = W.channels; W.channels = { "General - Elwynn Forest" }; W.zone = "Elwynn Forest"; W.level = 28; tick(61); eq(S("Buy").text, "Ask in General"); has(statusText(), "1 stack of food (lvl 28) and a portal to Ironforge, please!"); W.channels = {}; tick(); eq(S("Buy").text, "Buy"); eq(S("Buy").enabled, false); has(statusText(), "Try a capital city")
    W.channels, W.zone, W.level = was, nil, 60; tick(2); eq(S("Buy").text, "Ask in Trade (Local)"); offer("Back", "5000~5000~10000~2~0~7~7~-"); eq(S("Buy").text, "Buy"); eq(S("Buy").enabled, true); S("Buy").scripts.OnClick(); eq(sentTo("Back", "B"), nil); eq(#W.ads, 1); press("Buy"); local id = sentTo("Back", "B"):match("^B~(%d+)"); hear("Back", "D~" .. id)
end)
test("shop: portals and water and food have their own part", function()
    tick(); local goods; for _, f in ipairs(W.strings) do if f.text == "Water and food" then goods = f end end
    assert(S("Darnassus").point[3] > goods.point[3] and goods.point[3] > S("water").point[3]); assert(S("food").point[3] - 28 > -292)
end)
test("shop: a guild mage who is free for guild members comes above all others", function()
    local function shows(s) for _, f in ipairs(W.strings) do if f.text == s then return true end end return false end
    tick(60); offer("Freebie", "0~0~0~2~0~7~7~-~-"); offer("Mate", "0~0~0~2~5~5~5~-~1"); offer("Fraud", "100~100~100~2~0~7~7~-~1"); press("water")
    eq(S("Buy").text, "Your guild: free"); eq(shows("Shorter queue: Freebie, 0 waiting\nYour guild: Mate, 5 waiting"), true); eq(S("Linewater").cost.text, "free"); eq(S("Linewater").text.text, "1 stack Mineral Water")
    press("Buy"); eq(W.addon[#W.addon][2], "Mate"); local id = sentTo("Mate", "B"):match("^B~(%d+)"); hear("Mate", "D~" .. id)
end)
test("offer: guild members far away are recognised by the guild list, and only then", function()
    reset(); vm("guildfree"); W.guild.Gmo = true; local known = GetPlayerInfoByGUID; GetPlayerInfoByGUID = function() end
    ask("Gmo"); has(sentTo("Gmo", "O"), "~5000~"); GetNumGuildMembers = function() return 2 end
    GetGuildRosterInfo = function(i) return i == 1 and "Other-Realm" or "Gmo-Realm", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, i == 1 and "G-Other" or "G-Gmo" end
    ask("Gmo"); has(sentTo("Gmo", "O"), "O~77~0~0~0~"); eq(sentTo("Gmo", "O"):sub(-2), "~1"); W.now = W.now + 5; hear("Thief", "Q~77~0~Stormwind City~60~G-Gmo"); has(sentTo("Thief", "O"), "~5000~"); eq(sentTo("Thief", "O"):sub(-2), "~-")
    GetPlayerInfoByGUID, GetNumGuildMembers, GetGuildRosterInfo = known, nil, nil; W.guild.Gmo = nil; vm("guildfree")
end)
test("shop: waits for the channel instead of giving up, and joins again", function()
    reset(); if S("").shown then vm("shop") end; tick(60); W.joined = nil; local join, joins = JoinTemporaryChannel, 0; JoinTemporaryChannel = function() joins = joins + 1 end
    vm("shop"); local n = #W.addon; has(statusText(), "Looking for mages"); for _ = 1, 25 do tick() end; eq(#W.addon, n); assert(joins >= 2, joins); has(statusText(), "Looking for mages")
    JoinTemporaryChannel = join; W.joined = "VendingMachineShop"; tick(); eq(#W.addon, n + 1); has(W.addon[#W.addon][3], "Q~")
end)
test("channel: joins after General, and gives back a number it took", function()
    local list, plain, plainJoin, swaps = {}, GetChannelName, JoinTemporaryChannel, 0
    GetChannelName = function(i) if type(i) == "number" then if list[i] then return i, list[i], 0 end return 0 end for k = 1, 20 do if list[k] == i then return k end end return 0 end
    JoinTemporaryChannel = function(n) for k = 1, 20 do if not list[k] then list[k] = n return end end end
    C_ChatInfo.SwapChatChannelsByChannelIndex = function(a, b) swaps = swaps + 1; list[a], list[b] = list[b], list[a] end
    if S("").shown then vm("shop") end; local mine = "VendingMachineShop"
    local ok, err = pcall(function()
        widgets.VendingMachineShopEvents.scripts.OnEvent(nil, "PLAYER_LOGIN"); W.tickers[#W.tickers] = nil
        for _ = 1, 30 do tick() end; eq(list[1], nil); list[1] = "General - Elwynn Forest"; tick(); tick(); eq(list[2], nil); list[2] = "Trade - City"; for _ = 1, 40 do tick() end; eq(list[3], mine); eq(swaps, 0)
        list = { "General - Elwynn Forest", [3] = mine, [4] = "friends" }; for _ = 1, 5 do tick() end; eq(list[3], mine); eq(swaps, 0)
        list = { mine, "General - Stormwind City", "Trade - City", "friends" }; for _ = 1, 6 do tick() end; eq(table.concat(list, ","), "General - Stormwind City,Trade - City,friends," .. mine); eq(swaps, 3)
        list = { "General - Stormwind City", mine, "Trade - City" }; for _ = 1, 6 do tick() end; eq(list[2], "Trade - City"); eq(list[3], mine)
        C_ChatInfo.SwapChatChannelsByChannelIndex = function() swaps = swaps + 1 end; list = { mine, "General - Stormwind City" }; for _ = 1, 99 do tick() end; eq(swaps, 40)
    end)
    GetChannelName, JoinTemporaryChannel, C_ChatInfo.SwapChatChannelsByChannelIndex = plain, plainJoin, nil; assert(ok, err)
end)
test("price check: free, lowest and highest from other mages, apart from the shop", function()
    reset(); if S("").shown then vm("shop") end; if not widgets.VendingMachineOptions.shown then vm("") end; tick(60)
    local win = widgets.VendingMachineOptionsMarketWindow; local coin = O("PortalMarket"); eq(win.shown, false); local n = #W.addon; coin.scripts.OnClick(coin); eq(win.shown, true); eq(#W.addon, n + 1)
    local token = W.addon[#W.addon][3]:match("^Q~(%d+)~.*~60~$"); assert(token, W.addon[#W.addon][3])
    local function shows(s) for _, f in ipairs(W.strings) do if type(f.text) == "string" and f.text:find(s, 1, true) then return true end end return false end
    local function answer(who, rest) hear(who, "O~" .. token .. "~" .. rest); ns.UpdateOptions() end
    eq(shows("Asking the mages"), true); tick(4); eq(shows("No other mages are offering this service"), true); hear("Me", "Q~" .. token .. "~0~Stormwind City~60~"); eq(sentTo("Me", "O"), nil)
    answer("Pa", "5000~-~10000~2~0"); eq(shows("No mages in your area are offering this service free of charge.\nThe lowest price is " .. ns.Money(10000) .. ".\nThe highest price is " .. ns.Money(10000)), true)
    answer("Pb", "0~4000~0~2~0"); answer("Pc", "7000~-~20000~2~0"); answer("Pd", "6000~-~-~~0"); eq(shows("1 mage in your area is offering this service free of charge.\nThe lowest price is " .. ns.Money(10000) .. ".\nThe highest price is " .. ns.Money(20000)), true)
    O("Market").scripts.OnClick(); eq(win.shown, true); eq(shows("Water: prices here"), true); eq(shows("The lowest price is " .. ns.Money(5000) .. ".\nThe highest price is " .. ns.Money(7000)), true)
    vm("shop"); eq(S("water").enabled, false); vm("shop"); O("Market").scripts.OnClick(); eq(win.shown, false); n = #W.addon; tick(60); tick(30); eq(#W.addon, n)
    O("FoodMarket").scripts.OnClick(); tick(4); eq(shows("Food: prices here"), true); eq(shows("No other mages are offering"), true); win:Hide()
end)
test("price check: the shop and the price check never ask within the time mages ignore us", function()
    reset(); tick(60); local times, send = {}, C_ChatInfo.SendAddonMessage; C_ChatInfo.SendAddonMessage = function(p, t, ...) if t:find("^Q") then times[#times + 1] = W.now end return send(p, t, ...) end
    vm("shop"); O("Market").scripts.OnClick(); for _ = 1, 60 do tick() end; C_ChatInfo.SendAddonMessage = send; assert(#times > 6, #times); for i = 2, #times do assert(times[i] - times[i - 1] > 3, "too close") end
    vm("shop"); widgets.VendingMachineOptionsMarketWindow:Hide()
end)
if not ns.commands.test then
test("no test commands in the public version", function() eq(ns.commands.test, nil); vm("test"); vm("test me"); eq(row(1), false) end)
else   -- the copy from make-test-version.ps1, at /tests/?test-version
test("test mode: pretend mages do a whole order, and nothing is sent", function()
    reset(); if S("").shown then vm("shop") end; tick(60); local n = #W.addon; vm("test"); eq(S("").shown, true); has(statusText(), "4 mages are open"); tick(100); has(statusText(), "4 mages are open")
    press("Ironforge"); press("water"); press("food"); eq(S("Faster").shown, true); press("Buy"); tick(); tick(); eq(S("Toast").shown, true); vm("shop"); tick(); eq(S("Tracker").shown, true); eq(S("Tracker").title.text, "Your order from Mira Frost")
    vm("shop"); for _ = 1, 50 do tick() end; eq(S("Buy").text, "Buy"); eq(#W.addon, n)
end)
test("test mode: the price check has pretend prices", function()
    if not widgets.VendingMachineOptions.shown then vm("") end; local n = #W.addon; O("PortalMarket").scripts.OnClick(); tick(6); local free, low, high = ns.MarketPrices("portal"); eq(free, 1); eq(low, 10000); eq(high, 15000); eq(#W.addon, n); widgets.VendingMachineOptionsMarketWindow:Hide()
    vm("test guild"); has(statusText(), "5 mages"); press("water"); local mate = false; for _, f in ipairs(W.strings) do mate = mate or f.text == "Your guild: Nessa Wren, 2 in their queue" end; eq(mate, true); local l = S("Linewater").less; l.scripts.OnClick(l); vm("test off"); eq(S("").shown, false); vm("shop"); has(statusText(), "Looking for mages"); vm("shop")
end)
test("test mode: my own shop orders land in my own queue", function()
    reset(); W.mySurname = "Frost"; local w, n, inv = #W.sent, #W.addon, #W.invites; vm("test me"); tick(); tick(); has(statusText(), "1 mage is open"); vm("off"); tick(2); tick(2); has(statusText(), "mages"); eq(S("water").enabled, false); vm("on"); tick(2); tick(2)
    press("water"); press("Ironforge"); press("Buy"); tick(); tick(); has(card(1), "Frost: 1 water + Ironforge"); produce(); has(vend.text, "pretend to trade"); click(); tick(); has(vend.text, "pretend to open portal"); click(); tick(); tick(); eq(row(1), false); eq(S("Buy").text, "Buy")
    eq(#W.sent, w); eq(#W.addon, n); eq(#W.invites, inv); vm("test off"); W.mySurname = nil; reset()
end)
end
test("whispers fit in one chat message", function() for _, m in ipairs(W.sent) do assert(#m[2] <= 255, m[2]) end end)
-- A fresh copy of the addon, for someone else logging in.
local function newPlayer(class, saved)
    for k in pairs(widgets) do widgets[k] = nil end
    W.tickers, W.class, VendingMachineDB = {}, class, saved
    local fresh = {}
    for _, src in ipairs({ DATA_SRC, CHAT_SRC, CORE_SRC, OPT_SRC, SHOP_SRC }) do assert(load(src))("VendingMachine", fresh) end
    fire("ADDON_LOADED", "VendingMachine"); fire("PLAYER_LOGIN"); widgets.VendingMachineShopEvents.scripts.OnEvent(nil, "PLAYER_LOGIN")
end
test("new mage: starts as a buyer, and becoming a provider shows the window", function()
    reset(); newPlayer("MAGE", nil); eq(VendingMachineDB.provider, "off"); eq(widgets.VendingMachineFrame.shown, false); local b = widgets.VendingMachineMinimapButton
    b.scripts.OnClick(b, "LeftButton"); eq(S("").shown, true); SlashCmdList.VENDINGMACHINE("provider city"); eq(widgets.VendingMachineFrame.shown, true); W.tick()
end)
test("other classes: only the shop", function()
    newPlayer("PRIEST", nil); eq(widgets.VendingMachineFrame.shown, false); local b = widgets.VendingMachineMinimapButton; eq(b.shown, true); b.scripts.OnEnter(b); b.scripts.OnClick(b, "RightButton"); eq(S("").shown, true)
    W.joined = nil; tick(11); tick(6); eq(W.joined, "VendingMachineShop"); W.tick(); local n = #W.sent; whisper("Zoe", "2 water"); hear("Zoe", "Q~1~0~Stormwind City~60~G-Zoe"); hear("Zoe", "B~5~0~Stormwind City~60~G-Zoe~1~0~0~5000"); eq(#W.sent, n); eq(sentTo("Zoe", "O"), nil)
    offer("Pri", "5000~5000~10000~2~0"); press("water"); press("Buy"); has(sentTo("Pri", "B"), "~1~0~0~5000"); has(S("Buy").text, "Cancel"); SlashCmdList.VENDINGMACHINE("shop"); eq(S("").shown, false)
end)
return table.concat(results, "\n")
