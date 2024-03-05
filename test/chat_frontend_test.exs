defmodule HiveBrainTest do
  use ExUnit.Case
  doctest HiveBrain

  test "greets the world" do
    assert HiveBrain.hello() == :world
  end
end
