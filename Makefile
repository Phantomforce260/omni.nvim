NVIM_BIN ?= nvim
PYTHON ?= python3

TEST_DEPS_DIR := tests/deps
MINI_NVIM := $(TEST_DEPS_DIR)/mini.nvim

.PHONY: test test-lua test-python test-deps clean-test-deps

test: test-lua test-python

test-deps:
	@if [ -d "$(MINI_NVIM)" ]; then \
		echo "mini.nvim already present at $(MINI_NVIM)"; \
	else \
		mkdir -p $(TEST_DEPS_DIR); \
		git clone --depth=1 https://github.com/echasnovski/mini.nvim $(MINI_NVIM); \
	fi

test-lua: test-deps
	$(NVIM_BIN) --headless --noplugin -u tests/minimal_init.lua \
		-c "lua MiniTest.run()"

test-python:
	$(PYTHON) -m unittest discover -s python/tests -p 'test_*.py' -v

clean-test-deps:
	rm -rf $(MINI_NVIM)
