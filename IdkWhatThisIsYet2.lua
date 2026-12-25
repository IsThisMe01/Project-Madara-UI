--!strict
-- SaveManager addon (Fluent-compatible API, safe in both Studio and Executor environments)

local HttpService = game:GetService("HttpService")

local SaveManager = {
	Folder = "MadaraUI",
	Ignore = {} :: { [string]: boolean },
	Library = nil :: any,
	_memoryConfigs = {} :: { [string]: string },
	_memoryAutoload = nil :: string?,
	_autoSave = false,
	_activeConfig = "default",
	_loading = false,
	_saveSeq = 0,
	_hookedOptions = {} :: { [string]: boolean },
	_hookedWindows = setmetatable({}, { __mode = "k" }) :: { [any]: boolean },
	_pendingLockedValues = {} :: { [string]: any },
	_configNameInput = nil :: any,
}

local function getFS(): { [string]: any }
	local g = getfenv(0) :: any
	local genv = if type(g.getgenv) == "function" then g.getgenv() else g
	return {
		writefile = g.writefile or (genv and genv.writefile),
		readfile = g.readfile or (genv and genv.readfile),
		isfile = g.isfile or (genv and genv.isfile),
		makefolder = g.makefolder or (genv and genv.makefolder),
		isfolder = g.isfolder or (genv and genv.isfolder),
	}
end

local function hasFS(): boolean
	local fs = getFS()
	return type(fs.writefile) == "function" and type(fs.readfile) == "function" and type(fs.isfile) == "function"
end

local function ensureFolder(folderPath: string)
	local fs = getFS()
	if type(fs.makefolder) ~= "function" or type(fs.isfolder) ~= "function" then
		return
	end
	local current = ""
	for segment in string.gmatch(folderPath, "[^/\\]+") do
		current = if current == "" then segment else (current .. "/" .. segment)
		local ok, exists = pcall(fs.isfolder, current)
		if not ok or not exists then
			pcall(fs.makefolder, current)
		end
	end
end

function SaveManager:_hookKeyUnlock()
	if not self.Library or type(self.Library._windows) ~= "table" then
		return
	end
	for _, win in self.Library._windows do
		if not self._hookedWindows[win] and type(win.OnKeyUnlocked) == "function" then
			self._hookedWindows[win] = true
			win:OnKeyUnlocked(function(unlocked: boolean)
				if unlocked then
					task.defer(function()
						self:_applyPendingLocked()
					end)
				end
			end)
		end
	end
end

function SaveManager:_applyPendingLocked()
	if not self.Library or not self._pendingLockedValues or not next(self._pendingLockedValues) then
		return
	end
	local pending = self._pendingLockedValues
	self._pendingLockedValues = {}
	self._loading = true
	for idx, item in pending do
		local opt = self.Library.Options[idx]
		if opt and not opt.Locked then
			if item.type == "Colorpicker" and opt.SetValueRGB then
				opt:SetValueRGB(Color3.fromRGB(item.r, item.g, item.b), item.t)
			elseif item.type == "Keybind" and opt.SetValue then
				opt:SetValue(item.value, item.mode)
			elseif opt.SetValue then
				opt:SetValue(item.value)
			end
		elseif opt and opt.Locked then
			self._pendingLockedValues[idx] = item
		end
	end
	self._loading = false
end

function SaveManager:SetLibrary(lib: any)
	self.Library = lib
	self:_hookKeyUnlock()
end

function SaveManager:IgnoreThemeSettings()
	self.Ignore["InterfaceTheme"] = true
	self.Ignore["AcrylicToggle"] = true
	self.Ignore["TransparentToggle"] = true
	self.Ignore["MenuKeybind"] = true
end

function SaveManager:SetIgnoreIndexes(list: { string })
	for _, key in list do
		self.Ignore[key] = true
	end
end

function SaveManager:SetFolder(folder: string)
	self.Folder = folder
end

function SaveManager:Save(name: string): (boolean, string?)
	if not self.Library then
		return false, "Library not set"
	end
	local data: { [string]: any } = { objects = {} }
	for idx, option in self.Library.Options do
		if not self.Ignore[idx] and idx ~= "SaveManager_ConfigName" and idx ~= "SaveManager_AutoSave" and idx ~= "RoSafeUserKey" then
			if option.Locked and self._pendingLockedValues[idx] ~= nil then
				data.objects[idx] = self._pendingLockedValues[idx]
			elseif option.Type == "Colorpicker" then
				data.objects[idx] = {
					type = "Colorpicker",
					r = math.round(option.Value.R * 255),
					g = math.round(option.Value.G * 255),
					b = math.round(option.Value.B * 255),
					t = option.Transparency or 0,
				}
			elseif option.Type == "Keybind" then
				data.objects[idx] = { type = "Keybind", value = option.Value, mode = option.Mode }
			else
				data.objects[idx] = { type = option.Type, value = option.Value }
			end
		end
	end

	local encoded = HttpService:JSONEncode(data)
	self._memoryConfigs[name] = encoded

	if hasFS() then
		local fs = getFS()
		ensureFolder(self.Folder)
		local ok, writeErr = pcall(fs.writefile, self.Folder .. "/" .. name .. ".json", encoded)
		if not ok then
			return false, tostring(writeErr)
		end
	end
	return true, nil
end

