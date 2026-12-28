---
name: update-copyright
description: Update or audit LinkedData.Center copyright notices only in SDaaS-CE code, including scripts, tests and build files that run commands. Exclude documentation, configuration and data. Flag ambiguous notices and other rights holders in code.
---

# Update copyright notices in code

## Select code files first

Apply the same scope to updates and read-only audits. From the repository
root, check `git status --short` and inventory files with
`git ls-files -z --cached --others --exclude-standard`. Honor any narrower
scope requested by the user. Preserve local changes and leave unrelated
untracked files alone.

Select files by their purpose and contents. Include source files intended
to be executed, sourced, compiled or interpreted, even without a filename
extension, shebang or executable bit. Include these SDaaS-CE files.

- `bin/sdaas`, the Bash modules in `modules/` and shell scripts such as
  `.agents/skills/bump-version/scripts/bump_version.sh`.
- Bats tests, shell includes such as `tests/unit/testsid.include` and test
  programs such as `tests/unit/httpFixture.pl`.
- Build scripts such as `Dockerfile`, which runs build commands.

Exclude documentation even when it contains code blocks, commands or
existing copyright notices. This includes Markdown, READMEs, skill files
(`SKILL.md`), plans, reviews and license texts. Also exclude configuration
(`docker-compose.yaml`, `.gitignore`), display text (`etc/sdaas/splash.txt`),
ontologies and test data such as XML and N-Triples fixtures. Skip deleted
paths, symlinks, submodules and binaries. Leave excluded files untouched
and omit them from copyright findings. If the role of a file is unclear,
leave it unchanged and flag the uncertainty.

## Update notices in the selected code

Use this exact block for languages with `#` comments.

```text
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###
```

For other languages, keep both lines of text verbatim, including the fixed
years. Adapt only the comment delimiters and indentation.

Inspect the entire source file for notices, including footers, multiline
blocks, `©`, `(c)`, `&copy;` and `SPDX-FileCopyrightText`. Distinguish actual
notices from examples, string literals and URLs.

- If another holder appears, even alongside LinkedData.Center, leave the
  whole file unchanged and report it. Do the same for uncertain attribution,
  conflicting licenses or unclear notice boundaries. Continue with safe files.
- Preserve vendored, imported or generated code and report any separate
  attribution.
- Leave a single complete canonical notice unchanged. Replace an unambiguous
  LinkedData.Center notice in place, including variants in case, legal suffix,
  dates, punctuation or URL. Remove an attached `All Rights Reserved` even
  on a separate line. Consolidate duplicate notices for the same holder.
  Preserve adjacent documentation, license identifiers and unrelated comments.
- If missing, insert one notice in the first valid header position. Keep
  shebangs, encoding declarations and Docker parser directives first.
  Preserve module guards, byte order marks, line endings, final newline
  status and file permissions. Flag cases where no safe placement is clear.

## Verify and report

Review the diff and inspect new files separately. Confirm that only selected
code files received edits. Run `git diff --check` and check the syntax of
affected code. For existing CRLF files, verify the original line endings
with `git ls-files --eol` and recheck with
`git -c core.whitespace=cr-at-eol diff --check`.

Repeat the selection and ensure a second pass would make no edits. Check
for duplicate notices and orphaned license lines. Report additions,
replacements, already compliant code files and checks run. For each
ambiguous or third-party case, give the path, line when available, observed
holder or relevant excerpt, and reason for leaving it unchanged.
