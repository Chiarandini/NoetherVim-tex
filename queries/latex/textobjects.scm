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
;; yourself. It is for jumping between items and swapping them, for example:
;;
;;   move = { goto_next_start = { ["]i"] = "@item.outer" } },
;;
;; NoetherVim binds `]i` / `[i` and `>i` / `<i` to it. To select an item, use
;; VimTeX's `am` / `im`: NoetherVim keeps treesitter selections out of tex
;; buffers, so a `select` binding of this capture would never be reached there.

(enum_item) @item.outer
