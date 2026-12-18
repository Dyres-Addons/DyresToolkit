local addonName, ns = ...
local DyresToolkit = ns.toolkit

-- Stack counters (Toolkit 2.30.0; Dyre, 2026-12-17: "a visual hard-to-miss
-- Arcane Blast counter", and "Rogues also need a nice combo point tracker for
-- their current target too. Which I why I think it lives in Toolkit + DBR").
-- One engine draws a row of cells, colored by a stack target the player
-- picks: blue under it, green at it, red above it, with a gold mark at the
-- target. Themes: a horizontal bar (it snaps onto other widgets, such as the
-- swing timer), or a crescent that fills from the bottom up or the top down,
-- left, right, or both sides of the caster, in the arc ring's counter lane
-- (ArcRing.lua: inside the shield ring and the proc arcs).
--
-- Every cell is its own texture for each color, so any cell shape works.
-- Cell i in color c shows while the stacks are at least max(i, gate(c)),
-- where gate(under) = 1, gate(at) = target, gate(above) = target + 1; the
-- higher color draws over the lower. Three feeds decide that, none of which
-- compares a secret value:
--   aura: the game's aura engine. One container per cell and color, one slot
--     each (one aura per slot per container; Procs.lua does the same), and
--     the slot's application bar is a gate the engine shows from
--     minApplications stacks (Blizzard_CustomAuraButton.lua
--     ApplyApplicationBar: SetShown(applications >= minApplications)). The
--     engine matches spell IDs only for helpful auras on friendly units and
--     harmful auras on enemies (Blizzard_CustomAuraContainer.lua 79-85), so a
--     harmful aura on you takes a filter without IDs (Dyre's Stack Probe on
--     Forever, 2026-12-17: Arcane Blast's stacks showed with "HARMFUL|PLAYER"
--     and maxDuration 18, never with includeSpellIDs).
--   value, readable: the caller's number; plain alpha 0 or 1 per texture.
--   value, secret, with spec.power: UnitPowerPercent(unit, power, false,
--     curve) with one step curve per texture gives its alpha, and SetAlpha
--     takes it (DBR's low warnings work the same way).
-- A timer (StartTimer) is a status bar the game runs from a duration object
-- (SetTimerDuration), so no OnUpdate; it is on our own frame, never under an
-- engine button (those are forbidden to AddOn code), and hides at its own
-- end. The caller says when the time
-- starts: Arcane Blast's aura duration restarts with each stack while the
-- debuff still ends 18 s after the first cast (the probe), so the engine's
-- own duration bar is not used.
-- Events only. A rebuild (target, theme, side, cell count) makes new aura
-- containers, so it waits until combat ends.

DyresToolkit.STACK_COUNTER_VERSION = 1
DyresToolkit.STACK_COUNTER_THEMES = {
    {key = "bar", label = "Bar"},
    {key = "arcUp", label = "Arc, fills bottom up"},
    {key = "arcDown", label = "Arc, fills top down"},
}
DyresToolkit.STACK_COUNTER_SIDES = {
    {key = "left", label = "Left"},
    {key = "right", label = "Right"},
    {key = "both", label = "Both"},
}
DyresToolkit.STACK_COUNTER_COLORS = {
    under = {0.22, 0.54, 0.87},
    at = {0.36, 0.80, 0.22},
    above = {0.93, 0.27, 0.27},
    target = {0.95, 0.70, 0.18},
}
local COLORS = DyresToolkit.STACK_COUNTER_COLORS
local ORDER = {"under", "at", "above"}
local THEME_KEYS = {bar = true, arcUp = true, arcDown = true}
local SIDE_KEYS = {left = true, right = true, both = true}
local MAX_CELLS = 10
local WHITE = "Interface\\Buttons\\WHITE8X8"
local TEXTURES = "Interface\\AddOns\\" .. addonName .. "\\Textures\\"
-- The cells: a solid crescent (scripts/make_proc_arcs.py "StackArc"); the
-- timer: the proc arcs' glowing line.
local ARC_ART = {right = TEXTURES .. "StackArc", left = TEXTURES .. "StackArcLeft"}
local TIMER_ART = {right = TEXTURES .. "ProcArc", left = TEXTURES .. "ProcArcLeft"}
-- The bar (Dyre, 2026-12-17: "default to the same size as whatever the swing
-- timer is - length wise, but make it shorter/skinnier; about half what it
-- is now"): as long as Dyre's Threat and Combat Tools' swing timer at its
-- default (Swing.lua WIDTH 220), whatever the cell count; the cells 8 high
-- (16 before), the gap inside each, and the timer strip under them.
local BAR_WIDTH = 220
local CELL_HEIGHT, CELL_GAP = 8, 2
local TIMER_HEIGHT, TIMER_GAP = 2, 2
-- The crescent, in the arc ring's "counter" lane (ArcRing.lua, 51 to 86
-- units from the center): Procs.lua's art ratios (the ring center 8 of 128
-- texels in from the flat side, the crescent 118 of 128 texels high, the art
-- within radii 178 to 236 of 256), sized so the art's outer edge is 86 units
-- out. The timer is the same art scaled so its inner edge is 51 units out.
local ARC_OUTER = 86
local ARC_WIDTH = ARC_OUTER * 256 / 236
local ARC_HEIGHT = ARC_WIDTH * 118 / 128
local ARC_INSET = ARC_WIDTH * 8 / 128
local ARC_GAP = 2
local TIMER_ARC_SCALE = 51 / (ARC_WIDTH * 178 / 256)
local ARC_SIDES = {left = {point = "RIGHT", sign = 1}, right = {point = "LEFT", sign = -1}}
local EMPTY_ALPHA = 0.45
local MARK_SIZE = 2
-- Two curve points this far apart make each step (DBR's DrainLife.lua).
local EDGE = 0.001
local STEP_FALLBACK = 1
local DEFAULT_PLACE = {point = "CENTER", relativePoint = "CENTER", x = 0, y = -150}

local function IsSecret(value)
    return DyresToolkit.IsSecret(value)
end

local function Whole(value, low, high, default)
    if type(value) ~= "number" or value ~= value then
        return default
    end
    return math.max(low, math.min(high, math.floor(value + 0.5)))
end

-- A counter's saved settings, repaired: theme, side, and target. The widget
-- repairs its own place, scale, and opacity. cells: how many the counter has;
-- defaultTarget: the class's default.
function DyresToolkit.SanitizeStackCounter(saved, cells, defaultTarget)
    saved = type(saved) == "table" and saved or {}
    cells = Whole(cells, 1, MAX_CELLS, 5)
    local result = {}
    for key, value in pairs(saved) do
        result[key] = value
    end
    result.theme = THEME_KEYS[saved.theme] and saved.theme or "bar"
    result.side = SIDE_KEYS[saved.side] and saved.side or "left"
    result.target = Whole(saved.target, 1, cells, Whole(defaultTarget, 1, cells, cells))
    return result
end

-- What a cell at index i of n looks like in a theme: a rectangle on the
-- content frame and the texture coordinates of the art in it.
local function IsArc(theme)
    return theme == "arcUp" or theme == "arcDown"
end

local function ContentSize(theme, cells)
    if IsArc(theme) then
        return ARC_WIDTH, ARC_HEIGHT
    end
    return BAR_WIDTH, CELL_HEIGHT + TIMER_GAP + TIMER_HEIGHT
end

-- {x, y, width, height} from the content's bottom left, and {left, right,
-- top, bottom} texture coordinates, for cell i (or a band between from and to,
-- in cells, for the target mark).
local function Band(theme, cells, from, to, gap)
    if IsArc(theme) then
        local unit = ARC_HEIGHT / cells
        local bottom, top = from * unit, to * unit
        if theme == "arcDown" then
            bottom, top = ARC_HEIGHT - to * unit, ARC_HEIGHT - from * unit
        end
        bottom, top = bottom + gap / 2, top - gap / 2
        return {0, bottom, ARC_WIDTH, top - bottom}, {0, 1, 1 - top / ARC_HEIGHT, 1 - bottom / ARC_HEIGHT}
    end
    local cellWidth = BAR_WIDTH / cells
    local left, right = from * cellWidth + gap / 2, to * cellWidth - gap / 2
    return {left, TIMER_GAP + TIMER_HEIGHT, right - left, CELL_HEIGHT}, {0, 1, 0, 1}
end

local function Paint(texture, content, theme, side, rect, coords, color, alpha)
    texture:ClearAllPoints()
    texture:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", rect[1], rect[2])
    texture:SetSize(math.max(rect[3], 0.01), math.max(rect[4], 0.01))
    if IsArc(theme) then
        texture:SetTexture(ARC_ART[side])
        texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        texture:SetVertexColor(color[1], color[2], color[3], alpha or 1)
    else
        texture:SetColorTexture(color[1], color[2], color[3], alpha or 1)
    end
end

-- The empty cells and the target mark, on a frame that shows while the
-- counter has something to show.
local function PaintBackground(frame, content, store, cells, side)
    for index = 1, cells do
        local rect, coords = Band(store.theme, cells, index - 1, index, IsArc(store.theme) and ARC_GAP or CELL_GAP)
        Paint(frame:CreateTexture(nil, "BACKGROUND"), content, store.theme, side, rect, coords, {0, 0, 0},
            EMPTY_ALPHA)
    end
    local mark = frame:CreateTexture(nil, "OVERLAY", nil, 7)
    if IsArc(store.theme) then
        local unit = ARC_HEIGHT / cells
        local rect, coords = Band(store.theme, cells, store.target - MARK_SIZE / 2 / unit,
            store.target + MARK_SIZE / 2 / unit, 0)
        Paint(mark, content, store.theme, side, rect, coords, COLORS.target)
    else
        mark:ClearAllPoints()
        mark:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", store.target * BAR_WIDTH / cells - MARK_SIZE / 2,
            TIMER_GAP + TIMER_HEIGHT - 1)
        mark:SetSize(MARK_SIZE, CELL_HEIGHT + 2)
        mark:SetColorTexture(COLORS.target[1], COLORS.target[2], COLORS.target[3], 1)
    end
