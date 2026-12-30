local GAME_FRAMES_PER_SECOND = 30

local PaletteUtils = include("palette_scripts.palette_utils")
local PaletteGradient = include("palette_scripts.palette_gradient")
local PaletteShape = include("palette_scripts.palette_shape")
local PaletteNoise = include("palette_scripts.palette_noise")

---@class ParticleEmitter This class defines a `ParticleEmitter`, which is responsible for creating particles and managing them.
---@field IsWorldSpace boolean Whether the emitted particles are rendered on the world space or directly onto your screen. Default: True
---@field Position Vector The position of the emitter. This is where all spawned particles originate from. Default: (0, 0)
---@field MaxParticles integer The maximum amount of particles that can be active at a given time. Default: 100
---@field Lifetime PaletteMinMaxInteger | number How many frames a particle exists until it's destroyed. Default: 60
---@field ParticleRate number How many particles are emitted over the course of one second. Default: 5
---@field ColorOverLifetime PaletteColorOverLifetime Attributes relating to how the particles change color over its lifespan.
---@field StartColor PaletteMinMaxKColor | KColor The initial color for spawned particles. If `ColorOverLifetime.Enabled` is set to `true`, the gradient is multiplied by this.
---@field VelocityOverLifetime PaletteVelocityOverLifetime Dictates how particles move over its lifespan.
---@field StartSpeed PaletteMinMaxFloat | number The initial speed of the particle when spawned. Default: 2
---@field StartDirection Vector The default direction of the particle. Default: (0, -1)
---@field StartRotation number | PaletteMinMaxFloat The initial rotation for each particle. Default: 0
---@field Orientation number The emitter's rotation, in degrees. This is solely used to handle how particles move out from the emitter as opposed to changing the rotation of the particle's sprite. To change the sprite's actual rotation, use `StartRotation`. Default: 0
---@field StartScale Vector | PaletteMinMaxVector The initial scale of spawned particles. Default: (1, 1)
---@field PersistAcrossRooms boolean If true, the particle emitter is not destroyed when entering a new room or exiting the urn. Default: false
---@field DirectionSpread number How spread out the spawned particles are relative to `StartDirection`. Default: 0
---@field ScaleOverLifetime PaletteOverLifetime Attributes relating to how particles change size over their lifespan.
---@field RotationOverLifetime PaletteOverLifetime Attributes relating to how particles change rotation over their lifespan.
---@field Shape PaletteShapeConfig A module that configures its own shape, affecting the particle's spawn positions and velocity.
---@field RenderMode PaletteRenderMode  Determines how particles are rendered onto the screen. Default: "AboveEntities"
---@field Shader Shader? Optional. The shader used for the particles spawned. Default: nil.
---@field ShaderParams table<string, number|number[]> The parameters to pass to the Shader defined in `ParticleEmitter.Shader`.
---@field GravityModifier number | PaletteMinMaxFloat The particle's gravity velocity. It is added to the particle's `Velocity.Y` every update. Default: 0
---@field ForceOverLifetime ForceOverLifetime The acceleration curve added to `Velocity` every frame.
---@field LimitVelocityOverLifetime LimitVelocityOverLifetime Defines how the particle's velocity behaves as it reaches its speed cap.
---@field Duration number How long one emmission cycle lasts, in frames. When it's reached, the emitter restarts if `Looping` is true. Otherwise, the particle emitter stops continuously emitting particles. Burst times defined in `ParticleEmitter.Bursts` are measured within this cycle. Default: 150
---@field Looping boolean Whether the particle emitter starts a new cycle after it continuously emits for `Duration` frames. If false, `ParticleEmitter:Play()` or `ParticleEmitter:Stop()` must be called so the particle emitter restarts its continuous emission. Default: true
---@field Bursts PaletteBurst[] An array that defines the bursts of particles spawned at set time intervals within `ParticleEmitter.Duration`. Default: {}
---@field StartDelay integer The number of frames the emitter waits before it starts emitting.
---@field DestroyOnFinish boolean If true, the Particle Emitter is destroyed once it reached the end of its duration and all particles has despawned if `ParticleEmitter.Looping` is set to false. Default: false
---@field InheritVelocity InheritVelocity Determines how the particle's velocity is affected by the emitter's own velocity.
---@field RateOverDistance number How many particles are spawned per-pixel when the emitter moves. Default: 0
---@field Noise Noise If enabled, allows particle movement to have organic turbulence and swirling for their velocity, rotation, and size.
---@field SpriteSheet SpriteSheet If enabled, the emitter's texture is split into a grid of frames and the particle plays over them throughout its lifetime.
---@field AlignToVelocity AlignToVelocity If enabled, each particle rotates to face the direction it travels in and to stretch based on its speed.
---@field ScaleBySpeed ScaleBySpeed If enabled, determines how a particle's scale changes based on its speed.
---@field RotationBySpeed RotationBySpeed If enabled, determines how a particle's angular velocity changes based on its speed.
---@field ColorBySpeed ColorBySpeed If enabled, determines how a particle's color changes based on its speed.
---@field BlendMode BlendMode? The BlendMode to use for the particles rendered. Default: nil
---@field Pivot Vector The particle's pivot point. (0, 0) is the top-left corner and (1, 1) is the bottom-right one. Default: (0.5, 0.5)
---@field private _PendingDestroy boolean
---@field private _IsEmitting boolean Determines whether particles are being continuously emitted. Note that `ParticleEmitter:Emit` will still work even with this set to false.
---@field private _RenderImage Image
---@field private _UpdateAccumilator number Because some render callbacks might need to handle particle logic, we use this to stay at a consistent 30 updates per second.
---@field private _Particles Particle[]
---@field private _ParticlePool Particle[]
---@field private _EmitterSourceQuad SourceQuad
---@field private _EmissionAccumulator number
---@field private _IsDestroyed boolean
---@field private _DestroyFun fun(self: ParticleEmitter)
---@field private _FollowingEntity Entity?
---@field private _EntityFollowOffset Vector
---@field private _IsPaused boolean
---@field private _EmitterTime integer
---@field private _IsFinished boolean
---@field private _DelayElapsed integer
---@field private _BurstCycles integer[]
---@field private _LastPosition Vector | nil
---@field private _Velocity Vector
---@field private _DistanceAccumulator number
---@field private _NoiseTime integer
---@field private _SheetQuads SourceQuad[]
---@field private _SheetColumns integer
---@field private _SheetRows integer
---@field private _SubEmitters SubEmitter[]
---@field private _ParentEmitter ParticleEmitter?
---@field private _IsAfterimageEmitter boolean
local ParticleEmitter = {}
ParticleEmitter.__index = ParticleEmitter

