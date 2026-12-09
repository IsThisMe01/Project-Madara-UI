-- InterfaceManager addon (Fluent-compatible Settings section builder)

local InterfaceManager = {
	Folder = "MadaraUI",
	Library = nil :: any,
}

function InterfaceManager:SetLibrary(lib: any)
	self.Library = lib
end

function InterfaceManager:SetFolder(folder: string)
	self.Folder = folder
end

function InterfaceManager:BuildInterfaceSection(tab: any)
	tab:AddSection("Interface")

	if not self.Library then
		return
	end

	tab:AddDropdown("InterfaceTheme", {
		Title = "Theme",
		Description = "Select UI color theme (applies on next window)",
		Values = self.Library.Themes or { "Dark", "Midnight", "Light", "Rose" },
		Default = "Dark",
	})

	tab:AddKeybind("MenuKeybind", {
		Title = "Minimize Bind",
		Mode = "Toggle",
		Default = "LeftControl",
		ChangedCallback = function(newKey: string)
			local ok, keyEnum = pcall(function()
				return (Enum.KeyCode :: any)[newKey]
			end)
			if ok and keyEnum and self.Library._windows then
				for _, win in self.Library._windows do
					win.MinimizeKey = keyEnum
					if win.KeycapBadge then
						win.KeycapBadge.Text = newKey
					end
				end
			end
		end,
	})
end

return InterfaceManager

