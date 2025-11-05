local active_file = ya.sync(function()
	return cx.active.current.hovered and tostring(cx.active.current.hovered.url) or nil
end)

local install_android = function(path)
    local cmd = Command("adb")
    cmd = cmd:arg("install")
    cmd = cmd:arg("-r")
    cmd = cmd:arg(tostring(path))

    local output, err = cmd
        :stdout(Command.PIPED)
        :stderr(Command.PIPED)
        :spawn()
        :wait_with_output()

    if err == nil and output.stderr == "" then
        ya.notify({
            title = "Mobile Install (adb)",
            content = "Application installed successfully",
            level = "info",
            timeout = 5,
        })
    else
        ya.notify({
            title = "Mobile Install (adb)",
            content = string.format("Could not install: %s", output.stderr),
            level = "error",
            timeout = 5,
        })
    end
end

local install_ios = function(path)
    local cmd = Command("ideviceinstaller")
    cmd = cmd:arg("install")
    cmd = cmd:arg(tostring(path))

    local output, err = cmd
        :stdout(Command.PIPED)
        :stderr(Command.PIPED)
        :spawn()
        :wait_with_output()

    if err == nil then
        ya.notify({
            title = "Mobile Install (iOS)",
            content = "Application installed successfully",
            level = "info",
            timeout = 5,
        })
    else
        ya.notify({
            title = "Mobile Install (iOS)",
            content = string.format("Could not install: %s", output.stderr),
            level = "error",
            timeout = 5,
        })
    end
end

return {
	entry = function()
        local path = active_file()

		if not path then
			return ya.notify({ title = "Mobile Install", content = "No file selected", level = "warn", timeout = 5 })
		end

        local pathLower = string.lower(path)

        if pathLower:match("%.apk$") then
            install_android(path)
            return
        end

        if pathLower:match("%.ipa$") then
            install_ios(path)
            return
        end

		ya.notify({
			title = "Mobile Install",
			content = string.format("Unknown file: %s", path),
			level = "error",
			timeout = 5,
		})
	end,
}
