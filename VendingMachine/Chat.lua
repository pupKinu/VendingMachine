local _, ns = ...

-- Works out what a whisper says. No game calls in here, only text.

local NUMBERS = { one = 1, two = 2, three = 3, four = 4, five = 5, six = 6,
    seven = 7, eight = 8, nine = 9, ten = 10 }

-- What each keyword category asks for. Portals have no amount.
local NAMED = { water = { "water" }, food = { "food" } }

-- A pattern for `word` at the start of a word: "water" matches "waters",
-- "port" doesn't match "important".
local function Starting(word)
    local pattern = word:gsub("%p", "%%%0")
    if word:find("^%w") then pattern = "%f[%w]" .. pattern end
    return pattern
end

local function AnyStarts(text, words)
    for _, word in ipairs(words) do
        if text:find(Starting(word)) then return true end
    end
    return false
end

local function AnyWord(text, words)
    for _, word in ipairs(words) do
        if text:find("%f[%w]" .. word .. "%f[%W]") then return true end
    end
    return false
end

local function FindCity(message, text)
    for _, city in ipairs(ns.CITIES) do
        if AnyWord(text, city.aliases) then return city end
    end
    -- "if" is also an ordinary word, so only take it where it must be Ironforge.
    local shouting = message == message:upper()
    if text:find("^%s*if%W*$") or text:find("%f[%w]to if%f[%W]") or text:find("%f[%w]porta?l? if%W*$")
        or (not shouting and message:find("%f[%a]IF%f[%A]")) then
        return ns.CITY_BY_NAME.Ironforge
    end
end

