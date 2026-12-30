local Palette = {}
local ParticleEmitter = include("palette_scripts.particle_emitter")
local PaletteOverLifetime = include("palette_scripts.palette_over_lifetime")
local PaletteGradient = include("palette_scripts.palette_gradient")
local PaletteUtils = include("palette_scripts.palette_utils")

local initialized = false

-- Only available on a dev-branches of REPENTOGON (Project Babylon).
-- TODO: REMOVE ME WHEN PUBLICLY AVAILABLE.
---@diagnostic disable-next-line: undefined-field
local hasPreRoomRenderEntities = ModCallbacks.MC_PRE_ROOM_RENDER_ENTITIES ~= nil

---@type ParticleEmitter[]
local emitters = {}

-- In flooded rooms, `MC_PRE_ROOM_RENDER_ENTITIES` is only called for
-- `RenderMode.RENDER_WATER_ABOVE`, and for `MC_PRE_BACKDROP_RENDER_WALLS`, it's called for both
-- `RenderMode.RENDER_WATER_ABOVE` and `RenderMode.RENDER_WATER_REFRACT`. Because of this, we need
-- to account for it so particles don't render twice.
--
-- If it's `RenderMode.RENDER_NORMAL`, then it should be safe to render.
local function canRender()
    local room = Game():GetRoom()
    local renderMode = room:GetRenderMode()
    return renderMode == RenderMode.RENDER_NORMAL
        or (room:HasWater() and renderMode == RenderMode.RENDER_WATER_ABOVE)
end

local function onPreRoomRenderEntities()
    if not canRender() then
        return
    end

    for _, particleEmitter in ipairs(emitters) do
        particleEmitter:_OnPreRoomEntitiesRender()
    end
end

local function onPostRoomRenderEntities()
    if not canRender() then
        return
    end

    for _, particleEmitter in ipairs(emitters) do
        particleEmitter:_OnPostRoomEntitiesRender(not hasPreRoomRenderEntities)
    end
end

local function onPreBackdropRenderWalls()
    if not canRender() then
        return
    end

    for _, particleEmitter in ipairs(emitters) do
        particleEmitter:_OnPreBackdropRenderWalls()
    end
end

---@param emitter ParticleEmitter
local function unregisterEmitter(emitter)
    for i, registeredEmitter in ipairs(emitters) do
        if registeredEmitter == emitter then
            table.remove(emitters, i)
            return
        end
    end
end

local function checkForPendingDestroyedParticles()
    -- Backwards, since Destroy() calls table.remove on `emitters`.
    for i = #emitters, 1, -1 do
        local emitter = emitters[i]
        if emitter:IsPendingDestroy() then
            emitter:Destroy()
        end
    end
end

local function onPostUpdate()
    for _, particleEmitter in ipairs(emitters) do
        if
            particleEmitter.RenderMode == "AboveEntities"
            or particleEmitter.RenderMode == "BehindEntities"
            or particleEmitter.RenderMode == "Floor"
            or particleEmitter.RenderMode == "AboveHUD"
        then
            particleEmitter:Update()
        end
    end
    checkForPendingDestroyedParticles()
end

local function onPostPauseScreenRender()
    for _, particleEmitter in ipairs(emitters) do
        particleEmitter:_OnPostPauseScreenRender()
    end
    checkForPendingDestroyedParticles()
end

local function onPostRender()
    for _, particleEmitter in ipairs(emitters) do
        particleEmitter:_OnPostRender()
    end
    checkForPendingDestroyedParticles()
end

local function onMainMenuRender()
    for _, particleEmitter in ipairs(emitters) do
        particleEmitter:_OnMainMenuRender()
    end
    checkForPendingDestroyedParticles()
end

local function destroyNonPersistentEmitters()
    -- We loop through the emitters backwards since calling :Destroy() on one will cause the
    -- `emitters` table to shift due to a call to `table.remove`.
    for i = #emitters, 1, -1 do
        local emitter = emitters[i]
        if not emitter.PersistAcrossRooms then
            emitter:Destroy()
        end
    end
end

--- Initializes Palette using the provided `mod`. Errors if Palette has already been registered.
---@param mod ModReference
function Palette:Init(mod)
    assert(not initialized, "Palette has already been initialized")

    initialized = true

    mod:AddCallback(ModCallbacks.MC_PRE_BACKDROP_RENDER_WALLS, onPreBackdropRenderWalls)
    mod:AddCallback(ModCallbacks.MC_POST_ROOM_RENDER_ENTITIES, onPostRoomRenderEntities)
    mod:AddCallback(ModCallbacks.MC_POST_PAUSE_SCREEN_RENDER, onPostPauseScreenRender)
    mod:AddCallback(ModCallbacks.MC_POST_RENDER, onPostRender)
    mod:AddCallback(ModCallbacks.MC_MAIN_MENU_RENDER, onMainMenuRender)
    mod:AddCallback(ModCallbacks.MC_POST_UPDATE, onPostUpdate)
    mod:AddCallback(ModCallbacks.MC_PRE_NEW_ROOM, destroyNonPersistentEmitters)
    mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, destroyNonPersistentEmitters)


    if hasPreRoomRenderEntities then
        ---@diagnostic disable-next-line: undefined-field
        mod:AddCallback(ModCallbacks.MC_PRE_ROOM_RENDER_ENTITIES, onPreRoomRenderEntities)
    end
