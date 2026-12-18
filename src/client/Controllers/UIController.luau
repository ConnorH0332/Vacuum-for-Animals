--!strict
-- UI root, modal routing (at most one transactional modal), toasts and
-- banners. Opening any modal suspends suction on client and server.

local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Protocol = require(Shared.Protocol)

local Client = script.Parent.Parent
local Kit = require(Client.UI.Kit)
local Net = require(script.Parent.Net)
local StateController = require(script.Parent.StateController)

local Col = Kit.Theme.Colors

-- Accurate recovery status for a frozen session (V02).
local FROZEN_TEXT: { [string]: string } = {
	lease_expiring = "Saving is paused while storage reconnects. Your progress is kept; rejoin to keep playing.",
	lease_lost = "Your sanctuary was opened in another server. Please rejoin.",
	stale = "Your sanctuary was updated elsewhere. Please rejoin.",
	corrupt = "We couldn't save safely. Nothing was overwritten; please rejoin.",
	default = "Saving is paused. Your progress is kept; please rejoin to keep playing safely.",
}

local UIController = {}
UIController.gui = nil :: ScreenGui?
UIController.panels = {} :: { [string]: any }
UIController.current = nil :: string?

local modalChanged = Instance.new("BindableEvent")
UIController.ModalChanged = modalChanged.Event

local STATIONS = { workshop = true, exchange = true, pen = true, collector = true }
local openedAt: Vector3? = nil

local toastHolder: Frame
local bannerLabel: TextLabel
local bannerFrame: Frame
local recentToasts: { [string]: number } = {}

local bannerKind: string? = nil
local bannerHasText = false
local bannerTucked = false -- compact screen with a panel open

local function applyBannerVisibility()
	local urgent = bannerKind == "error" or bannerKind == "fatal" or bannerKind == "warning"
	bannerFrame.Visible = bannerHasText and (urgent or not bannerTucked)
end


function UIController.reducedMotion(): boolean
	local p = StateController.profile
	return p ~= nil and p.settings.reducedMotion == true
end

function UIController.isModalOpen(): boolean
	return UIController.current ~= nil
end

function UIController.register(name: string, panel: any)
	UIController.panels[name] = panel
end

-- Opens a panel; stations are first confirmed by the server (range checks).
function UIController.open(name: string, ctx: any?)
	local panel = UIController.panels[name]
	if not panel then
		return
	end
	if UIController.current and UIController.current ~= name then
		UIController.close(true)
	end
	UIController.current = name
	-- Station panels close themselves when the player walks away.
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	openedAt = if STATIONS[name] and root then root.Position else nil
	modalChanged:Fire(true, name)
	panel.open(ctx or {})
	local root = panel.root :: GuiObject?
	if root then
		Kit.pop(root, UIController.reducedMotion())
		task.defer(function()
			local first = panel.firstSelectable and panel.firstSelectable()
			if first and GuiService.GuiNavigationEnabled then
				GuiService.SelectedObject = first
			end
		end)
	end
end

function UIController.close(silent: boolean?)
	local name = UIController.current
	if not name then
		return
	end
	local panel = UIController.panels[name]
	UIController.current = nil
	if panel then
		panel.close()
	end
	GuiService.SelectedObject = nil
	Net.request(Protocol.Actions.CloseStation, {})
	if not silent then
		modalChanged:Fire(false, name)
	end
end

function UIController.toggle(name: string, ctx: any?)
	if UIController.current == name then
		UIController.close()
	else
		UIController.openStation(name, ctx)
	end
end

-- V04: on compact screens the status banner joins the right-hand column
-- (under the objective card) instead of covering the stats and menu.
function UIController.layoutBanner(compact: boolean, size: Vector2)
	if not bannerFrame then
		return
	end
	-- Info banners step aside while a compact panel fills the screen; error
	-- and warning banners stay, over the panel's footer.
	bannerTucked = compact and UIController.isModalOpen()
	applyBannerVisibility()
	if bannerTucked then
		bannerFrame.AnchorPoint = Vector2.new(0.5, 1)
		bannerFrame.Position = UDim2.new(0.5, 0, 1, -6)
		bannerFrame.Size = UDim2.new(1, -24, 0, 30)
		return
	end
	if compact then
		local w = math.clamp(size.X - 200, 220, 420)
		bannerFrame.AnchorPoint = Vector2.new(1, 0)
		bannerFrame.Position = UDim2.new(1, -8, 0, 138)
		bannerFrame.Size = UDim2.fromOffset(w, 30)
	else
		bannerFrame.AnchorPoint = Vector2.new(0.5, 0)
		bannerFrame.Position = UDim2.new(0.5, 0, 0, 4)
		bannerFrame.Size = UDim2.fromOffset(520, 30)
	end
end

-- Bumped on death so late callbacks (station opens) from the previous life
-- cannot reopen a modal on the new character (V09).
local life = 0

-- Death / respawn: clear the modal, station, focus and pending opens.
function UIController.resetForDeath()
	life += 1
	openedAt = nil
	UIController.close()
	GuiService.SelectedObject = nil
end

-- Asks the server to open a station (range / ownership checked there).
function UIController.openStation(name: string, ctx: any?)
	local myLife = life
	local args: any = { station = (ctx and ctx.station) or name }
	if ctx then
		args.plotId = ctx.plotId
		args.penId = ctx.penId
	end
	Net.request(Protocol.Actions.OpenStation, args, function(res)
		if myLife ~= life then
			return
		end
		if res.success then
			local merged = ctx or {}
			for k, v in res.details or {} do
				merged[k] = v
			end
			UIController.open(name, merged)
		else
			UIController.toast(res.message or Protocol.message(res.code), "error")
		end
	end)
