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

local function save()
	local files = get_open_files()

	if #files == 0 then
		return
	end
	local data = load()
	data[vim.fn.getcwd()] = files

	local table_json = vim.json.encode(data)
	vim.fn.writefile({ table_json }, DATA_FILE)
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

function M.setup(opts)
	M.config = vim.tbl_deep_extend("force", defaults, opts or {})

	local group = vim.api.nvim_create_augroup("rewind", { clear = true })

	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = group,
		callback = save,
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

	vim.api.nvim_create_user_command("Rewind", restore, {})
end
return M
