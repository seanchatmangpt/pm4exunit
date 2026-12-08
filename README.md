# pm4exunit

`pm4exunit` is an Elixir library, described in `mix.exs` as "Process Intelligence and Conformance
Checking for ExUnit (pm4pytest for Elixir)". Its entry module `Pm4ExUnit` (`lib/pm4exunit.ex`)
calls it "the Elixir native counterpart to `pm4pytest`": you record the events your code emits
during a test, then assert that the trace follows an allowed process model and meets its time
limits. The only dependency is `ex_doc` (`only: :dev`), so the library itself has no runtime
dependencies. The version in `mix.exs` is CalVer `26.11.12` and the license is MIT (`LICENSE`).

```elixir
defmodule OrderSagaTest do
  use ExUnit.Case
  use Pm4ExUnit

  test "order saga follows the model", %{pm4_session: session} do
    emit_event(session, "e1", :order_created)
    emit_event(session, "e2", :payment_processed)
    emit_event(session, "e3", :order_fulfilled)

    assert_conformance(session, [[:order_created, :payment_processed, :order_fulfilled]])
  end
end
```

## Install

Add the package as a test-only dependency (dependency line kept from the previous README):

```elixir
def deps do
  [{:pm4exunit, "~> 26.11", only: :test}]
end
```

Or point Mix at the repository URL that `mix.exs` lists as the package's GitHub link:

```elixir
def deps do
  [{:pm4exunit, git: "https://github.com/seanchatmangpt/pm4exunit.git", only: :test}]
end
```

Requires Elixir `~> 1.15` (`mix.exs` `:elixir`).

## Working on the library

`CONTRIBUTING.md` ("Setup") and `AGENTS.md` ("Commands") give the exact Mix shell commands for
fetching dependencies, compiling, and running the suite; `AGENTS.md` records them as verified in
this checkout. Generated `doc/` and `_build/` output is git-ignored (`.gitignore`).

Tests live in `test/` (`test/test_helper.exs` only calls `ExUnit.start()`). They use real
collaborators (a real `Pm4ExUnit.Session`, real conformance engine), assert on final state, and
do not use mocks (CONTRIBUTING.md, "Testing style").

## What it does

- **Conformance:** `assert_conformance/3` and `refute_conformance/3` (`lib/pm4exunit/assertions.ex`)
  replay a trace against one or more valid paths with token-based replay
  (`Pm4ExUnit.Conformance`, `lib/pm4exunit/conformance.ex`) and report a fitness score in
  `0.0..1.0`. The assertion passes only when fitness is at least `min_fitness` (default `1.0`)
  and no tokens are missing.
- **Latency:** `assert_sla/4` bounds the time between two activities via `Pm4ExUnit.Temporal`
  (`lib/pm4exunit/temporal.ex`). Pass `max_seconds:` (or `max_duration:`).
- **Recording:** `use Pm4ExUnit` starts a session process per test (`%{pm4_session: pid}`,
  `Pm4ExUnit.Session`, `lib/pm4exunit/session.ex`) that stores events and OCEL-style objects
  (`Pm4ExUnit.TraceCollector`, `lib/pm4exunit/trace_collector.ex`). Assertions also accept a
  `%Pm4ExUnit.TraceCollector{}` or a plain list of events.
- **Reporting:** `Pm4ExUnit.Reporter` (`lib/pm4exunit/reporter.ex`) formats a result as TAP v13
  or JUnit XML.
- **Explicit-net replay:** `Pm4ExUnit.Replay` (`lib/pm4exunit/replay.ex`) is a pure
  token-replay fitness kernel over an explicit net map (`:places`, `:transitions`, `:initial`,
  `:final`), returning `{:ok, fitness}` or a typed refusal such as `:malformed_net`.
- **Wafer invariants:** `Pm4ExUnit.WaferPi` (`lib/pm4exunit/wafer_pi.ex`) checks
  process-intelligence invariants on a wafer-run map (cursor advanced, fitness `1.0`, opcode
  ordering) and raises `ExUnit.AssertionError` with prefix `WAFER_PI_REFUSED:` on violation.

Replay semantics in `Pm4ExUnit.Conformance` port the pm4vitest TBR engine, so the same model and
trace score identically in both. This is checked by `test/pm4exunit_cross_engine_vector_test.exs`.
`test/pm4exunit_compat_verification_test.exs` checks alignment with the wasm4pm-compat
structural and refusal semantics.

## Documentation

The docs follow [Diátaxis](https://diataxis.fr). Start at [`docs/README.md`](docs/README.md).
Those files, plus `README.md`, make up the `extras` list in `mix.exs`, and `package.files` ships
`docs/` with the hex package. `main: "readme"` selects `README.md` as the ExDoc entry page.

| You want to | Read |
|---|---|
| Learn by doing | [Tutorials](docs/tutorials/first-conformance-test.md) |
| Solve a specific problem | [How-to guides](docs/how-to/) |
| Look up an API | [Reference](docs/reference/api.md) |
| Understand the model | [Explanation](docs/explanation/token-based-replay.md) |

`docs/jira/` holds per-version working notes (`v26.11.12`, `v26.11.16`, `v26.11.17`); it is not
part of the ExDoc extras.

## Known limitations

- `assert_sla/4` uses the first occurrence of each activity. Repeated activities are not paired.
- An event with a missing timestamp gets `DateTime.utc_now()` when recorded
  (`Pm4ExUnit.TraceCollector`). `Pm4ExUnit.Temporal` also falls back to `utc_now()` for any
  timestamp that is not a `%DateTime{}` (or an ISO8601 `"time:timestamp"` string). Always pass
  explicit `DateTime` timestamps when asserting SLAs.
- Object-centric querying (OCPQ) is not implemented. Objects are recorded but not queryable
  (CHANGELOG.md, 26.11.12).

## License

MIT. See [LICENSE](LICENSE).

## Repository status

| Item | Value | How it was derived |
|---|---|---|
| As-of commit | `45497d2a` | `git rev-parse HEAD` |
| Branch | `main` | `git rev-parse --abbrev-ref HEAD` |
| Primary language | Elixir (`.ex` / `.exs`) | `git ls-files '*.ex' '*.exs' \| xargs wc -l` (2092 lines, all Elixir) |
| Library source lines | 1248 | `git ls-files 'lib/*.ex' \| xargs wc -l` |
| Test source lines | 788 | `git ls-files 'test/*.exs' \| xargs wc -l` |
| Tracked files | 41 | `git ls-files \| wc -l` |
| Test cases | 56 | `git ls-files 'test/*.exs' \| xargs grep -h '^\s*test "' \| wc -l` |
| Last commit | 2026-12-05 | `git log -1 --format=%cI` |
| Status | active | Last commit 2026-12-05 ("chore: preserve in-flight work (sweep 2026-12-05)"), within 30 days of 2026-12-08 |

Evidence for the status word: the three most recent commits (2026-12-05) add `Pm4ExUnit.Replay`,
`Pm4ExUnit.WaferPi`, their tests, and `.formatter.exs`; the preceding commit is 2026-11-16.
