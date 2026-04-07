defmodule LoomEx.Tools.GrepTest do
  use ExUnit.Case, async: true

  alias LoomEx.Tools.Grep

  @tag :tmp_dir
  test "finds matching lines", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "test.txt"), "hello world\nfoo bar\nhello again\n")

    {:ok, result} = Grep.execute(%{"pattern" => "hello", "path" => dir}, %{})
    assert result["count"] == 2
    assert result["matches"] =~ "hello world"
    assert result["matches"] =~ "hello again"
  end

  @tag :tmp_dir
  test "returns empty for no matches", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "test.txt"), "foo bar\n")

    {:ok, result} = Grep.execute(%{"pattern" => "nonexistent", "path" => dir}, %{})
    assert result["count"] == 0
  end

  @tag :tmp_dir
  test "supports glob filter", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "code.ex"), "defmodule Foo\n")
    File.write!(Path.join(dir, "note.txt"), "defmodule Bar\n")

    {:ok, result} =
      Grep.execute(%{"pattern" => "defmodule", "path" => dir, "glob" => "*.ex"}, %{})

    assert result["count"] == 1
    assert result["matches"] =~ "Foo"
    refute result["matches"] =~ "Bar"
  end

  @tag :tmp_dir
  test "resolves relative path with cwd", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "data.txt"), "findme\n")

    {:ok, result} = Grep.execute(%{"pattern" => "findme"}, %{cwd: dir})
    assert result["count"] >= 1
  end

  test "schema is valid" do
    schema = LoomEx.Tool.to_openai_schema(Grep)
    assert schema["function"]["name"] == "grep"
  end
end
