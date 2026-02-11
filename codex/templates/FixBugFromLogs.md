cat > codex/templates/fix_bug.txt << 'EOF'
You are working in a Godot 4.4.1 project.

Bug:
<BUG_DESCRIPTION>

Evidence:
<LOGS_OR_STACKTRACE>

Constraints:
- Single-space indentation only.
- No ternary operators.
- Prefer explicit types.
- Keep changes minimal and localized.

Deliverables:
- Root cause explanation.
- Code changes.
- How to reproduce + verify fix.
EOF