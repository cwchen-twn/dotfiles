-- Personal additions and overrides on top of LazyVim.
return {
	"christoomey/vim-tmux-navigator", -- <C-h/j/k/l> across nvim splits and tmux panes
	"inkarkat/vim-ReplaceWithRegister", -- gr{motion}: replace with register
	{
		"szw/vim-maximizer",
		keys = { { "<leader>sm", "<cmd>MaximizerToggle<CR>", desc = "Maximize/minimize a split" } },
	},
	{ "catgoose/nvim-colorizer.lua", event = { "BufReadPre", "BufNewFile" }, opts = {} },
	{ "kylechui/nvim-surround", version = "*", event = "VeryLazy", opts = {} },

	-- sessions: auto-session (<leader>wr / <leader>ws) instead of LazyVim's persistence.nvim
	{ "folke/persistence.nvim", enabled = false },
	{
		"rmagatti/auto-session",
		lazy = false,
		keys = {
			{ "<leader>wr", "<cmd>AutoSession restore<CR>", desc = "Restore session for cwd" },
			{ "<leader>ws", "<cmd>AutoSession save<CR>", desc = "Save session for cwd" },
		},
		opts = {
			auto_restore = false,
			suppressed_dirs = { "~/", "~/Dev/", "~/Downloads", "~/Documents", "~/Desktop/" },
		},
	},

	-- tabs in the bufferline (we use <leader>t* for tabs)
	{ "akinsho/bufferline.nvim", opts = { options = { mode = "tabs", separator_style = "slant" } } },

	-- dashboard: keep the NEOVIM header
	{
		"goolord/alpha-nvim",
		opts = function(_, dashboard)
			dashboard.section.header.val = {
				"                                                     ",
				"  ███╗   ██╗███████╗ ██████╗ ██╗   ██╗██╗███╗   ███╗ ",
				"  ████╗  ██║██╔════╝██╔═══██╗██║   ██║██║████╗ ████║ ",
				"  ██╔██╗ ██║█████╗  ██║   ██║██║   ██║██║██╔████╔██║ ",
				"  ██║╚██╗██║██╔══╝  ██║   ██║╚██╗ ██╔╝██║██║╚██╔╝██║ ",
				"  ██║ ╚████║███████╗╚██████╔╝ ╚████╔╝ ██║██║ ╚═╝ ██║ ",
				"  ╚═╝  ╚═══╝╚══════╝ ╚═════╝   ╚═══╝  ╚═╝╚═╝     ╚═╝ ",
				"                                                     ",
			}
		end,
	},

	-- telescope: our keys, <C-j>/<C-k> in the prompt, hidden files
	{
		"nvim-telescope/telescope.nvim",
		keys = {
			{ "<leader>ff", "<cmd>Telescope find_files<cr>", desc = "Find files in cwd" },
			{ "<leader>fr", "<cmd>Telescope oldfiles<cr>", desc = "Recent files" },
			{ "<leader>fs", "<cmd>Telescope live_grep<cr>", desc = "Find string in cwd" },
			{ "<leader>fc", "<cmd>Telescope grep_string<cr>", desc = "Find string under cursor in cwd" },
		},
		opts = function(_, opts)
			local actions = require("telescope.actions")
			opts.defaults = vim.tbl_deep_extend("force", opts.defaults or {}, {
				path_display = { "truncate" },
				mappings = {
					i = {
						["<C-k>"] = actions.move_selection_previous,
						["<C-j>"] = actions.move_selection_next,
						["<C-q>"] = actions.send_selected_to_qflist + actions.open_qflist,
					},
				},
			})
			local ignore = { "node_modules", "%.git/", "%.venv" }
			opts.pickers = vim.tbl_deep_extend("force", opts.pickers or {}, {
				find_files = { hidden = true, file_ignore_patterns = ignore },
				live_grep = {
					file_ignore_patterns = ignore,
					additional_args = function()
						return { "--hidden" }
					end,
				},
			})
		end,
	},

	-- completion: <C-j>/<C-k> to move through suggestions
	{
		"hrsh7th/nvim-cmp",
		opts = function(_, opts)
			local cmp = require("cmp")
			opts.mapping = vim.tbl_extend("force", opts.mapping or {}, {
				["<C-k>"] = cmp.mapping.select_prev_item(),
				["<C-j>"] = cmp.mapping.select_next_item(),
			})
		end,
	},

	-- LSP servers LazyVim's language extras don't cover (mason installs them).
	-- tombi replaces lang.toml's taplo; gh_actions_ls attaches only under .gitea/.github/.forgejo workflows.
	{
		"neovim/nvim-lspconfig",
		opts = {
			servers = {
				html = {},
				cssls = {},
				bashls = {},
				lemminx = {},
				fish_lsp = {},
				gh_actions_ls = {},
				postgres_lsp = {},
				taplo = { enabled = false },
				tombi = {},
				texlab = {}, -- .tex (not LazyVim's lang.tex extra: it pulls in vimtex)
			},
		},
	},
	-- mason packages that are not lspconfig servers (those are auto-installed from `servers`):
	-- rust-analyzer (rustaceanvim takes it from PATH; fish puts mason/bin before ~/.cargo/bin's rustup stub),
	-- and actionlint (CI workflows). shellcheck (bashls diagnostics) comes from apt/Homebrew (ansible base role).
	{
		"mason-org/mason.nvim",
		opts = {
			ensure_installed = {
				"rust-analyzer",
				"actionlint",
				"tree-sitter-cli", -- LazyVim installs it on its own; declared so the Mason sync never prunes it
			},
		},
	},

	-- git graph (fugitive-based)
	{
		"rbong/vim-flog",
		cmd = { "Flog", "Flogsplit", "Floggit" },
		dependencies = { "tpope/vim-fugitive" },
		keys = {
			{ "<leader>gv", "<cmd>Flog<cr>", desc = "Git graph (Flog)" },
		},
		init = function()
			-- gD on a commit in the graph: its changes in diffview, a file list with side-by-side diffs.
			-- A FileType autocmd, not Flog's own maps: its ftplugin runs first and this only adds a key.
			vim.api.nvim_create_autocmd("FileType", {
				pattern = "floggraph",
				callback = function(ev)
					vim.keymap.set("n", "gD", function()
						local commit = vim.fn["flog#floggraph#commit#GetAtLine"](".")
						if type(commit) == "table" and commit.hash then
							vim.cmd("DiffviewOpen " .. commit.hash .. "^!")
						end
					end, { buffer = ev.buf, desc = "Commit in diffview" })
				end,
			})
		end,
	},

	-- side-by-side diffs: working tree vs index, a commit (from Flog: gD), one file's history
	{
		"sindrets/diffview.nvim",
		cmd = { "DiffviewOpen", "DiffviewClose", "DiffviewFileHistory", "DiffviewToggleFiles" },
		keys = {
			{ "<leader>gd", "<cmd>DiffviewOpen<cr>", desc = "Diffview (working tree)" },
			{ "<leader>gH", "<cmd>DiffviewFileHistory %<cr>", desc = "Diffview file history" },
		},
		opts = {},
	},

	-- inline images and mermaid diagrams in markdown (kitty graphics protocol, through tmux's passthrough).
	-- Needs ImageMagick (base role). snacks runs `mmdc` for mermaid: ~/.local/bin/mmdc is a link to mermaid-render,
	-- which draws on the installed Brave with the mise-pinned mermaid (no mermaid-cli, no Chrome download).
	-- doc.conceal hides a mermaid block's source (snacks' markdown query gives it lang "mermaid", type "chart") and
	-- math (as before) while the cursor is outside; the cap is raised from 80x40 cells so tall charts stay readable.
	-- <leader>mz zooms into a viewer for what the cap still shrinks.
	-- formats is snacks' list without "pdf", which cwchen.util.pdf opens in the PDF viewer; a list replaces snacks'
	-- own, so it is given whole.
	{
		"folke/snacks.nvim",
		opts = {
			image = {
				enabled = true,
				formats = {
					"png",
					"jpg",
					"jpeg",
					"gif",
					"bmp",
					"webp",
					"tiff",
					"heic",
					"avif",
					"mp4",
					"mov",
					"avi",
					"mkv",
					"webm",
					"icns",
				},
				doc = {
					max_width = 120,
					max_height = 80,
					conceal = function(lang, type)
						return type == "math" or lang == "mermaid"
					end,
				},
			},
		},
		keys = {
			{
				"<leader>mz",
				function()
					require("cwchen.util.mermaid_zoom").zoom()
				end,
				desc = "Mermaid: zoom block in image viewer",
				ft = "markdown",
			},
			{
				"<leader>mZ",
				function()
					require("cwchen.util.mermaid_zoom").zoom(nil, true)
				end,
				desc = "Mermaid: re-render block (skip cache) and zoom",
				ft = "markdown",
			},
		},
	},

	-- LazyVim's markdown extra sets heading.icons = {}; put render-markdown's own default icons back
	{
		"MeanderingProgrammer/render-markdown.nvim",
		opts = { heading = { icons = { "󰲡 ", "󰲣 ", "󰲥 ", "󰲧 ", "󰲩 ", "󰲫 " } } },
	},

	-- markdown preview (from LazyVim's markdown extra): open in the default browser, on localhost only
	{
		"iamcco/markdown-preview.nvim",
		keys = {
			{ "<leader>mp", "<cmd>MarkdownPreviewToggle<cr>", desc = "Markdown Preview", ft = "markdown" },
			{ "<leader>ms", "<cmd>MarkdownPreviewStop<cr>", desc = "Stop Markdown Preview", ft = "markdown" },
		},
		init = function()
			vim.g.mkdp_auto_close = 1
			vim.g.mkdp_open_to_the_world = 0
			vim.g.mkdp_open_ip = "127.0.0.1"
			vim.g.mkdp_port = "8888"
			vim.g.mkdp_echo_preview_url = 1
			vim.g.mkdp_page_title = "${name}"
		end,
	},
}
