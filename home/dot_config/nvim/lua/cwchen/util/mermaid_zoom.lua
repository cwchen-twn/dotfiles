-- <leader>mz: draw the mermaid block under the cursor large (mermaid-render -s 3, white background) to a temp PNG and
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

--- Render the block under the cursor in the background (Brave takes a few seconds), then call done(png) on the main
--- loop. Returns false after a vim.notify saying why, true once the render has started.
---@param done fun(png: string)
---@param buf? integer
function M.render(done, buf)
	buf = buf or vim.api.nvim_get_current_buf()
	local code = block_at_cursor(buf)
	if not code then
		vim.notify("Cursor is not inside a ```mermaid block", vim.log.levels.WARN)
		return false
	end
	if vim.fn.executable("mermaid-render") ~= 1 then
		vim.notify("mermaid-render is not on PATH", vim.log.levels.ERROR)
		return false
	end
	local dir = vim.fn.tempname()
	vim.fn.mkdir(dir, "p")
	local src, png = dir .. "/chart.mmd", dir .. "/chart.png"
	vim.fn.writefile(vim.split(code, "\n", { plain = true }), src)
	vim.notify("Rendering mermaid diagram…", vim.log.levels.INFO)
	vim.system(
		{ "mermaid-render", "-i", src, "-o", png, "-b", "white", "-t", "default", "-s", "3" },
		{ text = true },
		vim.schedule_wrap(function(res)
			if res.code ~= 0 or vim.fn.filereadable(png) ~= 1 then
				vim.notify("mermaid-render failed:\n" .. vim.trim(res.stderr or ""), vim.log.levels.ERROR)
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
