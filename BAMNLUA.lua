--==================================================================
-- BY ANY MEANS NECESSARY 001 — v2
-- Solara / Luau executor build. R15 + R6. Local key auth.
--==================================================================

local SESSION = tick()
if getgenv then getgenv().BAMN_SESSION = SESSION end

local Players        = game:GetService("Players")
local RunService     = game:GetService("RunService")
local TweenService   = game:GetService("TweenService")
local Workspace      = game:GetService("Workspace")
local UserInputSvc   = game:GetService("UserInputService")
local LocalPlayer    = Players.LocalPlayer

local function getGuiParent()
    local ok, hui = pcall(function() return gethui() end)
    if ok and hui then return hui end
    return game:GetService("CoreGui")
end
local GUIPARENT = getGuiParent()

--==================================================================
-- Config
--==================================================================
local Config = {
    keys = {
        ["BAMN"]             = 1,
        ["BY-ANY-MEANS-001"] = 2,
    },
    esp = {
        enabled = true, players = true, npcs = true,
        chams = true, names = true, health = true,
        distance = true, box = true, team = false, tracers = false,
        maxDist = 1000,
        color = Color3.fromRGB(255, 45, 45),
        npcColor = Color3.fromRGB(255, 160, 40),
        teamColor = Color3.fromRGB(70, 200, 255),
        transparency = 0.55,
        textSize = 14,
    },
    bighead = { enabled = false, scale = 1.5, min = 0.5, max = 4.0 },
    aim = { enabled = false, smoothing = 0.25, fov = 120, maxDist = 500,
            includeNPC = true, part = "Head", visibleCheck = false },
    regaim = { enabled = false, smoothing = 0.40, fov = 80, maxDist = 400,
               includeNPC = true, part = "Head", visibleCheck = false },
    silent = { enabled = false, raycast = true, remote = true,
               maxDist = 600, includeNPC = true, part = "Head" },
    ui = { keybind = Enum.KeyCode.RightShift, watermark = true },
}

--==================================================================
-- Util
--==================================================================
local Util = {}

function Util.isNPC(model)
    if not model or not model:IsA("Model") then return false end
    local hum = model:FindFirstChildOfClass("Humanoid")
    if not hum then return false end
    return Players:GetPlayerFromCharacter(model) == nil
end

function Util.getPart(model, partName)
    local p = model:FindFirstChild(partName, true)
    if p and p:IsA("BasePart") then return p end
    return model:FindFirstChild("Head", true)
end

function Util.alive(model)
    local hum = model:FindFirstChildOfClass("Humanoid")
    return hum and hum.Health > 0
end

function Util.sameTeam(model)
    local p = Players:GetPlayerFromCharacter(model)
    if not p or not LocalPlayer.Team then return false end
    return p.Team == LocalPlayer.Team
end

