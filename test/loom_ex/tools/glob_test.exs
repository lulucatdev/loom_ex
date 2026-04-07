defmodule LoomEx.Tools.GlobTest do
  use ExUnit.Case, async: true

  alias LoomEx.Tools.Glob

  @tag :tmp_dir
  test "finds files matching pattern", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "foo.ex"), "")
    File.write!(Path.join(dir, "bar.ex"), "")
    File.write!(Path.join(dir, "baz.txt"), "")

    {:ok, result} = Glob.execute(%{"pattern" => "*.ex", "path" => dir}, %{})
    assert result["count"] == 2
    assert "bar.ex" in result["files"]
    assert "foo.ex" in result["files"]
    refute "baz.txt" in result["files"]
  end

  @tag :tmp_dir
  test "finds nested files with **", %{tmp_dir: dir} do
    nested = Path.join(dir, "sub")
    File.mkdir_p!(nested)
    File.write!(Path.join(dir, "top.ex"), "")
    File.write!(Path.join(nested, "deep.ex"), "")

    {:ok, result} = Glob.execute(%{"pattern" => "**/*.ex", "path" => dir}, %{})
    assert result["count"] >= 1
    files_str = Enum.join(result["files"], " ")
    assert files_str =~ "deep.ex"
  end

  @tag :tmp_dir
  test "resolves relative path with cwd", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "test.txt"), "")

    {:ok, result} = Glob.execute(%{"pattern" => "*.txt"}, %{cwd: dir})
    assert result["count"] >= 1
  end

  @tag :tmp_dir
  test "returns empty for no matches", %{tmp_dir: dir} do
    {:ok, result} = Glob.execute(%{"pattern" => "*.nonexistent"}, %{cwd: dir})
    assert result["count"] == 0
    assert result["files"] == []
  end

  test "schema is valid" do
    schema = LoomEx.Tool.to_openai_schema(Glob)
    assert schema["function"]["name"] == "glob"
  end
end
