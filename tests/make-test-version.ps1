# Makes a copy of the addon with the /vm test commands, in test-version\VendingMachine.
# The addon itself never contains them, so nothing has to be removed before a release.
#   /vm test        the shop with pretend mages (also fills the price check)
#   /vm test guild  the same, with one from your guild
#   /vm test me     your own shop orders land in your own queue
#   /vm test off    back to normal
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$out = Join-Path $root 'test-version\VendingMachine'
New-Item -ItemType Directory -Force $out | Out-Null
Copy-Item (Join-Path $root 'VendingMachine\*') $out -Force

function Update-Text($file, $pairs) {
    $file = Join-Path $out $file
    $text = [IO.File]::ReadAllText($file)
    foreach ($p in $pairs) {
        $old = $p[0].Replace("`r`n", "`n"); $new = $p[1].Replace("`r`n", "`n")
        $n = ($text.Length - $text.Replace($old, '').Length) / $old.Length
        if ($n -ne 1) { throw "$n matches in ${file}: $old" }
        $text = $text.Replace($old, $new)
    }
    [IO.File]::WriteAllText($file, $text, (New-Object Text.UTF8Encoding $false))
}

$toc = [IO.File]::ReadAllText((Join-Path $out 'VendingMachine.toc'))
[IO.File]::WriteAllText((Join-Path $out 'VendingMachine.toc'), ($toc -replace '(## Version: [\d.]+)', '$1-test'), (New-Object Text.UTF8Encoding $false))

