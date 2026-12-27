-- The /kayakrack editor's camera: while the editor is open it circles the
-- car, turned by dragging on the page and brought closer with the wheel, and
-- looks at the selected slot (or the roof). The game's own camera, and its
-- idle camera, stay out of the way until the editor closes.
--
-- The game's headings are radians, with ahead at (-sin h, cos h); the camera
-- is pointed at a spot, so it needs no rotation of its own. Every native is
-- in a pcall: if the game refuses one, the editor works on without a camera.

local CAMERA = Hash.joaat("DEFAULT_SCRIPTED_CAMERA")

RackCam = {}

local cam
local yaw, pitch, distance -- where the player wants it (degrees, metres)
local now                  -- where it is, easing towards that
local spot                 -- what it looks at, easing towards the target
local shown                -- the game shows it

local function settings()
    return CONFIG.camera
end

local function clamp(x, lo, hi)
    return math.max(lo, math.min(hi, x))
end

-- Ends the camera; the game's own takes over again.
function RackCam.stop()
    local was = cam
    cam, now, spot, shown = nil, nil, nil, false
    if was then
        pcall(CAM.RenderScriptCams, false, false, 0, false, false, 0)
        pcall(CAM.SetCamActive, was, false)
        pcall(CAM.DestroyCam, was, false)
    end
end

function RackCam.start()
    RackCam.stop()
    local c = settings()
    yaw, pitch, distance = c.yaw, c.pitch, c.distance
    now = { yaw = yaw, pitch = pitch, distance = distance }
    local ok, err = pcall(function()
        cam = CAM.CreateCamera(CAMERA, true)
        pcall(CAM.SetCamFov, cam, c.fov)
        pcall(CAM.SetCamNearClip, cam, 0.05)
    end)
    if not ok or not cam or cam == 0 then
        Log.warn("kayaks: no editor camera: " .. tostring(err or cam))
        cam = nil
    end
end

-- Puts the camera around `car`, looking at `target` ({x, y, z} in the
-- world). Called every frame while the editor is open; `dt` is seconds.
function RackCam.update(car, target, dt)
    if not cam then
        return
    end
    local c = settings()
    local k = math.min(1.0, dt * c.ease)
    now.yaw = now.yaw + (yaw - now.yaw) * k
    now.pitch = now.pitch + (pitch - now.pitch) * k
    now.distance = now.distance + (distance - now.distance) * k
    if spot then
        spot = {
            x = spot.x + (target.x - spot.x) * k,
            y = spot.y + (target.y - spot.y) * k,
            z = spot.z + (target.z - spot.z) * k,
        }
    else
        spot = { x = target.x, y = target.y, z = target.z }
    end
    local ok, err = pcall(function()
        local h = ENTITY.GetEntityHeading(car) + math.rad(now.yaw)
        local p = math.rad(now.pitch)
        local from = {
            x = spot.x - math.sin(h) * math.cos(p) * now.distance,
            y = spot.y + math.cos(h) * math.cos(p) * now.distance,
            z = spot.z + math.sin(p) * now.distance,
        }
        CAM.SetCamCoord(cam, from, false)
        CAM.PointCamAtCoord(cam, spot)
        if not shown then
            CAM.SetCamActive(cam, true)
            CAM.RenderScriptCams(true, false, 0, false, false, 0)
            shown = true
        end
    end)
    if not ok then
        Log.warn("kayaks: the editor camera: " .. tostring(err))
        RackCam.stop()
    end
end

-- The player dragged `dx`, `dy` pixels on the page.
function RackCam.turn(dx, dy)
    if not cam then return end
    local c = settings()
    yaw = yaw - dx * c.drag
    pitch = clamp(pitch + dy * c.drag, c.lowest, c.highest)
end

-- The wheel turned: `by` > 0 is towards the player, so further away.
function RackCam.zoom(by)
    if not cam then return end
    local c = settings()
    distance = clamp(distance + by * c.step, c.nearest, c.furthest)
end
