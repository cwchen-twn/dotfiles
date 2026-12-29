-- PDFs open in the system's PDF app (zathura on Linux, ~/.config/zathura; Preview on macOS) instead of a buffer. nvim
-- has no PDF viewer and snacks.image only shows page 1 as a still picture, so "pdf" is out of its image.formats
-- (plugins/editor.lua).
local M = {}

local function fail(path, why)
	vim.notify("Can't open " .. path .. ": " .. why, vim.log.levels.ERROR)
end

--- Report an opener that starts and then fails (xdg-open finding no app for the file). Polled, never waited on:
--- xdg-open can stay in the foreground as long as the viewer runs, so after 10 s the viewer counts as started.
---@param obj vim.SystemObj
---@param path string
local function watch(obj, path)
	local timer = assert(vim.uv.new_timer())
	local ticks = 0
	timer:start(
		100,
		100,
		vim.schedule_wrap(function()
			if timer:is_closing() then
				return
			end
			ticks = ticks + 1
			local exited = obj:is_closing()
			if exited or ticks >= 100 then
				timer:close()
			end
			if exited then
				local res = obj:wait()
				if res.code ~= 0 then
					fail(path, ("`%s` exited with code %d"):format(obj.cmd[1], res.code))
				end
			end
		end)
	)
end

--- Open path in the system's PDF app, detached (closing nvim leaves it open). Every failure is a vim.notify error.
---@param path string
function M.open(path)
	if not vim.uv.fs_stat(path) then
		return fail(path, "no such file")
	end
	-- Without a display xdg-open falls back to mailcap or $BROWSER, which can exit 0 having shown nothing.
	if vim.fn.has("mac") == 0 and (vim.env.DISPLAY or "") == "" and (vim.env.WAYLAND_DISPLAY or "") == "" then
		return fail(path, "no display" .. (vim.env.SSH_CONNECTION and " (this is an SSH session)" or ""))
	end
	-- as a URI: vim.ui.open expands $NAME and ~ in a plain path
	local ok, obj, err = pcall(vim.ui.open, vim.uri_from_fname(path))
	if not ok then
		return fail(path, tostring(obj))
	elseif not obj then
		return fail(path, err or "no opener found")
	end
	watch(obj, path)
end

--- :e, nvim-tree, the snacks picker and a buffer-list switch all read the file through BufReadCmd: open the viewer and
--- drop the buffer, which puts the previous one back in its window. A PDF loaded without being shown (:vimgrep, :bufdo,
--- bufload()) opens nothing and is unloaded again, so switching to it later still opens it.
function M.setup()
	local group = vim.api.nvim_create_augroup("cwchen.pdf", {})
	vim.api.nvim_create_autocmd("BufReadCmd", {
		group = group,
		pattern = "*.[pP][dD][fF]",
		callback = function(ev)
			local path = vim.api.nvim_buf_get_name(ev.buf)
			-- another plugin's buffer (fugitive://, diffview://, ...), not a file
			if path:match("^%a[%w+.-]*://") then
				return
			end
			-- The buffer is empty but has the PDF's name until it is dropped: a write (:argdo w) would empty the file.
			vim.api.nvim_clear_autocmds({ group = group, buffer = ev.buf })
			vim.api.nvim_create_autocmd("BufWriteCmd", {
				group = group,
				buffer = ev.buf,
				callback = function()
					vim.bo[ev.buf].modified = false
					vim.notify("Not written, PDFs are not edited here: " .. path, vim.log.levels.WARN)
				end,
			})
			-- deleting the buffer from inside its own read is not allowed
			vim.schedule(function()
				if not vim.api.nvim_buf_is_valid(ev.buf) then
					return
				end
				if #vim.fn.win_findbuf(ev.buf) == 0 then
					vim.api.nvim_buf_delete(ev.buf, { force = true, unload = true })
					return
				end
				M.open(path)
				Snacks.bufdelete({ buf = ev.buf, force = true })
			end)
		end,
	})
end

return M
