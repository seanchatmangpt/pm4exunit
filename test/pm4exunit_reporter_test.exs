defmodule Pm4ExUnit.ReporterTest do
  use ExUnit.Case, async: true

  alias Pm4ExUnit.Reporter

  test "TAP reports not ok with violations on failure" do
    tap = Reporter.format_tap("bad", false, ["missing payment"], %{fitness: 0.5})

    assert tap =~ "not ok 1 - bad"
    assert tap =~ "- missing payment"
    assert tap =~ "fitness: 0.5"
    refute tap =~ "\nok 1"
  end

  test "JUnit success has zero failures and no failure node" do
    xml = Reporter.format_junit("good", true, [], %{})

    assert xml =~ ~s(failures="0")
    refute xml =~ "<failure"
  end

  test "JUnit failure carries escaped violation text" do
    xml = Reporter.format_junit("bad <t>", false, ["a & b", "c"], %{})

    assert xml =~ ~s(failures="1")
    assert xml =~ ~s(<failure message="a &amp; b; c">)
    assert xml =~ ~s(name="bad &lt;t&gt;")
  end

  test "conformance on a skipped transition yields a failing result" do
    events = [%{activity: "a"}, %{activity: "c"}]
    result = Pm4ExUnit.Conformance.evaluate(events, [["a", "b", "c"]])

    refute result.success
    assert result.violations != []
  end
end
