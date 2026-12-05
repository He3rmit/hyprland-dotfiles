# Skill: Grounded Bug Fix

## Procedure
1. **Anchor:** Read `.ai/context.md`. Identify if the bug is in the `core/` engine or a specific `host/` profile.
2. **Scan:** Use the workspace index to locate the relevant files.
3. **Diagnose:** State the root cause clearly. Do not guess.
4. **Patch:** Provide the smallest possible `git diff`.
5. **Verify:** Provide the exact terminal command to test the fix.

## Output Contract
- **Root Cause:** (1-3 sentences)
- **Patch:** (diff only)
- **Regression Test:** (if applicable)
- **Verification:** (command to run)
- **Confidence:** (High/Medium/Low)

## Guardrails
- No architecture rewrites.
- No unrelated refactors.
- If not reproducible, stop and state what is missing.


- Rely strictly on the files provided in the workspace. Do not hallucinate file contents.