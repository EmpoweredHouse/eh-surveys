defmodule EhSurveysTest do
  use ExUnit.Case, async: true

  doctest EhSurveys

  test "version/0 reports the compiled version" do
    assert EhSurveys.version() =~ ~r/^\d+\.\d+\.\d+/
  end
end
