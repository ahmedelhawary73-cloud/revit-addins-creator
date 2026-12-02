@AGENTS.md

# Claude Code specifics

The instructions above (imported from `AGENTS.md`) are the single source of truth for every AI agent. Claude Code adds:

- **Skills:** the folders in `.claude\skills\` are discovered automatically - invoke `create-revit-addin`, `add-revit-feature`, `build-revit-installer` or `test-revit-addin` with the Skill tool instead of opening their `SKILL.md` by hand.
- **Questions:** ask the intake *choices* (UI, theme, Revit years, installers) with `AskUserQuestion` (max 4 questions per call); ask the free-text items in one chat message.
- **UI preview:** build the mock-up with the `visualize` tools (`read_me` first, then `show_widget`) - interactive, light and dark. For rejected previews show several clickable alternatives (`sendPrompt`). `New-UiPreview.ps1` is only the fallback for tools without inline widgets.
- **Images and files:** send the rendered window PNGs and any file the user needs with `SendUserFile`.
- **Task list:** keep the app's task list (`update_plan`) for multi-step work.
- **Edit this file only for Claude-specific notes.** Change the rules in `AGENTS.md`.
