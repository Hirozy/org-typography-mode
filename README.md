# org-typography-mode

A buffer-local reading and writing mode for Org. It centers prose in wide windows, gives headings and paragraphs different amounts of space, and keeps code and tables in a fixed-pitch font. It keeps measurements like `128 GB` together. Optional spacing separates Han characters from Latin text and numbers on screen.

The package uses Emacs and bundled Org. It requires no particular font or font package. It does not change your files, key bindings, theme, fill column or export settings. See the [Chinese design notes](docs/design.zh-CN.md) for the layout decisions and the division of work with org-modern.

![Stock Org at left, Writing at right. Both windows show the same section of example.org.](docs/images/writing-light.png)

[Dark theme](docs/images/writing-dark.png) · [Writing 0.1 and 0.2](docs/images/writing-update.png) · [Lists and quotations in a narrow window](docs/images/details-light.png) · [Optional Han spacing](docs/images/han-spacing.png) · [Reading and line breaks](docs/images/reading-breaks.png)

## Try it

From the project directory, run `make demo`. It opens [example.org](example.org) with a clean Emacs configuration and enables the optional Han spacing for that buffer. Try these commands with the same paragraph on screen.

| Command | Effect |
| --- | --- |
| `M-x org-typography-set-preset` | Pick a layout and turn it on in this buffer |
| `M-x org-typography-mode` | Toggle the layout, keeping your preset selection |
| `M-x org-typography-refresh` | Reapply changed options in an active buffer |
| `M-x customize-group RET org-typography RET` | Edit presets, managed features and fonts |

Split the window, increase the text size, then toggle the mode off. Each window has its own margins. A narrow window uses all available space.

## Layouts

| Preset | Target width | Extra leading | Prose | Use |
| --- | ---: | ---: | --- | --- |
| `compact` | Existing | Existing | Existing | Scan a task list or outline |
| `writing` (default) | 42 Han characters | 30% | Variable pitch | Edit a technical note |
| `reading` | 39 Han characters | 42% | Variable pitch | Read longer paragraphs |

Graphical Emacs measures the width of `水` in the current prose font. Margins follow the text scale and round to whole columns, so the number of glyphs on a line can vary. Without font metrics, Writing and Reading fall back to 80 and 72 fixed-pitch columns. A custom preset with only `:width` still uses columns.

Leading is added to the normal line height. Emacs 31 splits it above and below each line. Earlier versions apply it below. Text terminals can display wrapping and margins but have limited font and spacing support.

Heading sizes account for relative enlargement in the theme. A single empty line above a heading provides the space for that level. If there is no empty line, the preceding newline supplies the extra space, including before a wrapped heading. Consecutive headings sit closer together. Repeated blank lines are preserved.

On graphical displays, Writing and Reading set smaller tags near the right margin, indent quotations, and align wrapped list text past the bullet and checkbox. They also reduce metadata and block markers while keeping code at its usual size. Font Lock updates these decorations in the regions it visits.

## Load a local checkout

The package targets Emacs 29.1 or newer. The current test environment uses Emacs 31.1 and Org 9.8.7. Adjust the checkout path if needed.

```emacs-lisp
(add-to-list 'load-path (expand-file-name "~/Projects/org-typography-mode"))
(require 'org-typography-mode)

;; Optional. Enable automatically in new Org buffers.
(add-hook 'org-mode-hook #'org-typography-mode)
```

For a manual trial, omit the hook and use the toggle in an Org buffer. To load the package from a running checkout without any persistent changes, use `M-x load-file` on `org-typography-mode.el`.

## Customize

### Fonts

As of 0.3, both font lists default to `nil`. Writing and Reading use the Emacs `variable-pitch` and `fixed-pitch` faces without selecting font families or changing frame fontsets. The mode respects an existing buffer face and lets mixed-pitch handle fonts when active. Remove `variable-pitch` from `org-typography-features` to manage both faces yourself.

If you want specific prose fonts, supply your own lists. Each list uses its first installed family. The Latin fallback applies only when `variable-pitch` is a generic sans family. The Han choice covers prose and headings, including text after curly quotes and dashes. Code and tables keep their fixed-pitch settings.

```emacs-lisp
;; Optional examples. Omit both lines to use your Emacs font choices.
(setq org-typography-prose-fonts '("Helvetica Neue" "Noto Sans"))
(setq org-typography-han-fonts '("PingFang SC" "Noto Sans CJK SC"))
```

Run `M-x org-typography-refresh` in an active buffer after changing themes or options.

### Presets

