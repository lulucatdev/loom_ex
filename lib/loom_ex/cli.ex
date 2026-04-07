defmodule LoomEx.CLI do
  @moduledoc """
  CLI entry point for the LoomEx standalone binary.
  """

  alias LoomEx.CLI.DefaultAgent

  @version Mix.Project.config()[:version]

  def main(args) do
    case parse(args) do
      {:chat, opts, message} ->
        run_chat(opts, message)

      {:interactive, opts} ->
        run_interactive(opts)

      :version ->
        IO.puts("loom_ex #{@version}")

      :help ->
        print_help()

      {:error, msg} ->
        IO.puts(:stderr, "Error: #{msg}")
        print_help()
        System.halt(1)
    end
  end

  # --- Argument parsing ---

  defp parse(args) do
    case args do
      [] -> :help
      ["help" | _] -> :help
      ["--help" | _] -> :help
      ["-h" | _] -> :help
      ["version" | _] -> :version
      ["--version" | _] -> :version
      ["-v" | _] -> :version
      ["chat" | rest] -> parse_chat(rest)
      [msg] when not is_nil(msg) -> maybe_pipe({:chat, [], msg})
      _ -> {:error, "Unknown command. Run 'loom_ex help' for usage."}
    end
  end

  defp parse_chat(args) do
    {opts, remaining} = extract_opts(args, [])

    interactive = Keyword.get(opts, :interactive, false)

    if interactive do
      {:interactive, opts}
    else
      case remaining do
        [] -> {:error, "No message provided. Usage: loom_ex chat [options] \"message\""}
        parts -> maybe_pipe({:chat, opts, Enum.join(parts, " ")})
      end
    end
  end

  defp extract_opts(["--model", model | rest], acc) do
    extract_opts(rest, [{:model, model} | acc])
  end

  defp extract_opts(["--tools", tools | rest], acc) do
    tool_list = String.split(tools, ",", trim: true)
    extract_opts(rest, [{:tools, tool_list} | acc])
  end

  defp extract_opts(["--system", prompt | rest], acc) do
    extract_opts(rest, [{:system_prompt, prompt} | acc])
  end

  defp extract_opts(["--cwd", dir | rest], acc) do
    extract_opts(rest, [{:cwd, dir} | acc])
  end

  defp extract_opts(["--agent", path | rest], acc) do
    extract_opts(rest, [{:agent, path} | acc])
  end

  defp extract_opts(["-i" | rest], acc) do
    extract_opts(rest, [{:interactive, true} | acc])
  end

  defp extract_opts(["--interactive" | rest], acc) do
    extract_opts(rest, [{:interactive, true} | acc])
  end

  defp extract_opts(remaining, acc) do
    {Enum.reverse(acc), remaining}
  end

  # Append stdin content if piped
  defp maybe_pipe({:chat, opts, message}) do
    case read_stdin() do
      nil -> {:chat, opts, message}
      stdin -> {:chat, opts, message <> "\n\n---\n" <> stdin}
    end
  end

  defp read_stdin do
    if not IO.ANSI.enabled?() do
      # stdin is not a TTY — data is being piped
      case IO.read(:stdio, :eof) do
        :eof -> nil
        {:error, _} -> nil
        data when is_binary(data) and data != "" -> String.trim_trailing(data)
        _ -> nil
      end
    else
      nil
    end
  end

  # --- Single-shot chat ---

  defp run_chat(opts, message) do
    agent = resolve_agent(opts)
    cwd = opts[:cwd] || File.cwd!()
    human_pid = start_human_handler()

    configure_agent(agent, opts)
    messages = [LoomEx.Message.user(message)]

    result =
      LoomEx.run(agent, messages,
        context: %{cwd: cwd, human_pid: human_pid},
        sink: &stream_sink/1
      )

    IO.write("\e[0m")

    case result do
      {:ok, res} ->
        IO.puts("\n")
        if res.steps > 1, do: IO.puts("\e[2m(#{res.steps} steps)\e[0m")

      {:error, reason} ->
        IO.puts(:stderr, "\n\e[31mError: #{inspect(reason)}\e[0m")
        System.halt(1)
    end
  end

  # --- Interactive mode ---

  defp run_interactive(opts) do
    agent = resolve_agent(opts)
    cwd = opts[:cwd] || File.cwd!()

    configure_agent(agent, opts)

    human_pid = start_human_handler()
    {:ok, pid} = LoomEx.start_agent(agent, context: %{cwd: cwd, human_pid: human_pid})

    IO.puts("\e[1mLoomEx v#{@version}\e[0m — interactive mode")
    IO.puts("\e[2mType /exit to quit, /messages to show history\e[0m\n")

    interactive_loop(pid)
  end

  defp interactive_loop(pid) do
    case IO.gets("\e[1m>\e[0m ") do
      :eof ->
        IO.puts("\n\e[2mBye.\e[0m")

      {:error, _} ->
        IO.puts("\n\e[2mBye.\e[0m")

      input ->
        input = String.trim(input)

        case input do
          "" ->
            interactive_loop(pid)

          "/exit" ->
            IO.puts("\e[2mBye.\e[0m")

          "/quit" ->
            IO.puts("\e[2mBye.\e[0m")

          "/messages" ->
            messages = LoomEx.get_messages(pid)

            Enum.each(messages, fn msg ->
              role = String.pad_trailing(Atom.to_string(msg.role), 10)
              content = String.slice(msg.content || "", 0, 120)
              IO.puts("\e[36m#{role}\e[0m #{content}")
            end)

            IO.puts("")
            interactive_loop(pid)

          message ->
            case LoomEx.call(pid, message, sink: &stream_sink/1) do
              {:ok, res} ->
                IO.write("\e[0m")
                IO.puts("\n")
                if res.steps > 1, do: IO.puts("\e[2m(#{res.steps} steps)\e[0m")

              {:error, reason} ->
                IO.puts(:stderr, "\e[31mError: #{inspect(reason)}\e[0m\n")
            end

            interactive_loop(pid)
        end
    end
  end

  # --- Shared sink for streaming output ---

  defp stream_sink(event) do
    case event do
      {:text_delta, delta} ->
        IO.write("\e[0m#{delta}")

      {:reasoning_delta, delta} ->
        IO.write("\e[2m#{delta}\e[0m")

      {:tool_call_complete, tc} ->
        IO.write("\n\e[36m[#{tc.name}] #{format_args(tc.arguments)}\e[0m\n")

      {:tool_result, _id, result} ->
        preview = format_preview(result)
        IO.write("\e[2m  → #{preview}\e[0m\n")

      {:step_start, step} when step > 0 ->
        IO.write("\n")

      _ ->
        :ok
    end
  end

  defp format_args(args) when is_map(args) do
    args
    |> Enum.map(fn {k, v} ->
      v_str =
        if is_binary(v) and String.length(v) > 60,
          do: String.slice(v, 0, 60) <> "...",
          else: inspect(v)

      "#{k}: #{v_str}"
    end)
    |> Enum.join(", ")
  end

  defp format_args(args), do: inspect(args)

  defp format_preview(result) when is_binary(result), do: String.slice(result, 0, 200)

  defp format_preview(result) when is_map(result) do
    inspect(result, limit: 5, printable_limit: 200)
  end

  defp format_preview(result), do: inspect(result, limit: 5)

  # --- Agent resolution ---

  defp resolve_agent(opts) do
    case opts[:agent] do
      nil ->
        DefaultAgent

      path ->
        {module, _} = Code.eval_file(path)
        module
    end
  end

  defp configure_agent(DefaultAgent, opts) do
    DefaultAgent.configure(
      model: opts[:model],
      tools: opts[:tools],
      system_prompt: opts[:system_prompt]
    )
  end

  defp configure_agent(_custom_agent, _opts), do: :ok

  # --- Human handler ---

  defp start_human_handler do
    spawn(fn -> human_handler_loop() end)
  end

  defp human_handler_loop do
    receive do
      {:human_request, ref, from, question} ->
        IO.write("\n\e[33m[?] #{question}\e[0m\n")

        answer =
          case IO.gets("\e[1m> \e[0m") do
            :eof -> "(no response)"
            {:error, _} -> "(no response)"
            input -> String.trim(input)
          end

        send(from, {:human_response, ref, answer})
        human_handler_loop()
    end
  end

  # --- Help ---

  defp print_help do
    tool_names = DefaultAgent.tool_map() |> Map.keys() |> Enum.sort() |> Enum.join(", ")

    IO.puts("""
    LoomEx v#{@version} — AI Agent Framework

    Usage:
      loom_ex "message"                          Single-shot chat
      loom_ex chat [options] "message"           Chat with options
      loom_ex chat -i [options]                  Interactive mode (multi-turn)
      loom_ex help | version

    Options:
      --model MODEL       LLM model (default: fireworks/kimi-k2p5)
      --tools TOOLS       Comma-separated: #{tool_names}
      --system PROMPT     Custom system prompt
      --cwd DIR           Working directory for tools (default: .)
      --agent FILE        Load agent from .exs file
      -i, --interactive   Multi-turn conversation mode

    Pipe support:
      cat file.ex | loom_ex "summarize this"
      git diff | loom_ex "review this diff"

    Interactive commands:
      /exit, /quit        Exit
      /messages           Show conversation history

    Examples:
      loom_ex "What is 2+2?"
      loom_ex chat --tools bash,grep --cwd ./myproject "Find all TODOs"
      loom_ex chat -i --model anthropic/claude-sonnet-4-6
      echo "hello world" | loom_ex "translate to Chinese"
    """)
  end
end
