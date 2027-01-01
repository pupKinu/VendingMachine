local ADDON, ns = ...

local MAX_STACKS = ns.MAX_STACKS
local PREFIX = "[Vending Machine] "
local MAX_TEXT = 255 - #PREFIX   -- what fits in one chat message after the prefix
local TALK_TIMEOUT = 600    -- seconds we remember an unfinished conversation
local READY_TIMEOUT = 300   -- seconds a buyer has to show up once it's their turn
local TRADE_REPEAT = 1800   -- seconds before we whisper the same trade chat buyer again
local TRADE_GAP = 5         -- seconds between whispers to trade chat buyers
local AD_GAP = 60           -- seconds between ads
local CLICK_PAUSE = 2       -- seconds after the last click on a chat request
local LOW_RUNES = 3         -- warn from this many runes down
local REPLY_LIMIT = 12      -- answers to one person per TALK_TIMEOUT

local db
local orders = {}           -- the queue, first come first served
local talks = {}            -- [name] = what we know so far about an unfinished order
local replies = {}          -- [name] = { count, first }
local approached = {}       -- [name] = when we answered them from trade chat
local lastApproach = -TRADE_REPEAT
local lastAd = { CHANNEL = -AD_GAP, YELL = -AD_GAP }
local session = { gold = 0, stacks = 0, portals = 0 }
local trade, lastTrade      -- the open trade, and the one that just closed
local drinkingUntil = 0
local loadingUntil = 0
local cursorIsOurs = false
local autoMove = true       -- turned off if the game blocks moving items from a timer
local merge = { untilTime = 0, tries = 0 }   -- combining partial stacks
local action = { kind = "none", label = "" }
local Refresh

---------------------------------------------------------------- helpers

local function Print(text)
    print("|cff69ccf0Vending Machine:|r " .. text)
end

