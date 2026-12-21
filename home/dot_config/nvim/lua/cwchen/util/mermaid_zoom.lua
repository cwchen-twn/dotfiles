-- <leader>mz: draw the mermaid block under the cursor large (mermaid-render -s 3, white background) to a cached PNG and
-- open it in the default image viewer, which can zoom and pan (an inline image can't). The block is found with
-- treesitter: a fenced_code_block whose info_string is mermaid.
-- Headless check: on a markdown buffer, require("cwchen.util.mermaid_zoom").zoom(print) prints the PNG path once done.
local M = {}

---@return string? source  the block's code, or nil when the cursor is outside a mermaid block
local function block_at_cursor(buf)
	local ok, parser = pcall(vim.treesitter.get_parser, buf, "markdown")
	if not ok or not parser then
		return nil
	end
	parser:parse(true)
	local row, col = unpack(vim.api.nvim_win_get_cursor(0))
	local node = parser:named_node_for_range({ row - 1, col, row - 1, col }, { ignore_injections = true })
	while node and node:type() ~= "fenced_code_block" do
		node = node:parent()
	end
	if not node then
		return nil
	end
	local lang, code
	for child in node:iter_children() do
		if child:type() == "info_string" then
			lang = vim.treesitter.get_node_text(child, buf):gsub("%s+", "")
		elseif child:type() == "code_fence_content" then
			code = vim.treesitter.get_node_text(child, buf)
		end
	end
	if lang ~= "mermaid" or not code then
		return nil
	end
	return code
end

-- The render options are part of the cache key, so changing them here renders every diagram afresh.
local OPTS = { "-b", "white", "-t", "default", "-s", "3" }

--- Call done(png) on the main loop with the block under the cursor drawn large. An unchanged block (same source, same
--- OPTS) reuses its PNG in stdpath("cache")/mermaid-zoom; otherwise it renders in the background (Brave takes a few
--- seconds). Returns false after a vim.notify saying why, true once the PNG is on its way.
---@param done fun(png: string)
---@param buf? integer
function M.render(done, buf)
	buf = buf or vim.api.nvim_get_current_buf()
	local code = block_at_cursor(buf)
	if not code then
		vim.notify("Cursor is not inside a ```mermaid block", vim.log.levels.WARN)
		return false
	end
	local cache = vim.fn.stdpath("cache") .. "/mermaid-zoom"
	local png = cache .. "/" .. vim.fn.sha256(table.concat(OPTS, " ") .. "\n" .. code) .. ".png"
	if vim.fn.filereadable(png) == 1 then
		done(png)
		return true
	end
	if vim.fn.executable("mermaid-render") ~= 1 then
		vim.notify("mermaid-render is not on PATH", vim.log.levels.ERROR)
		return false
	end
	vim.fn.mkdir(cache, "p")
	local src = vim.fn.tempname() .. ".mmd"
	vim.fn.writefile(vim.split(code, "\n", { plain = true }), src)
	-- Rendered under a name of its own, then renamed into place: a failed, killed or concurrent render never leaves a
	-- half-written PNG under the cache name.
	local tmp = png:gsub("%.png$", "") .. "." .. vim.uv.hrtime() .. ".tmp.png"
	vim.notify("Rendering mermaid diagram…", vim.log.levels.INFO)
	local cmd = { "mermaid-render", "-i", src, "-o", tmp }
	vim.list_extend(cmd, OPTS)
	vim.system(
		cmd,
		{ text = true },
		vim.schedule_wrap(function(res)
			os.remove(src)
			if res.code ~= 0 or vim.fn.filereadable(tmp) ~= 1 then
				os.remove(tmp)
				vim.notify("mermaid-render failed:\n" .. vim.trim(res.stderr or ""), vim.log.levels.ERROR)
				return
			end
			local ok, err = os.rename(tmp, png)
			if not ok then
				os.remove(tmp)
				vim.notify("mermaid-zoom: could not cache the PNG: " .. tostring(err), vim.log.levels.ERROR)
				return
			end
			done(png)
		end)
	)
	return true
end

--- Render, then open the PNG detached in the default viewer. `open` is injectable for tests.
---@param open? fun(path: string)
function M.zoom(open)
	open = open
		or function(path)
			local cmd = vim.fn.has("mac") == 1 and "open" or "xdg-open"
			vim.fn.jobstart({ cmd, path }, { detach = true })
		end
	M.render(open)
end

return M
