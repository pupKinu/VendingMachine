local _, ns = ...

-- The shop window for buyers, and the hidden messages between buyers and mages.
-- Core.lua decides what a mage offers and keeps the queue.

local PREFIX = "VendingMachine1"       -- the number goes up when old versions can't follow
local CHANNEL = "VendingMachineShop"   -- never shown in chat; only carries the question who is open
local ASK_EVERY = 20      -- seconds between questions while the window is open
local ASK_SOON = 5        -- the same, shortly after opening it, while nobody has answered
local SOON_TIME = 30      -- seconds that lasts
local ASK_GAP = 3.5       -- seconds between any two questions: mages ignore us for 3 after an answer
local LIST_LEVEL = 60     -- the level whose prices the settings window compares
local OFFER_AGE = 50      -- seconds before we stop believing an answer
local ANSWER_WAIT = 5     -- seconds a mage gets to confirm an order
local SKIP_TIME = 120     -- seconds we leave out a mage who didn't
local TOAST_TIME = 8      -- seconds the "You ordered from" popup stays
local FASTER_COST = 1.1   -- a shorter queue is offered if it costs at most 10% more
local LOOK_TIME = 4       -- seconds we wait for mages to answer before we say that there are none
local POST_GAP = 60       -- seconds between two requests in chat
local JOIN_DELAY = 10     -- seconds after login, at least
local SETTLE_TIME = 5     -- seconds the list of channels has to stay the same before we join
local JOIN_ANYWAY = 60    -- seconds after login that we stop waiting for General

local Print, Money, IsSecret = ns.Print, ns.Money, ns.IsSecret

local cart = { water = 0, food = 0, city = nil }
local offers = {}         -- [mage] = { water, food, portal, cities, queue, at }
local market = {}         -- the same, but what they ask from anyone: for the settings window of a mage
local skipped = {}        -- [mage] = when they didn't answer
local answered = {}       -- [buyer] = when we last told them our prices
local ordered = {}        -- [buyer] = when they last ordered from us
local active              -- the order we placed: { mage, id, total, queue, faster, at, accepted, cancelling },
                          -- with `due` for what is still to pay
local lastId              -- the one before that
local message             -- what the window says about it
local released            -- the same text, if it says that the mage went away and let our order go
-- Our two questions: what we would pay, and what mages ask from anyone. The token tells the
-- answers apart, and our own questions from others'. `waiting` means it still has to be sent.
local shopAsk = { token = tostring(math.random(100000, 499999999)), at = -60, openedAt = 0 }
local priceAsk = { token = tostring(math.random(500000000, 999999999)), at = -60, openedAt = 0 }
local loginAt, joinedAt, sentAt = nil, -60, -60
local Update, ShowToast, UpdateToast, UpdateTracker

---------------------------------------------------------------- sending

-- Returns whether the game took the message, and its answer.
local function Send(kind, target, text)
    if ns.ChatLocked() or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false, "locked" end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, kind, target)
    if not ok or IsSecret(result) then return false, "error" end
    return result == nil or result == true or result == 0, tostring(result)
end

-- A hidden message to one player.
local function To(name, text) Send("WHISPER", name, text) end

local function ChannelId()
    local id = GetChannelName(CHANNEL)
    return not IsSecret(id) and type(id) == "number" and id > 0 and id or nil
end

-- A new channel gets the lowest free number, so we must not take the one of General or Trade.
local GAME_CHANNELS = { "general", "trade", "localdefense", "worlddefense", "lookingforgroup", "services" }
local function IsGameChannel(name)
    name = name:lower()
    for _, known in ipairs(GAME_CHANNELS) do if name:find(known, 1, true) == 1 then return true end end
    for _, known in ipairs(EnumerateServerChannels and { EnumerateServerChannels() } or {}) do   -- in other languages
        if not IsSecret(known) and type(known) == "string" and known ~= "" and name:find(known:lower(), 1, true) == 1 then return true end
    end
    return false
end