-- Finds where someone says they are ("from SW to IF", "in org", "sw > if") and
-- blanks it, so it isn't mistaken for where they want to go.
local function TakeOrigin(message)
    local lower = message:lower()
    local function Without(from, to)
        return message:sub(1, from - 1) .. (" "):rep(to - from + 1) .. message:sub(to + 1)
    end
    for _, city in ipairs(ns.CITIES) do
        local names = { unpack(city.aliases) }
        if city.name == "Ironforge" then names[#names + 1] = "if" end
        for _, name in ipairs(names) do
            for _, before in ipairs({ "%f[%w]in%s+", "%f[%w]at%s+", "%f[%w]from%s+", "@%s*" }) do
                local from, to = lower:find(before .. name .. "%f[%W]")
                if from then return city, Without(from, to) end
            end
            for _, after in ipairs({ "%s+to%f[%W]", "%s*%-*>" }) do
                local from, to = lower:find("%f[%w]" .. name .. after)
                if from then
                    local rest = message:sub(1, from - 1) .. " to" .. message:sub(to + 1)   -- "to if" reads as Ironforge
                    local goal = FindCity(rest, rest:lower())
                    if goal and goal ~= city then return city, rest end
                end
            end
        end
    end
    return nil, message
end

-- The keyword settings as one list, longest word first.
local function KeywordList(keywords)
    local list = {}
    for category, setting in pairs(keywords) do
        for word in setting:gmatch("[^,]+") do
            word = word:lower():gsub("^%s+", ""):gsub("%s+$", "")
            if word ~= "" and #list < 120 then list[#list + 1] = { word = word, category = category } end
        end
    end
    table.sort(list, function(a, b)
        if #a.word ~= #b.word then return #a.word > #b.word end
        return a.word .. a.category < b.word .. b.category
    end)
    return list
end

-- Replaces every keyword with a marker such as " @water ". Longer keywords go
-- first, so "port" can't take a piece out of "portal". Until the end a marker is
-- "@" and one byte no keyword contains, so markers can't be matched themselves.
local function MarkKeywords(text, keywords)
    local list = KeywordList(keywords)
    for i, entry in ipairs(list) do
        text = text:gsub(Starting(entry.word), " @" .. string.char(127 + i) .. " ")
    end
    return (text:gsub("@(.)", function(mark)
        local entry = list[mark:byte() - 127]
        return entry and "@" .. entry.category
    end))
end

-- Gives each item its amount: "2 water 3 food", "water x2 food x3", "2 of each".
local function ReadAmounts(text, p)
    local sequence, numbers = {}, 0
    local previous
    for word in text:gmatch("%S+") do
        local named = NAMED[word:match("^@(%a+)$")]
        local bare = word:gsub("%p", "")
        local number = tonumber(word:match("%d+") or "") or NUMBERS[bare]
            or (previous == "a" and bare:find("^stack") and 1)
        if named then
            for _, good in ipairs(named) do p.items[good] = false end
            sequence[#sequence + 1] = named
        elseif number then
            numbers = numbers + 1
            p.stacks = p.stacks or number
            sequence[#sequence + 1] = number
        end
        previous = bare
    end

    local leading = type(sequence[1]) == "number"
    for i, named in ipairs(sequence) do
        if type(named) == "table" then
            local amount = p.stacks   -- a single number counts for everything they named
            if numbers > 1 then       -- otherwise take the nearest one on the side they write them
                amount = nil
                local step = leading and -1 or 1
                local j = i + step
                while sequence[j] and not amount do
                    if type(sequence[j]) == "number" then amount = sequence[j] end
                    j = j + step
                end
            end
            for _, good in ipairs(named) do p.items[good] = p.items[good] or amount or false end
        end
    end
end

-- Returns the facts found in a whisper. `keywords` holds the comma separated
-- settings for water, food and portal. Amounts are always stacks;
-- Core.lua checks the range.
function ns.ParseWhisper(message, keywords)
    local origin, rest = TakeOrigin(" " .. message .. " ")
    local text = " " .. message:lower():gsub("[@%c]", " ") .. " "
    local _, words = text:gsub("%S+", "")
    local p = {
        words = words,
        items = {},   -- [good] = stacks, or false when they didn't say how many
        cancel = text:find("^%s*cancel") ~= nil,
        price = AnyStarts(text, { "price", "cost", "how much" }),
        polite = AnyStarts(text, { "please", "pls", "plz" }),
        yes = AnyWord(text, { "yes", "yeah", "yep", "yup", "ye", "y", "ok", "okay", "sure", "k" }),
        no = AnyWord(text, { "no", "nope", "nah", "nvm", "nevermind", "never mind" }),
        invite = AnyWord(text, { "inv", "invite" }) or AnyStarts(text, { "layer" }),
        thanks = AnyStarts(text, { "thank", "thx" }) or AnyWord(text, { "ty", "tyvm" }),
        status = AnyStarts(text, { "how long", "queue", "status", "where", "ready", "position", "my turn" }),
        from = origin,                         -- where they say they are
        city = FindCity(rest, rest:lower()),   -- where they want to go
        level = tonumber(text:match("le?ve?l%s*(%d+)") or ""),
        saysStacks = text:find("%f[%w]stac?k") ~= nil and not text:find("stacks?%s+of%s+%d"),   -- "2 stacks", not "stacks of 20"
    }
    text = text:gsub("le?ve?l%s*%d+", " ")
    text = MarkKeywords(text, keywords)               -- before reading numbers: "h2o" isn't a 2
    text = text:gsub("%d+[gsc]%f[%W]", " ")           -- "50s" is money, not an amount
    p.portal = text:find("@portal", 1, true) ~= nil
    ReadAmounts(text, p)
    p.goods = next(p.items) ~= nil
    return p
end

local BUYING = { "wtb", "buying", "lf", "looking for", "need", "any mage", "any mages", "anyone", "can someone", "can any" }
local SELLING = { "wts", "selling", "sell", "sells", "offering", "lfw" }
local GROUPING = { "lfm", "lfg", "tank", "healer", "heals", "heal", "dps" }

-- Item links hold words like "Water Breathing" that aren't a request for water.
function ns.StripLinks(message)
    return (message:gsub("|H.-|h.-|h", " "):gsub("|c[^|]*", " "):gsub("|r", " "))
end

-- Is this public message from someone who wants to buy, not a seller or a group?
function ns.WantsToBuy(message)
    -- "anyone selling water?" and "any mage selling ports?" are buyers too.
    local text = message:lower():gsub("any%a*%s+selling", "wtb"):gsub("any%s+mages?%s+selling", "wtb")
    return AnyWord(text, BUYING) and not AnyWord(text, SELLING) and not AnyWord(text, GROUPING)
        and not text:find("%f[%w]lf%d")
end

-- A keyword as a whole word: "portal" doesn't light up inside "portals".
local function Exactly(word)
    return Starting(word) .. (word:find("%w$") and "%f[%W]" or "")
end

-- Puts every keyword in a chat message through `wrap(category, text)`, leaving
-- existing links, colours and icons alone.
function ns.LinkKeywords(message, keywords, wrap)
    local function Blank(text) return ("\1"):rep(#text) end
    local masked = message:gsub("|H.-|h.-|h", Blank):gsub("|T.-|t", Blank):gsub("|c%x%x%x%x%x%x%x%x", Blank)
        :gsub("|.", Blank):gsub("{.-}", Blank):lower()
    local spans = {}
    for _, entry in ipairs(KeywordList(keywords)) do
        local from, to = masked:find(Exactly(entry.word))
        while from do
            spans[#spans + 1] = { from = from, to = to, category = entry.category }
            masked = masked:sub(1, from - 1) .. Blank(masked:sub(from, to)) .. masked:sub(to + 1)
            from, to = masked:find(Exactly(entry.word), to + 1)
        end
    end
    table.sort(spans, function(a, b) return a.from > b.from end)   -- back to front keeps positions valid
    for _, span in ipairs(spans) do
        message = message:sub(1, span.from - 1) .. wrap(span.category, message:sub(span.from, span.to))
            .. message:sub(span.to + 1)
    end
    return message
end