--- Resumes the particle emitter if it was paused.
function ParticleEmitter:Resume()
    self._IsPaused = false

    -- Set to nil because the particle emitter may have been following an entity/moved around while
    -- paused. We don't want a huge velocity gap out of the blue.
    self._LastPosition = nil
end

--- Pauses the particle emitter.
function ParticleEmitter:Pause()
    self._IsPaused = true
end

--- Causes the particle emitter to follow an entity while it's alive. Pass `nil` to have the
--- Particle Emitter stop following it.
--- @param entity Entity?
--- @param followOffset Vector? Optional. Default: (0, 0)
function ParticleEmitter:FollowEntity(entity, followOffset)
    self._FollowingEntity = entity
    self._EntityFollowOffset = followOffset or Vector.Zero
end

--- Returns whether the particle emitter is following an entity.
function ParticleEmitter:IsFollowingEntity()
    return self._FollowingEntity ~= nil and self._FollowingEntity:Exists()
end

--- Returns the entity the particle emitter is following. Returns nil if it's following no entity.
function ParticleEmitter:GetFollowingEntity()
    return self._FollowingEntity
end

--- Returns whether the particle emitter is paused.
function ParticleEmitter:IsPaused()
    return self._IsPaused
end

--- Updates the ParticleEmitter's logic including its current particles. By default, this is called
--- every frame using `MC_POST_UPDATE`. While there's typically no need to call this method as
--- it's done automatically, it may be useful for forcing updates.
function ParticleEmitter:Update()
    if self:IsDestroyed() or self:IsPaused() then
        return
    end

    self:_UpdateFollowPosition()
    self:_Tick()
end

--- Returns the number of alive particles belonging to the emitter.
function ParticleEmitter:GetParticleCount()
    return #self._Particles
end

-- Restarts particle emission from the very beginning, clearing every particle, resetting its duration, and reenabling continuous emission. This does not unpause the particle emitter if it's paused.
function ParticleEmitter:Restart()
    if self:IsDestroyed() then
        return
    end

    self:Clear()
    self._IsFinished = false
    self._PendingDestroy = false
    self._EmitterTime = 0
    self._DelayElapsed = 0
    self._BurstCycles = {}
    self._EmissionAccumulator = 0
    self._IsEmitting = true
    self._LastPosition = nil
    self._DistanceAccumulator = 0
    self._NoiseTime = 0
end

--- Spawns multiple particles in a single batches. If the number of particles exceeds or is equal to
--- `ParticlEmitter.MaxParticles`, extraneous particles are not spawned.
---@param count integer
---@param positionOffset Vector? Optional. Default: (0, 0)
function ParticleEmitter:Emit(count, positionOffset)
    assert(not self:IsDestroyed(), "Attempted to Emit particles on a destroyed ParticleEmitter")
    self:_Emit(count, positionOffset)
end

--- Returns whether continuous particle emission is enabled.
function ParticleEmitter:IsEmitting()
    return self._IsEmitting
end

--- Returns whether at least one particle from the emitter is active or the emitter is continuously
--- emitting particles.
function ParticleEmitter:IsPlaying()
    return self._IsEmitting or #self._Particles > 0
