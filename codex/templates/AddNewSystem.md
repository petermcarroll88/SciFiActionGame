cat > codex/templates/new_system.txt << 'EOF'
You are working in a Godot 4.4.1 project.

Task:
- Implement: <SYSTEM_NAME>
- Constraints:
  - Single-space indentation only.
  - No ternary operators.
  - Prefer explicit types.
  - Keep changes minimal and localized.

Deliverables:
- Add any new scripts/scenes needed.
- Integrate them in the safest minimal place.
- Provide exact steps to test in the editor.

Context:
<SYSTEM_CONTEXT>
EOF