-- Forever can hand addons "secret" values that must not be inspected.
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function Money(copper)
    local g = math.floor(copper / 10000)
    local s = math.floor(copper / 100) % 100
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 then parts[#parts + 1] = c .. "c" end
    return #parts > 0 and table.concat(parts, " ") or "free"
end

-- "1g50s" -> 15000. Returns nil for anything that isn't clearly an amount.
local function ParseMoney(text)
    text = text:lower():gsub("%s", "")
    if text == "free" or text == "0" then return 0 end
    if text == "" or text:gsub("%d+[gsc]", "") ~= "" then return nil end
    local total = 0
    for amount, unit in text:gmatch("(%d+)([gsc])") do
        total = total + tonumber(amount) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
    end
    return total
end

local function Stacks(n)
    return n .. (n == 1 and " stack" or " stacks")
end

-- The game can stop addons from chatting for a while.
local function ChatLocked()
    return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() or false
end

-- People who ordered in the shop window: [name] = { id, live, whisper, due }. They
-- read our messages there, until they whisper us themselves.
ns.shopBuyers = {}

local function Whisper(name, text)
    if ChatLocked() then return end
    ns.sentAt = GetTime()
    local buyer = ns.shopBuyers[name]
    if buyer and not buyer.whisper then ns.ShopStatus(name, buyer, text) return end
    if #text > MAX_TEXT then   -- cut, but not halfway through a special character
        text = text:sub(1, MAX_TEXT):gsub("[\192-\255][\128-\191]*$", "")
    end
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    send(PREFIX .. text, "WHISPER", nil, name)
end

-- For answers to incoming whispers: limited, so two bots can't loop forever.
local function Reply(name, text)
    local now = GetTime()
    local r = replies[name]
    if not r or now - r.first > TALK_TIMEOUT then
        r = { count = 0, first = now }
        replies[name] = r
    end
    if r.count >= REPLY_LIMIT then return end
    r.count = r.count + 1
    Whisper(name, text)
end

---------------------------------------------------------------- who is who

-- Names can't be compared safely: Forever has surnames, and UnitName returns
-- the surname where other versions return the realm. The GUID is always exact.
local function Person(unit)
    local name, surname = UnitName(unit)
    local guid = UnitGUID(unit)
    if not name or IsSecret(name) then return nil end
    -- With a surname, the first name alone could reach someone else.
    local complete = not IsSecret(surname) and (not surname or surname == "")
    return { name = name, guid = not IsSecret(guid) and guid or nil, canWhisper = complete }
end

local function SamePerson(a, b)
    if not a or not b then return false end
    if a.guid and b.guid then return a.guid == b.guid end
    return a.name:match("^[^%-%s]+") == b.name:match("^[^%-%s]+")
end

-- A unit we can act on, if this player is close enough for the game to show them.
local function UnitFor(guid)
    return guid and UnitTokenFromGUID and UnitTokenFromGUID(guid) or nil
end

local function LevelOf(guid)
    if not guid then return nil end
    local level = select(8, GetPlayerInfoByGUID(guid))
    if IsSecret(level) or type(level) ~= "number" or level <= 0 then
        local unit = UnitFor(guid)
        level = unit and UnitLevel(unit)
    end
    return not IsSecret(level) and level and level > 0 and level or nil
end

-- Does this player's class drink water? If the game doesn't say, we assume not.
local USES_MANA = { MAGE = true, PRIEST = true, WARLOCK = true, DRUID = true, PALADIN = true, SHAMAN = true, HUNTER = true }
ns.USES_MANA = USES_MANA
local function UsesMana(guid)
    if not guid then return false end
    local class = select(2, GetPlayerInfoByGUID(guid))
    return not IsSecret(class) and USES_MANA[class] or false
end

local function IsBlocked(name, guid)
    for _, entry in ipairs(db.blocked) do
        if (guid and entry.guid == guid) or (name and entry.name:lower() == name:lower()) then return true end
    end
    return false
end

---------------------------------------------------------------- goods and bags

local function KnowsSpell(id)
    if IsPlayerSpell and IsPlayerSpell(id) then return true end
    if C_SpellBook and C_SpellBook.IsSpellKnown then return C_SpellBook.IsSpellKnown(id) end
    return IsSpellKnown ~= nil and IsSpellKnown(id)
end

local function UseLevel(rank)
    local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
    local level = getInfo and select(5, getInfo(rank.item))
    return level and level > 0 and level or rank.level
end
ns.UseLevel = UseLevel

-- Best water or food we can make that someone of this level can use (nil = any level).
local function BestRank(good, level)
    local ranks = ns.GOODS[good].ranks
    local known = false
    for i = #ranks, 1, -1 do
        local rank = ranks[i]
        known = known or KnowsSpell(rank.spell)   -- knowing a rank implies the lower ones
        if known and (not level or UseLevel(rank) <= level) then return rank end
    end
end

local function Sells(good)
    return db[ns.GOODS[good].sell] and BestRank(good) ~= nil
end

-- Nobody pays in Free Mode, or when we don't sell for gold.
function ns.IsFree() return db.free or not db.charge end

-- How much of the full price water or food for this level costs, in percent.
function ns.LevelPercent(level)
    for _, step in ipairs(ns.LEVEL_PRICES) do
        if level < step.below then return step.percent end
    end
    return 100
end

-- What this player pays. The price goes by the water or food they get, not by their
-- own level.
local function PricesFor(guid, level)
    local guild = not ns.IsFree() and db.guildFree and guid and IsGuildMember and IsGuildMember(guid) or false
    local free = ns.IsFree() or guild
    local prices = { guild = guild, portal = free and 0 or db.portalPrice }
    for _, good in ipairs(ns.GOOD_LIST) do
        local price, rank = db[ns.GOODS[good].price], db.levelPrices and BestRank(good, level)
        if rank then price = math.floor(price * ns.LevelPercent(UseLevel(rank)) / 100 + 0.5) end
        prices[good] = free and 0 or price
    end
    return prices
end

local function StackSize(item)
    return C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(item) or 20
end

local function ScanBags(item)
    local size = StackSize(item)
    local full, partial, free, firstBag, firstSlot, parts = 0, 0, 0, nil, nil, {}
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if not info then
                free = free + 1
            elseif info.itemID == item and not info.isLocked then
                if info.stackCount >= size then
                    full = full + 1
                    if not firstBag then firstBag, firstSlot = bag, slot end
                else
                    partial = partial + 1
                    parts[partial] = { bag = bag, slot = slot, count = info.stackCount }
                end
            end
        end
    end
    return { full = full, partial = partial, free = free, bag = firstBag, slot = firstSlot, parts = parts }
end

local function ManaPercent()
    local mana, max = UnitPower("player", 0), UnitPowerMax("player", 0)
    if IsSecret(mana) or IsSecret(max) or not max or max == 0 then return nil end
    return mana / max * 100
end

local function OutOfMana(spell)
    local check = C_Spell and C_Spell.IsSpellUsable or IsUsableSpell
    local _, noMana = check(spell)
    return not IsSecret(noMana) and noMana
end

local function OwnDrink()
    local level = UnitLevel("player")
    local ranks = ns.GOODS.water.ranks
    for i = #ranks, 1, -1 do
        local rank = ranks[i]
        if UseLevel(rank) <= level then
            local bags = ScanBags(rank.item)
            if bags.full + bags.partial > 0 then return rank end
        end
    end
end

---------------------------------------------------------------- portals

local function RuneCount()
    return (C_Item and C_Item.GetItemCount or GetItemCount)(ns.RUNE_OF_PORTALS)
end

-- The legacy talent Reagent Economy makes portals need no rune. The game doesn't
-- tell addons about it directly, but without runes a portal is only usable with it.
-- A portal can be unusable for other reasons too, so one "yes" is remembered
-- (db.noRunes) until a rune disappears from our bags.
local lastCount
local function Runes()
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo("Reagent Economy")
    if info and info.spellID and KnowsSpell(info.spellID) then return math.huge end
    local count = RuneCount()
    if lastCount and count < lastCount then db.noRunes = nil end
    lastCount = count
    if count > 0 then return count end
    if db.noRunes then return math.huge end
    local check = C_Spell and C_Spell.IsSpellUsable or IsUsableSpell
    for _, city in ipairs(ns.CITIES) do
        if KnowsSpell(city.spell) then
            local usable = check(city.spell)
            if not IsSecret(usable) and usable then
                db.noRunes = true
                return math.huge
            end
        end
    end
    return 0
end

local function MyCity()
    local zone = GetZoneText()
    if IsSecret(zone) or not zone then return nil end
    for _, city in ipairs(ns.CITIES) do
        if zone:lower():find(city.name:lower(), 1, true) then return city end
    end
end

-- On a flight path we only pass through zones, so we can't serve anyone there.
function ns.Flying()
    local flying = UnitOnTaxi and UnitOnTaxi("player")
    return not IsSecret(flying) and flying and true or false
end

-- Do we take new orders, from the shop and by whisper? `db.provider` is "off",
-- "city" or "always". Whoever is in the queue already is still served when closed.
function ns.IsOpen()
    return db and db.on and not ns.away and not ns.Flying() and (db.provider == "always" or db.provider == "city" and MyCity() ~= nil) or false
end

function ns.ClosedReason()
    return not db.on and "Paused" or db.provider == "off" and "Closed: not a provider"
        or ns.Flying() and "Closed: on a flight path" or ns.away and "Closed: you're away" or "Closed: not in a city"
end

-- The cities we can open a portal to, without the one we're in. If that is the
-- only one we know, it is listed after all. Returns nil if we know none.
local function CityList()
    local names, here = {}, MyCity()
    for _, city in ipairs(ns.CITIES) do
        if city ~= here and KnowsSpell(city.spell) then names[#names + 1] = city.name end
    end
    if #names == 0 and here and KnowsSpell(here.spell) then return here.name end
    if #names < 2 then return names[1] end
    return table.concat(names, ", ", 1, #names - 1) .. " or " .. names[#names]
end

local function InMyGroup(order)
    if order.guid and IsGUIDInGroup then return IsGUIDInGroup(order.guid) end
    return (UnitInParty(order.name) or UnitInRaid(order.name)) and true or false
end

-- Why the game would refuse an invite from us right now, or nil if it's fine.
local function InviteProblem()
    if not IsInGroup() then return nil end
    if not UnitIsGroupLeader("player") and not (IsInRaid() and UnitIsGroupAssistant("player")) then
        return "you're not the group leader"
    end
    if GetNumGroupMembers() >= (IsInRaid() and 40 or 5) then return "your group is full" end
end

-- Sends the invite, or remembers to do it once we can. Returns whether it was sent.
local function Invite(order)
    local problem = InviteProblem()
    order.inviteWaiting = problem and true or nil
    if problem then
        Print(("can't invite %s: %s. I'll do it as soon as that changes."):format(order.name, problem))
        return false
    end
    order.invited = true   -- only people we invited are removed from the group again
    order.inviteSent = GetTime()
    local invite = C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit
    invite(order.name)
    return true
end

-- The game answers every invite with a line in chat that names the player. If
-- that stays away, the invite got lost: try once more, then tell the mage.
local function CheckInvites()
    for _, order in ipairs(orders) do
        if InMyGroup(order) then
            order.inviteWaiting, order.inviteSent, order.inviteAgain, order.cold = nil, nil, nil, nil
        elseif order.inviteWaiting then
            if not InviteProblem() then Invite(order) end
        elseif order.inviteSent and GetTime() - order.inviteSent > 3 then
            order.inviteSent = nil
            if order.inviteAgain then
                order.inviteAgain = nil
                Print(("the game didn't confirm the invite for %s. Press Inv next to their name to try again."):format(order.name))
            else
                order.inviteAgain = true
                Invite(order)
            end
        end
    end
end

-- Close enough to trade? Or, with range 4, close enough to walk to our portal.
local function IsNear(order, range)
    if SamePerson(order, Person("target")) and not CheckInteractDistance then return true end
    local unit = UnitFor(order.guid) or SamePerson(order, Person("target")) and "target"
    if not unit or not CheckInteractDistance then return false end
    if InCombatLockdown() then return false end   -- not allowed then
    local near = CheckInteractDistance(unit, range or 2)
    return not IsSecret(near) and near and true or false
end

---------------------------------------------------------------- the queue

-- A shop order for goods can have a portal with it, so that one counts as both.
local function FindOrder(name, service)
    for i, order in ipairs(orders) do
        if order.name == name and (not service or order.service == service or service == "portal" and order.city) then return order, i end
    end
end

-- The order a trade with this person is about. A free portal needs no trade, so
-- it only counts when there is nothing else (they may be giving a tip).
local function FindUnpaid(person)
    local freePortal
    for _, order in ipairs(orders) do
        if SamePerson(order, person) and not order.paid then
            if order.service ~= "portal" or order.price > 0 then return order end
            freePortal = freePortal or order
        end
    end
    return freePortal
end

local function RemoveOrder(order)
    for i, other in ipairs(orders) do
        if other == order then return table.remove(orders, i) end
    end
end

local function MoveOrder(order, position)
    if RemoveOrder(order) then table.insert(orders, position, order) end
end

-- Goods orders: `order.items` is { water = stacks, food = stacks } still to hand
-- over, `order.prices` is what we quoted per stack, and `order.credit` is gold
-- they paid beyond what they've received so far. From the shop, `order.city` is the
-- portal that comes after the goods. It costs `order.price`, paid in the last trade
-- for goods. `order.gift` is how much of the water is free with that portal.
local function Total(items)
    local total = 0
    for _, good in ipairs(ns.GOOD_LIST) do total = total + (items[good] or 0) end
    return total
end

local function Value(items, prices)
    return (items.water or 0) * prices.water + (items.food or 0) * prices.food
end

-- `items` minus `taken`, never below zero.
local function Minus(items, taken)
    local rest = {}
    for _, good in ipairs(ns.GOOD_LIST) do rest[good] = math.max(0, (items[good] or 0) - (taken[good] or 0)) end
    return rest
end

-- What goes into the next trade window: matching water and food first.
local function Batch(order)
    local water, food = order.items.water or 0, order.items.food or 0
    local both = math.min(water, food, math.floor(MAX_STACKS / 2))
    local batch, room = { water = both, food = both }, MAX_STACKS - 2 * both
    for _, good in ipairs(ns.GOOD_LIST) do
        local extra = math.min(room, (order.items[good] or 0) - batch[good])
        batch[good] = batch[good] + extra
        room = room - extra
    end
    return batch
end

-- The price of what is still to hand over, with the portal that comes after it.
function ns.Left(order, items)
    if Total(items) == 0 then return 0 end
    return Value({ water = math.max(0, (items.water or 0) - (order.gift or 0)), food = items.food }, order.prices)
        + (order.city and order.price or 0)
end

-- What handing these over is worth, so that all trades together add up to the
-- price of the whole order.
local function Worth(order, taken)
    return ns.Left(order, order.items) - ns.Left(order, Minus(order.items, taken))
        + Value(Minus(taken, order.items), order.prices)
end

local function Cost(order)
    if order.service == "portal" then return order.price end
    return math.max(0, ns.Left(order, order.items) - (order.credit or 0))
end

-- What the next trade should bring in.
local function Due(order)
    if order.service == "portal" then return order.paid and 0 or order.price end
    return math.max(0, Worth(order, Batch(order)) - (order.credit or 0))
end

-- We have their gold but they don't have all their goods yet.
local function Owed(order)
    return order.paid or (order.credit or 0) > 0
end

-- Puts today's prices on an order, or none at all if we waived the fee.
local function Quote(order)
    local prices = order.waived and { water = 0, food = 0, portal = 0 } or PricesFor(order.guid, order.level)
    if order.service == "goods" then
        order.prices, order.price = prices, order.city and prices.portal or nil
    elseif not order.paid then
        order.price = prices.portal
    end
end

-- We found out their level. What we quoted stands, unless they get water or food
-- from another price step now.
function ns.SetLevel(order, level)
    local changed = false
    for _, good in ipairs(ns.GOOD_LIST) do
        local old, new = BestRank(good, order.level), BestRank(good, level)
        if (order.items[good] or 0) > 0 and old and new and ns.LevelPercent(UseLevel(old)) ~= ns.LevelPercent(UseLevel(new)) then changed = true end
    end
    order.level = level
    if changed and db.levelPrices and not Owed(order) then Quote(order) end
end

-- Joins one piece of text per good in `items`: "2 stacks of water and 1 stack of food".
local function JoinGoods(items, separator, describe)
    local parts = {}
    for _, good in ipairs(ns.GOOD_LIST) do
        if (items[good] or 0) > 0 then parts[#parts + 1] = describe(good, items[good]) end
    end
    return table.concat(parts, separator), #parts
end

local function GoodNames(items)
    return JoinGoods(items, " and ", function(good) return good end)
end

local function Describe(order)
    if order.service == "portal" then return "a portal to " .. order.city.name end
    return JoinGoods(order.items, " and ", function(good, n) return Stacks(n) .. " of " .. good end)
        .. (order.city and " and a portal to " .. order.city.name or "")
end

-- Only for people from a trade channel that other cities share: everyone else
-- heard of us nearby.
local function Where()
    local zone, area = GetZoneText(), GetSubZoneText()
    if IsSecret(zone) or IsSecret(area) or not zone or zone == "" then return "" end
    return " I'm in " .. zone .. (area and area ~= "" and area ~= zone and " (" .. area .. ")" or "") .. "."
end

-- What we say when it's someone's turn and everything is ready for them.
-- `atOnce`: they never had to wait, so "it's your turn" would make no sense.
local function TurnText(order, atOnce)
    local due = Due(order) > 0 and Money(Due(order))
    if order.service == "goods" then
        local batch = Batch(order)
        local now, all = Total(batch), Total(order.items)
        local pay = due and " " .. due .. "." or Value(batch, order.prices) > 0 and ", it's already paid." or db.charge and ", it's free." or "."
        if order.city and now == all then pay = pay .. " Then I'll open your portal to " .. order.city.name .. "." end
        if order.delivered then
            return ("Your next %s are ready. Trade me again%s"):format(Stacks(now), pay)
        end
        local names, kinds = GoodNames(order.items)
        local count = now < all and ("the first %d of %d stacks"):format(now, all) or Stacks(now)
        if kinds > 1 and now == all then count = JoinGoods(order.items, " and ", function(good, n) return Stacks(n) .. " of " .. good end) end
        -- They may be on another layer; joining our group moves them to ours.
        local hint = InMyGroup(order) and "" or " Can't find me? Whisper \"inv\" to join my layer."
        return ("Your %s %s ready: %s of 20. Come trade me%s"):format(names, kinds > 1 and "are" or "is", count, pay) .. hint
    end
    local grouped = InMyGroup(order)
    return (atOnce and "" or "It's your turn! ") .. ("%s %s for the portal to %s.%s")
        :format((grouped or order.inviteWaiting) and "Come" or "Accept my group invite and come", due and "trade me " .. due or "to me",
            order.city.name, not grouped and order.inviteWaiting and " I'll send you a group invite shortly." or "")
end

-- The first good that isn't in our bags yet, as good, rank, full stacks we have.
local function Missing(order)
    local batch = Batch(order)
    for _, good in ipairs(ns.GOOD_LIST) do
        if batch[good] > 0 then
            local rank = BestRank(good, order.level)
            local have = rank and ScanBags(rank.item).full or 0
            if have < batch[good] then return good, rank, have, batch[good] end
        end
    end
end

-- Walks the goods orders in queue order. `short` describes the first thing an
-- order still lacks once everyone before it has been served from our bags.
local function WalkGoods(visit)
    local wanted, full = {}, {}
    for _, order in ipairs(orders) do
        if order.service == "goods" then
            local short
            for _, good in ipairs(ns.GOOD_LIST) do
                local stacks = order.items[good] or 0
                local rank = stacks > 0 and BestRank(good, order.level)
                if rank then
                    local item = rank.item
                    wanted[item] = (wanted[item] or 0) + stacks
                    full[item] = full[item] or ScanBags(item).full
                    if full[item] < wanted[item] then short = short or { good = good, rank = rank, have = full[item] } end
                elseif stacks > 0 then
                    short = short or { good = good }
                end
            end
            visit(order, short)
        end
    end
    return wanted
end

-- Can this order be handed over right now, without conjuring first?
local function CanServeNow(order)
    if trade or InCombatLockdown() or ns.Flying() or ns.away then return false end
    if not db.expire and order.service == "goods" then
        local ready = false
        WalkGoods(function(other, short) if other == order then ready = not short end end)
        return ready
    end
    return order.service == "portal" or not Missing(order)
end

local function Ahead(position)
    if position == 1 then return "You're next!" end
    if position == 2 then return "1 order is ahead of yours." end
    return (position - 1) .. " orders are ahead of yours."
end

-- Time doesn't count against buyers while we can't serve or whisper anyone.
local lastCheck = 0
local function PauseExpiry()
    local now = GetTime()
    if not ns.Flying() and not ns.away then ns.toldClosed = {} end
    if not db.on or InCombatLockdown() or ChatLocked() or ns.Flying() or ns.away then
        for _, order in ipairs(orders) do
            if order.notified then order.notified = order.notified + now - lastCheck end
        end
    end
    lastCheck = now
end

-- We put them in the queue by clicking their message in public chat, and they
-- haven't whispered, traded or joined us since. They don't know about any queue.
local function IsCold(order)
    return order.cold and not Owed(order) and not InMyGroup(order)
end

-- Only people who were told it's their turn can run out of time.
local function DropExpired()
    if not db.expire or ChatLocked() then return end
    local now = GetTime()
    for i = #orders, 1, -1 do
        local order = orders[i]
        if order.notified and not Owed(order) and now - order.notified > READY_TIMEOUT
            and not SamePerson(trade, order) then
            table.remove(orders, i)
            if IsCold(order) then
                Print(order.name .. " never answered, so I took them out of the queue.")
            else
                Whisper(order.name, "I didn't see you, so I've given your spot away. Whisper me again if you still want " .. Describe(order) .. ".")
            end
        end
    end
end

-- We're AFK, so nobody should wait for us: orders that aren't paid yet are let go. Only
-- we can settle paid ones, and our own party and raid aren't customers, so those stay.
local function ReleaseOrders()
    if ChatLocked() then return end   -- they have to hear it
    local keep, gone, lines = {}, {}, {}
    for _, order in ipairs(orders) do
        if Owed(order) or order.quiet or SamePerson(trade, order) then keep[order.name] = true end
    end
    for i = #orders, 1, -1 do
        local order = orders[i]
        if not keep[order.name] then
            table.remove(orders, i)
            table.insert(lines, 1, order.name .. " (" .. Describe(order) .. ")")
            local left = gone[order.name] or { water = 0, food = 0 }   -- what they still wanted
            gone[order.name] = left
            left.water = left.water + math.max(0, (order.items.water or 0) - (order.gift or 0))
            left.food = left.food + (order.items.food or 0)
            left.city = left.city or order.city
            left.tell = left.tell or not IsCold(order)
        end
    end
    for name, left in pairs(gone) do
        local buyer = ns.shopBuyers[name]
        local live = buyer and buyer.live
        if left.tell then
            Whisper(name, "I'm sorry, I'm away for a moment, so I've let your order go."
                .. (live and not buyer.whisper and "" or " Whisper me again later if you still want it."))
        end
        if live then
            buyer.live = false
            ns.ShopReleased(name, buyer, left)
        end
    end
    if #lines > 0 then Print("you're away, so I've let these orders go: " .. table.concat(lines, ", ") .. ".") end
end

-- Keeps `ns.away` up to date. The game may end our AFK because the addon whispers someone.
-- That doesn't mean we're back, so then we wait until we move or click something.
ns.sentAt = -60
function ns.CheckAway()
    local afk = UnitIsAFK("player")
    afk = not IsSecret(afk) and afk and true or false
    if not afk then ns.clicked = nil end
    if afk and not ns.clicked then
        ns.away = true
    elseif ns.away and (ns.wasAfk and GetTime() - ns.sentAt > 3 or IsPlayerMoving()) then
        ns.away = false
    end
    ns.wasAfk = afk
    if ns.away then ReleaseOrders() end
end

-- We clicked something, so we're here, even if the game still says AFK.
function ns.Back() ns.away, ns.clicked = false, true end

---------------------------------------------------------------- talking to buyers

local function PriceList(guid, level)
    level = LevelOf(guid) or level
    local prices = PricesFor(guid, level)
    local parts = {}
    if not db.charge then
        for _, good in ipairs(ns.GOOD_LIST) do
            if Sells(good) then parts[#parts + 1] = good end
        end
        if db.sellPortals and CityList() then parts[#parts + 1] = "portals to " .. CityList() end
        if #parts > 0 then return "It's all free: " .. table.concat(parts, ", ") .. ". What can I get you?" end
    end
    for _, good in ipairs(ns.GOOD_LIST) do
        if Sells(good) then parts[#parts + 1] = good .. " " .. Money(prices[good]) end
    end
    if #parts > 0 then
        parts = { "Per stack of 20: " .. table.concat(parts, ", ")
            .. (db.levelPrices and not level and prices.water + prices.food > 0 and ", less for lower levels." or ".") }
    end
    if db.sellPortals and CityList() then
        parts[#parts + 1] = ("A portal to %s: %s."):format(CityList(), Money(prices.portal))
    end
    if #parts == 0 then return "Sorry, I'm not selling anything right now." end
    return table.concat(parts, " ") .. " What can I get you?"
end

-- Drops goods we can't sell from the request. Returns why, or nil if all is fine.
local function DropUnavailable(request)
    local reasons = {}
    for _, good in ipairs(ns.GOOD_LIST) do
        if request.items[good] ~= nil then
            local reason = not Sells(good) and ("I'm not selling %s right now."):format(good)
                or not BestRank(good, request.level) and ("I can't make %s for your level."):format(good)
            if reason then
                reasons[#reasons + 1] = reason
                request.items[good] = nil
            end
        end
    end
    return #reasons > 0 and "Sorry, " .. table.concat(reasons, " ") or nil
end

local function PortalRefusal(existing)
    if not db.sellPortals or not CityList() then return "Sorry, I'm not selling portals right now." end
    if not existing then
        local promised = 0
        for _, order in ipairs(orders) do
            if order.city then promised = promised + 1 end
        end
        if Runes() <= promised then return "Sorry, I'm out of portal runes right now." end
    end
end

-- The goods they named without saying how many.
local function Unknown(request)
    local list = {}
    for _, good in ipairs(ns.GOOD_LIST) do
        if request.items[good] == false then list[#list + 1] = good end
    end
    return list
end

-- "That will be 50s per stack of 20. ", or that it's free. When we don't
-- sell for gold nothing has a price, so we only say so if they `asked`.
local function PriceLine(price, guild, unit, asked)
    if price > 0 then return ("That will be %s %s. "):format(Money(price), unit) end
    if not db.charge and not asked then return "" end
    return guild and "That's free for guild members. " or "That's free. "
end

local function StackQuestion(request, unknown, room)
    local prices = PricesFor(request.guid, request.level)
    if #unknown > 1 then
        local price
        if prices.water + prices.food == 0 then
            price = PriceLine(0, prices.guild, nil, request.asking)
        else
            price = ("Water is %s and food is %s per stack of 20. "):format(Money(prices.water), Money(prices.food))
        end
        return price .. ("How many stacks of each would you like? (1-%d in total)"):format(room)
    end
    local line = PriceLine(prices[unknown[1]], prices.guild, "per stack of 20", request.asking)
    for _, good in ipairs(ns.GOOD_LIST) do
        if request.items[good] then   -- we know how much of the other one they want
            return (("And how many stacks of %s? %s"):format(unknown[1], line):gsub(" $", ""))
        end
    end
    return line .. ("How many stacks would you like? (1-%d)"):format(room)
end

local function CityQuestion(request)
    if request.city then   -- they named a city we can't reach
        return ("Sorry, I can't open that one. I can do %s. Which would you like?"):format(CityList())
    end
    local prices = PricesFor(request.guid)
    return PriceLine(prices.portal, prices.guild, "for a portal", request.asking) .. ("Where would you like to go: %s?"):format(CityList())
end

-- How many stacks this request can be, next to what stays in their order. New
-- amounts replace old ones, so only goods they didn't name now count.
local function Room(request, existing)
    local kept = 0
    for _, good in ipairs(ns.GOOD_LIST) do
        if existing and request.items[good] == nil then kept = kept + (existing.items[good] or 0) end
    end
    return ns.MAX_ORDER - kept
end

-- Amounts that can't be ordered are forgotten, so we ask again.
local function OutOfRange(request, room)
    local bad = Total(request.items) > room
    for _, good in ipairs(ns.GOOD_LIST) do
        if request.items[good] and request.items[good] < 1 then bad = true end
    end
    if bad then
        for good in pairs(request.items) do request.items[good] = false end
    end
    return bad
end

local function FindOrAdd(name, guid, service)
    local order, position = FindOrder(name, service)
    if not order then
        order = { name = name, guid = guid, service = service, items = {} }
        orders[#orders + 1] = order
        position = #orders
        order.waited = position > 1
    end
    order.notified = nil
    return order, position
end

-- Tells the buyer what we noted down, or that it's ready right away.
local function Confirm(order, position, note)
    local ahead = not db.expire and order.service == "goods"   -- everyone is prepared at once
    if (position == 1 or ahead) and not order.paid and not ChatLocked() and CanServeNow(order) then
        -- One message is enough: no "you're next" when there's nothing to wait for.
        order.notified = GetTime()
        if order.service == "portal" and not InMyGroup(order) and not order.justInvited then Invite(order) end
        order.justInvited = nil
        Reply(order.name, note .. TurnText(order, true))
        return
    end
    local what = Describe(order)
    local wait, trades = "I'll whisper you when it's your turn.", ""
    if order.service == "goods" then
        what = JoinGoods(order.items, " and ", function(good, n) return Stacks(n) .. " of " .. good end)
        for _, good in ipairs(ns.GOOD_LIST) do   -- only one kind: there's room for its full name
            local rank = order.items[good] == Total(order.items) and BestRank(good, order.level)
            if rank then what = Stacks(order.items[good]) .. " of " .. rank.name end
        end
        what = what .. " (20 each)" .. (order.city and " and a portal to " .. order.city.name or "")
        wait = position == 1 and "I'm making it now and will whisper you when it's ready."
            or ahead and "I'll whisper you when it's ready." or wait
        if Total(order.items) > MAX_STACKS then
            trades = (" That takes %d trades%s."):format(math.ceil(Total(order.items) / MAX_STACKS), Cost(order) > 0 and ", pay as we go" or "")
        end
    end
    local function Text(extra)
        local price = (db.charge or Cost(order) > 0) and " for " .. Money(Cost(order)) or ""
        return note .. ("Got it: %s%s. %s %s%s Whisper \"cancel\" to leave the queue.")
            :format(what, price, Ahead(position), wait, extra)
    end
    Reply(order.name, #Text(trades) <= MAX_TEXT and Text(trades) or Text(""))
end

local function Enqueue(name, request, note)
    local order, position = FindOrAdd(name, request.guid, request.service)
    if request.service == "goods" then
        order.level = request.level or order.level
        Quote(order)
        for good, stacks in pairs(request.items) do order.items[good] = stacks + (good == "water" and order.gift or 0) end
    else
        order.city = request.city
        order.invited = order.invited or request.invited
        order.justInvited = request.justInvited
        Quote(order)
    end
    order.announce, order.quiet = nil, nil   -- they asked by whisper, so we answer by whisper
    Confirm(order, position, note)
end

-- Takes an order as far as it can: refuse, ask for manners, ask for details, or queue it.
-- `intro` goes in front of the answer.
local function Submit(name, request, intro)
    local existing = FindOrder(name, request.service)
    local goods = request.service == "goods"
    local refusal
    if goods then refusal = DropUnavailable(request) else refusal = PortalRefusal(existing) end
    if refusal and not (goods and next(request.items) ~= nil) then
        talks[name] = nil
        Reply(name, refusal)
        return
    end
    local room = goods and Room(request, existing)
    if goods and room < 1 then
        talks[name] = nil
        Reply(name, ("You already have the most I can do per order, %d stacks. Whisper \"cancel\" to start over."):format(ns.MAX_ORDER))
        return
    end
    local note = (intro or "") .. (refusal and refusal .. " " or "")   -- we can still help with the rest
    request.time = GetTime()
    talks[name] = request

    if db.manners and not request.polite and not existing and not request.asking then
        request.step = "manners"
        Reply(name, db.mannersText)
    elseif goods and next(request.items) == nil then   -- "2 stacks", but of what?
        request.step = "good"
        Reply(name, note .. ("%s of what: water or food?"):format(Stacks(request.count)))
    elseif goods and OutOfRange(request, room) then
        request.step = "stacks"
        Reply(name, note .. (room < ns.MAX_ORDER and "I can add 1 to %d stacks of 20 to your order. How many stacks would you like?"
            or "I can do 1 to %d stacks of 20 per order. How many stacks would you like?"):format(room))
    elseif goods and #Unknown(request) > 0 then
        request.step = "stacks"
        Reply(name, note .. StackQuestion(request, Unknown(request), room))
    elseif not goods and not (request.city and KnowsSpell(request.city.spell)) then
        request.step = "city"
        Reply(name, note .. CityQuestion(request))
        request.city = nil
    elseif request.asking then
        request.step = "confirm"
        local prices = PricesFor(request.guid, request.level)
        local draft = { service = request.service, items = request.items, prices = prices,
            city = request.city, price = prices.portal }
        Reply(name, note .. PriceLine(Cost(draft), prices.guild, "for " .. Describe(draft), true)
            .. "Shall I put you in the queue? (yes/no)")
    else
        talks[name] = nil
        Enqueue(name, request, note)
    end
end

local function Cancel(name)
    local had = talks[name] ~= nil
    talks[name] = nil
    local paid
    for i = #orders, 1, -1 do
        if orders[i].name == name then
            if Owed(orders[i]) then paid = orders[i] else table.remove(orders, i) had = true end
        end
    end
    if paid then
        Reply(name, "You've already paid for " .. Describe(paid) .. ", so I've kept that one in the queue.")
    elseif had then
        Reply(name, "Order cancelled.")
    end
end

local function ReplyStatus(name, order, position)
    -- They may have missed the first invite, and we're about to mention it again.
    if order.service == "portal" and (order.paid or order.notified) and not InMyGroup(order) then Invite(order) end
    if order.paid then
        Reply(name, "You've paid for " .. Describe(order) .. ". Join my group and I'll open it.")
    elseif order.notified then
        Reply(name, TurnText(order))
    else
        Reply(name, ("You're in the queue for %s. %s"):format(Describe(order), Ahead(position)))
    end
end

-- Someone whispers while we're on a flight path or AFK. New buyers hear it once each time.
ns.toldClosed = {}
function ns.ReplyClosed(name, p, talk)
    local order = FindOrder(name)
    if order then
        if p.status or p.goods or p.portal then
            Reply(name, (ns.Flying() and "I'm on a flight path right now" or "I'm away for a moment") .. ", but I've kept your order for " .. Describe(order) .. ".")
        end
    elseif (p.goods or p.portal or p.price and p.words <= 4 or talk and not p.no) and not ns.toldClosed[name]
        and db.provider ~= "off" and (db.whisperOrders or talk) then
        ns.toldClosed[name] = true
        Reply(name, ns.Flying() and "I'm sorry, I'm only flying through your zone." or "I'm sorry, I'm away for a moment.")
    end
end

-- Did this message answer the question we asked?
local ANSWERS = {
    manners = function(p) return p.polite end,
    regroup = function(p) return p.invite or p.yes or p.city end,   -- they were in a group when we clicked
    good = function() return false end,   -- naming a good never gets this far
    stacks = function(p) return p.stacks end,
    city = function(p) return p.city end,
    confirm = function(p) return p.yes or p.polite or p.stacks or p.city end,
}

local function Keywords()
    return { water = db.keywords, food = db.foodKeywords, portal = db.portalKeywords }
end

-- Which good "2 stacks" is about: the one they already ordered, or the only one
-- we sell. The second result is false when we sell neither.
local function MeantGood(name)
    local existing, selling = FindOrder(name, "goods"), {}
    for _, good in ipairs(ns.GOOD_LIST) do
        if existing and existing.items[good] == Total(existing.items) then return good, true end
        if Sells(good) then selling[#selling + 1] = good end
    end
    return #selling == 1 and selling[1] or nil, #selling > 0
end

local function OnWhisper(message, sender, guid)
    if not db.on or IsSecret(message) or IsSecret(sender) then return end
    if message:sub(1, #PREFIX) == PREFIX then return end   -- another vending machine
    local name = Ambiguate(sender, "none")
    if IsBlocked(name, not IsSecret(guid) and guid or nil) then return end
    for _, order in ipairs(orders) do
        if order.name == name then order.cold, order.toldBusy = nil, nil end
    end
    local p = ns.ParseWhisper(message, Keywords())

    local talk = talks[name]
    if talk and GetTime() - talk.time > TALK_TIMEOUT then talk, talks[name] = nil, nil end

    local fromShop = ns.shopBuyers[name]   -- they whisper now, so we whisper back
    if fromShop and (p.cancel or p.invite or p.goods or p.portal or p.price or p.status) then fromShop.whisper = true end
    if p.cancel then Cancel(name) return end
    -- Requests we click ourselves and invites for people in the queue still work.
    if (ns.away or ns.Flying() and not (talk and talk.clicked)) and not (p.invite and FindOrder(name)) then
        ns.ReplyClosed(name, p, talk)
        return
    end
    -- Closed, or no orders by whisper: only for those already in the queue, or people we whispered first.
    if not (talk and talk.clicked) and not (ns.IsOpen() and (db.whisperOrders or talk and talk.approached)) then
        local order, position = FindOrder(name)
        if not order then return end
        if not p.invite then
            if p.status or p.goods or p.portal then ReplyStatus(name, order, position) end
            return
        end
        p.goods, p.portal, p.saysStacks = nil, nil, nil
    end
    if p.goods and p.portal then
        Reply(name, ("One at a time please: would you like the %s or the portal first?")
            :format(p.items.water ~= nil and p.items.food ~= nil and "water and food" or next(p.items)))
        return
    end

    if talk and talk.step == "city" then p.city = p.city or p.from end   -- "in sw" as an answer

    local service = p.goods and "goods" or p.portal and "portal"
    if not service and p.saysStacks and p.stacks and p.words <= 6 and not p.thanks and not p.no
        and (not talk or talk.service == "portal") then
        local good, selling = MeantGood(name)
        if good then p.items[good] = p.stacks end
        if selling then service = "goods" end
    end
    local waiting = FindOrder(name)
    if p.invite and not service and waiting then
        if InMyGroup(waiting) then
            Reply(name, "You're already in my group. If you can't see me, accept the game's prompt to join my layer.")
        elseif Invite(waiting) then
            Reply(name, "Invite sent! Accept it, then accept the game's prompt to join my layer.")
        else
            Reply(name, "I can't invite you this very moment, but I'll do it as soon as I can.")
        end
        return
    end
    if not talk and p.thanks and not p.stacks and not p.city then return end   -- "thanks for the water"

    if service then
        local existing, position = FindOrder(name, service)
        local new = p.stacks or p.city
        for good in pairs(p.items) do   -- "and food?" from someone who only ordered water
            if existing and service == "goods" and (existing.items[good] or 0) == 0 then new = true end
        end
        if existing and not talk and not new then
            ReplyStatus(name, existing, position)
            return
        end
        if not talk or talk.service ~= service then talk = { service = service, items = {} } end
        talk.asking = p.price
        for good, stacks in pairs(p.items) do talk.items[good] = stacks or talk.items[good] or talk.count or false end
        talk.count = p.stacks
    elseif talk then
        if p.no then
            talks[name] = nil
            Reply(name, "No problem!")
            return
        end
        if p.stacks and talk.service == "goods" then   -- a bare number answers for whatever is still open
            local open = Unknown(talk)
            if #open == 0 and GoodNames(talk.items) == next(talk.items) then open = { (next(talk.items)) } end
            for _, good in ipairs(open) do talk.items[good] = p.stacks end
        end
        if ANSWERS[talk.step](p) then
            talk.asking = false
        elseif p.price then
            talk.asking = true
        elseif talk.nudged then
            return   -- they're just chatting; stop repeating the question
        else
            talk.nudged = true
        end
    else
        local existing, position = FindOrder(name)
        if existing and p.status then
            ReplyStatus(name, existing, position)
        elseif p.price and p.words <= 4 then
            Reply(name, PriceList(not IsSecret(guid) and guid or nil, p.level))
        end
        return
    end

    talk.polite = talk.polite or p.polite
    talk.guid = not IsSecret(guid) and guid or nil
    talk.level = LevelOf(talk.guid) or p.level or talk.level
    if talk.service == "portal" then talk.city = p.city or talk.city end
    Submit(name, talk)
end

---------------------------------------------------------------- orders from the shop window

-- Shop.lua does the talking between addons and calls these.
do

-- Buyers tell us their own GUID. It has to fit their name, and if the game can't
-- confirm that, it doesn't get them the guild price.
local function Checked(name, guid)
    if not guid then return nil end
    local ok, known = pcall(function() return (select(6, GetPlayerInfoByGUID(guid))) end)
    if ok and known and not IsSecret(known) and known ~= "" then
        return known:match("^[^%-%s]+") == name:match("^[^%-%s]+") and guid or nil
    end
    local found, member = pcall(function() return IsGuildMember and IsGuildMember(guid) end)
    if not found then return nil end
    return (not member or ns.InGuildList(name, guid)) and guid or nil
end

-- The game doesn't always know a guild member who is further away by their GUID. The
-- guild list has everyone's name next to it.
function ns.InGuildList(name, guid)
    if not (GetNumGuildMembers and GetGuildRosterInfo) then return false end
    for i = 1, GetNumGuildMembers() or 0 do
        local member, other = GetGuildRosterInfo(i), select(17, GetGuildRosterInfo(i))
        if not IsSecret(member) and not IsSecret(other) and member and other == guid then
            return member:match("^[^%-%s]+") == name:match("^[^%-%s]+")
        end
    end
    return false
end

-- What this buyer can get from us right now, or nil if we can't serve them.
function ns.ShopOffer(name, guid, level)
    guid = Checked(name, guid)
    ns.CheckAway()
    if not ns.IsOpen() or ChatLocked() or InCombatLockdown() or UnitIsDeadOrGhost("player") or IsInInstance()
        or IsBlocked(name, guid) then return nil end

    if InviteProblem() and not InMyGroup({ name = name, guid = guid }) then return nil end
    level = LevelOf(guid) or level
    local prices = PricesFor(guid, level)
    local offer = { cities = {}, queue = #orders, ranks = {} }   -- ranks: which water and food they'd get
    offer.guild = db.guildFree and guid and IsGuildMember and IsGuildMember(guid) or false
    for _, good in ipairs(ns.GOOD_LIST) do
        local best = Sells(good) and BestRank(good, level)
        if best then offer[good] = prices[good] end
        for i, rank in ipairs(ns.GOODS[good].ranks) do if rank == best then offer.ranks[good] = i end end
    end
    if not PortalRefusal() then
        offer.portal = prices.portal
        -- Paying for the portal gets them a drink on the house. A free portal has no trade to put it in.
        local drink = db.freeDrinks and prices.portal > 0 and BestRank("water", level)
        for i, rank in ipairs(ns.GOODS.water.ranks) do if rank == drink then offer.gift = i end end
        for _, city in ipairs(ns.CITIES) do
            if city ~= MyCity() and KnowsSpell(city.spell) then offer.cities[city.name] = true end
        end
    end
    return offer, guid, level
end

-- `o` is { name, guid, level, items, city, total, id }. Returns what they pay
-- and their place in the queue, or nil and why not.
function ns.ShopOrder(o)
    for i = #orders, 1, -1 do   -- a new order replaces the old one
        if orders[i].name == o.name then
            if Owed(orders[i]) then return nil, "You've already paid this mage for something. Get that first." end
            table.remove(orders, i)
        end
    end
    local offer, guid, level = ns.ShopOffer(o.name, o.guid, o.level)
    if not offer then return nil, ns.Flying() and "This mage is only flying through your zone." or ns.away and "This mage is away right now." or "This mage just closed." end
    for _, good in ipairs(ns.GOOD_LIST) do
        if (o.items[good] or 0) > 0 and not offer[good] then return nil, "This mage can't make " .. good .. " for you any more." end
    end
    if o.city and not offer.cities[o.city.name] then return nil, "This mage can't open that portal any more." end
    local stacks = Total(o.items)
    if stacks > ns.MAX_ORDER or (stacks == 0 and not o.city) then return nil, "This mage can't take that order." end
    local prices = PricesFor(guid, level)
    local total = Value(o.items, prices) + (o.city and prices.portal or 0)
    if total > o.total then return nil, "This mage's price just went up." end

    talks[o.name] = nil
    local order, position = FindOrAdd(o.name, guid, stacks > 0 and "goods" or "portal")
    order.level, order.shop, order.items, order.city = level, true, o.items, o.city
    Quote(order)
    local what = Describe(order)
    if stacks > 0 and o.city and offer.gift and UsesMana(guid) then   -- without goods, ReadTrade adds it
        order.gift = 1
        order.items.water = (order.items.water or 0) + 1
    end

    local text = ("Order received: %s%s."):format(what, db.charge and ", " .. Money(total) or "")
    ns.shopBuyers[o.name] = nil   -- this one is a real whisper; the rest goes to their window
    Reply(o.name, text)
    ns.shopBuyers[o.name] = { id = o.id, live = true, due = total }
    if not InMyGroup(order) then Invite(order) end
    Refresh()
    return total, position
end

function ns.ShopCancel(name, id)
    local buyer = ns.shopBuyers[name]
    if not buyer or buyer.id ~= id or not buyer.live then return end
    local order = FindOrder(name)
    local what = order and Describe(order)
    Cancel(name)
    local kept = FindOrder(name)
    if kept then   -- already paid
        ns.ShopKept(name, buyer)
        Print(("%s wanted to cancel, but already paid for %s, so it stays in your queue."):format(name, Describe(kept)))
    elseif what then
        Print(("|cffff6040%s cancelled their order: %s.|r"):format(name, what))
    end
    Refresh()
end

-- Their window doesn't know this order any more, for instance after a /reload.
function ns.ShopUnknown(name, id)
    local buyer = ns.shopBuyers[name]
    if not buyer or buyer.id ~= id or buyer.whisper then return end
    buyer.whisper = true
    if buyer.live and buyer.last then Whisper(name, buyer.last) end
end

-- Tells their window what is still to pay when that changes, and when nothing is left
-- of the order, for whatever reason.
function ns.ShopCheck()
    for name, buyer in pairs(ns.shopBuyers) do
        if buyer.live and not FindOrder(name) then
            buyer.live = false
            ns.ShopDone(name, buyer)
        elseif buyer.live and not ChatLocked() then
            local due = 0
            for _, order in ipairs(orders) do
                if order.name == name and not order.paid then due = due + Cost(order) end
            end
            if due ~= buyer.due then
                buyer.due = due
                ns.ShopDue(name, buyer)
            end
        end
    end
end

end

---------------------------------------------------------------- marketing

-- Each city has its own "Trade (Local) - Thunder Bluff", next to "Trade - English 41"
-- and "Trade (Services) - English 41". Numbers and endings vary, so only the first part counts.
local function IsLocalTrade(name)
    if type(name) ~= "string" then return false end
    name = name:lower():gsub("^%s*%d*%.?%s*", "")
    return name:find("^trade%s*%(local%)") ~= nil or name:find("^local%s*trade") ~= nil
end

-- "General - Thunder Bluff": everyone in it is in our zone.
local function IsGeneral(name)
    return type(name) == "string" and name:lower():find("^%s*%d*%.?%s*general") ~= nil
end

local function IsTradeChannel(name)
    return IsLocalTrade(name) or type(name) == "string" and name:lower():find("^%s*%d*%.?%s*trade") ~= nil
end

-- Someone asks for our goods in trade chat: whisper them once, then carry on
-- as if they had whispered us. Returns true if we did.
local function OnTradeChat(message, sender, guid, nearby)
    if not ns.IsOpen() or not db.marketing or not db.answerTrade then return end
    local now, name = GetTime(), Ambiguate(sender, "none")
    if guid == UnitGUID("player") or talks[name] or FindOrder(name) or now - lastApproach < TRADE_GAP
        or (approached[name] and now - approached[name] < TRADE_REPEAT) then return end

    message = ns.StripLinks(message)
    if not ns.WantsToBuy(message) then return end
    local p = ns.ParseWhisper(message, Keywords())
    if p.goods == p.portal or IsBlocked(name, guid) then return end   -- neither, or both at once

    -- Trade chat reaches other cities. Nobody here needs a portal to here, either.
    local here = MyCity()
    if here and ((p.from and p.from ~= here) or p.city == here) then return end

    -- `nudged` means we never repeat the question to someone who didn't whisper first.
    local request = { service = p.goods and "goods" or "portal", items = p.items, city = p.city,
        guid = guid, level = LevelOf(guid) or p.level, polite = p.polite, asking = true, nudged = true, approached = true }
    -- Stay quiet about things we can't help with.
    if p.goods then
        DropUnavailable(request)
        if next(request.items) == nil then return end
    elseif PortalRefusal() or (p.city and not KnowsSpell(p.city.spell)) then
        return
    end
    approached[name], lastApproach = now, now
    Submit(name, request, "Saw you in trade chat!" .. (nearby and "" or Where()) .. " ")
    return true
end

-- Turns requests in party and raid chat into links for us to click. Everything
-- the click needs is in the link itself, so this can run once per chat window.
local GROUP_EVENTS = { "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }

local function LinkGroupChat(_, _, message, sender, ...)
    if not db or not db.on or db.provider == "off" or not db.groupLinks or IsSecret(message) or IsSecret(sender) then return false end
    local guid = select(10, ...)   -- argument 12
    if IsSecret(guid) or not guid or guid == UnitGUID("player") or message:sub(1, #PREFIX) == PREFIX then return false end
    local name = Ambiguate(sender, "none")
    if IsBlocked(name, guid) then return false end

    local p = ns.ParseWhisper(ns.StripLinks(message), Keywords())
    if not p.goods and not p.portal then return false end
    local linked = ns.LinkKeywords(message, Keywords(), function(category, text)
        return ("|cff69ccf0|Haddon:VendingMachine:%s:%s:%s:%s|h[%s]|h|r"):format(guid, name, "party" .. category,
            p.city and p.city.name or "", text)
    end)
    if linked == message then return false end
    return false, linked, sender, ...
end

-- The same for portals in trade chat, and for everything we sell in yells and General,
-- as those people are nearby. Clicking a portal whispers and invites that person.
local function LinkPublicChat(_, event, message, sender, ...)
    if not db or not db.on or db.provider == "off" or not db.groupLinks or IsSecret(message) or IsSecret(sender) then return false end
    local yelled, general = event == "CHAT_MSG_YELL", false
    local channel, guid = select(2, ...), select(10, ...)   -- arguments 4 and 12
    if not yelled then
        if IsSecret(channel) then return false end
        general = IsGeneral(channel)
        if not general and not IsTradeChannel(channel) then return false end
    end
    local nearby = yelled or general
    if IsSecret(guid) or not guid or guid == UnitGUID("player") then return false end
    local name = Ambiguate(sender, "none")
    local plain = ns.StripLinks(message)
    if IsBlocked(name, guid) then return false end
    local p = ns.ParseWhisper(plain, Keywords())
    if not p.portal and not (nearby and p.goods) then return false end
    local can = {
        portal = db.sellPortals and CityList() and not (p.city and not KnowsSpell(p.city.spell)),
        water = nearby and Sells("water"), food = nearby and Sells("food"),
    }
    local linked = ns.LinkKeywords(message, Keywords(), function(category, text)
        if not can[category] then return text end
        return ("|cff69ccf0|Haddon:VendingMachine:%s:%s:%s:%s|h[%s]|h|r"):format(guid, name,
            category ~= "portal" and category or yelled and "yell" or general and "general" or IsLocalTrade(channel) and "trade" or "far", p.city and p.city.name or "", text)
    end)
    if linked == message then return false end
    return false, linked, sender, ...
end

-- People whose portal request we clicked in public chat. We invite them first and
-- wait for the game's answer: someone in another group can't join us, so they get
-- a different whisper and no place in the queue.
local approaches = {}

local function FinishApproach(a, busy)
    local name = a.name
    if busy then
        talks[name] = { service = "portal", guid = a.guid, items = {}, city = a.city, polite = true, nudged = true,
            step = "regroup", time = GetTime(), clicked = true }
        local portal = "portal" .. (a.city and " to " .. a.city.name or "")
        Reply(name, a.intro .. (db.charge and ("A %s is %s."):format(portal, Money(PricesFor(a.guid).portal)) or ("I can open a %s for you."):format(portal))
            .. " You're in a group already, so leave it and whisper me \"inv\", or invite me to yours.")
        Print(name .. " is already in a group, so they're not in your queue. I told them how to get an invite.")
        return
    end

    local request = { service = "portal", guid = a.guid, items = {}, city = a.city, polite = true, nudged = true,
        invited = a.invited, justInvited = a.invited, clicked = true }
    -- The first in the queue hears about the invite in the same sentence as the price.
    local first = a.city and #orders == 0 and not trade and not InCombatLockdown() and not ns.Flying()
    Submit(name, request, a.intro .. ((first or a.problem or InMyGroup(a)) and "" or "I've sent you a group invite. "))
    local order = FindOrder(name, "portal")
    if order then
        order.cold = true
        order.inviteSent = order.inviteSent or a.inviteSent   -- not confirmed yet: CheckInvites keeps an eye on it
        if a.problem and not order.invited and not order.inviteWaiting then Invite(order) end
        Print(("%s: %s."):format(name, Describe(order)))
    else
        request.justInvited = nil
        Print(a.problem and ("whispered %s, but can't invite them: %s."):format(name, a.problem)
            or "asked " .. name .. " where they want to go.")
    end
end

-- The game normally answers right away. If it doesn't, carry on without.
local function CheckApproaches()
    for i = #approaches, 1, -1 do
        local a = approaches[i]
        if GetTime() - a.at > 1.5 then
            table.remove(approaches, i)
            if GetTime() - a.at < 10 then FinishApproach(a) end
        end
    end
    -- They were in another group, and now we share one: we accepted their invite.
    for name, talk in pairs(talks) do
        if talk.step == "regroup" and not ns.away and GetTime() - talk.time <= TALK_TIMEOUT and InMyGroup({ name = name, guid = talk.guid }) then
            Submit(name, talk)
            break   -- the list has changed; anyone else follows a second later
        end
    end
end

-- Lua allows 200 local names per file, so helpers with one use live in a block.
local AnnounceClicks, OnLinkClick
do

-- `intro` says where we noticed them.
local function ApproachForPortal(name, guid, city, intro)
    local existing = FindOrder(name, "portal")
    if existing then
        if InMyGroup(existing) then Print(name .. " is already in the queue and in your group.") else Invite(existing) end
        return
    end
    for _, a in ipairs(approaches) do
        if a.name == name then return end
    end
    local refusal = PortalRefusal()
    if refusal then Print(("%s wasn't whispered: \"%s\""):format(name, refusal)) return end

    approached[name] = GetTime()
    local a = { name = name, guid = guid, city = city, intro = intro, at = GetTime() }
    if not InMyGroup(a) then
        a.problem = InviteProblem()
        if not a.problem then
            approaches[#approaches + 1] = a
            Invite(a)
            return
        end
    end
    FinishApproach(a)
end

-- People in our party or raid aren't customers: we just hand them things. Their
-- order is free, and quiet: none of the usual whispers.
local function MakeQuiet(order)
    order.quiet, order.waived = true, true
    Quote(order)
end

local function AddGroupPortal(name, guid, city)
    local existing = FindOrder(name, "portal")
    if existing and (existing.paid or not city or city == existing.city) then Print(name .. " is already in the queue.") return end
    if not city or not KnowsSpell(city.spell) then
        Print(("%s didn't name a city you can open a portal to, so ask them where they want to go."):format(name))
        return
    end
    local refusal = PortalRefusal(existing)
    if refusal then Print(("%s wasn't added: \"%s\""):format(name, refusal)) return end
    local order = FindOrAdd(name, guid, "portal")
    order.city = city
    if not existing then MakeQuiet(order) end
    talks[name] = nil
    Print(("%s: %s."):format(name, Describe(order)))
end

-- Each click adds one stack. A buyer hears about it once we've stopped clicking,
-- someone in our party or raid (`grouped`) doesn't.
local function AddStack(name, guid, items, grouped)
    local existing = FindOrder(name, "goods")
    local request = { items = items, level = LevelOf(guid) or existing and existing.level }
    local refusal = DropUnavailable(request)
    if next(items) == nil then Print(("%s: %s"):format(name, refusal)) return end
    if Total(items) + (existing and Total(existing.items) or 0) > ns.MAX_ORDER then
        Print(("%s already has the most you can make per order."):format(name))
        return
    end
    local order = FindOrAdd(name, guid, "goods")
    if not existing then
        if grouped then MakeQuiet(order) else order.cold = not InMyGroup(order) end
    end
    ns.SetLevel(order, request.level)
    if not order.prices then Quote(order) end
    for good, stacks in pairs(items) do order.items[good] = (order.items[good] or 0) + stacks end
    if not grouped and not order.quiet then order.announce = GetTime() + CLICK_PAUSE end
    talks[name] = nil
    Print(("%s: %s."):format(name, Describe(order)))
end

function AnnounceClicks()
    for i, order in ipairs(orders) do
        if order.announce and GetTime() >= order.announce then
            order.announce, order.feeChanged = nil, nil
            order.toldWaived = order.waived
            Confirm(order, i, "Saw your message! ")
        elseif order.feeChanged and GetTime() >= order.feeChanged then
            order.feeChanged = nil
            if order.waived ~= order.toldWaived and not order.quiet then   -- not if we changed our mind right away
                order.toldWaived = order.waived
                Whisper(order.name, order.waived and ("Good news: %s is on me, no need to pay!"):format(Describe(order))
                    or ("Correction: %s is %s after all, sorry!"):format(Describe(order), Money(Cost(order))))
            end
        end
    end
end

function OnLinkClick(link)
    if IsSecret(link) or type(link) ~= "string" then return end
    local guid, name, category, city = link:match("^addon:VendingMachine:([^:]*):([^:]*):(%a+):([^:]*)$")
    if not guid or not db then return end
    if not db.on then Print("the machine is paused, so start it first.") return end
    ns.Back()
    if ns.shopBuyers[name] then ns.shopBuyers[name].whisper = true end

    if category == "trade" or category == "far" or category == "yell" or category == "general" then
        ApproachForPortal(name, guid, ns.CITY_BY_NAME[city], category == "yell" and "Heard you yell! "
            or category == "general" and "Saw you in General chat! " or "Saw you in trade chat!" .. (category == "far" and Where() or "") .. " ")
    elseif category == "partyportal" then
        AddGroupPortal(name, guid, ns.CITY_BY_NAME[city])
    else
        local good = category:gsub("^party", "")
        AddStack(name, guid, { water = good ~= "food" and 1 or nil, food = good ~= "water" and 1 or nil }, good ~= category)
    end
    Refresh()
end

end

-- The ad with {water}, {food}, {portal}, {cities} and {zone} filled in, and {combo}
-- for ads from before 2.0.17.
local function AdText()
    local prices = PricesFor()
    local zone = GetZoneText()
    local values = {
        water = Money(prices.water), food = Money(prices.food), combo = Money(prices.water + prices.food),
        portal = Money(prices.portal), cities = CityList() or "none", zone = not IsSecret(zone) and zone or "",
    }
    return (db.adText:gsub("{(%a+)}", function(key) return values[key:lower()] end))
end

-- Seconds until this kind of ad may be sent again, 0 or less if it's allowed now.
local function AdWait(kind)
    return math.ceil(AD_GAP - (GetTime() - lastAd[kind]))
end

-- The number of this city's Trade (Local), or nil, and the names of all our channels.
-- `wanted` looks for another channel instead.
local function FindLocalTrade(wanted)
    -- Outside its zone a channel can stay in the list, marked as disabled.
    local disabled, list = {}, GetChannelList and { GetChannelList() } or {}
    for i = 1, #list, 3 do
        if not IsSecret(list[i]) and not IsSecret(list[i + 2]) and list[i + 2] then disabled[list[i]] = true end
    end
    local target, joined = nil, {}
    for i = 1, 20 do
        local index, channel = GetChannelName(i)
        if index and index > 0 and type(channel) == "string" and not IsSecret(channel) then
            joined[#joined + 1] = index .. ". " .. channel
            if not target and not disabled[index] and (wanted or IsLocalTrade)(channel) then target = index end
        end
    end
    return target, joined
end

-- Where buyers can ask for a mage: the number and name of Trade (Local) in cities, or else
-- of General, or nil.
function ns.AskChannel()
    local trade = FindLocalTrade()
    if trade then return trade, "Trade (Local)" end
    local general = FindLocalTrade(IsGeneral)
    return general, general and "General"
end

-- Counts down on the button, grayed out, until that kind of ad may be sent again.
-- The Trade Ad button is also gray where there's no Trade (Local).
function ns.UpdateAdButton(button, kind)
    local label, wait = kind == "YELL" and "Yell " or "Trade ", AdWait(kind)
    button:SetText(label .. (wait > 0 and wait or "Ad"))
    button:SetEnabled(db.marketing and ns.IsOpen() and wait <= 0 and (kind == "YELL" or FindLocalTrade() ~= nil))
end

-- Sends the ad to the city's Trade (Local) channel ("CHANNEL") or as a "YELL". The
-- game wants a click or key press for each one.
local function SendAd(kind)
    if not db.marketing then Print("Marketing is off. Turn it on with /vm marketing.") return end
    if not ns.IsOpen() then Print("you're not open for orders, so there's nothing to advertise.") return end
    if ChatLocked() then Print("the game doesn't allow that right now.") return end
    if AdWait(kind) > 0 then Print(("wait %d seconds before advertising there again."):format(AdWait(kind))) return end
    local text = AdText()
    if #text > 255 then Print("your ad is too long for one chat message.") return end
    local target
    if kind == "CHANNEL" then
        local joined
        target, joined = FindLocalTrade()
        if not target then
            Print("I can't find Trade (Local). It only works in a city. Your channels: "
                .. (#joined > 0 and table.concat(joined, ", ") or "none"))
            return
        end
    end
    lastAd[kind] = GetTime()
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    send(text, kind, nil, target)
end
---------------------------------------------------------------- the trade window

local function ReadTrade()
    local level = UnitLevel("npc")
    if IsSecret(level) or not level or level <= 0 then level = nil end
    local order = FindUnpaid(trade)
    -- Now we see their real level, and with that what they get and pay.
    if order and order.service == "goods" and level and level ~= order.level then
        ns.SetLevel(order, level)
        order.levelKnown = true
    end
    local t = {
        order = order,
        ranks = {},
        loaded = {},
        need = {},
        paid = tonumber(GetTargetTradeMoney()) or 0,
        stray = (tonumber(GetPlayerTradeMoney()) or 0) > 0,
    }
    local goodOf = {}
    for _, good in ipairs(ns.GOOD_LIST) do
        local rank = BestRank(good, level or order and (order.level or LevelOf(order.guid)))
        t.ranks[good], t.loaded[good], t.need[good] = rank, 0, 0
        if rank then goodOf[rank.item] = good end
    end
    for slot = 1, MAX_STACKS do
        local link = GetTradePlayerItemLink(slot)
        if link then
            local _, _, quantity = GetTradePlayerItemInfo(slot)
            local item = tonumber(link:match("item:(%d+)"))
            local good = goodOf[item]
            if good and quantity == StackSize(item) then
                t.loaded[good] = t.loaded[good] + 1
            else
                t.stray = true
            end
        elseif not t.emptySlot then
            t.emptySlot = slot
        end
    end
    -- Only we can take our own items out again, so then we stop putting them in.
    local loaded = Total(t.loaded)
    if loaded < (trade.loaded or 0) then trade.handsOff = true end
    trade.loaded = loaded
    if order and order.service == "portal" then
        t.due = order.price
        -- A drink on the house, unless we took it out of the window again.
        local gift = db.freeDrinks and t.ranks.water and UsesMana(order.guid or trade.guid) and 1 or 0
        t.need.water = trade.handsOff and 0 or gift
        if t.loaded.food > 0 or t.loaded.water > gift then t.stray = true end
        return t
    end
    local prices = order and order.prices or PricesFor(trade.guid, level)
    t.free = not order and prices.water + prices.food == 0
    if order then
        t.need = Batch(order)
    else   -- walk-up: the gold they put in decides, for the first thing we sell
        for _, good in ipairs(ns.GOOD_LIST) do
            if Sells(good) then
                if prices[good] > 0 then
                    t.need[good] = math.min(MAX_STACKS, math.floor(t.paid / prices[good]))
                end
                break
            end
        end
    end
    local handed = {}
    for _, good in ipairs(ns.GOOD_LIST) do handed[good] = math.max(t.need[good], t.loaded[good]) end
    t.due = order and math.max(0, Worth(order, handed) - (order.credit or 0)) or Value(handed, prices)
    return t
end

local function LoadOneStack(t, rank)
    if GetTime() < loadingUntil then return end
    if CursorHasItem() then
        if cursorIsOurs then ClearCursor() end
        cursorIsOurs = false
        return
    end
    local bags = ScanBags(rank.item)
    if not bags.bag or not t.emptySlot then return end
    loadingUntil = GetTime() + 1
    cursorIsOurs = true
    C_Container.PickupContainerItem(bags.bag, bags.slot)
    ClickTradeButton(t.emptySlot)
end

---------------------------------------------------------------- deciding the next step

local function Idle(label)
    return { kind = "none", label = label }
end

-- Each cast makes its own stack (18 + 18, not 20 + 16), so drop one partial
-- stack onto another. The game fills the target and leaves the rest behind.
local function MergeStacks(parts)
    if GetTime() < merge.untilTime then return end
    if CursorHasItem() then
        if cursorIsOurs then ClearCursor() end
        cursorIsOurs = false
        return
    end
    local counts = {}
    for i, part in ipairs(parts) do counts[i] = part.bag .. ":" .. part.slot .. "=" .. part.count end
    local before = table.concat(counts, " ")
    merge.tries = before == merge.before and merge.tries + 1 or 1
    merge.before = before
    merge.untilTime = GetTime() + 1

    local from, to = parts[#parts], parts[1]
    cursorIsOurs = true
    C_Container.PickupContainerItem(from.bag, from.slot)
    if CursorHasItem() then C_Container.PickupContainerItem(to.bag, to.slot) end
    if cursorIsOurs and CursorHasItem() then ClearCursor() end
    cursorIsOurs = false
end

-- The step that gets our mana back, or nil if there's enough for this spell.
local function Recover(spell)
    local mana = ManaPercent()
    if GetTime() < drinkingUntil then
        if IsPlayerMoving() or (mana and mana >= 90) then
            drinkingUntil = 0
        else
            return Idle(mana and ("Drinking... %d%% mana"):format(mana) or "Drinking...")
        end
    end
    if OutOfMana(spell) then
        local drink = OwnDrink()
        if not drink then return Idle("Out of mana, nothing to drink") end
        return { kind = "drink", label = "Drink (low mana)", type = "item", value = "item:" .. drink.item }
    end
end

-- Combine what we have, then conjure, or drink first when mana is too low.
local function Produce(good, rank, have, need, who)
    if GetTime() < merge.untilTime then return Idle("Combining stacks...") end
    local bags = ScanBags(rank.item)
    if bags.partial > 1 then
        -- Three tries without any change means the game won't let us.
        return { kind = "merge", parts = bags.parts, auto = merge.tries < 3, label = "Combine stacks of " .. good }
    end
    if bags.free == 0 then return Idle("Bags are full") end
    return Recover(rank.spell) or {
        kind = "conjure", type = "spell", value = rank.spell,
        label = ("Conjure %s for %s (%d/%d)"):format(good, who, have, need),
    }
end

local function NextForTrade()
    local t = ReadTrade()
    trade.terms = t
    if t.stray then return Idle("Remove other items or gold first") end
    if not t.order and IsBlocked(trade.name, trade.guid) then return Idle(trade.name .. " is on your block list") end
    if trade.accepted then return Idle("Waiting for " .. trade.name .. " to accept") end
    if t.order and t.order.city and Runes() == 0 then return Idle("No Rune of Portals left") end
    if not t.order or t.order.service ~= "portal" then
        if not t.order and not Sells("water") and not Sells("food") then return Idle(trade.name .. " has no order") end
        if t.free and Total(t.loaded) == 0 then return Idle("No order: drag stacks in yourself") end
        if Total(t.need) == 0 and Total(t.loaded) == 0 then return Idle("Waiting for gold from " .. trade.name) end
    end

    for _, good in ipairs(ns.GOOD_LIST) do
        local loaded, need, rank = t.loaded[good], t.need[good], t.ranks[good]
        if loaded < need then
            if not rank then return Idle("No " .. good .. " for their level") end
            if ScanBags(rank.item).full > 0 then
                return { kind = "load", label = ("Load %s (%d/%d)"):format(good, loaded, need), terms = t, rank = rank,
                    auto = t.order ~= nil and not trade.handsOff }   -- gold without an order may be for something else
            end
            local step = Produce(good, rank, loaded, need, trade.name)
            -- A free drink is no reason to hold up a sale: skip it if we can't make it now.
            if t.order and t.order.service == "portal" and step.kind ~= "conjure" and step.kind ~= "merge" then break end
            return step
        end
    end
    if t.paid < t.due then
        return Idle(("Offered %s of %s"):format(t.paid > 0 and Money(t.paid) or "0", Money(t.due)))
    end
    return { kind = "accept", label = ("Accept %s from %s"):format(Money(t.paid), trade.name), terms = t }
end

local function TradeAction(order)
    return {
        kind = "trade", order = order, label = "Trade " .. order.name,
        type = "macro", value = "/targetexact " .. order.name,   -- PostClick checks who we got
    }
end

local function NextForGoods(order)
    local good, rank, have, need = Missing(order)
    if not good then return TradeAction(order) end
    if not rank then return Idle("You can't conjure " .. good .. " yet") end
    return Produce(good, rank, have, need, order.name)
end

-- While a portal buyer is on their way: make the free stack of water they'll get.
local function PrepareDrink(order)
    local level = db.freeDrinks and UsesMana(order.guid) and (LevelOf(order.guid) or order.shop and order.level)
    local rank = level and BestRank("water", level)
    if not rank or ScanBags(rank.item).full > 0 then return nil end
    local step = Produce("water", rank, 0, 1, order.name)
    step.order = order   -- it's still their turn
    return step.kind ~= "none" and step or nil
end

-- Payment first, then the group, then the portal.
local function NextForPortal(order)
    if Runes() == 0 then return Idle("No Rune of Portals left") end
    if not order.paid and order.price > 0 then
        return not IsNear(order) and PrepareDrink(order) or TradeAction(order)
    end
    if not InMyGroup(order) then
        return { kind = "invite", order = order, label = "Invite " .. order.name }
    end
    return Recover(order.city.spell) or {
        kind = "portal", order = order, type = "spell", value = order.city.spell,
        label = ("%s portal for %s"):format(order.city.name, order.name),
    }
end

-- With spots that don't expire, buyers may be far away: serve whoever is here,
-- and meanwhile make everything that was ordered.
local function NextForAll()
    for _, order in ipairs(orders) do
        if order.service == "portal" then
            if (order.paid and InMyGroup(order)) or IsNear(order) then return NextForPortal(order) end
        elseif IsNear(order) and not Missing(order) then
            return TradeAction(order)
        end
    end
    local first
    local wanted = WalkGoods(function(_, short) first = first or (short and short.rank and short) end)
    if not first then return nil end
    local bags = ScanBags(first.rank.item)
    if bags.free == 0 and bags.partial < 2 then return nil end   -- full: hand something over first
    return Produce(first.good, first.rank, first.have, wanted[first.rank.item], "orders")
end

-- Buyers we invited and opened a portal for. Once they're through, we remove them
-- from the group. The game wants a click for that, so it rides along with the next one.
local travelers = {}
local MapOf, CheckTravelers, Leaving, RemoveTravelers
do
local PORTAL_GONE = 75       -- seconds; a portal stays open for a minute
local WATCH_TRAVELER = 300

function MapOf(unit)
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit(unit)
    return not IsSecret(map) and type(map) == "number" and map or nil
end

local function GroupUnit(guid)
    local kind = IsInRaid() and "raid" or "party"
    for i = 1, kind == "raid" and 40 or 4 do
        local other = UnitGUID(kind .. i)
        if other and not IsSecret(other) and other == guid then return kind .. i end
    end
end

local function HasArrived(traveler)
    local unit = GroupUnit(traveler.guid)
    local map = unit and MapOf(unit)
    if not map then return false end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local name = info and info.name
    if name and not IsSecret(name) and name:lower():find(traveler.city.name:lower(), 1, true) then return true end
    -- Other game languages name the city differently. When the portal is gone and
    -- they're out of sight on another map, they took it, or it no longer matters.
    if GetTime() - traveler.at < PORTAL_GONE or not traveler.map or map == traveler.map then return false end
    local visible = UnitIsVisible(unit)
    return not IsSecret(visible) and not visible
end

function CheckTravelers()
    local now = GetTime()
    for i = #travelers, 1, -1 do
        local t = travelers[i]
        if not InMyGroup(t) or (not t.arrived and now - t.at > WATCH_TRAVELER) then
            table.remove(travelers, i)
        elseif t.removed and now - t.removed > 3 then
            table.remove(travelers, i)
            Print(("the game didn't remove %s from your group. You can do it yourself."):format(t.name))
        elseif not t.arrived then
            t.arrived = HasArrived(t)
        end
    end
end

-- Those who can go: arrived, and nothing else on order.
function Leaving()
    local list = {}
    if #travelers == 0 or not UnitIsGroupLeader("player") then return list end
    for _, t in ipairs(travelers) do
        if t.arrived and not t.removed and not FindOrder(t.name) then list[#list + 1] = t end
    end
    return list
end

function RemoveTravelers()
    local uninvite = C_PartyInfo and C_PartyInfo.UninviteUnit or UninviteUnit
    for _, t in ipairs(Leaving()) do
        t.removed = GetTime()
        uninvite(t.name)
        if t.city then Whisper(t.name, "Safe travels!") end
    end
end

end

local function NextAction()
    if InCombatLockdown() then return Idle("In combat") end
    if not db.on then return Idle("Paused") end
    if trade then
        -- When closed, a trade without an order is none of our business.
        return (ns.IsOpen() or FindUnpaid(trade)) and NextForTrade() or Idle(ns.ClosedReason())
    end

    if ns.Flying() then return Idle(db.provider == "off" and ns.ClosedReason() or "On a flight path") end
    if ns.away then return Idle(db.provider == "off" and ns.ClosedReason() or "Away. Press when you're back") end

    DropExpired()
    local order = orders[1]
    local prepare = order and not db.expire and NextForAll()
    if prepare then return prepare end
    if order then
        return order.service == "portal" and NextForPortal(order) or NextForGoods(order)
    end

    if not ns.IsOpen() then return Idle(ns.ClosedReason()) end
    for _, good in ipairs(ns.GOOD_LIST) do
        if Sells(good) then
            local rank, stock = BestRank(good), db[ns.GOODS[good].stock]
            local full = ScanBags(rank.item).full
            if full < stock then return Produce(good, rank, full, stock, "stock") end
        end
    end
    return Idle("Waiting for customers")
end

-- Tell the person at the front that it's their turn.
local function NotifyFront()
    if ChatLocked() then return end   -- everyone hears from us once it's over
    AnnounceClicks()
    CheckInvites()
    CheckApproaches()
    if ns.Flying() or ns.away then return end   -- nobody can come to us now; they hear it after landing
    local order = orders[1]
    if not order or trade or order.announce then return end
    if order.delivered and lastTrade and GetTime() - lastTrade.closed < 1 then return end   -- let the bags settle
    if not db.expire then   -- tell everyone whose goods are in our bags
        if lastTrade and GetTime() - lastTrade.closed < 1 then return end
        WalkGoods(function(other, short)
            if short or other.notified or other.announce or other.quiet then return end
            other.notified = GetTime()
            Whisper(other.name, TurnText(other))
        end)
    end
    if order.quiet then return end
    if action.order == order and not order.notified then
        order.notified = GetTime()
        if order.service == "portal" and not InMyGroup(order) then Invite(order) end
        Whisper(order.name, TurnText(order))
    elseif order.service == "goods" and (db.expire or order.delivered) and order.waited and not order.told and not order.notified then
        order.told = true
        Whisper(order.name, order.delivered and ("Thanks! %s to go. Stay close, I'm making more now."):format(Stacks(Total(order.items)))
            or "You're up next, I'm making your " .. GoodNames(order.items) .. " now. Start heading my way!")
    end
end

do

-- They paid for a portal, so it's the next step. People in our group can see that
-- happen. If they're from the shop, their window says so too.
local function PortalPaid(order)
    order.paid, order.notified = true, GetTime()
    MoveOrder(order, 1)   -- they're standing here, so serve them now
    local buyer = ns.shopBuyers[order.name]
    if not InMyGroup(order) then
        Invite(order)
        Whisper(order.name, ("Thanks! Please join my group, or you can't use the portal to %s."):format(order.city.name))
    elseif buyer and buyer.live and not buyer.whisper then
        Whisper(order.name, ("Thanks! I'll open your portal to %s next, so stay close."):format(order.city.name))
    end
end

-- All water and food is handed over. If a portal comes after it, the order goes on as
-- a paid portal. Returns whether it does.
function ns.GoOnWithPortal(order)
    if order.service ~= "goods" or not order.city then return false end
    order.service, order.items = "portal", {}
    order.credit, order.gift, order.delivered, order.told = nil, nil, nil, nil
    PortalPaid(order)
    return true
end

function ns.CompleteTrade(done)
    local sold = done and (done.final or done.terms)
    if not sold or done.counted then return end
    local order = sold.order
    if not order and not ns.IsOpen() then return end   -- just us, giving something away by hand
    if order and order.service == "portal" then
        if sold.paid < sold.due then return end
        done.counted = true
        session.gold = session.gold + sold.paid
        PortalPaid(order)
    elseif Total(sold.loaded) > 0 then
        done.counted = true
        session.gold = session.gold + sold.paid
        session.stacks = session.stacks + Total(sold.loaded)
        if order then
            order.credit = math.max(0, (order.credit or 0) + sold.paid - Worth(order, sold.loaded))
            order.items = Minus(order.items, sold.loaded)
        end
        if order and Total(order.items) > 0 then
            order.delivered, order.waited, order.told, order.notified = true, true, nil, nil
            MoveOrder(order, 1)   -- they're standing here; NotifyFront tells them about the rest
        elseif not (order and ns.GoOnWithPortal(order)) then
            if order then RemoveOrder(order) end
            -- Shop buyers were invited too. Without a portal they're done, so make room in the group.
            if order and order.shop and order.invited and order.guid and not FindOrder(order.name) then
                local known = false
                for _, t in ipairs(travelers) do known = known or t.guid == order.guid end
                if not known then travelers[#travelers + 1] = { name = order.name, guid = order.guid, at = GetTime(), arrived = true } end
            end
            if order and not order.quiet or not order and done.canWhisper then
                Whisper(order and order.name or done.name, ("Thanks, enjoy your %s!"):format((GoodNames(sold.loaded))))
            end
        end
    end
end

end

-- In case the game's "Trade complete" message never reaches us: the gold did.
local function CheckClosedTrade()
    local done = lastTrade
    if not done or done.counted or not done.final or done.final.paid == 0 or GetTime() - done.closed > 3 then return end
    if GetMoney() - done.money >= done.final.paid then ns.CompleteTrade(done) end
end

---------------------------------------------------------------- the window

local frame = CreateFrame("Frame", "VendingMachineFrame", UIParent, "BackdropTemplate")
frame:SetSize(240, 122)
frame:SetPoint("CENTER", 0, -180)
frame:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
frame:SetBackdropColor(0.05, 0.08, 0.15, 0.9)
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self)
    if not InCombatLockdown() then self:StartMoving() end
end)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relative, x, y = self:GetPoint()
    db.position = { point, relative, x, y }
end)

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
title:SetPoint("TOPLEFT", 10, -8)
title:SetWidth(200)
title:SetWordWrap(false)
title:SetJustifyH("LEFT")

local footer = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
footer:SetPoint("BOTTOMLEFT", 10, 50)
footer:SetWidth(222)
footer:SetWordWrap(false)
footer:SetJustifyH("LEFT")

local vend = CreateFrame("Button", "VendingMachineButton", frame, "UIPanelButtonTemplate,SecureActionButtonTemplate")
vend:SetSize(224, 32)
vend:SetPoint("TOP", 0, -24)
if vend:GetFontString() then vend:GetFontString():SetWidth(208) end   -- long labels take two lines
vend:RegisterForClicks("AnyUp")
vend:SetAttribute("useOnKeyDown", false)

-- Pause and start, in the top right corner. The icons are drawn from plain bars.
local toggle = CreateFrame("Button", "VendingMachinePauseButton", frame, "UIPanelButtonTemplate")
toggle:SetSize(18, 18)
toggle:SetPoint("TOPRIGHT", -7, -5)
local pauseIcon, startIcon = {}, {}
do
local function AddBar(icon, x, width, height, r, g, b)
    local bar = toggle:CreateTexture(nil, "OVERLAY")
    bar:SetColorTexture(r, g, b)
    bar:SetSize(width, height)
    bar:SetPoint("CENTER", x, 0)
    icon[#icon + 1] = bar
end
AddBar(pauseIcon, -2, 2, 8, 1, 0.82, 0)
AddBar(pauseIcon, 2, 2, 8, 1, 0.82, 0)
for i = 0, 3 do AddBar(startIcon, i * 2 - 3, 2, 8 - i * 2, 0.25, 1, 0.25) end   -- a triangle
end

local function ToggleTip()
    GameTooltip:SetOwner(toggle, "ANCHOR_TOP")
    GameTooltip:SetText(db.on and "Pause" or "Start")
    GameTooltip:AddLine(db.on and "Stop answering whispers. The queue is kept." or "Answer whispers and serve the queue again.", 1, 1, 1)
    GameTooltip:Show()
end
toggle:SetScript("OnEnter", ToggleTip)
toggle:SetScript("OnLeave", function() GameTooltip:Hide() end)

local hide = CreateFrame("Button", "VendingMachineHideButton", frame, "UIPanelButtonTemplate")
hide:SetSize(66, 18)
hide:SetPoint("BOTTOMRIGHT", -8, 8)
hide:SetText("Hide")
hide:SetScript("OnClick", function()
    ns.commands.hide()
    Refresh()
end)

local ad = CreateFrame("Button", "VendingMachineAdButton", frame, "UIPanelButtonTemplate")
ad:SetSize(77, 18)
ad:SetPoint("BOTTOMLEFT", 8, 8)
ad:SetScript("OnClick", function()
    SendAd("CHANNEL")
    Refresh()
end)

local yell = CreateFrame("Button", "VendingMachineYellButton", frame, "UIPanelButtonTemplate")
yell:SetSize(77, 18)
yell:SetPoint("LEFT", ad, "RIGHT", 2, 0)
yell:SetScript("OnClick", function()
    SendAd("YELL")
    Refresh()
end)

local free = CreateFrame("Button", "VendingMachineFreeButton", frame, "UIPanelButtonTemplate")
free:SetSize(224, 18)
free:SetPoint("BOTTOMRIGHT", -8, 28)

-- The queue list. It's a separate frame because the main one holds a secure
-- button, which would stop us resizing it in combat.
local ROWS, ROW_HEIGHT = 8, 51   -- a card per order: the name, and below it what they want
local queue = CreateFrame("Frame", "VendingMachineQueue", UIParent, "BackdropTemplate")
queue:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, 2)
queue:SetWidth(240)
queue:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
queue:SetBackdropColor(0.05, 0.08, 0.15, 0.9)
queue:Hide()

local more = queue:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
more:SetPoint("BOTTOMLEFT", 10, 7)

-- Blocked people leave the queue, unless they already paid.
local function DropBlocked()
    for i = #orders, 1, -1 do
        if IsBlocked(orders[i].name, orders[i].guid) and not Owed(orders[i]) then table.remove(orders, i) end
    end
end

-- Ignores someone from now on.
local function Block(name, guid)
    if not IsBlocked(name, guid) then db.blocked[#db.blocked + 1] = { name = name, guid = guid } end
    talks[name] = nil
    DropBlocked()
    Print(name .. " is blocked. Undo it with /vm unblock " .. name)
end

-- A small arrow button, with the arrows of the chat window. `way` is "Up" or "Down".
local function AddArrow(row, way, tip)
    local arrow = CreateFrame("Button", nil, row)
    arrow:SetSize(18, 18)
    local image = "Interface\\ChatFrame\\UI-ChatIcon-Scroll" .. way .. "-"
    arrow:SetNormalTexture(image .. "Up")
    arrow:SetPushedTexture(image .. "Down")
    arrow:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    arrow:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tip)
        GameTooltip:Show()
    end)
    arrow:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return arrow
end

local rows = {}
do
local GRAY, YELLOW, GREEN = { 0.35, 0.38, 0.45 }, { 1, 0.82, 0 }, "|cff40ff40%s|r"

-- Nothing to waive when they paid, or when it's free anyway.
local function CanWaive(order)
    if order.paid then return false end
    if order.waived then return not ns.IsFree() end
    return Cost(order) > 0
end

local function ClassColor(guid)
    local class = guid and select(2, GetPlayerInfoByGUID(guid))
    local color = class and not IsSecret(class) and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color then return color.r, color.g, color.b end
    return 1, 1, 1
end

local function ItemIcon(good, level)
    local rank = BestRank(good, level) or BestRank(good)
    return rank and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(rank.item)
end

-- The whole order in words, for when the pictures aren't enough.
local function CardTip(row)
    local order = row.order
    if not order then return end
    GameTooltip:SetOwner(row, "ANCHOR_TOP")
    GameTooltip:SetText(order.name)
    GameTooltip:AddLine((Describe(order):gsub("^%l", string.upper)), 1, 1, 1, true)
    if order.gift then GameTooltip:AddLine("Includes 1 free stack of water with the portal.", 1, 1, 1) end
    local cost = order.paid and 0 or Cost(order)
    GameTooltip:AddLine(order.waived and "Fee waived" or cost > 0 and "Still to pay: " .. Money(cost) or Owed(order) and "Already paid" or "Nothing to pay", 1, 1, 1)
    if Due(order) < cost then GameTooltip:AddLine("In the next trade: " .. Money(Due(order)), 1, 1, 1) end
    if order.notified then GameTooltip:AddLine("They know it's their turn.", 1, 0.82, 0) end
    GameTooltip:Show()
end

local function HideTip() GameTooltip:Hide() end

local function WaiveTip(row)
    if not row.order then return end
    GameTooltip:SetOwner(row.waive, "ANCHOR_TOP")
    GameTooltip:SetText(row.order.waived and "Charge them after all" or "Waive the fee")
    GameTooltip:Show()
end

for i = 1, ROWS do
    local row = CreateFrame("Frame", "VendingMachineRow" .. i, queue, "BackdropTemplate")
    row:SetSize(224, ROW_HEIGHT - 3)
    row:SetPoint("TOPLEFT", 8, -8 - (i - 1) * ROW_HEIGHT)
    row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    row:SetBackdropColor(0, 0, 0, 0.35)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function() CardTip(row) end)
    row:SetScript("OnLeave", HideTip)

    row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.remove:SetSize(20, 20)
    row.remove:SetPoint("BOTTOMRIGHT", -5, 5)
    row.remove:SetText("x")
    row.remove:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.remove:SetScript("OnClick", function(_, button)
        if not row.order then return end
        RemoveOrder(row.order)
        talks[row.order.name] = nil
        if IsShiftKeyDown() then
            Block(row.order.name, row.order.guid)
        elseif IsCold(row.order) then
            Print(row.order.name .. " never answered, so I removed them without a whisper.")
        elseif row.order.quiet and not Owed(row.order) then
            Print(("removed %s for %s, without a whisper."):format(Describe(row.order), row.order.name))
        elseif button ~= "RightButton" then   -- right-click removes without a whisper
            local paid = Owed(row.order) and Money(row.order.paid and row.order.price or row.order.credit)
            Whisper(row.order.name, ("Sorry, I've had to cancel your order for %s."):format(Describe(row.order))
                .. (paid and (" I still have your %s, so come see me to get it back."):format(paid) or ""))
        end
        if Owed(row.order) then
            Print(row.order.name .. " had already paid " .. Money(row.order.paid and row.order.price or row.order.credit) .. ".")
        end
        HideTip()
        Refresh()
    end)
    row.remove:SetScript("OnEnter", function()
        GameTooltip:SetOwner(row.remove, "ANCHOR_TOP")
        GameTooltip:SetText("Cancel this order")
        GameTooltip:AddLine("Right-click: without a whisper", 1, 1, 1)
        GameTooltip:AddLine("Shift-click: block them too", 1, 1, 1)
        GameTooltip:Show()
    end)
    row.remove:SetScript("OnLeave", HideTip)

    -- Waives the fee, or brings it back.
    row.waive = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.waive:SetSize(20, 20)
    row.waive:SetPoint("RIGHT", row.remove, "LEFT", -2, 0)
    row.present = row.waive:CreateTexture(nil, "OVERLAY")   -- the coin is for the price check
    row.present:SetTexture("Interface\\Icons\\INV_Misc_Gift_01")
    row.present:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.present:SetSize(14, 14)
    row.present:SetPoint("CENTER")
    row.waive:SetScript("OnClick", function()
        local order = row.order
        if not order or not CanWaive(order) then return end
        order.waived = not order.waived or nil
        order.feeChanged = GetTime() + CLICK_PAUSE
        Quote(order)
        Refresh()
        WaiveTip(row)
    end)
    row.waive:SetScript("OnEnter", function() WaiveTip(row) end)
    row.waive:SetScript("OnLeave", HideTip)

    -- Sends them to the back of the queue.
    row.skip = AddArrow(row, "Down", "Skip: move to the back of the queue")
    row.skip:SetPoint("TOPRIGHT", -4, -3)
    row.skip:SetScript("OnClick", function()
        local order = row.order
        if not order then return end
        -- When preparing ahead they've been told it's ready, and that stays true.
        if db.expire or order.service == "portal" then order.notified = nil end
        order.told, order.waited = nil, true
        MoveOrder(order, #orders)
        Refresh()
    end)

    row.first = AddArrow(row, "Up", "First: move to the front of the queue")
    row.first:SetPoint("RIGHT", row.skip, "LEFT", -2, 0)
    row.first:SetScript("OnClick", function()
        if row.order then MoveOrder(row.order, 1) end
        Refresh()
    end)

    row.invite = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.invite:SetSize(28, 16)
    row.invite:SetPoint("RIGHT", row.first, "LEFT", -2, 0)
    row.invite:SetText("Inv")
    row.invite:SetScript("OnClick", function()
        if row.order then Invite(row.order) end
    end)

    -- The game has no bold letters; an outline makes them heavier.
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local font, size = row.name:GetFont()
    if font then row.name:SetFont(font, size, "OUTLINE") end
    row.name:SetPoint("TOPLEFT", 6, -6)
    row.name:SetWidth(140)
    row.name:SetWordWrap(false)
    row.name:SetJustifyH("LEFT")

    -- What they still have to pay.
    row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.price:SetJustifyH("RIGHT")

    -- A picture for each thing, with the number of stacks on it. Each city has its own.
    row.icons = {}
    for _, what in ipairs({ "water", "food", "portal" }) do
        local picture = row:CreateTexture(nil, "ARTWORK")
        picture:SetSize(20, 20)
        picture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        picture.count = row:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        picture.count:SetPoint("BOTTOMRIGHT", picture, "BOTTOMRIGHT", 1, 0)
        row.icons[what] = picture
    end
    rows[i] = row
end

local function DrawCard(row, order, position)
    row.name:SetText(order.name)
    row.name:SetTextColor(ClassColor(order.guid))
    -- A yellow edge means they've been told it's their turn.
    local edge = order.notified and YELLOW or GRAY
    row:SetBackdropBorderColor(edge[1], edge[2], edge[3])

    local x = 6
    for _, what in ipairs({ "water", "food", "portal" }) do
        local picture, icon = row.icons[what], nil
        local count = what == "portal" and (order.city and 1 or 0) or order.items[what] or 0
        if what ~= "portal" then
            icon = count > 0 and ItemIcon(what, order.level)
        elseif order.city then
            icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(order.city.spell)
        end
        picture:SetShown(count > 0)
        picture.count:SetText(what ~= "portal" and count > 0 and count or "")
        if count > 0 then
            picture:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            picture:SetPoint("BOTTOMLEFT", x, 5)
            x = x + 24
        end
    end

    local cost = order.paid and 0 or Cost(order)
    row.price:SetText(cost > 0 and Money(cost) or Owed(order) and GREEN:format("paid")
        or db.charge and GREEN:format("free") or "")
    local waive = CanWaive(order)
    row.waive:SetShown(waive)
    row.present:SetDesaturated(order.waived and true or false)
    row.price:SetPoint("RIGHT", waive and row.waive or row.remove, "LEFT", -5, 0)

    row.first:SetShown(position > 1)
    row.skip:SetShown(position < #orders)
    row.invite:SetShown(not InMyGroup(order))
end

function ns.UpdateQueue()
    queue:SetShown(#orders > 0 and frame:IsShown())
    for i, row in ipairs(rows) do
        local order = orders[i]
        row.order = order
        row:SetShown(order ~= nil)
        if order then DrawCard(row, order, i) end
    end
    more:SetText(#orders > ROWS and ("+ %d more"):format(#orders - ROWS) or "")
    local height = 13 + math.min(#orders, ROWS) * ROW_HEIGHT + (#orders > ROWS and 14 or 0)
    queue:SetHeight(height)
    -- Below the window, unless it would leave the screen there and has more room above.
    local bottom, top, screen = frame:GetBottom(), frame:GetTop(), UIParent:GetHeight()
    local above = bottom and top and screen and bottom < height and screen - top > bottom or false
    if queue.above ~= above then
        queue.above = above
        queue:ClearAllPoints()
        queue:SetPoint(above and "BOTTOMLEFT" or "TOPLEFT", frame, above and "TOPLEFT" or "BOTTOMLEFT", 0, above and -2 or 2)
    end
end

-- A hidden window comes back for a new order, and leaves once everyone is served
-- and gone. `ns.popped` is that; `db.hidden` stays what the mage chose. The game
-- doesn't allow this in combat, so then it happens afterwards.
function ns.PopUp()
    for _, order in ipairs(orders) do
        if not order.seen then
            order.seen = true
            if db.hidden then ns.popped = true end
        end
    end
    if ns.popped and #orders == 0 and #Leaving() == 0 then
        local waiting = false   -- for someone to walk through our portal
        for _, t in ipairs(travelers) do waiting = waiting or not t.arrived end
        if not waiting then ns.popped = nil end
    end
    if not InCombatLockdown() then frame:SetShown(not db.hidden or ns.popped or false) end
end
end
local ATTRIBUTE = { spell = "spell", item = "item", macro = "macrotext" }

-- The game may only know someone's level a moment after they whisper.
local function UpdateLevels()
    for _, order in ipairs(orders) do
        if order.service == "goods" and not order.levelKnown then
            local level = LevelOf(order.guid)
            if level then
                for _, good in ipairs(ns.GOOD_LIST) do
                    if (order.items[good] or 0) > 0 and BestRank(good, level) ~= BestRank(good, order.level) then
                        order.notified = nil
                    end
                end
                ns.SetLevel(order, level)
                order.levelKnown = true
            end
        end
    end
end

-- Returns the warning for the window, and prints it whenever a rune is used.
local lastRunes, noneSince
local function RuneWarning()
    if not db.on or db.provider == "off" or not db.sellPortals or not CityList() then return "" end
    local runes = Runes()
    -- Give the game a moment to say that we don't need any.
    noneSince = runes == 0 and (noneSince or GetTime()) or nil
    if noneSince and GetTime() - noneSince < 5 then return "" end
    local low = runes <= LOW_RUNES
    local text = runes == 0 and "no runes left" or runes == 1 and "1 rune left" or runes .. " runes left"
    if low and (not lastRunes or runes < lastRunes) then Print("|cffff6040portal runes: " .. text .. ".|r") end
    lastRunes = runes
    return low and "  |cffff6040" .. text .. "|r" or ""
end

-- No ad buttons without Marketing, and no Free Mode button when everything is free
-- anyway. The window gets smaller to match.
-- The game doesn't allow resizing in combat; then it happens afterwards.
local function LayOut()
    if (frame.marketing == db.marketing and frame.charge == db.charge) or InCombatLockdown() then return end
    frame.marketing, frame.charge = db.marketing, db.charge
    ad:SetShown(db.marketing)
    yell:SetShown(db.marketing)
    free:SetShown(db.charge)
    free:ClearAllPoints()
    if db.marketing then   -- a row of its own, above the ads
        free:SetSize(224, 18)
        free:SetPoint("BOTTOMRIGHT", -8, 28)
    else                   -- in the place of the ads, next to Hide
        free:SetSize(156, 18)
        free:SetPoint("BOTTOMLEFT", 8, 8)
    end
    local rows = (db.marketing and 1 or 0) + (db.charge and 1 or 0)
    frame:SetHeight(rows == 2 and 122 or rows == 1 and 102 or 84)
    footer:SetPoint("BOTTOMLEFT", 10, rows == 2 and 50 or rows == 1 and 31 or 11)
    footer:SetWidth(rows > 0 and 222 or 152)   -- without other buttons, Hide sits next to it
end

function Refresh()
    if not db then return end
    LayOut()
    ns.CheckAway()
    PauseExpiry()
    CheckClosedTrade()
    UpdateLevels()
    CheckTravelers()
    ns.PopUp()
    action = NextAction()
    -- Waiting anyway? Then the button is free to say goodbye.
    if db.on and not trade and not InCombatLockdown() and (action.kind == "none" or action.kind == "trade" or action.kind == "invite") then
        local leaving = Leaving()
        if #leaving > 0 then
            action = { kind = "remove", label = #leaving == 1 and ("Remove %s from group"):format(leaving[1].name)
                or ("Remove %d from group"):format(#leaving) }
        end
    end

    if db.on and not InCombatLockdown() then NotifyFront() end
    if action.kind == "merge" and autoMove and action.auto then
        MergeStacks(action.parts)
    elseif action.kind == "load" and autoMove and action.auto then
        LoadOneStack(action.terms, action.rank)
    end

    if not InCombatLockdown() then
        vend:SetAttribute("type", action.type)
        if action.type then vend:SetAttribute(ATTRIBUTE[action.type], action.value) end
    end
    vend:SetText(action.label)
    vend:SetAlpha(action.kind == "none" and 0.6 or 1)
    for _, bar in ipairs(pauseIcon) do bar:SetShown(db.on) end
    for _, bar in ipairs(startIcon) do bar:SetShown(not db.on) end
    local prices, now = {}, PricesFor()
    for _, good in ipairs(ns.GOOD_LIST) do
        if Sells(good) then prices[#prices + 1] = good .. (db.charge and " " .. Money(now[good]) or "") end
    end
    if db.sellPortals then prices[#prices + 1] = db.charge and "portal " .. Money(db.portalPrice) or "portals" end
    title:SetText(db.on and not ns.IsOpen() and "|cffff6040" .. ns.ClosedReason() .. "|r" or db.free and "|cff40ff40Free Mode: no charge|r" or (table.concat(prices, ", "):gsub("^%l", string.upper)))
    free:SetText(db.free and "Stop Free Mode" or "Start Free Mode")
    ns.UpdateQueue()
    ns.UpdateAdButton(ad, "CHANNEL")
    ns.UpdateAdButton(yell, "YELL")
    footer:SetText(("%d in queue"):format(#orders)
        .. (db.charge and ", earned " .. (session.gold > 0 and Money(session.gold) or "0") or "") .. RuneWarning())
    ns.UpdateOptions()
    ns.ShopCheck()
end

-- The secure part (cast, drink, target) has already run by the time this fires.
vend:SetScript("PostClick", function()
    if InCombatLockdown() then return end
    ns.Back()
    local clicked = action
    if clicked.kind == "drink" then
        drinkingUntil = GetTime() + 30
    elseif clicked.kind == "trade" then
        local unit = UnitFor(clicked.order.guid)
        if not unit and SamePerson(clicked.order, Person("target")) then unit = "target" end
        if unit then
            InitiateTrade(unit)
        else
            Print(clicked.order.name .. " isn't close enough to trade. If they're on another layer, press Inv next to their name.")
        end
    elseif clicked.kind == "invite" then
        Invite(clicked.order)
    elseif clicked.kind == "merge" then
        MergeStacks(clicked.parts)
    elseif clicked.kind == "load" then
        LoadOneStack(clicked.terms, clicked.rank)
    elseif clicked.kind == "accept" and trade then
        -- Read the window again: they may have pulled gold since the label was drawn.
        local now = NextForTrade()
        if now.kind == "accept" then
            trade.final = now.terms
            AcceptTrade()
        end
    end
    if clicked.kind == "remove" or clicked.kind == "conjure" or clicked.kind == "drink" or clicked.kind == "portal" then
        RemoveTravelers()
    end
    Refresh()
end)

toggle:SetScript("OnClick", function()
    ns.commands[db.on and "pause" or "start"]()
    Refresh()
    ToggleTip()
end)

local function SetFree(on, silent)
    db.free = on
    if ns.IsFree() then   -- people who are already waiting don't pay either
        for _, order in ipairs(orders) do
            if not Owed(order) then Quote(order) end
        end
    end
    if silent then return end
    Print(on and "Free Mode is on, nobody pays." or "Free Mode is off, new orders pay again.")
end

free:SetScript("OnClick", function()
    SetFree(not db.free)
    Refresh()
end)

---------------------------------------------------------------- the minimap button

local bubble = CreateFrame("Button", "VendingMachineMinimapButton", Minimap)
bubble:SetSize(31, 31)
bubble:SetFrameStrata("MEDIUM")
bubble:SetFrameLevel(8)
bubble:RegisterForClicks("LeftButtonUp", "RightButtonUp")
bubble:RegisterForDrag("LeftButton")
bubble:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
bubble:Hide()   -- until we have logged in

local ring = bubble:CreateTexture(nil, "OVERLAY")
ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
ring:SetSize(50, 50)
ring:SetPoint("TOPLEFT")
local icon = bubble:CreateTexture(nil, "ARTWORK")
icon:SetTexture("Interface\\Icons\\Spell_Holy_ArcaneIntellect")   -- Arcane Brilliance
icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
icon:SetSize(18, 18)
icon:SetPoint("CENTER")

-- Puts the button on the edge of the minimap, at the angle it was dragged to.
local function PlaceBubble()
    local angle = math.rad(VendingMachineDB.minimapAngle or 215)
    local x, y = math.cos(angle), math.sin(angle)
    if GetMinimapShape and GetMinimapShape() ~= "ROUND" then   -- set by addons that make it square
        local stretch = 1 / math.max(math.abs(x), math.abs(y))
        x, y = x * stretch, y * stretch
    end
    bubble:ClearAllPoints()
    bubble:SetPoint("CENTER", Minimap, "CENTER", x * (Minimap:GetWidth() / 2 + 5), y * (Minimap:GetHeight() / 2 + 5))
end

bubble:SetScript("OnDragStart", function(self)
    GameTooltip:Hide()
    self:SetScript("OnUpdate", function()
        local middleX, middleY = Minimap:GetCenter()
        local x, y = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        VendingMachineDB.minimapAngle = math.deg(math.atan2(y / scale - middleY, x / scale - middleX))
        PlaceBubble()
    end)
end)
bubble:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
bubble:SetScript("OnClick", function(_, button)
    if not db or button ~= "RightButton" and (IsShiftKeyDown() or db.provider == "off" and #orders == 0) then
        ns.ToggleShop()
    elseif button == "RightButton" then
        ns.ToggleOptions()
    else
        ns.commands[frame:IsShown() and "hide" or "show"]()
        Refresh()
    end
end)
bubble:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Vending Machine")
    local buyer = not db or db.provider == "off" and #orders == 0
    if not buyer then
        GameTooltip:AddLine((ns.IsOpen() and "Open" or ns.ClosedReason()) .. (", %d in queue"):format(#orders), 1, 0.82, 0)
        GameTooltip:AddLine("Left-click: show or hide the window", 1, 1, 1)
    end
    GameTooltip:AddLine((buyer and "Click" or "Shift-click") .. ": order water, food or a portal", 1, 1, 1)
    if db then GameTooltip:AddLine("Right-click: settings", 1, 1, 1) end
    GameTooltip:AddLine("Drag: move this button", 1, 1, 1)
    GameTooltip:Show()
end)
bubble:SetScript("OnLeave", function() GameTooltip:Hide() end)

---------------------------------------------------------------- events

local events = {}

function events.ADDON_LOADED(name)
    if name ~= ADDON then return end
    VendingMachineDB = VendingMachineDB or {}
    db = VendingMachineDB
    -- Whoever already used the addon stays open everywhere. New users start as buyers.
    if not db.provider then
        db.provider = next(db) and "always" or "off"
        if db.provider == "off" then db.hidden = true end
    end
    if db.charge == nil and db.marketing == false then db.charge = false end   -- one setting for both before 2.0.2
    for key, value in pairs(ns.DEFAULTS) do
        if db[key] == nil then db[key] = value end
    end
    db.blocked = db.blocked or {}
    db.on = not db.paused   -- on, unless the mage paused it. Older versions always saved "off" here.
    db.free = false
    db.adYell = nil   -- a setting from 0.14.0
    db.sellCombo, db.comboPrice, db.comboKeywords = nil, nil, nil   -- gone since 2.0.17
    if db.position then
        frame:ClearAllPoints()
        frame:SetPoint(db.position[1], UIParent, db.position[2], db.position[3], db.position[4])
    end
end

function events.PLAYER_LOGIN()
    local _, class = UnitClass("player")
    if class ~= "MAGE" then
        db = nil   -- buyers only need the shop window
        frame:Hide()
        PlaceBubble()
        bubble:Show()
        return
    end
    frame:SetShown(not db.hidden)
    PlaceBubble()
    bubble:Show()
    if db.key then SetOverrideBindingClick(frame, false, db.key, "VendingMachineButton") end
    C_Timer.NewTicker(0.5, function() Refresh() end)
    Print(db.provider == "off" and "click the minimap button to order from a mage. To sell things yourself, choose when you're a provider in /vm."
        or db.on and (ns.IsOpen() and "on, and taking orders." or ns.Flying() and "on. You can take orders after landing." or "on. You're open for orders once you're in a city.") .. " Type /vm for settings."
        or "still paused. Press the start button or type /vm start.")
end

function events.CHAT_MSG_WHISPER(message, sender, ...)
    OnWhisper(message, sender, (select(10, ...)))   -- the sender's GUID is argument 12
end

function events.CHAT_MSG_CHANNEL(message, sender, _, channel, ...)
    if IsSecret(message) or IsSecret(sender) or IsSecret(channel) or not IsTradeChannel(channel) then return true end
    local guid = select(8, ...)   -- argument 12
    return not OnTradeChat(message, sender, not IsSecret(guid) and guid or nil, IsLocalTrade(channel))
end

function events.TRADE_SHOW()
    trade = Person("npc")
    if not trade then return end
    trade.money = GetMoney()
    local order = FindUnpaid(trade)
    if order then order.cold = nil end
    lastTrade = nil
    loadingUntil = 0
end

function events.TRADE_CLOSED()
    if not trade then return end   -- this event can fire twice
    trade.closed = GetTime()
    lastTrade, trade = trade, nil
end

function events.TRADE_ACCEPT_UPDATE(playerAccepted)
    if not trade then return end
    local accepted = playerAccepted == 1
    -- Keep what we agreed to: the window may be emptied before it closes.
    if accepted and not trade.accepted then trade.final = ReadTrade() end
    trade.accepted = accepted
end

function events.TRADE_PLAYER_ITEM_CHANGED()
    loadingUntil = 0
    cursorIsOurs = false
end

function events.TRADE_MONEY_CHANGED() end
function events.BAG_UPDATE_DELAYED() merge.untilTime = 0 end
function events.PLAYER_REGEN_ENABLED() end
function events.GROUP_ROSTER_UPDATE() end

-- Is this the game's own line, such as ERR_DECLINE_GROUP_S = "%s declines your group invitation."?
local function IsLine(message, template, english)
    if message:lower():find(english, 1, true) then return true end
    if type(template) ~= "string" then return false end
    local found = false
    for part in template:gsub("%%%d?%$?s", "\1"):gmatch("[^\1]+") do
        if part:find("%a") then
            if not message:find(part, 1, true) then return false end
            found = true
        end
    end
    return found
end

-- "You have invited Fay", "Fay is already in a group": the game's answer to our invite.
function events.CHAT_MSG_SYSTEM(message)
    local now, hidden, changed = GetTime(), IsSecret(message), false
    if #orders == 0 and #approaches == 0 then return true end
    local busy = not hidden and IsLine(message, ERR_ALREADY_IN_GROUP_S, "already in a group")
    local declined = not hidden and IsLine(message, ERR_DECLINE_GROUP_S, "declines your group invitation")
    local function Names(who)
        return not hidden and message:find(who.name:match("^[^%s%-]+") or who.name, 1, true) ~= nil
    end

    for i = #orders, 1, -1 do
        local order = orders[i]
        local fresh = order.inviteSent and now - order.inviteSent <= 3
        if fresh and (hidden or Names(order)) then order.inviteSent, order.inviteAgain = nil, nil end
        if (busy or declined) and Names(order) then
            if IsCold(order) then
                RemoveOrder(order)
                changed = true
                Print(order.name .. (busy and " is already in a group" or " declined your invite") .. ", so I took them out of the queue.")
            elseif busy and fresh and not order.toldBusy then
                order.toldBusy = true
                Whisper(order.name, "You're still in another group, so I can't invite you. Leave it and whisper me \"inv\", or invite me to yours.")
            end
        end
    end
    for i = #approaches, 1, -1 do
        local a = approaches[i]
        if Names(a) then
            table.remove(approaches, i)
            a.inviteSent = nil
            FinishApproach(a, busy)
            changed = true
        end
    end
    return not changed
end

-- Our portal went up, so that order is done. Others in our group who are here and
-- going to the same city can use it too. No whisper: they can see it.
function events.UNIT_SPELLCAST_SUCCEEDED(unit, _, spell)
    if unit ~= "player" or IsSecret(spell) then return end
    local served = {}
    for _, order in ipairs(orders) do
        if order.service == "portal" and order.city.spell == spell and (order.paid or order.price == 0)
            and InMyGroup(order) and (#served == 0 or IsNear(order, 4)) then
            served[#served + 1] = order
        end
    end
    for _, order in ipairs(served) do
        RemoveOrder(order)
        session.portals = session.portals + 1
        if order.invited and order.guid then   -- friends who were already in the group can stay
            travelers[#travelers + 1] = { name = order.name, guid = order.guid, city = order.city, at = GetTime(), map = MapOf("player") }
        end
    end
end

-- Fires just before combat locks the button, so it can't cast something stale.
function events.PLAYER_REGEN_DISABLED()
    if not InCombatLockdown() then vend:SetAttribute("type", nil) end
end

function events.UI_INFO_MESSAGE(_, message)
    if IsSecret(message) or message ~= ERR_TRADE_COMPLETE then return end
    ns.CompleteTrade(trade or lastTrade)
end

local function OnBlocked(addon, func)
    if addon ~= ADDON then return end
    if cursorIsOurs then
        autoMove, cursorIsOurs = false, false
        ClearCursor()
        Print("the game blocked moving items automatically. Press Vend to do it, or drag them yourself.")
    else
        Print("the game blocked " .. tostring(func) .. ".")
    end
end
events.ADDON_ACTION_BLOCKED = OnBlocked
events.ADDON_ACTION_FORBIDDEN = OnBlocked

for event in pairs(events) do
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        frame:RegisterUnitEvent(event, "player")
    else
        frame:RegisterEvent(event)
    end
end
frame:SetScript("OnEvent", function(_, event, ...)
    if event ~= "ADDON_LOADED" and not db then return end
    -- A handler returns true when nothing changed, as for most channel chatter.
    if events[event](...) then return end
    if db and event ~= "ADDON_LOADED" and event ~= "PLAYER_REGEN_DISABLED" then Refresh() end
end)

local addFilter = ChatFrame_AddMessageEventFilter or ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter
if addFilter and SetItemRef then
    for _, event in ipairs(GROUP_EVENTS) do addFilter(event, LinkGroupChat) end
    addFilter("CHAT_MSG_CHANNEL", LinkPublicChat)
    addFilter("CHAT_MSG_YELL", LinkPublicChat)
    hooksecurefunc("SetItemRef", OnLinkClick)
end

---------------------------------------------------------------- /vm

local commands = {}

function commands.start() db.on, db.paused = true, nil Print("started.") end
function commands.pause() db.on, db.paused = false, true Print("paused.") end
commands.on, commands.off = commands.start, commands.pause

do
-- Each category has the same four kinds of command, named after its settings:
-- price, stock and keywords for water, foodprice and so on for the others.
local function AddPrice(command, setting, label)
    commands[command] = function(arg)
        local price = ParseMoney(arg)
        if price then db[setting] = price end
        Print(price and ("%s: now %s."):format(label, Money(price)) or ("use an amount like /vm %s 1g50s"):format(command))
    end
end

local function AddKeywords(command, setting, label)
    commands[command] = function(arg)
        if arg:find("[^%s,]") then db[setting] = arg end
        Print(("%s keywords: %s"):format(label, db[setting]))
    end
end

local function AddToggle(command, setting)
    commands[command] = function()
        db[setting] = not db[setting]
        Print((db[setting] and "selling %s." or "not selling %s."):format(command))
    end
end

for _, good in ipairs(ns.GOOD_LIST) do
    local settings = ns.GOODS[good]
    AddToggle(good, settings.sell)
    AddPrice(settings.price:lower(), settings.price, good .. " per stack")
    AddKeywords(settings.keywords:lower(), settings.keywords, good)
    commands[settings.stock:lower()] = function(arg)
        local n = tonumber(arg)
        if n and n >= 0 then db[settings.stock] = math.floor(n) end
        Print(("keeping %s of %s ready."):format(Stacks(db[settings.stock]), good))
    end
end
AddToggle("portals", "sellPortals")
AddPrice("portalprice", "portalPrice", "portals")
AddKeywords("portalkeywords", "portalKeywords", "portal")

function commands.ad() SendAd("CHANNEL") end
function commands.yellad() SendAd("YELL") end

function commands.provider(arg)
    arg = arg:lower()
    if arg == "city" or arg == "always" or arg == "off" then
        local was = db.provider
        db.provider = arg
        if not InCombatLockdown() then   -- a buyer doesn't need the mage's window
            if arg == "off" and #orders == 0 then db.hidden = true elseif was == "off" and arg ~= "off" then db.hidden = false end
            frame:SetShown(not db.hidden)
        end
    end
    Print(db.provider == "off" and "you're not a provider, so nobody can order from you."
        or db.provider == "city" and "you take orders while you're in a capital city."
        or "you take orders everywhere, from people in your zone.")
end

function commands.adtext(arg)
    -- A chat message is a single line, so pasted line breaks become spaces.
    arg = arg:gsub("|", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if arg ~= "" then db.adText = arg end
    Print("ad: " .. AdText())
end

function commands.answertrade()
    db.answerTrade = not db.answerTrade
    Print(db.answerTrade and "whispering people who ask in trade chat." or "ignoring trade chat.")
end

function commands.free()
    if not db.charge then Print("everything is free already. Untick \"Everything is free\" on the Sales tab to ask for gold.") return end
    SetFree(not db.free)
end

function commands.charge()
    db.charge = not db.charge
    SetFree(false, true)   -- its button comes and goes with this
    Print(db.charge and "new orders pay your prices." or "everything is free now, and nobody hears a price.")
end

function commands.marketing()
    db.marketing = not db.marketing
    Print(db.marketing and "Marketing is on, with the ad buttons." or "Marketing is off: no ads. You still take orders at your own prices.")
end

function commands.levelprices()
    db.levelPrices = not db.levelPrices
    Print(db.levelPrices and "new orders for lower level water and food cost less." or "everyone pays the same, whatever their level.")
end

function commands.whisperorders()
    db.whisperOrders = not db.whisperOrders
    Print(db.whisperOrders and "taking orders by whisper." or "no orders by whisper, only from the shop."
        .. (db.marketing and " Check your ad on the Marketing tab: it may still ask people to whisper you." or ""))
end

function commands.expire()
    db.expire = not db.expire
    for _, order in ipairs(orders) do   -- the five minutes start counting now
        if db.expire and order.notified then order.notified = GetTime() end
    end
    Print(db.expire and "spots are given away after 5 minutes." or "spots never expire, and I'll prepare every order ahead.")
end

function commands.grouplinks()
    db.groupLinks = not db.groupLinks
    Print(db.groupLinks and "party and raid requests are clickable." or "leaving party and raid chat alone.")
end

function commands.block(arg)
    local person = arg ~= "" and { name = arg } or UnitIsPlayer("target") and Person("target")
    if person then Block(person.name, person.guid) else Print("use /vm block Name, or target someone first.") end
end

function commands.unblock(arg)
    for i = #db.blocked, 1, -1 do
        if db.blocked[i].name:lower() == arg:lower() then
            Print(table.remove(db.blocked, i).name .. " is no longer blocked.")
            return
        end
    end
    commands.blocked()
end

function ns.BlockedNames()
    local names = {}
    for i, entry in ipairs(db.blocked) do names[i] = entry.name end
    return table.concat(names, ", ")
end

function commands.blocked()
    Print("blocked: " .. (#db.blocked > 0 and ns.BlockedNames() or "nobody"))
end

-- The whole list at once, for the settings window. Not a command: without names
-- it clears the list.
function ns.SetBlocked(arg)
    local old = db.blocked
    db.blocked = {}
    for name in arg:gmatch("[^,\n]+") do
        name = name:gsub("|", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if name ~= "" and not IsBlocked(name) then
            local entry = { name = name }
            for _, other in ipairs(old) do
                if other.name:lower() == name:lower() then entry = other end
            end
            db.blocked[#db.blocked + 1] = entry
        end
    end
    DropBlocked()
end

function commands.guildfree()
    db.guildFree = not db.guildFree
    Print(db.guildFree and "free for guild members." or "guild members pay like everyone else.")
end

function commands.freedrinks()
    db.freeDrinks = not db.freeDrinks
    Print(db.freeDrinks and "portal buyers who use mana get a free stack of water." or "no free water with portals.")
end

function commands.manners(arg)
    if arg == "on" then db.manners = true
    elseif arg == "off" then db.manners = false
    else db.manners = not db.manners end
    Print(db.manners and "orders must say please." or "manners are optional.")
end

function commands.mannerstext(arg)
    arg = arg:gsub("|", "")   -- chat treats | as a formatting code
    if #arg > MAX_TEXT then Print(("that text is too long, use at most %d characters."):format(MAX_TEXT)) return end
    if arg:find("%S") then db.mannersText = arg end
    Print("reply to rude orders: " .. db.mannersText)
end

function commands.key(arg)
    if InCombatLockdown() then Print("not in combat.") return end
    ClearOverrideBindings(frame)
    db.key = arg ~= "" and arg:upper() or nil
    if db.key then SetOverrideBindingClick(frame, false, db.key, "VendingMachineButton") end
    Print(db.key and ("Vend is bound to " .. db.key .. ".") or "Vend key cleared.")
end

local function SetHidden(hidden)
    if InCombatLockdown() then Print("the game doesn't allow showing or hiding the window in combat.") return end
    db.hidden, ns.popped = hidden, nil
    frame:SetShown(not hidden)
    if hidden then
        Print("window hidden. " .. (ns.IsOpen() and "It comes back when an order comes in, or when you click the minimap button. /vm pause stops new orders." or "Click the minimap button to bring it back."))
    end
end

function commands.show() SetHidden(false) end
function commands.hide() SetHidden(true) end

function commands.list()
    for i, order in ipairs(orders) do
        Print(("%d. %s, %s%s"):format(i, order.name, Describe(order), order.paid and " (paid)" or ""))
    end
    Print(("%d in queue. This session: %s and %d portals sold."):format(#orders, Stacks(session.stacks), session.portals))
end

end

-- Used by the settings window in Options.lua.
ns.commands, ns.Money, ns.Refresh, ns.AdText = commands, Money, Refresh, AdText
ns.IsSecret, ns.Print, ns.MyCity, ns.Stacks, ns.Value, ns.ChatLocked = IsSecret, Print, MyCity, Stacks, Value, ChatLocked
function ns.GetDB() return db end

SLASH_VENDINGMACHINE1 = "/vm"
SLASH_VENDINGMACHINE2 = "/vendingmachine"
SlashCmdList.VENDINGMACHINE = function(input)
    local command, arg = input:match("^%s*(%S*)%s*(.-)%s*$")
    if not db then   -- not a mage, so there is only the shop
        ns.ToggleShop()
        return
    end
    local run = commands[command:lower()]
    if command == "" then
        ns.ToggleOptions()
    elseif run then
        run(arg)
        Refresh()
    else
        Print("/vm opens settings. Shortcuts: /vm shop, provider off/city/always, start, pause, water, food, portals (each on/off), price 50s, foodprice, portalprice, stock 2, foodstock, keywords water,h2o, foodkeywords, portalkeywords, levelprices, whisperorders, charge, marketing, ad, yellad, adtext, answertrade, grouplinks, free, guildfree, freedrinks, expire, block Name, unblock Name, blocked, manners on, mannerstext Say please!, key F8, list, show, hide")
    end
end
