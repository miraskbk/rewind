local M = {}
local DATA_FILE = vim.fn.stdpath("data") .. "/rewind.json"

local defaults = {
	auto_restore = false,
}
M.config = vim.deepcopy(defaults)

local function get_open_files()
	local files = {}
	local current_buf = vim.api.nvim_get_current_buf()

	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		local name = vim.api.nvim_buf_get_name(buf)
		if vim.bo[buf].buflisted and vim.bo[buf].buftype == "" and name ~= "" then
			local win = vim.fn.bufwinid(buf)
			local pos
			if win ~= -1 then
				pos = vim.api.nvim_win_get_cursor(win)
			else
				pos = vim.api.nvim_buf_get_mark(buf, '"')
			end

			table.insert(files, {
				path = name,
				line = pos[1],
				col = pos[2],
				current = buf == current_buf,
			})
		end
	end
	return files
end

local function load()
	if vim.fn.filereadable(DATA_FILE) == 0 then
		return {}
	end

	local content = vim.fn.readfile(DATA_FILE)[1]
	local ok, decoded = pcall(vim.json.decode, content)

	if not ok or type(decoded) ~= "table" then
		vim.notify("rewind: file corrupted", vim.log.levels.WARN)
		return {}
	end
	return decoded
end

local function write(data)
	local table_json = vim.json.encode(data)
	vim.fn.writefile({ table_json }, DATA_FILE)
end

local skip_save = false

local function save()
	if skip_save then
		return
	end

	local files = get_open_files()

	if #files == 0 then
		return
	end
	local data = load()
	data[vim.fn.getcwd()] = files
	write(data)
end

local SAVE_DELAY = 1000 -- ms to wait after the last change before saving
local save_timer = vim.uv.new_timer()

local function save_later()
	save_timer:stop()
	save_timer:start(SAVE_DELAY, 0, vim.schedule_wrap(save))
end

local function clear()
	local data = load()
	local project = vim.fn.getcwd()

	if not data[project] then
		vim.notify("rewind: no saved session", vim.log.levels.WARN)
		return
	end

	data[project] = nil
	write(data)
	skip_save = true
	vim.notify("rewind: session cleared", vim.log.levels.INFO)
end

local function restore()
	local data = load()
	local files = data[vim.fn.getcwd()]

	if not files then
		vim.notify("rewind: no saved session", vim.log.levels.WARN)
		return
	end
	local current

	for _, file in ipairs(files) do
		if vim.fn.filereadable(file.path) == 1 then
			vim.cmd.edit(file.path)
			pcall(vim.api.nvim_win_set_cursor, 0, { file.line, file.col })

			if file.current then
				current = file
			end
		end
	end

	if current then
		vim.cmd.edit(current.path)
		pcall(vim.api.nvim_win_set_cursor, 0, { current.line, current.col })
	end
end

local function has_unsaved_changes()
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.bo[buf].buflisted and vim.bo[buf].modified then
			return true
		end
	end
	return false
end

local function switch_to(project)
	if vim.fn.isdirectory(project) == 0 then
		vim.notify("rewind: folder no longer exists: " .. project, vim.log.levels.WARN)
		return
	end

	save()
	vim.cmd("silent! %bdelete")
	vim.fn.chdir(project)
	skip_save = false
	restore()
end

local function list()
	local projects = vim.tbl_keys(load())

	if #projects == 0 then
		vim.notify("rewind: no saved sessions", vim.log.levels.WARN)
		return
	end

	if has_unsaved_changes() then
		vim.notify("rewind: save your changes before switching", vim.log.levels.WARN)
		return
	end

	table.sort(projects)

	vim.ui.select(projects, {
		prompt = "rewind: pick a session",
		format_item = function(project)
			return vim.fn.fnamemodify(project, ":~")
		end,
	}, function(choice)
		if choice then
			switch_to(choice)
		end
	end)
end

function M.setup(opts)
	M.config = vim.tbl_deep_extend("force", defaults, opts or {})

	local group = vim.api.nvim_create_augroup("rewind", { clear = true })

	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = group,
		callback = function()
			save_timer:stop()
			save()
		end,
	})

	vim.api.nvim_create_autocmd({ "BufEnter", "BufDelete", "CursorHold" }, {
		group = group,
		callback = save_later,
	})

	if M.config.auto_restore then
		vim.api.nvim_create_autocmd("VimEnter", {
			group = group,
			nested = true,
			callback = function()
				if vim.fn.argc() == 0 then
					restore()
				end
			end,
		})
	end

	local subcommands = { "clear", "list" }

	vim.api.nvim_create_user_command("Rewind", function(cmd)
		if cmd.args == "" then
			restore()
		elseif cmd.args == "clear" then
			clear()
		elseif cmd.args == "list" then
			list()
		else
			vim.notify("rewind: unknown subcommand " .. cmd.args, vim.log.levels.ERROR)
		end
	end, {
		nargs = "?",
		complete = function(arg_lead)
			return vim.tbl_filter(function(name)
				return vim.startswith(name, arg_lead)
			end, subcommands)
		end,
	})
end
return M