end

local function Gate(colorKey, target)
    if colorKey == "under" then
        return 1
    elseif colorKey == "at" then
        return target
    end
    return target + 1
end

-- Each colored texture's threshold: cell i of a color shows from this many
-- stacks. The "above" color does not exist at the most stacks.
local function Layers(store, cells)
    local list = {}
    for colorIndex, colorKey in ipairs(ORDER) do
        local gate = Gate(colorKey, store.target)
        if gate <= cells then
            for index = 1, cells do
                list[#list + 1] = {index = index, color = colorKey, colorIndex = colorIndex,
                    from = math.max(index, gate)}
            end
        end
    end
    return list
end

local function NoMouse(frame)
    for _, method in ipairs({"SetMouseClickEnabled", "SetMouseMotionEnabled"}) do
        if type(frame[method]) == "function" then
            frame[method](frame, false)
        end
    end
    if type(frame.EnableMouse) == "function" then
        frame:EnableMouse(false)
    end
end

-- The timer: a status bar the game drains (a strip under the bar, or a
-- smaller crescent inside the arc).
local function MakeTimer(parent, content, store, level, sideKey)
    local bar = CreateFrame("StatusBar", nil, parent)
    NoMouse(bar)
    bar:SetFrameLevel(level)
    bar:ClearAllPoints()
    if IsArc(store.theme) then
        local side = ARC_SIDES[sideKey]
        bar:SetOrientation("VERTICAL")
        bar:SetSize(ARC_WIDTH * TIMER_ARC_SCALE, ARC_HEIGHT * TIMER_ARC_SCALE)
        bar:SetPoint(side.point, content, side.point, -side.sign * ARC_INSET * (1 - TIMER_ARC_SCALE), 0)
        bar:SetStatusBarTexture(TIMER_ART[sideKey])
        bar:SetStatusBarColor(1, 1, 1, 0.55)
        -- No reverse fill, also for "arcDown": in client (Dyre, 2026-12-17,
        -- right side) a reversed vertical fill drew the bottom of the
        -- crescent art at the top, out of line with the cells. The timer
        -- drains from the top in both arc themes.
    else
        bar:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 0, 0)
        bar:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, 0)
        bar:SetHeight(TIMER_HEIGHT)
        bar:SetStatusBarTexture(WHITE)
        bar:SetStatusBarColor(0.9, 0.9, 0.9, 0.85)
    end
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar:Hide()
    return bar