function Util.tween(obj, props, time)
    local info = TweenInfo.new(time or 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    local t = TweenService:Create(obj, info, props)
    t:Play()
    return t
end

--==================================================================
-- Targets (cached scan)
--==================================================================
local Targets = { list = {}, nextScan = 0 }

function Targets.refresh()
    local out = {}
    local seen = {}
    for _, p in ipairs(Players:GetPlayers()) do
        local ch = p.Character
        if ch and ch ~= LocalPlayer.Character and Util.alive(ch) then
            seen[ch] = true
            table.insert(out, { model = ch, isNPC = false })
        end
    end
    for _, d in ipairs(Workspace:GetDescendants()) do
        if d:IsA("Model") and not seen[d] and Util.isNPC(d) and Util.alive(d) then
            seen[d] = true
            table.insert(out, { model = d, isNPC = true })
        end
    end
    Targets.list = out
end

function Targets.get()
    local now = tick()
    if now >= Targets.nextScan then
        Targets.nextScan = now + 0.5
        Targets.refresh()
    end
    return Targets.list
end

--==================================================================
-- Auth
--==================================================================
local Auth = { tier = 0 }

function Auth.validate(key)
    local t = Config.keys[key]
    if t then Auth.tier = t; return t end
    return 0
end

function Auth.can(tier) return Auth.tier >= tier end

--==================================================================
-- ESP
--==================================================================
local ESP = { drawings = {}, folder = nil }

local wsFolder = Workspace:FindFirstChild("BAMN_ESP")
if not wsFolder then
    wsFolder = Instance.new("Folder")
    wsFolder.Name = "BAMN_ESP"
    wsFolder.Parent = Workspace
end
ESP.folder = wsFolder

local function newDrawing(class)
    local ok, d = pcall(function() return Drawing.new(class) end)
    if ok then return d end
    return nil
end

function ESP.build(model, isNPC)
    local box    = newDrawing("Square")
    local name   = newDrawing("Text")
    local dist   = newDrawing("Text")
    local health = newDrawing("Line")
    local tracer = newDrawing("Line")
    local hl     = Instance.new("Highlight")
    hl.Name       = "BAMN_HL"
    hl.FillColor  = isNPC and Config.esp.npcColor or Config.esp.color
    hl.OutlineColor = Color3.fromRGB(0,0,0)
    hl.FillTransparency = Config.esp.transparency
    hl.DepthMode  = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Parent     = ESP.folder
    local entry = { box = box, name = name, dist = dist, health = health,
                    tracer = tracer, hl = hl, model = model, isNPC = isNPC }
    ESP.drawings[model] = entry
    return entry
end

function ESP.destroy(model)
    local e = ESP.drawings[model]
    if not e then return end
    for _, d in pairs(e) do
        if typeof(d) == "Instance" then
            pcall(function() d:Destroy() end)
        elseif d and d.Remove then
            pcall(function() d:Remove() end)
        end
    end
    ESP.drawings[model] = nil
end

function ESP.clearAll()
    local keys = {}
    for model in pairs(ESP.drawings) do table.insert(keys, model) end
    for _, model in ipairs(keys) do ESP.destroy(model) end
end

function ESP.update()
    if not Config.esp.enabled or not Auth.can(1) then
        ESP.clearAll(); return
    end
    local cam = Workspace.CurrentCamera
    if not cam then return end
    local localPos = cam.CFrame.Position

    local seen = {}
    for _, t in ipairs(Targets.get()) do
        local m, isNPC = t.model, t.isNPC
        if (isNPC and Config.esp.npcs) or (not isNPC and Config.esp.players) then
            seen[m] = isNPC
        end
    end

    local toRemove = {}
    for m in pairs(ESP.drawings) do
        if not seen[m] then table.insert(toRemove, m) end
    end
    for _, m in ipairs(toRemove) do ESP.destroy(m) end

    for m, isNPC in pairs(seen) do
        local e = ESP.drawings[m] or ESP.build(m, isNPC)
        local head = m:FindFirstChild("Head")
        local root = m:FindFirstChild("HumanoidRootPart") or head
        if head and root then
            local headPos = head.Position
            local rootPos = root.Position
            local distStuds = (rootPos - localPos).Magnitude
            local visible = distStuds <= Config.esp.maxDist

            if not visible then
                for _, d in ipairs({e.box, e.name, e.dist, e.health, e.tracer}) do
                    if d then d.Visible = false end
                end
                if e.hl then e.hl.Enabled = false end
            else
                local headTop = headPos + Vector3.new(0, head.Size.Y/2, 0)
                local feet    = rootPos - Vector3.new(0, 2.5, 0)
                local hTop, on1 = cam:WorldToViewportPoint(headTop)
                local hBot, on2 = cam:WorldToViewportPoint(feet)
                if on1 and on2 and hTop.Z > 0 and hBot.Z > 0 then
                    local h = math.abs(hBot.Y - hTop.Y)
                    local w = h * 0.55
                    local x = hTop.X - w/2
                    local y = hTop.Y
                    local color = isNPC and Config.esp.npcColor or Config.esp.color
                    if Config.esp.team and Util.sameTeam(m) then color = Config.esp.teamColor end

                    if e.box then
                        e.box.Visible = Config.esp.box
                        e.box.Color = color
                        e.box.Thickness = 1
                        e.box.Position = Vector2.new(x, y)
                        e.box.Size = Vector2.new(w, h)
                    end
                    if e.name then
                        e.name.Visible = Config.esp.names
                        e.name.Text = m.Name
                        e.name.Color = color
                        e.name.Size = Config.esp.textSize
                        e.name.Center = true
                        e.name.Outline = true
                        e.name.Position = Vector2.new(hTop.X, y - 18)
                    end
                    if e.dist then
                        e.dist.Visible = Config.esp.distance
                        e.dist.Text = string.format("%d studs", math.floor(distStuds))
                        e.dist.Color = Color3.fromRGB(230,230,230)
                        e.dist.Size = 12
                        e.dist.Center = true
                        e.dist.Outline = true
                        e.dist.Position = Vector2.new(hTop.X, y + h + 4)
                    end
                    if e.health then
                        local hum = m:FindFirstChildOfClass("Humanoid")
                        local hp = hum and (hum.Health / math.max(hum.MaxHealth, 1)) or 1
                        e.health.Visible = Config.esp.health
                        e.health.Color = hp > 0.5 and Color3.fromRGB(60,220,80) or Color3.fromRGB(230,60,60)
                        e.health.Thickness = 2
                        e.health.From = Vector2.new(x - 5, y + h)
                        e.health.To   = Vector2.new(x - 5, y + h - (h * hp))
                    end
                    if e.tracer then
                        e.tracer.Visible = Config.esp.tracers
                        e.tracer.Color = color
                        e.tracer.Thickness = 1
                        e.tracer.From = Vector2.new(cam.ViewportSize.X/2, cam.ViewportSize.Y)
                        e.tracer.To = Vector2.new(hTop.X, y + h)
                    end
                    if e.hl then
                        e.hl.Enabled = Config.esp.chams
                        e.hl.Adornee = m
                    end
                end
            end
        end
    end
end

--==================================================================
-- BigHead (R15 via HeadScale, R6 via Size)
--==================================================================
local BigHead = { orig = {}, neckC0 = {} }

local function applyHead(char, scale)
    local hum = char:FindFirstChildOfClass("Humanoid")
    local head = char:FindFirstChild("Head")
    if not head then return end

    if hum and hum.RigType == Enum.HumanoidRigType.R15 then
        local ok = pcall(function() hum.HeadScale = scale end)
        if ok then return end
    end

    if not BigHead.orig[head] then
        BigHead.orig[head] = head.Size
        local neck = head:FindFirstChild("Neck") or char:FindFirstChild("Neck")
        if neck then BigHead.neckC0[head] = neck.C0 end
    end
    local o = BigHead.orig[head]
    head.Size = Vector3.new(o.X * scale, o.Y * scale, o.Z * scale)
    local neck = head:FindFirstChild("Neck") or char:FindFirstChild("Neck")
    if neck and BigHead.neckC0[head] then
        local base = BigHead.neckC0[head]
        neck.C0 = base + Vector3.new(0, (head.Size.Y - o.Y) / 2, 0)
    end
end

local function restoreHead(char)
    local hum = char:FindFirstChildOfClass("Humanoid")
    local head = char:FindFirstChild("Head")
    if not head then return end

    if hum and hum.RigType == Enum.HumanoidRigType.R15 then
        pcall(function() hum.HeadScale = 1 end)
    end
    if BigHead.orig[head] then
        head.Size = BigHead.orig[head]
    end
    local neck = head:FindFirstChild("Neck") or char:FindFirstChild("Neck")
    if neck and BigHead.neckC0[head] then
        neck.C0 = BigHead.neckC0[head]
    end
end

function BigHead.update()
    if not Auth.can(1) then return end
    local chars = {}
    if LocalPlayer.Character then table.insert(chars, LocalPlayer.Character) end
    for _, t in ipairs(Targets.get()) do
        if t.isNPC then table.insert(chars, t.model) end
    end
    for _, c in ipairs(chars) do
        if Config.bighead.enabled then
            local s = math.clamp(Config.bighead.scale, Config.bighead.min, Config.bighead.max)
            applyHead(c, s)
        else
            restoreHead(c)
        end
    end
end

--==================================================================
-- Target selection
--==================================================================
local function nearestTarget(center2D, fov, maxDist, includeNPC, partName)
    local cam = Workspace.CurrentCamera
    if not cam then return nil end
    local best, bestScore = nil, math.huge
    local localPos = cam.CFrame.Position
    for _, t in ipairs(Targets.get()) do
        local m, isNPC = t.model, t.isNPC
        if (not isNPC) or includeNPC then
            local part = Util.getPart(m, partName)
            if part then
                local dist = (part.Position - localPos).Magnitude
                if dist <= maxDist then
                    local sp, on = cam:WorldToViewportPoint(part.Position)
                    if on and sp.Z > 0 then
                        local d2 = (Vector2.new(sp.X, sp.Y) - center2D).Magnitude
                        if d2 <= fov and d2 < bestScore then
                            bestScore = d2
                            best = { model = m, part = part, screen = Vector2.new(sp.X, sp.Y) }
                        end
                    end
                end
            end
        end
    end
    return best
end

--==================================================================
-- Aim
--==================================================================
local Aim = { target = nil }
function Aim.update()
    if not Config.aim.enabled or not Auth.can(1) then Aim.target = nil; return end
    local cam = Workspace.CurrentCamera
    if not cam then return end
    local vp = cam.ViewportSize
    local center = Vector2.new(vp.X/2, vp.Y/2)
    local t = nearestTarget(center, Config.aim.fov, Config.aim.maxDist, Config.aim.includeNPC, Config.aim.part)
    Aim.target = t
    if t then
        local goal = CFrame.new(cam.CFrame.Position, t.part.Position)
        cam.CFrame = cam.CFrame:Lerp(goal, Config.aim.smoothing)
    end
end

--==================================================================
-- Regular Aim
--==================================================================
local RegAim = { target = nil }
function RegAim.update()
    if not Config.regaim.enabled or not Auth.can(2) then RegAim.target = nil; return end
    local cam = Workspace.CurrentCamera
    if not cam then return end
    local vp = cam.ViewportSize
    local center = Vector2.new(vp.X/2, vp.Y/2)
    local t = nearestTarget(center, Config.regaim.fov, Config.regaim.maxDist, Config.regaim.includeNPC, Config.regaim.part)
    RegAim.target = t
    if t then
        local goal = CFrame.new(cam.CFrame.Position, t.part.Position)
        cam.CFrame = cam.CFrame:Lerp(goal, Config.regaim.smoothing)
    end
end

--==================================================================
-- SilentAim (chain: hookmetamethod -> manual metatable)
--==================================================================
local SilentAim = { target = nil, hooked = false, method = "none" }
local oldNamecall

local function silentTarget()
    if not Config.silent.enabled or not Auth.can(2) then return nil end
    local cam = Workspace.CurrentCamera
    if not cam then return nil end
    local vp = cam.ViewportSize
    local center = Vector2.new(vp.X/2, vp.Y/2)
    return nearestTarget(center, 180, Config.silent.maxDist, Config.silent.includeNPC, Config.silent.part)
end

local function rewriteArgs(self, method, ...)
    local args = {...}
    local t = SilentAim.target
    if not t or not t.part then return nil end
    local headPos = t.part.Position

    if method == "Raycast" and Config.silent.raycast then
        local origin, direction = args[1], args[2]
        if typeof(origin) == "Vector3" and typeof(direction) == "Vector3" and direction.Magnitude > 0.01 then
            local newDir = (headPos - origin)
            if newDir.Magnitude > 0.01 then
                args[2] = newDir.Unit * direction.Magnitude
                return args
            end
        end
        return nil
    end

    if (method == "FindPartOnRay" or method == "FindPartOnRayWithIgnoreList"
        or method == "FindPartOnRayWithWhitelist") and Config.silent.raycast then
        local ray = args[1]
        if typeof(ray) == "Ray" then
            local origin = ray.Origin
            local dir = (headPos - origin)
            if dir.Magnitude > 0.01 then
                args[1] = Ray.new(origin, dir.Unit * ray.Direction.Magnitude)
                return args
            end
        end
        return nil
    end

    if method == "FireServer" and Config.silent.remote then
        local changed = false
        for i, a in ipairs(args) do
            local ty = typeof(a)
            if ty == "Vector3" then
                args[i] = headPos
                changed = true
            elseif ty == "Instance" then
                if a:IsA("BasePart") and a:IsDescendantOf(t.model) then
                    args[i] = t.part
                    changed = true
                elseif a:IsA("Humanoid") and a.Parent == t.model then
                    args[i] = t.part
                    changed = true
                end
            end
        end
        if changed then return args end
        return nil
    end
    return nil
end

local function installHook()
    local env = (getgenv and getgenv()) or _G
    local hookmm = (type(hookmetamethod) == "function" and hookmetamethod)
        or (type(env.hookmetamethod) == "function" and env.hookmetamethod)
        or (syn and type(syn.hookmetamethod) == "function" and syn.hookmetamethod)
    local getncm = (type(getnamecallmethod) == "function" and getnamecallmethod)
        or (type(env.getnamecallmethod) == "function" and env.getnamecallmethod)
        or (syn and type(syn.getnamecallmethod) == "function" and syn.getnamecallmethod)

    local function handler(self, ...)
        if getgenv and getgenv().BAMN_SESSION ~= SESSION then
            return oldNamecall(self, ...)
        end
        local method = getncm and getncm() or ""
        if Config.silent.enabled and Auth.can(2) and SilentAim.target then
            local newArgs = rewriteArgs(self, method, ...)
            if newArgs then
                return oldNamecall(self, table.unpack(newArgs))
            end
        end
        return oldNamecall(self, ...)
    end

    if type(hookmm) == "function" then
        local ok, res = pcall(function() return hookmm(game, "__namecall", handler) end)
        if ok and type(res) == "function" then
            oldNamecall = res
            SilentAim.hooked = true
            SilentAim.method = "hookmetamethod"
            return true
        end
    end

    local grm = (type(getrawmetatable) == "function" and getrawmetatable)
        or (type(env.getrawmetatable) == "function" and env.getrawmetatable)
    local sr = (type(setreadonly) == "function" and setreadonly)
        or (type(env.setreadonly) == "function" and env.setreadonly)
    local nc = (type(newcclosure) == "function" and newcclosure)
        or (type(env.newcclosure) == "function" and env.newcclosure)

    if type(grm) == "function" and type(sr) == "function" then
        local ok, mt = pcall(grm, game)
        if ok and mt and mt.__namecall then
            pcall(sr, mt, false)
            oldNamecall = mt.__namecall
            local wrapped = handler
            if type(nc) == "function" then
                local ok2, c = pcall(nc, handler)
                if ok2 then wrapped = c end
            end
            mt.__namecall = wrapped
            pcall(sr, mt, true)
            SilentAim.hooked = true
            SilentAim.method = "metatable"
            return true
        end
    end
    return false
end

installHook()

function SilentAim.update()
    SilentAim.target = silentTarget()
end

--==================================================================
-- UI helpers
--==================================================================
local UI = {}
UI.gui = nil
UI.frame = nil
UI.contentFrames = {}
UI.activeTab = nil
UI.watermarkGui = nil
UI.watermarkFrame = nil
UI.fpsLabel = nil
UI.playersLabel = nil

local function make(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    if parent then o.Parent = parent end
    return o
end

local function corner(obj, r)
    return make("UICorner", { CornerRadius = UDim.new(0, r or 6) }, obj)
end

local function stroke(obj, color, thickness)
    return make("UIStroke", {
        Color = color or Color3.fromRGB(45,45,55),
        Thickness = thickness or 1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, obj)
end

local function makeToggle(parent, label, state, onChange)
    local row = make("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1 }, parent)
    make("TextLabel", {
        Size = UDim2.new(1, -64, 1, 0),
        BackgroundTransparency = 1,
        Text = label,
        TextColor3 = Color3.fromRGB(220,220,230),
        Font = Enum.Font.Gotham,
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local track = make("Frame", {
        Size = UDim2.new(0, 42, 0, 20),
        Position = UDim2.new(1, -42, 0.5, -10),
        BackgroundColor3 = state and Color3.fromRGB(220,45,45) or Color3.fromRGB(50,50,60),
        BorderSizePixel = 0,
    }, row)
    corner(track, 10)
    local knob = make("Frame", {
        Size = UDim2.new(0, 16, 0, 16),
        Position = UDim2.new(0, state and 24 or 2, 0.5, -8),
        BackgroundColor3 = Color3.fromRGB(240,240,245),
        BorderSizePixel = 0,
    }, track)
    corner(knob, 8)
    local btn = make("TextButton", {
        Size = UDim2.new(0, 42, 0, 20),
        Position = UDim2.new(1, -42, 0.5, -10),
        BackgroundTransparency = 1,
        Text = "",
    }, row)
    local on = state
    btn.MouseButton1Click:Connect(function()
        on = not on
        Util.tween(track, { BackgroundColor3 = on and Color3.fromRGB(220,45,45) or Color3.fromRGB(50,50,60) }, 0.15)
        Util.tween(knob, { Position = UDim2.new(0, on and 24 or 2, 0.5, -8) }, 0.15)
        onChange(on)
    end)
    return row
end

local function makeSlider(parent, label, min, max, value, onChange)
    local row = make("Frame", { Size = UDim2.new(1, 0, 0, 46), BackgroundTransparency = 1 }, parent)
    make("TextLabel", {
        Size = UDim2.new(1, -60, 0, 18),
        BackgroundTransparency = 1,
        Text = label,
        TextColor3 = Color3.fromRGB(220,220,230),
        Font = Enum.Font.Gotham,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local valBox = make("TextLabel", {
        Size = UDim2.new(0, 52, 0, 18),
        Position = UDim2.new(1, -52, 0, 0),
        BackgroundColor3 = Color3.fromRGB(32,32,40),
        Text = string.format("%.2f", value),
        TextColor3 = Color3.fromRGB(240,240,245),
        Font = Enum.Font.Gotham,
        TextSize = 12,
        BorderSizePixel = 0,
    }, row)
    corner(valBox, 4)
    local track = make("Frame", {
        Size = UDim2.new(1, 0, 0, 6),
        Position = UDim2.new(0, 0, 0, 28),
        BackgroundColor3 = Color3.fromRGB(45,45,55),
        BorderSizePixel = 0,
    }, row)
    corner(track, 3)
    local rel0 = (value - min) / (max - min)
    local fill = make("Frame", {
        Size = UDim2.new(rel0, 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(220,45,45),
        BorderSizePixel = 0,
    }, track)
    corner(fill, 3)
    local knob = make("Frame", {
        Size = UDim2.new(0, 12, 0, 12),
        Position = UDim2.new(rel0, -6, 0.5, -6),
        BackgroundColor3 = Color3.fromRGB(240,240,245),
        BorderSizePixel = 0,
    }, track)
    corner(knob, 6)

    local dragging = false
    local function setFromX(x)
        local rel = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local v = min + (max - min) * rel
        fill.Size = UDim2.new(rel, 0, 1, 0)
        knob.Position = UDim2.new(rel, -6, 0.5, -6)
        valBox.Text = string.format("%.2f", v)
        onChange(v)
    end
    track.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            setFromX(i.Position.X)
        end
    end)
    UserInputSvc.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end)
    UserInputSvc.InputChanged:Connect(function(i)
        if dragging and i.UserInputType == Enum.UserInputType.MouseMovement then
            setFromX(i.Position.X)
        end
    end)
    return row
end

local function makeTabs(parent, names, onSelect)
    local bar = make("Frame", {
        Size = UDim2.new(1, 0, 0, 34),
        Position = UDim2.new(0, 0, 0, 40),
        BackgroundColor3 = Color3.fromRGB(20,20,26),
        BorderSizePixel = 0,
    }, parent)
    make("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 2),
    }, bar)
    make("UIPadding", { PaddingLeft = UDim.new(0, 8) }, bar)
    make("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(40,40,52),
        BorderSizePixel = 0,
    }, bar)

    local buttons = {}
    local function setActive(name)
        for n, bb in pairs(buttons) do
            bb.TextColor3 = (n == name) and Color3.fromRGB(240,240,245) or Color3.fromRGB(140,140,155)
            local u = bb:FindFirstChild("Underline")
            if u then u.Visible = (n == name) end
        end
    end

    for i, name in ipairs(names) do
        local b = make("TextButton", {
            Size = UDim2.new(0, 78, 1, 0),
            BackgroundTransparency = 1,
            Text = name,
            TextColor3 = Color3.fromRGB(140,140,155),
            Font = Enum.Font.GothamBold,
            TextSize = 12,
            LayoutOrder = i,
        }, bar)
        local underline = make("Frame", {
            Name = "Underline",
            Size = UDim2.new(1, -12, 0, 2),
            Position = UDim2.new(0, 6, 1, -2),
            BackgroundColor3 = Color3.fromRGB(220,45,45),
            BorderSizePixel = 0,
            Visible = false,
        }, b)
        b.MouseEnter:Connect(function()
            if UI.activeTab ~= name then b.TextColor3 = Color3.fromRGB(200,200,210) end
        end)
        b.MouseLeave:Connect(function()
            if UI.activeTab ~= name then b.TextColor3 = Color3.fromRGB(140,140,155) end
        end)
        b.MouseButton1Click:Connect(function()
            UI.activeTab = name
            setActive(name)
            onSelect(name)
        end)
        buttons[name] = b
    end
    return bar, setActive
end

function UI.showTab(name)
    for n, cf in pairs(UI.contentFrames) do
        cf.Visible = (n == name)
    end
    UI.activeTab = name
end

--==================================================================
-- Key screen
--==================================================================
function UI.buildKeyScreen()
    local gui = make("ScreenGui", {
        Name = "BAMN_Key", ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, GUIPARENT)

    local frame = make("Frame", {
        Size = UDim2.new(0, 340, 0, 200),
        Position = UDim2.new(0.5, -170, 0.5, -100),
        BackgroundColor3 = Color3.fromRGB(16,16,20),
        BorderSizePixel = 0,
    }, gui)
    corner(frame, 10)
    stroke(frame, Color3.fromRGB(40,40,52), 1)

    make("TextLabel", {
        Size = UDim2.new(1, 0, 0, 44),
        BackgroundTransparency = 1,
        Text = "◆ BAMN 001",
        TextColor3 = Color3.fromRGB(220,45,45),
        Font = Enum.Font.GothamBold,
        TextSize = 20,
    }, frame)

    make("TextLabel", {
        Size = UDim2.new(1, 0, 0, 16),
        Position = UDim2.new(0, 0, 0, 44),
        BackgroundTransparency = 1,
        Text = "KEY REQUIRED",
        TextColor3 = Color3.fromRGB(120,120,135),
        Font = Enum.Font.Gotham,
        TextSize = 10,
    }, frame)

    local box = make("TextBox", {
        Size = UDim2.new(1, -40, 0, 36),
        Position = UDim2.new(0, 20, 0, 74),
        BackgroundColor3 = Color3.fromRGB(28,28,36),
        Text = "",
        PlaceholderText = "Enter key...",
        PlaceholderColor3 = Color3.fromRGB(90,90,105),
        TextColor3 = Color3.fromRGB(240,240,245),
        Font = Enum.Font.Gotham,
        TextSize = 14,
        BorderSizePixel = 0,
        ClearTextOnFocus = false,
    }, frame)
    corner(box, 6)
    stroke(box, Color3.fromRGB(45,45,55), 1)

    local status = make("TextLabel", {
        Size = UDim2.new(1, -40, 0, 18),
        Position = UDim2.new(0, 20, 0, 114),
        BackgroundTransparency = 1,
        Text = "",
        TextColor3 = Color3.fromRGB(255,90,90),
        Font = Enum.Font.Gotham,
        TextSize = 11,
    }, frame)

    local go = make("TextButton", {
        Size = UDim2.new(0, 140, 0, 36),
        Position = UDim2.new(0.5, -70, 0, 140),
        BackgroundColor3 = Color3.fromRGB(220,45,45),
        Text = "UNLOCK",
        TextColor3 = Color3.fromRGB(255,255,255),
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        BorderSizePixel = 0,
    }, frame)
    corner(go, 6)
    go.MouseEnter:Connect(function() Util.tween(go, { BackgroundColor3 = Color3.fromRGB(255,70,70) }, 0.15) end)
    go.MouseLeave:Connect(function() Util.tween(go, { BackgroundColor3 = Color3.fromRGB(220,45,45) }, 0.15) end)

    local function tryUnlock()
        local key = (box.Text:gsub("%s+", ""))
        local tier = Auth.validate(key)
        if tier > 0 then
            status.Text = "ACCESS: " .. (tier == 2 and "FULL" or "LIMITED")
            status.TextColor3 = Color3.fromRGB(90,220,120)
            task.delay(0.5, function()
                gui:Destroy()
                UI.buildMain()
                if Config.ui.watermark then UI.buildWatermark() end
            end)
        else
            status.Text = "INVALID KEY"
            status.TextColor3 = Color3.fromRGB(255,90,90)
        end
    end

    go.MouseButton1Click:Connect(tryUnlock)
    box.FocusLost:Connect(function(enter)
        if enter then tryUnlock() end
    end)
end

--==================================================================
-- Watermark
--==================================================================
function UI.buildWatermark()
    local gui = make("ScreenGui", {
        Name = "BAMN_WM", ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, GUIPARENT)
    UI.watermarkGui = gui
    local frame = make("Frame", {
        Size = UDim2.new(0, 220, 0, 26),
        Position = UDim2.new(0, 12, 0, 12),
        BackgroundColor3 = Color3.fromRGB(16,16,20),
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
    }, gui)
    corner(frame, 6)
    stroke(frame, Color3.fromRGB(60,30,30), 1)
    make("TextLabel", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Text = "◆ BAMN 001  |  " .. (Auth.tier == 2 and "FULL" or "LIMITED"),
        TextColor3 = Color3.fromRGB(230,60,60),
        Font = Enum.Font.GothamBold,
        TextSize = 11,
    }, frame)
    UI.watermarkFrame = frame
end

--==================================================================
-- Main panel
--==================================================================
function UI.buildMain()
    local gui = make("ScreenGui", {
        Name = "BAMN_Main", ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, GUIPARENT)
    UI.gui = gui

    local frame = make("Frame", {
        Size = UDim2.new(0, 420, 0, 560),
        Position = UDim2.new(0.5, -210, 0.5, -280),
        BackgroundColor3 = Color3.fromRGB(16,16,20),
        BorderSizePixel = 0,
    }, gui)
    corner(frame, 10)
    stroke(frame, Color3.fromRGB(40,40,52), 1)
    UI.frame = frame

    -- Title bar
    local titleBar = make("Frame", {
        Size = UDim2.new(1, 0, 0, 40),
        BackgroundColor3 = Color3.fromRGB(22,22,28),
        BorderSizePixel = 0,
    }, frame)
    corner(titleBar, 10)
    make("Frame", {
        Size = UDim2.new(1, 0, 0, 10),
        Position = UDim2.new(0, 0, 1, -10),
        BackgroundColor3 = Color3.fromRGB(22,22,28),
        BorderSizePixel = 0,
    }, titleBar)

    make("TextLabel", {
        Size = UDim2.new(0, 200, 1, 0),
        Position = UDim2.new(0, 14, 0, 0),
        BackgroundTransparency = 1,
        Text = "◆ BAMN 001",
        TextColor3 = Color3.fromRGB(220,45,45),
        Font = Enum.Font.GothamBold,
        TextSize = 15,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, titleBar)

    local tierBadge = make("TextLabel", {
        Size = UDim2.new(0, 76, 0, 20),
        Position = UDim2.new(1, -136, 0.5, -10),
        BackgroundColor3 = Color3.fromRGB(30,30,40),
        Text = Auth.tier == 2 and "FULL" or "LIMITED",
        TextColor3 = Auth.tier == 2 and Color3.fromRGB(120,220,120) or Color3.fromRGB(255,180,60),
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        BorderSizePixel = 0,
    }, titleBar)
    corner(tierBadge, 4)

    local minBtn = make("TextButton", {
        Size = UDim2.new(0, 26, 0, 26),
        Position = UDim2.new(1, -56, 0.5, -13),
        BackgroundTransparency = 1,
        Text = "—",
        TextColor3 = Color3.fromRGB(180,180,190),
        Font = Enum.Font.GothamBold,
        TextSize = 16,
    }, titleBar)
    local closeBtn = make("TextButton", {
        Size = UDim2.new(0, 26, 0, 26),
        Position = UDim2.new(1, -28, 0.5, -13),
        BackgroundTransparency = 1,
        Text = "✕",
        TextColor3 = Color3.fromRGB(200,60,60),
        Font = Enum.Font.GothamBold,
        TextSize = 14,
    }, titleBar)

    minBtn.MouseButton1Click:Connect(function()
        frame.Size = frame.Size.Y.Offset > 100 and UDim2.new(0, 420, 0, 40) or UDim2.new(0, 420, 0, 560)
    end)

    closeBtn.MouseButton1Click:Connect(function()
        Config.esp.enabled = false
        Config.bighead.enabled = false
        Config.aim.enabled = false
        Config.regaim.enabled = false
        Config.silent.enabled = false
        pcall(BigHead.update)
        ESP.clearAll()
        gui:Destroy()
        if UI.watermarkGui then UI.watermarkGui:Destroy() end
    end)

    -- Drag
    local dragging, dragStart, startPos
    titleBar.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            dragStart = i.Position
            startPos = frame.Position
        end
    end)
    UserInputSvc.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end)
    UserInputSvc.InputChanged:Connect(function(i)
        if dragging and i.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = i.Position - dragStart
            frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X,
                                       startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end)

    -- Tabs
    local tabNames = {"ESP", "AIM", "MISC"}
    if Auth.can(2) then
        tabNames = {"ESP", "AIM", "SILENT", "MISC"}
    end
    local tabBar, setTabActive = makeTabs(frame, tabNames, function(name)
        UI.showTab(name)
    end)

    -- Content
    local contentHolder = make("Frame", {
        Size = UDim2.new(1, 0, 1, -100),
        Position = UDim2.new(0, 0, 0, 74),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
    }, frame)

    UI.contentFrames = {}
    for _, name in ipairs(tabNames) do
        local cf = make("ScrollingFrame", {
            Size = UDim2.new(1, -16, 1, -16),
            Position = UDim2.new(0, 8, 0, 8),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ScrollBarThickness = 3,
            ScrollBarImageColor3 = Color3.fromRGB(220,45,45),
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            Visible = false,
        }, contentHolder)
        make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, cf)
        make("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 8) }, cf)
        UI.contentFrames[name] = cf
    end

    -- Status bar
    local statusBar = make("Frame", {
        Size = UDim2.new(1, 0, 0, 26),
        Position = UDim2.new(0, 0, 1, -26),
        BackgroundColor3 = Color3.fromRGB(20,20,26),
        BorderSizePixel = 0,
    }, frame)
    make("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 0, 0),
        BackgroundColor3 = Color3.fromRGB(40,40,52),
        BorderSizePixel = 0,
    }, statusBar)
    make("Frame", {
        Size = UDim2.new(1, 0, 0, 10),
        Position = UDim2.new(0, 0, 1, -10),
        BackgroundColor3 = Color3.fromRGB(20,20,26),
        BorderSizePixel = 0,
    }, statusBar)

    UI.fpsLabel = make("TextLabel", {
        Size = UDim2.new(0, 80, 1, 0),
        Position = UDim2.new(0, 12, 0, 0),
        BackgroundTransparency = 1,
        Text = "60 FPS",
        TextColor3 = Color3.fromRGB(140,140,155),
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, statusBar)
    UI.playersLabel = make("TextLabel", {
        Size = UDim2.new(0, 100, 1, 0),
        Position = UDim2.new(1, -112, 0, 0),
        BackgroundTransparency = 1,
        Text = #Players:GetPlayers() .. " players",
        TextColor3 = Color3.fromRGB(140,140,155),
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Right,
    }, statusBar)

    -- ESP tab
    local esp = UI.contentFrames["ESP"]
    makeToggle(esp, "ESP Enabled", Config.esp.enabled, function(v) Config.esp.enabled = v end)
    makeToggle(esp, "Players", Config.esp.players, function(v) Config.esp.players = v end)
    makeToggle(esp, "NPC / AI", Config.esp.npcs, function(v) Config.esp.npcs = v end)
    makeToggle(esp, "Chams", Config.esp.chams, function(v) Config.esp.chams = v end)
    makeToggle(esp, "Names", Config.esp.names, function(v) Config.esp.names = v end)
    makeToggle(esp, "Health Bar", Config.esp.health, function(v) Config.esp.health = v end)
    makeToggle(esp, "Distance", Config.esp.distance, function(v) Config.esp.distance = v end)
    makeToggle(esp, "Boxes", Config.esp.box, function(v) Config.esp.box = v end)
    makeToggle(esp, "Tracers", Config.esp.tracers, function(v) Config.esp.tracers = v end)
    makeToggle(esp, "Team Colors", Config.esp.team, function(v) Config.esp.team = v end)
    makeSlider(esp, "Max Distance", 50, 2000, Config.esp.maxDist, function(v) Config.esp.maxDist = v end)
    makeSlider(esp, "Chams Transparency", 0, 1, Config.esp.transparency, function(v) Config.esp.transparency = v end)

    -- AIM tab
    local aim = UI.contentFrames["AIM"]
    makeToggle(aim, "Aim Assist", Config.aim.enabled, function(v) Config.aim.enabled = v end)
    makeSlider(aim, "Smoothing", 0.02, 1.0, Config.aim.smoothing, function(v) Config.aim.smoothing = v end)
    makeSlider(aim, "FOV", 10, 400, Config.aim.fov, function(v) Config.aim.fov = v end)
    makeSlider(aim, "Max Distance", 50, 1000, Config.aim.maxDist, function(v) Config.aim.maxDist = v end)
    makeToggle(aim, "Include NPC", Config.aim.includeNPC, function(v) Config.aim.includeNPC = v end)
    if Auth.can(2) then
        makeToggle(aim, "Regular Aim", Config.regaim.enabled, function(v) Config.regaim.enabled = v end)
        makeSlider(aim, "Reg. Smoothing", 0.02, 1.0, Config.regaim.smoothing, function(v) Config.regaim.smoothing = v end)
        makeSlider(aim, "Reg. FOV", 10, 400, Config.regaim.fov, function(v) Config.regaim.fov = v end)
    end

    -- SILENT tab (tier 2)
    if Auth.can(2) then
        local sa = UI.contentFrames["SILENT"]
        makeToggle(sa, "Silent Aim", Config.silent.enabled, function(v) Config.silent.enabled = v end)
        makeToggle(sa, "Raycast Hook", Config.silent.raycast, function(v) Config.silent.raycast = v end)
        makeToggle(sa, "Remote Hook", Config.silent.remote, function(v) Config.silent.remote = v end)
        makeToggle(sa, "Include NPC", Config.silent.includeNPC, function(v) Config.silent.includeNPC = v end)
        makeSlider(sa, "Max Distance", 50, 1000, Config.silent.maxDist, function(v) Config.silent.maxDist = v end)
        make("TextLabel", {
            Size = UDim2.new(1, 0, 0, 24),
            BackgroundTransparency = 1,
            Text = "Hook: " .. (SilentAim.hooked and ("ACTIVE (" .. SilentAim.method .. ")") or "UNSUPPORTED"),
            TextColor3 = SilentAim.hooked and Color3.fromRGB(100,220,120) or Color3.fromRGB(255,90,90),
            Font = Enum.Font.Gotham,
            TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, sa)
    end

    -- MISC tab
    local misc = UI.contentFrames["MISC"]
    makeToggle(misc, "Big Head", Config.bighead.enabled, function(v) Config.bighead.enabled = v end)
    makeSlider(misc, "Head Scale", Config.bighead.min, Config.bighead.max, Config.bighead.scale, function(v) Config.bighead.scale = v end)

    local resetBtn = make("TextButton", {
        Size = UDim2.new(1, 0, 0, 32),
        BackgroundColor3 = Color3.fromRGB(60,30,30),
        Text = "RESET SETTINGS",
        TextColor3 = Color3.fromRGB(240,240,240),
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        BorderSizePixel = 0,
    }, misc)
    corner(resetBtn, 6)
    resetBtn.MouseButton1Click:Connect(function()
        gui:Destroy()
        ESP.clearAll()
        task.wait(0.05)
        UI.buildMain()
    end)

    -- Initial tab
    UI.showTab(tabNames[1])
    setTabActive(tabNames[1])

    -- Keybind toggle
    UserInputSvc.InputBegan:Connect(function(input, processed)
        if processed then return end
        if input.KeyCode == Config.ui.keybind then
            frame.Visible = not frame.Visible
        end
