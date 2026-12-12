;; extends

;; This plugin's own motions no longer read this file. `]g`, `]p` and `]x`
;; match environment names in Lua (see treesitter_textobjects.lua), because a
;; `#match?` predicate is a literal in a static file and so can only ever know
;; one naming convention: `theorem`/`proof` or `thm`/`Proof`, never both, and
;; never the reader's own.
;;
;; The one pattern below is kept for readers who do install
;; nvim-treesitter-textobjects, which has no latex list-item capture of its
;; own. It is inert without that plugin, and with it you bind the capture
;; yourself, for example:
;;
;;   vim.keymap.set({ "n", "x", "o" }, "]i", function()
;;     require("nvim-treesitter-textobjects.move").goto_next_start("@item.outer")
;;   end)
;;
;; NoetherVim binds `]i` / `[i` to jump between items and `>I` / `<I` to swap
;; them. To select an item, VimTeX's `am` / `im` already do.

(enum_item) @item.outer
