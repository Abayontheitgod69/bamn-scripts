--==================================================================
-- BY ANY MEANS NECESSARY 001
-- Solara / Luau executor build. R15. Local key auth.
--==================================================================

local Players        = game:GetService("Players")
local RunService     = game:GetService("RunService")
local CollectionSvc  = game:GetService("CollectionService")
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
-- MODULE: Config
--==================================================================
local Config = {
    keys = {
        ["BAMN"]             = 1,
        ["BY-ANY-MEANS-001"] = 2,
    },
    esp = {
        enabled = true, players = true, npcs = true,
        chams = true, names = true, health = true,
        distance = true, box = true, team = false,
        maxDist = 1000,
        color = Color3.fromRGB(255, 45, 45),
        npcColor = Color3.fromRGB(255, 160, 40),
        teamColor = Color3.fromRGB(70, 200, 255),
        transparency = 0.55,
    },
    bighead = { enabled = false, scale = 1.5, min = 0.5, max = 4.0 },
    aim = { enabled = false, smoothing = 0.25, fov = 120, maxDist = 500,
            includeNPC = true, part = "Head" },
    regaim = { enabled = false, smoothing = 0.40, fov = 80, maxDist = 400,
               includeNPC = true, part = "Head" },
    silent = { enabled = false, raycast = true, remote = true,
               maxDist = 600, includeNPC = true, part = "Head" },
}

--==================================================================
-- MODULE: Util
--==================================================================
local Util = {}

function Util.isNPC(model)
    if not model or not model:IsA("Model") then return false end
    local hum = model:FindFirstChildOfClass("Humanoid")
    if not hum then return false end
    return Players:GetPlayerFromCharacter(model) == nil
end

function Util.getHead(model)
    return model:FindFirstChild("Head")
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

local Connections = {}
function Util.bind(signal, fn)
    local c = signal:Connect(fn)
    table.insert(Connections, c)
    return c
end

--==================================================================
-- MODULE: Targets (cached scan for players + nested NPCs)
--==================================================================
local Targets = { list = {}, nextScan = 0 }

function Targets.refresh()
    local out = {}
    local seen = {}
    -- Players
    for _, p in ipairs(Players:GetPlayers()) do
        local ch = p.Character
        if ch and ch ~= LocalPlayer.Character and Util.alive(ch) then
            seen[ch] = true
            table.insert(out, { model = ch, isNPC = false })
        end
    end
    -- NPCs anywhere in Workspace (folders included)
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
-- MODULE: Auth
--==================================================================
local Auth = { tier = 0 }

function Auth.validate(key)
    local t = Config.keys[key]
    if t then Auth.tier = t; return t end
    return 0
end

function Auth.can(tier) return Auth.tier >= tier end

--==================================================================
-- MODULE: ESP
--==================================================================
local ESP = { drawings = {}, folder = nil }
ESP.folder = Instance.new("Folder")
ESP.folder.Name = "BAMN_ESP"
ESP.folder.Parent = GUIPARENT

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
    local hl     = Instance.new("Highlight")
    hl.Name       = "BAMN_HL"
    hl.FillColor  = isNPC and Config.esp.npcColor or Config.esp.color
    hl.OutlineColor = Color3.fromRGB(0,0,0)
    hl.FillTransparency = Config.esp.transparency
    hl.DepthMode  = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Parent     = ESP.folder
    local entry = { box = box, name = name, dist = dist, health = health, hl = hl, model = model }
    ESP.drawings[model] = entry
    return entry
end

function ESP.destroy(model)
    local e = ESP.drawings[model]
    if not e then return end
    for _, d in pairs(e) do
        if typeof(d) == "Instance" then d:Destroy()
        elseif d and d.Remove then pcall(function() d:Remove() end) end
    end
    ESP.drawings[model] = nil
end

function ESP.clearAll()
    for model in pairs(ESP.drawings) do ESP.destroy(model) end
    ESP.drawings = {}
