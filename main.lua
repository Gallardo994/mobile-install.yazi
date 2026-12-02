local active_file = ya.sync(function()
	return cx.active.current.hovered and tostring(cx.active.current.hovered.url) or nil
end)

local function trim(s)
	return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function basename(path)
	return path:match("([^/]+)$") or path
end

local function error_detail(output, err)
	if output then
		local stderr = trim(output.stderr)
		if stderr ~= "" then
			return stderr
		end
		local stdout = trim(output.stdout)
		if stdout ~= "" then
			return stdout
		end
		if output.status and output.status.code then
			return "exit code " .. tostring(output.status.code)
		end
	end
	return tostring(err or "unknown error")
end

local function candidate_key(index)
	if index <= 9 then
		return tostring(index)
	end
	local letters = "bcdefghijklmnopqrstuvwxyz"
	local offset = index - 9
	if offset <= #letters then
		return letters:sub(offset, offset)
	end
	return nil
end

local function pick_devices(devices)
	if #devices == 1 then
		return { devices[1] }
	end

	local cands = {}
	for i, dev in ipairs(devices) do
		local key = candidate_key(i)
		if not key then
			break
		end
		table.insert(cands, {
			on = key,
			desc = dev.label,
			devices = { dev },
		})
	end

	table.insert(cands, {
		on = "a",
		desc = string.format("All devices (%d)", #devices),
		devices = devices,
	})

	local idx = ya.which({ cands = cands, silent = false })
	if not idx then
		return nil
	end
	return cands[idx].devices
end

local function list_android_devices()
	local output, err = Command("adb")
		:arg("devices")
		:arg("-l")
		:stdout(Command.PIPED)
		:stderr(Command.PIPED)
		:output()

	if err or not output or not output.status.success then
		return nil, error_detail(output, err)
	end

	local devices = {}
	for line in (output.stdout or ""):gmatch("[^\r\n]+") do
		local serial, state = line:match("^(%S+)%s+(%S+)")
		if serial and state == "device" then
			local model = (line:match("model:(%S+)") or ""):gsub("_", " ")
			table.insert(devices, { id = serial, model = model })
		end
	end

	local children = {}
	for i, dev in ipairs(devices) do
		local child = Command("adb")
			:arg("-s")
			:arg(dev.id)
			:arg("shell")
			:arg("settings")
			:arg("get")
			:arg("global")
			:arg("device_name")
			:stdout(Command.PIPED)
			:stderr(Command.PIPED)
			:spawn()
		children[i] = child
	end

	for i, dev in ipairs(devices) do
		local name = ""
		if children[i] then
			local out, wait_err = children[i]:wait_with_output()
			if not wait_err and out and out.status.success then
				local parsed = trim(out.stdout)
				if parsed ~= "" and parsed ~= "null" then
					name = parsed
				end
			end
		end
		if name == "" then
			name = dev.model
		end
		dev.label = name ~= "" and string.format("%s (%s)", name, dev.id) or dev.id
	end

	return devices, nil
end

local function list_ios_devices()
	local output, err = Command("idevice_id")
		:arg("-l")
		:stdout(Command.PIPED)
		:stderr(Command.PIPED)
		:output()

	if err or not output or not output.status.success then
		return nil, error_detail(output, err)
	end

	local seen, devices = {}, {}
	for line in (output.stdout or ""):gmatch("[^\r\n]+") do
		local udid = trim(line)
		if udid ~= "" and not seen[udid] then
			seen[udid] = true
			table.insert(devices, { id = udid })
		end
	end

	local children = {}
	for i, dev in ipairs(devices) do
		local child = Command("ideviceinfo")
			:arg("-u")
			:arg(dev.id)
			:arg("-k")
			:arg("DeviceName")
			:stdout(Command.PIPED)
			:stderr(Command.PIPED)
			:spawn()
		children[i] = child
	end

	for i, dev in ipairs(devices) do
		local name = ""
		if children[i] then
			local out, wait_err = children[i]:wait_with_output()
			if not wait_err and out and out.status.success then
				name = trim(out.stdout)
			end
		end
		dev.label = name ~= "" and string.format("%s (%s)", name, dev.id) or dev.id
	end

	return devices, nil
end

local function run_installs(title, path, targets, spawn_fn)
	local filename = basename(path)
	local target_desc = #targets == 1 and targets[1].label or string.format("%d devices", #targets)

	ya.notify({
		title = title,
		content = string.format("Installing %s on %s…", filename, target_desc),
		level = "info",
		timeout = 3,
	})

	local jobs = {}
	for i, dev in ipairs(targets) do
		local child, spawn_err = spawn_fn(path, dev)
		jobs[i] = { dev = dev, child = child, spawn_err = spawn_err }
	end

	local succeeded, failed = {}, {}
	for _, job in ipairs(jobs) do
		if not job.child then
			table.insert(failed, string.format("%s: %s", job.dev.label, tostring(job.spawn_err or "spawn failed")))
		else
			local output, wait_err = job.child:wait_with_output()
			if not wait_err and output and output.status.success then
				table.insert(succeeded, job.dev.label)
			else
				table.insert(failed, string.format("%s: %s", job.dev.label, error_detail(output, wait_err)))
			end
		end
	end

	if #failed == 0 then
		local msg = #targets == 1
			and string.format("Installed %s on %s", filename, succeeded[1])
			or string.format("Installed %s on all %d devices", filename, #succeeded)
		ya.notify({
			title = title,
			content = msg,
			level = "info",
			timeout = 5,
		})
	else
		local prefix = #succeeded > 0
			and string.format("Installed on %d/%d devices.\n", #succeeded, #targets)
			or "Could not install:\n"
		ya.notify({
			title = title,
			content = prefix .. table.concat(failed, "\n"),
			level = "error",
			timeout = 8,
		})
	end
end

local function install_android(path)
	local devices, err = list_android_devices()
	if err then
		return ya.notify({
			title = "Mobile Install (adb)",
			content = string.format("Failed to list devices: %s", err),
			level = "error",
			timeout = 5,
		})
	end

	if #devices == 0 then
		return ya.notify({
			title = "Mobile Install (adb)",
			content = "No Android devices connected",
			level = "warn",
			timeout = 5,
		})
	end

	local targets = pick_devices(devices)
	if not targets then
		return
	end

	run_installs("Mobile Install (adb)", path, targets, function(apk_path, dev)
		return Command("adb")
			:arg("-s")
			:arg(dev.id)
			:arg("install")
			:arg("-r")
			:arg(tostring(apk_path))
			:stdout(Command.PIPED)
			:stderr(Command.PIPED)
			:spawn()
	end)
end

local function install_ios(path)
	local devices, err = list_ios_devices()
	if err then
		return ya.notify({
			title = "Mobile Install (iOS)",
			content = string.format("Failed to list devices: %s", err),
			level = "error",
			timeout = 5,
		})
	end

	if #devices == 0 then
		return ya.notify({
			title = "Mobile Install (iOS)",
			content = "No iOS devices connected",
			level = "warn",
			timeout = 5,
		})
	end

	local targets = pick_devices(devices)
	if not targets then
		return
	end

	run_installs("Mobile Install (iOS)", path, targets, function(ipa_path, dev)
		return Command("ideviceinstaller")
			:arg("-u")
			:arg(dev.id)
			:arg("install")
			:arg(tostring(ipa_path))
			:stdout(Command.PIPED)
			:stderr(Command.PIPED)
			:spawn()
	end)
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
