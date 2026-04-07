defmodule LoomEx.Tools.WriteFileTest do
  use ExUnit.Case, async: true

  alias LoomEx.Tools.WriteFile

  @tag :tmp_dir
  test "writes a file", %{tmp_dir: dir} do
    path = Path.join(dir, "output.txt")
    {:ok, result} = WriteFile.execute(%{"path" => path, "content" => "hello"}, %{})
    assert result["bytes_written"] == 5
    assert File.read!(path) == "hello"
  end

  @tag :tmp_dir
  test "creates parent directories", %{tmp_dir: dir} do
    path = Path.join([dir, "deep", "nested", "file.txt"])
    {:ok, _} = WriteFile.execute(%{"path" => path, "content" => "deep"}, %{})
    assert File.read!(path) == "deep"
  end

  @tag :tmp_dir
  test "resolves relative path with cwd", %{tmp_dir: dir} do
    {:ok, result} = WriteFile.execute(%{"path" => "rel.txt", "content" => "data"}, %{cwd: dir})
    assert result["path"] == Path.join(dir, "rel.txt")
    assert File.read!(Path.join(dir, "rel.txt")) == "data"
  end
end
