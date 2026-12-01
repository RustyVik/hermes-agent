# Inspecting Word Resume Layouts

## 1. Separate logical text from compatibility duplicates

Read the DOCX ZIP with `zipfile` and parse `word/document.xml` using `lxml.etree`. Inspect `w:txbxContent` as well as ordinary body paragraphs: python-docx's body paragraph list can omit text-box content.

For concise extraction, walk `w:p`, skip outer paragraphs containing descendant `w:txbxContent`, and collect descendant `w:t` text from the remaining paragraphs. DrawingML and VML compatibility representations may repeat visible content. Deduplicate identical paragraphs only in the review extraction; never delete document content merely because extracted text repeats.

Inspect each text box using a bounded summary:
- A short text prefix and paragraph count.
- Nearest `wp:anchor` position and extent.
- Shape `a:xfrm` offset and extent; inspect group transforms separately for grouped shapes.
- Referenced paragraph styles and relevant run properties.

Print selected attributes rather than serializing entire ancestors, because namespace declarations and nested content overwhelm inspection output. XML order is not necessarily visual reading order for floating shapes.

## 2. Render a baseline

Use a real Word-compatible renderer. A working headless LibreOffice pattern is:

```bash
soffice -env:UserInstallation=file:///tmp/resume-lo --headless \
  --convert-to pdf --outdir /path/to/baseline /path/to/source.docx
```

Render the edited file to a separate output directory for comparison. Check fonts before attributing wrapping differences solely to document edits: substitutions can change line lengths, clipping, and page count.

## 3. Verify the rendered revision

Extract PDF text per page to confirm expected experience and credential text survived rendering. Inspect rendered pages for whitespace, section spacing, clipping, and reading order. Text bounding boxes can supplement review by locating content boundaries, but do not replace appearance checks.

## 4. Apply bounded text-box edits

1. Match the target role by its heading text rather than a numeric text-box index; Word saves can add compatibility copies and shift indices.
2. Use `lxml.etree.XPath(expression, namespaces=ns)(element)` across python-docx and generic XML nodes, because their `.xpath()` namespace signatures differ.
3. Clone an existing bullet paragraph in the target role to preserve styling and numbering. Replace its textual runs without retaining stale text, and append the new bullet in each matching DrawingML/VML representation. Keep ownership scope unchanged when simplifying prose.
4. Reclaim unnecessary vertical gaps before reducing font size or deleting experience. For an ungrouped DrawingML box, update `wp:positionV/@relativeFrom`, `wp:positionV/wp:posOffset`, `wp:extent/@cy`, and `wps:spPr/a:xfrm/a:ext/@cy` consistently. Convert points to EMUs with `round(points * 12700)`.
5. Update the equivalent VML shape's parsed style properties—`margin-top`, `height`, and `mso-position-vertical-relative`—rather than assuming every text box has a `wp:anchor`. Word can regenerate fallback shapes between edits, so update both representations on every revision.
6. Preserve grouped headers unless they need editing; child offsets use group coordinates, so do not apply an ungrouped page-position recipe to them.
7. Set `w:contextualSpacing` explicitly when changing bullet gaps; inherited contextual spacing can suppress intended paragraph spacing. For non-list text cloned from a numbered style, explicitly set `w:numId=0` to disable inherited bullets.
8. Save to a new file and render again. Check every expected paragraph against PDF text after whitespace and common ligature normalization; a successful conversion can silently clip text inside a fixed-height box.
9. Check PDF span rectangles with `pymupdf`: confirm text remains within page bounds and investigate positive-area intersections between distinct spans. Also compare each block's rendered text with its intended rectangle and measure bottom whitespace. These checks support, but do not replace, visual review; report the verification method accurately.

Require a rendered round-trip before treating an edited template as reliable. Preserve the source file and verify that unrelated roles and certifications survive the update.
