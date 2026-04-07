defmodule LoomEx.Tools.ReadFileTest do
  use ExUnit.Case, async: true

  alias LoomEx.Tools.ReadFile

  @tag :tmp_dir
  test "reads a file with line numbers", %{tmp_dir: dir} do
    path = Path.join(dir, "test.txt")
    File.write!(path, "line one\nline two\nline three\n")

    {:ok, result} = ReadFile.execute(%{"path" => path}, %{})
    assert result["content"] =~ "1\tline one"
    assert result["content"] =~ "2\tline two"
    # trailing newline creates empty last line
    assert result["total_lines"] == 4
  end

  @tag :tmp_dir
  test "supports offset and limit", %{tmp_dir: dir} do
    path = Path.join(dir, "lines.txt")
    content = Enum.map_join(1..100, "\n", &"line #{&1}")
    File.write!(path, content)

    {:ok, result} = ReadFile.execute(%{"path" => path, "offset" => 10, "limit" => 5}, %{})
    assert result["content"] =~ "11\tline 11"
    assert result["showing"] =~ "11-15"
  end

  @tag :tmp_dir
  test "resolves relative path with cwd", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "rel.txt"), "content")
    {:ok, result} = ReadFile.execute(%{"path" => "rel.txt"}, %{cwd: dir})
    assert result["content"] =~ "content"
  end

  test "returns error for missing file" do
    {:error, msg} = ReadFile.execute(%{"path" => "/nonexistent/file.txt"}, %{})
    assert msg =~ "Failed to read"
  end
end
