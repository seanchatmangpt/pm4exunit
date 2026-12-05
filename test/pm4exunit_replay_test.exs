defmodule Pm4ExUnit.ReplayTest do
  use ExUnit.Case, async: true

  alias Pm4ExUnit.Replay

  doctest Pm4ExUnit.Replay

  # p0 -a-> p1 -b-> p2 (same pinned net as fmam otp/test/pm4exunit_actor_test.exs)
  defp seq_net do
    %{
      places: [:p0, :p1, :p2],
      transitions: %{a: {[:p0], [:p1]}, b: {[:p1], [:p2]}},
      initial: [:p0],
      final: [:p2]
    }
  end

  test "perfect log has fitness exactly 1.0 and balanced accounting" do
    assert Replay.fitness(seq_net(), [[:a, :b], [:a, :b]]) == {:ok, 1.0}

    assert Replay.replay(seq_net(), [[:a, :b]]) ==
             {:ok, %{produced: 3, consumed: 3, missing: 0, remaining: 0}}
  end

  test "skipped activity: hand-computed counts and fitness" do
    # trace [:b]: produced = 1 (init) + 1 (b out) = 2; consumed = 1 (b in) + 1 (final) = 2;
    # missing = 1 (p1 absent); remaining = 1 (p0 never consumed)
    assert Replay.replay(seq_net(), [[:b]]) ==
             {:ok, %{produced: 2, consumed: 2, missing: 1, remaining: 1}}

    assert Replay.fitness(seq_net(), [[:b]]) == {:ok, 0.5}
  end

  test "mixed log aggregates over all traces" do
    # [a,b] -> p3 c3 m0 r0 ; [b] -> p2 c2 m1 r1 ; totals p5 c5 m1 r1 ; f = 1/2*4/5 + 1/2*4/5
    assert Replay.replay(seq_net(), [[:a, :b], [:b]]) ==
             {:ok, %{produced: 5, consumed: 5, missing: 1, remaining: 1}}

    assert {:ok, f} = Replay.fitness(seq_net(), [[:a, :b], [:b]])
    assert_in_delta f, 0.8, 1.0e-12
  end

  test "trace stopping early leaves remaining tokens and missing final token" do
    # [a]: produced 2, consumed 1+1, missing 1 (p2 final absent), remaining 1 (p1)
    assert Replay.replay(seq_net(), [[:a]]) ==
             {:ok, %{produced: 2, consumed: 2, missing: 1, remaining: 1}}

    assert Replay.fitness(seq_net(), [[:a]]) == {:ok, 0.5}
  end

  test "falsifier: unknown (disabled) activity is refused with its name" do
    assert Replay.fitness(seq_net(), [[:a, :zzz]]) == {:error, {:unknown_activity, :zzz}}
    assert Replay.replay(seq_net(), [[:a, :zzz]]) == {:error, {:unknown_activity, :zzz}}
    refute Replay.conforms?(seq_net(), [[:a, :zzz]])
  end

  test "falsifier: firing an unenabled transition consumes a missing token" do
    # [:b] fires though :a never produced :p1: the token is created and counted missing
    assert Replay.replay(seq_net(), [[:b]]) ==
             {:ok, %{produced: 2, consumed: 2, missing: 1, remaining: 1}}

    refute Replay.conforms?(seq_net(), [[:b]])
  end

  test "place token count reaches zero and a further take is counted missing" do
    # a: p0 -> p0,p0 (weight-2 output); b: p0,p0 -> p1. Final p1.
    net = %{
      places: [:p0, :p1],
      transitions: %{a: {[:p0], [:p0, :p0]}, b: {[:p0, :p0], [:p1]}},
      initial: [:p0],
      final: [:p1]
    }

    # [a,b]: p0 1 -> deleted -> 2 -> 1 -> deleted; p1 produced then consumed as final.
    assert Replay.replay(net, [[:a, :b]]) ==
             {:ok, %{produced: 4, consumed: 4, missing: 0, remaining: 0}}

    assert Replay.fitness(net, [[:a, :b]]) == {:ok, 1.0}

    # [b]: first p0 take empties the place (1 -> delete), second take finds zero -> missing 1.
    assert Replay.replay(net, [[:b]]) ==
             {:ok, %{produced: 2, consumed: 3, missing: 1, remaining: 0}}

    assert {:ok, f} = Replay.fitness(net, [[:b]])
    assert_in_delta f, 0.5 * (1 - 1 / 3) + 0.5, 1.0e-12
  end

  test "falsifier: arc weight above the available tokens is counted missing" do
    # join needs [:p0, :p0] when only one :p0 is present
    net = %{
      places: [:p0, :p1],
      transitions: %{
        dup: {[:p0], [:p0, :p0]},
        join: {[:p0, :p0], [:p0]},
        done: {[:p0], [:p1]}
      },
      initial: [:p0],
      final: [:p1]
    }

    assert {:ok, under} = Replay.replay(net, [[:join, :done]])
    assert under == %{produced: 3, consumed: 4, missing: 1, remaining: 0}
    assert under.produced - under.consumed == under.remaining - under.missing
    refute Replay.conforms?(net, [[:join, :done]])

    # weight-2 input never satisfiable: both tokens missing
    net2 = %{
      places: [:p0, :p1],
      transitions: %{t: {[:p1, :p1], [:p0]}},
      initial: [:p0],
      final: [:p1]
    }

    assert {:ok, counts} = Replay.replay(net2, [[:t]])
    assert counts == %{produced: 2, consumed: 3, missing: 3, remaining: 2}
    assert Replay.fitness(net2, [[:t]]) == {:ok, 0.0}
  end

  test "falsifier: empty trace never divides by zero (final marking keeps consumed >= 1)" do
    assert Replay.replay(seq_net(), [[]]) ==
             {:ok, %{produced: 1, consumed: 1, missing: 1, remaining: 1}}

    assert Replay.fitness(seq_net(), [[]]) == {:ok, 0.0}
    refute Replay.conforms?(seq_net(), [[]])

    # an empty trace inside an otherwise perfect log still aggregates cleanly
    assert Replay.replay(seq_net(), [[:a, :b], []]) ==
             {:ok, %{produced: 4, consumed: 4, missing: 1, remaining: 1}}
  end

  test "weighted-arc token conservation across balanced and unbalanced traces" do
    net = %{
      places: [:p0, :p1],
      transitions: %{
        dup: {[:p0], [:p0, :p0]},
        join: {[:p0, :p0], [:p0]},
        done: {[:p0], [:p1]}
      },
      initial: [:p0],
      final: [:p1]
    }

    assert Replay.replay(net, [[:dup, :join, :done]]) ==
             {:ok, %{produced: 5, consumed: 5, missing: 0, remaining: 0}}

    assert Replay.conforms?(net, [[:dup, :join, :done]])

    assert Replay.replay(net, [[:dup, :dup, :join, :join, :done]]) ==
             {:ok, %{produced: 8, consumed: 8, missing: 0, remaining: 0}}

    # over-produced: dup leaves an extra :p0 token after done
    assert {:ok, over} = Replay.replay(net, [[:dup, :done]])
    assert over == %{produced: 4, consumed: 3, missing: 0, remaining: 1}
    assert over.produced - over.consumed == over.remaining - over.missing
    refute Replay.conforms?(net, [[:dup, :done]])

    # aggregated multi-trace conservation: produced - consumed == remaining - missing
    log = [[:dup, :join, :done], [:dup, :done], [:join, :done]]
    assert {:ok, agg} = Replay.replay(net, log)
    assert agg == %{produced: 12, consumed: 12, missing: 1, remaining: 1}
    assert agg.produced - agg.consumed == agg.remaining - agg.missing
    assert {:ok, f} = Replay.fitness(net, log)
    assert_in_delta f, 11 / 12, 1.0e-12
  end

  test "parallel AND-split/AND-join net admits both interleavings and penalizes skipped branch" do
    net = %{
      places: [:p0, :p1, :p2, :p3, :p4, :p5],
      transitions: %{
        split: {[:p0], [:p1, :p2]},
        t1: {[:p1], [:p3]},
        t2: {[:p2], [:p4]},
        join: {[:p3, :p4], [:p5]}
      },
      initial: [:p0],
      final: [:p5]
    }

    par_log = [[:split, :t1, :t2, :join], [:split, :t2, :t1, :join]]

    assert Replay.replay(net, par_log) ==
             {:ok, %{produced: 12, consumed: 12, missing: 0, remaining: 0}}

    assert Replay.fitness(net, par_log) == {:ok, 1.0}

    assert Replay.replay(net, [[:split, :t1, :join]]) ==
             {:ok, %{produced: 5, consumed: 5, missing: 1, remaining: 1}}

    assert {:ok, f} = Replay.fitness(net, [[:split, :t1, :join]])
    assert_in_delta f, 0.8, 1.0e-12
    refute Replay.conforms?(net, [[:split, :t1, :join]])
  end

  test "cyclic workflow net admits repeated loop iterations and penalizes skipped entry" do
    net = %{
      places: [:p0, :p1, :p2],
      transitions: %{
        enter: {[:p0], [:p1]},
        loop: {[:p1], [:p0]},
        exit: {[:p1], [:p2]}
      },
      initial: [:p0],
      final: [:p2]
    }

    trace = [:enter, :loop, :enter, :loop, :enter, :exit]

    assert Replay.replay(net, [trace]) ==
             {:ok, %{produced: 7, consumed: 7, missing: 0, remaining: 0}}

    assert {:ok, bad} = Replay.replay(net, [[:loop, :exit]])
    assert bad == %{produced: 3, consumed: 3, missing: 2, remaining: 2}
    assert {:ok, f} = Replay.fitness(net, [[:loop, :exit]])
    assert_in_delta f, 1 / 3, 1.0e-12
    refute Replay.conforms?(net, [[:loop, :exit]])
  end

  test "zero-transition nets handle empty traces cleanly according to initial and final markings" do
    same = %{places: [:p0], transitions: %{}, initial: [:p0], final: [:p0]}

    assert Replay.replay(same, [[]]) ==
             {:ok, %{produced: 1, consumed: 1, missing: 0, remaining: 0}}

    assert Replay.fitness(same, [[]]) == {:ok, 1.0}
    assert Replay.conforms?(same, [[]])

    disjoint = %{places: [:p0, :p1], transitions: %{}, initial: [:p0], final: [:p1]}

    assert Replay.replay(disjoint, [[]]) ==
             {:ok, %{produced: 1, consumed: 1, missing: 1, remaining: 1}}

    assert Replay.fitness(disjoint, [[]]) == {:ok, 0.0}
    refute Replay.conforms?(disjoint, [[]])
  end

  test "empty-arc transitions and multi-token place decrements (count >= 3) balance cleanly" do
    net = %{
      places: [:p0, :p1],
      transitions: %{
        spawn: {[], [:p0]},
        noop: {[], []},
        consume: {[:p0], []},
        finish: {[:p0], [:p1]}
      },
      initial: [:p0],
      final: [:p1]
    }

    trace = [:spawn, :spawn, :noop, :consume, :consume, :finish]

    assert Replay.replay(net, [trace]) ==
             {:ok, %{produced: 4, consumed: 4, missing: 0, remaining: 0}}

    assert Replay.fitness(net, [trace]) == {:ok, 1.0}
    assert Replay.conforms?(net, [trace])
  end

  test "malformed nets are refused" do
    assert Replay.fitness(%{}, [[:a]]) == {:error, :malformed_net}
    assert Replay.fitness(:nope, [[:a]]) == {:error, :malformed_net}

    assert Replay.fitness(%{seq_net() | transitions: %{a: :bad}}, [[:a]]) ==
             {:error, :malformed_net}

    assert Replay.fitness(%{seq_net() | places: [1, 2]}, [[:a]]) == {:error, :malformed_net}
    assert Replay.replay(%{}, [[:a]]) == {:error, :malformed_net}
  end

  test "structs are refused as nets and as transition tables" do
    n = seq_net()

    defmodule NetStruct do
      defstruct places: [:p0, :p1, :p2],
                transitions: %{a: {[:p0], [:p1]}, b: {[:p1], [:p2]}},
                initial: [:p0],
                final: [:p2]
    end

    assert Replay.fitness(struct(URI), [[:a]]) == {:error, :malformed_net}
    assert Replay.fitness(struct(NetStruct), [[:a, :b]]) == {:error, :malformed_net}
    assert Replay.fitness(%{n | transitions: struct(URI)}, [[:a]]) == {:error, :malformed_net}

    # positive partner: the same shape as a plain map is accepted
    assert Replay.fitness(Map.from_struct(struct(NetStruct)), [[:a, :b]]) == {:ok, 1.0}
  end

  test "non-atom entries in initial, final and arc lists are malformed" do
    n = seq_net()
    assert Replay.fitness(%{n | initial: [1]}, [[:a]]) == {:error, :malformed_net}
    assert Replay.fitness(%{n | final: [1]}, [[:a]]) == {:error, :malformed_net}

    assert Replay.fitness(%{n | transitions: %{a: {[1], [:p1]}}}, [[:a]]) ==
             {:error, :malformed_net}

    assert Replay.fitness(%{n | transitions: %{"a" => {[:p0], [:p1]}}}, [[:a]]) ==
             {:error, :malformed_net}
  end

  test "unsound nets are refused (soundness precondition)" do
    n = seq_net()
    assert Replay.fitness(%{n | initial: []}, [[:a]]) == {:error, :unsound_net}
    assert Replay.fitness(%{n | final: []}, [[:a]]) == {:error, :unsound_net}
    assert Replay.fitness(%{n | initial: [:p0, :p0]}, [[:a]]) == {:error, :unsound_net}
    assert Replay.fitness(%{n | final: [:p2, :p2]}, [[:a]]) == {:error, :unsound_net}
    assert Replay.fitness(%{n | initial: [:ghost]}, [[:a]]) == {:error, :unsound_net}
    assert Replay.fitness(%{n | places: [:p0, :p1, :p1, :p2]}, [[:a]]) == {:error, :unsound_net}

    assert Replay.fitness(%{n | transitions: %{a: {[:nowhere], [:p1]}}}, [[:a]]) ==
             {:error, :unsound_net}
  end

  test "malformed or empty logs are refused" do
    n = seq_net()
    assert Replay.fitness(n, []) == {:error, :empty_log}
    assert Replay.fitness(n, [[1]]) == {:error, :malformed_log}
    assert Replay.fitness(n, [[:a], :bad]) == {:error, :malformed_log}
    assert Replay.fitness(n, [[:a, :b], ["a"]]) == {:error, :malformed_log}
    assert Replay.fitness(n, :log) == {:error, :malformed_log}
    assert Replay.replay(n, []) == {:error, :empty_log}
    assert Replay.replay(n, :log) == {:error, :malformed_log}
    assert Replay.replay(n, [[1]]) == {:error, :malformed_log}
    # a later bad trace refuses the whole log even when earlier traces are valid
    assert Replay.replay(n, [[:a, :b], [:zzz]]) == {:error, {:unknown_activity, :zzz}}
    # log shape is checked before executing traces (so [[:zzz], [1]] fails log validation)
    assert Replay.fitness(n, [[:zzz], [1]]) == {:error, :malformed_log}
  end

  test "conforms?/2 returns true only for fitness 1.0 and false without raising on refusals" do
    n = seq_net()
    assert Replay.conforms?(n, [[:a, :b], [:a, :b]])
    refute Replay.conforms?(n, [[:b]])
    refute Replay.conforms?(n, [])
    refute Replay.conforms?(n, :log)
    refute Replay.conforms?(n, [[:a] | :tail])
    refute Replay.conforms?(n, [[:a | :b]])
    refute Replay.conforms?(n, [[:a, :zzz]])
    refute Replay.conforms?(:nope, [[:a]])
    refute Replay.conforms?(%{n | initial: []}, [[:a]])
  end

  test "improper lists in net fields and logs are refused cleanly without raising" do
    n = seq_net()

    for bad_net <- [
          %{n | places: [:p0 | :p1]},
          %{n | initial: [:p0 | :p1]},
          %{n | final: [:p2 | :p3]},
          %{n | transitions: %{a: {[:p0 | :p1], [:p1]}}},
          %{n | transitions: %{a: {[:p0], [:p1 | :p2]}}}
        ] do
      assert Replay.fitness(bad_net, [[:a, :b]]) == {:error, :malformed_net}
      assert Replay.replay(bad_net, [[:a, :b]]) == {:error, :malformed_net}
      refute Replay.conforms?(bad_net, [[:a, :b]])
    end

    for bad_log <- [
          [[:a] | :bad],
          [[:a | :b]],
          [:a | :b]
        ] do
      assert Replay.fitness(n, bad_log) == {:error, :malformed_log}
      assert Replay.replay(n, bad_log) == {:error, :malformed_log}
      refute Replay.conforms?(n, bad_log)
    end
  end

  test "never creates atoms for unknown string places, transitions, or log activities" do
    suffix = System.unique_integer([:positive])
    unknown_place = "never_replay_place_#{suffix}"
    unknown_trans = "never_replay_trans_#{suffix}"
    unknown_act = "never_replay_act_#{suffix}"

    n = seq_net()

    assert Replay.fitness(%{n | places: [unknown_place]}, [[:a]]) == {:error, :malformed_net}

    assert Replay.fitness(%{n | transitions: %{unknown_trans => {[:p0], [:p1]}}}, [[:a]]) ==
             {:error, :malformed_net}

    assert Replay.fitness(n, [[unknown_act]]) == {:error, :malformed_log}

    for probe <- [unknown_place, unknown_trans, unknown_act] do
      assert_raise ArgumentError, fn -> String.to_existing_atom(probe) end
    end
  end
end
