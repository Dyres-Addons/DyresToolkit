local _, ns = ...
local DyresToolkit = ns.toolkit

-- Group announcements, for every Dyre's AddOn (Toolkit 2.5.0, engine stage A;
-- lead-approved plan, 2026-11-01). Moved from Warlock Tools Forever 1.4.1
-- (Announce.lua's GroupChannel, SendGroupAnnouncement, FormatAnnouncement;
-- Control.lua's RAID_MARKERS and cast announce throttle) and Mage Tools
-- Forever 1.2.3 (Core.lua's FormatAnnouncement with a values table,
-- Polymorph.lua's announce), which keep their own copies until each switches
-- over. The owning AddOn keeps its switches and texts in its own saved
-- variables and passes them in.

-- Raid markers by index, as /tm numbers them, and their chat codes. The
-- codes are {rt1} to {rt8} (2.11.1): every client's chat turns them into the
-- icon, while a word such as {moon} works only where the reader's client
-- knows the English word (a localization audit, 2026-11-20).
DyresToolkit.RAID_MARKERS = {
    {index = 0, label = "None"},
    {index = 1, label = "Star", code = "{rt1}"},
    {index = 2, label = "Circle", code = "{rt2}"},
    {index = 3, label = "Diamond", code = "{rt3}"},
    {index = 4, label = "Triangle", code = "{rt4}"},
    {index = 5, label = "Moon", code = "{rt5}"},
    {index = 6, label = "Square", code = "{rt6}"},
    {index = 7, label = "Cross", code = "{rt7}"},
    {index = 8, label = "Skull", code = "{rt8}"},
}

function DyresToolkit.ValidMarker(index)
    for _, marker in ipairs(DyresToolkit.RAID_MARKERS) do
        if marker.index == index then
            return true
        end
    end
    return false
end

-- A marker's chat code, such as "{rt5}" (the moon), else "" (none, or not a marker).
function DyresToolkit.MarkerCode(index)
    for _, marker in ipairs(DyresToolkit.RAID_MARKERS) do
        if marker.index == index then
            return marker.code or ""
        end
    end
    return ""
end

-- Raid or party, else nothing when you are alone; "SAY" when say is true.
function DyresToolkit.GroupChannel(say)
    if say then
        return "SAY"
    end
    if IsInRaid() then
        return "RAID"
    end
    if IsInGroup() then
        return "PARTY"
    end
end

-- True while the game blocks chat from AddOns (Forever: in some fights,
-- C_ChatInfo.InChatMessagingLockdown; a send then is ADDON_ACTION_BLOCKED,
-- Dyre's tanking error, 2026-12-11). Classic Era has no such function.
function DyresToolkit.ChatLocked()
    return type(C_ChatInfo) == "table" and type(C_ChatInfo.InChatMessagingLockdown) == "function"
        and C_ChatInfo.InChatMessagingLockdown() == true
end

local function Send(message, chatType, target)
    local send = type(C_ChatInfo) == "table" and C_ChatInfo.SendChatMessage or SendChatMessage
    send(message, chatType, nil, target)
end

-- Say outdoors. The game takes it from an AddOn only during a key press or a
-- click; from a cast event it is ADDON_ACTION_BLOCKED (Dyre's Druid, Entangling
-- Roots, 2026-12-27). So the line waits for your next key press or click on
-- the game world, as Warlock Tools Forever's emotes do (seen working in client),
-- and is dropped when none comes soon: it would be old news. The keyboard frame
-- passes every key on to the game, and is enabled only after the client
-- confirms that.
local SAY_INPUT_WAIT = 5
local waiting = {}
local keysHooked, clicksHooked = false, false

local function OnInput()
    if #waiting == 0 then
        return
    end
    local lines = waiting
    waiting = {}
    local now = GetTime()
    for _, line in ipairs(lines) do
        if now - line.time <= SAY_INPUT_WAIT and not DyresToolkit.ChatLocked() then
            Send(line.message, "SAY")
        end
    end
end

-- Hooks the input once. Keys only out of combat, because the game refuses
-- SetPropagateKeyboardInput in combat; a later call tries again.
local function HookInput()
    if not clicksHooked and type(WorldFrame) == "table" and type(WorldFrame.HookScript) == "function" then
        clicksHooked = true
        WorldFrame:HookScript("OnMouseDown", OnInput)
    end
    if keysHooked or InCombatLockdown() then
        return
    end
    keysHooked = true
    local keys = CreateFrame("Frame", nil, UIParent)
    if type(keys.SetPropagateKeyboardInput) == "function" and type(keys.GetPropagateKeyboardInput) == "function" then
        keys:SetPropagateKeyboardInput(true)
        if keys:GetPropagateKeyboardInput() then
            keys:SetScript("OnKeyDown", OnInput)
            keys:EnableKeyboard(true)
        end
    end
end

local function SayNeedsInput()
    return type(IsInInstance) ~= "function" or not IsInInstance()
end

-- Sends a chat line and gives true, or gives false and sends nothing while
-- the game blocks chat from AddOns (the line is dropped, not kept for later).
-- Say outdoors also gives true, and goes out at your next key press or click.
function DyresToolkit.SendChat(message, chatType, target)
    if DyresToolkit.ChatLocked() then
        return false
    end
    if chatType == "SAY" and SayNeedsInput() then
        HookInput()
        waiting[#waiting + 1] = {message = message, time = GetTime()}
        return true
    end
    Send(message, chatType, target)
    return true
end

-- A message text with %X tokens filled from values ({T = target name, Z =
-- zone, M = marker code, ...}). A token with no value stays as it is; a value
-- of false or "" removes the token and the one space before it (a missing
-- marker: "Banished %T %M" says "Banished Grunt"). Secret values give "".
function DyresToolkit.FormatAnnouncement(text, values)
    values = values or {}
    local function Fill(space, token)
        local value = values[token]
        if DyresToolkit.IsSecret(value) then
            return ""
        end
        if value == nil then
            return nil
        end
        if value == false or value == "" then
            return ""
        end
        return space .. tostring(value)
    end
    return (text:gsub("( ?)%%(%a)", Fill))
end

-- An announcer: one AddOn's group messages, each kind (a key such as "fear")
-- at most once every repeatSeconds (default 3), so a recast or a second event
-- for one cast says it once. spec: {repeatSeconds, say = function() return
-- true to use Say end, enabled = function() return false to stay quiet end}.
-- announcer:SendGroup(key, message) gives whether it was sent.
function DyresToolkit.CreateAnnouncer(spec)
    spec = spec or {}
    local announcer = {last = {}}
    local repeatSeconds = spec.repeatSeconds or 3
    -- At login, before a fight, so the first line in combat finds the keys hooked.
    if spec.say and spec.say() then
        HookInput()
    end

    function announcer:SendGroup(key, message)
        if spec.enabled and not spec.enabled() then
            return false
        end
        local now = GetTime()
        local last = self.last[key]
        if last and now - last < repeatSeconds then
            return false
        end
        local channel = DyresToolkit.GroupChannel(spec.say and spec.say())
        if not channel or type(message) ~= "string" or message == "" then
            return false
        end
        if not DyresToolkit.SendChat(message, channel) then
            return false
        end
        self.last[key] = now
        return true
    end

    return announcer
end