end

local function CurveAPI()
    return type(C_CurveUtil) == "table" and type(C_CurveUtil.CreateCurve) == "function"
        and type(UnitPowerPercent) == "function"
end

-- 0 below the fraction, 1 from it (EDGE under it).
local function StepFrom(fraction)
    local curve = C_CurveUtil.CreateCurve()
    local types = type(Enum) == "table" and Enum.LuaCurveType
    curve:SetType(type(types) == "table" and types.Step or STEP_FALLBACK)
    if fraction <= 2 * EDGE then
        curve:AddPoint(0, 1)
        curve:AddPoint(1, 1)
    elseif fraction > 1 then
        curve:AddPoint(0, 0)
        curve:AddPoint(1, 0)
    else
        curve:AddPoint(0, 0)
        curve:AddPoint(fraction - 2 * EDGE, 0)
        curve:AddPoint(fraction - EDGE, 1)
        curve:AddPoint(1, 1)
    end
    return curve
end

local function DurationAPI()
    return type(C_DurationUtil) == "table" and type(C_DurationUtil.CreateDuration) == "function"
end

-- spec: addon, key, title (the layout mode's label), store (the counter's
-- saved table, after SanitizeStackCounter), cells (1 to 10); a feed: aura =
-- {filter, candidateFilters, unit (default "player")}, or none (value: the
-- caller calls SetValue), with optional power = {unit, powerType} for secret
-- values. Optional point (the default place), hint.
-- Returns the counter: SetValue(value), SetActive(on), StartTimer(seconds,
-- start), StopTimer(), Rebuild(), SetPreview(on), Kind(), and .widget; or
-- nil and what is missing.
function DyresToolkit.CreateStackCounter(spec)
    if type(spec) ~= "table" or type(spec.addon) ~= "string" or type(spec.key) ~= "string"
            or type(spec.store) ~= "table" then
        return nil, "spec"
    end
    local cells = Whole(spec.cells, 1, MAX_CELLS, 5)
    local store = spec.store
    local counter = {cells = cells, store = store, generation = 0, timerRound = 0, preview = false,
        active = false}
    if spec.aura then
        if type(DyresToolkit.AuraEngineKind) ~= "function" or DyresToolkit.AuraEngineKind() ~= "engine" then
            return nil, DyresToolkit.AURA_ENGINE_MISSING or "CustomAuraContainerTemplate"
        end
        counter.kind = "aura"
    else
        counter.kind = "value"
    end

    -- The bar is a widget of its own; the arcs are in the arc ring's
    -- "counter" lane (ArcRing.lua), so the ring's place and size are theirs.
    local lane = DyresToolkit.ArcLane("counter")
    counter.enabled = true

    local width, height = ContentSize("bar", cells)
    -- A place on another frame (spec.point.relativeTo) falls back to ours.
    local point = spec.point or DEFAULT_PLACE
    if type(point.relativeTo) == "string" and point.fallback == nil then
        point = {point = point.point, relativePoint = point.relativePoint, x = point.x, y = point.y,
            relativeTo = point.relativeTo, fallback = DEFAULT_PLACE}
    end
    local widget = DyresToolkit.CreateWidget({addon = spec.addon, key = spec.key, title = spec.title or spec.key,
        store = store, width = width, height = height, point = point, hint = spec.hint,
        sizes = {scale = true, opacity = true},
        onUnlock = function(_, unlocked)
            counter.unlocked = unlocked
            if counter.ShowPreview then
                counter.ShowPreview()
            end
        end,
        onOpacity = function(_, alpha)
            if counter.ApplyOpacity then
                counter.ApplyOpacity(alpha)
            end
        end})
    counter.widget = widget
    lane:OnUnlock(function(unlocked)
        counter.ringUnlocked = unlocked
        if counter.ShowPreview then
            counter.ShowPreview()
        end
    end)

    -- One generation of frames per build; an old one is hidden and let go.
    local current

    local function Sides()
        if not IsArc(store.theme) then
            return {"left"}
        elseif store.side == "both" then
            return {"left", "right"}
        end
        return {store.side}
    end

    local function Opacity()
        local value = widget:GetSetting("opacity")
        return type(value) == "number" and value / 100 or 1
    end

    -- An arc part takes the counter's opacity itself: it is not under the
    -- widget, whose alpha is the bar's.
    function counter.ApplyOpacity(alpha)
        if current and IsArc(store.theme) then
            for _, part in ipairs(current.parts) do
                part.content:SetAlpha(alpha or Opacity())
            end
        end
    end

    local function Drop(old)
        if not old then
            return
        end
        for _, container in ipairs(old.containers) do
            container:SetUnit("none")
            container:Hide()
        end
        for _, part in ipairs(old.parts) do
            part.content:Hide()
        end
    end

    -- One side's frames: the content (on the widget for the bar, on the lane
    -- for an arc), the holder of the cells, and the preview.
    local function NewPart(sideKey)
        local part = {side = sideKey}
        if IsArc(store.theme) then
            local side = ARC_SIDES[sideKey]
            part.content = CreateFrame("Frame", nil, lane.frame)
            part.content:SetSize(ARC_WIDTH, ARC_HEIGHT)
            part.content:SetPoint(side.point, lane.frame, "CENTER", side.sign * ARC_INSET, 0)
        else
            part.content = CreateFrame("Frame", nil, widget)
            part.content:SetAllPoints(widget)
        end
        NoMouse(part.content)
        part.holder = CreateFrame("Frame", nil, part.content)
        part.holder:SetAllPoints(part.content)
        NoMouse(part.holder)
        part.preview = CreateFrame("Frame", nil, part.content)
        part.preview:SetAllPoints(part.content)
        part.preview:SetFrameLevel(part.content:GetFrameLevel() + 8)
        NoMouse(part.preview)
        -- The target's cells in the "at" color: what the counter looks like
        -- at your target.
        PaintBackground(part.preview, part.content, store, cells, sideKey)
        for index = 1, store.target do
            local rect, coords = Band(store.theme, cells, index - 1, index,
                IsArc(store.theme) and ARC_GAP or CELL_GAP)
            Paint(part.preview:CreateTexture(nil, "ARTWORK"), part.content, store.theme, sideKey, rect, coords,
                COLORS.at)
        end
        return part
    end

    -- The aura feed: per texture one engine container with one slot.
    local function BuildAura(build, part)
        local aura = spec.aura
        local base = part.content:GetFrameLevel()
        local first = true
        -- The timer is ours, on our own frame: the caller starts it, and it
        -- hides at its end (StartTimer), not with the aura.
        build.timers[#build.timers + 1] = MakeTimer(part.holder, part.content, store, base + 5, part.side)
        for _, layer in ipairs(Layers(store, cells)) do
            local container = DyresToolkit.CreateAuraContainer(part.holder)
            container:SetPoint("TOPLEFT", part.holder, "TOPLEFT")
            container:SetSize(1, 1)
            local isFirst = first
            first = false
            container:AddAuraSlot(spec.key .. "_" .. part.side .. "_" .. layer.color .. "_" .. layer.index,
                aura.filter, {
                candidateFilters = aura.candidateFilters,
                initializeFrame = function(button)
                    NoMouse(button)
                    button:ClearAllPoints()
                    button:SetAllPoints(part.content)
                    button:SetFrameLevel(base + 1 + layer.colorIndex)
                    if isFirst then
                        -- Shown while the aura is up: the empty cells and
                        -- the target mark. Nothing here is touched again:
                        -- frames under the engine's button are forbidden to
                        -- AddOn code (Dyre, 2026-12-17: Hide on a timer here
                        -- gave "calling 'Hide' on bad self").
                        local back = CreateFrame("Frame", nil, button)
                        back:SetAllPoints(part.content)
                        back:SetFrameLevel(base + 1)
                        PaintBackground(back, part.content, store, cells, part.side)
                    end
                    if type(button.SetApplicationBar) ~= "function" then
                        build.noGate = true
                        return
                    end
                    local gate = CreateFrame("StatusBar", nil, button)
                    gate:SetAllPoints(part.content)
                    gate:SetFrameLevel(base + 1 + layer.colorIndex)
                    NoMouse(gate)
                    if not pcall(button.SetApplicationBar, button, gate,
                            {minApplications = layer.from, maxApplications = layer.from}) then
                        build.noGate = true
                        gate:Hide()
                        return
                    end
                    local rect, coords = Band(store.theme, cells, layer.index - 1, layer.index,
                        IsArc(store.theme) and ARC_GAP or CELL_GAP)
                    Paint(gate:CreateTexture(nil, "ARTWORK", nil, layer.colorIndex), part.content, store.theme,
                        part.side, rect, coords, COLORS[layer.color])
                end,
            })
            container:SetUnit(aura.unit or "player")
            container:UpdateAllAuras()
            build.containers[#build.containers + 1] = container
        end
    end

    -- The value feed: plain textures; SetValue sets their alpha.
    local function BuildValue(build, part)
        PaintBackground(part.holder, part.content, store, cells, part.side)
        build.timers[#build.timers + 1] = MakeTimer(part.holder, part.content, store,
            part.content:GetFrameLevel() + 5, part.side)
        for _, layer in ipairs(Layers(store, cells)) do
            local rect, coords = Band(store.theme, cells, layer.index - 1, layer.index,
                IsArc(store.theme) and ARC_GAP or CELL_GAP)
            local texture = part.holder:CreateTexture(nil, "ARTWORK", nil, layer.colorIndex)
            Paint(texture, part.content, store.theme, part.side, rect, coords, COLORS[layer.color])
            texture:SetAlpha(0)
            build.textures[#build.textures + 1] = {texture = texture, from = layer.from}
        end
    end

    local function HolderShown()
        return counter.enabled and (counter.kind == "aura" or counter.active)
    end

    local function Build()
        counter.generation = counter.generation + 1
        local old = current
        local build = {parts = {}, containers = {}, textures = {}, timers = {}, generation = counter.generation}
        local arc = IsArc(store.theme)
        widget:SetShown(not arc)
        lane:SetActive(counter.enabled and arc)
        for _, sideKey in ipairs(Sides()) do
            local part = NewPart(sideKey)
            build.parts[#build.parts + 1] = part
            if counter.kind == "aura" then
                BuildAura(build, part)
            else
                BuildValue(build, part)
            end
            part.holder:SetShown(HolderShown())
        end
        -- The first part's frames, for tests and debug.
        local first = build.parts[1]
        build.content, build.holder, build.preview = first.content, first.holder, first.preview
        build.timer = build.timers[1]
        current = build
        counter.build = build
        Drop(old)
        counter.curves = nil
        counter.ApplyOpacity()
        counter.ShowPreview()
        if counter.kind == "value" and counter.lastValue ~= nil then
            counter.SetValue(counter.lastValue)
        end
        if counter.timerEnds then
            counter.StartTimer(counter.timerSeconds, counter.timerEnds - counter.timerSeconds)
        end
    end

    function counter.ShowPreview()
        if not current then
            return
        end
        local unlocked = IsArc(store.theme) and counter.ringUnlocked or counter.unlocked
        for _, part in ipairs(current.parts) do
            part.preview:SetShown(counter.enabled and (counter.preview or unlocked == true))
        end
    end

    function counter.SetPreview(on)
        counter.preview = on == true
        counter.ShowPreview()
    end

    function counter.Kind()
        return counter.kind
    end

    local function ShowHolders()
        if current then
            for _, part in ipairs(current.parts) do
                part.holder:SetShown(HolderShown())
            end
        end
    end

    -- The value feed: shown or hidden (the caller's rule, such as "in combat
    -- or with a hostile target"). The aura feed shows while the aura is up.
    function counter.SetActive(on)
        counter.active = on == true
        ShowHolders()
    end

    -- The counter's own switch, from the AddOn's settings: off hides it, and
    -- its arc lane takes no room in the ring. Never for a fight's changes.
    function counter.SetEnabled(on)
        counter.enabled = on ~= false
        lane:SetActive(counter.enabled and IsArc(store.theme))
        ShowHolders()
        counter.ShowPreview()
    end

    local function Curves()
        if counter.curves then
            return counter.curves
        end
        local power = spec.power
        local most = UnitPowerMax and UnitPowerMax(power.unit or "player", power.powerType)
        if IsSecret(most) or type(most) ~= "number" or most < 1 then
            most = cells
        end
        local curves = {}
        for index, entry in ipairs(current.textures) do
            curves[index] = StepFrom(entry.from / most)
        end
        counter.curves = curves
        return curves
    end

    -- The value feed's stacks: a readable number lights the cells directly;
    -- a secret one, with spec.power and the curve functions, through
    -- UnitPowerPercent. Anything else changes nothing.
    function counter.SetValue(value)
        if counter.kind ~= "value" or not current then
            return false
        end
        counter.lastValue = value
        if not IsSecret(value) and type(value) == "number" then
            for _, entry in ipairs(current.textures) do
                entry.texture:SetAlpha(value >= entry.from and 1 or 0)
            end
            return true
        end
        if not (spec.power and CurveAPI()) then
            return false
        end
        local power = spec.power
        local curves = Curves()
        for index, entry in ipairs(current.textures) do
            entry.texture:SetAlpha(UnitPowerPercent(power.unit or "player", power.powerType, false, curves[index]))
        end
        return true
    end

    -- The timer, from start (default now) for seconds; hidden at its end.
    function counter.StartTimer(seconds, start)
        if type(seconds) ~= "number" or seconds <= 0 or not current or #current.timers == 0 then
            return false
        end
        start = type(start) == "number" and start or GetTime()
        counter.timerSeconds, counter.timerEnds = seconds, start + seconds
        if not DurationAPI() or type(current.timers[1].SetTimerDuration) ~= "function" then
            return false
        end
        local duration = C_DurationUtil.CreateDuration()
        duration:SetTimeFromStart(start, seconds)
        local interpolation = type(Enum) == "table" and Enum.StatusBarInterpolation
            and Enum.StatusBarInterpolation.Immediate or nil
        local direction = type(Enum) == "table" and Enum.StatusBarTimerDirection
            and Enum.StatusBarTimerDirection.RemainingTime or nil
        for _, bar in ipairs(current.timers) do
            bar:SetTimerDuration(duration, interpolation, direction)
            bar:Show()
        end
        counter.timerRound = counter.timerRound + 1
        local round = counter.timerRound
        local left = counter.timerEnds - GetTime()
        if left <= 0 then
            counter.StopTimer()
            return false
        end
        C_Timer.After(left, function()
            if counter.timerRound == round then
                counter.StopTimer()
            end
        end)
        return true
    end

    function counter.StopTimer()
        counter.timerRound = counter.timerRound + 1
        counter.timerEnds, counter.timerSeconds = nil, nil
        for _, bar in ipairs(current and current.timers or {}) do
            bar:Hide()
        end
    end

    -- After a change to the target, theme, or side: new frames (aura
    -- containers only out of combat).
    function counter.Rebuild()
        if counter.kind == "aura" then
            return DyresToolkit.OutOfCombat(spec.addon .. ":stackcounter:" .. spec.key, Build)
        end
        Build()
        return true
    end

    if counter.kind == "aura" then
        DyresToolkit.OutOfCombat(spec.addon .. ":stackcounter:" .. spec.key, Build)
    else
        Build()
    end
    return counter
end