```emacs-lisp
;; Run after loading the package.
(setq org-typography-preset 'reading)
(setq org-typography-cjk-spacing 0.35)  ; nil by default

;; Measure English prose in multiples of the width of a–z.
(let ((layout (copy-sequence (alist-get 'reading org-typography-presets))))
  (setq layout (plist-put layout :measure '(alphabet . 2.8)))
  (setq layout (plist-put layout :inline-code-height 0.96))
  (setf (alist-get 'english-reading org-typography-presets) layout))
```

Select the new layout with `M-x org-typography-set-preset RET english-reading RET`. Set `:measure` to `(han . 40)` for a target of 40 Han characters, or to `nil` to use `:width`.

- `:heights` starts at the document title. `:above` starts at the first outline level. The last number repeats for deeper levels. `:paragraph` scales a single empty separator line.
- `:metadata-height` scales metadata, block markers and footnote labels. `:quote-indent` sets an inset in character widths. `:list-indent` and `:tags` are switches.
- `detail-sizes` lets you scale quotations (`:quote-height`, 0.96), caption text (`:caption-height`, 0.90) and footnote bodies (`:footnote-height`, 0.90) in Writing and Reading. Inline code keeps its original size unless you set `:inline-code-height`. This option leaves source blocks alone.

### Line breaks and mixed text

![Reading at the same width with natural breaks on the left and adjusted breaks and Han spacing on the right.](docs/images/reading-breaks.png)

- `keep-units` keeps a number and its unit together across a single ordinary space in prose. All presets use it. Customize the case-sensitive list `org-typography-units` or set it to `nil`. You can still search for `12.8 ms` and move the cursor across the space.
- Reading enables experimental `:avoid-runts`. It keeps a short final English word with its neighbor. On graphical displays, it checks visible Chinese paragraphs when idle. If the last row has only one or two characters including punctuation, it tries to move a short closing clause or a few more characters onto that row. Each window gets its own breaks. Remove `avoid-runts` from `org-typography-features` to keep natural paragraph endings.
- `cjk-wrap` enables category-based wrapping and loads Emacs's kinsoku rules for punctuation. The independent option `org-typography-cjk-spacing` adds space around Latin text, numbers and terms such as `C++`, `C#` and `10%`. A value of `0.35` gives a gap of about 17.5% of the current width of `水`, or 0.35 character cells without font metrics.

Spacing and break adjustments affect plain prose. They skip Org code, links and tables. They never insert spaces or newlines into the text you copy or export.

### Mixed-script tables

![Identical table fonts and text, with character columns at left and on-screen compensation at right.](docs/images/table-alignment.png)

On graphical displays, `table-align` adjusts the display width of the final space before a cell separator in cells containing Chinese text. It uses the first horizontal rule as the reference, falling back to the source column when there is no rule. The alignment follows text scaling. Org still owns table editing and source alignment.

Start with an aligned Org table. If a cell has no trailing space or its text already extends past the target column, this method cannot fit it. Rows with hidden text or other display substitutions are skipped. A font with two Latin cells per Han character remains useful on text terminals. Remove `table-align` from `org-typography-features` to disable compensation.

### Sharing the buffer with other modes

- [org-modern](https://github.com/minad/org-modern) can provide stars, tags, checkboxes, timestamps and block decorations. Its controls remain independent.
- If visual-fill-column is already active, it keeps control of margins. To delegate margins permanently, remove `margins` from `org-typography-features`.
- For org-padding, remove `heading-spacing`. For pangu-spacing, keep `org-typography-cjk-spacing` at nil.
- Table compensation yields to [valign](https://github.com/casouri/valign) and org-modern's table styling. Wide tables and source lines can still wrap. Switch to `compact` for more room.
- Existing line and wrap prefixes take precedence. Disable `list-indent`, `quote-indent`, `tags` or `metadata` individually to keep the corresponding formatting.

To delegate selected features in just one buffer, evaluate this in the active Org buffer.

```emacs-lisp
(setq-local org-typography-features
            (remq 'margins (remq 'heading-spacing org-typography-features)))
(org-typography-refresh)
```

## Development

- `make check` byte-compiles the package with warnings treated as errors and runs the ERT suite.
- `make test-gui` opens a disposable graphical Emacs and checks fonts, wrapping, split windows and table separator positions after zooming, editing, indenting and disabling the mode.
- `make bench` compares full and incremental fontification on a generated 1,000-section document. Timings are local measurements, not performance thresholds.
- `make test-modern EXTRA_LOAD_PATH="-L /path/to/compat -L /path/to/org-modern"` runs the optional integration test with both activation orders. It requires a separate checkout of org-modern and its dependencies.