end

--- Resumes continuous particle emission. If the particle emitter already
function ParticleEmitter:Play()
    if self:IsDestroyed() then
        return
    end

    if self._IsFinished then
        self:Restart()
    else
        self._IsEmitting = true
    end
end

--- Disables continuous particle emission. This does not clear particles that have already spawned.
--- If you wish to destroy already spawned particles, use `ParticleEmitter:Clear()`.
function ParticleEmitter:Stop()
    if self:IsDestroyed() then
        return
    end

    self._IsEmitting = false
end

--- Returns whether the ParticleEmitter was destroyed.
function ParticleEmitter:IsDestroyed()
    return self._IsDestroyed
end

--- Destroys all particles spawned by the emitter.
function ParticleEmitter:Clear()
    if self:IsDestroyed() then
        return
    end

    for _, particle in pairs(self._Particles) do
        table.insert(self._ParticlePool, particle)
    end

    self._Particles = {}
end

--- Destroys the ParticleEmitter and all of the particles it has spawned. When destroyed, it can no
--- longer be used.
function ParticleEmitter:Destroy()
    if self:IsDestroyed() then
        return
    end

    self:Clear()

    for _, entry in ipairs(self._SubEmitters) do
        local subEmitter = entry.Emitter
        subEmitter._ParentEmitter = nil

        if not subEmitter:IsDestroyed() then
            subEmitter:Stop()
            subEmitter.DestroyOnFinish = true
            subEmitter._IsFinished = true
        end
    end

    self._SubEmitters = {}

    if self._ParentEmitter then
        self._ParentEmitter:RemoveSubEmitter(self)
    end

    self:_DestroyFun()

    self._FollowingEntity = nil
    self._ParticlePool = {}
    self._Particles = {}
    self._IsEmitting = false
    self._IsDestroyed = true
    self._RenderImage = nil
    self._EmitterSourceQuad = nil
    self._DestroyFun = nil
end

function ParticleEmitter:_OnPostPauseScreenRender()
    if self.RenderMode ~= "AbovePause" then
        return
    end

    if self._UpdateAccumilator == 0 then
        self._UpdateAccumilator = 1
        self:Update()
    else
        self._UpdateAccumilator = self._UpdateAccumilator - 1
    end

    self:_Render()
end

function ParticleEmitter:_OnPostRender()
    if self.RenderMode ~= "AboveHUD" then
        return
    end

    self:_Render()
end

function ParticleEmitter:_OnMainMenuRender()
    if self.RenderMode ~= "MainMenu" then
        return
    end

    if self._UpdateAccumilator == 0 then
        self._UpdateAccumilator = 1
        self:Update()
    else
        self._UpdateAccumilator = self._UpdateAccumilator - 1
    end

    self:_Render()
end

function ParticleEmitter:_OnPreRoomEntitiesRender()
    if self:IsDestroyed() or self.RenderMode ~= "BehindEntities" then
        return
    end

    self:_Render()
end

---@param renderDefault boolean
function ParticleEmitter:_OnPostRoomEntitiesRender(renderDefault)
    if self:IsDestroyed() then
        return
    end

    local renderMode = self.RenderMode

    if renderMode == "AboveEntities" or (renderDefault and renderMode == "BehindEntities") then
        self:_Render()
    end
end

function ParticleEmitter:_OnPreBackdropRenderWalls()
    if self:IsDestroyed() or self.RenderMode ~= "Floor" then
        return
    end

    self:_Render()
end

function ParticleEmitter:_Render()
    local imageWidth, imageHeight = self._RenderImage:GetWidth(), self._RenderImage:GetHeight()
    local cellWidth, cellHeight = imageWidth, imageHeight
    local spriteSheet = self.SpriteSheet
    local columns, rows = self:_GetSheetSize()
    local alignToVelocity = self.AlignToVelocity

    if spriteSheet.Enabled then
        cellWidth = imageWidth / columns
        cellHeight = imageHeight / rows
    end

    for _, particle in ipairs(self._Particles) do
        ---@type Vector
        local renderPos
        if self.IsWorldSpace then
            renderPos = Isaac.WorldToScreen(particle.Position)
        else
            renderPos = particle.Position
        end

        local stretch = 1
        local rotation = particle.Rotation

        if alignToVelocity.Enabled then
            stretch = particle.Stretch
            rotation = particle.AlignAngle + alignToVelocity.Offset
        end

        local scaledWidth, scaledHeight =
            cellWidth * particle.Scale.X * stretch, cellHeight * particle.Scale.Y
        local destinationQuad = DestinationQuad.NewFromRectangle(
            renderPos - Vector(scaledWidth * self.Pivot.X, scaledHeight * self.Pivot.Y),
            scaledWidth,
            scaledHeight
        )

        destinationQuad:Rotate(rotation, renderPos)

        local sourceQuad = self._EmitterSourceQuad

        if spriteSheet.Enabled then
            local column = (particle.SpriteFrame or 0) % columns
            local sheetRow = PaletteUtils.Clamp(particle.SpriteRow or 0, 0, rows - 1)
            sourceQuad = self:_GetSheetQuad(column, sheetRow)
        end

        if self.Shader then
            self._RenderImage:RenderWithShader(
                sourceQuad,
                destinationQuad,
                particle.Color,
                self.Shader,
                self.ShaderParams,
                self.BlendMode
            )
        else
            self._RenderImage:Render(sourceQuad, destinationQuad, particle.Color, nil, self.BlendMode)
        end
    end