Update-Text 'Shop.lua' @(
@('local Update, ShowToast, UpdateToast, UpdateTracker
', 'local test                -- nil, "mages" or "me"
local testGuild           -- one of the pretend mages is in our guild
local later = {}          -- things to do soon: { at, run }
local Update, Handle, ShowToast, UpdateToast, UpdateTracker

local function After(seconds, run) later[#later + 1] = { at = GetTime() + seconds, run = run } end
'),
@('local function To(name, text) Send("WHISPER", name, text) end
', '-- `here` keeps it on this computer, for tests.
local function To(name, text, here)
    if here then After(0, function() Handle(text, name, true) end) else Send("WHISPER", name, text) end
end
'),
@('            ranks = offer.ranks, gift = GiftFrom(offer)', '            fake = offer.fake, ranks = offer.ranks, gift = GiftFrom(offer)'),
@('    return IsInGroup() and not UnitInParty(mage)', '    return not test and IsInGroup() and not UnitInParty(mage)'),
@('local function PlaceOrder(pick)
', '-- Pretend mages, for trying the window without anyone else.
local function PretendOffers()
    offers = {}
    local all, first = {}, {}
    for i, city in ipairs(Cities()) do
        all[city.name] = true
        if i == 1 then first[city.name] = true end
    end
    offers["Tobin Ash"] = { water = 4000, food = 4000, cities = {}, queue = 0 }
    offers["Mira Frost"] = { water = 5000, food = 5000, portal = 10000, cities = all, queue = 4 }
    offers["Sela Quill"] = { water = 5500, food = 5500, portal = 10500, cities = first, queue = 0 }
    offers["Aldric Vane"] = { water = 0, cities = {}, queue = 3 }   -- gives water away
    if testGuild then
        offers["Nessa Wren"] = { water = 0, food = 0, portal = 0, cities = all, queue = 2, guild = true }
    end
    market = { ["Odo Bramble"] = { food = 0, portal = 0, at = math.huge }, ["Ivy Marsh"] = { water = 7500, food = 6000, portal = 15000, at = math.huge } }
    for name, offer in pairs(offers) do
        offer.ranks, offer.fake, offer.at = {}, true, math.huge   -- never too old
        if not offer.guild then market[name] = offer end
    end
    for i, rank in ipairs(ns.GOODS.water.ranks) do if rank == ItemFor("water") then offers["Mira Frost"].gift = i end end
end

local function PretendMage(order)
    local function Step(seconds, text) After(seconds, function() Handle(text, order.mage, true) end) end
    Step(1, "A~" .. order.id .. "~" .. order.total .. "~" .. order.queue + 1)
    Step(6, "S~" .. order.id .. "~You''re up next, I''m working on your order now.")
    Step(20, "S~" .. order.id .. "~It''s ready! Come trade me " .. (order.total > 0 and Money(order.total) or "for free") .. ".")
    Step(40, "T~" .. order.id .. "~0")
    Step(45, "S~" .. order.id .. "~Thanks, enjoy!")
    Step(45, "D~" .. order.id)
end

local function PlaceOrder(pick)
'),
@('prices = pick.prices, at = GetTime(), id =', 'prices = pick.prices, at = GetTime(), fake = pick.fake, id ='),
@('    To(pick.name, table.concat({ "B", active.id, map, zone, level, guid, cart.water, cart.food, city, pick.total }, "~"))', '    if pick.fake then PretendMage(active) return end
    To(pick.name, table.concat({ "B", active.id, map, zone, level, guid, cart.water, cart.food, city, pick.total }, "~"), test == "me")'),
@('        To(active.mage, "C~" .. active.id)
        if active.accepted', '        if active.fake then Finish() message = "Order cancelled." return end
        To(active.mage, "C~" .. active.id, test == "me")
        if active.accepted'),
@('function on.Q(p, sender)
    if p[2] == shopAsk.token or p[2] == priceAsk.token then return end', 'function on.Q(p, sender, here)
    if not here and (p[2] == shopAsk.token or p[2] == priceAsk.token) then return end'),
@('    if answered[sender] and', '    if not here and answered[sender] and'),
@('    local offer = ns.ShopOffer(sender, GoodGuid(p[6]), Whole(p[5]))
    if not offer then return end', '    local offer = ns.ShopOffer(sender, GoodGuid(p[6]), Whole(p[5]), here)
    if not offer then
        if here then offers[sender] = nil end   -- our own test: we just closed
        return
    end'),
@('        offer.guild and "1" or "-" }, "~"))', '        offer.guild and "1" or "-" }, "~"), here)'),
@('    if not list then return end', '    if not list or test == "mages" then return end'),
@('function on.B(p, sender)', 'function on.B(p, sender, here)'),
@('    if ordered[sender] and', '    if not here and ordered[sender] and'),
@('total = total, id = p[2] })', 'total = total, id = p[2], test = here })'),
@('or ("N~%s~%s"):format(p[2], info))', 'or ("N~%s~%s"):format(p[2], info), here)'),
@('function on.S(p, sender, text)', 'function on.S(p, sender, here, text)'),
@('    elseif p[2] ~= lastId then', '    elseif p[2] ~= lastId and not here then'),
@('local function Handle(text, sender)', 'function Handle(text, sender, here)'),
@('(parts, sender, text)', '(parts, sender, here, text)'),
@('    To(name, "S~" .. buyer.id .. "~" .. text)', '    To(name, "S~" .. buyer.id .. "~" .. text, buyer.test)'),
@('format(buyer.id, buyer.due)) end', 'format(buyer.id, buyer.due), buyer.test) end'),
@('To(name, "K~" .. buyer.id)', 'To(name, "K~" .. buyer.id, buyer.test)'),
@('To(name, "D~" .. buyer.id)', 'To(name, "D~" .. buyer.id, buyer.test)'),
@('~%d~%d~%d"):format(buyer.id, left.water, left.food, city))', '~%d~%d~%d"):format(buyer.id, left.water, left.food, city), buyer.test)'),
@('local function Alone()
', 'local function Alone()
    if test then return false end   -- a test must not end up in public chat
'),
@('local function SendQuestions()
', 'local function SendQuestions()
    if test == "me" and shopAsk.waiting then
        shopAsk.waiting, shopAsk.at = false, GetTime() - ASK_EVERY + 1   -- every second
        Handle(Question(shopAsk), ns.MyName() or "You", true)
    elseif test == "mages" then
        shopAsk.waiting, priceAsk.waiting = false, false
    end
'),
@('    Join()
    StepAside()
    KeepAsking(shopAsk', '    for i = 1, #later do   -- in order, and what gets added meanwhile waits for the next round
        local item = later[i]
        if item.at <= now then
            item.done = true
            item.run()
        end
    end
    for i = #later, 1, -1 do if later[i].done then table.remove(later, i) end end
    Join()
    StepAside()
    KeepAsking(shopAsk'),
@('        To(active.mage, "C~" .. active.id)   -- in case it did arrive', '        To(active.mage, "C~" .. active.id, test == "me")   -- in case it did arrive'),
@('        offers, market = {}, {}
', '        offers, market = {}, {}
        if test == "mages" then PretendOffers() end
'),
@('function ns.commands.shop() ns.ToggleShop() end
', 'function ns.commands.shop() ns.ToggleShop() end

function ns.commands.test(arg)
    arg = arg:lower()
    if active then Print("finish or cancel your order first.") return end
    if arg == "me" then
        if not ns.GetDB() then Print("that needs a mage. Use /vm test for pretend mages.") return end
        test = "me"
        Print("test: your shop orders go to your own queue. You''re the only mage, and only while you''re open. /vm test off stops it.")
        if not ns.IsOpen() then Print("right now you''re not open (" .. ns.ClosedReason():lower() .. "), so the shop shows no mages.") end
    elseif arg == "off" then
        test = nil
        Print("test mode is off.")
    else
        test, testGuild = "mages", arg == "guild"
        Print("test: these are pretend mages" .. (testGuild and ", and one is in your guild" or "") .. ". /vm test off stops it.")
    end
    offers, market, skipped, message = {}, {}, {}, nil
    shopAsk.at, shopAsk.waiting, priceAsk.at = -60, false, -60
    if test == "mages" then PretendOffers() end
    if shop:IsShown() then shop:Hide() end
    if test then ns.ToggleShop() end
end
')
)

Update-Text 'Core.lua' @(
@('local function SamePerson(a, b)
', '-- Our own name the way others whisper it: "Mira Frost". Nil if the game hides it.
function ns.MyName()
    local name, surname = UnitName("player")
    if IsSecret(name) or IsSecret(surname) or not name then return nil end
    if not surname or surname == "" then return name end
    local names = Constants and Constants.CharacterNameSeparatorConsts
    return name .. (names and names.CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname
end

local function SamePerson(a, b)
'),
@('local function InMyGroup(order)
', 'local function InMyGroup(order)
    if order.test then return true end   -- our own test order
'),
@('local function IsNear(order, range)
', 'local function IsNear(order, range)
    if order.test then return false end
'),
@('function ns.ShopOffer(name, guid, level)', 'function ns.ShopOffer(name, guid, level, test)'),
@('    if InviteProblem() and not InMyGroup({', '    if not test and InviteProblem() and not InMyGroup({'),
@('ns.ShopOffer(o.name, o.guid, o.level)', 'ns.ShopOffer(o.name, o.guid, o.level, o.test)'),
@('order.level, order.shop, order.items, order.city = level, true, o.items, o.city', 'order.level, order.shop, order.test, order.items, order.city = level, true, o.test, o.items, o.city'),
@('    Reply(o.name, text)
    ns.shopBuyers[o.name] = { id = o.id, live = true, due = total }', '    if o.test then Print("this would be whispered: \"" .. text .. "\"") else Reply(o.name, text) end
    ns.shopBuyers[o.name] = { id = o.id, live = true, test = o.test, due = total }'),
@('    local prepare = order and not db.expire and NextForAll()
', '    if order and order.test then   -- nobody to trade with, but conjuring is real
        local good, rank, have, need
        if order.service == "goods" then good, rank, have, need = Missing(order) end
        if good then return rank and Produce(good, rank, have, need, order.name) or Idle("You can''t conjure " .. good .. " yet") end
        return { kind = "test", order = order, label = order.service == "goods" and "Test: pretend to trade" or "Test: pretend to open portal" }
    end
    local prepare = order and not db.expire and NextForAll()
'),
@('    elseif clicked.kind == "merge" then', '    elseif clicked.kind == "test" then
        if not ns.GoOnWithPortal(clicked.order) and RemoveOrder(clicked.order) then Whisper(clicked.order.name, "Thanks, enjoy!") end
    elseif clicked.kind == "merge" then'),
@('        ns.ToggleShop()
        return
    end
    local run = commands', '        if command:lower() == "test" then commands.test(arg) else ns.ToggleShop() end
        return
    end
    local run = commands')
)
Write-Output "Made $out"
