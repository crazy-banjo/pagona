# Pagona roadmap

Priority order set by Randy (2026-10-21, reordered 2026-10-23).

## Done

- The interface makes sense (Plume layout).
- Manage stored procedures and functions, as far as the login's database
  permissions allow (MySQL, PostgreSQL).
- Connects to PostgreSQL and Oracle. Oracle working at Randy's work
  (2026-10-22), side by side with PostgreSQL, through a TNS alias. TLS
  works: the office PostgreSQL server forces SSL (2026-10-23).
- The other layouts: Amphibian (2026-10-22), Seattle (2026-10-23), with
  looks per layout.

## Next, in this order (Randy, 2026-10-23)

1. The list:
   - SQL Server adapter - written 2026-10-23 (ODBC); first runs on Randy's
     SQL Server 2025 Enterprise Developer at home. Its DBA screens come with
     the DBA work.
   - Exporting and copying from the grid (with SSMS's Results to Text and
     Results to File) - built 2026-10-23.
   - Peahen logo and app icons - done 2026-10-23 (board E, icon on #1E8DBC).
   - Warning before Oracle or MySQL DDL commits pending work - built 2026-11-02.
   - Release packaging: NSIS installer and a GitHub release workflow - built 2026-11-02 (0.1.0, GPL 3 or later).
   - Table designer: a form to create and change tables, with the CREATE /
     ALTER TABLE it will run shown beside it as you edit.
   - Plume Dark: a dark theme for Plume only; environment and syntax
     colors re-tuned for contrast on dark.
2. DBA controls: the rest of the DBA menu (design.md). Built so far:
   Sessions, Locks and Blocking, DBA log, Users and Roles, Who Can Do What
   (MySQL, PostgreSQL). Oracle DBA screens (dba_* / v$) not yet tried;
   depends on one of the DBAs being willing to try them.
3. Bug hunt the Linux build (known: GTK3 file dialogs crash inside the LCL
   (CreateOpenDialogFilter), so Save, Open, Browse... and Results to File
   fail on Linux; new query tabs draw blank on GTK3;
   a second result set's grid in Plume and Amphibian may draw at its first
   size, as Seattle's did before its fix).
4. AI assistant (plan: ai-assistant-plan.md).
5. Saving passwords to the Windows credential store.

## Versions (Randy, 2026-11-30)

- 0.3.1: the first release of the current repository.
- 0.3.5: the formatter's comment fix, the fixes the tests found, the
  Compatibility window's editable Original SQL and "Connect..." in its
  drop-downs. Tried first as test builds from the private test repository
  (v0.3.5-test1, -test2, ...). When it's solid on Windows, the Linux build
  follows under the same version.

## Found by the tests

- Done 2026-11-30 (0.3.5): the formatter's comment after a comma and array
  brackets; the converter's DATE literal in a (+) filter, ROWNUM top-N over
  an ordered subquery, TRUNC in the date - date note, NVL with a number
  function, recursive WITH, functions through a quoted schema. Nothing
  open.

## Consider for the next release

- Done 2026-11-30 (0.3.5): Oracle/PostgreSQL Compatibility, the Original
  SQL can be edited in the window; the Converted SQL stays read-only, pure
  output of the converter (Randy: edits on the left, the right is managed
  by the converter).
- Done 2026-11-06: Object Browser (Amphibian; Object Explorer in Seattle,
  the Explorer in Plume): the font size couldn't be changed where it shows
  code. The Definition page and the Describe window's Script page now use
  the editor's font and size and zoom with it (Ctrl+wheel too).
- Done 2026-11-11: Oracle/PostgreSQL Compatibility, Run Both and Compare:
  a savepoint around the PostgreSQL run (auto-commit off), the whole error
  in the grid, "Not run: ..." when it doesn't run, questions over the
  window. The window opens first and converts once; column lookups are
  kept while it's open.
- Done 2026-11-30 (0.3.5): Oracle/PostgreSQL Compatibility, "Connect..."
  in the Oracle and PostgreSQL drop-downs; the session is held as an
  Explorer connection until it's disconnected or Pagona closes. Also: the
  window opens with an empty editor, and Import from File... brings a
  file's SQL into the Original SQL.

## Before release

- Done 2026-10-22: Release build mode in pagona.lpi (Default stays the debug build). Release: no debugger
  info (-g off), strip symbols (-Xs), optimization level 2 (-O2), smart
  linking (-CX, -XX). Measured 2026-10-21: 68.8 MB -> 7.9 MB.
  Build with `lazbuild --build-mode=Release pagona.lpi`.
