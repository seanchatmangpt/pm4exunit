defmodule Pm4ExUnit.WaferPi do
  @moduledoc """
  Process-intelligence invariants for a wafer run (pure function over data, no wasm).

  The `wafer` is a map holding what the wafer already produced:

    * `:ocel` - `%{cursor_before: int, cursor: int, gap: int, dropped: int}` from the 0x0404 drain
    * `:fitness` - 0x0401 POWL conformance fitness of the legal trace (float)
    * `:events` - drained OCEL events in order; each a map with `:op` (integer opcode such as
      `0x0701`) or `"op"`

  Invariants (violation raises `ExUnit.AssertionError`, message prefix `WAFER_PI_REFUSED:`):

    1. cursor advanced (`cursor > cursor_before`), `gap == 0`, `dropped == 0`
    2. `fitness == 1.0`; with option `mutant:` the mutant fitness must be `< 1.0`. The option is
       a float, or `{net, trace}` scored with `Pm4ExUnit.Replay.fitness/2`
    3. ordering: every 0x0701 (OCPQ) precedes the first 0x0505 (seal), and every 0x0304 (layout)
       precedes the first 0x0803 (DO); all four opcodes must be present

  ## Examples

      iex> wafer = %{
      ...>   ocel: %{cursor_before: 3, cursor: 9, gap: 0, dropped: 0},
      ...>   fitness: 1.0,
      ...>   events: Enum.map([0x0304, 0x0701, 0x0505, 0x0803], &%{op: &1})
      ...> }
      iex> Pm4ExUnit.WaferPi.assert_wafer_pi!(wafer, [])
      :ok
  """

  @ocpq 0x0701
  @seal 0x0505
  @layout 0x0304
  @do_op 0x0803

  @doc "Asserts the wafer process-intelligence invariants; returns `:ok` or raises."
  @spec assert_wafer_pi!(map(), keyword()) :: :ok
  def assert_wafer_pi!(wafer, opts \\ []) when is_map(wafer) and is_list(opts) do
    check_ocel!(Map.get(wafer, :ocel))
    check_fitness!(Map.get(wafer, :fitness))
    check_mutant!(Keyword.fetch(opts, :mutant))
    check_order!(Map.get(wafer, :events), @ocpq, @seal, "OCPQ 0x0701 must precede seal 0x0505")
    check_order!(Map.get(wafer, :events), @layout, @do_op, "layout 0x0304 must precede DO 0x0803")
    :ok
  end

  defp refuse!(msg), do: raise(ExUnit.AssertionError, message: "WAFER_PI_REFUSED: " <> msg)

  defp check_ocel!(%{cursor_before: b, cursor: c, gap: gap, dropped: dropped})
       when is_integer(b) and is_integer(c) and is_integer(gap) and is_integer(dropped) do
    c > b || refuse!("0x0404 cursor did not advance (#{b} -> #{c})")
    gap == 0 || refuse!("0x0404 gap #{gap} != 0")
    dropped == 0 || refuse!("0x0404 dropped #{dropped} != 0")
    :ok
  end

  defp check_ocel!(other), do: refuse!("missing or malformed :ocel drain info: #{inspect(other)}")

  defp check_fitness!(f) when is_number(f) do
    f == 1.0 || refuse!("0x0401 legal-trace fitness #{f} != 1.0")
    :ok
  end

  defp check_fitness!(other), do: refuse!("missing :fitness: #{inspect(other)}")

  defp check_mutant!(:error), do: :ok

  defp check_mutant!({:ok, f}) when is_number(f) do
    f < 1.0 || refuse!("mutant fitness #{f} is not < 1.0 (mutant not detected)")
    :ok
  end

  defp check_mutant!({:ok, {net, trace}}) do
    case Pm4ExUnit.Replay.fitness(net, [trace]) do
      {:ok, f} -> check_mutant!({:ok, f})
      other -> refuse!("mutant replay refused: #{inspect(other)}")
    end
  end

  defp check_mutant!({:ok, other}), do: refuse!("malformed mutant option: #{inspect(other)}")

  defp check_order!(events, first, second, msg) when is_list(events) do
    ops = Enum.map(events, &op/1)
    firsts = indexes(ops, first)
    seconds = indexes(ops, second)

    cond do
      firsts == [] or seconds == [] -> refuse!("ordering law #{msg}: opcode absent from events")
      Enum.max(firsts) < Enum.min(seconds) -> :ok
      true -> refuse!("ordering law violated: " <> msg)
    end
  end

  defp check_order!(other, _, _, _), do: refuse!("missing :events list: #{inspect(other)}")

  defp op(%{op: o}), do: o
  defp op(%{"op" => o}), do: o
  defp op(_), do: nil

  defp indexes(ops, target) do
    for {o, i} <- Enum.with_index(ops), o == target, do: i
  end
end