end

local function project(pos)
    local cam = Workspace.CurrentCamera
    if not cam then return nil end
    local sp, on = cam:WorldToViewportPoint(pos)
    return Vector2.new(sp.X, sp.Y), on, sp.Z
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

    for m in pairs(ESP.drawings) do
        if not seen[m] then ESP.destroy(m) end
    end

    for m, isNPC in pairs(seen) do
        local e = ESP.drawings[m] or ESP.build(m, isNPC)
        local head = Util.getHead(m)
        local root = m:FindFirstChild("HumanoidRootPart") or head
        if head and root then
            local headPos = head.Position
            local rootPos = root.Position
            local distStuds = (rootPos - localPos).Magnitude
            local visible = distStuds <= Config.esp.maxDist

            if not visible then
                if e.box then e.box.Visible = false end
                if e.name then e.name.Visible = false end
                if e.dist then e.dist.Visible = false end
                if e.health then e.health.Visible = false end
                if e.hl then e.hl.Enabled = false end
            else
                local headTop = headPos + Vector3.new(0, head.Size.Y/2, 0)
                local feet    = rootPos - Vector3.new(0, 2.5, 0)
                local hTop, on1 = project(headTop)
                local hBot, on2 = project(feet)
                if hTop and hBot and on1 and on2 then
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
                        e.name.Size = 14
                        e.name.Center = true
                        e.name.Outline = true
                        e.name.Position = Vector2.new(hTop.X, y - 16)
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
                        local hp = hum and (hum.Health / math.max(hum.MaxHealth,1)) or 1
                        e.health.Visible = Config.esp.health
                        e.health.Color = hp > 0.5 and Color3.fromRGB(60,220,80) or Color3.fromRGB(230,60,60)
                        e.health.Thickness = 2
                        e.health.From = Vector2.new(x - 5, y + h)
                        e.health.To   = Vector2.new(x - 5, y + h - (h * hp))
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
-- MODULE: BigHead
--==================================================================
local BigHead = { orig = {}, neckC0 = {} }

local function applyHead(char, scale)
    local head = char:FindFirstChild("Head")
    if not head then return end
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
    local head = char:FindFirstChild("Head")
    if not head then return end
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
-- MODULE: Target selection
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
                    if on then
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
-- MODULE: AimAssist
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
-- MODULE: RegularAim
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
-- MODULE: SilentAim (unified __namecall hook, safe install)
--==================================================================
local SilentAim = { target = nil, hooked = false }
local oldNamecall

local function silentTarget()
    if not Config.silent.enabled or not Auth.can(2) then return nil end
    local cam = Workspace.CurrentCamera
    if not cam then return nil end
    local vp = cam.ViewportSize
    local center = Vector2.new(vp.X/2, vp.Y/2)
    return nearestTarget(center, 180, Config.silent.maxDist, Config.silent.includeNPC, Config.silent.part)
end

