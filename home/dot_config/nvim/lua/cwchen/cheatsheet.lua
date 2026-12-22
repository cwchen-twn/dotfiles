-- Cheat sheet generated from the live config: every mapping that has a description (LazyVim's, the plugins' and
-- ours), grouped by which-key's groups, plus the LSP keys, the nvim-tree panel keys and, where zathura is installed,
-- the PDF viewer's keys from its man page. Apart from the few git graph rows nothing is hand-written, so it can't go
-- stale.
--   :Cheatsheet          regenerate from this session and open it in the browser   (<leader>ch)
--   headless (chezmoi):  nvim --headless -c 'lua require("cwchen.cheatsheet").headless()'
local M = {}

M.path = vim.fn.stdpath("data") .. "/cheatsheet.html"

local function esc(s)
	return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

-- " ff" -> "Space f f", "<C-h>" -> "Ctrl-h", "]d" -> "] d"
local function pretty(lhs)
	local leader = vim.g.mapleader or "\\"
	local out, i = {}, 1
	while i <= #lhs do
		local special = lhs:match("^<[^>]+>", i)
		if special then
			local s = special:sub(2, -2)
			s = s:gsub("^[Cc]%-", "Ctrl-"):gsub("^[Mm]%-", "Alt-"):gsub("^[Aa]%-", "Alt-"):gsub("^[Ss]%-", "Shift-")
			s = s:gsub("^[Ll]eader$", "Space")
				:gsub("^[Cc][Rr]$", "Enter")
				:gsub("^[Ee]sc$", "Esc")
				:gsub("^[Tt]ab$", "Tab")
			s = s:gsub("^[Bb][Ss]$", "Backspace"):gsub("^[Ss]pace$", "Space")
			table.insert(out, s)
			i = i + #special
		else
			local c = lhs:sub(i, i)
			table.insert(out, c == leader and "Space" or c)
			i = i + 1
		end
	end
	return table.concat(out, " ")
end

-- Comparable form of an lhs: special keys lowercased, <leader>/<Space> -> " " ("<Space>ff" == "<leader>ff" == " ff")
local function norm(lhs)
	return (
		lhs:gsub("<[^>]+>", function(t)
			t = t:lower()
			return (t == "<space>" or t == "<leader>") and " " or t
		end)
	)
end

-- which-key group prefixes (" f" -> "file/find")
local function groups()
	local res = {}
	local ok, cfg = pcall(require, "which-key.config")
	if not ok or not cfg.mappings then
		return res
	end
	for _, m in ipairs(cfg.mappings) do
		if m.group and m.lhs and m.desc and m.desc ~= "" then
			res[norm(m.lhs)] = m.desc
		end
	end
	return res
end

local function category(lhs, grp)
	lhs = norm(lhs)
	for n = #lhs - 1, 1, -1 do
		local g = grp[lhs:sub(1, n)]
		if g then
			return g
		end
	end
	local first = lhs:sub(1, 1)
	if first == " " then
		return "leader"
	end
	return ({ g = "goto / g-commands", ["["] = "prev", ["]"] = "next", z = "folds / view" })[first] or "general"
end

local MODES = { n = "normal", x = "visual", i = "insert", t = "terminal" }

-- lazy.nvim keys declared with `ft =` exist only as buffer-local maps in buffers of that filetype, so a live scan of
-- one buffer misses them: read them from the plugin specs instead, with the filetype appended to the description.
local function ft_keys()
	local ok, res = pcall(function()
		local Plugin, Keys = require("lazy.core.plugin"), require("lazy.core.handler.keys")
		local out = {}
		for _, p in pairs(require("lazy.core.config").plugins) do
			for _, k in pairs(Keys.resolve(Plugin.values(p, "keys", true))) do
				if k.ft and k.desc and k.desc ~= "" then
					local ft = type(k.ft) == "string" and { k.ft } or k.ft
					table.insert(out, { lhs = k.lhs, mode = k.mode, desc = k.desc, ft = ft })
				end
			end
		end
		return out
	end)
	return ok and res or {}
end

