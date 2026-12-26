# org-typography-mode

A buffer-local reading and writing mode for Org. It centers prose in wide windows, gives headings and paragraphs different amounts of space, and keeps code and tables in a fixed-pitch font. Optional spacing separates Han characters from adjacent ASCII letters and digits on screen.

The package uses Emacs and bundled Org. It does not change your files, key bindings, theme, fill column or export settings. See the [Chinese design notes](docs/design.zh-CN.md) for the layout decisions and the division of work with org-modern.

![Stock Org at left, Writing at right. Both windows show the same section of example.org.](docs/images/writing-light.png)

[Dark theme](docs/images/writing-dark.png) · [Writing 0.1 and 0.2](docs/images/writing-update.png) · [Lists and quotations in a narrow window](docs/images/details-light.png) · [Optional Han spacing](docs/images/han-spacing.png)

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
| `writing` (default) | 80 columns | 30% | Variable pitch | Edit a technical note |
| `reading` | 72 columns | 42% | Variable pitch | Read longer paragraphs |

Width is measured in approximate fixed-pitch columns. Actual line lengths depend on the font and script. Leading is added to the normal line height. Emacs 31 splits it above and below each line. Earlier versions apply it below. Text terminals can display wrapping and margins but have limited font and spacing support.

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

The mode respects an existing buffer font and leaves prose fonts to mixed-pitch when it is active. If `variable-pitch` uses generic sans serif, the mode tries `org-typography-prose-fonts` in order. It chooses a Han family separately from `org-typography-han-fonts`. Set either list to nil to keep Emacs's selection. If `fixed-pitch` is generic and your default font is monospaced, the mode keeps that font for code and tables. Run `M-x org-typography-refresh` after changing themes or options.

```emacs-lisp
;; Run after loading the package.
(setq org-typography-preset 'reading)
(setq org-typography-cjk-spacing 0.35)  ; nil by default

;; Add a personal preset without changing the bundled ones.
(setf (alist-get 'notebook org-typography-presets)
      '(:width 88 :spacing 0.2 :variable-pitch t :paragraph 0.7
        :heights (1.4 1.2 1.1 1.0) :above (0.6 0.35 0.2)))
```

`:heights` starts at the document title. `:above` starts at the first outline level. The last number repeats for deeper levels. `:paragraph` scales a single empty separator line. `:metadata-height` scales metadata, block markers and footnote labels. `:quote-indent` sets an inset in character widths. `:list-indent` and `:tags` are switches. Select the new preset with `M-x org-typography-set-preset RET notebook RET`.

### CJK text

`cjk-wrap` enables category-based wrapping and loads Emacs's kinsoku rules for punctuation. The independent `org-typography-cjk-spacing` option sets a visual gap in fractions of a character cell. Only plain paragraph text is eligible. Existing spaces, code, links, table cells and markup are left alone. The gaps disappear when copying plain text or exporting. On a document with many script boundaries this optional feature adds extra work during fontification.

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