end

--- Creates a new `ParticleEmitter`.
---@param texture string | Image The texture used for the emitted particles. It must either be a path pointing to a `.png` file with a bit-depth of 32, or a repentogon Image object. In the case of the former, invalid file paths will cause an error.
---@param position Vector | nil Optional. The starting position of the emitter. Default is (0, 0)
---@return ParticleEmitter
function Palette:CreateParticleEmitter(texture, position)
    assert(initialized, "Palette must be initialized first before calling `CreateParticleEmitter`")

    if not position then
        position = Vector.Zero
    else
        position = Vector(position.X, position.Y)
    end

    ---@cast position Vector

    local image = texture
    if type(texture) == "string" then
        image = Renderer.LoadImage(texture)
    end

    ---@cast image Image

    local sourceQuad = SourceQuad.NewFromRectangle(Vector.Zero, image:GetWidth(), image:GetHeight())

    ---@type ForceOverLifetime
    local forceOverLifetime = PaletteOverLifetime.New(Vector.Zero)
    forceOverLifetime.Space = "Local"

    local frameOverTime = PaletteOverLifetime.New(0)
    frameOverTime.Keys[2].Value = 1
    frameOverTime.KeysMin[2].Value = 1
    frameOverTime.KeysMax[2].Value = 1

    ---@type ParticleEmitter
    local ParticleEmitterInstance = {
        IsWorldSpace = true,
        Position = position,
        MaxParticles = 100,
        Lifetime = 60,
        ParticleRate = 5,
        StartColor = KColor.White,
        ColorOverLifetime = {
            Enabled = false,
            CurveMode = "Single",
            Mode = "Blend",
            Gradient = PaletteGradient:New(),
            GradientMin = PaletteGradient:New(),
            GradientMax = PaletteGradient:New()
        },
        VelocityOverLifetime = {
            Enabled = false,
            Space = "Local",
            LinearVelocity = Vector.Zero,
            OrbitalVelocity = 0,
            OrbitalOffset = Vector.Zero,
            Radial = 0,
            SpeedModifier = 1,
        },
        Orientation = 0,
        StartSpeed = 2,
        StartDirection = Vector(0, -1),
        StartScale = Vector.One,
        Pivot = Vector(0.5, 0.5),
        StartRotation = 0,
        PersistAcrossRooms = false,
        DirectionSpread = 0,
        ScaleOverLifetime = PaletteOverLifetime.New(Vector.One),
        RotationOverLifetime = PaletteOverLifetime.New(0),
        Shape = {
            Type = "Point",
            Radius = 40,
            RadiusThickness = 1,
            Arc = 360,
            Size = Vector.One,
            DirectionMode = "Default",
            EmitFrom = "Area",
            Vertices = {
                Vector(-50, 30),
                Vector(50, 30),
                Vector(0, -60)
            },
            Points = {
                Vector(-50, 0),
                Vector(0, -50),
                Vector(50, 0)
            },
            CurveResolution = 67,
            Length = 120,
            Sides = 3,
            Scale = Vector.One,
            Closed = false,
            InnerRadiusRatio = 0.5,

            _BezierCache = {
                Lookup = {},
                OriginalPoints = {},
                Scale = Vector(0, 0),
                ScaledPoints = {},
                Resolution = 0,
                TotalLength = 0,
            },
            _PolylineCache = {
                Lookup = {},
                OriginalPoints = {},
                Scale = Vector(0, 0),
                ScaledPoints = {},
                Closed = false,
                TotalLength = 0,
            },
        },
        RenderMode = "AboveEntities",
        Shader = nil,
        ShaderParams = {},
        GravityModifier = 0,
        ForceOverLifetime = forceOverLifetime,
        LimitVelocityOverLifetime = {
            Enabled = false,
            Drag = 0,
            MaxSpeed = math.huge,
            Dampen = 0.5
        },
        Duration = 150,
        Looping = true,
        Bursts = {},
        StartDelay = 0,
        DestroyOnFinish = false,
        InheritVelocity = {
            Enabled = false,
            Mode = "Initial",
            Multiplier = 1
        },
        RateOverDistance = 0,
        Noise = {
            Enabled = false,
            Strength = 1,
            ScrollSpeed = 0,
            Damping = false,
            Frequency = 0.02,
            PositionAmount = 1,
            RotationAmount = 0,
            ScaleAmount = 0,
        },
        SpriteSheet = {
            Enabled = false,
            Columns = 1,
            Rows = 1,
            AnimationType = "WholeSheet",
            RowMode = "Random",
            Row = 0,
            StartFrame = 0,
            Cycles = 1,
            FrameOverTime = frameOverTime,
        },
        AlignToVelocity = {
            Enabled = false,
            Offset = 0,
            LengthScale = 1,
            SpeedScale = 0,
        },
        ScaleBySpeed = {
            Enabled = false,
            SpeedRange = { Min = 0, Max = 10 },
            Scale = PaletteOverLifetime.New(Vector.One)
        },
        RotationBySpeed = {
            Enabled = false,
            SpeedRange = { Min = 0, Max = 10 },
            Rotation = PaletteOverLifetime.New(0)
        },
        ColorBySpeed = {
            Enabled = false,
            Mode = "Blend",
            SpeedRange = { Min = 0, Max = 10 },
            Gradient = PaletteGradient:New()
        },
        BlendMode = nil,

        _DistanceAccumulator = 0,
        _DelayElapsed = 0,
        _UpdateAccumilator = 0,
        _IsDestroyed = false,
        _EmissionAccumulator = 0,
        _IsEmitting = true,
        _Particles = {},
        _ParticlePool = {},
        _RenderImage = image,
        _EmitterSourceQuad = sourceQuad,
        _DestroyFun = unregisterEmitter,
        _EntityFollowOffset = Vector.Zero,
        _IsPaused = false,
        _IsFinished = false,
        _EmitterTime = 0,
        _BurstCycles = {},
        _PendingDestroy = false,
        _Velocity = Vector.Zero,

        -- We're not initializing this to `position` since people may immediately call
        -- `FollowEntity`, which would cause a huge position jump.
        _LastPosition = nil,

        _NoiseTime = 0,
        _SheetColumns = 0,
        _SheetRows = 0,
        _SheetQuads = {},
        _SubEmitters = {},
        _ParentEmitter = nil,

        _IsAfterimageEmitter = false
    }

    local ParticleEmitterMT = setmetatable(ParticleEmitterInstance, ParticleEmitter)

    ---@cast ParticleEmitterMT ParticleEmitter
    table.insert(emitters, ParticleEmitterMT)

    return ParticleEmitterMT