end

function ParticleEmitter:_UpdateContinuousEmission()
    self._EmissionAccumulator = self._EmissionAccumulator + math.max(0, self.ParticleRate) / GAME_FRAMES_PER_SECOND

    local particlesToEmit = math.floor(self._EmissionAccumulator)

    if particlesToEmit > 0 then
        self:Emit(particlesToEmit)
    end

    self._EmissionAccumulator = self._EmissionAccumulator - particlesToEmit
end

function ParticleEmitter:_UpdateParticles()
    if self:IsDestroyed() then
        return
    end

    for i = #self._Particles, 1, -1 do
        local particle = self._Particles[i]

        particle.FrameCount = particle.FrameCount + 1

        if particle.FrameCount >= particle.Lifetime then
            if self._IsAfterimageEmitter then
                table.remove(self._SubEmitters, 1)
            end
            self:_TriggerSubEmitters("Death", particle)
            local removedParticle = table.remove(self._Particles, i)
            table.insert(self._ParticlePool, removedParticle)
        else
            particle.NoiseValue = self:_GetParticleNoise(particle)
            self:_ApplyParticleForce(particle)
            self:_UpdateSpriteSheet(particle)

            local inheritedVelocity = self:_GetInheritedVelocity()
            local initialVelocity = self:_GetParticleVelocity(particle)
            local previousPosition = particle.Position
            local finalVelocity = initialVelocity + inheritedVelocity +
                particle.NoiseValue * self.Noise.PositionAmount

            particle.Position = particle.Position + finalVelocity
            particle.Speed = finalVelocity:Length()
            particle.Scale = self:_GetParticleScale(particle)
            particle.Rotation = self:_GetParticleRotation(particle)

            self:_UpdateAlignment(particle, particle.Position - previousPosition)
            self:_UpdateParticleColor(particle)
        end
    end
end

--- Returns whether the particle emitter has finished is waiting to be destroyed.
---
--- **Note:** Palette already calls this and handles destroying particle emitters automatically. You usually do not need to call this.
function ParticleEmitter:IsPendingDestroy()
    return self._PendingDestroy
end

---@param particle Particle
function ParticleEmitter:_UpdateParticleColor(particle)
    local color = particle.StartColor
    local colorBySpeed = self.ColorBySpeed
    local colorOverLifetime = self.ColorOverLifetime
    local t = particle.FrameCount / particle.Lifetime

    if colorOverLifetime.Enabled and particle.Lifetime > 0 then
        if self.ColorOverLifetime.CurveMode == "Single" then
            local gradientColor = PaletteGradient:Evaluate(colorOverLifetime.Gradient, t,
                colorOverLifetime.Mode)
            color = PaletteUtils.MultiplyKColor(particle.StartColor, gradientColor)
        elseif colorOverLifetime.CurveMode == "TwoCurves" then
            local gradientColorMin = PaletteGradient:Evaluate(colorOverLifetime.GradientMin, t,
                colorOverLifetime.Mode)
            local gradientColorMax = PaletteGradient:Evaluate(colorOverLifetime.GradientMax, t,
                colorOverLifetime.Mode)
            local gradientColor = PaletteUtils.LerpKColor(gradientColorMin, gradientColorMax, particle.LerpFactor)
            color = PaletteUtils.MultiplyKColor(particle.StartColor, gradientColor)
        end
    end

    if colorBySpeed.Enabled then
        local speedT = self:_GetNormalizedSpeed(colorBySpeed.SpeedRange, particle.Speed)
        local gradientColor = PaletteGradient:Evaluate(colorBySpeed.Gradient, speedT, colorBySpeed.Mode)
        color = PaletteUtils.MultiplyKColor(gradientColor, color)
    end

    particle.Color = color
end

