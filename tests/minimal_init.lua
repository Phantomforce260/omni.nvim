-- Minimal init for omni.nvim tests (mini.test)
local root = vim.fn.getcwd()

-- Ensure plugin is on runtimepath
vim.opt.runtimepath:prepend(root)

-- mini.test dependency
local mini_path = root .. "/tests/deps/mini.nvim"
if vim.fn.isdirectory(mini_path) == 0 then
    error("mini.nvim not found at tests/deps/mini.nvim. Run: make test-deps")
end
vim.opt.runtimepath:append(mini_path)

-- Keep tests deterministic
vim.o.swapfile = false
vim.o.shadafile = "NONE"

require("mini.test").setup({
    collect = {
        find_files = function()
            return vim.fn.globpath("tests", "test_*.lua", true, true)
        end
    }
})

