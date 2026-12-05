defmodule Pm4ExUnit.Replay do
  @moduledoc """
  Explicit-net weighted-arc token-replay fitness kernel (pure, dependency-free).

  A net is a plain map:

    * `:places` - list of place identifiers (atoms), no duplicates
    * `:transitions` - map of activity (atom) to `{inputs, outputs}`, each a list of places;
      a place listed twice is an arc of weight 2
    * `:initial` - non-empty list of places holding one token each at the start
    * `:final` - non-empty list of places that must hold exactly the final tokens at the end

  A log is a list of traces, each trace a list of activity atoms. Accounting per trace:
  `produced` starts with the initial tokens and grows by each fired transition's outputs;
  `consumed` grows by each fired transition's inputs and finally by the final-marking tokens;
  a token needed but absent is created and counted `missing`; tokens left after consuming
  the final marking are `remaining`. Counts aggregate over all traces and fitness is

      f = 1/2 * (1 - missing / consumed) + 1/2 * (1 - remaining / produced)

  Refusals are typed and total: `:malformed_net`, `:unsound_net`, `:malformed_log`,
  `:empty_log`, `{:unknown_activity, activity}`. No atom is ever created for unknown
  string places, transitions or activities, and malformed input never raises.

  ## Examples

      iex> net = %{
      ...>   places: [:p0, :p1, :p2],
      ...>   transitions: %{a: {[:p0], [:p1]}, b: {[:p1], [:p2]}},
      ...>   initial: [:p0],
      ...>   final: [:p2]
      ...> }
      iex> Pm4ExUnit.Replay.fitness(net, [[:a, :b]])
      {:ok, 1.0}
      iex> Pm4ExUnit.Replay.replay(net, [[:a, :b]])
      {:ok, %{produced: 3, consumed: 3, missing: 0, remaining: 0}}
      iex> Pm4ExUnit.Replay.fitness(net, [[:b]])
      {:ok, 0.5}
  """

  @typedoc "Place identifier in a Petri/workflow net."
  @type place :: atom()

  @typedoc "Activity/transition identifier in a Petri/workflow net."
  @type activity :: atom()

  @typedoc "Petri/workflow net specification with unique places and non-empty initial/final markings."
  @type net :: %{
          places: [place()],
          transitions: %{activity() => {[place()], [place()]}},
          initial: [place(), ...],
          final: [place(), ...]
        }

  @typedoc "Log: a list of traces, each trace a list of activity atoms."
  @type log :: [[activity()], ...]

  @typedoc "Aggregate token-replay accounting counts."
  @type counts :: %{
          produced: pos_integer(),
          consumed: pos_integer(),
          missing: non_neg_integer(),
          remaining: non_neg_integer()
        }

  @typedoc "Closed refusal reasons of `fitness/2` and `replay/2`."
  @type refusal ::
          :malformed_net
          | :unsound_net
          | :malformed_log
          | :empty_log
          | {:unknown_activity, activity()}

  @doc """
  Token-replay fitness of `log` on `net`. Returns `{:ok, float}` in `[0.0, 1.0]` or a typed
  refusal.

  ## Examples

      iex> net = %{
      ...>   places: [:p0, :p1],
      ...>   transitions: %{a: {[:p0], [:p1]}},
      ...>   initial: [:p0],
      ...>   final: [:p1]
      ...> }
      iex> Pm4ExUnit.Replay.fitness(net, [[:a]])
      {:ok, 1.0}
      iex> Pm4ExUnit.Replay.fitness(net, [[]])
      {:ok, 0.0}
      iex> Pm4ExUnit.Replay.fitness(net, [])
      {:error, :empty_log}
      iex> Pm4ExUnit.Replay.fitness(net, [[:zzz]])
      {:error, {:unknown_activity, :zzz}}
  """
  @spec fitness(term(), term()) :: {:ok, float()} | {:error, refusal()}
  def fitness(net, log) do
    with {:ok, counts} <- replay(net, log) do
      {:ok,
       0.5 * (1 - counts.missing / counts.consumed) +
         0.5 * (1 - counts.remaining / counts.produced)}
    end
  end

  @doc """
  Returns `true` when `log` replays cleanly on `net` with perfect fitness (`{:ok, 1.0}`),
  and `false` for any lower fitness or refusal (never raises on malformed input).

  ## Examples

      iex> net = %{
      ...>   places: [:p0, :p1],
      ...>   transitions: %{a: {[:p0], [:p1]}},
      ...>   initial: [:p0],
      ...>   final: [:p1]
      ...> }
      iex> Pm4ExUnit.Replay.conforms?(net, [[:a]])
      true
      iex> Pm4ExUnit.Replay.conforms?(net, [[]])
      false
      iex> Pm4ExUnit.Replay.conforms?(:bad_net, [[:a]])
      false
  """
  @spec conforms?(term(), term()) :: boolean()
  def conforms?(net, log), do: match?({:ok, %{missing: 0, remaining: 0}}, replay(net, log))

  @doc """
  Aggregate produced/consumed/missing/remaining token counts of replaying `log` on `net`.

  ## Examples

      iex> net = %{
      ...>   places: [:p0, :p1],
      ...>   transitions: %{a: {[:p0], [:p1]}},
      ...>   initial: [:p0],
      ...>   final: [:p1]
      ...> }
      iex> Pm4ExUnit.Replay.replay(net, [[:a]])
      {:ok, %{produced: 2, consumed: 2, missing: 0, remaining: 0}}
      iex> Pm4ExUnit.Replay.replay(net, [[]])
      {:ok, %{produced: 1, consumed: 1, missing: 1, remaining: 1}}
      iex> Pm4ExUnit.Replay.replay(:bad_net, [[:a]])
      {:error, :malformed_net}
  """
  @spec replay(term(), term()) :: {:ok, counts()} | {:error, refusal()}
  def replay(net, log) do
    with :ok <- check_net(net),
         :ok <- check_log(log) do
      replay_log(net, log)
    end
  end

  defp replay_log(net, log) do
    zero = %{produced: 0, consumed: 0, missing: 0, remaining: 0}

    Enum.reduce_while(log, {:ok, zero}, fn trace, {:ok, acc} ->
      case replay_trace(net, trace) do
        {:ok, c} -> {:cont, {:ok, add(acc, c)}}
        {:error, _} = err -> {:halt, err}
      end
    end)
  end

  defp add(
         %{produced: p1, consumed: c1, missing: m1, remaining: r1},
         %{produced: p2, consumed: c2, missing: m2, remaining: r2}
       ) do
    %{produced: p1 + p2, consumed: c1 + c2, missing: m1 + m2, remaining: r1 + r2}
  end

  defp replay_trace(net, trace) do
    start =
      {tokens(net.initial),
       %{produced: length(net.initial), consumed: 0, missing: 0, remaining: 0}}

    with {:ok, {marking, c}} <- fire_trace(net.transitions, trace, start) do
      {marking, missing} = take(marking, net.final)
      remaining = Enum.reduce(marking, 0, fn {_p, count}, acc -> acc + count end)

      {:ok,
       %{
         c
         | consumed: c.consumed + length(net.final),
           missing: c.missing + missing,
           remaining: remaining
       }}
    end
  end

  defp fire_trace(transitions, trace, start) do
    Enum.reduce_while(trace, {:ok, start}, fn act, {:ok, {marking, c}} ->
      case Map.fetch(transitions, act) do
        {:ok, {ins, outs}} ->
          {marking, missing} = take(marking, ins)

          c = %{
            c
            | consumed: c.consumed + length(ins),
              missing: c.missing + missing,
              produced: c.produced + length(outs)
          }

          {:cont, {:ok, {put(marking, outs), c}}}

        :error ->
          {:halt, {:error, {:unknown_activity, act}}}
      end
    end)
  end

  # Consume `places` from the marking; returns {marking, missing_count}.
  defp take(marking, places) do
    Enum.reduce(places, {marking, 0}, fn p, {m, miss} ->
      case Map.get(m, p, 0) do
        0 -> {m, miss + 1}
        1 -> {Map.delete(m, p), miss}
        n -> {Map.put(m, p, n - 1), miss}
      end
    end)
  end

  defp put(marking, places),
    do: Enum.reduce(places, marking, &Map.update(&2, &1, 1, fn n -> n + 1 end))

  defp tokens(places), do: put(%{}, places)

  defp check_log([]), do: {:error, :empty_log}

  defp check_log(log) when is_list(log) do
    if proper_trace_list?(log), do: :ok, else: {:error, :malformed_log}
  end

  defp check_log(_), do: {:error, :malformed_log}

  defp proper_trace_list?([]), do: true

  defp proper_trace_list?([trace | rest]) do
    proper_atom_list?(trace) and proper_trace_list?(rest)
  end

  defp proper_trace_list?(_), do: false

  defp proper_atom_list?([]), do: true
  defp proper_atom_list?([head | tail]) when is_atom(head), do: proper_atom_list?(tail)
  defp proper_atom_list?(_), do: false

  defp check_net(%{places: places, transitions: trans, initial: init, final: final} = net)
       when not is_struct(net) and is_list(places) and is_map(trans) and not is_struct(trans) and
              is_list(init) and is_list(final) do
    if proper_atom_list?(places) and
         proper_atom_list?(init) and
         proper_atom_list?(final) and
         valid_transitions_shape?(trans) do
      check_soundness(places, trans, init, final)
    else
      {:error, :malformed_net}
    end
  end

  defp check_net(_), do: {:error, :malformed_net}

  defp valid_transitions_shape?(trans) do
    Enum.all?(trans, fn
      {act, {ins, outs}} ->
        is_atom(act) and proper_atom_list?(ins) and proper_atom_list?(outs)

      _ ->
        false
    end)
  end

  defp check_soundness(places, trans, init, final) do
    place_set = MapSet.new(places)

    if length(places) == MapSet.size(place_set) and
         valid_marking?(init, place_set) and
         valid_marking?(final, place_set) and
         valid_arcs?(trans, place_set) do
      :ok
    else
      {:error, :unsound_net}
    end
  end

  defp valid_marking?([], _place_set), do: false

  defp valid_marking?(places, place_set) do
    length(places) == MapSet.size(MapSet.new(places)) and
      Enum.all?(places, &MapSet.member?(place_set, &1))
  end

  defp valid_arcs?(trans, place_set) do
    Enum.all?(trans, fn {_act, {ins, outs}} ->
      Enum.all?(ins, &MapSet.member?(place_set, &1)) and
        Enum.all?(outs, &MapSet.member?(place_set, &1))
    end)
  end
end