---@param particle Particle
function ParticleEmitter:_ApplyParticleForce(particle)
    local forceOverLifetime = self.ForceOverLifetime
    local limitVelocityOverLifetime = self.LimitVelocityOverLifetime
    local t = particle.FrameCount / particle.Lifetime
    local gravityModifier = particle.Gravity
    particle.Velocity = particle.Velocity + Vector(0, gravityModifier)

    if forceOverLifetime.Enabled then
        ---@type Vector
        local force = self.ForceOverLifetime:Evaluate(t, particle.LerpFactor)

        if forceOverLifetime.Space == "Local" then
            force = force:Rotated(self.Orientation)
        end

        particle.Velocity = particle.Velocity + force
    end

    if limitVelocityOverLifetime.Enabled then
        local speed = particle.Velocity:Length()
        local speedLimit = math.max(0, limitVelocityOverLifetime.MaxSpeed)

        if speed > speedLimit then
            local newSpeed = PaletteUtils.Lerp(speed, speedLimit,
                PaletteUtils.Clamp(limitVelocityOverLifetime.Dampen, 0, 1))
            particle.Velocity = particle.Velocity * (newSpeed / speed)
        end

        particle.Velocity = particle.Velocity * (1 - PaletteUtils.Clamp(limitVelocityOverLifetime.Drag, 0, 1))
    end
end

---@param particle Particle
---@param positionOffset Vector
---@param parentParticle Particle?
---@param subEmitterEntry SubEmitter?
function ParticleEmitter:_InitializeParticle(particle, positionOffset, parentParticle, subEmitterEntry)
    local startSize = PaletteUtils.SampleVector(self.StartScale)
    local emitterPosition = Vector(self.Position.X, self.Position.Y) + positionOffset
    local spawnPosition = PaletteShape.GetSpawnPosition(
        self.Shape,
        emitterPosition,
        self.Orientation
    )

    local defaultDirection = self.StartDirection:Normalized():Rotated(self.Orientation)

    local finalDirection = PaletteShape.GetDirection(
        self.Shape,
        emitterPosition,
        spawnPosition,
        defaultDirection
    )
    local spreadAngle = PaletteUtils.GetRandomFloat(
        -self.DirectionSpread,
        self.DirectionSpread
    )

    finalDirection = finalDirection:Rotated(spreadAngle)

    particle.SpawnPosition = spawnPosition
    particle.Position = Vector(spawnPosition.X, spawnPosition.Y)
    particle.Velocity = finalDirection * PaletteUtils.SampleFloat(self.StartSpeed)
    particle.FrameCount = 0
    particle.NoiseValue = self:_GetParticleNoise(particle)
    particle.Scale = startSize
    particle.StartColor = PaletteUtils.SampleKColor(self.StartColor)
    particle.Color = particle.StartColor
    particle.StartScale = startSize
    particle.Lifetime = math.max(1, PaletteUtils.SampleInteger(self.Lifetime))
    particle.Gravity = PaletteUtils.SampleFloat(self.GravityModifier)
    particle.Rotation = PaletteUtils.SampleFloat(self.StartRotation)
    particle.LerpFactor = PaletteUtils.GetRandom()
    particle.AlignAngle = self.StartDirection:GetAngleDegrees() + self.Orientation
    particle.Stretch = 1

    local inheritVelocity = self.InheritVelocity

    if inheritVelocity.Enabled and inheritVelocity.Mode == "Initial" then
        particle.Velocity = particle.Velocity + self._Velocity * inheritVelocity.Multiplier
    end

    if parentParticle and subEmitterEntry then
        if subEmitterEntry.InheritColor then
            particle.StartColor = PaletteUtils.MultiplyKColor(particle.StartColor, parentParticle.Color)
            particle.Color = particle.StartColor
        end

        if subEmitterEntry.InheritScale then
            particle.StartScale = particle.StartScale * parentParticle.Scale
        end

        if subEmitterEntry.InheritRotation then
            particle.Rotation = particle.Rotation + parentParticle.Rotation
        end
    end

    particle.Speed = particle.Velocity:Length()

    local sheet = self.SpriteSheet

    if sheet.Enabled and sheet.AnimationType == "SingleRow" and sheet.RowMode == "Random" then
        local _, rows = self:_GetSheetSize()
        particle.SpriteRow = PaletteUtils.GetRandomInt(0, rows - 1)
    end

    -- To prevent brief visual artifacts like new particles flickering.
    self:_UpdateAlignment(particle, particle.Velocity)
    self:_UpdateParticleColor(particle)
    self:_UpdateSpriteSheet(particle)
    particle.Scale = self:_GetParticleScale(particle)
end

---@param particle Particle
function ParticleEmitter:_GetParticleVelocity(particle)
    local velocityOverLifetime = self.VelocityOverLifetime

    if not velocityOverLifetime.Enabled then
        return particle.Velocity
    end

    -- Linear Velocity Logic

    local linearVelocity = velocityOverLifetime.LinearVelocity

    if velocityOverLifetime.Space == "Local" then
        linearVelocity = linearVelocity:Rotated(self.Orientation)
    end

    local newVelocity = (particle.Velocity + linearVelocity) * velocityOverLifetime.SpeedModifier

    -- Orbital Velocity Logic

    local orbitalOffset = velocityOverLifetime.OrbitalOffset

    if velocityOverLifetime.Space == "Local" then
        orbitalOffset = orbitalOffset:Rotated(self.Orientation)
    end

    local center = particle.SpawnPosition + orbitalOffset
    local relativePos = particle.Position - center

    local orbitalRotation = velocityOverLifetime.OrbitalVelocity * velocityOverLifetime.SpeedModifier

    if orbitalRotation ~= 0 then
        relativePos = relativePos:Rotated(orbitalRotation)
    end

    local orbitalVelocity = center + relativePos - particle.Position

    newVelocity = newVelocity + orbitalVelocity

    -- Radial Velocity Logic
    local radialDirection = particle.Position - center
    local length = radialDirection:Length()

    if length > 0 then
        local radialVelocity = radialDirection *
            (velocityOverLifetime.Radial * velocityOverLifetime.SpeedModifier / length)
        newVelocity = newVelocity + radialVelocity
    end

    return newVelocity
