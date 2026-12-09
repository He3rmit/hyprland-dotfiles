# Skill: Deep Research (Optimized for Gemini Plus)

## Procedure
1. Define the decision question and scope.
2. Prefer primary/current sources. Note dates.
3. Summarize sources before synthesizing.
4. Separate fact vs inference vs recommendation.
5. If input >80k tokens (Gemini Plus limit): split into sections, summarize each, then synthesize.

## Output Contract
- **Question:**
- **Short Answer:**
- **Evidence Table:** (Claim | Source | Confidence)
- **Recommendation:**
- **Uncertainties / What would change the answer:**

## Guardrails
- No source, no factual claim.
- Max 5 sources unless asked.
- Do not paste long quotes; paraphrase.
- If context exceeds 80k tokens: STOP and ask to chunk the input.