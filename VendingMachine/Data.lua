local _, ns = ...

-- Things we conjure and sell by the stack, lowest rank first. `level` is what a
-- buyer needs to use it; the game's own item data overrides it once loaded.
-- The other fields name the settings that belong to each one.
ns.GOODS = {
    water = {
        sell = "sellWater", price = "price", stock = "stock", keywords = "keywords",
        ranks = {
            { spell = 5504,  item = 5350, level = 1,  name = "Conjured Water" },
            { spell = 5505,  item = 2288, level = 5,  name = "Conjured Fresh Water" },
            { spell = 5506,  item = 2136, level = 15, name = "Conjured Purified Water" },
            { spell = 6127,  item = 3772, level = 25, name = "Conjured Spring Water" },
            { spell = 10138, item = 8077, level = 35, name = "Conjured Mineral Water" },
            { spell = 10139, item = 8078, level = 45, name = "Conjured Sparkling Water" },
            { spell = 10140, item = 8079, level = 55, name = "Conjured Crystal Water" },
        },
    },
    food = {
        sell = "sellFood", price = "foodPrice", stock = "foodStock", keywords = "foodKeywords",
        ranks = {
            { spell = 587,   item = 5349,  level = 1,  name = "Conjured Muffin" },
            { spell = 597,   item = 1113,  level = 5,  name = "Conjured Bread" },
            { spell = 990,   item = 1114,  level = 15, name = "Conjured Rye" },
            { spell = 6129,  item = 1487,  level = 25, name = "Conjured Pumpernickel" },
            { spell = 10144, item = 8075,  level = 35, name = "Conjured Sourdough" },
            { spell = 10145, item = 8076,  level = 45, name = "Conjured Sweet Roll" },
            { spell = 28612, item = 22895, level = 55, name = "Conjured Cinnamon Roll" },
        },
    },
}
-- What water and food for lower levels cost, in percent of the mage's price.
-- The Sales tab and the Help tab mention these too.
ns.LEVEL_PRICES = { { below = 25, percent = 10 }, { below = 45, percent = 50 }, { below = 999, percent = 100 } }
ns.GOOD_LIST = { "water", "food" }   -- the order we make, load and mention them in

-- Portal spells. `aliases` are the whole words buyers use for each city.
ns.CITIES = {
    { faction = "Alliance", name = "Stormwind",     spell = 10059, aliases = { "stormwind", "sw" } },
    { faction = "Alliance", name = "Ironforge",     spell = 11416, aliases = { "ironforge" } },   -- "if" is handled in Chat.lua
    { faction = "Alliance", name = "Darnassus",     spell = 11419, aliases = { "darnassus", "darna", "darn" } },
    { faction = "Horde", name = "Orgrimmar",     spell = 11417, aliases = { "orgrimmar", "orgri", "org", "og" } },
    { faction = "Horde", name = "Undercity",     spell = 11418, aliases = { "undercity", "uc" } },
    { faction = "Horde", name = "Thunder Bluff", spell = 11420, aliases = { "thunder bluff", "thunderbluff", "tb" } },
}
ns.CITY_BY_NAME = {}
for _, city in ipairs(ns.CITIES) do ns.CITY_BY_NAME[city.name] = city end

ns.RUNE_OF_PORTALS = 17032
ns.MAX_STACKS = 6   -- tradeable slots in the trade window
ns.MAX_ORDER = 24   -- most stacks in one order, handed over in several trades

ns.DEFAULTS = {
    on = false,
    sellWater = true,
    sellFood = true,
    guildFree = false,
    freeDrinks = false,   -- a stack of water for portal buyers who use mana
    sellPortals = true,
    price = 5000,   -- copper per stack
    foodPrice = 5000,
    portalPrice = 10000,
    stock = 2,      -- full stacks to keep ready while nobody is waiting
    foodStock = 0,
    keywords = "water,h2o",
    foodKeywords = "food,bread",
    portalKeywords = "port,tele",
    charge = true,      -- sell for gold; otherwise everything is free and nobody hears a price
    marketing = true,   -- the ad buttons and answering trade chat
    levelPrices = true,     -- cheaper water and food for lower levels, see LEVEL_PRICES
    whisperOrders = true,   -- otherwise only from the shop
    answerTrade = false,   -- whisper people who ask for our goods in trade chat
    adText = "[Vending Machine] Water {water}, food {food} per stack of 20. Portals {portal}: {cities}. Whisper me \"water\", \"food\" or \"port\" to order!",
    expire = true,       -- give a spot away when the buyer doesn't show up
    groupLinks = true,   -- make requests in party and raid chat clickable
    manners = false,   -- only take orders that say please
    mannersText = "Say please!",
}