end

---@param particle Particle
function ParticleEmitter:_GetParticleScale(particle)
    local noise = self.Noise
    local scale = particle.StartScale
    local t = particle.FrameCount / particle.Lifetime
    local scaleBySpeed = self.ScaleBySpeed

    if self.ScaleOverLifetime.Enabled then
        scale = scale * self.ScaleOverLifetime:Evaluate(t, particle.LerpFactor)
    end

    if scaleBySpeed.Enabled then
        local speedT = self:_GetNormalizedSpeed(scaleBySpeed.SpeedRange, particle.Speed)
        scale = scale * scaleBySpeed.Scale:Evaluate(speedT, particle.LerpFactor)
    end

    if noise.Enabled and noise.ScaleAmount ~= 0 then
        scale = scale * math.max(0, 1 + particle.NoiseValue.Y * noise.ScaleAmount)
    end

    return scale
end

---@param particle Particle
function ParticleEmitter:_GetParticleRotation(particle)
    local rotation = particle.Rotation
    local noise = self.Noise
    local t = particle.FrameCount / particle.Lifetime
    local rotationBySpeed = self.RotationBySpeed

    if self.RotationOverLifetime.Enabled then
        rotation = rotation + self.RotationOverLifetime:Evaluate(t, particle.LerpFactor)
    end

    if rotationBySpeed.Enabled then
        local speedT = self:_GetNormalizedSpeed(rotationBySpeed.SpeedRange, particle.Speed)
        rotation = rotation + rotationBySpeed.Rotation:Evaluate(speedT, particle.LerpFactor)
    end

    if noise.Enabled then
        rotation = rotation + particle.NoiseValue.X * self.Noise.RotationAmount / GAME_FRAMES_PER_SECOND
    end

    return rotation
end

function ParticleEmitter:_UpdateBursts()
    local duration = math.max(1, self.Duration)

    for i, burst in ipairs(self.Bursts) do
        local numCyclesFired = self._BurstCycles[i] or 0
        local cycles = burst.Cycles or 1
        local interval = math.max(1, burst.Interval or 1)
        local probability = burst.Probability or 1

        -- Spawn N burss for the cycle.
        while cycles == 0 or numCyclesFired < cycles do
            local fireTime = burst.Time + numCyclesFired * interval

            -- Prevent particle spawning if the burst at the end or past the cycle or the burst
            -- isn't scheuduled.
            if not (fireTime < duration and fireTime < self._EmitterTime + 1) then
                break
            end

            if PaletteUtils.GetRandom() < probability then
                local count = PaletteUtils.SampleInteger(burst.Count or 1)
                self:Emit(count)
            end

            numCyclesFired = numCyclesFired + 1
        end

        self._BurstCycles[i] = numCyclesFired
    end
end

function ParticleEmitter:_UpdateFollowPosition()
    if self._IsAfterimageEmitter then
        local screenSize = Vector(Isaac.GetScreenWidth(), Isaac.GetScreenHeight())

        local ent = self:GetFollowingEntity()
        if ent then
            self.Pivot = Isaac.WorldToScreen(ent.Position + ent.PositionOffset + self._EntityFollowOffset * ent.SpriteScale) / screenSize
        end

        local screenPos = screenSize * self.Pivot

        if self.IsWorldSpace then
            self.Position = Isaac.RenderToWorld(screenPos)
        else
            self.Position = screenPos
        end

        return
    end

    if self._FollowingEntity then
        if not self._FollowingEntity:Exists() then
            self._FollowingEntity = nil
        else
            self.Position = self._FollowingEntity.Position + self._EntityFollowOffset
        end
    end
end

function ParticleEmitter:_UpdateEmitterMotion()
    if not self._LastPosition then
        self._LastPosition = Vector(self.Position.X, self.Position.Y)
    end

    self._Velocity = self.Position - self._LastPosition
end