end

-- Toasts are debounced per text so repeated failures do not spam.
function UIController.toast(text: string, kind: string?)
	if text == "" then
		return
	end
	local now = os.clock()
	if recentToasts[text] and now - recentToasts[text] < 1.5 then
		return
	end
	recentToasts[text] = now
	local color = if kind == "error" then Col.Error elseif kind == "success" then Col.Forest elseif kind == "rare" then Col.Orange else Col.DeepTeal
	local f = Kit.frame(toastHolder, {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundColor3 = color,
		BackgroundTransparency = 0.05,
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = -math.floor(now * 100),
	})
	Kit.corner(f, Kit.Theme.SmallCorner)
	Kit.padding(f, 8)
	local prefix = if kind == "error" then "⚠ " elseif kind == "success" then "✔ " else ""
	Kit.text(f, prefix .. text, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextColor3 = Col.White,
		Font = Kit.Theme.BoldFont,
		TextSize = 17,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	Kit.pop(f, UIController.reducedMotion())
	-- Keep at most 4 toasts.
	local list = {}
	for _, c in toastHolder:GetChildren() do
		if c:IsA("Frame") then
			table.insert(list, c)
		end
	end
	table.sort(list, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	for i = 5, #list do
		list[i]:Destroy()
	end
	task.delay(3.2, function()
		if f.Parent then
			local tw = TweenService:Create(f, TweenInfo.new(0.3), { BackgroundTransparency = 1 })
			tw:Play()
			for _, d in f:GetDescendants() do
				if d:IsA("TextLabel") then
					TweenService:Create(d, TweenInfo.new(0.3), { TextTransparency = 1 }):Play()
				end
			end
			tw.Completed:Wait()
			f:Destroy()
		end
	end)
end

function UIController.banner(kind: string?, text: string?)
	bannerKind = kind
	bannerHasText = text ~= nil and text ~= ""
	applyBannerVisibility()
	if not bannerHasText then
		return
	end
	bannerFrame.BackgroundColor3 = if kind == "error" or kind == "fatal" then Col.Error elseif kind == "warning" then Col.Orange else Col.DeepTeal
	bannerLabel.Text = text
end

-- Uniform handling of an ActionResult for simple flows.
function UIController.showResult(res: any, successText: string?)
	if res.success then
		if successText then
			UIController.toast(successText, "success")
		end
	else
		UIController.toast(res.message or Protocol.message(res.code), "error")
		if res.code == "WrongLocation" or res.code == "LevelMismatch" or res.code == "Timeout" then
			StateController.requestResync()
		end
	end
end

function UIController.Init()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "VacuumUI"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.Parent = playerGui
	UIController.gui = gui

	local modalLayer = Kit.frame(gui, { Name = "Modals", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 10 })
	UIController.modalLayer = modalLayer

	toastHolder = Kit.frame(gui, {
		Name = "Toasts",
		Size = UDim2.new(0.4, 0, 0, 200),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -110),
		BackgroundTransparency = 1,
		ZIndex = 20,
	})
	local tl = Kit.list(toastHolder, Enum.FillDirection.Vertical, 6, Enum.HorizontalAlignment.Center)
	tl.VerticalAlignment = Enum.VerticalAlignment.Bottom
	local tsz = Instance.new("UISizeConstraint")
	tsz.MinSize = Vector2.new(280, 0)
	tsz.MaxSize = Vector2.new(520, 400)
	tsz.Parent = toastHolder

	bannerFrame = Kit.frame(gui, {
		Name = "Banner",
		Size = UDim2.new(0, 520, 0, 30),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 4),
		BackgroundColor3 = Col.DeepTeal,
		Visible = false,
		ZIndex = 30,
	})
	Kit.corner(bannerFrame, Kit.Theme.SmallCorner)
	bannerLabel = Kit.text(bannerFrame, "", {
		Size = UDim2.fromScale(1, 1),
		TextColor3 = Col.White,
		Font = Kit.Theme.BoldFont,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 15,
	})
end

function UIController.Start()
	game:GetService("RunService").Heartbeat:Connect(function()
		if not openedAt or not UIController.current then
			return
		end
		local char = Players.LocalPlayer.Character
		local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root or (root.Position - openedAt).Magnitude > 16 then
			openedAt = nil
			UIController.close()
		end
	end)
	StateController.Notice:Connect(function(p)
		if p.kind == "loading" then
			UIController.banner("info", p.text)
		elseif p.kind == "fatal" or p.kind == "error" then
			UIController.banner("error", p.text)
		elseif p.kind == "warning" then
			UIController.banner("warning", p.text)
		elseif p.kind == "saved" then
			local rt = StateController.runtime
			if rt and rt.isTestProfile then
				UIController.banner("info", "TEST PROFILE – NOT PERSISTENT")
			elseif rt and not rt.frozen then
				UIController.banner(nil, nil)
			end
		end
	end)
	StateController.Changed:Connect(function(reason)
		local rt = StateController.runtime
		if not rt then
			return
		end
		if rt.frozen then
			UIController.banner("error", FROZEN_TEXT[rt.frozenReason or ""] or FROZEN_TEXT.default)
		elseif rt.isTestProfile then
			UIController.banner("info", "TEST PROFILE – NOT PERSISTENT")
		elseif reason == "snapshot" then
			UIController.banner(nil, nil)
		end
		local current = UIController.current
		if current then
			local panel = UIController.panels[current]
			if panel and panel.refresh then
				panel.refresh()
			end
		end
	end)
end

return UIController
