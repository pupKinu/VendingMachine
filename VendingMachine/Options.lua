local _, ns = ...

-- The settings window. Every control runs the matching /vm command, so typing
-- a command and using the window always do the same thing.

local panel = CreateFrame("Frame", "VendingMachineOptions", UIParent, "BackdropTemplate")
panel:SetSize(480, 476)
panel:SetPoint("CENTER", 0, 60)
panel:SetFrameStrata("DIALOG")
panel:SetFrameLevel(10)
panel:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
panel:SetBackdropColor(0.05, 0.08, 0.15, 0.95)
panel:SetClampedToScreen(true)
panel:SetClampRectInsets(0, 0, 0, -26)   -- keeps the tabs on screen too
panel:SetMovable(true)
panel:EnableMouse(true)
panel:RegisterForDrag("LeftButton")
panel:SetScript("OnDragStart", function(self) self:StartMoving() end)
panel:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
panel:Hide()
table.insert(UISpecialFrames, "VendingMachineOptions")   -- Escape closes it

local heading = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
heading:SetPoint("TOPLEFT", 14, -14)
heading:SetText("Vending Machine")

local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -2, -2)

-- One page per tab; controls are added to whichever page is current.
local sales = CreateFrame("Frame", "VendingMachineOptionsSales", panel)
local marketing = CreateFrame("Frame", "VendingMachineOptionsMarketing", panel)
sales:SetAllPoints()
marketing:SetAllPoints()
local blocked = CreateFrame("Frame", "VendingMachineOptionsBlocked", panel)
blocked:SetAllPoints()
local help = CreateFrame("Frame", "VendingMachineOptionsHelp", panel)
help:SetAllPoints()
local pages = { sales, marketing, blocked, help }
local page = sales

-- Tabs hang from the bottom edge, like the game's own windows. The open one sits
-- in front and covers the border, so it joins the page; the others sit behind it.
local function AddTab(name, label, x, target)
    local tab = CreateFrame("Button", name, panel, "BackdropTemplate")
    tab:SetSize(100, 32)
    tab:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", x, 6)
    tab:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    local text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("CENTER", 0, -3)
    text:SetText(label)
    local joint = tab:CreateTexture(nil, "OVERLAY")
    joint:SetPoint("TOPLEFT", 4, 0)
    joint:SetPoint("TOPRIGHT", -4, 0)
    joint:SetHeight(10)
    joint:SetColorTexture(0.05, 0.08, 0.15, 1)

    tab.Update = function()
        local open = target:IsShown()
        tab:SetFrameLevel(open and 20 or 9)   -- the window itself is at 10
        tab:SetBackdropColor(0.05, 0.08, 0.15, open and 0.95 or 0.7)
        joint:SetShown(open)
        text:SetFontObject(open and "GameFontHighlightSmall" or "GameFontNormalSmall")
    end
    tab:SetScript("OnEnter", function() text:SetFontObject("GameFontHighlightSmall") end)
    tab:SetScript("OnLeave", tab.Update)
    tab:SetScript("OnClick", function()
        for _, other in ipairs(pages) do other:SetShown(other == target) end
        ns.UpdateOptions()
    end)
    return tab
end

-- `command` is the name of a /vm command, or a function.
local function Run(command, value)
    local run = type(command) == "function" and command or ns.commands[command]
    run(value or "")
    ns.Refresh()
end

local function Text(label, y, font, x)
    local text = page:CreateFontString(nil, "OVERLAY", font)
    text:SetPoint("TOPLEFT", x or 16, y)
    text:SetText(label)
    return text
end