function ParticleEmitter:_Tick()
    self._NoiseTime = self._NoiseTime + 1
    self:_UpdateEmitterMotion()
    self:_UpdateParticles()

    -- Flag instead of destroying directly. Because Palette calls `Update()` in a loop, calling
    -- `Destroy()` would make Palette skip the next emitter this frame. The sweep in palette.lua
    -- destroys it afterwards.
    if self._IsFinished and self.DestroyOnFinish and #self._Particles == 0 then
        self._PendingDestroy = true
    end

    if self:IsEmitting() then
        if self._DelayElapsed < self.StartDelay then
            self._DelayElapsed = self._DelayElapsed + 1
        else
            self:_UpdateBursts()
            self:_UpdateContinuousEmission()
            self:_UpdateDistanceEmission()
            self._EmitterTime = self._EmitterTime + 1

            if self._EmitterTime >= math.max(1, self.Duration) then
                if self.Looping then
                    self._EmitterTime = 0
                    self._BurstCycles = {}
                else
                    self._IsFinished = true
                    self:Stop()
                end
            end
        end
    end

    self._LastPosition = Vector(self.Position.X, self.Position.Y)
end

--- Forces the particle emitter to simulate a set amount of updates before any particles are spawned.
--- This is useful if you want to "fast-forward" the particle emitter.
---@param frames number
function ParticleEmitter:Prewarm(frames)
    if self:IsDestroyed() then
        return
    end

    if not frames then
        local lifetime = self.Lifetime

        if type(lifetime) == "table" then
            lifetime = lifetime.Max
        end

        ---@diagnostic disable-next-line: cast-local-type
        frames = lifetime
    end

    self:_UpdateFollowPosition()
    self._DelayElapsed = math.max(self._DelayElapsed, self.StartDelay)

    for i = 1, frames do
        self:_Tick()
    end
end

---@param particle Particle
function ParticleEmitter:_GetParticleNoise(particle)
    local noise = self.Noise

    if not noise.Enabled then
        return Vector.Zero
    end

    local x = particle.Position.X * noise.Frequency + self._NoiseTime * noise.ScrollSpeed
    local y = particle.Position.Y * noise.Frequency
    local cx, cy = PaletteNoise.Curl2D(x, y)
    local strength = noise.Strength

    if noise.Damping then
        -- Higher frequencies reduce the strength proportionally, as in Unity.
        strength = strength / math.max(noise.Frequency, 0.0001)
    end

    return Vector(cx, cy) * strength
end

function ParticleEmitter:_GetInheritedVelocity()
    local inheritVelocity = self.InheritVelocity

    if inheritVelocity.Enabled and inheritVelocity.Mode == "Current" then
        return self._Velocity * inheritVelocity.Multiplier
    else
        return Vector.Zero
    end
end

function ParticleEmitter:_UpdateDistanceEmission()
    local rate = math.max(0, self.RateOverDistance)

    if rate <= 0 then
        return
    end

    local distance = self._Velocity:Length()

    if distance <= 0 then
        return
    end

    local before = self._DistanceAccumulator
    local total = before + distance * rate
    local count = math.floor(total)

    self._DistanceAccumulator = total - count

    for i = 1, count do
        local t = (i - before) / (distance * rate)
        self:Emit(1, self._Velocity * -(1 - PaletteUtils.Clamp(t, 0, 1)))
    end
end

---@param particle Particle
function ParticleEmitter:_UpdateSpriteSheet(particle)
    local sheet = self.SpriteSheet
    local columns, rows = self:_GetSheetSize()
    local t = particle.FrameCount / particle.Lifetime
    local progress = sheet.FrameOverTime:Evaluate(t, particle.LerpFactor)
    local totalFrames

    if sheet.AnimationType == "WholeSheet" then
        totalFrames = rows * columns
    else
        totalFrames = columns
    end

    local frame = math.floor(progress * sheet.Cycles * totalFrames + sheet.StartFrame) % totalFrames
    particle.SpriteFrame = frame

    if sheet.AnimationType == "WholeSheet" then
        particle.SpriteRow = math.floor(frame / columns)
    elseif sheet.AnimationType == "SingleRow" and sheet.RowMode == "Custom" then
        particle.SpriteRow = PaletteUtils.Clamp(math.floor(sheet.Row), 0, rows - 1)
    end
end

---@return integer columns
---@return integer rows
function ParticleEmitter:_GetSheetSize()
    local sheet = self.SpriteSheet
    return math.max(1, math.floor(sheet.Columns)), math.max(1, math.floor(sheet.Rows))
end

---@param column integer
---@param row integer
function ParticleEmitter:_GetSheetQuad(column, row)
    local columns, rows = self:_GetSheetSize()

    if columns ~= self._SheetColumns or rows ~= self._SheetRows then
        self._SheetQuads = {}
        self._SheetColumns = columns
        self._SheetRows = rows
    end

    local index = row * columns + column + 1

    if not self._SheetQuads[index] then
        local width = self._RenderImage:GetWidth() / columns
        local height = self._RenderImage:GetHeight() / rows
        local quad = SourceQuad.NewFromRectangle(Vector(column * width, row * height), width, height)
        self._SheetQuads[index] = quad
    end

    return self._SheetQuads[index]
