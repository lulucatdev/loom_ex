defmodule LoomEx.Tools.EditFileTest do
  use ExUnit.Case, async: true

  alias LoomEx.Tools.EditFile

  @tag :tmp_dir
  test "replaces unique string", %{tmp_dir: dir} do
    path = Path.join(dir, "edit.txt")
    File.write!(path, "hello world\nfoo bar\n")

    {:ok, _} =
      EditFile.execute(
        %{
          "path" => path,
          "old_string" => "foo bar",
          "new_string" => "baz qux"
        },
        %{}
      )

    assert File.read!(path) == "hello world\nbaz qux\n"
  end

  @tag :tmp_dir
  test "errors when string not found", %{tmp_dir: dir} do
    path = Path.join(dir, "edit2.txt")
    File.write!(path, "hello world\n")

    {:error, msg} =
      EditFile.execute(
        %{
          "path" => path,
          "old_string" => "nonexistent",
          "new_string" => "replacement"
        },
        %{}
      )

    assert msg =~ "not found"
  end

  @tag :tmp_dir
  test "errors when string appears multiple times", %{tmp_dir: dir} do
    path = Path.join(dir, "edit3.txt")
    File.write!(path, "aaa\naaa\naaa\n")

    {:error, msg} =
      EditFile.execute(
        %{
          "path" => path,
          "old_string" => "aaa",
          "new_string" => "bbb"
        },
        %{}
      )

    assert msg =~ "3 times"
  end

  test "errors on missing file" do
    {:error, msg} =
      EditFile.execute(
        %{
          "path" => "/nonexistent/file.txt",
          "old_string" => "a",
          "new_string" => "b"
        },
        %{}
      )

    assert msg =~ "Failed to read"
  end
end