local function AddCheck(name, label, y, get, click, x)
    local check = CreateFrame("CheckButton", name, page, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("TOPLEFT", x or 12, y)
    local text = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("LEFT", check, "RIGHT", 4, 0)
    text:SetText(label)
    check:SetScript("OnClick", click)
    check.Update = function() check:SetChecked(get()) end
    return check
end

-- Saves on Enter or when you click elsewhere; Escape puts the old value back.
-- With a `height` the text wraps over several lines.
local function AddBox(name, x, y, width, command, get, height, letters)
    local box
    if height then
        local border = CreateFrame("Frame", nil, page, "BackdropTemplate")
        border:SetSize(width, height)
        border:SetPoint("TOPLEFT", x, y)
        border:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        border:SetBackdropColor(0, 0, 0, 0.6)
        border:EnableMouse(true)
        border:SetScript("OnMouseDown", function() box:SetFocus() end)   -- the box is only as tall as its text
        box = CreateFrame("EditBox", name, border)
        box:SetMultiLine(true)
        box:SetFontObject("ChatFontNormal")
        box:SetMaxLetters(letters)
        box:SetWidth(width - 20)
        box:SetPoint("TOPLEFT", 10, -8)
    else
        box = CreateFrame("EditBox", name, page, "InputBoxTemplate")
        box:SetSize(width, 22)
        box:SetPoint("TOPLEFT", x, y)
    end
    box:SetAutoFocus(false)
    box.Update = function()
        if not box:HasFocus() and box:GetText() ~= get() then box:SetText(get()) end
    end
    box:SetScript("OnEnterPressed", function() box:ClearFocus() end)
    box:SetScript("OnEscapePressed", function()
        box:SetText(get())
        box:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function()
        if box:GetText() ~= get() then Run(command, box:GetText()) end
        box:SetText(get())   -- tidies valid input, restores the old value otherwise
    end)
    return box
end

local key = CreateFrame("Button", "VendingMachineOptionsKey", sales, "UIPanelButtonTemplate")
local listening = false

-- Only listen while a key is being chosen: a frame with OnKeyDown set takes
-- keys such as Backspace away from the text boxes.
local function StopListening()
    listening = false
    key:SetScript("OnKeyDown", nil)
    key:EnableKeyboard(false)
    key.Update()
end

key.Update = function()
    key:SetText(listening and "Press a key..." or ns.GetDB().key or "Not set")
end

local controls = {
    AddCheck("VendingMachineOptionsOn", "Open for business (untick to pause)", -42,
        function() return ns.GetDB().on end,
        function() Run(ns.GetDB().on and "pause" or "start") end),
    AddCheck("VendingMachineOptionsWhisperOrders", "Allow whisper orders", -66,
        function() return ns.GetDB().whisperOrders end,
        function() Run("whisperorders") end),
    AddCheck("VendingMachineOptionsShow", "Show the Queue window", -90,
        function() return not ns.GetDB().hidden end,
        function() Run(ns.GetDB().hidden and "show" or "hide") end),
    AddCheck("VendingMachineOptionsManners", "Only take orders that say please", -408,
        function() return ns.GetDB().manners end,
        function() Run("manners") end),
    AddCheck("VendingMachineOptionsGuild", "Everything is free for guild members", -114,
        function() return ns.GetDB().guildFree end,
        function() Run("guildfree") end),
    AddBox("VendingMachineOptionsMannersText", 150, -438, 308, "mannerstext",
        function() return ns.GetDB().mannersText end),
    key,
}

-- When we take orders, from the shop and by whisper.
Text("I'm a provider", -28, "GameFontNormal", 304)
for i, choice in ipairs({ { "off", "No, I only buy" }, { "city", "Only in cities" }, { "always", "Always" } }) do
    controls[#controls + 1] = AddCheck("VendingMachineOptionsProvider" .. choice[1], choice[2], -18 - i * 24,
        function() return ns.GetDB().provider == choice[1] end,
        function() Run("provider", choice[1]) end, 300)
end

controls[#controls + 1] = AddCheck("VendingMachineOptionsCharge", "Everything is free", -114,
    function() return not ns.GetDB().charge end,
    function() Run("charge") end, 300)

-- One row per category. The commands are the setting names in lower case.
local PRICE_X, COIN_X, STOCK_X, KEYWORDS_X = 110, 186, 222, 288
Text("Sell", -148, "GameFontNormalSmall")
local priceHeading = Text("", -148, "GameFontNormalSmall", PRICE_X - 6)
priceHeading.Update = function() priceHeading:SetText(ns.GetDB().charge and "Price per stack" or "All free") end
controls[#controls + 1] = priceHeading
Text("Stock", -148, "GameFontNormalSmall", STOCK_X - 6)
Text("Keywords, separated by commas", -148, "GameFontNormalSmall", KEYWORDS_X - 6)

-- What other mages here ask, next to this window. The coins next to the prices open it.
local market = CreateFrame("Frame", "VendingMachineOptionsMarketWindow", sales, "BackdropTemplate")
ns.priceWindow = market
market:SetSize(250, 130)
market:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
market:SetBackdropColor(0.05, 0.08, 0.15, 0.95)
market:SetClampedToScreen(true)
market:EnableMouse(true)
market:SetScript("OnHide", function(self) self:Hide() end)   -- don't come back with the settings window
market:Hide()
local closeMarket = CreateFrame("Button", nil, market, "UIPanelCloseButton")
closeMarket:SetPoint("TOPRIGHT", -2, -2)
local function MarketText(font, width)
    local text = market:CreateFontString(nil, "OVERLAY", font)
    text:SetWidth(width)
    text:SetJustifyH("LEFT")
    return text
end
local marketTitle = MarketText("GameFontNormal", 200)
marketTitle:SetPoint("TOPLEFT", 14, -14)
local marketText = MarketText("GameFontHighlight", 222)
marketText:SetPoint("TOPLEFT", 14, -38)
marketText:SetSpacing(4)
local marketNote = MarketText("GameFontDisableSmall", 222)
marketNote:SetPoint("TOPLEFT", marketText, "BOTTOMLEFT", 0, -10)

market.Update = function()
    if not market:IsShown() then return end
    local free, low, high, looking = ns.MarketPrices(market.what)
    local text
    if free == 0 and not low then
        text = looking and "Asking the mages in your area..." or "No other mages are offering this service in your area right now."
    else
        text = (free == 0 and "No mages in your area are" or free == 1 and "1 mage in your area is" or free .. " mages in your area are")
            .. " offering this service free of charge.\n"
            .. (low and ("The lowest price is %s.\nThe highest price is %s."):format(ns.Money(low), ns.Money(high)) or "Nobody here asks gold for it.")
    end
    marketTitle:SetText(market.label .. ": prices here")
    marketText:SetText(text)
    marketNote:SetText((market.what == "portal" and "" or "Per stack of 20. ") .. "Only counts other open mages with this addon.")
    market:SetHeight(62 + marketText:GetStringHeight() + marketNote:GetStringHeight())
end
controls[#controls + 1] = market

local function ToggleMarket(what, label)
    if market:IsShown() and market.what == what then market:Hide() return end
    market.what, market.label = what, label
    -- To the right of the settings window, or to the left if there is no room.
    local right, screen = panel:GetRight(), UIParent:GetWidth()
    market:ClearAllPoints()
    if right and screen and right + 250 > screen then
        market:SetPoint("TOPRIGHT", panel, "TOPLEFT", 2, -130)
    else
        market:SetPoint("TOPLEFT", panel, "TOPRIGHT", -2, -130)
    end
    market:Show()
    ns.AskPrices()
    market.Update()
end

local function AddCoin(name, y, what, label)
    local coin = CreateFrame("Button", name, sales)
    coin:SetSize(20, 20)
    coin:SetPoint("TOPLEFT", COIN_X, y)
    coin:SetNormalTexture("Interface\\Icons\\INV_Misc_Coin_01")
    coin:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    coin:SetScript("OnClick", function() ToggleMarket(what, label) end)
    coin:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("What do other mages here ask?")
        GameTooltip:Show()
    end)
    coin:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function AddRow(y, id, label, toggle, sell, price, stock, keywords)
    local function add(control) controls[#controls + 1] = control end
    local function setting(name) return function() return ns.GetDB()[name] end end
    add(AddCheck("VendingMachineOptions" .. toggle, label, y, setting(sell), function() Run(toggle:lower()) end))
    local box = AddBox("VendingMachineOptions" .. id .. "Price", PRICE_X, y - 1, 70, price:lower(),
        function() return ns.Money(ns.GetDB()[price]) end)
    local update = box.Update
    box.Update = function()   -- gray when nobody pays
        update()
        box:SetEnabled(ns.GetDB().charge)
        box:SetAlpha(ns.GetDB().charge and 1 or 0.4)
    end
    add(box)
    AddCoin("VendingMachineOptions" .. id .. "Market", y - 2, id == "" and "water" or id:lower(), label)
    if stock then
        add(AddBox("VendingMachineOptions" .. id .. "Stock", STOCK_X, y - 1, 40, stock:lower(),
            function() return tostring(ns.GetDB()[stock]) end))
    end
    add(AddBox("VendingMachineOptions" .. id .. "Keywords", KEYWORDS_X, y - 1, 170, keywords:lower(), setting(keywords)))
end

AddRow(-166, "", "Water", "Water", "sellWater", "price", "stock", "keywords")
AddRow(-192, "Food", "Food", "Food", "sellFood", "foodPrice", "foodStock", "foodKeywords")
controls[#controls + 1] = AddCheck("VendingMachineOptionsExpire", "Give spots away after 5 minutes (untick to prepare orders ahead)", -336,
    function() return ns.GetDB().expire end,
    function() Run("expire") end)
controls[#controls + 1] = AddCheck("VendingMachineOptionsGroupLinks", "Make requests in party, raid, trade, General and yells clickable", -360,
    function() return ns.GetDB().groupLinks end,
    function() Run("grouplinks") end)
controls[#controls + 1] = AddCheck("VendingMachineOptionsFreeDrinks", "Complimentary drinks: free water for portal buyers who use mana", -384,
    function() return ns.GetDB().freeDrinks end,
    function() Run("freedrinks") end)

AddRow(-218, "Portal", "Portals", "Portals", "sellPortals", "portalPrice", nil, "portalKeywords")

Text("Reply if no please", -442, "GameFontNormal")

controls[#controls + 1] = AddCheck("VendingMachineOptionsLevelPrices", "Cheaper water and food for lower levels", -246,
    function() return ns.GetDB().levelPrices end,
    function() Run("levelprices") end)
local steps = Text("", -270, "GameFontDisableSmall", 42)
steps.Update = function()
    local db = ns.GetDB()
    steps:SetText(not db.charge and "" or not db.levelPrices and "Everyone pays the same."
        or "Level 1-24: 10% of price,  25-44: 50%,  45+: full price")   -- see LEVEL_PRICES
end
controls[#controls + 1] = steps
Text("Vend key", -298, "GameFontNormal")
Text("Click, then press a key. Right-click clears.", -316, "GameFontDisableSmall")
key:SetSize(96, 22)
key:SetPoint("TOPRIGHT", -20, -296)
key:RegisterForClicks("LeftButtonUp", "RightButtonUp")
local function OnKeyDown(_, pressed)
    if not listening or pressed:find("^[LR]?SHIFT$") or pressed:find("^[LR]?CTRL$")
        or pressed:find("^[LR]?ALT$") or pressed:find("^[LR]?META$") then
        return
    end
    StopListening()
    if pressed == "ESCAPE" then return end
    Run("key", (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
        .. (IsShiftKeyDown() and "SHIFT-" or "") .. pressed)
end

key:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
        StopListening()
        Run("key", "")
    elseif listening then
        StopListening()
    else
        listening = true
        key:SetScript("OnKeyDown", OnKeyDown)
        key:EnableKeyboard(true)
        key.Update()
    end
end)
sales:SetScript("OnHide", StopListening)   -- also fires when the whole window closes

---------------------------------------------------------------- the Marketing tab

page = marketing
marketing:Hide()
controls[#controls + 1] = AddTab("VendingMachineTabSales", "Sales", 12, sales)
controls[#controls + 1] = AddTab("VendingMachineTabMarketing", "Marketing", 112, marketing)

controls[#controls + 1] = AddCheck("VendingMachineOptionsUseMarketing", "Use marketing (untick for no ads, you keep selling)", -42,
    function() return ns.GetDB().marketing end,
    function() Run("marketing") end)
Text("Your ad", -76, "GameFontNormal")
controls[#controls + 1] = AddBox("VendingMachineOptionsAdText", 14, -94, 450, "adtext",
    function() return ns.GetDB().adText end, 100, 350)   -- 350 is about what fits
Text("Filled in for you: {water} {food} {portal} {cities} {zone}. Enter saves.", -200, "GameFontDisableSmall")

Text("What people will see", -224, "GameFontNormal")
local preview = Text("", -242, "GameFontHighlight")
preview:SetWidth(440)
preview:SetJustifyH("LEFT")
local length = Text("", -306, "GameFontDisableSmall")
preview.Update = function()
    local text = ns.AdText()
    preview:SetText(text)
    length:SetText(("%d of 255 characters%s"):format(#text, #text > 255 and " - too long to send" or ""))
end
controls[#controls + 1] = preview

local send = CreateFrame("Button", "VendingMachineOptionsSendAd", marketing, "UIPanelButtonTemplate")
send:SetSize(90, 24)
send:SetPoint("TOPLEFT", 16, -324)
send:SetText("Trade Ad")
send:SetScript("OnClick", function() Run("ad") end)
local yell = CreateFrame("Button", "VendingMachineOptionsYellAd", marketing, "UIPanelButtonTemplate")
yell:SetSize(90, 24)
yell:SetPoint("LEFT", send, "RIGHT", 4, 0)
yell:SetText("Yell Ad")
yell:SetScript("OnClick", function() Run("yellad") end)
send.Update = function() ns.UpdateAdButton(send, "CHANNEL") end
yell.Update = function() ns.UpdateAdButton(yell, "YELL") end
controls[#controls + 1] = send
controls[#controls + 1] = yell
Text("Trade (Local) or a yell, each once a minute.", -330, "GameFontDisableSmall", 210)
controls[#controls + 1] = AddCheck("VendingMachineOptionsAnswerTrade", "Whisper people who ask for my goods in trade chat", -362,
    function() return ns.GetDB().answerTrade end,
    function() Run("answertrade") end)
Text("Only while the machine is on, and each person at most once per half hour.", -388, "GameFontDisableSmall", 42)

---------------------------------------------------------------- the Blocked tab

page = blocked
blocked:Hide()
controls[#controls + 1] = AddTab("VendingMachineTabBlocked", "Blocked", 212, blocked)
Text("People I ignore", -54, "GameFontNormal")
controls[#controls + 1] = AddBox("VendingMachineOptionsBlockedNames", 14, -72, 450, ns.SetBlocked,
    ns.BlockedNames, 280, 0)   -- 0 means no limit: a cut off list would unblock people
Text("Names separated by commas. Enter saves.", -358, "GameFontDisableSmall")
Text("Quicker: Shift-click the x next to an order, or type /vm block with someone targeted.", -376, "GameFontDisableSmall")

---------------------------------------------------------------- the Help tab

help:Hide()
controls[#controls + 1] = AddTab("VendingMachineTabHelp", "Help", 312, help)

local HELP = {
    { "Getting started", {
        "On the Sales tab, choose when you're a provider, what you sell and your prices.",
        "Not sure what to ask? Click the gold coin next to a price to see what other mages in your zone ask. It only knows open mages who also use this addon.",
        "The machine is on as soon as you log in. The small button in the top right corner of the Queue window pauses and starts it. A pause lasts until you start it again.",
        "People whisper you what they want. They get an answer and a place in the queue by themselves.",
        "Keep pressing the big button. It always shows the next step: conjure, drink, trade, accept or open a portal.",
    } },
    { "The shop", {
        "Shift-click the minimap button or type /vm shop to order from another mage. Other classes just click it.",
        "It finds open mages in your zone who also use this addon, and picks the cheapest one who can do your whole order.",
        "Is a mage from your guild open who gives everything to guild members for free? Then they always come first.",
        "The buttons show the best water and food for your level. Your order shows what you get from that mage, which can be a lower kind. Lower water and food often costs less too.",
        "If a mage with a shorter queue costs at most 10% more, you get a second button to order from them instead.",
        "Order from a mage and they whisper \"Order received\" and invite you. Everything after that shows up in the shop window.",
        "Close the shop and a small reminder shows your order, what you still have to pay and the latest news. Click it to open the shop again.",
        "No open mage with this addon? Pick what you need anyway. The Buy button then asks for it in Trade (Local), or in General outside cities. You see the message first. It works once a minute, and any mage can answer.",
        "One portal per order. Press the - next to it to pick another city.",
        "You can't be invited while you're in a group, so leave it before you order.",
    } },
    { "Being a provider", {
        "\"Only in cities\" takes orders while you're in a capital city. \"Always\" takes them in every zone.",
        "The shop only shows you to people in your own zone.",
        "A shop order for water, food and a portal is one line in your queue. They pay for all of it when you trade the water and food, and then you open the portal.",
        "When a shop buyer cancels, you get a line in your chat.",
        "On a flight path you're closed until you land. The shop doesn't list you, and people who whisper for something hear once that you're only flying through.",
        "When the game marks you as AFK, you're closed until you're back. Orders that aren't paid yet are let go, so those buyers can go to another mage. Paid orders stay. Leaving for a moment? Type /afk, so nobody has to wait for you.",
        "Closed means closed: no shop orders and no whisper orders. People already in your queue are still served, and you can still click requests yourself.",
        "Untick \"Allow whisper orders\" on the Sales tab to only take orders from the shop. People in your queue can still whisper \"inv\", \"cancel\" or \"how long\".",
        "The shop also skips you while you're in combat, dead, in a dungeon, or can't invite anyone.",
    } },
    { "Why do I have to press it?", {
        "The game wants one click or key press for every spell and every accepted trade. Addons can't do those by themselves.",
        "Choose a Vend key on the Sales tab, so you can press that key instead of clicking.",
        "Combining stacks and filling the trade window normally happen without a press.",
    } },
    { "What buyers can whisper", {
        "\"2 water\", \"3 water 1 food\", or just \"water\" and they are asked how many. Numbers are always stacks of 20.",
        "\"port to sw\". They pay first, then they need to be in your group to use the portal.",
        "Once they've arrived, your next press of the button removes them from your group and whispers \"Safe travels!\"",
        "\"price\" for your prices, \"how long\" for their place in the queue, \"cancel\" to leave it.",
        "\"inv\" for a group invite, if they have an order but can't see you because of layers.",
        ("One order is at most %d stacks. A trade holds %d, so bigger orders take several trades."):format(ns.MAX_ORDER, ns.MAX_STACKS),
    } },
    { "The queue", {
        "Every order is a card: who it's for, what they want and what they still have to pay. A yellow edge means they have been told it's their turn.",
        "The present waives the fee. Click it again to bring the fee back. Point at a card to read the whole order.",
        "Inv invites them to your group. The arrows move them to the front or the back.",
        "x cancels the order and tells them. Right-click x to do it without a whisper. Shift-click x to block them too.",
    } },
    { "Preparing orders ahead", {
        "Normally you make one order at a time, and buyers lose their spot 5 minutes after they're called.",
        "Untick \"Give spots away after 5 minutes\" on the Sales tab to keep every spot and conjure for the whole queue. Handy before a raid.",
        "Stock on the Sales tab is how many full stacks to keep ready while nobody is waiting.",
    } },
    { "Discounts and manners", {
        "Free Mode: nobody pays until you stop it or log out. Its button is in the Queue window.",
        "You can make everything free for guild members.",
        "Complimentary drinks: portal buyers who use mana get a free stack of water in the trade where they pay. The shop shows it to them, and picks you over a mage with the same price who doesn't do this.",
        "Cheaper water and food for lower levels: water and food for level 1-24 costs 10% of your price, for level 25-44 half. Portals cost everyone the same.",
        "Tips are welcome: buyers can always pay more than the price.",
        "\"Only take orders that say please\" does exactly that. You can write the reply yourself.",
    } },
    { "Finding customers", {
        "Trade Ad posts your ad in the city's Trade (Local) channel. Yell Ad yells it to people nearby. Each works once a minute.",
        "Write the ad on the Marketing tab. Don't want ads at all? Untick \"Use marketing\" there. The ad buttons go away, and people can still order from you at your prices.",
        "Don't want to sell? Tick \"Everything is free\" on the Sales tab. Replies don't mention a price, and there's no Free Mode button. Your prices are kept.",
        "The machine can also whisper people who ask for your goods in trade chat. This is off until you tick it on the Marketing tab.",
        "Requests in party chat, raid chat, General and yells become links. Each click on water or food adds one stack for that person.",
        "People in your party or raid aren't customers: clicking their request adds a free order, and they get no whispers.",
        "Portal requests in trade chat become links too. Click a portal request anywhere but party and raid chat to whisper your price and send a group invite.",
        "If they're already in a group, they don't join your queue. They're told to leave it and whisper \"inv\", or to invite you.",
    } },
    { "Good to know", {
        "Buyers get the best water and food for their level.",
        "Someone can also trade you without an order. Press the button to add the water or food their gold pays for.",
        "Take a stack out of the trade window and the machine stops adding more by itself in that trade.",
        "You're warned when you run low on portal runes, unless you have Reagent Economy.",
        "A hidden Queue window comes back when an order comes in, and hides again when the queue is empty and your buyers are through their portal.",
        "The minimap button shows or hides the Queue window. Shift-click it for the shop, right-click it for these settings.",
        "Nothing can be made, traded or hidden during combat.",
    } },
    { "Commands", {
        "/vm opens this window. /vm start and /vm pause do what the small button does.",
        "/vm show and /vm hide are for the Queue window. /vm list shows the queue in chat.",
        "/vm block Name and /vm unblock Name. /vm blocked shows who is blocked.",
        "/vm free switches Free Mode. /vm charge switches between your prices and everything free. /vm marketing turns the ads on or off. /vm whisperorders does that for orders by whisper. /vm levelprices switches cheaper water and food for lower levels.",
    } },
}

local scroll = CreateFrame("ScrollFrame", "VendingMachineOptionsHelpScroll", help, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 16, -46)
scroll:SetPoint("BOTTOMRIGHT", -34, 14)
local content = CreateFrame("Frame", "VendingMachineOptionsHelpText", scroll)
content:SetSize(425, 1)
scroll:SetScrollChild(content)

local sections = {}
for i, section in ipairs(HELP) do
    local head = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local body = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    for _, text in ipairs({ head, body }) do
        text:SetWidth(425)
        text:SetJustifyH("LEFT")
    end
    body:SetSpacing(2)
    head:SetText(section[1])
    body:SetText("- " .. table.concat(section[2], "\n- "))
    if i == 1 then head:SetPoint("TOPLEFT") else head:SetPoint("TOPLEFT", sections[i - 1].body, "BOTTOMLEFT", 0, -14) end
    body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
    sections[i] = { head = head, body = body }
end

-- The game only knows how tall wrapped text is once it's on screen.
content.Update = function()
    if not help:IsShown() then return end
    local height = 0
    for _, section in ipairs(sections) do
        height = height + section.head:GetStringHeight() + section.body:GetStringHeight() + 18
    end
    content:SetHeight(height)
end
controls[#controls + 1] = content

function ns.UpdateOptions()
    if not panel:IsShown() then return end
    for _, control in ipairs(controls) do control.Update() end
end

function ns.ToggleOptions()
    panel:SetShown(not panel:IsShown())
    ns.UpdateOptions()
end