do
    local env = (getgenv and getgenv()) or _G
    local hookmm = (type(hookmetamethod) == "function" and hookmetamethod)
        or (type(env.hookmetamethod) == "function" and env.hookmetamethod)
        or (syn and type(syn.hookmetamethod) == "function" and syn.hookmetamethod)
    local getncm = (type(getnamecallmethod) == "function" and getnamecallmethod)
        or (type(env.getnamecallmethod) == "function" and env.getnamecallmethod)
        or (syn and type(syn.getnamecallmethod) == "function" and syn.getnamecallmethod)

    if type(hookmm) == "function" then
        local ok, res = pcall(function()
            return hookmm(game, "__namecall", function(self, ...)
                local method = getncm and getncm() or ""
                if Config.silent.enabled and Auth.can(2) then
                    local t = SilentAim.target
                    if t and t.part then
                        local headPos = t.part.Position

                        if method == "Raycast" and Config.silent.raycast then
                            local args = {...}
                            local origin, direction = args[1], args[2]
                            if typeof(origin) == "Vector3" and typeof(direction) == "Vector3" and direction.Magnitude > 0.01 then
                                local newDir = (headPos - origin)
                                if newDir.Magnitude > 0.01 then
                                    args[2] = newDir.Unit * direction.Magnitude
                                    return oldNamecall(self, table.unpack(args))
                                end
                            end

                        elseif (method == "FindPartOnRay"
                            or method == "FindPartOnRayWithIgnoreList"
                            or method == "FindPartOnRayWithWhitelist") and Config.silent.raycast then
                            local args = {...}
                            local ray = args[1]
                            if typeof(ray) == "Ray" then
                                local origin = ray.Origin
                                local dir = (headPos - origin)
                                if dir.Magnitude > 0.01 then
                                    args[1] = Ray.new(origin, dir.Unit * ray.Direction.Magnitude)
                                    return oldNamecall(self, table.unpack(args))
                                end
                            end

                        elseif method == "FireServer" and Config.silent.remote then
                            local args = {...}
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
                            if changed then
                                return oldNamecall(self, table.unpack(args))
                            end
                        end
                    end
                end
                return oldNamecall(self, ...)
            end)
        end)
        if ok and type(res) == "function" then
            oldNamecall = res
            SilentAim.hooked = true
        end
    end
end

function SilentAim.update()
    SilentAim.target = silentTarget()
end

--==================================================================
-- MODULE: UI
--==================================================================
local UI = {}