end

--- Creates a new `ParticleEmitter` by duplicating an existing one.
--- Some of the copy's fields are reset to their default state.
---@param emitter ParticleEmitter
---@return ParticleEmitter
function Palette:CopyEmitter(emitter)
    assert(initialized, "Palette must be initialized first before calling `CopyEmitter`")

    local copy = PaletteUtils.DeepCopy(emitter)

    copy._DistanceAccumulator = 0
    copy._DelayElapsed = 0
    copy._UpdateAccumilator = 0
    copy._IsDestroyed = false
    copy._EmissionAccumulator = 0
    copy._Particles = {}
    copy._ParticlePool = {}

    copy._IsFinished = false
    copy._EmitterTime = 0
    copy._BurstCycles = {}
    copy._PendingDestroy = false
    copy._Velocity = Vector.Zero
    copy._LastPosition = nil

    copy._NoiseTime = 0
    copy._SheetQuads = {}
    copy._SubEmitters = {}


    setmetatable(copy, ParticleEmitter)
    table.insert(emitters, copy)

    return copy
end

-- Creates a special `ParticleEmitter` that follows unique rules, for the purpose of creating afterimages of an entity.
-- Both parameters can be changed later by calling `FollowEntity` on this emitter.
---@param entity Entity Entity which we want to make afterimages for.
---@param pivotOffset Vector? Offset to be added to the afterimage's pivot position (In world coords system). Scales automatically with the SpriteScale of the target entity.
---@return ParticleEmitter
function Palette:CreateEntityAfterimageEmitter(entity, pivotOffset)
    assert(initialized, "Palette must be initialized first before calling `CreateEntityAfterimageEmitter`")

    local image = Renderer.CreateImage(Isaac.GetScreenWidth(), Isaac.GetScreenHeight(), "AfterimageCanvas")
    local emitter = Palette:CreateParticleEmitter(image)

    --this is just used to have a reference to an entity. The position is actually overriden to be (0, 0) at all times
    emitter:FollowEntity(entity, pivotOffset)

    emitter.RenderMode = "BehindEntities"

    --shut the hell up
    emitter._IsAfterimageEmitter = true

    return emitter
end

-- Creates a subemitter used by the AfterimageEmitter to spawn afterimages.
---@param emitter ParticleEmitter
---@return ParticleEmitter
local function _CreateAfterimageSubEmitter(emitter)
    assert(emitter._IsAfterimageEmitter, "Emitter must be an Afterimage Emitter!")

    local ent = emitter:GetFollowingEntity()
    local img = PaletteUtils.RenderEntityToImage(ent)

    -- local subEmitter = Palette:CreateParticleEmitter(img, emitter.Position)
    local subEmitter = Palette:CopyEmitter(emitter)

    subEmitter._IsAfterimageEmitter = false
    subEmitter._RenderImage = img
    subEmitter.PersistAcrossRooms = false
    subEmitter.MaxParticles = 1

    return subEmitter
end

--This is so ass but I cannot find another way to beat the recursive include problem
---@param emitter ParticleEmitter
ParticleEmitter._CreateAfterimageSubEmitter = function (emitter)
    return _CreateAfterimageSubEmitter(emitter)
end

return Palette
