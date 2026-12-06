# code-alignment — pm4exunit v26.11.17

Standing: PASS

## Identity
- Path: `/Users/sac/pm4exunit`
- Branch at generation: main
- HEAD: 71c4ed8bf799832876113c30de7e0ebc6f663e5f
- Tracked files: 34
- Tracked docs markdown: 12

## Build manifests (tracked at the commit above)
- `mix.exs`
- `CLAUDE.md`
- `AGENTS.md`
- `README.md`

## Top-level layout (tracked file counts)
- `.`: 11
- `docs`: 12
- `lib`: 7
- `test`: 4

## Prior doc waves
- `docs/jira/v26.11.12`
- `docs/jira/v26.11.16`

## Falsifiers
- Any tracked path above absent at HEAD, or a count differing from `git ls-files`.
- HEAD sha not equal to or an ancestor of the live HEAD.

## Acceptance
```bash
python3 ~/zcode-cli/scripts/docs_v261117.py validate /Users/sac/pm4exunit
```
Expected: exit 0 and `PASS`.

## See Also
- `~/zcode-cli/scripts/docs_v261117.py`