local function make(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    if parent then o.Parent = parent end
    return o
end

local function makeToggle(parent, label, state, onChange)
    local row = make("Frame", {Size=UDim2.new(1,0,0,26), BackgroundTransparency=1}, parent)
    make("TextLabel", {Size=UDim2.new(1,-40,1,0), BackgroundTransparency=1,
        Text=label, TextColor3=Color3.fromRGB(220,220,220), Font=Enum.Font.Gotham, TextSize=14,
        TextXAlignment=Enum.TextXAlignment.Left}, row)
    local btn = make("TextButton", {Size=UDim2.new(0,34,0,20), Position=UDim2.new(1,-34,0,3),
        BackgroundColor3=state and Color3.fromRGB(200,40,40) or Color3.fromRGB(50,50,55),
        Text=state and "ON" or "OFF", TextColor3=Color3.fromRGB(240,240,240),
        Font=Enum.Font.GothamBold, TextSize=11, BorderSizePixel=0}, row)
    local on = state
    btn.MouseButton1Click:Connect(function()
        on = not on
        btn.Text = on and "ON" or "OFF"
        btn.BackgroundColor3 = on and Color3.fromRGB(200,40,40) or Color3.fromRGB(50,50,55)
        onChange(on)
    end)
    return row
end

local function makeSlider(parent, label, min, max, value, onChange)
    local row = make("Frame", {Size=UDim2.new(1,0,0,40), BackgroundTransparency=1}, parent)
    local lbl = make("TextLabel", {Size=UDim2.new(1,0,0,18), BackgroundTransparency=1,
        Text=label .. " : " .. string.format("%.2f", value), TextColor3=Color3.fromRGB(220,220,220),
        Font=Enum.Font.Gotham, TextSize=13, TextXAlignment=Enum.TextXAlignment.Left}, row)
    local track = make("Frame", {Size=UDim2.new(1,0,0,6), Position=UDim2.new(0,0,0,26),
        BackgroundColor3=Color3.fromRGB(60,60,66), BorderSizePixel=0}, row)
    local fill = make("Frame", {Size=UDim2.new((value-min)/(max-min),0,1,0),
        BackgroundColor3=Color3.fromRGB(200,40,40), BorderSizePixel=0}, track)
    local knob = make("Frame", {Size=UDim2.new(0,10,0,14), Position=UDim2.new((value-min)/(max-min),-5,-0.5,0),
        BackgroundColor3=Color3.fromRGB(240,240,240), BorderSizePixel=0}, track)
    local dragging = false
    local function setFromX(x)
        local rel = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local v = min + (max - min) * rel
        fill.Size = UDim2.new(rel,0,1,0)
        knob.Position = UDim2.new(rel,-5,-0.5,0)
        lbl.Text = label .. " : " .. string.format("%.2f", v)
        onChange(v)
    end
    track.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then dragging = true end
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

local function makeSection(parent, title, defaultOpen)
    local holder = make("Frame", {Size=UDim2.new(1,0,0,26), BackgroundColor3=Color3.fromRGB(28,28,32),
        BorderSizePixel=0, ClipsDescendants=true}, parent)
    local hdr = make("TextButton", {Size=UDim2.new(1,0,0,26), BackgroundColor3=Color3.fromRGB(38,38,44),
        Text="  " .. title, TextColor3=Color3.fromRGB(230,230,230),
        Font=Enum.Font.GothamBold, TextSize=13, TextXAlignment=Enum.TextXAlignment.Left,
        BorderSizePixel=0}, holder)
    local content = make("Frame", {Size=UDim2.new(1,-12,0,0), Position=UDim2.new(0,6,0,28),
        BackgroundTransparency=1}, holder)
    make("UIListLayout", {SortOrder=Enum.SortOrder.LayoutOrder, Padding=UDim.new(0,4)}, content)
    local open = defaultOpen or false
    local function refresh()
        local total = 0
        for _, c in ipairs(content:GetChildren()) do
            if c:IsA("Frame") and c.Visible then total = total + c.Size.Y.Offset + 4 end
        end
        content.Visible = open
        holder.Size = UDim2.new(1,0,0, open and (28 + total + 4) or 26)
    end
    hdr.MouseButton1Click:Connect(function()
        open = not open
        refresh()
    end)
    content.ChildAdded:Connect(function() task.defer(refresh) end)
    content.ChildRemoved:Connect(refresh)
    refresh()
    return content
end

function UI.build()
    local keyGui = make("ScreenGui", {Name="BAMN_Key", ResetOnSpawn=false, ZIndexBehavior=Enum.ZIndexBehavior.Sibling}, GUIPARENT)
    local keyFrame = make("Frame", {Size=UDim2.new(0,320,0,170), Position=UDim2.new(0.5,-160,0.5,-85),
        BackgroundColor3=Color3.fromRGB(20,20,24), BorderSizePixel=0}, keyGui)
    make("UICorner", {CornerRadius=UDim.new(0,6)}, keyFrame)
    make("TextLabel", {Size=UDim2.new(1,0,0,40), BackgroundTransparency=1,
        Text="BY ANY MEANS NECESSARY 001", TextColor3=Color3.fromRGB(220,50,50),
        Font=Enum.Font.GothamBold, TextSize=16}, keyFrame)
    local box = make("TextBox", {Size=UDim2.new(1,-40,0,36), Position=UDim2.new(0,20,0,55),
        BackgroundColor3=Color3.fromRGB(36,36,42), Text="", PlaceholderText="Enter key...",
        TextColor3=Color3.fromRGB(240,240,240), Font=Enum.Font.Gotham, TextSize=14,
        BorderSizePixel=0}, keyFrame)
    local status = make("TextLabel", {Size=UDim2.new(1,-40,0,20), Position=UDim2.new(0,20,0,95),
        BackgroundTransparency=1, Text="", TextColor3=Color3.fromRGB(255,90,90),
        Font=Enum.Font.Gotham, TextSize=12}, keyFrame)
    local go = make("TextButton", {Size=UDim2.new(0,120,0,32), Position=UDim2.new(0.5,-60,0,125),
        BackgroundColor3=Color3.fromRGB(200,40,40), Text="UNLOCK", TextColor3=Color3.fromRGB(255,255,255),
        Font=Enum.Font.GothamBold, TextSize=13, BorderSizePixel=0}, keyFrame)
    make("UICorner", {CornerRadius=UDim.new(0,4)}, go)

    go.MouseButton1Click:Connect(function()
        local tier = Auth.validate(box.Text)
        if tier > 0 then
            status.Text = "ACCESS: " .. (tier == 2 and "FULL" or "LIMITED")
            status.TextColor3 = Color3.fromRGB(90,220,120)
            task.delay(0.5, function()
                keyGui:Destroy()
                UI.buildMain()
            end)
        else
            status.Text = "INVALID KEY"
            status.TextColor3 = Color3.fromRGB(255,90,90)
        end
    end)
end

function UI.buildMain()
    local gui = make("ScreenGui", {Name="BAMN_Main", ResetOnSpawn=false, ZIndexBehavior=Enum.ZIndexBehavior.Sibling}, GUIPARENT)
    local frame = make("Frame", {Size=UDim2.new(0,320,0,480), Position=UDim2.new(0.5,-160,0.5,-240),
        BackgroundColor3=Color3.fromRGB(18,18,22), BorderSizePixel=0}, gui)
    make("UICorner", {CornerRadius=UDim.new(0,6)}, frame)

    local titleBar = make("Frame", {Size=UDim2.new(1,0,0,32), BackgroundColor3=Color3.fromRGB(26,26,30),
        BorderSizePixel=0}, frame)
    make("TextLabel", {Size=UDim2.new(1,-80,1,0), Position=UDim2.new(0,10,0,0),
        BackgroundTransparency=1, Text="BY ANY MEANS NECESSARY 001",
        TextColor3=Color3.fromRGB(230,60,60), Font=Enum.Font.GothamBold, TextSize=13,
        TextXAlignment=Enum.TextXAlignment.Left}, titleBar)
    make("TextLabel", {Size=UDim2.new(0,80,1,0), Position=UDim2.new(1,-80,0,0),
        BackgroundTransparency=1, Text=Auth.tier == 2 and "FULL" or "LIMITED",
        TextColor3=Color3.fromRGB(120,200,255), Font=Enum.Font.Gotham, TextSize=11}, titleBar)
    local closeBtn = make("TextButton", {Size=UDim2.new(0,28,0,28), Position=UDim2.new(1,-30,0,2),
        BackgroundTransparency=1, Text="X", TextColor3=Color3.fromRGB(200,60,60),
        Font=Enum.Font.GothamBold, TextSize=16}, titleBar)
    closeBtn.MouseButton1Click:Connect(function() gui:Destroy() end)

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

    local scroll = make("ScrollingFrame", {Size=UDim2.new(1,-12,1,-42), Position=UDim2.new(0,6,0,38),
        BackgroundTransparency=1, BorderSizePixel=0, ScrollBarThickness=4,
        CanvasSize=UDim2.new(0,0,0,0), AutomaticCanvasSize=Enum.AutomaticSize.Y}, frame)
    make("UIListLayout", {SortOrder=Enum.SortOrder.LayoutOrder, Padding=UDim.new(0,6)}, scroll)

    local espSec = makeSection(scroll, "ESP / CHAMS", true)
    makeToggle(espSec, "ESP Enabled", Config.esp.enabled, function(v) Config.esp.enabled = v end)
    makeToggle(espSec, "Players", Config.esp.players, function(v) Config.esp.players = v end)
    makeToggle(espSec, "NPC / AI", Config.esp.npcs, function(v) Config.esp.npcs = v end)
    makeToggle(espSec, "Chams", Config.esp.chams, function(v) Config.esp.chams = v end)
    makeToggle(espSec, "Names", Config.esp.names, function(v) Config.esp.names = v end)
    makeToggle(espSec, "Health Bar", Config.esp.health, function(v) Config.esp.health = v end)
    makeToggle(espSec, "Distance", Config.esp.distance, function(v) Config.esp.distance = v end)
    makeToggle(espSec, "Boxes", Config.esp.box, function(v) Config.esp.box = v end)
    makeToggle(espSec, "Team Colors", Config.esp.team, function(v) Config.esp.team = v end)
    makeSlider(espSec, "Max Distance", 50, 2000, Config.esp.maxDist, function(v) Config.esp.maxDist = v end)
    makeSlider(espSec, "Chams Transparency", 0, 1, Config.esp.transparency, function(v) Config.esp.transparency = v end)

    local bhSec = makeSection(scroll, "BIG HEAD", false)
    makeToggle(bhSec, "Enabled", Config.bighead.enabled, function(v) Config.bighead.enabled = v end)
    makeSlider(bhSec, "Scale", Config.bighead.min, Config.bighead.max, Config.bighead.scale,
        function(v) Config.bighead.scale = v end)

    local aimSec = makeSection(scroll, "AIM ASSIST", false)
    makeToggle(aimSec, "Enabled", Config.aim.enabled, function(v) Config.aim.enabled = v end)
    makeSlider(aimSec, "Smoothing", 0.02, 1.0, Config.aim.smoothing, function(v) Config.aim.smoothing = v end)
    makeSlider(aimSec, "FOV", 10, 400, Config.aim.fov, function(v) Config.aim.fov = v end)
    makeSlider(aimSec, "Max Distance", 50, 1000, Config.aim.maxDist, function(v) Config.aim.maxDist = v end)
    makeToggle(aimSec, "Include NPC", Config.aim.includeNPC, function(v) Config.aim.includeNPC = v end)

    if Auth.can(2) then
        local raSec = makeSection(scroll, "REGULAR AIM", false)
        makeToggle(raSec, "Enabled", Config.regaim.enabled, function(v) Config.regaim.enabled = v end)
        makeSlider(raSec, "Smoothing", 0.02, 1.0, Config.regaim.smoothing, function(v) Config.regaim.smoothing = v end)
        makeSlider(raSec, "FOV", 10, 400, Config.regaim.fov, function(v) Config.regaim.fov = v end)
        makeSlider(raSec, "Max Distance", 50, 1000, Config.regaim.maxDist, function(v) Config.regaim.maxDist = v end)
        makeToggle(raSec, "Include NPC", Config.regaim.includeNPC, function(v) Config.regaim.includeNPC = v end)

        local saSec = makeSection(scroll, "SILENT AIM", false)
        makeToggle(saSec, "Enabled", Config.silent.enabled, function(v) Config.silent.enabled = v end)
        makeToggle(saSec, "Raycast Hook", Config.silent.raycast, function(v) Config.silent.raycast = v end)
        makeToggle(saSec, "Remote Hook", Config.silent.remote, function(v) Config.silent.remote = v end)
        makeToggle(saSec, "Include NPC", Config.silent.includeNPC, function(v) Config.silent.includeNPC = v end)
        makeSlider(saSec, "Max Distance", 50, 1000, Config.silent.maxDist, function(v) Config.silent.maxDist = v end)
    end

    local resetRow = make("Frame", {Size=UDim2.new(1,0,0,28), BackgroundTransparency=1}, scroll)
    local resetBtn = make("TextButton", {Size=UDim2.new(1,0,1,0), BackgroundColor3=Color3.fromRGB(60,30,30),
        Text="RESET SETTINGS", TextColor3=Color3.fromRGB(240,240,240), Font=Enum.Font.GothamBold,
        TextSize=12, BorderSizePixel=0}, resetRow)
    make("UICorner", {CornerRadius=UDim.new(0,4)}, resetBtn)
    resetBtn.MouseButton1Click:Connect(function()
        gui:Destroy()
        ESP.clearAll()
        task.wait(0.1)
        UI.buildMain()
    end)
end

--==================================================================
-- Boot
--==================================================================
UI.build()

RunService.RenderStepped:Connect(function()
    if Auth.tier == 0 then return end
    pcall(ESP.update)
    pcall(BigHead.update)
    pcall(Aim.update)
    pcall(RegAim.update)
    pcall(SilentAim.update)
end)
