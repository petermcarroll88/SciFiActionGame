cat > codex/templates/refactor.txt << 'EOF'
You are working in a Godot 4.4.1 project.

Refactor target:
<TARGET_FILES_OR_SYSTEM>

Goal:
- Improve readability/structure without changing behavior.

Constraints:
- Single-space indentation only.
- No ternary operators.
- Prefer explicit types.
- Keep diff small and reviewable.

Deliverables:
- What changed and why.
- Confirmation of behavior preserved.
- How to sanity test.
EOF