end

---@param particle Particle
---@param movement Vector
function ParticleEmitter:_UpdateAlignment(particle, movement)
    local alignToVelocity = self.AlignToVelocity

    if not alignToVelocity.Enabled then
        return
    end

    local speed = movement:Length()

    if speed > 0.0001 then
        particle.AlignAngle = movement:GetAngleDegrees()
    end

    particle.Stretch = math.max(0, alignToVelocity.LengthScale + speed * alignToVelocity.SpeedScale)
end

---@param range PaletteMinMaxFloat
---@param speed number
function ParticleEmitter:_GetNormalizedSpeed(range, speed)
    local min = range.Min
    local max = range.Max

    if max <= min then
        if speed < max then
            return 0
        else
            return 1
        end
    else
        return PaletteUtils.Clamp((speed - min) / (max - min), 0, 1)
    end
end

--- Adds a sub-emitter to the particle emitter, which plays when an individual particle from the main emitter does a certain action, such as spawning or being destroyed. when calling this function, `subEmitter` is stopped and only emits when needed. Subemitters can only have one parent.
---@param subEmitter ParticleEmitter
---@param trigger SubEmitterTrigger
---@param options SubEmitterOptions?
function ParticleEmitter:AddSubEmitter(subEmitter, trigger, options)
    assert(not self:IsDestroyed(), "Attempted to add a Sub-Emitter on a destroyed ParticleEmitter")
    assert(not subEmitter:IsDestroyed(), "Attempted to add a destroyed Sub-Emitter")
    assert(subEmitter ~= self, "Attempted to make self into a Sub-Emitter")
    assert(subEmitter._ParentEmitter == nil, "The Sub-Emitter can only have one parent")
    assert(trigger == "Spawn" or trigger == "Death", 'Sub-Emitter trigger must be "Spawn" or "Death"')

    -- If the subemitter is also any of its ancestors, it can cause undefined behavior.
    local ancestor = self
    while ancestor do
        assert(ancestor ~= subEmitter, "Adding this Sub-Emitter would create a loop")
        ancestor = ancestor._ParentEmitter
    end

    local options = options or {}
    local count = options.Count or 1
    local probability = options.Probability or 1
    local inheritRotation = options.InheritRotation or false
    local inheritScale = options.InheritScale or false
    local inheritColor = options.InheritColor or false

    subEmitter._ParentEmitter = self
    subEmitter:Stop()
    table.insert(self._SubEmitters, {
        Emitter = subEmitter,
        Trigger = trigger,
        Count = count,
        Probability = probability,
        InheritColor = inheritColor,
        InheritScale = inheritScale,
        InheritRotation = inheritRotation,
    })
end

---@param subEmitter ParticleEmitter
function ParticleEmitter:RemoveSubEmitter(subEmitter)
    for i, entry in ipairs(self._SubEmitters) do
        if entry.Emitter == subEmitter then
            table.remove(self._SubEmitters, i)
            subEmitter._ParentEmitter = nil
            return
        end
    end
end

---@param trigger SubEmitterTrigger
---@param particle Particle
function ParticleEmitter:_TriggerSubEmitters(trigger, particle)
    for _, entry in ipairs(self._SubEmitters) do
        local subEmitter = entry.Emitter

        if entry.Trigger == trigger and not subEmitter:IsDestroyed() and PaletteUtils.GetRandom() < entry.Probability then
            local count = PaletteUtils.SampleInteger(entry.Count)
            -- Offset instead of moving the sub-emitter, so other moduels don't see a huge jump in
            -- position.
            subEmitter:_Emit(count, particle.Position - subEmitter.Position, particle, entry)
        end
    end
end

---@param count integer
---@param positionOffset Vector?
---@param parentParticle Particle?
---@param subEmitterEntry SubEmitter?
function ParticleEmitter:_Emit(count, positionOffset, parentParticle, subEmitterEntry)
    positionOffset = positionOffset or Vector.Zero

    if self._IsAfterimageEmitter and not subEmitterEntry then
        local newSubEmitter = self:_CreateAfterimageSubEmitter(self)

        self:AddSubEmitter(newSubEmitter, "Spawn", {InheritColor = true, InheritRotation = true, InheritScale = true})
    end

    for i = 1, count do
        if #self._Particles >= self.MaxParticles then
            break
        end

        -- Our Object Pool logic here will reduce the amount of times we need to allocate an entire
        -- table to save performance.
        local newParticle

        if #self._ParticlePool > 0 then
            newParticle = table.remove(self._ParticlePool)
        else
            newParticle = {}
        end

        self:_InitializeParticle(newParticle, positionOffset, parentParticle, subEmitterEntry)

        ---@cast newParticle Particle
        table.insert(self._Particles, newParticle)
        self:_TriggerSubEmitters("Spawn", newParticle)
    end
end

return ParticleEmitter