defmodule Pm4ExUnit.WaferPiTest do
  use ExUnit.Case, async: true

  alias Pm4ExUnit.WaferPi

  doctest Pm4ExUnit.WaferPi

  defp events(ops), do: Enum.map(ops, &%{op: &1})

  defp wafer(overrides \\ %{}) do
    Map.merge(
      %{
        ocel: %{cursor_before: 10, cursor: 25, gap: 0, dropped: 0},
        fitness: 1.0,
        events: events([0x0304, 0x0701, 0x0505, 0x0803])
      },
      overrides
    )
  end

  defp refused(wafer, opts \\ []) do
    e = assert_raise ExUnit.AssertionError, fn -> WaferPi.assert_wafer_pi!(wafer, opts) end
    assert e.message =~ "WAFER_PI_REFUSED:"
    e.message
  end

  @net %{
    places: [:p0, :p1, :p2],
    transitions: %{a: {[:p0], [:p1]}, b: {[:p1], [:p2]}},
    initial: [:p0],
    final: [:p2]
  }

  test "legal wafer passes" do
    assert :ok = WaferPi.assert_wafer_pi!(wafer(), [])
  end

  test "mutant scored below 1.0 passes; legal trace as mutant refused" do
    assert :ok = WaferPi.assert_wafer_pi!(wafer(), mutant: {@net, [:b]})
    assert :ok = WaferPi.assert_wafer_pi!(wafer(), mutant: 0.5)
    assert refused(wafer(), mutant: {@net, [:a, :b]}) =~ "mutant"
  end

  test "gap != 0 refused" do
    assert refused(wafer(%{ocel: %{cursor_before: 1, cursor: 5, gap: 2, dropped: 0}})) =~ "gap"
  end

  test "dropped != 0 refused" do
    assert refused(wafer(%{ocel: %{cursor_before: 1, cursor: 5, gap: 0, dropped: 1}})) =~
             "dropped"
  end

  test "stalled cursor refused" do
    assert refused(wafer(%{ocel: %{cursor_before: 5, cursor: 5, gap: 0, dropped: 0}})) =~
             "cursor"
  end

  test "fitness 0.97 refused" do
    assert refused(wafer(%{fitness: 0.97})) =~ "0.97"
  end

  test "seal before OCPQ refused" do
    assert refused(wafer(%{events: events([0x0304, 0x0505, 0x0701, 0x0803])})) =~ "OCPQ"
  end

  test "DO before layout refused" do
    assert refused(wafer(%{events: events([0x0803, 0x0304, 0x0701, 0x0505])})) =~ "layout"
  end

  test "missing opcode refused" do
    assert refused(wafer(%{events: events([0x0304, 0x0701, 0x0803])})) =~ "absent"
  end

  test "string-key \"op\" opcode events pass and preserve ordering check" do
    string_events = Enum.map([0x0304, 0x0701, 0x0505, 0x0803], &%{"op" => &1})
    assert :ok = WaferPi.assert_wafer_pi!(wafer(%{events: string_events}), [])

    bad_order = Enum.map([0x0304, 0x0505, 0x0701, 0x0803], &%{"op" => &1})
    assert refused(wafer(%{events: bad_order})) =~ "OCPQ"
  end

  test "missing or malformed :ocel refused" do
    assert refused(Map.delete(wafer(), :ocel)) =~ "missing or malformed :ocel"
    assert refused(wafer(%{ocel: %{cursor_before: 1}})) =~ "missing or malformed :ocel"
    assert refused(wafer(%{ocel: :bad})) =~ "missing or malformed :ocel"
  end

  test "missing or malformed :fitness refused" do
    assert refused(Map.delete(wafer(), :fitness)) =~ "missing :fitness"
    assert refused(wafer(%{fitness: "1.0"})) =~ "missing :fitness"
  end

  test "missing or malformed :events refused" do
    assert refused(Map.delete(wafer(), :events)) =~ "missing :events"
    assert refused(wafer(%{events: :not_a_list})) =~ "missing :events"
  end

  test "malformed :mutant option refused" do
    assert refused(wafer(), mutant: :bad_mutant) =~ "malformed mutant option"
    assert refused(wafer(), mutant: "0.5") =~ "malformed mutant option"
  end

  test "mutant replay failure ({net, [:unknown]}) refused" do
    msg = refused(wafer(), mutant: {@net, [:unknown]})
    assert msg =~ "mutant replay refused"
    assert msg =~ "unknown_activity"
  end
end
