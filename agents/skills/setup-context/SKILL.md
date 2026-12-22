---
name: setup-context
description: Layout and rules for a project's CLAUDE.md, product.md, open-points.md and design.md. Use when the user asks to set up, generate or restructure a project's agent context, or before creating, restructuring or reviewing one of these files.
---

# Set up project context

A project's agent context is its `CLAUDE.md` and the documents it points at. `CLAUDE.md` loads in every session, so it carries the glossary and the rules for each document. The documents load only when an agent needs them.

Put `product.md`, `open-points.md` and `design.md` in the root of a repository whose name ends in `-spec`. In any other repository, put them in `spec/`. This skill writes their paths with `spec/`, so drop that prefix in a `-spec` repository, including in the standard paragraphs.

## Procedure

1. Read the project's `CLAUDE.md`, `README.md`, every Markdown file in `docs/` and `spec/`, any TODO or progress file, and the skills in `.claude/skills/`.
2. Sort every fact into the file that owns it, using the table below. Mark for deletion each fact that an agent can recover cheaply from the code, config, directory structure or `--help` output.
3. Present the plan to the user: each file to create, each fact to move and each fact to delete. Wait for approval.
4. Write the approved files in the layouts below.
5. Check that no fact appears in two files, and that every file `CLAUDE.md` points at exists, except `spec/open-points.md` and `spec/design.md`.

| File | Holds |
| --- | --- |
| `README.md` | What the project is, what a visitor gets from it, and how to build, install and run it. |
| `CLAUDE.md` | How agents work in the repository: the glossary, code rules, commands, and pointers to the documents below. |
| `spec/product.md` | What the product is and does, as its user experiences it. |
| `spec/open-points.md` | Decisions and work that the code does not reflect yet. |
| `spec/design.md` | Shortcuts to relationships across distant code, in a large project only. |
| A skill in `.claude/skills/` | A procedure needed only sometimes, such as releasing. |

No other file holds TODO items or progress.

## `CLAUDE.md` layout

Use these sections in this order, and no others. `###` subsections are allowed under Code and Commands. Leave out Code or Commands when it would be empty. Documents and Glossary are always present, and the glossary table may be empty.

```markdown
# <Project name>

<One sentence saying what the project is.>

## Documents

<The standard paragraph of each document, from the next section.>

## Glossary

Use these terms in code, comments, docs and the interface. Never use a term from the Avoid column for the same thing. When a word is ambiguous between the user and an agent, propose a term. Add or change a term only when the user asks or approves.

| Term | Meaning | Avoid |
| --- | --- | --- |

## Code

<Where code lives, and code rules specific to this project.>

## Commands

<How to build, test and run the project, and any command an agent must not run.>
```

## Standard document paragraphs

Copy each paragraph into Documents word for word, one bullet per document.

Always include these three:

- `README.md` introduces the project to visitors and says how to build, install and run it.
- `spec/product.md` is the product spec. The user owns it. Edit it only when the user asks for that edit, and never to match the code. Build exactly what it lists and nothing more. The spec leads the code. When they disagree, tell the user what the code is missing or does differently, and ask before changing the code. When a change would make the spec wrong, quote the lines and propose the edit.
- `spec/open-points.md`, when it exists, lists decisions and work that the code does not reflect yet. Every entry comes from the user. Before choosing anything under To decide, ask the user. Once the code or a design file records an entry, delete it. Delete the file once it is empty.

Include this one only when the working code exceeds about 150k tokens, using `tokens = bytes / 4` over the source files an agent works on, such as `git ls-files -z -- '*.go' | xargs -0 cat | wc -c`. Leave out vendored and generated code.

- `spec/design.md`, when it exists, maps relationships across distant code that the code cannot show beside itself. Read it before searching the codebase. Create it, or add a line, only after finding something took a long search or had to be worked out. Write each line as `- created YYYY-MM-DD, used YYYY-MM-DD: <shortcut>`, naming the files and symbols involved. Update a line's used date when it saves a search. Fix or delete a line once it is wrong. Each time you edit the file, delete every line unused for 30 worked days, where a worked day is a day with a commit, counted by `git log --since=<used date> --format=%cs | sort -u | wc -l`. Keep the file under 8,000 bytes. When a new line would exceed that, first delete the lines with the oldest used dates.

An example `design.md` line:

```markdown
- created 2026-12-04, used 2026-12-04: `maxBody` in `server/limits.go` must equal `bodyCap` in `client/api.go`, because the client rejects any larger reply.
```

Never create `design.md` during setup. It holds no description of how the system works, no progress and no pending decision.

## `spec/product.md` layout

```markdown
# <Product name>

<What the product is, who it is for, and the problem it solves, in a short paragraph.>

## Principles

<Bullets: what must always be true of the product.>

## Features

<Bullets grouped under `###` headings by area: everything the user can see, touch and sense.>

## Behaviour

<Bullets grouped under `###` headings by area: what keeps the product working in the background, such as sync, connectivity or power saving.>
```

- Leave out Principles when the user states none.
- Each bullet states an intention, not how it works. Write "Pairs with more than one host and switches between them", not "Stores three bonds in flash slots 0 to 2".
- State each fact once.
- Anything the spec does not list is out of scope, so it has no "not included" section.
- Write it from what the user describes. Once the user approves it, only the user's requests change it.

## `spec/open-points.md` layout

```markdown
# Open points

## To build

<Bullets grouped under `###` headings by area: decisions the user made and work the user asked for, each with its reason when an agent could not work it out.>

## To decide

<Bullets: questions the user has not answered yet.>
```

- Leave out a section that would be empty.
- It is not a progress report, a running commentary or research.