local function collect(bufnr)
	local grp, rows, seen = groups(), {}, {}
	-- the current buffer's maps that lazy.nvim set from an ft spec: listed once, from the spec, with the filetype
	local fts, from_spec = ft_keys(), {}
	local buf_ft = bufnr and vim.bo[bufnr].filetype or ""
	for _, k in ipairs(fts) do
		if vim.tbl_contains(k.ft, buf_ft) then
			from_spec[k.mode .. "\0" .. norm(k.lhs)] = true
		end
	end
	local function add(m, mode, origin, tag)
		local desc = m.desc
		if not desc or desc == "" or m.lhs:find("^<Plug>") or m.lhs:find("^<SNR>") then
			return
		end
		-- noise: Neovim's built-in defaults (":help v_#-default") and auto-pair insert behavior (mini.pairs)
		if desc:find("^:help ") or desc:find("action for .* pair$") or desc:find("^MiniPairs") then
			return
		end
		local key = mode .. "\0" .. m.lhs .. "\0" .. (tag or "")
		if seen[key] then
			return
		end
		seen[key] = true
		local cat = origin == "lsp" and "code (language server)" or category(m.lhs, grp)
		table.insert(rows, { cat = cat, mode = MODES[mode], key = pretty(m.lhs), desc = desc })
	end
	for mode in pairs(MODES) do
		if bufnr then -- buffer-local first: LSP and git hunk keys override globals of the same name
			for _, m in ipairs(vim.api.nvim_buf_get_keymap(bufnr, mode)) do
				if not from_spec[mode .. "\0" .. norm(m.lhs)] then
					add(m, mode, #vim.lsp.get_clients({ bufnr = bufnr }) > 0 and "lsp" or nil)
				end
			end
		end
		for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
			add(m, mode)
		end
	end
	for _, k in ipairs(fts) do
		if MODES[k.mode] then
			local ft = table.concat(k.ft, ", ")
			-- keyed by filetype too: a global map of the same lhs doesn't hide it
			add({ lhs = k.lhs, desc = k.desc .. " (" .. ft .. ")" }, k.mode, nil, ft)
		end
	end
	return rows
end

local function tree_keys()
	local ok, km = pcall(function()
		require("lazy").load({ plugins = { "nvim-tree.lua" } })
		local k = require("nvim-tree.keymap")
		return (k.get_keymap and k.get_keymap()) or k.get_keymap_default()
	end)
	local rows, by_key = {}, {}
	if ok and km then
		-- nvim-tree maps some keys in normal and visual mode (act on a selection): one row, marked "visual too"
		for _, m in ipairs(km) do
			if m.desc and m.desc ~= "" then
				local row = { key = pretty(m.lhs), desc = (m.desc:gsub("^nvim%-tree: ", "")) }
				local id = row.key .. "\0" .. row.desc
				if not by_key[id] then
					by_key[id] = row
					table.insert(rows, row)
				end
				if m.mode == "x" or m.mode == "v" then
					by_key[id].visual = true
				end
			end
		end
		table.sort(rows, function(a, b)
			return a.desc < b.desc
		end)
	end
	return rows
end

local ZATHURA_GROUPS = { "General", "Index mode", "Mouse bindings" } -- the other modes only repeat General's keys
local ROFF = { ["-"] = "-", ["&"] = "", e = "\\", ["(aq"] = "'", ["(dq"] = '"' }
local ZATHURA_NAMES = { space = "Space", Escape = "Esc", Return = "Enter", BackSpace = "Backspace" }

local function unroff(s)
	local function sub(e)
		return ROFF[e] or error("unknown roff escape \\" .. e, 0)
	end
	return (s:gsub("\\f[BIRP]", ""):gsub("\\(%(..)", sub):gsub("\\([^(])", sub))
end

-- "^r" -> "Ctrl-r", "<S-space>" -> "Shift-Space", "gg" -> "g g" (like the rest of the sheet); names stay whole
local function zathura_key(k)
	k = k:gsub("^%^(.)", "Ctrl-%1"):gsub("^<(.+)>$", "%1"):gsub("%f[%a]S%-", "Shift-")
	k = k:gsub("%a+", ZATHURA_NAMES)
	return (k:gsub("^([gmnz'])(.)$", "%1 %2"))
end

-- Rows of the manual's "MOUSE AND KEY BINDINGS" section, in its order: a group name at the outer indent, then entries
-- of .TP, .B <keys> and description lines. Anything else raises, so a new layout is reported instead of half-listed.
local function parse_zathura(lines)
	local rows, found, inside, depth, group, row = {}, {}, false, 0, nil, nil
	local wanted = {}
	for _, g in ipairs(ZATHURA_GROUPS) do
		wanted[g] = true
	end
	for _, line in ipairs(lines) do
		if line:find("^%.SH ") then
			if inside then
				break
			end
			inside = line:find("MOUSE AND KEY BINDINGS", 1, true) ~= nil
		elseif inside then
			local req, arg = line:match("^%.(%a+)%s*(.*)")
			if req == "INDENT" then
				depth = depth + 1
			elseif req == "UNINDENT" then
				depth, row = depth - 1, nil
			elseif req == "TP" then
				row = nil
			elseif req == "B" and not row then
				local keys = vim.tbl_map(zathura_key, vim.split(unroff(arg), ", ", { plain = true }))
				row = { keys = keys, desc = "", group = group }
				if wanted[group] then
					found[group] = true
					table.insert(rows, row)
				end
			elseif req ~= "sp" and req ~= "br" then
				if line:find("^[.']") or (depth > 0 and not row) then
					error("unexpected line in the manual: " .. line, 0)
				elseif depth == 0 then
					group = unroff(line)
				else
					row.desc = vim.trim(row.desc .. " " .. unroff(line))
				end
			end
		end
	end
	for _, g in ipairs(ZATHURA_GROUPS) do
		if not found[g] then
			error("no " .. g .. " keys in the manual", 0)
		end
	end
	return rows
end

-- nil without zathura; nil and the reason when its manual can't be read or parsed
local function zathura_keys()
	if vim.fn.executable("zathura") == 0 then
		return nil
	end
	local ok, res = pcall(function()
		-- stdout only: man warns on stderr (a locale that isn't generated) and still finds the page
		local man = vim.system({ "man", "-w", "1", "zathura" }, { text = true }):wait()
		local path = vim.split(man.stdout, "\n")[1]
		if man.code ~= 0 or path == "" then
			error("man -w 1 zathura found no manual", 0)
		end
		local page = vim.system({ "gzip", "-dcf", path }, { text = true }):wait()
		if page.code ~= 0 then
			error("can't read " .. path, 0)
		end
		local lines = vim.split(page.stdout, "\n", { trimempty = true })
		return parse_zathura(lines)
	end)
	if ok then
		return res
	end
	return nil, tostring(res)
end

local function lazyvim_version()
	local ok, lock = pcall(function()
		return vim.json.decode(table.concat(vim.fn.readfile(vim.fn.stdpath("config") .. "/lazy-lock.json"), "\n"))
	end)
	local dir = vim.fn.stdpath("data") .. "/lazy/LazyVim"
	local tag = vim.fn.systemlist({ "git", "-C", dir, "describe", "--tags", "--abbrev=0", "--match", "v*" })[1]
	return (vim.v.shell_error == 0 and tag) or (ok and lock.LazyVim and lock.LazyVim.commit:sub(1, 8)) or "?"
end

local CSS = [[
:root{--bg:#171426;--panel:#22162f;--text:#d6e2f5;--muted:#8b9bbd;--accent:#5c729d;--key:#b7cef1;--line:#2e2a45}
@media (prefers-color-scheme: light){:root{--bg:#f6f7fb;--panel:#fff;--text:#1d2233;--muted:#5b6478;--accent:#3d5a8f;--key:#24324f;--line:#dde2ee}}
*{box-sizing:border-box}body{margin:0;padding:24px 16px;background:var(--bg);color:var(--text);font:14px/1.45 system-ui,sans-serif}
header{max-width:1400px;margin:0 auto 16px}h1{margin:0 0 4px;font-size:22px}.meta{color:var(--muted);font-size:12px}
input{width:100%;max-width:420px;margin-top:12px;padding:8px 10px;border-radius:8px;border:1px solid var(--line);background:var(--panel);color:var(--text);font-size:14px}
main{max-width:1400px;margin:0 auto;columns:3 360px;column-gap:16px}
section{break-inside:avoid;background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:10px 12px;margin:0 0 16px}
h2{margin:0 0 6px;font-size:13px;text-transform:uppercase;letter-spacing:.06em;color:var(--accent)}
table{width:100%;border-collapse:collapse}td{padding:3px 0;vertical-align:top;border-top:1px solid var(--line)}tr:first-child td{border-top:0}
td.k{white-space:nowrap;padding-right:10px;width:1%}kbd{font:12px/1.2 ui-monospace,monospace;color:var(--key);background:var(--bg);border:1px solid var(--line);border-radius:4px;padding:1px 5px}
td.w{white-space:normal;width:45%}td.w kbd{display:inline-block}.m{color:var(--muted);font-size:11px;margin-left:4px}.intro{max-width:1400px;margin:0 auto 16px;color:var(--muted)}
@media print{body{background:#fff;color:#000;padding:0;font-size:10px}input,.intro{display:none}main{columns:3}section{border:1px solid #ccc}kbd{color:#000;background:#fff}}
]]

local JS = [[
document.getElementById('q').addEventListener('input',e=>{const q=e.target.value.toLowerCase();
document.querySelectorAll('section').forEach(s=>{let any=false;s.querySelectorAll('tr').forEach(r=>{const hit=!q||r.textContent.toLowerCase().includes(q);r.style.display=hit?'':'none';any=any||hit});s.style.display=any?'':'none'})});
]]

function M.write(bufnr)
	local rows = collect(bufnr)
	local cats, order = {}, {}
	for _, r in ipairs(rows) do
		if not cats[r.cat] then
			cats[r.cat] = {}
			table.insert(order, r.cat)
		end
		table.insert(cats[r.cat], r)
	end
	table.sort(order, function(a, b)
		local pa, pb = a == "general" and 0 or 1, b == "general" and 0 or 1
		return pa == pb and a < b or pa < pb
	end)
	local h = {
		"<!doctype html><html lang=en><head><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'>",
		"<title>Neovim cheat sheet</title><style>" .. CSS .. "</style></head><body><header><h1>Neovim cheat sheet</h1>",
		string.format(
			"<div class=meta>Generated %s from the live config &middot; Neovim %s &middot; LazyVim %s &middot; %d mappings. Regenerate: <kbd>:Cheatsheet</kbd> or <kbd>Space c h</kbd></div>",
			os.date("%Y-%m-%d %H:%M"),
			esc(tostring(vim.version())),
			esc(lazyvim_version()),
			#rows
		),
		"<input id=q placeholder='Filter: type a key or a word (e.g. git, rename, Space f)' autofocus></header>",
		"<p class=intro>Leader is <kbd>Space</kbd>. In Neovim, press <kbd>Space</kbd> (or <kbd>g</kbd>, <kbd>]</kbd>, <kbd>z</kbd>) and wait: the which-key popup shows the same keys live. Mode is normal unless marked.</p><main>",
	}
	for _, cat in ipairs(order) do
		table.sort(cats[cat], function(a, b)
			return a.key < b.key
		end)
		table.insert(h, "<section><h2>" .. esc(cat) .. "</h2><table>")
		for _, r in ipairs(cats[cat]) do
			table.insert(
				h,
				string.format(
					"<tr><td class=k><kbd>%s</kbd>%s</td><td>%s</td></tr>",
					esc(r.key),
					r.mode ~= "normal" and ("<span class=m>" .. r.mode .. "</span>") or "",
					esc(r.desc)
				)
			)
		end
		table.insert(h, "</table></section>")
	end
	local tree = tree_keys()
	if #tree > 0 then
		table.insert(h, "<section><h2>file tree panel (Space e e)</h2><table>")
		for _, r in ipairs(tree) do
			table.insert(
				h,
				string.format(
					"<tr><td class=k><kbd>%s</kbd>%s</td><td>%s</td></tr>",
					esc(r.key),
					r.visual and "<span class=m>visual too</span>" or "",
					esc(r.desc)
				)
			)
		end
		table.insert(h, "</table></section>")
	end
	local zathura, zathura_err = zathura_keys()
	if zathura or zathura_err then
		table.insert(h, "<section><h2>PDF viewer (zathura)</h2><table>")
		if zathura_err then
			table.insert(
				h,
				"<tr><td>Keys not listed: " .. esc(zathura_err) .. ". See <kbd>man zathura</kbd>.</td></tr>"
			)
		end
		-- up to six keys in a row: one <kbd> each, in a column that wraps (class w)
		for _, r in ipairs(zathura or {}) do
			table.insert(
				h,
				string.format(
					"<tr><td class='k w'><kbd>%s</kbd>%s</td><td>%s</td></tr>",
					table.concat(vim.tbl_map(esc, r.keys), "</kbd> <kbd>"),
					r.group ~= "General" and ("<span class=m>" .. esc(r.group) .. "</span>") or "",
					esc(r.desc)
				)
			)
		end
		table.insert(h, "</table></section>")
	end
	-- Flog's keys exist only inside its buffer (ftplugin and our gD), so a live scan of normal buffers misses them
	table.insert(h, "<section><h2>git graph (Space g v)</h2><table>")
	for _, r in ipairs({
		{ "gD", "Commit in diffview (side-by-side diffs)" },
		{ "Enter", "Commit's changes in a split" },
		{ "d d", "Diff the commit against its parent" },
		{ "g ?", "All Flog keys" },
		{ "g q", "Close the graph" },
	}) do
		table.insert(h, string.format("<tr><td class=k><kbd>%s</kbd></td><td>%s</td></tr>", esc(r[1]), esc(r[2])))
	end
	table.insert(h, "</table></section>")
	table.insert(h, "</main><script>" .. JS .. "</script></body></html>")
	vim.fn.mkdir(vim.fn.fnamemodify(M.path, ":h"), "p")
	vim.fn.writefile(vim.split(table.concat(h, "\n"), "\n"), M.path)
	return M.path, #rows, zathura_err
end

-- From a running session: include the LSP keys of the current buffer when a server is attached.
function M.open()
	local path, n, err = M.write(vim.api.nvim_get_current_buf())
	vim.notify(string.format("Cheat sheet: %d mappings -> %s", n, path))
	if err then
		vim.notify("Cheat sheet: zathura's keys not listed: " .. err, vim.log.levels.WARN)
	end
	vim.ui.open(path)
end

-- For chezmoi/scripts: load everything LazyVim loads lazily, attach a language server to a scratch Lua file so its
-- keys are included, write the file, quit.
function M.headless()
	-- `-c` runs before VimEnter, and which-key only registers its groups after startup: wait for it
	if vim.v.vim_did_enter == 0 then
		vim.api.nvim_create_autocmd("VimEnter", {
			once = true,
			callback = function()
				vim.defer_fn(M.headless, 500)
			end,
		})
		return
	end
	vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
	vim.wait(1500) -- which-key and LazyVim's keymaps load on VeryLazy
	local tmp = vim.fn.tempname() .. ".lua"
	vim.fn.writefile({ "local x = 1", "return x" }, tmp)
	vim.cmd("edit " .. vim.fn.fnameescape(tmp))
	local buf = vim.api.nvim_get_current_buf()
	vim.wait(30000, function()
		return #vim.lsp.get_clients({ bufnr = buf }) > 0
	end, 500)
	vim.wait(1000) -- let LspAttach handlers set their keys
	local path, n, err = M.write(buf)
	-- one line: the chezmoi script keeps only the last
	local note = err and (" (zathura's keys not listed: " .. err .. ")") or ""
	io.stdout:write(string.format("cheat sheet: %d mappings -> %s%s\n", n, path, note))
	vim.fn.delete(tmp)
	vim.cmd("qa!")
end

return M
