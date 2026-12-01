---
name: resume-tailoring
description: "Use when tailoring resumes. Preserve design and facts."
metadata:
  hermes:
    tags: [resume, career, document-editing, layout]
    related_skills: [docx, pdf]
---

# Resume Tailoring

## Standing user preferences

- Preserve the supplied resume's original design, typography, columns, and section styling unless the user explicitly requests a redesign. Do not substitute a single-column ATS template merely because the content is being tailored.
- Balance content across pages: avoid a large blank bottom area on the first page, and retain substantive detail for each earlier role on the second page rather than reducing older positions to token summaries.
- Save revisions as separate files unless replacement is explicitly requested.
- Write accomplishment bullets in natural, direct language: state what was built, how it worked, and who benefited. Keep useful technical terms, but remove inflated phrasing and preserve the exact scope of ownership; building a supporting data layer is not the same as building the entire application.

## Procedure

1. **Inspect the source before rewriting.** Rediscover candidate files and inspect the current user-edited version before applying follow-up changes; regenerating from an earlier script can discard intervening edits. Load `docx` for Word files and `pdf` for PDF inspection. Extract source text, inspect paragraph/table/text-box structure, and render the original to establish a layout baseline. Text extraction is not layout inspection.
2. **Confirm only missing facts.** Obtain the target role or job description, employment start/end dates, actual job titles, and confirmed contributions. Without a job description, tailor to the stated role without inventing employer-specific requirements.
3. **Map evidence to the target role.** Emphasize relevant architecture decisions, business collaboration, delivery ownership, governance, and outcomes supported by the source or user. Preserve employment titles even when the target-role headline differs. Do not convert open assignments into achievements or infer completion from leadership of an ongoing migration.
4. **Plan page allocation in the original template.** Keep reverse-chronological experience order. Move whole roles or clearly labeled continuations between pages as needed; inspect manual breaks, paragraph keep settings, and fixed text-box sizes before shortening content. Avoid an early hard page break that leaves unused space while compressing the remaining roles.
5. **Edit without redesigning.** Use the source as the template and preserve styling. Expand earlier roles with distinct, source-supported responsibilities, methods, and outcomes—not repetition, invented scope, or new metrics. Preserve certification names exactly as provided; omit an unknown completion date or credential ID rather than guessing or substituting a familiar credential.
6. **Verify content and layout separately.** Re-extract the completed document and check chronology, all employers, contact details, certification wording, and new achievements. Run the DOCX package validator. Render the revision and inspect every page for clipping, overlaps, missing text, excessive whitespace, and balanced experience detail. Package validation alone does not verify appearance; do not claim a page count or whitespace fix without checking the rendered result.
7. **Deliver the file with a short change report.** State remaining layout uncertainty explicitly. Do not claim an interrupted revision is finished.

## Text-box source inspection

See [references/word-layout-inspection.md](references/word-layout-inspection.md) for source inspection, compatibility-safe text-box edits, and rendered verification.
