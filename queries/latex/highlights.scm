;extends

;; A theorem-tag query used to live here, painting the second argument of
;; `\begin{thm}{label}{Name}` with `@texTheoremTag`. It has been removed: no
;; such highlight group is defined by VimTeX, by Neovim, or by this plugin, so
;; the query matched nodes and painted them with nothing. NoetherVim's latex
;; bundle implements that colouring itself, against `texRefArg`, which VimTeX
;; does define.

; Highlight the closing `}` of a `\frac{...}` argument as an error when the
; argument still has an unclosed `(`, which is the usual way a fraction ends
; up malformed.
(generic_command
  command: (command_name) @cmd_name
  (#eq? @cmd_name "\\frac")
  arg: (curly_group
    "}" @error
  ) @frac_arg
  (#match? @frac_arg "[(][^)]*$")
  (#set! "priority" 128)
)
