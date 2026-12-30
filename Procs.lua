local addonName, ns = ...
local DyresToolkit = ns.toolkit

-- Proc cues (unreleased, 2.11.0; Dyre, 2026-11-18: "It would be nice if there
-- was a shared engine that multiple classes can use for their procs, but the
-- class-specific stuff stayed closer to its own class-specific addon ... the
-- visual on-screen representation of procs that make certain abilities hit
-- better is a general need; what those are vary class to class."). Then
-- (Dyre, 2026-11-18, after a review of SpellActivationOverlay): "DSU is the
-- right home for our 'spell activation overlays'", so Dyre's Shields Up holds
-- every class's procs and their art, and the engine stays here. Ported
-- from Dyre's Shields Up's prototype (its Procs.lua, uncommitted, 2026-11-18);
-- the design, not its namespace. A class AddOn passes its procs as data; the
-- toolkit draws two mirrored arcs, one each side of the caster, in one widget,
-- while the proc's buff is up, and plays a sound when it appears, both in
-- combat too. The AddOn keeps its settings and the learned buff IDs in its
-- own SavedVariables (the family rule: the toolkit never owns them) and
-- passes functions that return its live tables.
--
-- A proc: key, label, buff (the buff's English name), class, talents (the
-- talent's spell IDs: only a player who knows one gets the cue and the rows;
-- never a buff ID, since the talent's passive aura carries the buff's name),
-- ids (candidate buff IDs; each counts only when C_Spell.GetSpellName names
-- it the buff in the client's language: see BuffName), color {r, g, b}, sound (a Dyre's Sounds key), and optional
-- soundOn (false: the sound switch starts off), tooltip (extra text for its rows, such as a macro), stacks (a stacking
-- proc's most stacks, 2 to 10: the right arc then shows only at that many,
-- and the sound plays again as a stack is added), fullAt (below), and art (below).
--
-- Art (Dyre, 2026-11-18: "I would prefer if each client of the 'toolkit
-- platform' APIs could provide their own artwork instead of having all art
-- across all addins baked into the toolkit"): a proc's art, else the spec's
-- art, is {right = path, left = path, tint = boolean}. Both paths must be in
-- the registering AddOn's own folder (Interface\AddOns\<addon>\...); the
-- left file is the right one mirrored, since a StatusBar sets its fill's
-- texture coordinates itself. tint (default true): the art is white and the
-- proc's color tints it; false: the art keeps its own colors. Art that does
-- not pass, or none, gets the toolkit's plain crescent (Textures/ProcArc.tga
-- and ProcArcLeft.tga, scripts/make_proc_arcs.py), tinted. The geometry is
-- a contract: square, the ring center CENTER_X (8/128) in from the flat
-- side, the crescent OUTER_SPAN (118/128) of the height, the art within
-- radii 89 and 118 of 128 (below). The game cannot tell AddOn code whether
-- a texture file is there, so each AddOn tests its own files.
--
-- Looks (2.25.0; Dyre, 2026-12-06, after invalidcommand on CurseForge could
-- not tell Clearcasting from Missile Barrage: "a more clearly 'frost arc'
-- ..., 'fire arc' ..., 'arcane arc' ..., maybe a 'shadow arc' ..., and then
-- let people set colors for the arcane arc"): spec.looks is a list of art,
-- each with a key and a label ({key, label, right, left, tint}, the paths
-- under the same rules as art). A proc's `look` names its default. The
-- player picks a look per proc (store.look[key]) and, for a tinted look, a
-- color (store.color[key], a key of PROC_ARC_COLORS; none: the proc's own).
-- Art in use: the player's look, else the proc's look, else its art as
-- above. Static textures only: a change re-skins the arcs that exist, out of
-- combat (the containers are forbidden in combat), with no rebuild.
--
-- Size (2.25.0; Dyre, 2026-12-06, for Dyre's Buff Reminders: "50% taller,
-- 10% wider", with more pixels, not a scaled texture): art (and a look) may
-- give its own region at 100% arc size: width and height (units) and inset
-- (the ring center's distance in from the flat side, units), for a texture
-- of any power-of-two shape whose ring center is that far in and halfway
-- up. Without them, the geometry above. The widget holds the largest art.
--
-- Stacks (Dyre, 2026-11-18, from players of other proc AddOns: "Fingers of
-- frost procs should drop one side when 1 stack is consumed"): AddOn code
-- cannot read the stack count in combat, so the game decides. The right
-- arc's parts sit inside a StatusBar that the slot button's
-- SetApplicationBar(gate, {minApplications, maxApplications}) shows only
-- while the buff has at least minApplications (Blizzard_CustomAuraButton.lua
-- ApplyApplicationBar: SetShown(applications >= minApplications); Gethe
-- wow-ui-source 943764493e6b; the options in
-- AuraContainerUtilDocumentation.lua). The gate draws nothing itself. A
-- client without it shows both arcs, as before. A proc's fullAt (2.31.0; a
-- whole number from 2 to under its stacks; user_kknnzo4ewmlh406z on CurseForge
-- could not tell one Heating Up from two) draws the left arc in two layers:
-- one at DIM_ALPHA from the first stack, and one at full strength over it, in
-- a container of its own ("leftFull", as each button takes one gate) with a
-- gate at fullAt. Without the gate the second layer always shows, so the left
-- arc looks as it did. The sound also takes the
-- trigger ApplicationsIncreased (UnitAuraConstantsDocumentation.lua: 1).
--
-- Rules (each from the prototype):
--   - Auras are never read in combat. The real buff ID is read out of combat
--     (GetAuraDataBySpellName(player, buff).spellId), saved in the AddOn's
--     learned table, and used from then on. A secret answer is never tested.
--   - The engine's AuraContainer frames are forbidden to AddOn code in combat
--     (MageProcs, seen in client: "calling 'SetScale' on bad self"), so
--     containers are made, shown, and hidden only out of combat; a change in
--     combat waits for PLAYER_REGEN_ENABLED. The widget frame is ours and
--     shows or hides at once.
--   - Two containers per proc, one per side; includeSpellIDs is a set, not a
--     list (DSU's Shield.lua: a list matched nothing in client).
--   - The sound is C_UnitAuras.AddAuraSound (trigger Added, unit player,
--     channel master, throttle 1 s), once per buff ID; an Encounter
--     restriction refuses changes, so they wait for
--     ADDON_RESTRICTION_STATE_CHANGED. Classic Era has no aura sounds: no
--     sound there, no error; its plain-Lua containers still draw the arcs.
--   - Talents: IsPlayerSpell, C_SpellBook.IsSpellKnown, or IsSpellKnown,
--     checked again on SPELLS_CHANGED.
--   - Events only: no OnUpdate, no polling.

-- A short, sharp sound for a proc whose own default an older Dyre's Sounds lacks.
DyresToolkit.DEFAULT_PROC_SOUND = "magical"
-- The owner kind for one proc's cue ("proc:" .. key) and the claim's
-- priority: a class Tools AddOn's, as the control engine's.
DyresToolkit.PROC_KIND_PREFIX = "proc:"
DyresToolkit.PROC_OWNER_PRIORITY = 10
-- The home of every proc cue (2.12.0; Dyre, 2026-11-20: Dyre's Buff Reminders
-- holds "all buffs/procs ... chimes and visuals", Dyre's Shields Up shields
-- only): it passes spec.priority = PROC_OWNER_PRIORITY_HOME, above the 10
-- that Dyre's Shields Up 1.4 claims, and the engine draws and plays a proc
-- only for the AddOn that owns its kind, so an older DSU steps aside.
DyresToolkit.PROC_OWNER_PRIORITY_HOME = 20
-- What this engine offers, for feature tests: 2 (2.12.0) adds spec.priority,
-- the owner gate, arcOn, and sound for usable procs; 3 (2.25.0) spec.looks,
-- proc.look, and the player's look and color per proc; 4 (2.31.0) fullAt.
DyresToolkit.PROC_ENGINE_VERSION = 4
-- A stacking proc's left arc below its fullAt.
local DIM_ALPHA = 0.5
-- A usable proc's sound plays at most once per this many seconds (rage makes
-- the answer flicker; Dyre's Buff Reminders' reactive chimes used 3).
local USABLE_SOUND_GAP = 3
-- A left arc's full layer sits this many frame levels over the arcs' frame,
-- above the faint layer's container, button, and bar.
local OVER_LEVELS = 10
-- At most one sound per this many seconds (the API allows 0 to 5).
local SOUND_THROTTLE = 1
local SOUNDS_CONTRACT = 1
local SOUND_API = {"Resolve", "AuraSound", "Play", "Choices", "SetupMenu"}
local AURA_FILTER = "HELPFUL"
-- The fallback arcs: Textures/ProcArc.tga (right) and its mirror
-- ProcArcLeft.tga (left), a plain white crescent made by
-- scripts/make_proc_arcs.py, tinted with each proc's color. All proc art
-- keeps the ratios of DSU's shield arc: the ring center is CENTER_X = 8 of
-- 128 texels in from the crescent's flat side, the crescent spans
-- OUTER_SPAN = 118 of 128 texels in height (the art stays within radii 89
-- and 118 of 128). DSU's ring draws 160 units at 100%
-- (RING_SIZE); the arcs are ARC_SCALE times that, so the bolts run 122 to 162
-- units from the caster, outside DSU's shield ring. A StatusBar sets its fill's texture coordinates
-- itself, so the left side is a mirrored file, not flipped coordinates.
local TEXTURES = "Interface\\AddOns\\" .. addonName .. "\\Textures\\"
local SIDES = {
    {key = "left", point = "RIGHT", sign = 1},
    {key = "right", point = "LEFT", sign = -1},
}
local SIDE_BY_KEY = {left = SIDES[1], right = SIDES[2]}
local DEFAULT_ART = {right = TEXTURES .. "ProcArc", left = TEXTURES .. "ProcArcLeft", tint = true}
local WHITE_TINT = {1, 1, 1}
-- The colors a player can give a tinted look (2.25.0), in menu order.
DyresToolkit.PROC_ARC_COLORS = {
    {key = "blue", label = "Blue", color = {0.3, 0.55, 1}},
    {key = "lightblue", label = "Light blue", color = {0.62, 0.8, 1}},
    {key = "teal", label = "Teal", color = {0.2, 0.9, 0.85}},
    {key = "green", label = "Green", color = {0.3, 1, 0.4}},
    {key = "yellow", label = "Yellow", color = {1, 0.9, 0.3}},
    {key = "orange", label = "Orange", color = {1, 0.55, 0.15}},
    {key = "red", label = "Red", color = {1, 0.3, 0.25}},
    {key = "pink", label = "Pink", color = {1, 0.45, 0.8}},
    {key = "purple", label = "Purple", color = {0.7, 0.4, 1}},
    {key = "white", label = "White", color = {1, 1, 1}},
}
local ARC_COLOR_BY_KEY = {}
for _, entry in ipairs(DyresToolkit.PROC_ARC_COLORS) do
    ARC_COLOR_BY_KEY[entry.key] = entry
end
-- The color menu's first choice: the proc's own color (nothing saved).
local OWN_COLOR = "default"
local OUTER_SPAN = 118 / 128
local CENTER_X = 8 / 128
local ARC_SCALE = 1.1
local RING_SIZE = 160
local BACKGROUND_ALPHA = 0.35
local ARC_WIDTH = RING_SIZE * ARC_SCALE
local ARC_HEIGHT = ARC_WIDTH * OUTER_SPAN
local CENTER_INSET = ARC_WIDTH * CENTER_X
-- The widget: both arcs side by side, centered on the caster.
-- An art's own size (2.25.0) is kept only within these, in units.
local ART_MIN_SIZE, ART_MAX_SIZE = 40, 800
local WIDGET_KEY = "procarcs"
local WIDGET_TITLE = "Proc arcs"
local DEFAULT_PLACE = {point = "CENTER", relativePoint = "CENTER", x = 0, y = -20}
-- Usable procs (unreleased; DSU's request, Dyre, 2026-11-19: "yes, send it to
-- the coordinator; skip Paladin for now"): Warrior Overpower and Revenge are
-- not buffs; the game makes the ability usable for a few seconds. A proc with
-- `usable` = the rank 1 spell ID (no buff, no ids) shows its arcs, full, from
-- C_Spell.IsSpellUsable (else the global IsUsableSpell) by name, so every
-- rank counts, on SPELL_UPDATE_USABLE, also in combat. Usable: full; not
-- usable but short of power (the second return): dimmed, so rage does not
-- make it flicker; neither: hidden. A secret answer is never compared: the
-- arcs stay as they are. The arcs are two textures on the widget's own plain
-- frame (no aura slot), so they may change in combat. Since 2.12.0 (Dyre,
-- 2026-11-20: one place for Overpower's arc and sound) a usable proc also has
-- a sound: Dyre's Sounds plays it (any sound, not only aura sounds) when the
-- spell turns usable on SPELL_UPDATE_USABLE, at most once per
-- USABLE_SOUND_GAP, never on the first read; and it claims its kind as an
-- aura proc does, so Dyre's Buff Reminders' own reactive chime steps aside.
-- DBR's probe (its TESTING.md): IsSpellUsable reads in combat for Revenge;
-- the second return in combat is not yet seen in client.
local USABLE_DIM_ALPHA = 0.4

-- One handle per registering AddOn.
local handles = {}

local function IsSecret(value)
    return DyresToolkit.IsSecret(value)
end

-- Dyre's Sounds with the functions used here, else nil. Read each time: it
-- may load after the toolkit.
local function SoundLibrary()
    local library = rawget(_G, "DyresSounds")
    if type(library) ~= "table" or type(library.RequireContract) ~= "function" then
        return nil
    end
    local ok, api = pcall(library.RequireContract, SOUNDS_CONTRACT)
    if not ok or type(api) ~= "table" then
        return nil
    end
    for _, name in ipairs(SOUND_API) do
        if type(api[name]) ~= "function" then
            return nil
        end
    end
    return api
end

-- Whether the client can play aura sounds at all (Classic Era cannot).
local function HasAuraSounds()
    return type(C_UnitAuras) == "table" and type(C_UnitAuras.AddAuraSound) == "function"
        and type(C_UnitAuras.RemoveAuraSound) == "function"
end

local function EncounterRestricted()
    if type(C_RestrictedActions) ~= "table" or type(C_RestrictedActions.IsAddOnRestrictionActive) ~= "function"
        or type(Enum) ~= "table" or type(Enum.AddOnRestrictionType) ~= "table" then
        return false
    end
    return C_RestrictedActions.IsAddOnRestrictionActive(Enum.AddOnRestrictionType.Encounter) == true
end

-- An event only where the client has it (C_EventUtils.IsEventValid when there).
local function RegisterIfValid(frame, event)
    if type(C_EventUtils) == "table" and type(C_EventUtils.IsEventValid) == "function"
            and not C_EventUtils.IsEventValid(event) then
        return false
    end
    return pcall(frame.RegisterEvent, frame, event) == true
end

-- A stacking proc's most stacks (whole, 2 to 10), else nil.
local function ProcStacks(proc)
    local stacks = proc.stacks
    if type(stacks) == "number" and stacks >= 2 and stacks <= 10 and stacks % 1 == 0 then
        return stacks
    end
    return nil
end

-- The stack a proc's left arc turns full at (2 to under its stacks), else nil.
local function ProcFullAt(proc)
    local stacks, fullAt = ProcStacks(proc), proc.fullAt
    if stacks and type(fullAt) == "number" and fullAt >= 2 and fullAt < stacks and fullAt % 1 == 0 then
        return fullAt
    end
    return nil
end

-- Art from the AddOn (a proc's or the spec's) when both paths are files in
-- its own folder, as a new table; else nil.
local function ValidArt(art, addon)
    if type(art) ~= "table" then
        return nil
    end
    local prefix = ("Interface\\AddOns\\" .. addon .. "\\"):lower()
    for _, key in ipairs({"right", "left"}) do
        local path = art[key]
        if type(path) ~= "string" or #path <= #prefix or path:sub(1, #prefix):lower() ~= prefix
                or path:find("..", 1, true) then
            return nil
        end
    end
    local clean = {right = art.right, left = art.left, tint = art.tint ~= false}
    -- Its own size (2.25.0), when all three are sane; else the default.
    local width, height, inset = art.width, art.height, art.inset
    if type(width) == "number" and type(height) == "number" and type(inset) == "number"
            and width >= ART_MIN_SIZE and width <= ART_MAX_SIZE and height >= ART_MIN_SIZE
            and height <= ART_MAX_SIZE and inset >= 0 and inset < width / 2 then
        clean.width, clean.height, clean.inset = width, height, inset
    end
    return clean
end

-- The AddOn's looks (2.25.0) that pass: {list, byKey}, each a new table
-- with key, label, right, left, tint.
local function ValidLooks(looks, addon)
    local valid = {list = {}, byKey = {}}
    for _, look in ipairs(type(looks) == "table" and looks or {}) do
        if type(look) == "table" and type(look.key) == "string" and look.key:find("^[%w_]+$")
                and type(look.label) == "string" and look.label:find("%S") and not valid.byKey[look.key] then
            local art = ValidArt(look, addon)
            if art then
                art.key, art.label = look.key, look.label
                valid.list[#valid.list + 1] = art
                valid.byKey[art.key] = art
            end
        end
    end
    return valid
end

-- The color an arc's art is drawn in: for tinted art the player's color
-- (choice, a PROC_ARC_COLORS key), else the proc's.
local function ArtColor(proc, art, choice)
    if not art.tint then
        return WHITE_TINT
    end
    local entry = type(choice) == "string" and ARC_COLOR_BY_KEY[choice]
    if entry then
        return entry.color
    end
    if type(proc.color) == "table" then
        return proc.color
    end
    return WHITE_TINT
end

-- A usable proc: `usable` is a whole spell ID, with no buff.
local function IsUsableProc(proc)
    return type(proc.usable) == "number" and proc.usable > 0 and proc.usable % 1 == 0
end

local function ValidProc(proc)
    if not (type(proc) == "table" and type(proc.key) == "string" and proc.key:find("^[%w_]+$") ~= nil
            and type(proc.label) == "string" and type(proc.class) == "string") then
        return false
    end
    if IsUsableProc(proc) then
        return proc.talents == nil or type(proc.talents) == "table"
    end
    return type(proc.buff) == "string" and type(proc.talents) == "table" and type(proc.ids) == "table"
end

-- A saved sound in the library's spelling when it can be an aura sound (a
-- file or a game file ID), else the default. Without the library a key is
-- kept, so a missing library never resets a choice.
function DyresToolkit.SanitizeProcSound(key, default)
    default = default or DyresToolkit.DEFAULT_PROC_SOUND
    if type(key) ~= "string" then
        return default
    end
    local library = SoundLibrary()
    if not library then
        return key
    end
    local resolved = library.Resolve(key)
    return resolved and library.AuraSound(resolved) and resolved or default
end

-- The widget's saved place ({point, relativePoint, x, y}, and the grow edge
-- fields the toolkit adds), else nil.
local function SanitizePosition(position)
    if type(position) ~= "table" or type(position.x) ~= "number" or type(position.y) ~= "number"
            or type(position.point) ~= "string" or type(position.relativePoint) ~= "string" then
        return nil
    end
    local clean = {point = position.point, relativePoint = position.relativePoint, x = position.x, y = position.y}
    if type(position.anchor) == "string" and type(position.width) == "number" and type(position.height) == "number" then
        clean.anchor, clean.width, clean.height = position.anchor, position.width, position.height
    end
    return clean
end

-- A proc's sound switch before the player sets it: on, unless the proc has
-- soundOn = false (a proc the game already gives a sound, such as
-- Clearcasting: Dyre's rule in Dyre's Buff Reminders, "off, the game already
-- plays a sound for it").
function DyresToolkit.ProcSoundDefault(proc)
    return type(proc) ~= "table" or proc.soundOn ~= false
end

-- A proc's arc switch before the player sets it: on, unless the proc has
-- arcOn = false (2.12.0: a proc that is a sound only by default, such as
-- Dyre's Buff Reminders' Nature's Grace).
function DyresToolkit.ProcArcDefault(proc)
    return type(proc) ~= "table" or proc.arcOn ~= false
end

-- A usable proc's saved sound: any sound Dyre's Sounds knows (the engine
-- plays it itself, not as an aura sound), else the default. Without the
-- library a key is kept.
function DyresToolkit.SanitizeUsableProcSound(key, default)
    default = default or DyresToolkit.DEFAULT_PROC_SOUND
    if type(key) ~= "string" then
        return default
    end
    local library = SoundLibrary()
    if not library then
        return key
    end
    return library.Resolve(key) or default
end

-- The AddOn's proc settings, repaired (it calls this from its own
-- SanitizeDB): per proc, the arc switch (on by default), the sound switch
-- (ProcSoundDefault), and the sound; the arcs widget's place and size (the
-- widget clamps the size); `enabled` (2.17.0, the master switch: false
-- only when turned off; Dyre, 2026-11-27: "Add the Procs master switch").
function DyresToolkit.SanitizeProcs(saved, procs)
    saved = type(saved) == "table" and saved or {}
    local function Part(name)
        return type(saved[name]) == "table" and saved[name] or {}
    end
    local arc, sound, sounds = Part("arc"), Part("sound"), Part("sounds")
    local look, color = Part("look"), Part("color")
    local clean = {arc = {}, sound = {}, sounds = {}, look = {}, color = {},
        position = SanitizePosition(saved.position),
        scale = type(saved.scale) == "number" and saved.scale or nil, enabled = saved.enabled ~= false}
    for _, proc in ipairs(type(procs) == "table" and procs or {}) do
        if ValidProc(proc) then
            if type(arc[proc.key]) == "boolean" then
                clean.arc[proc.key] = arc[proc.key]
            else
                clean.arc[proc.key] = DyresToolkit.ProcArcDefault(proc)
            end
            if type(sound[proc.key]) == "boolean" then
                clean.sound[proc.key] = sound[proc.key]
            else
                clean.sound[proc.key] = DyresToolkit.ProcSoundDefault(proc)
            end
            if IsUsableProc(proc) then
                clean.sounds[proc.key] = DyresToolkit.SanitizeUsableProcSound(sounds[proc.key], proc.sound)
            else
                clean.sounds[proc.key] = DyresToolkit.SanitizeProcSound(sounds[proc.key], proc.sound)
            end
            -- 2.25.0: a look is kept by its form (the AddOn's looks are
            -- checked when drawn: an unknown one draws the proc's default);
            -- a color only when the engine knows it.
            local chosen = look[proc.key]
            if type(chosen) == "string" and chosen:find("^[%w_]+$") then
                clean.look[proc.key] = chosen
            end
            if type(color[proc.key]) == "string" and ARC_COLOR_BY_KEY[color[proc.key]] then
                clean.color[proc.key] = color[proc.key]
            end
        end
    end
    return clean
end

local function IsTalent(proc, id)
    for _, talent in ipairs(proc.talents or {}) do
        if talent == id then
            return true
        end
    end
    return false
end

-- The proc's buff name in the client's language (a French player report,
-- 2026-11-20: proc.buff is English, and GetSpellName gives "Idées claires"
-- for Clearcasting, so nothing matched). A listed ID the client names
-- proc.buff keeps proc.buff (an English client, unchanged); else the first
-- listed ID's name; a proc with no IDs (Decimation) takes its talent's
-- name, as the buff and the talent share it; else proc.buff.
local function LocalName(id)
    local name = type(C_Spell) == "table" and type(C_Spell.GetSpellName) == "function"
        and C_Spell.GetSpellName(id)
    if IsSecret(name) or type(name) ~= "string" or name == "" then
        return nil
    end
    return name
end

local function BuffName(proc)
    local ids, first = proc.ids or {}, nil
    for _, id in ipairs(ids) do
        local name = LocalName(id)
        if name == proc.buff then
            return proc.buff
        end
        first = first or name
    end
    if first then
        return first
    end
    if #ids == 0 then
        for _, id in ipairs(proc.talents or {}) do
            local name = LocalName(id)
            if name then
                return name
            end
        end
    end
    return proc.buff
end
DyresToolkit.ProcBuffName = BuffName

-- The buff IDs read in client, per proc: data, not a setting, so the AddOn
-- keeps it with the character (a profile characterKeys entry). A talent ID
-- is never kept.
function DyresToolkit.SanitizeProcIDs(saved, procs)
    saved = type(saved) == "table" and saved or {}
    local clean = {}
    for _, proc in ipairs(type(procs) == "table" and procs or {}) do
        if ValidProc(proc) and not IsUsableProc(proc) then
            local id = saved[proc.key]
            if type(id) == "number" and id > 0 and id == math.floor(id) and not IsTalent(proc, id) then
                clean[proc.key] = id
            end
        end
    end
    return clean
end

-- Whether this character knows the proc's talent (any of its IDs); a usable
-- proc with no talents: whether it knows the spell itself. Then by name in
-- the spellbook (2.16.0; a CurseForge player, 2026-11-27: Revenge's cue went
-- away after training a higher rank, since the check asked only for rank 1's
-- ID and Forever reported only the trained rank as known): any rank, in the
-- client's own language, with no rank list to keep.
local function KnowsByName(ids)
    if type(DyresToolkit.SpellbookIDsByName) ~= "function" or type(DyresToolkit.SpellName) ~= "function" then
        return false
    end
    local _, learned = DyresToolkit.SpellbookIDsByName()
    for _, id in ipairs(ids) do
        local name = DyresToolkit.SpellName(id)
        if name and learned[name] == true then
            return true
        end
    end
    return false
end

local function KnowsTalent(proc)
    local ids = proc.talents or {}
    if IsUsableProc(proc) and #ids == 0 then
        ids = {proc.usable}
    end
    for _, id in ipairs(ids) do
        if type(IsPlayerSpell) == "function" and IsPlayerSpell(id) == true then
            return true
        end
        if type(C_SpellBook) == "table" and type(C_SpellBook.IsSpellKnown) == "function"
                and C_SpellBook.IsSpellKnown(id) == true then
            return true
        end
        if type(IsSpellKnown) == "function" and IsSpellKnown(id) == true then
            return true
        end
    end
    return KnowsByName(ids)
end

local function HasAuraContainer()
    return DyresToolkit.AuraEngineKind() ~= nil
end

-- One side's crescent, its ring center on the widget's center: the right
-- arc's flat side is left of the center, the left (mirrored) arc's right of it.
local function ArtSize(art)
    if type(art) == "table" and art.width then
        return art.width, art.height, art.inset
    end
    return ARC_WIDTH, ARC_HEIGHT, CENTER_INSET
end

local function FitArc(region, frame, side, art)
    local width, height, inset = ArtSize(art)
    region:ClearAllPoints()
    region:SetSize(width, height)
    region:SetPoint(side.point, frame, "CENTER", side.sign * inset, 0)
end

local function NoMouse(region)
    for _, method in ipairs({"SetMouseClickEnabled", "SetMouseMotionEnabled"}) do
        if type(region[method]) == "function" then
            region[method](region, false)
        end
    end
    region:EnableMouse(false)
end

-- The engine shows the slot while the buff is up, drains its bar with the
-- buff's time left, and hides it the moment the buff is used, also in
-- combat, when AddOn code cannot read buffs.
-- gateAt: the stacks this layer needs (nil: shown from the first); dim: the
-- left arc's faint layer; over: the full layer above it, with no track.
local function ArcInitializer(proc, frame, side, paint, gateAt, dim, over)
    return function(button)
        NoMouse(button)
        button:SetAllPoints(frame)
        -- A layer that needs stacks: inside the game's stack gate (above).
        local holder = button
        if over then
            button:SetFrameLevel(frame:GetFrameLevel() + OVER_LEVELS)
        end
        if gateAt and type(button.SetApplicationBar) == "function" then
            local gate = CreateFrame("StatusBar", nil, button)
            gate:SetAllPoints(button)
            gate:SetMinMaxValues(0, 1)
            NoMouse(gate)
            if pcall(button.SetApplicationBar, button, gate,
                    {minApplications = gateAt, maxApplications = gateAt}) then
                holder = gate
            else
                gate:Hide()
            end
        end
        local track = holder:CreateTexture(nil, "BACKGROUND")
        track:SetVertexColor(0, 0, 0)
        track:SetAlpha(over and 0 or BACKGROUND_ALPHA)
        local bar = CreateFrame("StatusBar", nil, holder)
        bar:SetOrientation("VERTICAL")
        if dim then
            bar:SetAlpha(DIM_ALPHA)
        end
        -- The art, its size, and color (2.25.0: kept, so a new look re-skins them).
        paint(track, bar, side)
        local direction = type(Enum) == "table" and type(Enum.StatusBarTimerDirection) == "table"
            and Enum.StatusBarTimerDirection.RemainingTime or nil
        button:SetDurationBar(bar, {direction = direction})
    end
end

-- spec: addon (folder), procs (list), store() and learned() (the AddOn's live
-- tables from SanitizeProcs and SanitizeProcIDs), optional title, point,
-- art (the default for its procs; see Art above), and looks (see Looks).
-- Returns a handle, or nil when no proc matches the player's class (then no
-- frame, no events). Call it at PLAYER_LOGIN, after the AddOn's settings load.
function DyresToolkit.RegisterProcs(spec)
    if type(spec) ~= "table" or type(spec.addon) ~= "string" or not spec.addon:find("%S")
            or type(spec.procs) ~= "table" or type(spec.store) ~= "function" or type(spec.learned) ~= "function" then
        return nil
    end
    if handles[spec.addon] then
        return handles[spec.addon]
    end
    local _, class = UnitClass("player")
    local list = {}
    for _, proc in ipairs(spec.procs) do
        if ValidProc(proc) and proc.class == class then
            list[#list + 1] = proc
        end
    end
    if #list == 0 or type(spec.store()) ~= "table" then
        return nil
    end
    -- Each proc's art, read once: its own, else the spec's, else the toolkit's.
    local arts = {}
    local specArt = ValidArt(spec.art, spec.addon)
    for _, proc in ipairs(list) do
        arts[proc.key] = ValidArt(proc.art, spec.addon) or specArt or DEFAULT_ART
    end
    local looks = ValidLooks(spec.looks, spec.addon)
    -- One sound per proc for the family (Dyre, 2026-11-18: Nightfall in WTF,
    -- while Dyre's Buff Reminders has its own Nightfall chime): each proc
    -- here claims "proc:<key>" for this AddOn at PROC_OWNER_PRIORITY, so an
    -- AddOn with its own copy (DBR's Proc Chimes) checks KindOwner and steps
    -- aside. A switch turned off keeps the claim (off means off). Since
    -- 2.12.0 usable procs claim too (they have a sound), at spec.priority
    -- when given, and this AddOn draws and plays a proc only while it owns
    -- the kind (Owns, below).
    local priority = type(spec.priority) == "number" and spec.priority or DyresToolkit.PROC_OWNER_PRIORITY
    -- Usable procs sound only for an AddOn that asks (spec.usableSounds):
    -- Dyre's Shields Up 1.4 has Overpower and Revenge while Dyre's Buff
    -- Reminders 1.12 plays its own chime for them, so a sound here would be a
    -- second one. Without it, a usable proc claims nothing and stays silent.
    local usableSounds = spec.usableSounds == true
    if type(DyresToolkit.ClaimOwner) == "function" then
        for _, proc in ipairs(list) do
            if usableSounds or not IsUsableProc(proc) then
                DyresToolkit.ClaimOwner(DyresToolkit.PROC_KIND_PREFIX .. proc.key, spec.addon, priority)
            end
        end
    end

    local state = {known = {}, handles = {}, registered = {}, containers = {}, pending = false, deferred = false,
        usable = {}, usableArcs = {}, playedAt = {}, painted = {}, skinPending = false}
    local hasUsable = false
    for _, proc in ipairs(list) do
        hasUsable = hasUsable or IsUsableProc(proc)
    end
    local handle = {}

    local function Store()
        local store = spec.store()
        return type(store) == "table" and store or {}
    end

    -- Every arc and sound goes through here, so the master switch (store
    -- `enabled` false) turns them all off; each proc's own switches keep
    -- their values. Claims stay (off means off).
    local function Switch(part, key)
        local store = Store()
        if store.enabled == false then
            return false
        end
        local values = store[part]
        return type(values) == "table" and values[key] == true
    end

    function handle.Enabled()
        return Store().enabled ~= false
    end

    -- The look a proc is drawn with (2.25.0): the player's, else the proc's
    -- own, when the AddOn has it; else nil (its art).
    local function LookOf(proc)
        local chosen = Store().look
        chosen = type(chosen) == "table" and chosen[proc.key]
        return looks.byKey[chosen] or looks.byKey[proc.look]
    end

    -- A proc's art in use, and its color.
    local function ArtFor(proc)
        return LookOf(proc) or arts[proc.key]
    end

    local function ColorFor(proc, art)
        local colors = Store().color
        return ArtColor(proc, art, type(colors) == "table" and colors[proc.key] or nil)
    end

    local function PaintArc(proc, track, bar, side)
        local art = ArtFor(proc)
        local color = ColorFor(proc, art)
        FitArc(track, state.frame, side, art)
        FitArc(bar, state.frame, side, art)
        track:SetTexture(art[side.key])
        bar:SetStatusBarTexture(art[side.key])
        bar:SetStatusBarColor(color[1], color[2], color[3])
    end

    -- Paints a new arc and keeps its parts (weak keys: a frame the engine
    -- drops is forgotten), so Skin can paint them again.
    local function Painter(proc)
        return function(track, bar, side)
            local parts = state.painted[proc.key]
            if not parts then
                parts = setmetatable({}, {__mode = "k"})
                state.painted[proc.key] = parts
            end
            parts[bar] = {track = track, side = side}
            PaintArc(proc, track, bar, side)
        end
    end

    -- Each proc's arcs in its art and color now: the usable arcs (our own
    -- frame) at once, the engine's arcs out of combat only.
    local function Skin()
        for _, proc in ipairs(list) do
            local arcs = state.usableArcs[proc.key]
            if arcs then
                local art = ArtFor(proc)
                local color = ColorFor(proc, art)
                for key, texture in pairs(arcs) do
                    FitArc(texture, state.frame, SIDE_BY_KEY[key], art)
                    texture:SetTexture(art[key])
                    texture:SetVertexColor(color[1], color[2], color[3])
                end
            end
        end
        if InCombatLockdown() then
            state.skinPending = true
            return
        end
        state.skinPending = false
        for _, proc in ipairs(list) do
            for bar, part in pairs(state.painted[proc.key] or {}) do
                PaintArc(proc, part.track, bar, part.side)
            end
        end
    end

    -- Whether this AddOn owns the proc's kind (no Owners, or no owner at all:
    -- yes). Another AddOn's higher claim takes the arcs and the sound.
    local function Owns(proc)
        if type(DyresToolkit.KindOwner) ~= "function" then
            return true
        end
        local owner = DyresToolkit.KindOwner(DyresToolkit.PROC_KIND_PREFIX .. proc.key)
        return owner == nil or owner == spec.addon
    end

    -- Known (the talent or spell) and owned: the proc may show and sound.
    local function Active(proc)
        return state.known[proc.key] == true and Owns(proc)
    end

    local function Learned()
        local learned = spec.learned()
        return type(learned) == "table" and learned or {}
    end

    -- The buff IDs a proc's arcs and sound follow: its candidates the client
    -- names as the buff, then the ID read in client (never a talent).
    local function ProcIDs(proc)
        if IsUsableProc(proc) then
            return {}
        end
        local ids, seen = {}, {}
        local function Add(id)
            if not seen[id] and not IsTalent(proc, id) then
                seen[id] = true
                ids[#ids + 1] = id
            end
        end
        local buff = BuffName(proc)
        for _, id in ipairs(proc.ids) do
            if LocalName(id) == buff then
                Add(id)
            end
        end
        local learned = Learned()[proc.key]
        if type(learned) == "number" then
            Add(learned)
        end
        return ids
    end

    local function NewContainer()
        local container = DyresToolkit.CreateAuraContainer(state.frame)
        container:SetPoint("TOPLEFT", state.frame, "TOPLEFT")
        container:SetSize(1, 1)
        return container
    end

    -- Two containers per proc, one per side, for the IDs known now. A new ID
    -- (read in client) gets new containers, out of combat only; the old ones
    -- are hidden.
    local function BuildArcs()
        if not HasAuraContainer() then
            return
        end
        if InCombatLockdown() then
            state.pending = true
            return
        end
        state.pending = false
        for _, proc in ipairs(list) do
            local ids = Active(proc) and ProcIDs(proc) or {}
            local signature = table.concat(ids, ",")
            local old = state.containers[proc.key]
            if not old or old.signature ~= signature then
                for _, container in pairs(old and old.sides or {}) do
                    container:Hide()
                end
                state.containers[proc.key] = nil
                if #ids > 0 then
                    local entry = {signature = signature, sides = {}}
                    local function AddLayer(name, side, gateAt, dim, over)
                        -- A set, not a list: each layer its own table.
                        local set = {}
                        for _, id in ipairs(ids) do
                            set[id] = true
                        end
                        local container = NewContainer()
                        container:AddAuraSlot(proc.key, AURA_FILTER, {
                            candidateFilters = {includeSpellIDs = set},
                            initializeFrame = ArcInitializer(proc, state.frame, side, Painter(proc), gateAt, dim,
                                over),
                        })
                        container:SetUnit("player")
                        container:UpdateAllAuras()
                        entry.sides[name] = container
                    end
                    local fullAt = ProcFullAt(proc)
                    AddLayer("left", SIDE_BY_KEY.left, nil, fullAt ~= nil, false)
                    if fullAt then
                        AddLayer("leftFull", SIDE_BY_KEY.left, fullAt, false, true)
                    end
                    AddLayer("right", SIDE_BY_KEY.right, ProcStacks(proc), false, false)
                    state.containers[proc.key] = entry
                end
            end
        end
    end

    -- Registers each known proc's sound for its IDs, or removes them; waits
    -- out an encounter, when the game refuses aura sound changes.
    local function ApplySounds()
        if not HasAuraSounds() then
            return
        end
        if EncounterRestricted() then
            state.deferred = true
            return
        end
        state.deferred = false
        for _, id in ipairs(state.handles) do
            C_UnitAuras.RemoveAuraSound(id)
        end
        state.handles, state.registered = {}, {}
        local library = SoundLibrary()
        if not library then
            return
        end
        local sounds = Store().sounds
        sounds = type(sounds) == "table" and sounds or {}
        local triggers = type(Enum) == "table" and type(Enum.UnitAuraSoundTrigger) == "table"
            and Enum.UnitAuraSoundTrigger or {}
        local added = triggers.Added or 0
        for _, proc in ipairs(list) do
            local sound = not IsUsableProc(proc) and Active(proc) and Switch("sound", proc.key)
                and (type(sounds[proc.key]) == "string" and library.AuraSound(sounds[proc.key])
                    or type(proc.sound) == "string" and library.AuraSound(proc.sound)
                    or library.AuraSound(DyresToolkit.DEFAULT_PROC_SOUND))
            if type(sound) == "table" then
                state.registered[proc.key] = {}
                -- A stacking proc: again as a stack is added.
                local when = {added}
                if ProcStacks(proc) and type(triggers.ApplicationsIncreased) == "number" then
                    when[2] = triggers.ApplicationsIncreased
                end
                for _, id in ipairs(ProcIDs(proc)) do
                    for _, trigger in ipairs(when) do
                        local registration = C_UnitAuras.AddAuraSound(trigger, {
                            spellID = id,
                            unitToken = "player",
                            outputChannel = "master",
                            throttleSeconds = SOUND_THROTTLE,
                            soundFileName = sound.soundFileName,
                            soundFileID = sound.soundFileID,
                        })
                        if registration then
                            state.handles[#state.handles + 1] = registration
                            if trigger == added then
                                table.insert(state.registered[proc.key], id)
                            end
                        end
                    end
                end
            end
        end
    end

    -- A usable proc's two arcs: our own textures, so shown, hidden, and
    -- dimmed at once, also in combat.
    local function ShowUsable(proc)
        local arcs = state.usableArcs[proc.key]
        if not arcs then
            return
        end
        local look = Active(proc) and Switch("arc", proc.key) and state.usable[proc.key] or "off"
        for _, texture in pairs(arcs) do
            texture:SetShown(look ~= "off")
            texture:SetAlpha(look == "dim" and USABLE_DIM_ALPHA or 1)
        end
    end

    -- A usable proc's sound (2.12.0), through Dyre's Sounds: known, owned,
    -- its sound switch on, and not within USABLE_SOUND_GAP of its last. A
    -- voice sound says the spell's name in the client's language.
    local function PlayUsable(proc)
        if not usableSounds or not Active(proc) or not Switch("sound", proc.key) then
            return
        end
        local now = type(GetTime) == "function" and GetTime() or 0
        local last = state.playedAt[proc.key]
        if last and now - last < USABLE_SOUND_GAP then
            return
        end
        local library = SoundLibrary()
        if not library then
            return
        end
        local sounds = Store().sounds
        local choice = type(sounds) == "table" and type(sounds[proc.key]) == "string" and sounds[proc.key]
            or proc.sound or DyresToolkit.DEFAULT_PROC_SOUND
        local speech = LocalName(proc.usable) or proc.label
        state.playedAt[proc.key] = now
        library.Play(choice, speech, "Master")
    end

    -- Reads each known usable proc's spell by name (every rank counts): usable
    -- is "full"; short of power "dim"; else "off". A secret answer changes
    -- nothing (never compared). fromEvent: SPELL_UPDATE_USABLE (may sound).
    local function UpdateUsable(fromEvent)
        for _, proc in ipairs(list) do
            if IsUsableProc(proc) then
                local spell = proc.usable
                local name = type(C_Spell) == "table" and type(C_Spell.GetSpellName) == "function"
                    and C_Spell.GetSpellName(proc.usable)
                if type(name) == "string" and not IsSecret(name) then
                    spell = name
                end
                local usable, noPower
                if type(C_Spell) == "table" and type(C_Spell.IsSpellUsable) == "function" then
                    usable, noPower = C_Spell.IsSpellUsable(spell)
                elseif type(IsUsableSpell) == "function" then
                    usable, noPower = IsUsableSpell(spell)
                end
                if not IsSecret(usable) and not IsSecret(noPower) then
                    local before = state.usable[proc.key]
                    local now = usable == true and "full" or (noPower == true and "dim" or "off")
                    state.usable[proc.key] = now
                    -- The sound as it turns usable; never on the first read.
                    if fromEvent and now == "full" and before ~= nil and before ~= "full" then
                        PlayUsable(proc)
                    end
                end
                ShowUsable(proc)
            end
        end
    end

    -- Shows the widget while any known proc's arc is on; while unlocked, both
    -- sample arcs, full, in the first such proc's color, to place it.
    local function Refresh()
        local any, sample = false, nil
        local preview = state.preview
        local combat = InCombatLockdown()
        for _, proc in ipairs(list) do
            local on = Active(proc) and Switch("arc", proc.key)
            local entry = state.containers[proc.key]
            if combat then
                if entry then
                    state.pending = true
                end
            else
                for _, container in pairs(entry and entry.sides or {}) do
                    container:SetShown(on == true)
                end
            end
            if on then
                any = true
                sample = sample or proc
            end
            if IsUsableProc(proc) then
                ShowUsable(proc)
            end
        end
        -- A preview (ShowSample) shows its proc's arcs, also while locked.
        sample = preview or sample
        state.frame:SetShown(any or preview ~= nil)
        -- The lane takes room while an arc is on: settings, talents, and the
        -- owner only, never a buff coming and going.
        state.lane:SetActive(any)
        local unlocked = not DyresToolkit.IsLocked()
        local art = sample and ArtFor(sample)
        for key, texture in pairs(state.samples) do
            if art then
                local color = ColorFor(sample, art)
                FitArc(texture, state.frame, SIDE_BY_KEY[key], art)
                texture:SetTexture(art[key])
                texture:SetVertexColor(color[1], color[2], color[3])
            end
            texture:SetShown((unlocked or preview ~= nil) and sample ~= nil)
        end
    end

    -- Out of combat only: reads the real buff ID of each known proc whose arc
    -- or sound is on. A new one is saved, and the arcs and sound follow it.
    local function Learn()
        if InCombatLockdown() or type(C_UnitAuras) ~= "table"
                or type(C_UnitAuras.GetAuraDataBySpellName) ~= "function" then
            return
        end
        local learned, grew = spec.learned(), false
        if type(learned) ~= "table" then
            return
        end
        for _, proc in ipairs(list) do
            if not IsUsableProc(proc) and Active(proc)
                    and (Switch("arc", proc.key) or Switch("sound", proc.key)) then
                local aura = C_UnitAuras.GetAuraDataBySpellName("player", BuffName(proc), AURA_FILTER)
                -- A secret answer is never tested or indexed.
                if aura and not IsSecret(aura) and type(aura) == "table" then
                    local id = aura.spellId
                    -- The talent's passive aura has the same name: never learned.
                    if type(id) == "number" and not IsSecret(id) and not IsTalent(proc, id)
                            and learned[proc.key] ~= id then
                        learned[proc.key] = id
                        grew = true
                    end
                end
            end
        end
        if grew then
            BuildArcs()
            ApplySounds()
            Refresh()
        end
    end

    -- Talents change out of combat; a talent learned later gets its cue.
    local function CheckTalents()
        local changed = false
        for _, proc in ipairs(list) do
            local known = KnowsTalent(proc)
            if known ~= (state.known[proc.key] == true) then
                state.known[proc.key] = known
                changed = true
            end
        end
        return changed
    end

    -- After any setting change, a profile copy, or a new learned ID.
    function handle.Apply()
        BuildArcs()
        Skin()
        ApplySounds()
        UpdateUsable()
        Refresh()
        Learn()
    end

    -- Whether this character knows the proc's talent (gets its cue and rows).
    function handle.Known(key)
        return state.known[key] == true
    end

    -- Whether this AddOn's usable procs have sound (spec.usableSounds).
    function handle.UsableSounds()
        return usableSounds
    end

    -- Whether this AddOn owns the proc's kind (2.12.0), and else the owner.
    function handle.Owns(key)
        for _, proc in ipairs(list) do
            if proc.key == key then
                local owns = Owns(proc)
                local owner = not owns and DyresToolkit.KindOwner(DyresToolkit.PROC_KIND_PREFIX .. key) or nil
                return owns, owner
            end
        end
        return false, nil
    end

    -- One proc's arcs on screen (2.24.0; Dyre, 2026-12-04, for screenshots:
    -- "a /dbr show \"proc name\" command"): both sample arcs, full, in its art
    -- and color, as while unlocked but with no outline. Any proc of your
    -- class, learned or not. Out of combat only; it stays until ShowSample()
    -- with no key, another key, or combat (events only, no timer). Returns
    -- true, or false and "combat" or "unknown".
    function handle.ShowSample(key)
        if InCombatLockdown() then
            return false, "combat"
        end
        local found
        for _, proc in ipairs(list) do
            if proc.key == key then
                found = proc
            end
        end
        if key ~= nil and not found then
            return false, "unknown"
        end
        state.preview = found
        state.settingsPreview = false
        Refresh()
        return true
    end

    -- A proc's arcs on screen while the settings are open (2.25.0: a new
    -- look or color shows at once); gone when the settings close, or as
    -- ShowSample's are. Returns as ShowSample.
    function handle.PreviewLook(key)
        local ok, why = handle.ShowSample(key)
        if not ok then
            return ok, why
        end
        state.settingsPreview = true
        local panel = rawget(_G, "SettingsPanel")
        if not state.panelHooked and type(panel) == "table" and type(panel.HookScript) == "function" then
            state.panelHooked = true
            panel:HookScript("OnHide", function()
                if state.settingsPreview and state.preview then
                    handle.ShowSample()
                end
            end)
        end
        return true
    end

    -- One look's arcs on screen (2.25.0; Dyre, 2026-12-06: "make dbr show
    -- work even if I don't have a fire-proc spell"): as ShowSample, for a
    -- look no proc of yours uses. A tinted look takes color ({r, g, b}),
    -- else light blue. Returns true, or false and "combat" or "unknown".
    function handle.ShowLook(key, color)
        if InCombatLockdown() then
            return false, "combat"
        end
        if not looks.byKey[key] then
            return false, "unknown"
        end
        state.preview = {key = "look:" .. key, look = key,
            color = type(color) == "table" and color or ARC_COLOR_BY_KEY.lightblue.color}
        state.settingsPreview = false
        Refresh()
        return true
    end

    -- The AddOn's looks (2.25.0), in its order: {key, label, tint} each.
    function handle.Looks()
        local copy = {}
        for index, look in ipairs(looks.list) do
            copy[index] = {key = look.key, label = look.label, tint = look.tint}
        end
        return copy
    end

    -- The key of the look a proc is drawn with, or nil (its own art).
    function handle.Look(key)
        for _, proc in ipairs(list) do
            if proc.key == key then
                local look = LookOf(proc)
                return look and look.key or nil
            end
        end
        return nil
    end

    -- Whether a proc's art in use takes a color.
    function handle.Tinted(key)
        for _, proc in ipairs(list) do
            if proc.key == key then
                return ArtFor(proc).tint == true
            end
        end
        return false
    end

    -- The key of the proc ShowSample shows, or nil.
    function handle.Sample()
        return state.preview and state.preview.key or nil
    end

    -- The procs of this character's class, in settings order.
    function handle.List()
        local copy = {}
        for index, proc in ipairs(list) do
            copy[index] = proc
        end
        return copy
    end

    function handle.Widget()
        return state.widget
    end

    function handle.Addon()
        return spec.addon
    end

    -- The AddOn's live settings table (its store()), for the settings rows.
    function handle.Store()
        return Store()
    end

    -- The arcs back to their default place. True when there is a widget.
    function handle.ResetPosition()
        if not state.widget then
            return false
        end
        state.widget:ResetPosition()
        return true
    end

    -- Plays a proc's sound once (the settings preview); never in combat.
    function handle.Preview(key)
        local library = SoundLibrary()
        if not library or InCombatLockdown() then
            return false
        end
        local sounds = Store().sounds
        local choice = type(sounds) == "table" and sounds[key]
        if type(choice) ~= "string" then
            return false
        end
        return library.Play(choice, nil, "Master") == true
    end

    -- One debug line per proc: the talent, its buff IDs (named: a candidate
    -- the client names the buff; confirmed: read in client), arcs, sound.
    function handle.Report(report)
        if type(report) ~= "function" then
            return
        end
        local learned = Learned()
        for _, proc in ipairs(list) do
            local owner = not Owns(proc) and DyresToolkit.KindOwner(DyresToolkit.PROC_KIND_PREFIX .. proc.key)
            if owner then
                report(proc.label .. ": shown by " .. tostring(owner) .. ", not here")
            elseif IsUsableProc(proc) then
                report(proc.label .. ": spell " .. (state.known[proc.key] and "known" or "not known")
                    .. ", usable " .. (state.usable[proc.key] or "not read yet")
                    .. ", arcs " .. (Switch("arc", proc.key) and "on" or "off")
                    .. ", sound " .. (not usableSounds and "none (usable proc)"
                        or Switch("sound", proc.key) and "on" or "off"))
            else
            local parts = {}
            for _, id in ipairs(ProcIDs(proc)) do
                parts[#parts + 1] = id .. (learned[proc.key] == id and " (confirmed)" or " (named)")
            end
            local registered = state.registered[proc.key]
            report(proc.label .. ": talent " .. (state.known[proc.key] and "known" or "not known")
                .. ", buff IDs " .. (#parts > 0 and table.concat(parts, ", ") or "none yet")
                .. ", arcs " .. (state.containers[proc.key] and "ready" or "none")
                .. ", sound " .. (registered and #registered > 0 and "registered" or "off"))
            end
        end
    end

    -- For tests and debug: a usable proc's look ("full", "dim", "off", or nil
    -- before the first read) and its two arc textures.
    function handle.Usable(key)
        return state.usable[key], state.usableArcs[key]
    end

    -- For tests and debug: the widget's frame, and a proc's container on one
    -- side ("left" or "right"; "leftFull": the left arc's full layer, fullAt).
    function handle.Frame()
        return state.frame
    end

    function handle.Container(key, side)
        local entry = state.containers[key]
        return entry and entry.sides[side]
    end

    -- A plain frame in the arc ring's "procs" lane (2.30.0, ArcRing.lua): the
    -- ring is the one widget; the first time it takes the place and size the
    -- proc arcs' own widget had.
    local saved = spec.store()
    state.lane = DyresToolkit.ArcLane("procs", {adopt = {position = saved.position, scale = saved.scale}})
    state.frame = CreateFrame("Frame", nil, state.lane.frame)
    state.samples = {}
    for _, side in ipairs(SIDES) do
        local texture = state.frame:CreateTexture(nil, "ARTWORK")
        FitArc(texture, state.frame, side, DEFAULT_ART)
        texture:SetTexture(DEFAULT_ART[side.key])
        texture:Hide()
        state.samples[side.key] = texture
    end
    -- Each usable proc's arcs: full art in its own color, on our frame.
    for _, proc in ipairs(list) do
        if IsUsableProc(proc) then
            local art, arcs = ArtFor(proc), {}
            local color = ColorFor(proc, art)
            for _, side in ipairs(SIDES) do
                local texture = state.frame:CreateTexture(nil, "ARTWORK")
                FitArc(texture, state.frame, side, art)
                texture:SetTexture(art[side.key])
                texture:SetVertexColor(color[1], color[2], color[3])
                texture:Hide()
                arcs[side.key] = texture
            end
            state.usableArcs[proc.key] = arcs
        end
    end
    -- The widget holds both arcs of the largest art (2.25.0: arts may differ).
    local widgetWidth, widgetHeight = 0, 0
    local function Hold(art)
        local width, height, inset = ArtSize(art)
        widgetWidth = math.max(widgetWidth, 2 * (width - inset))
        widgetHeight = math.max(widgetHeight, height)
    end
    for _, proc in ipairs(list) do
        Hold(arts[proc.key])
    end
    for _, look in ipairs(looks.list) do
        Hold(look)
    end
    -- Before 2.30.0 this was the proc arcs' own widget (WIDGET_KEY, at
    -- spec.point or DEFAULT_PLACE); the ring took it over.
    state.frame:SetSize(widgetWidth, widgetHeight)
    state.frame:SetPoint("CENTER", state.lane.frame, "CENTER", 0, 0)
    if type(state.frame.EnableMouse) == "function" then
        state.frame:EnableMouse(false)
    end
    state.widget = DyresToolkit.ArcRingWidget()
    state.lane:OnUnlock(function() Refresh() end)
    state.frame:Hide()
    CheckTalents()

    local events = CreateFrame("Frame")
    events:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_AURA" then
            if not IsSecret(unit) and unit == "player" then
                Learn()
            end
        elseif event == "SPELLS_CHANGED" then
            if CheckTalents() then
                handle.Apply()
            end
        elseif event == "PLAYER_REGEN_DISABLED" then
            -- A fight ends a preview (ShowSample): real procs only.
            if state.preview then
                state.preview = nil
                Refresh()
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if state.ownerPending then
                state.ownerPending = false
                handle.Apply()
            end
            if state.pending then
                BuildArcs()
                Refresh()
            end
            if state.skinPending then
                Skin()
            end
            if state.deferred and not EncounterRestricted() then
                ApplySounds()
            end
            Learn()
        elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
            if state.deferred and not EncounterRestricted() then
                ApplySounds()
            end
        elseif event == "SPELL_UPDATE_USABLE" then
            UpdateUsable(true)
        end
    end)
    -- Only for an AddOn with a usable proc of this class.
    if hasUsable then
        RegisterIfValid(events, "SPELL_UPDATE_USABLE")
    end
    RegisterIfValid(events, "SPELLS_CHANGED")
    RegisterIfValid(events, "PLAYER_REGEN_ENABLED")
    RegisterIfValid(events, "PLAYER_REGEN_DISABLED")
    if type(events.RegisterUnitEvent) == "function" then
        events:RegisterUnitEvent("UNIT_AURA", "player")
    else
        RegisterIfValid(events, "UNIT_AURA")
    end
    if HasAuraSounds() then
        RegisterIfValid(events, "ADDON_RESTRICTION_STATE_CHANGED")
    end
    -- Another AddOn may claim a kind later (its own PLAYER_LOGIN): the arcs
    -- and sounds follow the owner, out of combat (in combat, after it).
    if type(DyresToolkit.OnOwnerChanged) == "function" then
        for _, proc in ipairs(list) do
            DyresToolkit.OnOwnerChanged(DyresToolkit.PROC_KIND_PREFIX .. proc.key, function()
                if InCombatLockdown() then
                    state.ownerPending = true
                else
                    handle.Apply()
                end
            end)
        end
    end
    handles[spec.addon] = handle
    handle.Apply()
    return handle
end

-- Settings rows for a handle, on the AddOn's own page: a section header
-- (opts.header, default "Procs") shown while any proc's talent is known;
-- per proc an arc switch, a sound switch, and its sound (Dyre's Sounds' aura
-- sounds) under the sound switch, each shown only while its talent is known;
-- then the arcs' size and Reset size, when a talent is known as the page is
-- built (the toolkit's slider rows take no shown predicate). Without the
-- settings API, nothing. Returns the rows by proc key, else nil.
local REQUIRED_SETTINGS = {"RegisterProxySetting", "CreateCheckbox", "CreateDropdown"}

local function HasSettingsAPI()
    if type(Settings) ~= "table" or type(Settings.VarType) ~= "table" then
        return false
    end
    for _, name in ipairs(REQUIRED_SETTINGS) do
        if type(Settings[name]) ~= "function" then
            return false
        end
    end
    return true
end

-- The master switch's variable: DYRE_<ADDON>_PROCS_ENABLED, mapped by a
-- settings section's ctx.variable on a host page.
local function MasterVariable(addon, map)
    local name = ("DYRE_" .. addon .. "_PROCS_ENABLED"):upper():gsub("[^%w_]", "_")
    return type(map) == "function" and map(name) or name
end

-- The master switch (2.17.0; Dyre, 2026-11-27: "Add the Procs master
-- switch"): one checkbox that turns every proc's arcs and sounds off and
-- on; each proc's own switches keep their values. opts: label (default
-- "Enable"), tooltip, variable (a settings section's ctx.variable). Gives
-- the initializer, or nil. AddProcSettings' rows are greyed while it is off
-- and check again at once when it changes (they watch its variable).
function DyresToolkit.AddProcMasterSetting(category, layout, handle, opts)
    if not HasSettingsAPI() or type(category) ~= "table" or type(handle) ~= "table"
            or type(handle.Store) ~= "function" or type(handle.Addon) ~= "function" then
        return nil
    end
    opts = type(opts) == "table" and opts or {}
    local setting = Settings.RegisterProxySetting(category, MasterVariable(handle.Addon(), opts.variable),
        Settings.VarType.Boolean, opts.label or "Enable", true,
        function() return handle.Store().enabled ~= false end,
        function(value)
            handle.Store().enabled = value == true
            handle.Apply()
        end)
    return Settings.CreateCheckbox(category, setting, opts.tooltip
        or "Shows an arc and plays a chime when a proc makes an important spell or ability ready.")
end

function DyresToolkit.AddProcSettings(category, layout, handle, opts)
    if not HasSettingsAPI() or type(category) ~= "table" or type(handle) ~= "table"
            or type(handle.List) ~= "function" then
        return nil
    end
    opts = type(opts) == "table" and opts or {}
    local list = handle.List()
    -- 2.17.0: opts.keys, a list of proc keys, keeps only those (a settings
    -- section on a host page: Warlock Tools Forever's {"nightfall"}).
    if type(opts.keys) == "table" then
        local wanted, kept = {}, {}
        for _, key in ipairs(opts.keys) do
            wanted[key] = true
        end
        for _, proc in ipairs(list) do
            if wanted[proc.key] then
                kept[#kept + 1] = proc
            end
        end
        list = kept
    end
    if #list == 0 then
        return nil
    end
    local addon = handle.Addon()
    local function AnyKnown()
        for _, proc in ipairs(list) do
            if handle.Known(proc.key) then
                return true
            end
        end
        return false
    end
    -- 2.17.0: opts.variable maps each variable (a settings section's
    -- ctx.variable on a host page; Blizzard refuses a variable twice).
    local function Variable(proc, part)
        local name = ("DYRE_" .. addon .. "_PROC_" .. proc.key .. "_" .. part):upper():gsub("[^%w_]", "_")
        return type(opts.variable) == "function" and opts.variable(name) or name
    end
    local function Store()
        return handle.Store()
    end
    local rows = {}
    -- 2.17.0: opts.header false draws no header (the AddOn draws its own);
    -- opts.master = {label, tooltip} puts the master switch
    -- (AddProcMasterSetting, with opts.variable) right under the header.
    if opts.header ~= false and type(layout) == "table" and type(layout.AddInitializer) == "function"
            and type(CreateSettingsListSectionHeaderInitializer) == "function" then
        -- 2.17.0 (Dyre, 2026-11-27: "I expect to see every setting available
        -- for warlocks, but only enabled if I have it. Not a generic
        -- banner"): every proc of the class is listed, greyed until known.
        local header = CreateSettingsListSectionHeaderInitializer(opts.header or "Procs")
        layout:AddInitializer(header)
        rows.header = header
    end
    if type(opts.master) == "table" then
        rows.master = DyresToolkit.AddProcMasterSetting(category, layout, handle,
            {label = opts.master.label, tooltip = opts.master.tooltip, variable = opts.variable})
    end
    -- 2.12.0: a proc another AddOn owns keeps its rows, greyed, naming it.
    local function OwnedHere(proc)
        if type(handle.Owns) ~= "function" then
            return true
        end
        return (handle.Owns(proc.key))
    end
    local function OwnerNote(proc)
        if OwnedHere(proc) then
            return ""
        end
        local _, owner = handle.Owns(proc.key)
        local title = owner
        if type(DyresToolkit.AddOns) == "function" then
            for _, info in ipairs(DyresToolkit.AddOns()) do
                if type(info) == "table" and info.addon == owner and type(info.title) == "string" then
                    title = info.title
                end
            end
        end
        return " Shown by " .. tostring(title) .. " now, so this setting does nothing here."
    end
    local watch = {MasterVariable(addon, opts.variable)}
    for _, name in ipairs(type(opts.watch) == "table" and opts.watch or {opts.watch}) do
        watch[#watch + 1] = name
    end
    local function Greyed(initializer, proc)
        DyresToolkit.WatchSettings(initializer, watch)
        if type(initializer) == "table" and type(initializer.AddModifyPredicate) == "function" then
            -- 2.17.0: opts.modify, e.g. the owner's Proc switch, greys every
            -- row while it gives false; so does the engine's master switch.
            initializer:AddModifyPredicate(function()
                return handle.Known(proc.key) and OwnedHere(proc) and handle.Enabled()
                    and (type(opts.modify) ~= "function" or opts.modify() ~= false)
            end)
        end
        return initializer
    end
    local function Defaults(proc, part)
        if part == "sound" then
            return DyresToolkit.ProcSoundDefault(proc)
        end
        return DyresToolkit.ProcArcDefault(proc)
    end
    -- Greyed until known: the tooltip says why (the one second sentence a
    -- player needs).
    local function NotLearned(proc)
        return handle.Known(proc.key) and "" or (" Greyed out: you have not learned " .. proc.label .. " yet.")
    end
    local function Tooltip(proc, tooltip)
        return function()
            return tooltip .. NotLearned(proc) .. (type(handle.Owns) == "function" and OwnerNote(proc) or "")
        end
    end
    local function FlagSetting(proc, part, name)
        return Settings.RegisterProxySetting(category, Variable(proc, part), Settings.VarType.Boolean,
            name, Defaults(proc, part),
            function()
                local values = Store()[part]
                return type(values) == "table" and values[proc.key] == true
            end,
            function(value)
                local store = Store()
                store[part] = type(store[part]) == "table" and store[part] or {}
                store[part][proc.key] = value == true
                handle.Apply()
            end)
    end
    local function Flag(proc, part, name, tooltip)
        return Greyed(Settings.CreateCheckbox(category, FlagSetting(proc, part, name), Tooltip(proc, tooltip)), proc)
    end
    -- 2.25.0 (Dyre, 2026-12-06: "Yes, send both", from the Lead: one row per
    -- proc sound): the sound switch and its sound on one row, Blizzard's
    -- checkbox-and-dropdown control with Dyre's Sounds' nested menu
    -- (SetupCheckboxMenu), as Dyre's Buff Reminders' chimes; else two rows,
    -- the sound under its switch. Same variables and saved keys either way.
    local function OneRow(library)
        return type(CreateSettingsCheckboxDropdownInitializer) == "function" and type(layout) == "table"
            and type(layout.AddInitializer) == "function" and type(library) == "table"
            and type(library.SetupCheckboxMenu) == "function"
    end
    -- 2.25.0: a Look menu and a Color menu under each arc switch, when the
    -- AddOn has two or more looks. Color is greyed while the look keeps its
    -- own colors. A change shows the proc's arcs while the settings are open.
    local lookList = type(handle.Looks) == "function" and handle.Looks() or {}
    local canMenu = type(Settings.CreateControlTextContainer) == "function"
    local function LookRows(proc, arcRow)
        if #lookList < 2 or not canMenu then
            return nil, nil
        end
        local function Changed()
            handle.Apply()
            if type(handle.PreviewLook) == "function" then
                handle.PreviewLook(proc.key)
            end
        end
        local function Under(row)
            if type(row) == "table" and type(row.SetParentInitializer) == "function" then
                row:SetParentInitializer(arcRow, function()
                    local values = Store().arc
                    return type(values) == "table" and values[proc.key] == true
                end)
            end
            return row
        end
        local lookVariable = Variable(proc, "look")
        local lookSetting = Settings.RegisterProxySetting(category, lookVariable,
            Settings.VarType.String or "string", "Look", handle.Look(proc.key) or lookList[1].key,
            function()
                return handle.Look(proc.key) or lookList[1].key
            end,
            function(value)
                local store = Store()
                store.look = type(store.look) == "table" and store.look or {}
                store.look[proc.key] = type(value) == "string" and value:find("^[%w_]+$") and value or nil
                Changed()
            end)
        local function LookChoices()
            local container = Settings.CreateControlTextContainer()
            for _, look in ipairs(lookList) do
                container:Add(look.key, look.label)
            end
            return container:GetData()
        end
        local look = Under(Greyed(Settings.CreateDropdown(category, lookSetting, LookChoices,
            "How " .. proc.label .. "'s arcs look."), proc))
        local colorSetting = Settings.RegisterProxySetting(category, Variable(proc, "color"),
            Settings.VarType.String or "string", "Color", OWN_COLOR,
            function()
                local colors = Store().color
                return type(colors) == "table" and colors[proc.key] or OWN_COLOR
            end,
            function(value)
                local store = Store()
                store.color = type(store.color) == "table" and store.color or {}
                store.color[proc.key] = ARC_COLOR_BY_KEY[value] and value or nil
                Changed()
            end)
        local function ColorChoices()
            local container = Settings.CreateControlTextContainer()
            container:Add(OWN_COLOR, "Its own color")
            for _, entry in ipairs(DyresToolkit.PROC_ARC_COLORS) do
                container:Add(entry.key, entry.label)
            end
            return container:GetData()
        end
        local function ColorTooltip()
            if handle.Tinted(proc.key) then
                return "The color of " .. proc.label .. "'s arcs."
            end
            return "The color of " .. proc.label .. "'s arcs. Greyed out: this look keeps its own colors."
        end
        local color = Under(Greyed(Settings.CreateDropdown(category, colorSetting, ColorChoices, ColorTooltip), proc))
        DyresToolkit.WatchSettings(color, {lookVariable})
        if type(color) == "table" and type(color.AddModifyPredicate) == "function" then
            color:AddModifyPredicate(function()
                return handle.Tinted(proc.key)
            end)
        end
        return look, color
    end
    for _, proc in ipairs(list) do
        local extra = type(proc.tooltip) == "string" and proc.tooltip ~= "" and (" " .. proc.tooltip) or ""
        local usable = IsUsableProc(proc)
        -- An aura proc's sound is an aura sound (a file); a usable proc's is
        -- played by the engine, so any sound (2.12.0).
        local filter = not usable and "aura" or nil
        local function Choices()
            local library = SoundLibrary()
            return library and library.Choices(filter)() or {}
        end
        local arc, sound, pending
        local silent = usable and not (type(handle.UsableSounds) == "function" and handle.UsableSounds())
        if silent then
            -- A usable proc without usableSounds: the arc switch only.
            local only = Flag(proc, "arc", proc.label .. " arc",
                "An arc on each side of you while " .. proc.label .. " can be used." .. extra)
            local look, color = LookRows(proc, only)
            rows[proc.key] = {arc = only, look = look, color = color}
        else
            local when = usable and " can be used." or " procs."
            arc = Flag(proc, "arc", proc.label .. " arc",
                "An arc on each side of you while " .. proc.label .. (usable and " can be used." or " is up.") .. extra)
            pending = {LookRows(proc, arc)}
            local soundSetting = FlagSetting(proc, "sound", proc.label .. " sound")
            local soundTooltip = Tooltip(proc, "Plays a sound when " .. proc.label .. when .. extra)
            local choice = Settings.RegisterProxySetting(category, Variable(proc, "sound_choice"),
                Settings.VarType.String or "string", "Sound", proc.sound or DyresToolkit.DEFAULT_PROC_SOUND,
                function()
                    local sounds = Store().sounds
                    return type(sounds) == "table" and sounds[proc.key] or proc.sound
                end,
                function(value)
                    local store = Store()
                    store.sounds = type(store.sounds) == "table" and store.sounds or {}
                    if usable then
                        store.sounds[proc.key] = DyresToolkit.SanitizeUsableProcSound(value, proc.sound)
                    else
                        store.sounds[proc.key] = DyresToolkit.SanitizeProcSound(value, proc.sound)
                    end
                    handle.Apply()
                    handle.Preview(proc.key)
                end)
            local choiceTooltip = "The sound to play when " .. proc.label .. when .. extra
            local library = SoundLibrary()
            local dropdown
            if OneRow(library) then
                sound = CreateSettingsCheckboxDropdownInitializer(soundSetting, proc.label .. " sound", soundTooltip,
                    choice, Choices, "Sound", choiceTooltip)
                layout:AddInitializer(sound)
                library.SetupCheckboxMenu(sound, filter)
                Greyed(sound, proc)
                dropdown = sound
            else
                sound = Greyed(Settings.CreateCheckbox(category, soundSetting, soundTooltip), proc)
                dropdown = Greyed(Settings.CreateDropdown(category, choice, Choices, choiceTooltip), proc)
                if library then
                    library.SetupMenu(dropdown, filter)
                end
                if type(dropdown) == "table" and type(dropdown.SetParentInitializer) == "function" then
                    dropdown:SetParentInitializer(sound, function()
                        local values = Store().sound
                        return type(values) == "table" and values[proc.key] == true
                    end)
                end
            end
            rows[proc.key] = {arc = arc, look = pending[1], color = pending[2], sound = sound, choice = dropdown}
        end
    end
    -- The arc ring's size (2.30.0): one size for every arc around you.
    DyresToolkit.AddArcRingSettings(category, layout, {
        owner = addon .. "_PROCS",
        variable = opts.variable,
        modify = function()
            return AnyKnown() and handle.Enabled() and (type(opts.modify) ~= "function" or opts.modify() ~= false)
        end,
        watch = watch,
    })
    return rows
end

