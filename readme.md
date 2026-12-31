# noethervim-tex

A LaTeX companion plugin for Neovim, built for mathematical writing. Provides context-aware LuaSnip snippets, treesitter textobject navigation, completion sources for preamble fragments and figure names, custom syntax highlights, and a spell dictionary of about a thousand mathematical terms.

Standalone by design, but integrates seamlessly with [NoetherVim](https://github.com/Chiarandini/NoetherVim) as part of its `latex` bundle.

![Preamble completion, treesitter structure jumps, accent-aware spell check, and math snippets](assets/tour.gif)

---

## Philosophy

- **Mathematical writing first.** Snippets, abbreviations, and textobjects are tailored to theorem-proof workflows — definitions, propositions, lemmas, corollaries, examples, and exercises.
- **Context-aware.** Snippets expand only where they make sense: math symbols in math zones, text formatting in text zones, preamble templates outside `\begin{document}`.
- **No extra dependencies.** Treesitter textobjects use native `vim.treesitter` — no `nvim-treesitter-textobjects` plugin required.
- **Extensible.** Write your own snippets using the public helper API, or add extra snippet directories via configuration.

---

## Requirements

- Neovim >= 0.10
- [LuaSnip](https://github.com/L3MON4D3/LuaSnip) >= 2.2 — snippet engine
- [VimTeX](https://github.com/lervag/vimtex) — environment and math zone detection
- Treesitter `latex` parser — for textobject navigation and syntax highlights

Optional:
- [blink.cmp](https://github.com/Saghen/blink.cmp) — for the preamble and figure completion sources

---

## Installation

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{ "Chiarandini/NoetherVim-tex",
  ft = "tex",
  opts = {},
}
```

If using NoetherVim, the plugin is already included in the `latex` bundle — no extra setup needed.

---

## Configuration

```lua
require("noethervim-tex").setup({
  preamble            = {                        -- fragments and templates
    folders = { "preamble", "~/my/preambles/" }, -- project first, then library
    mode    = "vendor",                          -- library fragments: copy, or "inline"
  },
  extra_snippet_paths = { "~/shared-snippets/" },-- additional LuaSnip load paths
  textobjects         = true,                    -- treesitter navigation (default: true)
  figure_folders      = { "figures", "images" }, -- searched for figure filenames
  paragraph           = {                        -- writing-paragraph text object
    key                = "g",                    -- bound as ig / ag
    override_paragraph = false,                  -- true also takes over ip / ap
    environments       = "all",                  -- or { "align", "itemize", ... }
    items              = true,
    sections           = true,
  },
  accent_spell        = {                        -- LaTeX-accent spell diagnostics
    enabled        = true,
    severity       = vim.diagnostic.severity.INFO,
    debounce_ms    = 250,
    decoder_extras = {},
  },
})
```

Or via lazy.nvim `opts`:

```lua
{ "Chiarandini/NoetherVim-tex", opts = {
    preamble = { folders = { "preamble", "~/my/preambles/" } },
    textobjects = false,
} }
```

| Option | Type | Default | Description |
|---|---|---|---|
| `preamble.folders` | table | `{ "preamble", stdpath("config")/preamble/ }` | Searched in order; relative resolves against the document, absolute is your library |
| `preamble.mode` | `"vendor"` \| `"inline"` | `"vendor"` | A library fragment is copied into the project and referenced, or pasted between marker lines |
| `preamble.vars` | table | `{}` | Template placeholder values, e.g. `{ author = "A. Name" }` |
| `preamble.hint` | boolean | `true` | In an empty `.tex` buffer, name `:NoetherTexNew`, or your key for it |
| `preamble.builtin_templates` | boolean | `true` | Offer the templates that ship with the plugin besides your own |
| `extra_snippet_paths` | table | `{}` | Additional directories for LuaSnip to load |
| `follow` | table \| `false` | enabled | PDF-follows-cursor; `{ event = "moved"\|"held", debounce = 150 }`, `false` skips it |
| `titlecase.acronyms` | table | `{}` | Acronyms that survive title-casing, as `{ "DVR" }`; without them `DVR` renders `Dvr` |
| `ref_tag.abbreviations` | table | `{}` | Ordered `{from, to}` pairs shortening an auto-generated label |
| `ref_tag.acronyms` | table | `{}` | Same, applied after the first letter is lowercased |
| `theorem_highlight` | boolean | `true` | Colors the label argument of `\begin{thm}{Name}{label}` |
| `textobjects` | table \| boolean | enabled | Treesitter navigation motions; `false` disables them, a table configures names and keys |
| `paragraph` | table \| `false` | enabled | Writing-paragraph text object; `false` disables it |
| `paragraph.key` | string | `"g"` | Letter it binds under, as `i<key>` / `a<key>` |
| `paragraph.override_paragraph` | boolean | `false` | Move the writing paragraph to `ip`/`ap`, and the blank-line one to `i<key>`/`a<key>` |
| `paragraph.environments` | `"all"` \| table | `"all"` | Which `\begin`/`\end` names break a paragraph |
| `paragraph.items` | boolean | `true` | `\item` opens a new paragraph |
| `paragraph.sections` | boolean | `true` | Sectioning commands break a paragraph |
| `accent_spell.enabled` | boolean | `true` | Diagnostics for LaTeX-accented misspellings |
| `accent_spell.emit_diagnostic` | boolean | `true` | Whether to emit the INFO `vim.diagnostic` entry; SpellBad highlight is independent |
| `accent_spell.severity` | integer | `INFO` | `vim.diagnostic.severity.{HINT,INFO,WARN,ERROR}` |
| `accent_spell.debounce_ms` | integer | `250` | Refresh debounce window |
| `accent_spell.decoder_extras` | table | `{}` | `{ [accent..letter] = "unicode" }` overrides |
| `snippets.conventions` | boolean | `false` | Two-argument theorem family; see [Switchable sets](#switchable-sets) (not read under NoetherVim's snippet manager) |
| `snippets.acronyms` | boolean | `false` | Prose shorthand; see [Switchable sets](#switchable-sets) (not read under NoetherVim's snippet manager) |

---

## Features

### Treesitter textobject navigation

Jump between LaTeX structures. All mappings are buffer-local to `tex`/`latex` filetypes, and work in normal, visual and operator-pending mode: `d]g` deletes from the cursor to the start of the next theorem, `v]g` extends a selection there.

| Keymap | Description |
|---|---|
| `]g` / `[g` | Next / prev theorem environment |
| `]p` / `[p` | Next / prev `\begin{proof}` |
| `]P` / `[P` | Next / prev `\end{proof}` |
| `]x` / `[x` | Next / prev `\begin{example}` |
| `]X` / `[X` | Next / prev `\end{example}` |

Jumps are added to the jumplist, so `<C-o>` returns to the previous position. The cursor lands on the `\begin` (or `\end`) itself, so an operator takes the whole command.

Which environments count is configuration rather than a fixed list, because the names in a document are yours. `]g` matches theorem, thm, definition, defn, lemma, lem, proposition, prop, corollary, cor, remark and titledBox; `]p` matches proof and Proof; `]x` matches example. Those are every environment this plugin's own snippets declare or emit, in both spellings, so `amsart` and `thmset` produce a document its own motions can navigate.

```lua
textobjects = {
  theorem  = { envs = { "thm", "defn" } },   -- replaces the list
  exercise = { envs = { "Exercise" }, next = "]e", prev = "[e",
               desc = "exercise" },          -- a motion of your own
  example  = false,                          -- drop one
  chapter  = { node = "chapter", next = "]c", prev = "[c",
               desc = "chapter" },           -- see below
}
```

Chapter navigation ships unbound. `]c` and `[c` are Vim's diff-mode change motions and gitsigns' hunk motions, which a tex buffer wants as much as any other file does.

The proof motions take `]p`, `[p`, `]P` and `[P`, which are Vim's put-with-indent in every other buffer. A tex document is jumped through by its proofs far more often than it is pasted into with indent; to keep Vim's keys instead, set `textobjects = { proof = false, proof_end = false }`.

### Writing-paragraph text object

Vim's `ip` is delimited by blank lines and nothing else, which is the wrong notion of "paragraph" in a tex document. Display math, list environments and theorem bodies are routinely written with no blank line around them, so `vip` on a line of writing swallows the equation below it and the writing after that — three unrelated things, one selection.

`ig` / `ag` break on structure as well as on blank lines. A paragraph is a maximal run of consecutive lines that does not cross:

| Boundary | Examples |
|---|---|
| A blank line | as before |
| Display-math delimiters | `\[`, `\]`, `$$` |
| Any environment boundary | `\begin{align*}`, `\end{itemize}`, `\begin{theorem}` |
| Sectioning | `\part` … `\subparagraph`, starred or bracketed |
| `\item` | *opens* a paragraph rather than ending one |

```tex
Let $X$ be a space. Then          <- vig selects this line alone
\begin{align*}
  a &= b                          <- vig here selects the math body
\end{align*}
and therefore $X$ is nice.        <- and this line alone
```

Two behaviours fall out of the definition rather than being special-cased: inside `align*` the object is the math body, because the `\begin`/`\end` lines bound it; inside `itemize` it is one item, with its continuation lines, because the next `\item` ends it.

A boundary line is a paragraph of its own, so the object never fails to answer — `vig` on `\begin{align*}` selects that line. Use vimtex's `ie`/`ae` to take an environment as a whole.

Set `override_paragraph = true` and the two objects trade keys — which is the point of the feature if `vip` is the motion your hands already know:

| | `override_paragraph = false` (default) | `override_paragraph = true` |
|---|---|---|
| `ip` / `ap` | Vim's blank-line paragraph | **writing paragraph** |
| `ig` / `ag` | writing paragraph | Vim's blank-line paragraph |
| `iP` / `aP` | vimtex section | vimtex section |

Both notions stay one keystroke away either way, and neither key duplicates the other. `iP`/`aP` is deliberately left alone: in a vimtex buffer that is already the section text object. The `}` and `{` motions are untouched too, so `V}` still works.

It is off by default because shadowing a builtin text object should be the reader's decision.

Boundaries are recognised line-wise, anchored at the first non-blank character; `text \[` sharing one line is not seen as a boundary. In practice display math opens its own line, and keeping the test line-wise keeps the object linewise and predictable.

> With [mini.ai](https://github.com/echasnovski/mini.ai) installed the object registers through `vim.b.miniai_config`, because mini.ai owns `a` and `i` and dispatches the following letter itself — a buffer-local `ip` mapping would never be reached. Without mini.ai it installs as plain buffer-local `x`/`o` mappings. Either way, non-tex buffers keep the builtin paragraph.

### Figure completion (blink.cmp)

Inside `\incfig{}`, `\includegraphics{}`, or the second argument of `\import{}{}`, completion offers the figure filenames it finds, extensions stripped and duplicates merged so a figure saved as both `.svg` and `.pdf` appears once. It completes names only: `FIG` and `<N>SFIG` already template the figure block.

`figure_folders` is searched in order and the first one that exists wins, resolved against the **document** rather than the working directory, so it keeps working when you open a paper from elsewhere. A string, an absolute path, or a function returning either is also accepted.

### Preambles: fragments and templates

A preamble is built from fragments: `.tex` files in a preamble folder, each holding one piece. Type `@` at the start of a line in a preamble to pick one from a completion menu (blink.cmp), or run `:NoetherTexFragment`. A template is the start of a whole document, and `:NoetherTexNew` starts one from it.

No fragments ship. A fragment is any `.tex` file in a preamble folder; its first comment line becomes its description, and optional header lines declare what it needs:

```tex
% Theorem boxes
% requires: packages
% class: book, report
\tcbuselibrary{theorems}
```

A missing requirement, a different class or engine, and a package loaded twice with conflicting options each produce a warning when the fragment goes in.

| Folder | Default | Accepting a fragment |
|---|---|---|
| **project**: a relative entry, found by walking up from the document | `preamble` | writes `\input{...}` |
| **library**: an absolute entry | `preamble/` in your Neovim config | copies it into the project and writes `\input{preamble/name}` (`mode = "vendor"`), or pastes it between `% preamble:begin` / `% preamble:end` lines (`mode = "inline"`) |

A library path exists on one machine only, so a document never references one: vendoring keeps the main file short and the document compiling wherever the project goes, and inline gives one self-contained file. A bang (`:NoetherTexFragment!`, `:NoetherTexNew!`) uses the other mode. An existing project copy is never overwritten. `\input` paths resolve from the main file (the VimTeX root, else a `%! TEX root` magic comment), so a fragment added from `chapters/three.tex` still points at the right place.

Five templates ship, each a plain, self-contained file: `paper` (amsart), `homework`, `notes`, `book` and `slides` (beamer). Yours sit beside them, and one with the same name replaces the built-in. In either picker, `<C-e>` on a built-in template opens your own copy to change, and `<C-y>` copies any template to a new name; the footer lists the keys.

| Command | |
|---|---|
| `:NoetherTexNew [name]` | start a document: fills an empty buffer, or asks for a new file when the buffer has text |
| `:NoetherTexSaveTemplate [name]` | make a template from the current document: title and author become fields, library fragments become `\input{name}` again, the writing is taken out |
| `:NoetherTexTemplate [name]` | edit a template, or start a new one; a built-in one opens as your copy |
| `:NoetherTexFragment [name]` | insert a fragment at the cursor |

`:NoetherTexSaveTemplate` and `:NoetherTexTemplate` open an unsaved buffer, so `:w` keeps the template and `:q!` drops it. No keys are mapped; NoetherVim binds these to `<localleader>p` followed by `n`, `s`, `t` and `f`. Another plugin can start a named file with `require("noethervim-tex.preamble").create({ path = ..., template = ..., vars = { title = ... } })`.

A template of yours is a `.tex` file in the library's `templates/` folder. Each `\input{name}` line naming a fragment is expanded as above, `<<name>>` placeholders become snippet tabstops (or are filled from `preamble.vars`; `<<date>>` and `<<year>>` always are), and `<<cursor>>` marks where the cursor ends:

```tex
% Lecture notes
\documentclass{book}
\input{packages}
\input{proofs}
\title{<<title>>}
\begin{document}
<<cursor>>
\end{document}
```

`:checkhealth noethervim-tex` reports the folders, the mode, and what each library holds. Full reference: `:h noethervim-tex-preamble-source`.

### Treesitter highlights

**Theorem labels.** An environment written in the two-argument form carries a name and a label:

```tex
\begin{thm}{Pythagorean Theorem}{pythagoras}
```

The first is prose and the second is machinery, so the second is painted with `texRefArg`, VimTeX's group for a reference argument. Apt, since a label is precisely what a reference points at, and every colorscheme already themes it. Nothing is said about which environment names qualify, so it works whatever you call your theorems. Set `theorem_highlight = false` to turn it off.

**Frac mismatch.** The closing `}` of a `\frac{...}` argument is highlighted as an error when the argument still has an unclosed `(`, which is the usual way a fraction ends up malformed.

### Spell dictionary

Two spell additions ship with the plugin:

- `spell/en.utf-8.add`: about a thousand mathematical and academic terms (homomorphism, Noetherian, cohomology, …).
- `spell/accents.utf-8.add`: Unicode forms of common LaTeX-accented proper nouns — Kähler, Hölder, Erdős, Poincaré, Schrödinger, Möbius, Bézier, Bézout, Fréchet, Brézis, naïve, café, résumé, étalé, plus a handful of broader entries.

Both are compiled to `.spl` automatically on plugin load and appended to your spellfile list.

### LaTeX accent spell-check

Vim's spell tokeniser splits `K\"ahler` into `K` and `ahler` and flags the fragment. With vimtex's conceal-accents on, vim instead silently skips the trailing letters of `K\"ohler` (a typo for `\"a`).

This plugin attaches `vim.diagnostic` entries spanning the **whole** LaTeX-encoded token. Each accented token is decoded to Unicode (`K\"ahler` → `Kähler`); if the decoded form isn't in the spellfile you get an INFO diagnostic over the whole token. Math regions and comments are excluded via the latex treesitter parser.

Commands:

| Command | Action |
|---------|--------|
| `:NoetherTexAccentSpell {enable\|disable\|toggle}` | Per-buffer on/off |
| `:NoetherTexAccentAdd [word]` | `:spellgood` the decoded form of cword (or arg) |
| `:NoetherTexAccentMarkWrong [word]` | `:spellwrong` the decoded form |
| `:NoetherTexAccentSuggest` | `vim.ui.select` over `spellsuggest()` results; selection re-encoded to LaTeX |
| `:NoetherTexAccentDiagnostic {on\|off\|toggle}` | Toggle the INFO diagnostic; SpellBad highlight stays |

`<Plug>` mappings (no default keys; bind whatever you like). The `add`/`mark_wrong`/`suggest` functions all fall through to vim's native `zg`/`zw`/`z=` when there's no accent token under the cursor, so it's safe to override the lowercase keys directly:

```lua
vim.keymap.set("n", "zg", "<Plug>(noethervim-tex-accent-add)",        { remap = true, desc = "spell: add (latex-aware)" })
vim.keymap.set("n", "zw", "<Plug>(noethervim-tex-accent-mark-wrong)", { remap = true, desc = "spell: mark wrong (latex-aware)" })
vim.keymap.set("n", "z=", "<Plug>(noethervim-tex-accent-suggest)",    { remap = true, desc = "spell: suggest (latex-aware)" })
```

`z=` re-encodes the chosen Unicode suggestion back to its LaTeX form before replacing — so picking `Kähler` from the picker writes `K\"ahler` back to the buffer.

Configuration:

```lua
require("noethervim-tex").setup({
  accent_spell = {
    enabled         = true,                            -- default
    emit_diagnostic = true,                            -- INFO entry alongside SpellBad highlight
    severity        = vim.diagnostic.severity.INFO,    -- HINT|INFO|WARN
    debounce_ms     = 250,                             -- default
    decoder_extras  = { ['"y'] = "ÿ" },                -- map (accent..letter)
  },
})
```

If the INFO entry in `:Trouble` / signcolumn feels noisy, set `emit_diagnostic = false` (or run `:NoetherTexAccentDiagnostic off`). The red SpellBad highlight stays.

See `:h noethervim-tex-accent-spell` for the full reference.

---

## Snippets

LuaSnip snippets, in two groups. `LuaSnip/tex/` is always on and holds only what compiles in any LaTeX document. `snippets/` holds two sets that ship switched off, `conventions` and `acronyms`, each of which assumes something about you rather than about LaTeX; see [Switchable sets](#switchable-sets).

Many support visual selection: select text, press the snippet trigger, and the selection wraps into the expanded snippet.

Snippets are either **manual** (expand with the LuaSnip expand key) or **auto** (expand immediately when the trigger is typed in the correct context).

![Auto-expanding snippets in and out of math zones](assets/snippets.gif)

### Switchable sets

```lua
snippets = { conventions = true, acronyms = true }   -- both default false
```

Under [NoetherVim](https://github.com/Chiarandini/NoetherVim), its snippet manager (snipdex) loads these snippets from the plugin's `snippet-collections.json`: the two sets are the collections `NoetherVim-tex/conventions` and `NoetherVim-tex/acronyms`, switched on in the snippet picker's collections view (`<Space>cs`, then `<A-c>`), and the `snippets` option is not read (a value you set is moved there once).

- **`conventions`**: the theorem family as `:thm`, `:defn`, `:prop`, `:lem`, `:cor`, `:example`, `:exercise` and `:box`, in the two-argument `\begin{defn}{Name}{label}` form with an `\index` entry. Off because that form needs declarations a reader's preamble may not have; the [LaTeX setup guide](https://nathanaelsrawley.com/noethervim/guides/latex-setup/) writes them out.
- **`acronyms`**: prose shorthand, where `tfae` becomes "the following are equivalent" and `wlog`, `wrt`, `ftsoc`, `SES` and `iff` do the same. Off for a different reason: it needs no preamble at all, it is simply one writer's vocabulary, and `fg` and `st` shadow real words.

Everything outside these two works in any LaTeX document, emitting only base LaTeX plus what `mathpkgs` installs.

### Preamble

Active only before `\begin{document}`, so the triggers disappear once the body
starts. All manual, and self-contained: no file IO, nothing to configure. To
pull in your own modular preamble fragments instead, type `@` at the start of a
line (see [Preamble completion](#preamble-completion-blinkcmp)).

| Trigger | Expands to |
|---|---|
| `amsart` | `amsart` skeleton with hyperref, cleveref, and the `thmset` declarations |
| `standalone` | `standalone` class set up for a single TikZ figure |
| `mathpkgs` | amsmath, amssymb, amsthm, mathtools, mathrsfs, hyperref, cleveref |
| `thmset` | amsthm declarations, all sharing `theorem`'s counter |
| `geom` | `geometry` margins |

### Environments

Structured LaTeX environments with auto-generated labels and reference tags.

> The `:` triggers below are the `conventions` set and are **off by default**. They emit `\begin{defn}{Name}{label}`, a two-argument form that needs declarations your preamble may not have. Turn them on with `snippets = { conventions = true }`; the [LaTeX setup guide](https://nathanaelsrawley.com/noethervim/guides/latex-setup/) writes out the declarations.

**Manual triggers** (`:` prefix):

| Trigger | Expands to |
|---|---|
| `:thm <title>` | Theorem with label, optional Proof block |
| `:defn <title>` | Definition with label, index entry |
| `:prop <title>` | Proposition with label, Proof block |
| `:cor <title>` | Corollary with label, Proof block |
| `:lem <title>` | Lemma with label, Proof block |
| `:example <title>` | Example with label |
| `:exercise` | Exercise with Answer block |
| `:box <title>` | TitledBox with label |
| `:<envname>` | Generic `\begin{<envname>}...\end{<envname>}` |

**Auto triggers**:

| Trigger | Expands to |
|---|---|
| `ENV` | Generic `\begin{env}...\end{env}` |
| `nn` | equation environment |
| `EAS` | align* environment |
| `EEN` | enumerate environment |
| `EIT` | itemize environment |
| `FIG` | figure with `\includegraphics` |
| `<N>SFIG` | N subfigures inside a figure (e.g. `3SFIG`) |

### Math

Active only in math zones. All auto triggers unless noted.

**Fractions and operators**:

| Trigger | Output | Notes |
|---|---|---|
| `ff` | `\frac{}{}` | manual |
| `FF` | `\frac{}{}` | auto, requires non-alpha prefix |
| `//` | `\frac{}{}` | auto |
| `pf` | `\frac{\partial}{\partial}` | partial fraction |
| `pp` | `\partial` | |
| `DF` | `\mathrm{d}` | upright differential |
| `dV` | `\frac{\mathrm{d}}{\mathrm{d} }` | |
| `der` | derivative evaluated at point | |
| `ee` | `e^{}` | requires non-alpha prefix |
| `exp` | `exp()` | requires non-alpha prefix |
| `intinf` | `\int_{-\infty}^{\infty}` | |

**Delimiters**:

| Trigger | Output |
|---|---|
| `((` | `\left( ... \right)` |
| `[[` | `\left[ ... \right]` |
| `{{` | `\left\{ ... \right\}` or `\left\{ ... \mid ... \right\}` (choice) |
| `\|\|` | `\left\| ... \right\|` |
| `<<` | `\langle ... \rangle` |

**Decorations**:

| Trigger | Output |
|---|---|
| `BB` | `\overline{}` |
| `HH` | `\hat{}` |
| `WH` | `\widehat{}` |
| `WT` | `\widetilde{}` |
| `TL` | `\tilde{}` |
| `UU` | `\underline{}` |
| `TT` | `\text{}` |

**Arrows**:

| Trigger | Output | Name |
|---|---|---|
| `->` | `\to` | |
| `-x>` | `\xrightarrow{}` | labeled arrow |
| `-h>` | `\hookrightarrow` | injection |
| `-2>` | `\twoheadrightarrow` | surjection |
| `-e>` | `\rightrightarrows` | equalizer |
| `-d>` | `\dashrightarrow` | rational map |
| `!>` | `\mapsto` | |

**Symbols and operators**:

| Trigger | Output |
|---|---|
| `cc` | `\subseteq` |
| `SS` | `\supseteq` |
| `CC` | `\circ` |
| `00` | `\emptyset` |
| `BH` | `\backslash` |
| `WW` | `\wedge` |
| `BL` | `\bullet` |
| `==` | `&=` (in align) |

**Sub/superscripts**:

| Trigger | Output |
|---|---|
| `__` | `_{}` |
| `^^` | `^{}` |

**Other**:

| Trigger | Output |
|---|---|
| `kk` | `\[ ... \]` display math |
| `mm` | `$ ... $` inline math (in text) |
| `qtq` | `\qquad \text{} \qquad` |
| `QLQ` | `\qquad\Longleftrightarrow\qquad` |

**Matrices** (regex triggers):

| Trigger | Output |
|---|---|
| `mat:MxN` | M-by-N matrix (e.g. `bmat:3x2`) |
| `mat:N` | N-by-N square matrix (e.g. `pmat:4`) |

Prefix with `b`, `B`, `p`, `v`, or `V` for bmatrix, Bmatrix, pmatrix, vmatrix, Vmatrix. Append `a` for augmented matrices.

### Text formatting

Active in text zones. All manual triggers.

| Trigger | Output |
|---|---|
| `i` | `\emph{}` |
| `b` | `\textbf{}` |
| `bi` | `\textbf{\emph{}}` |
| `ib` | `\emph{\textbf{}}` |
| `fn` | `\footnote{}` |
| ` `` ` | ` ``...'' ` (quotation, auto) |

### Document structure

Auto triggers for sectioning commands with optional labels (cycle with choice node).

| Trigger | Output |
|---|---|
| `PART` | `\part{}` |
| `CHA` | `\chapter{}` |
| `SSE` | `\section{}` |
| `SSS` | `\subsection{}` |
| `SS2` | `\subsubsection{}` |
| `SS*` | `\subsection*{}` |
| `href` | `\href{url}{display}` (manual) |

### Text abbreviations

Auto-expanding abbreviations for common mathematical phrases.

> The `acronyms` set, **off by default**. It needs no preamble; it is off because it is one writer's vocabulary, and `fg` and `st` shadow real words. Turn it on with `snippets = { acronyms = true }`.

| Trigger | Expands to |
|---|---|
| `tfae` / `Tfae` / `TFAE` | (The/the) following are equivalent |
| `iff` | if and only if (or `\text{ if and only if }` in math) |
| `wrt` | with respect to |
| `wlog` / `WLOG` | (Without/without) loss of generality |
| `ftsoc` / `FTSOC` | (For/for) the sake of contradiction |
| `st ` | such that |
| `otoh` / `OTOH` | (On/on) the other hand |
| `LHS` / `RHS` | left/right hand side |
| `SES` / `LES` / `EES` | short/long/exact sequence |
| `fg` | finitely generated |
| `fdim` | finite dimensional |
| `fdvsp` | finite dimensional vector space |
| `ndvsp` | $n$ dimensional vector space |
| `VSP` / `IPSP` | vector space / inner product space |
| `awsts` | as we sought to show |
| `ctp` | completing the proof |

---

## Writing custom snippets

Create `.lua` files in `~/.config/nvim/LuaSnip/tex/` (or wherever your LuaSnip user snippets live). They are auto-loaded alongside the plugin's built-in snippets.

Access the helper API:

```lua
local helper = require("noethervim-tex").luasnip_helper
local tex_utils = helper.tex_utils
local get_visual = helper.get_visual_node
```

**Environment detection** (`tex_utils`):

| Function | Description |
|---|---|
| `in_mathzone()` | Inside a math zone |
| `in_text()` | Inside document, outside math |
| `in_document()` | Inside `\begin{document}` |
| `in_preamble()` | Outside document, at line start |
| `in_env(name)` | Inside a specific environment |
| `in_comment()` | Inside a comment |
| `in_equation()` | Inside equation environment |
| `in_align()` | Inside align or align* |
| `in_itemize()` | Inside itemize |
| `in_cases()` | Inside cases |
| `in_tikz()` | Inside tikzpicture |

**Visual selection helpers**:

| Function | Description |
|---|---|
| `get_visual_node()` | Returns visual selection as text, or empty insert node |
| `get_visual_insert_node()` | Returns insert node pre-filled with visual selection |
| `get_visual_space_insert_node()` | Same, with the first line's indentation replaced by one space |

**Other helpers**:

| Function | Description |
|---|---|
| `mat(args, snip)` | Generate M-by-N matrix nodes |
| `square_mat(args, snip)` | Generate N-by-N matrix nodes |
| `titlecase(str)` | Convert string to title case |
| `makeRefTag(str)` | Build a label from a title: `"group action"` → `"groupAction"`, plus any configured abbreviations |
| `subfigures(args, snip)` | Generate N subfigure nodes |
| `in_latex()` | Detect LaTeX math in non-LaTeX files (treesitter) |
| `at_line_start()` | Nothing but indentation before the cursor, inside the document |
| `at_line_start_tcolor()` | The same, allowing a `:` trigger |
| `line_start()` | Nothing but indentation before the cursor, any filetype |
| `figure_path()` | The figure folder for this document, relative to it |

---

## Structure

```
noethervim-tex/
├── plugin/
│   └── noethervim_tex.lua        <- auto-init: <Plug>, commands, autocmds, mkspell
├── lua/noethervim-tex/
│   ├── init.lua                  <- setup, config, public API
│   ├── health.lua                <- :checkhealth noethervim-tex
│   ├── templates.lua             <- making and editing templates
│   ├── luasnip_helper.lua        <- shared snippet utilities
│   ├── treesitter_textobjects.lua<- navigation motions
│   ├── theorem_highlight.lua     <- colours the {Name} of a two-arg theorem
│   ├── paragraph.lua             <- writing-paragraph text object (ig/ag)
│   ├── follow.lua                <- PDF-follows-cursor (:VimtexFollowToggle)
│   ├── accent_spell/
│   │   ├── init.lua              <- module entrypoint, public API
│   │   ├── decoder.lua           <- (accent, letter) -> Unicode
│   │   ├── scanner.lua           <- find accent tokens in buffers
│   │   ├── diagnostics.lua       <- emit/clear vim.diagnostic
│   │   └── commands.lua          <- :NoetherTexAccent* commands
│   └── sources/
│       ├── preambles.lua         <- blink.cmp preamble source
│       └── figures.lua           <- blink.cmp figure-name source
├── LuaSnip/tex/                  <- always on: works in any document
│   ├── math.lua                  <- math mode snippets
│   ├── environments.lua          <- environment snippets
│   ├── fonts.lua                 <- text formatting snippets
│   ├── commands.lua              <- document structure snippets
│   └── preamble.lua              <- document and preamble skeletons
├── snippets/                     <- off by default, one switch each
│   ├── conventions/tex/theorems.lua  <- two-argument theorem family
│   └── acronyms/tex/acronyms.lua     <- prose shorthand
├── templates/                    <- built-in document templates
├── queries/latex/
│   ├── textobjects.scm           <- one list-item capture, for readers who
│   │                                run nvim-treesitter-textobjects
│   └── highlights.scm            <- \frac mismatched-brace highlight
├── spell/
│   ├── en.utf-8.add              <- mathematical spell dictionary
│   └── accents.utf-8.add    <- Unicode forms of accented proper nouns
├── tests/
│   ├── decoder_spec.lua
│   ├── scanner_spec.lua
│   ├── diagnostics_spec.lua
│   ├── minimal_init.lua
│   └── run.sh                    <- bash tests/run.sh -- plenary busted
├── dev-docs/
│   └── accent-spell.md           <- design spec
└── doc/
    └── noethervim-tex.txt        <- :help noethervim-tex
```

---

## Documentation

For the full reference, run inside Neovim:

```
:help noethervim-tex
```

## Credits

The visual-selection helpers and the context conditions started from Elijan
Mastnak's [LuaSnip tutorial](https://ejmastnak.com/tutorials/vim-latex/luasnip/).
Further inspiration came from Gilles Castel's
[How I'm able to take notes in mathematics lectures using LaTeX and Vim](https://castel.dev/post/lecture-notes-1/).

## License

MIT.