-- All channels by number, and whether one from the game itself is numbered above `above`.
local function Channels(above)
    local list, game = {}, false
    for i = 1, 20 do
        local id, name = GetChannelName(i)
        if not IsSecret(id) and not IsSecret(name) and type(id) == "number" and id > 0 and type(name) == "string" then
            list[#list + 1] = id
            if id > above and IsGameChannel(name) then game = true end
        end
    end
    return list, game
end

-- Have the game's own channels come in after login?
local settled = {}
local function Settled()
    local list, game = Channels(0)
    local now, key = GetTime(), table.concat(list, ",")
    if key ~= settled.key then settled.key, settled.at = key, now end
    return game and now - settled.at >= SETTLE_TIME or now - loginAt >= JOIN_ANYWAY
end

-- If one still came in after us, we took its number. Trade places with the next channel,
-- one step at a time, until ours is last and the others have their old numbers back.
local moving, moves = false, 0
local function StepAside()
    local mine = ChannelId()
    local swap = C_ChatInfo and C_ChatInfo.SwapChatChannelsByChannelIndex
    if not mine or not swap or moves >= 40 then return end   -- it doesn't seem to work here
    local list, displaced = Channels(mine)
    moving = moving or displaced
    if not moving then return end
    for _, id in ipairs(list) do
        if id > mine then
            moves = moves + 1
            pcall(swap, mine, id)
            return
        end
    end
    moving = false
end

-- Everyone joins soon after login, buyers too: joining takes the game a moment, and nobody
-- should have to wait for that once they open the shop.
local function Join()
    local again = (shopAsk.waiting or priceAsk.waiting) and 10 or 30
    if ChannelId() or GetTime() - joinedAt < again or not loginAt or GetTime() - loginAt < JOIN_DELAY or not Settled() then return end
    joinedAt = GetTime()
    local join = JoinTemporaryChannel or JoinChannelByName
    if join then pcall(join, CHANNEL) end
end

-- Our zone, by number and by name: the number is the same in every language, the
-- name is the same in every corner of a city.
local function Zone()
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local zone = GetZoneText()
    return (IsSecret(map) or not map) and "0" or tostring(map), (IsSecret(zone) or not zone) and "" or (zone:gsub("~", ""))
end

local function SameZone(map, zone)
    local myMap, myZone = Zone()
    return map ~= "0" and map == myMap or zone ~= "" and zone == myZone
end

local function Me()
    local level, guid = UnitLevel("player"), UnitGUID("player")
    return IsSecret(level) and 0 or level or 0, IsSecret(guid) and "" or guid or ""
end

---------------------------------------------------------------- choosing a mage

local function Cities()
    local list, faction, here = {}, UnitFactionGroup("player"), ns.MyCity()
    for _, city in ipairs(ns.CITIES) do
        if city.faction == faction and city ~= here then list[#list + 1] = city end
    end
    return list
end

local function Empty() return cart.water + cart.food == 0 and not cart.city end

local function CostAt(offer)
    if cart.water > 0 and not offer.water or cart.food > 0 and not offer.food then return nil end
    if cart.city and not (offer.portal and offer.cities[cart.city.name]) then return nil end
    return ns.Value(cart, { water = offer.water or 0, food = offer.food or 0 }) + (cart.city and offer.portal or 0)
end

local function Usable(name, offer)
    return GetTime() - offer.at <= OFFER_AGE and not (skipped[name] and GetTime() - skipped[name] < SKIP_TIME)
end

-- Does this mage have lower water or food than the other one, for what we order?
local function Worse(pick, other)
    for _, good in ipairs(ns.GOOD_LIST) do
        local mine, theirs = pick.ranks[good], other.ranks[good]
        if cart[good] > 0 and mine and theirs and mine < theirs then return true end
    end
    return false
end

-- The water or food we get: from this mage, or the best for our level.
local function ItemFor(good, pick)
    local ranks, level = ns.GOODS[good].ranks, Me()
    if pick and pick.ranks[good] then return ranks[pick.ranks[good]] end
    for i = #ranks, 1, -1 do
        if level == 0 or ns.UseLevel(ranks[i]) <= level then return ranks[i] end
    end
    return ranks[1]
end

-- Lower water or food is cheaper, but not a better deal: to compare mages, we count
-- it at the price of the kind for our level.
local function Compared(offer, total)
    for _, good in ipairs(ns.GOOD_LIST) do
        if cart[good] > 0 then
            local best, mine = ns.LevelPercent(ns.UseLevel(ItemFor(good))), ns.LevelPercent(ns.UseLevel(ItemFor(good, offer)))
            total = total + cart[good] * offer[good] * (best / mine - 1)
        end
    end
    return total
end

local function Better(a, b)
    if a.guild ~= b.guild then return a.guild end   -- free for our guild goes above everything
    if a.compared ~= b.compared then return a.compared < b.compared end
    if Worse(b, a) ~= Worse(a, b) then return Worse(b, a) end
    if (a.gift ~= nil) ~= (b.gift ~= nil) then return a.gift ~= nil end
    if a.queue ~= b.queue then return a.queue < b.queue end
    return a.name < b.name
end

-- The free water this mage gives with a portal, as a rank, if we drink water at all.
local function GiftFrom(offer)
    local class = select(2, UnitClass("player"))
    return cart.city and offer.gift and not IsSecret(class) and ns.USES_MANA[class] and ns.GOODS.water.ranks[offer.gift] or nil
end

-- A guild mage who gives it away, or else the cheapest mage for the whole order, then free water, then the shortest queue. With `longest`,
-- only mages whose queue is no longer than that, and with nothing lower than `other` has.
local function Pick(longest, other)
    local best
    for name, offer in pairs(offers) do
        local total = Usable(name, offer) and (not longest or offer.queue <= longest and not Worse(offer, other)) and CostAt(offer)
        local pick = total and { name = name, total = total, compared = Compared(offer, total), queue = offer.queue,
            ranks = offer.ranks, gift = GiftFrom(offer), prices = offer,
            guild = offer.guild and total == 0 or false }
        if pick and (not best or Better(pick, best)) then best = pick end
    end
    return best
end

local function ItemName(rank) return (rank.name:gsub("^Conjured ", "")) end

-- The mage with the shortest queue who costs a little more than the cheapest one, if any.
local function PickFaster(cheapest)
    for queue = 0, cheapest.queue - 1 do
        local pick = Pick(queue, cheapest)
        if pick and pick.total <= cheapest.total * FASTER_COST then
            pick.faster = true
            return pick
        end
    end
end

local function CountMages()
    local n = 0
    for name, offer in pairs(offers) do if Usable(name, offer) then n = n + 1 end end
    return n
end

-- The lowest price for one thing, or nil if nobody here has it.
local function Lowest(what, city)
    local low
    for name, offer in pairs(offers) do
        local price = Usable(name, offer) and offer[what]
        if price and (not city or offer.cities[city.name]) and (not low or price < low) then low = price end
    end
    return low
end

-- Did nobody answer? Then the order can go to Trade (Local) or General instead. Our question
-- may still have to wait for the channel after login, but not forever.
local function Alone()
    if active or CountMages() > 0 then return false end
    local open = GetTime() - shopAsk.openedAt
    return open >= LOOK_TIME and not (shopAsk.waiting and open < SOON_TIME)
end

-- "LF mage: 2 stacks of water and a portal to Ironforge, please!" The addons of mages can read it too.
local function RequestText()
    local parts, level = {}, Me()
    for _, good in ipairs(ns.GOOD_LIST) do
        if cart[good] > 0 then parts[#parts + 1] = ns.Stacks(cart[good]) .. " of " .. good end
    end
    if #parts > 0 and level > 0 and level < 60 then parts[#parts] = parts[#parts] .. " (lvl " .. level .. ")" end
    if cart.city then parts[#parts + 1] = "a portal to " .. cart.city.name end
    local final = table.remove(parts)
    return "LF mage: " .. (#parts > 0 and table.concat(parts, ", ") .. " and " or "") .. final .. ", please!"
end

-- Only from a click: the game doesn't allow public messages otherwise.
local postedAt, postedIn = -POST_GAP, nil
local function Post()
    local id, channel = ns.AskChannel()
    if not Alone() or Empty() or not id or ns.ChatLocked() or GetTime() - postedAt < POST_GAP then return end
    postedAt, postedIn, message = GetTime(), channel, nil
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    send(RequestText(), "CHANNEL", nil, id)
end

-- Why nobody can do this order.
local function Problem()
    if CountMages() == 0 then
        if not active and not Alone() then return "Looking for mages..." end
        local _, channel = ns.AskChannel()
        if channel and GetTime() - postedAt < POST_GAP then
            return ("You asked in %s, so a mage may whisper you now. I'll keep looking for mages with this addon too."):format(postedIn)
        elseif channel and Empty() then
            return ("No open mages with this addon here right now. Pick what you need, and you can ask for it in %s."):format(channel)
        elseif channel then
            return ("No open mages with this addon here right now. You can ask in %s instead:\n\"%s\""):format(channel, RequestText())
        end
        return ns.MyCity() and "No open mages with this addon in this city right now. I'll keep looking."
            or "No open mages with this addon in this zone. Try a capital city."
    end
    for _, good in ipairs(ns.GOOD_LIST) do
        if cart[good] > 0 and not Lowest(good) then return "No mage here has " .. good .. " for you right now." end
    end
    if cart.city and not Lowest("portal", cart.city) then return "No mage here can open a portal to " .. cart.city.name .. " right now." end
    return "No mage here can do this whole order. Try splitting it."
end

local function InTheirWay(mage)
    return IsInGroup() and not UnitInParty(mage) and not UnitInRaid(mage)
end

---------------------------------------------------------------- ordering

local function Say(text)
    message = text
    if text and not ns.shop:IsShown() then Print(text) end   -- the window is closed, so use chat
end

local function PlaceOrder(pick)
    local level, guid = Me()
    local map, zone = Zone()
    local city = 0
    for i, other in ipairs(ns.CITIES) do if other == cart.city then city = i end end
    active = { mage = pick.name, total = pick.total, due = pick.total, queue = pick.queue, faster = pick.faster, ranks = pick.ranks, gift = pick.gift, prices = pick.prices, at = GetTime(), id = tostring(math.random(100000, 999999999)) }
    message = "Sending your order to " .. pick.name .. "..."
    To(pick.name, table.concat({ "B", active.id, map, zone, level, guid, cart.water, cart.food, city, pick.total }, "~"))
end

local function Finish()
    lastId, active = active.id, nil
end

-- This mage can't take it. Go on to the next one, unless that costs more, or means a
-- longer wait for someone who chose the shorter queue, or lower water or food.
local function TryNext(why, silent)
    local before = active
    if silent then skipped[before.mage] = GetTime() end
    Finish()
    local pick = before.faster and Pick(before.queue, before)
    if pick and pick.total <= before.total then pick.faster = true else pick = Pick() end
    if pick and pick.total <= before.total and (pick.faster or not before.faster) and not Worse(pick, before) and not InTheirWay(pick.name) then
        PlaceOrder(pick)
    else
        Say(why .. (pick and (" %s can do it for %s. Press Buy if that's fine."):format(pick.name, Money(pick.total)) or ""))
    end
end

local function Buy(faster)
    if active then   -- the button says Cancel now
        if active.cancelling then return end
        To(active.mage, "C~" .. active.id)
        if active.accepted then
            active.cancelling = GetTime()
            message = "Cancelling..."
        else
            Finish()
            message = "Order cancelled."
        end
        return
    end
    local pick = not Empty() and Pick()
    if pick and faster then pick = PickFaster(pick) end
    if pick and not InTheirWay(pick.name) then PlaceOrder(pick) end
end

---------------------------------------------------------------- receiving

local function Split(text)
    local parts = {}
    for part in (text .. "~"):gmatch("([^~]*)~") do parts[#parts + 1] = part end
    return parts
end

local function Whole(text)
    local n = text and text:match("^%d+$") and #text <= 10 and tonumber(text)
    return n or nil
end

local function GoodGuid(text) return text and text:match("^%a+%-[%w%-]+$") or nil end

local on = {}

-- A buyer asks who is open. Only mages in the same zone answer.
function on.Q(p, sender)
    if p[2] == shopAsk.token or p[2] == priceAsk.token then return end   -- our own
    if not ns.GetDB() or not SameZone(p[3] or "0", p[4] or "") then return end
    if answered[sender] and GetTime() - answered[sender] < 3 then return end
    local offer = ns.ShopOffer(sender, GoodGuid(p[6]), Whole(p[5]))
    if not offer then return end
    answered[sender] = GetTime()
    local cities = ""
    for i, city in ipairs(ns.CITIES) do if offer.cities[city.name] then cities = cities .. i end end
    To(sender, table.concat({ "O", p[2], offer.water or "-", offer.food or "-", offer.portal or "-", cities, offer.queue,
        offer.ranks.water or "-", offer.ranks.food or "-", offer.gift or "-",
        offer.guild and "1" or "-" }, "~"))
end

-- A mage answers with their prices.
function on.O(p, sender)
    local list = p[2] == shopAsk.token and offers or p[2] == priceAsk.token and market
    if not list then return end
    local offer = { water = Whole(p[3]), food = Whole(p[4]), portal = Whole(p[5]), cities = {},
        queue = Whole(p[7]), at = GetTime(), ranks = {}, gift = Whole(p[10]), guild = p[11] == "1" }
    for i, good in ipairs(ns.GOOD_LIST) do
        local rank = Whole(p[7 + i])
        if rank and ns.GOODS[good].ranks[rank] then offer.ranks[good] = rank end
    end
    if not offer.queue then return end
    for i in (p[6] or ""):gmatch("%d") do
        local city = ns.CITIES[tonumber(i)]
        if city then offer.cities[city.name] = true end
    end
    list[sender] = offer
end

-- A buyer orders from us.
function on.B(p, sender)
    local id, level, water, food, city, total = Whole(p[2]), Whole(p[5]), Whole(p[7]), Whole(p[8]), Whole(p[9]), Whole(p[10])
    if not ns.GetDB() or not (id and water and food and city and total) then return end
    if ordered[sender] and GetTime() - ordered[sender] < 3 then return end   -- nobody clicks that fast
    ordered[sender] = GetTime()
    local result, info
    if not SameZone(p[3], p[4]) then
        info = "This mage is in another zone now."
    else
        result, info = ns.ShopOrder({ name = sender, guid = GoodGuid(p[6]), level = level and level > 0 and level or nil,
            items = { water = water, food = food }, city = ns.CITIES[city], total = total, id = p[2] })
    end
    To(sender, result and ("A~%s~%d~%d~%s"):format(p[2], result, info, (select(2, Me()))) or ("N~%s~%s"):format(p[2], info))
end

function on.C(p, sender) if ns.GetDB() then ns.ShopCancel(sender, p[2]) end end
function on.U(p, sender) if ns.GetDB() then ns.ShopUnknown(sender, p[2]) end end

-- The mage took our order.
function on.A(p)
    if not active or p[2] ~= active.id then return end
    active.accepted = true
    local total = Whole(p[3]) or active.total
    if total ~= active.total then active.prices = nil end   -- they lowered something, but we don't know what
    active.total, active.due = total, total
    local place = Whole(p[4]) or 1
    ShowToast(active.mage, GoodGuid(p[5]))
    Say(("%s has your order. %s Accept the group invite."):format(active.mage, place <= 1 and "You're next!" or place == 2 and "1 order is ahead of yours." or (place - 1) .. " orders are ahead of yours."))
end

function on.N(p)
    if not active or p[2] ~= active.id then return end
    offers[active.mage] = nil
    shopAsk.at = math.min(shopAsk.at, GetTime() - ASK_EVERY + 2)   -- look again soon
    TryNext((p[3] or "This mage can't take your order."):gsub("|", ""), false)
end

-- News about our order: whatever would have been whispered otherwise.
function on.S(p, sender, text)
    if active and p[2] == active.id then
        Say(active.mage .. ": " .. (text:match("^S~%d+~(.*)$") or ""):gsub("|", ""))
    elseif p[2] ~= lastId then
        To(sender, "U~" .. (p[2] or ""))   -- we forgot about it, so they'll whisper instead
    end
end

-- What is still to pay: we paid, or they changed the price.
function on.T(p)
    if active and p[2] == active.id then active.due = Whole(p[3]) or active.due end
end

-- They keep an order we already paid for.
function on.K(p)
    if active and p[2] == active.id then active.cancelling = nil end
end

function on.D(p)
    if not active or p[2] ~= active.id then return end
    local cancelled = active.cancelling
    if p[3] == "away" and not cancelled then   -- keep what we still want, to order it from someone else
        offers[active.mage] = nil
        cart.water, cart.food, cart.city = Whole(p[4]) or 0, Whole(p[5]) or 0, ns.CITIES[Whole(p[6]) or 0]
        released = active.mage .. " is away, so they let your order go."
        message = released
        Finish()
        if not ns.shop:IsShown() then Print("your order is still filled in. Open the shop to get it from another mage.") end
        return
    end
    if cancelled then message = "Order cancelled." elseif not message then message = "This order is closed." end
    Finish()
    if not cancelled then cart.water, cart.food, cart.city = 0, 0, nil end
end

local function Handle(text, sender)
    local parts = Split(text)
    if on[parts[1]] then
        on[parts[1]](parts, sender, text)
        Update()
    end
end

-- Called by Core.lua, on the mage's side.
function ns.ShopStatus(name, buyer, text)
    buyer.last = text
    To(name, "S~" .. buyer.id .. "~" .. text)
end

function ns.ShopDue(name, buyer) To(name, ("T~%s~%d"):format(buyer.id, buyer.due)) end
function ns.ShopKept(name, buyer) To(name, "K~" .. buyer.id) end
function ns.ShopDone(name, buyer) To(name, "D~" .. buyer.id) end

-- We went AFK. `left` is what they still wanted.
function ns.ShopReleased(name, buyer, left)
    local city = 0
    for i, other in ipairs(ns.CITIES) do if other == left.city then city = i end end
    To(name, ("D~%s~away~%d~%d~%d"):format(buyer.id, left.water, left.food, city))
end

---------------------------------------------------------------- asking who is open

local function Question(ask)
    local level, guid = Me()
    if ask == priceAsk then level, guid = LIST_LEVEL, "" end   -- not our own guild or level price
    local map, zone = Zone()
    return table.concat({ "Q", ask.token, map, zone, level, guid }, "~")
end

-- Everyone in the channel hears the question. It waits for as long as we aren't in there.
local function SendQuestions()
    for _, ask in ipairs({ shopAsk, priceAsk }) do
        if ask.waiting then
            local id = ChannelId()
            if not id then Join() return end
            if GetTime() - sentAt < ASK_GAP then return end
            if Send("CHANNEL", id, Question(ask)) then
                ask.waiting, ask.at, sentAt = false, GetTime(), GetTime()
            end
            return
        end
    end
end

-- Asks right away when a window opens, unless we just did.
local function Open(ask)
    ask.openedAt = GetTime()
    if GetTime() - ask.at > ASK_SOON then ask.waiting = true end
    SendQuestions()
end

-- Asks again now and then while the window is open, and more often until someone answers.
local function KeepAsking(ask, open, found)
    if not open then ask.waiting = false return end
    local every = not found and GetTime() - ask.openedAt < SOON_TIME and ASK_SOON or ASK_EVERY
    if GetTime() - ask.at >= every then ask.waiting = true end
end

-- For the gold coins in the settings window, whose own window is ns.priceWindow.
function ns.AskPrices() Open(priceAsk) end

-- What the other mages here ask for one thing: how many give it away, the lowest and
-- highest price of the rest, and whether answers may still come in.
function ns.MarketPrices(what)
    local free, low, high = 0, nil, nil
    for _, offer in pairs(market) do
        local price = GetTime() - offer.at <= OFFER_AGE and offer[what]
        if price == 0 then
            free = free + 1
        elseif price then
            low, high = math.min(low or price, price), math.max(high or price, price)
        end
    end
    return free, low, high, priceAsk.waiting or GetTime() - priceAsk.openedAt < 4
end

local function Tick()
    local now = GetTime()
    Join()
    StepAside()
    KeepAsking(shopAsk, ns.shop:IsShown(), CountMages() > 0)
    KeepAsking(priceAsk, ns.priceWindow:IsShown(), next(market) ~= nil)
    SendQuestions()
    if active and not active.accepted and now - active.at > ANSWER_WAIT then
        To(active.mage, "C~" .. active.id)   -- in case it did arrive
        TryNext(active.mage .. " didn't answer.", true)
    elseif active and active.cancelling and now - active.cancelling > ANSWER_WAIT then
        Finish()
        message = "Order cancelled."
    end
    UpdateToast()
    UpdateTracker()
    if ns.shop:IsShown() then Update() end
end

---------------------------------------------------------------- the window

local shop = CreateFrame("Frame", "VendingMachineShop", UIParent, "BackdropTemplate")
ns.shop = shop
shop:SetSize(520, 356)
shop:SetPoint("CENTER", 0, 80)
shop:SetFrameStrata("HIGH")
local BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
shop:SetBackdrop(BACKDROP)
shop:SetBackdropColor(0.05, 0.08, 0.15, 0.95)
shop:SetClampedToScreen(true)
shop:SetMovable(true)
shop:EnableMouse(true)
shop:RegisterForDrag("LeftButton")
shop:SetScript("OnDragStart", function(self) self:StartMoving() end)
shop:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
shop:Hide()
table.insert(UISpecialFrames, "VendingMachineShop")   -- Escape closes it

local close = CreateFrame("Button", nil, shop, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -2, -2)

local function Text(parent, font, x, y, width)
    local text = parent:CreateFontString(nil, "OVERLAY", font)
    text:SetPoint("TOPLEFT", x, y)
    text:SetWidth(width)
    text:SetJustifyH("LEFT")
    return text
end

local heading = Text(shop, "GameFontNormalLarge", 14, -14, 380)
Text(shop, "GameFontNormal", 16, -42, 200):SetText("Portals")
-- Their place depends on how many portals are listed.
local goodsHeading = Text(shop, "GameFontNormal", 16, -170, 200)
goodsHeading:SetText("Water and food")
local divider = shop:CreateTexture(nil, "ARTWORK")
divider:SetSize(200, 1)
divider:SetColorTexture(1, 0.82, 0, 0.3)

local basket = CreateFrame("Frame", nil, shop, "BackdropTemplate")
basket:SetSize(280, 240)
basket:SetPoint("TOPLEFT", 228, -40)
basket:SetBackdrop(BACKDROP)
basket:SetBackdropColor(0, 0, 0, 0.5)
Text(basket, "GameFontNormal", 12, -10, 190):SetText("Your order")
local offerText = Text(basket, "GameFontHighlightSmall", 12, -126, 256)
local totalText = Text(basket, "GameFontNormal", 12, -156, 256)
local status = Text(shop, "GameFontHighlight", 16, -292, 488)

local buy = CreateFrame("Button", "VendingMachineShopBuy", basket, "UIPanelButtonTemplate")
buy:SetSize(256, 28)
buy:SetPoint("BOTTOMLEFT", 12, 10)
-- Without open mages this button asks in chat instead. A click right after it changed was
-- meant for what it said before, so that one does nothing.
buy.changedAt = -60
buy:SetScript("OnClick", function()
    if GetTime() - buy.changedAt >= 1 then
        if buy.asks then Post() else Buy() end
    end
    Update()
end)

-- Above the Buy button, which never moves: nobody should pay more by accident.
local faster = CreateFrame("Button", "VendingMachineShopFaster", basket, "UIPanelButtonTemplate")
faster:SetSize(256, 28)
faster:SetPoint("BOTTOMLEFT", 12, 42)
faster:SetScript("OnClick", function()
    if active then return end
    Buy(true)
    Update()
end)
faster:Hide()


local function AddItemButton(name, icon, click)
    local button = CreateFrame("Button", "VendingMachineShop" .. name, shop, "UIPanelButtonTemplate")
    button:SetSize(200, 28)
    local picture = button:CreateTexture(nil, "OVERLAY")
    picture:SetSize(18, 18)
    picture:SetPoint("LEFT", 7, 0)
    if icon then picture:SetTexture(icon) end
    button.picture = picture
    button:SetScript("OnClick", function()
        if active then return end
        message = nil
        click()
        Update()
    end)
    return button
end

local cityButtons, goodButtons = {}, {}
for _, city in ipairs(ns.CITIES) do
    local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(city.spell)
    cityButtons[#cityButtons + 1] = AddItemButton(city.name:gsub(" ", ""), icon, function() cart.city = city end)
end
for _, good in ipairs(ns.GOOD_LIST) do
    goodButtons[good] = AddItemButton(good, nil, function()
        if cart.water + cart.food < ns.MAX_ORDER then
            cart[good] = cart[good] + 1
        else
            message = ("One order is at most %d stacks."):format(ns.MAX_ORDER)
        end
    end)
end

-- One line per thing in the order, with a button to take it out again.
local lines = {}
local giftText = Text(basket, "GameFontHighlightSmall", 20, -56, 236)   -- goes below the portal
local KINDS = { "city", "water", "food" }
local added = {}   -- the kinds in the order, first added first
for _, what in ipairs(KINDS) do
    local line = CreateFrame("Frame", "VendingMachineShopLine" .. what, basket)
    line:SetSize(256, 22)
    line.text = Text(line, "GameFontHighlight", 0, -4, 160)
    line.cost = Text(line, "GameFontHighlight", 160, -4, 70)
    line.cost:SetJustifyH("RIGHT")
    line.less = CreateFrame("Button", nil, line, "UIPanelButtonTemplate")
    line.less:SetSize(22, 20)
    line.less:SetPoint("RIGHT", 0, 0)
    line.less:SetText("-")
    line.less:SetScript("OnClick", function()
        if active then return end
        message = nil
        if what == "city" then cart.city = nil else cart[what] = math.max(0, cart[what] - 1) end
        Update()
    end)
    lines[what] = line
end

-- Every click ends in Update, so at most one kind is new at a time.
local function SortLines(gift)
    local function InCart(what) return what == "city" and cart.city ~= nil or what ~= "city" and cart[what] > 0 end
    local listed = {}
    for i = #added, 1, -1 do
        if InCart(added[i]) then listed[added[i]] = true else table.remove(added, i) end
    end
    for _, what in ipairs(KINDS) do
        if InCart(what) and not listed[what] then added[#added + 1] = what end
        lines[what]:SetShown(InCart(what))
    end
    giftText:SetText(gift and "+ 1 free stack of " .. ItemName(gift) or "")
    local y = -34
    for _, what in ipairs(added) do
        lines[what]:SetPoint("TOPLEFT", 12, y)
        y = y - 24
        if what == "city" and gift then
            giftText:SetPoint("TOPLEFT", 20, y + 2)
            y = y - 16
        end
    end
end

-- Gray when no mage here has it. Prices are for the whole order, so they aren't shown here.
local function Label(text, available) return available and text or "|cff808080" .. text .. "|r" end

-- The popup once a mage has our order: on top of the shop window, just as wide, and moving along with it.
local toast = CreateFrame("Button", "VendingMachineShopToast", UIParent, "BackdropTemplate")
toast:SetHeight(64)
toast:SetPoint("BOTTOMLEFT", shop, "TOPLEFT", 0, -2)
toast:SetPoint("BOTTOMRIGHT", shop, "TOPRIGHT", 0, -2)
toast:SetFrameStrata("HIGH")   -- the game's own invite question stays in front
toast:SetBackdrop(BACKDROP)
toast:SetBackdropColor(0.05, 0.08, 0.15, 0.95)
toast:SetScript("OnClick", function(self) self:Hide() end)
-- Keep room for it when the shop is at the top edge of the screen.
toast:SetScript("OnShow", function() shop:SetClampRectInsets(0, 0, 62, 0) end)
toast:SetScript("OnHide", function() shop:SetClampRectInsets(0, 0, 0, 0) end)
toast:Hide()
local portrait = toast:CreateTexture(nil, "ARTWORK")
portrait:SetSize(46, 46)
portrait:SetPoint("LEFT", 10, 0)
local toastText = toast:CreateFontString(nil, "OVERLAY", "GameFontNormal")
toastText:SetPoint("LEFT", 68, 0)
toastText:SetWidth(380)
toastText:SetJustifyH("LEFT")

-- The game only has a portrait of people near us or in our group.
local function UnitOf(guid)
    if not guid then return nil end
    for _, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
        local other = UnitGUID(unit)
        if not IsSecret(other) and other == guid then return unit end
    end
    return UnitTokenFromGUID and UnitTokenFromGUID(guid) or nil
end

local function Draw()
    local unit = UnitOf(toast.guid)
    if unit and SetPortraitTexture then
        SetPortraitTexture(portrait, unit)
        toast.drawn = true
    end
end

function ShowToast(name, guid)
    toast.guid, toast.drawn, toast.at = guid or false, false, GetTime()
    portrait:SetTexture("Interface\\Icons\\ClassIcon_Mage")   -- until we can see them
    Draw()
    toastText:SetText("You ordered from " .. name)
    toast:Show()
end

function UpdateToast()
    if not toast:IsShown() then return end
    if GetTime() - toast.at > TOAST_TIME then toast:Hide() elseif not toast.drawn then Draw() end
end

---------------------------------------------------------------- the reminder

-- What we ordered and still have to pay, on screen while the shop window is closed.
local tracker = CreateFrame("Button", "VendingMachineShopTracker", UIParent, "BackdropTemplate")
tracker:SetSize(250, 100)
tracker:SetPoint("TOP", 0, -140)
tracker:SetFrameStrata("MEDIUM")
tracker:SetBackdrop(BACKDROP)
tracker:SetBackdropColor(0.05, 0.08, 0.15, 0.9)
tracker:SetClampedToScreen(true)
tracker:SetMovable(true)
tracker:RegisterForDrag("LeftButton")
tracker:SetScript("OnDragStart", function(self) self:StartMoving() end)
tracker:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relative, x, y = self:GetPoint()
    if VendingMachineDB then VendingMachineDB.trackerPosition = { point, relative, x, y } end
end)
tracker:SetScript("OnClick", function()
    GameTooltip:Hide()
    if not shop:IsShown() then ns.ToggleShop() end
    UpdateTracker()
end)
tracker:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Your order")
    GameTooltip:AddLine("Click: open the shop, where you can cancel", 1, 1, 1)
    GameTooltip:AddLine("Drag: move this", 1, 1, 1)
    GameTooltip:Show()
end)
tracker:SetScript("OnLeave", function() GameTooltip:Hide() end)
tracker:Hide()
tracker.title = Text(tracker, "GameFontNormal", 10, -10, 210)
tracker.title:SetWordWrap(false)
tracker.list = Text(tracker, "GameFontHighlightSmall", 10, -28, 230)
tracker.pay = Text(tracker, "GameFontNormal", 10, -56, 230)
tracker.news = Text(tracker, "GameFontHighlightSmall", 10, -74, 230)
local dismiss = CreateFrame("Button", "VendingMachineShopTrackerClose", tracker, "UIPanelCloseButton")
dismiss:SetSize(22, 22)
dismiss:SetPoint("TOPRIGHT", -2, -2)
dismiss:SetScript("OnClick", function()
    tracker.dismissed = active and active.id   -- the next order shows it again
    tracker:Hide()
end)

local function ToPay()
    return active.due == 0 and active.total > 0 and "Nothing left to pay" or "To pay: " .. Money(active.due)
end

function UpdateTracker()
    if not active or shop:IsShown() or tracker.dismissed == active.id then tracker:Hide() return end
    local list = {}
    for _, what in ipairs(added) do
        list[#list + 1] = what == "city" and cart.city and "Portal to " .. cart.city.name
            or what ~= "city" and ns.Stacks(cart[what]) .. " " .. ItemName(ItemFor(what, active)) or nil
        if what == "city" and active.gift then list[#list + 1] = "+ 1 free stack of " .. ItemName(active.gift) end
    end
    tracker.title:SetText("Your order from " .. active.mage)
    tracker.list:SetText(table.concat(list, "\n"))
    tracker.pay:SetText(ToPay())
    tracker.news:SetText(message or "")
    local y = -28
    for _, text in ipairs({ tracker.list, tracker.pay, tracker.news }) do
        text:SetPoint("TOPLEFT", 10, y)
        y = y - text:GetStringHeight() - 6
    end
    tracker:SetHeight(4 - y)
    tracker:Show()
end

function Update()
    UpdateTracker()
    local _, zone = Zone()
    heading:SetText("Vending Machine  |cffa0a0a0" .. zone .. "|r")

    local y = -62
    local function Place(button, available)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", 16, y)
        button:SetEnabled(not active and available)
        y = y - 32
    end
    local alone = Alone()   -- then everything can be picked, to ask for it in chat
    local reachable = {}
    for _, city in ipairs(Cities()) do reachable[city] = true end
    if cart.city and not reachable[cart.city] and not active then cart.city = nil end   -- we're there now
    for i, city in ipairs(ns.CITIES) do
        local button = cityButtons[i]
        button:SetShown(reachable[city] or false)
        if reachable[city] then
            -- One portal per order: the rest waits until this one is taken out again.
            local found = alone or Lowest("portal", city) ~= nil
            button:SetText(Label(city.name, found and (not cart.city or cart.city == city)))
            Place(button, found and not cart.city)
        end
    end
    divider:SetPoint("TOPLEFT", 16, y - 10)
    goodsHeading:SetPoint("TOPLEFT", 16, y - 25)
    y = y - 46
    for _, good in ipairs(ns.GOOD_LIST) do
        local item, button = ItemFor(good), goodButtons[good]
        button:SetText(Label(ItemName(item) .. " x20", alone or Lowest(good)))
        if button.item ~= item and C_Item and C_Item.GetItemIconByID then
            button.item = item
            button.picture:SetTexture(C_Item.GetItemIconByID(item.item))
        end
        Place(goodButtons[good], alone or Lowest(good) ~= nil)
    end

    local pick = active or not Empty() and Pick() or nil
    -- What each line costs at this mage.
    local prices = pick and pick.prices
    local function ShowCost(line, amount, price)
        local cost = prices and price and amount * price
        line.cost:SetText(cost and (cost > 0 and Money(cost) or "free") or "")
    end
    ShowCost(lines.city, cart.city and 1 or 0, prices and prices.portal)
    for _, good in ipairs(ns.GOOD_LIST) do ShowCost(lines[good], cart[good], prices and prices[good]) end
    SortLines(pick and pick.gift)
    lines.city.text:SetText(cart.city and "Portal to " .. cart.city.name or "")
    for _, good in ipairs(ns.GOOD_LIST) do
        lines[good].text:SetText(ns.Stacks(cart[good]) .. " " .. ItemName(ItemFor(good, pick)))
    end
    for _, line in pairs(lines) do line.less:SetEnabled(not active) end

    faster:Hide()
    local _, channel = ns.AskChannel()
    local asks = alone and channel ~= nil
    if asks ~= (buy.asks or false) then buy.asks, buy.changedAt = asks, GetTime() end
    if active then
        offerText:SetText("From " .. active.mage)
        totalText:SetText(ToPay())
        buy:SetText(active.cancelling and "Cancelling..." or "Cancel order")
        buy:SetEnabled(not active.cancelling)
        status:SetText(message or "")
        return
    end
    local blocked = pick and InTheirWay(pick.name)
    local kind = pick and pick.guild and "Your guild" or "Cheapest"
    offerText:SetText(pick and ("%s: %s, %d in their queue"):format(kind, pick.name, pick.queue) or "")
    totalText:SetText(pick and "Total: " .. Money(pick.total) or "")
    buy:SetText("Buy")
    local quick = pick and PickFaster(pick)
    if quick then
        offerText:SetText(("Shorter queue: %s, %d waiting\n%s: %s, %d waiting"):format(quick.name, quick.queue, kind, pick.name, pick.queue))
        totalText:SetText("")
        faster:SetText("Shorter queue: " .. Money(quick.total))
        faster:SetEnabled(not InTheirWay(quick.name))
        faster:Show()
        buy:SetText(kind .. ": " .. Money(pick.total))
    end
    buy:SetEnabled(pick ~= nil and not blocked)
    if asks then
        local wait = math.ceil(POST_GAP - (GetTime() - postedAt))
        buy:SetText(wait > 0 and ("Ask again in %d"):format(wait) or "Ask in " .. channel)
        buy:SetEnabled(wait <= 0 and not Empty() and not ns.ChatLocked())
    end
    status:SetText(message and message == released and message .. "\n" .. (blocked and "Leave the group first, so another mage can invite you."
            or pick and "You can order it from " .. pick.name .. " instead." or not Empty() and Problem() or "")
        or blocked and "You're in a group. Leave it first, so the mage can invite you."
        or message and asks and not Empty() and message .. "\n" .. Problem()   -- they have to see what they'd post
        or message
        or not Empty() and not pick and Problem()
        or CountMages() == 0 and Problem()
        or Empty() and ("%d %s open here. Water and food come in stacks of 20.\nVending Machine will find the cheapest option for your order."):format(CountMages(), CountMages() == 1 and "mage is" or "mages are")
        or "")
end

function ns.ToggleShop()
    shop:SetShown(not shop:IsShown())
    if not shop:IsShown() then return end
    if not active then message = nil end
    Open(shopAsk)
    Update()
end

---------------------------------------------------------------- commands and events

function ns.commands.shop() ns.ToggleShop() end

local events = CreateFrame("Frame", "VendingMachineShopEvents")
events:SetScript("OnEvent", function(_, event, prefix, text, _, sender)
    if event == "PLAYER_LOGIN" then
        loginAt = GetTime()
        local spot = VendingMachineDB and VendingMachineDB.trackerPosition
        if spot then
            tracker:ClearAllPoints()
            tracker:SetPoint(spot[1], UIParent, spot[2], spot[3], spot[4])
        end
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
        C_Timer.NewTicker(0.5, Tick)
    elseif event == "ZONE_CHANGED_NEW_AREA" then   -- other mages here
        offers, market = {}, {}
        shopAsk.at, shopAsk.openedAt = -60, GetTime()
        priceAsk.at, priceAsk.openedAt = -60, GetTime()
    elseif not IsSecret(prefix) and prefix == PREFIX and not IsSecret(text) and not IsSecret(sender) and text and sender then
        Handle(text, Ambiguate(sender, "none"))
    end
end)
for _, event in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_ADDON", "ZONE_CHANGED_NEW_AREA" }) do events:RegisterEvent(event) end

-- Nobody needs to read that we joined our own channel.
local addFilter = ChatFrame_AddMessageEventFilter or ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter
if addFilter then
    addFilter("CHAT_MSG_CHANNEL_NOTICE", function(_, _, ...)
        local name = select(4, ...)
        return not IsSecret(name) and type(name) == "string" and name:find(CHANNEL, 1, true) ~= nil
    end)
end