function SaveManager:Load(name: string): (boolean, string?)
	if not self.Library then
		return false, "Library not set"
	end
	local raw = self._memoryConfigs[name]
	if not raw and hasFS() then
		local fs = getFS()
		local path = self.Folder .. "/" .. name .. ".json"
		local okExists, exists = pcall(fs.isfile, path)
		if okExists and exists then
			local okRead, content = pcall(fs.readfile, path)
			if okRead then
				raw = content
			end
		end
	end
	if not raw then
		return false, "Config not found"
	end

	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if not ok or type(decoded) ~= "table" or type(decoded.objects) ~= "table" then
		return false, "Invalid config JSON"
	end

	self:_hookKeyUnlock()
	self._pendingLockedValues = {}
	self._loading = true
	for idx, item in decoded.objects do
		local opt = self.Library.Options[idx]
		if opt then
			if opt.Locked then
				self._pendingLockedValues[idx] = item
			elseif item.type == "Colorpicker" and opt.SetValueRGB then
				opt:SetValueRGB(Color3.fromRGB(item.r, item.g, item.b), item.t)
			elseif item.type == "Keybind" and opt.SetValue then
				opt:SetValue(item.value, item.mode)
			elseif opt.SetValue then
				opt:SetValue(item.value)
			end
		end
	end
	self._loading = false
	self._activeConfig = name
	if self._configNameInput and self._configNameInput.SetValue then
		self._configNameInput:SetValue(name)
	end
	return true, nil
end

function SaveManager:_scheduleAutoSave()
	if not self._autoSave or self._loading or not self.Library then
		return
	end
	self._saveSeq += 1
	local seq = self._saveSeq
	task.delay(0.25, function()
		if self._saveSeq ~= seq or not self._autoSave or self._loading then
			return
		end
		local name = self._activeConfig
		if self._configNameInput and self._configNameInput.Value and self._configNameInput.Value ~= "" then
			name = self._configNameInput.Value
		end
		self:Save(name)
	end)
end

function SaveManager:_hookAutoSave()
	if not self.Library or not self.Library.Options then
		return
	end
	for idx, option in self.Library.Options do
		if not self._hookedOptions[idx] and not self.Ignore[idx] and idx ~= "SaveManager_ConfigName" and idx ~= "SaveManager_AutoSave" and idx ~= "RoSafeUserKey" then
			if type(option.OnChanged) == "function" then
				self._hookedOptions[idx] = true
				option:OnChanged(function()
					self:_scheduleAutoSave()
				end)
			end
		end
	end
end

function SaveManager:BuildConfigSection(tab: any)
	tab:AddSection("Configuration")

	local configNameInput = tab:AddInput("SaveManager_ConfigName", {
		Title = "Config Name",
		Default = "default",
		Placeholder = "Enter config name",
		Callback = function(val: string)
			if val ~= "" then
				self._activeConfig = val
			end
		end,
	})
	self._configNameInput = configNameInput

	tab:AddToggle("SaveManager_AutoSave", {
		Title = "Auto Save",
		Description = "Automatically saves toggles, sliders, inputs, and dropdowns",
		Default = true,
		Callback = function(enabled: boolean)
			self._autoSave = enabled
			if enabled then
				self:_hookAutoSave()
				self:_scheduleAutoSave()
			end
		end,
	})
	self._autoSave = true
	self:_hookAutoSave()

	tab:AddButton({
		Title = "Save Config",
		Description = "Save current settings to config",
		Callback = function()
			local name = configNameInput.Value
			if name == "" then
				name = "default"
			end
			self._activeConfig = name
			local ok = self:Save(name)
			if self.Library and ok then
				self.Library:Notify({
					Title = "SaveManager",
					Content = "Saved config: " .. name,
					Duration = 3,
				})
			end
		end,
	})

	tab:AddButton({
		Title = "Load Config",
		Description = "Load settings from config",
		Callback = function()
			local name = configNameInput.Value
			if name == "" then
				name = "default"
			end
			local ok, err = self:Load(name)
			if self.Library then
				self.Library:Notify({
					Title = "SaveManager",
					Content = if ok then ("Loaded config: " .. name) else ("Failed: " .. tostring(err)),
					Duration = 3,
				})
			end
		end,
	})

	tab:AddButton({
		Title = "Set as Autoload",
		Description = "Automatically loads this config on startup",
		Callback = function()
			local name = configNameInput.Value
			if name == "" then
				name = "default"
			end
			self._activeConfig = name
			self:Save(name)
			self._memoryAutoload = name
			if hasFS() then
				local fs = getFS()
				ensureFolder(self.Folder)
				pcall(fs.writefile, self.Folder .. "/autoload.txt", name)
			end
			if self.Library then
				self.Library:Notify({
					Title = "SaveManager",
					Content = "Set autoload config: " .. name,
					Duration = 3,
				})
			end
		end,
	})
end

function SaveManager:LoadAutoloadConfig()
	local target = self._memoryAutoload
	if not target and hasFS() then
		local fs = getFS()
		local autoloadPath = self.Folder .. "/autoload.txt"
		local okExists, exists = pcall(fs.isfile, autoloadPath)
		if okExists and exists then
			local okRead, content = pcall(fs.readfile, autoloadPath)
			if okRead and type(content) == "string" then
				target = string.gsub(content, "^%s*(.-)%s*$", "%1")
			end
		end
	end
	if target and target ~= "" then
		self:Load(target)
	else
		local ok = self:Load("autoload")
		if not ok then
			self:Load("default")
		end
	end
	if self._autoSave then
		self:_hookAutoSave()
	end
end

return SaveManager
